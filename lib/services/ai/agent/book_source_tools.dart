import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:langchain/langchain.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书源生成 Agent 工具集
///
/// 提供网页抓取、HTML 解析、规则测试等工具，供 LangChain Agent 调用
class BookSourceTools {
  final Dio _dio;

  /// 已获取的页面缓存
  final Map<String, String> _pageCache = {};

  BookSourceTools({Dio? dio}) : _dio = dio ?? Dio();

  /// 获取所有工具
  List<Tool> getTools() {
    return [
      _createFetchWebpageTool(),
      _createAnalyzeHtmlStructureTool(),
      _createTestCssSelectorTool(),
      _createTestXPathTool(),
      _createGenerateBookSourceTool(),
      _createValidateBookSourceTool(),
      _createGetCachedPageTool(),
    ];
  }

  /// 工具1: 获取网页内容
  Tool _createFetchWebpageTool() {
    return Tool.fromFunction<String, String>(
      name: 'fetch_webpage',
      description: '''获取网页 HTML 内容。
输入: URL 字符串
输出: HTML 内容（已清理 script/style 标签，最大 15000 字符）
用途: 获取首页、搜索页、详情页、目录页、正文页的 HTML''',
      func: _fetchWebpage,
      getInputFromJson: (json) => json['url'] as String,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '要获取的网页 URL'},
        },
        'required': ['url'],
      },
    );
  }

  /// 工具2: 分析 HTML 结构
  Tool _createAnalyzeHtmlStructureTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'analyze_html_structure',
      description: '''分析 HTML 结构，识别关键元素。
输入: {"url": "页面URL", "focus": "分析重点(search/book_list/book_info/toc/content)"}
输出: 页面结构分析结果，包含关键元素的选择器建议
用途: 在生成规则前先了解页面结构''',
      func: _analyzeHtmlStructure,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '已获取的页面 URL'},
          'focus': {
            'type': 'string',
            'description':
                '分析重点: search(搜索表单), book_list(书籍列表), book_info(书籍信息), toc(章节目录), content(正文内容)',
            'enum': ['search', 'book_list', 'book_info', 'toc', 'content'],
          },
        },
        'required': ['url', 'focus'],
      },
    );
  }

  /// 工具3: 测试 CSS 选择器
  Tool _createTestCssSelectorTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'test_css_selector',
      description: '''在已获取的页面上测试 CSS 选择器。
输入: {"url": "页面URL", "selector": "CSS选择器", "attribute": "要获取的属性(可选，默认text)"}
输出: 匹配结果列表（最多10个）
用途: 验证 CSS 选择器是否正确匹配目标元素''',
      func: _testCssSelector,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '页面 URL'},
          'selector': {'type': 'string', 'description': 'CSS 选择器'},
          'attribute': {
            'type': 'string',
            'description': '要获取的属性，如 href, src, text（默认）',
          },
        },
        'required': ['url', 'selector'],
      },
    );
  }

  /// 工具4: 测试 XPath
  Tool _createTestXPathTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'test_xpath',
      description: '''在已获取的页面上测试 XPath 表达式。
输入: {"url": "页面URL", "xpath": "XPath表达式"}
输出: 匹配结果列表（最多10个）
用途: 验证 XPath 是否正确匹配目标元素''',
      func: _testXPath,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '页面 URL'},
          'xpath': {'type': 'string', 'description': 'XPath 表达式'},
        },
        'required': ['url', 'xpath'],
      },
    );
  }

  /// 工具5: 生成 BookSource JSON
  Tool _createGenerateBookSourceTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'generate_booksource',
      description: '''根据分析结果生成完整的 BookSource JSON。
输入: 包含各部分规则的 JSON 对象
输出: 完整的 BookSource JSON 字符串
用途: 在分析完所有页面后，生成最终的书源配置''',
      func: _generateBookSource,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'bookSourceUrl': {'type': 'string', 'description': '书源 URL（网站根地址）'},
          'bookSourceName': {'type': 'string', 'description': '书源名称'},
          'bookSourceGroup': {'type': 'string', 'description': '书源分组'},
          'searchUrl': {
            'type': 'string',
            'description': '搜索 URL 模板，使用 {{key}} 表示关键词',
          },
          'ruleSearch': {
            'type': 'object',
            'description': '搜索规则',
            'properties': {
              'bookList': {'type': 'string'},
              'name': {'type': 'string'},
              'author': {'type': 'string'},
              'coverUrl': {'type': 'string'},
              'bookUrl': {'type': 'string'},
              'intro': {'type': 'string'},
              'lastChapter': {'type': 'string'},
            },
          },
          'ruleBookInfo': {
            'type': 'object',
            'description': '详情页规则',
            'properties': {
              'name': {'type': 'string'},
              'author': {'type': 'string'},
              'coverUrl': {'type': 'string'},
              'intro': {'type': 'string'},
              'tocUrl': {'type': 'string'},
              'lastChapter': {'type': 'string'},
            },
          },
          'ruleToc': {
            'type': 'object',
            'description': '目录规则',
            'properties': {
              'chapterList': {'type': 'string'},
              'chapterName': {'type': 'string'},
              'chapterUrl': {'type': 'string'},
            },
          },
          'ruleContent': {
            'type': 'object',
            'description': '正文规则',
            'properties': {
              'content': {'type': 'string'},
              'nextContentUrl': {'type': 'string'},
            },
          },
        },
        'required': ['bookSourceUrl', 'bookSourceName', 'searchUrl'],
      },
    );
  }

  /// 工具6: 验证 BookSource
  Tool _createValidateBookSourceTool() {
    return Tool.fromFunction<String, String>(
      name: 'validate_booksource',
      description: '''验证 BookSource JSON 是否有效。
输入: BookSource JSON 字符串
输出: 验证结果，包含错误信息（如有）
用途: 在生成书源后验证其有效性''',
      func: _validateBookSource,
      getInputFromJson: (json) => json['source'] as String,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'string', 'description': 'BookSource JSON 字符串'},
        },
        'required': ['source'],
      },
    );
  }

  /// 工具7: 获取缓存的页面
  Tool _createGetCachedPageTool() {
    return Tool.fromFunction<String, String>(
      name: 'get_cached_page',
      description: '''获取已缓存的页面 HTML（用于查看更多内容）。
输入: 页面 URL
输出: 完整的 HTML 内容
用途: 当需要查看更多页面细节时使用''',
      func: _getCachedPage,
      getInputFromJson: (json) => json['url'] as String,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '页面 URL'},
        },
        'required': ['url'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 获取网页内容
  Future<String> _fetchWebpage(String url) async {
    try {
      AppLogger.instance.info('[BookSourceTools] 获取网页: $url');

      // 规范化 URL
      var normalizedUrl = url.trim();
      if (!normalizedUrl.startsWith('http://') &&
          !normalizedUrl.startsWith('https://')) {
        normalizedUrl = 'https://$normalizedUrl';
      }

      final response = await _dio.get(
        normalizedUrl,
        options: Options(
          headers: {
            'User-Agent':
                'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15',
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
          },
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (status) => status != null && status < 400,
        ),
      );

      final html = response.data?.toString() ?? '';

      // 缓存原始 HTML
      _pageCache[normalizedUrl] = html;

      // 清理并截取
      final cleaned = _cleanHtml(html);
      final truncated = cleaned.length > 15000
          ? cleaned.substring(0, 15000)
          : cleaned;

      return '获取成功。页面长度: ${html.length} 字符（已清理并截取）\n\n$truncated';
    } catch (e) {
      AppLogger.instance.error('[BookSourceTools] 获取网页失败: $url', e);
      return '获取失败: $e';
    }
  }

  /// 分析 HTML 结构
  Future<String> _analyzeHtmlStructure(Map<String, dynamic> input) async {
    final url = input['url'] as String;
    final focus = input['focus'] as String;

    final html = _pageCache[url];
    if (html == null) {
      return '错误: 页面未缓存，请先使用 fetch_webpage 获取页面';
    }

    try {
      final document = html_parser.parse(html);
      final result = StringBuffer();

      switch (focus) {
        case 'search':
          // 查找搜索表单
          final forms = document.querySelectorAll('form');
          result.writeln('=== 搜索表单分析 ===');
          result.writeln('找到 ${forms.length} 个表单');
          for (var i = 0; i < forms.length && i < 3; i++) {
            final form = forms[i];
            result.writeln('\n表单 ${i + 1}:');
            result.writeln('  action: ${form.attributes['action']}');
            result.writeln('  method: ${form.attributes['method']}');
            final inputs = form.querySelectorAll('input');
            for (final inp in inputs) {
              result.writeln(
                '  input: name=${inp.attributes['name']}, type=${inp.attributes['type']}',
              );
            }
          }

          // 查找搜索相关链接
          final searchLinks = document.querySelectorAll(
            'a[href*="search"], a[href*="s="], a[href*="key="], a[href*="wd="]',
          );
          result.writeln('\n搜索相关链接: ${searchLinks.length} 个');
          for (var i = 0; i < searchLinks.length && i < 5; i++) {
            result.writeln('  ${searchLinks[i].attributes['href']}');
          }
          break;

        case 'book_list':
          // 查找列表结构
          final lists = document.querySelectorAll('ul, ol, .list, .book-list');
          result.writeln('=== 书籍列表分析 ===');
          result.writeln('找到 ${lists.length} 个列表元素');

          // 查找包含书籍信息的容器
          final bookContainers = document.querySelectorAll(
            '.book, .novel, .item, li[class*="book"], div[class*="book"]',
          );
          result.writeln('潜在书籍容器: ${bookContainers.length} 个');

          if (bookContainers.isNotEmpty) {
            final first = bookContainers.first;
            result.writeln('\n第一个容器结构:');
            result.writeln('  标签: ${first.localName}');
            result.writeln('  class: ${first.className}');
            result.writeln('  子元素: ${first.children.length} 个');
            for (final child in first.children.take(5)) {
              result.writeln(
                '    - ${child.localName}.${child.className}: ${child.text.trim().substring(0, child.text.trim().length.clamp(0, 50))}...',
              );
            }
          }
          break;

        case 'book_info':
          // 查找详情信息
          result.writeln('=== 书籍详情分析 ===');

          // 查找 meta 标签
          final metas = document.querySelectorAll('meta[property*="og:"]');
          result.writeln('Open Graph meta: ${metas.length} 个');
          for (final meta in metas) {
            result.writeln(
              '  ${meta.attributes['property']}: ${meta.attributes['content']}',
            );
          }

          // 查找标题
          final h1 = document.querySelector('h1');
          if (h1 != null) {
            result.writeln('\nH1 标题: ${h1.text.trim()}');
          }

          // 查找作者相关
          final authorElements = document.querySelectorAll(
            '[class*="author"], [class*="writer"], *:contains("作者")',
          );
          result.writeln('作者相关元素: ${authorElements.length} 个');

          // 查找封面
          final coverImgs = document.querySelectorAll(
            'img[class*="cover"], img[class*="pic"], .cover img',
          );
          result.writeln('封面图片: ${coverImgs.length} 个');
          for (final img in coverImgs.take(3)) {
            result.writeln('  src: ${img.attributes['src']}');
          }
          break;

        case 'toc':
          // 查找章节列表
          result.writeln('=== 目录分析 ===');
          final chapters = document.querySelectorAll(
            '.chapter, .list a, ul.chapter-list li, #list a, .listmain a',
          );
          result.writeln('潜在章节链接: ${chapters.length} 个');

          if (chapters.isNotEmpty) {
            result.writeln('\n前5个章节:');
            for (var i = 0; i < chapters.length && i < 5; i++) {
              final ch = chapters[i];
              result.writeln('  ${ch.text.trim()}: ${ch.attributes['href']}');
            }
          }

          // 查找分页
          final pagination = document.querySelectorAll(
            '.page, .pagination, a[href*="page"], a:contains("下一页")',
          );
          result.writeln('\n分页元素: ${pagination.length} 个');
          break;

        case 'content':
          // 查找正文内容
          result.writeln('=== 正文分析 ===');
          final contentElements = document.querySelectorAll(
            '#content, .content, .chapter-content, .read-content, article',
          );
          result.writeln('潜在正文容器: ${contentElements.length} 个');

          if (contentElements.isNotEmpty) {
            final content = contentElements.first;
            result.writeln('\n正文容器:');
            result.writeln('  选择器: #${content.id}.${content.className}');
            result.writeln('  文本长度: ${content.text.length} 字符');
            result.writeln(
              '  预览: ${content.text.trim().substring(0, content.text.trim().length.clamp(0, 200))}...',
            );
          }

          // 查找下一页
          final nextPage = document.querySelectorAll(
            'a:contains("下一页"), a:contains("下一章"), a[href*="next"]',
          );
          result.writeln('\n下一页链接: ${nextPage.length} 个');
          break;
      }

      return result.toString();
    } catch (e) {
      return '分析失败: $e';
    }
  }

  /// 测试 CSS 选择器
  Future<String> _testCssSelector(Map<String, dynamic> input) async {
    final url = input['url'] as String;
    final selector = input['selector'] as String;
    final attribute = input['attribute'] as String? ?? 'text';

    final html = _pageCache[url];
    if (html == null) {
      return '错误: 页面未缓存，请先使用 fetch_webpage 获取页面';
    }

    try {
      final document = html_parser.parse(html);
      final elements = document.querySelectorAll(selector);

      if (elements.isEmpty) {
        return '未找到匹配元素。选择器: $selector';
      }

      final results = <String>[];
      for (var i = 0; i < elements.length && i < 10; i++) {
        final el = elements[i];
        String value;
        if (attribute == 'text') {
          value = el.text.trim();
        } else if (attribute == 'html') {
          value = el.innerHtml;
        } else {
          value = el.attributes[attribute] ?? '';
        }
        results.add('[$i] $value');
      }

      return '找到 ${elements.length} 个匹配元素（显示前10个）:\n${results.join('\n')}';
    } catch (e) {
      return '选择器错误: $e';
    }
  }

  /// 测试 XPath（简化实现，使用 CSS 选择器模拟）
  Future<String> _testXPath(Map<String, dynamic> input) async {
    final url = input['url'] as String;
    final xpath = input['xpath'] as String;

    // 简化实现：将常见 XPath 转换为 CSS 选择器
    // 完整实现需要 XPath 库
    final cssSelector = _xpathToCss(xpath);
    if (cssSelector == null) {
      return 'XPath 转换失败，请使用 CSS 选择器或简化 XPath';
    }

    return _testCssSelector({
      'url': url,
      'selector': cssSelector,
      'attribute': 'text',
    });
  }

  /// 生成 BookSource JSON
  Future<String> _generateBookSource(Map<String, dynamic> input) async {
    try {
      final source = BookSource(
        bookSourceUrl: input['bookSourceUrl'] as String? ?? '',
        bookSourceName: input['bookSourceName'] as String? ?? '',
        bookSourceGroup: input['bookSourceGroup'] as String? ?? '小说',
        bookSourceType: 0,
        enabled: true,
        enabledExplore: true,
        searchUrl: input['searchUrl'] as String? ?? '',
        ruleSearch: _parseSearchRule(
          input['ruleSearch'] as Map<String, dynamic>?,
        ),
        ruleBookInfo: _parseBookInfoRule(
          input['ruleBookInfo'] as Map<String, dynamic>?,
        ),
        ruleToc: _parseTocRule(input['ruleToc'] as Map<String, dynamic>?),
        ruleContent: _parseContentRule(
          input['ruleContent'] as Map<String, dynamic>?,
        ),
      );

      final json = jsonEncode(source.toJson());
      return '生成成功:\n$json';
    } catch (e) {
      return '生成失败: $e';
    }
  }

  /// 验证 BookSource
  Future<String> _validateBookSource(String sourceJson) async {
    try {
      final json = jsonDecode(sourceJson) as Map<String, dynamic>;
      final source = BookSource.fromJson(json);

      final errors = <String>[];

      if (source.bookSourceUrl.isEmpty) {
        errors.add('bookSourceUrl 不能为空');
      }
      if (source.bookSourceName.isEmpty) {
        errors.add('bookSourceName 不能为空');
      }
      if (source.searchUrl?.isEmpty ?? true) {
        errors.add('searchUrl 不能为空');
      }
      if (source.ruleSearch?.bookList?.isEmpty ?? true) {
        errors.add('ruleSearch.bookList 不能为空');
      }
      if (source.ruleToc?.chapterList?.isEmpty ?? true) {
        errors.add('ruleToc.chapterList 不能为空');
      }
      if (source.ruleContent?.content?.isEmpty ?? true) {
        errors.add('ruleContent.content 不能为空');
      }

      if (errors.isEmpty) {
        return '验证通过! 书源配置有效。';
      } else {
        return '验证失败，存在以下问题:\n${errors.map((e) => '- $e').join('\n')}';
      }
    } catch (e) {
      return 'JSON 解析失败: $e';
    }
  }

  /// 获取缓存的页面
  Future<String> _getCachedPage(String url) async {
    final html = _pageCache[url];
    if (html == null) {
      return '页面未缓存，请先使用 fetch_webpage 获取';
    }
    return html;
  }

  // ============ 辅助方法 ============

  /// 清理 HTML
  String _cleanHtml(String html) {
    return html
        .replaceAll(
          RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// 简化的 XPath 到 CSS 转换
  String? _xpathToCss(String xpath) {
    // 只处理简单情况
    var css = xpath;

    // //div[@class='xxx'] -> div.xxx
    css = css.replaceAllMapped(
      RegExp(r"//(\w+)\[@class='([^']+)'\]"),
      (m) => '${m[1]}.${m[2]?.replaceAll(' ', '.')}',
    );

    // //div[@id='xxx'] -> #xxx
    css = css.replaceAllMapped(
      RegExp(r"//\w+\[@id='([^']+)'\]"),
      (m) => '#${m[1]}',
    );

    // //a -> a
    css = css.replaceAll('//', ' ');

    // /@href -> [href] (无法直接转换属性选择)
    if (css.contains('/@')) {
      return null;
    }

    return css.trim();
  }

  /// 解析搜索规则
  SearchRule? _parseSearchRule(Map<String, dynamic>? json) {
    if (json == null) return null;
    return SearchRule(
      bookList: json['bookList'] as String? ?? '',
      name: json['name'] as String? ?? '',
      author: json['author'] as String? ?? '',
      coverUrl: json['coverUrl'] as String? ?? '',
      bookUrl: json['bookUrl'] as String? ?? '',
      intro: json['intro'] as String? ?? '',
      lastChapter: json['lastChapter'] as String? ?? '',
    );
  }

  /// 解析详情规则
  BookInfoRule? _parseBookInfoRule(Map<String, dynamic>? json) {
    if (json == null) return null;
    return BookInfoRule(
      name: json['name'] as String? ?? '',
      author: json['author'] as String? ?? '',
      coverUrl: json['coverUrl'] as String? ?? '',
      intro: json['intro'] as String? ?? '',
      tocUrl: json['tocUrl'] as String? ?? '',
      lastChapter: json['lastChapter'] as String? ?? '',
    );
  }

  /// 解析目录规则
  TocRule? _parseTocRule(Map<String, dynamic>? json) {
    if (json == null) return null;
    return TocRule(
      chapterList: json['chapterList'] as String? ?? '',
      chapterName: json['chapterName'] as String? ?? '',
      chapterUrl: json['chapterUrl'] as String? ?? '',
      nextTocUrl: json['nextTocUrl'] as String? ?? '',
    );
  }

  /// 解析正文规则
  ContentRule? _parseContentRule(Map<String, dynamic>? json) {
    if (json == null) return null;
    return ContentRule(
      content: json['content'] as String? ?? '',
      nextContentUrl: json['nextContentUrl'] as String? ?? '',
    );
  }

  /// 清除缓存
  void clearCache() {
    _pageCache.clear();
  }
}
