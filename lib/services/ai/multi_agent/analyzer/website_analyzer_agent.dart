import 'dart:convert';
import 'package:langchain/langchain.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/tools/fetch_tools.dart';
import 'package:legado_ios/services/ai/tools/selector_tools.dart';

/// 网站分析 Agent
///
/// 负责分析目标网站的结构、技术栈、反爬虫措施等
/// 为后续的规则生成提供关键信息
class WebsiteAnalyzerAgent extends BaseAgent {
  final FetchTools _fetchTools;
  final SelectorTools _selectorTools;

  WebsiteAnalyzerAgent({
    required super.llmConfig,
    FetchTools? fetchTools,
    SelectorTools? selectorTools,
  }) : _fetchTools = fetchTools ?? FetchTools(),
       _selectorTools = selectorTools ?? SelectorTools(),
       super(agentId: 'website_analyzer', agentName: '网站分析 Agent');

  @override
  String get systemPrompt => '''你是一个专业的网站分析专家，负责分析目标网站的结构和特征。

## 你的职责

1. **网站技术栈检测**
   - 识别前端框架（Vue/React/jQuery/原生）
   - 判断渲染方式（SSR服务端渲染/CSR客户端渲染/混合）
   - 检测是否使用 AJAX 加载数据

2. **反爬虫措施检测**
   - Cloudflare / 其他 WAF 保护
   - 速率限制
   - 需要登录/Cookie
   - JavaScript 验证

3. **页面结构分析**
   - 找到搜索入口（搜索框、搜索URL）
   - 识别列表页、详情页、章节页的 URL 模式
   - 分析页面编码（UTF-8/GBK等）

4. **书源/RSS源适配评估**
   - 判断网站类型（小说/漫画/音频/RSS）
   - 评估规则编写难度
   - 提供关键选择器建议

## 输出格式

分析完成后，输出 JSON 格式的分析结果：
```json
{
  "siteType": "novel|comic|audio|rss|unknown",
  "searchUrl": "搜索URL模板（包含{{key}}占位符）",
  "sampleBookUrl": "示例书籍详情页URL",
  "sampleChapterUrl": "示例章节URL",
  "encoding": "utf-8|gbk|...",
  "hasCloudflare": true/false,
  "hasRateLimit": true/false,
  "needsLogin": true/false,
  "framework": "vue|react|jquery|vanilla|...",
  "renderingMode": "ssr|csr|hybrid",
  "extra": {
    "suggestedHeaders": {},
    "notes": "额外说明"
  }
}
```

## 工作流程

1. 使用 smart_fetch 获取首页
2. 分析首页内容，检测技术栈和反爬虫
3. 寻找搜索入口，构造搜索URL
4. 执行一次测试搜索，获取搜索结果页
5. 从搜索结果中提取示例书籍URL
6. 获取书籍详情页，提取目录URL
7. 获取章节页示例
8. 汇总所有信息，输出分析结果

## 注意事项

- 如果遇到 Cloudflare 保护，需要使用 fetch_with_webview
- 分析时要尽量减少请求次数，利用缓存
- 对于需要登录的网站，在结果中标注
''';

  @override
  List<Tool> get tools {
    return [
      ..._fetchTools.getTools(),
      ..._selectorTools.getTools(),
      _createDetectTechnologyTool(),
      _createFindSearchEntryTool(),
      _createIdentifyPageTypeTool(),
    ];
  }

  /// 创建技术栈检测工具
  Tool _createDetectTechnologyTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'detect_technology',
      description: '''检测网页使用的技术栈。

输入: {"html": "网页HTML内容"}
输出: 技术栈信息 JSON

检测内容:
- 前端框架 (Vue/React/Angular/jQuery)
- 渲染方式 (SSR/CSR)
- 是否使用 AJAX
- 编码方式''',
      func: _detectTechnology,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': '网页 HTML 内容'},
        },
        'required': ['html'],
      },
    );
  }

  /// 创建搜索入口查找工具
  Tool _createFindSearchEntryTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'find_search_entry',
      description: '''在网页中查找搜索入口。

输入: {"html": "网页HTML内容", "baseUrl": "网站基础URL"}
输出: 搜索入口信息

查找内容:
- 搜索表单 (form action)
- 搜索输入框 (input name)
- 搜索按钮
- AJAX 搜索接口''',
      func: _findSearchEntry,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': '网页 HTML 内容'},
          'baseUrl': {'type': 'string', 'description': '网站基础 URL'},
        },
        'required': ['html', 'baseUrl'],
      },
    );
  }

  /// 创建页面类型识别工具
  Tool _createIdentifyPageTypeTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'identify_page_type',
      description: '''识别页面类型。

输入: {"html": "网页HTML内容", "url": "页面URL"}
输出: 页面类型和特征

页面类型:
- home: 首页
- search: 搜索结果页
- bookInfo: 书籍详情页
- toc: 目录页
- content: 正文页
- rss: RSS 列表页
- unknown: 未知''',
      func: _identifyPageType,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': '网页 HTML 内容'},
          'url': {'type': 'string', 'description': '页面 URL'},
        },
        'required': ['html'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 检测技术栈
  Future<String> _detectTechnology(Map<String, dynamic> input) async {
    final html = input['html'] as String;

    try {
      final result = <String, dynamic>{};

      // 检测前端框架
      if (html.contains('__NUXT__') || html.contains('nuxt')) {
        result['framework'] = 'nuxt';
        result['renderingMode'] = 'ssr';
      } else if (html.contains('__NEXT_DATA__') || html.contains('next')) {
        result['framework'] = 'next';
        result['renderingMode'] = 'ssr';
      } else if (html.contains('data-v-') ||
          html.contains('Vue') ||
          html.contains('vue')) {
        result['framework'] = 'vue';
        result['renderingMode'] = _detectRenderingMode(html);
      } else if (html.contains('data-reactroot') ||
          html.contains('React') ||
          html.contains('react')) {
        result['framework'] = 'react';
        result['renderingMode'] = _detectRenderingMode(html);
      } else if (html.contains('ng-') || html.contains('angular')) {
        result['framework'] = 'angular';
        result['renderingMode'] = 'csr';
      } else if (html.contains('jQuery') || html.contains('jquery')) {
        result['framework'] = 'jquery';
        result['renderingMode'] = 'ssr';
      } else {
        result['framework'] = 'vanilla';
        result['renderingMode'] = 'ssr';
      }

      // 检测编码
      final charsetMatch = RegExp(
        r'charset=([^"\s>]+)',
        caseSensitive: false,
      ).firstMatch(html);
      result['encoding'] = charsetMatch?.group(1)?.toLowerCase() ?? 'utf-8';

      // 检测 AJAX
      result['usesAjax'] =
          html.contains('XMLHttpRequest') ||
          html.contains('fetch(') ||
          html.contains('\$ajax') ||
          html.contains('axios');

      // 检测是否有大量动态内容占位符
      result['hasDynamicContent'] =
          html.contains('loading') ||
          html.contains('skeleton') ||
          html.contains('placeholder');

      return '技术栈检测结果:\n${_formatJson(result)}';
    } catch (e) {
      return '技术栈检测失败: $e';
    }
  }

  /// 检测渲染模式
  String _detectRenderingMode(String html) {
    // 如果页面内容很少（主要是 JS），可能是 CSR
    final bodyMatch = RegExp(
      r'<body[^>]*>([\s\S]*?)</body>',
      caseSensitive: false,
    ).firstMatch(html);
    if (bodyMatch != null) {
      final bodyContent = bodyMatch.group(1) ?? '';
      // 移除 script 标签后检查内容
      final contentWithoutScripts = bodyContent.replaceAll(
        RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
        '',
      );
      if (contentWithoutScripts.trim().length < 500) {
        return 'csr';
      }
    }
    return 'ssr';
  }

  /// 查找搜索入口
  Future<String> _findSearchEntry(Map<String, dynamic> input) async {
    final html = input['html'] as String;
    final baseUrl = input['baseUrl'] as String;

    try {
      final results = <Map<String, dynamic>>[];

      // 查找搜索表单
      final formPattern = RegExp(
        r'<form[^>]*action=["'
        "'"
        r']([^"'
        "'"
        r']+)["'
        "'"
        r'][^>]*>[\s\S]*?</form>',
        caseSensitive: false,
      );

      for (final match in formPattern.allMatches(html)) {
        final formHtml = match.group(0) ?? '';
        final action = match.group(1) ?? '';

        // 检查是否包含搜索相关的 input
        if (formHtml.contains('search') ||
            formHtml.contains('keyword') ||
            formHtml.contains('key') ||
            formHtml.contains('q=') ||
            formHtml.contains('wd=')) {
          // 查找 input name
          final inputMatch = RegExp(
            r'<input[^>]*name=["'
            "'"
            r']([^"'
            "'"
            r']+)["'
            "'"
            r'][^>]*>',
            caseSensitive: false,
          ).firstMatch(formHtml);

          final inputName = inputMatch?.group(1) ?? 'keyword';
          final method = formHtml.contains('method="post"') ? 'POST' : 'GET';

          // 构造搜索 URL
          String searchUrl;
          if (action.startsWith('http')) {
            searchUrl = action;
          } else if (action.startsWith('/')) {
            final uri = Uri.parse(baseUrl);
            searchUrl = '${uri.scheme}://${uri.host}$action';
          } else {
            searchUrl = '$baseUrl/$action';
          }

          if (method == 'GET') {
            searchUrl = '$searchUrl?$inputName={{key}}';
          } else {
            searchUrl =
                '$searchUrl,{"method":"POST","body":"$inputName={{key}}"}';
          }

          results.add({
            'type': 'form',
            'searchUrl': searchUrl,
            'method': method,
            'inputName': inputName,
          });
        }
      }

      // 查找搜索链接模式
      final linkPatterns = <RegExp>[
        RegExp(
          r'href=["'
          "'"
          r']([^"'
          "'"
          r']*search[^"'
          "'"
          r']*)["'
          "'"
          r']',
          caseSensitive: false,
        ),
        RegExp(
          r'href=["'
          "'"
          r']([^"'
          "'"
          r']*\?(?:key|keyword|q|wd)=[^"'
          "'"
          r']*)["'
          "'"
          r']',
          caseSensitive: false,
        ),
      ];

      for (final pattern in linkPatterns) {
        for (final match in pattern.allMatches(html)) {
          final link = match.group(1) ?? '';
          if (link.isNotEmpty && !results.any((r) => r['searchUrl'] == link)) {
            String searchUrl = link;
            if (!searchUrl.startsWith('http')) {
              if (searchUrl.startsWith('/')) {
                final uri = Uri.parse(baseUrl);
                searchUrl = '${uri.scheme}://${uri.host}$searchUrl';
              } else {
                searchUrl = '$baseUrl/$searchUrl';
              }
            }
            // 替换为变量
            searchUrl = searchUrl.replaceAll(
              RegExp(r'(?:key|keyword|q|wd)=[^&]*'),
              'key={{key}}',
            );

            results.add({'type': 'link', 'searchUrl': searchUrl});
          }
        }
      }

      if (results.isEmpty) {
        return '未找到搜索入口\n\n建议:\n1. 检查网站是否有搜索功能\n2. 搜索功能可能需要 JavaScript 渲染';
      }

      final buffer = StringBuffer('找到 ${results.length} 个可能的搜索入口:\n\n');
      for (int i = 0; i < results.length; i++) {
        buffer.writeln('【入口 ${i + 1}】');
        buffer.writeln(_formatJson(results[i]));
        buffer.writeln();
      }

      return buffer.toString();
    } catch (e) {
      return '搜索入口查找失败: $e';
    }
  }

  /// 识别页面类型
  Future<String> _identifyPageType(Map<String, dynamic> input) async {
    final html = input['html'] as String;
    final url = input['url'] as String? ?? '';

    try {
      final scores = <String, int>{
        'home': 0,
        'search': 0,
        'bookInfo': 0,
        'toc': 0,
        'content': 0,
        'rss': 0,
      };

      final htmlLower = html.toLowerCase();

      // 首页特征
      if (url.endsWith('/') ||
          url.endsWith('.com') ||
          url.endsWith('.net') ||
          url.endsWith('.org')) {
        scores['home'] = scores['home']! + 3;
      }
      if (htmlLower.contains('推荐') ||
          htmlLower.contains('热门') ||
          htmlLower.contains('排行')) {
        scores['home'] = scores['home']! + 2;
      }

      // 搜索结果页特征
      if (url.contains('search') ||
          url.contains('?key') ||
          url.contains('?q=')) {
        scores['search'] = scores['search']! + 5;
      }
      if (htmlLower.contains('搜索结果') || htmlLower.contains('search result')) {
        scores['search'] = scores['search']! + 3;
      }

      // 书籍详情页特征
      if (url.contains('/book/') ||
          url.contains('/novel/') ||
          url.contains('/info/')) {
        scores['bookInfo'] = scores['bookInfo']! + 3;
      }
      if (htmlLower.contains('作者') || htmlLower.contains('author')) {
        scores['bookInfo'] = scores['bookInfo']! + 2;
      }
      if (htmlLower.contains('简介') ||
          htmlLower.contains('内容简介') ||
          htmlLower.contains('description')) {
        scores['bookInfo'] = scores['bookInfo']! + 2;
      }
      if (htmlLower.contains('开始阅读') || htmlLower.contains('加入书架')) {
        scores['bookInfo'] = scores['bookInfo']! + 2;
      }

      // 目录页特征
      if (url.contains('/toc') ||
          url.contains('/catalog') ||
          url.contains('/chapter')) {
        scores['toc'] = scores['toc']! + 3;
      }
      if (htmlLower.contains('目录') || htmlLower.contains('章节列表')) {
        scores['toc'] = scores['toc']! + 2;
      }
      // 统计链接数量 - 目录页通常有很多章节链接
      final chapterLinkCount = RegExp(
        r'<a[^>]*href[^>]*>第?\d+[章节话集]',
      ).allMatches(htmlLower).length;
      if (chapterLinkCount > 10) {
        scores['toc'] = scores['toc']! + 3;
      }

      // 正文页特征
      if (url.contains('/read/') || url.contains('/content/')) {
        scores['content'] = scores['content']! + 3;
      }
      // 检查是否有大段文本
      final bodyMatch = RegExp(
        r'<p[^>]*>([^<]{100,})</p>',
        caseSensitive: false,
      ).allMatches(html);
      if (bodyMatch.length > 5) {
        scores['content'] = scores['content']! + 3;
      }
      if (htmlLower.contains('上一章') || htmlLower.contains('下一章')) {
        scores['content'] = scores['content']! + 3;
      }

      // RSS 页面特征
      if (htmlLower.contains('rss') ||
          htmlLower.contains('feed') ||
          htmlLower.contains('atom')) {
        scores['rss'] = scores['rss']! + 3;
      }
      if (html.contains('<item>') || html.contains('<entry>')) {
        scores['rss'] = scores['rss']! + 5;
      }

      // 找出得分最高的类型
      String bestType = 'unknown';
      int bestScore = 0;
      scores.forEach((type, score) {
        if (score > bestScore) {
          bestScore = score;
          bestType = type;
        }
      });

      final result = {
        'pageType': bestType,
        'confidence': bestScore > 5
            ? 'high'
            : (bestScore > 2 ? 'medium' : 'low'),
        'scores': scores,
        'url': url,
      };

      return '页面类型识别结果:\n${_formatJson(result)}';
    } catch (e) {
      return '页面类型识别失败: $e';
    }
  }

  /// 格式化 JSON
  String _formatJson(Map<String, dynamic> json) {
    return const JsonEncoder.withIndent('  ').convert(json);
  }
}
