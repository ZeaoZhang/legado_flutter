import 'package:langchain/langchain.dart';
import 'package:legado_ios/services/script/analyze_by_jsoup.dart';
import 'package:legado_ios/services/script/analyze_by_xpath.dart';
import 'package:legado_ios/services/script/analyze_by_jsonpath.dart';
import 'package:legado_ios/services/script/analyze_by_regex.dart';
import 'package:legado_ios/utils/logger.dart';

/// 选择器工具集
///
/// 封装 JSOUP、XPath、JSONPath、正则表达式解析器，供 Agent 使用
class SelectorTools {
  /// 获取所有工具
  List<Tool> getTools() {
    return [
      _createTestCssSelectorTool(),
      _createTestXPathTool(),
      _createTestJSONPathTool(),
      _createTestRegexTool(),
      _createSuggestSelectorsTool(),
      _createAnalyzeHtmlStructureTool(),
    ];
  }

  /// 工具1: 测试 CSS/JSOUP 选择器
  Tool _createTestCssSelectorTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'test_css_selector',
      description: '''测试 CSS/JSOUP 选择器在 HTML 内容上的效果。

输入: {"html": "HTML内容", "selector": "选择器规则", "returnType": "text|list|elements"}
输出: 选择器匹配结果

选择器语法:
- CSS选择器: @css:div.class@attr
- JSOUP默认: tag.class@attr 或 class.name@attr
- 索引选择: tag.class.0@text (取第一个)
- 属性提取: @text, @href, @src, @html, @outerHtml

示例:
- {"html": "<div class='title'>书名</div>", "selector": "class.title@text"}
- {"html": "<a href='/book/1'>链接</a>", "selector": "a@href"}''',
      func: _testCssSelector,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': 'HTML 内容'},
          'selector': {'type': 'string', 'description': 'CSS/JSOUP 选择器规则'},
          'returnType': {
            'type': 'string',
            'enum': ['text', 'list', 'elements'],
            'description': '返回类型: text(单个文本), list(文本列表), elements(元素HTML)',
          },
        },
        'required': ['html', 'selector'],
      },
    );
  }

  /// 工具2: 测试 XPath
  Tool _createTestXPathTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'test_xpath',
      description: '''测试 XPath 表达式在 HTML/XML 内容上的效果。

输入: {"html": "HTML/XML内容", "xpath": "XPath表达式", "returnType": "text|list"}
输出: XPath 匹配结果

XPath 语法:
- //tag - 选择所有该标签
- //tag[@attr='value'] - 按属性筛选
- //tag[position()=1] - 按位置筛选
- //tag/text() - 获取文本
- //tag/@attr - 获取属性值

示例:
- {"html": "<div class='book'><h1>标题</h1></div>", "xpath": "//h1/text()"}
- {"html": "<a href='/link'>链接</a>", "xpath": "//a/@href"}''',
      func: _testXPath,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': 'HTML/XML 内容'},
          'xpath': {'type': 'string', 'description': 'XPath 表达式'},
          'returnType': {
            'type': 'string',
            'enum': ['text', 'list'],
            'description': '返回类型',
          },
        },
        'required': ['html', 'xpath'],
      },
    );
  }

  /// 工具3: 测试 JSONPath
  Tool _createTestJSONPathTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'test_jsonpath',
      description: '''测试 JSONPath 表达式在 JSON 数据上的效果。

输入: {"json": "JSON字符串或对象", "path": "JSONPath表达式"}
输出: JSONPath 匹配结果

JSONPath 语法:
- \$.key - 获取根对象的 key 属性
- \$.store.book - 嵌套属性
- \$.store.book[0] - 数组第一个元素
- \$.store.book[-1] - 数组最后一个元素
- \$.store.book[*].title - 所有书的标题
- \$..author - 递归搜索所有 author
- \$.store.book[?(@.price<10)] - 过滤条件

示例:
- {"json": "[{\\"name\\":\\"书1\\"},{\\"name\\":\\"书2\\"}]", "path": "\$[*].name"}''',
      func: _testJSONPath,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'json': {'type': 'string', 'description': 'JSON 字符串'},
          'path': {'type': 'string', 'description': 'JSONPath 表达式'},
        },
        'required': ['json', 'path'],
      },
    );
  }

  /// 工具4: 测试正则表达式
  Tool _createTestRegexTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'test_regex',
      description: '''测试正则表达式匹配。

输入: {"content": "文本内容", "pattern": "正则表达式", "mode": "match|matchAll|replace", "replacement": "替换文本(可选)"}
输出: 匹配或替换结果

正则模式:
- match: 返回第一个匹配及分组
- matchAll: 返回所有匹配
- replace: 替换匹配内容

示例:
- {"content": "章节1 章节2", "pattern": "章节(\\d+)", "mode": "matchAll"}
- {"content": "价格: ¥99", "pattern": "¥(\\d+)", "mode": "match"}''',
      func: _testRegex,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'content': {'type': 'string', 'description': '文本内容'},
          'pattern': {'type': 'string', 'description': '正则表达式'},
          'mode': {
            'type': 'string',
            'enum': ['match', 'matchAll', 'replace', 'test'],
            'description': '匹配模式',
          },
          'replacement': {
            'type': 'string',
            'description': '替换文本 (仅 replace 模式)',
          },
        },
        'required': ['content', 'pattern'],
      },
    );
  }

  /// 工具5: 智能推荐选择器
  Tool _createSuggestSelectorsTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'suggest_selectors',
      description: '''根据目标内容智能推荐选择器。

输入: {"html": "HTML内容", "targetText": "要提取的目标文本", "targetType": "title|author|url|list|content"}
输出: 推荐的选择器列表及测试结果

用途: 当你不确定用什么选择器时，提供目标文本让系统推荐''',
      func: _suggestSelectors,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': 'HTML 内容'},
          'targetText': {'type': 'string', 'description': '要提取的目标文本'},
          'targetType': {
            'type': 'string',
            'enum': ['title', 'author', 'url', 'list', 'content', 'any'],
            'description': '目标类型',
          },
        },
        'required': ['html', 'targetText'],
      },
    );
  }

  /// 工具6: 分析 HTML 结构
  Tool _createAnalyzeHtmlStructureTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'analyze_html_structure',
      description: '''分析 HTML 结构，提取关键元素信息。

输入: {"html": "HTML内容", "focus": "search|bookInfo|toc|content|rss"}
输出: HTML 结构分析报告

用途: 在生成规则前先了解页面结构''',
      func: _analyzeHtmlStructure,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'html': {'type': 'string', 'description': 'HTML 内容'},
          'focus': {
            'type': 'string',
            'enum': ['search', 'bookInfo', 'toc', 'content', 'rss', 'general'],
            'description': '分析重点',
          },
        },
        'required': ['html'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 测试 CSS/JSOUP 选择器
  Future<String> _testCssSelector(Map<String, dynamic> input) async {
    final html = input['html'] as String;
    final selector = input['selector'] as String;
    final returnType = input['returnType'] as String? ?? 'text';

    try {
      AppLogger.instance.info('[SelectorTools] 测试 CSS 选择器: $selector');

      final analyzer = AnalyzeByJSoup(html);

      switch (returnType) {
        case 'list':
          final results = await analyzer.getStringList(selector);
          return _formatListResult('CSS选择器', selector, results);

        case 'elements':
          final elements = await analyzer.getElements(selector);
          final htmlList = elements.map((e) => e.outerHtml).toList();
          return _formatListResult('CSS选择器(元素)', selector, htmlList);

        case 'text':
        default:
          final result = await analyzer.getString(selector);
          return _formatSingleResult('CSS选择器', selector, result);
      }
    } catch (e) {
      return '选择器错误: $e';
    }
  }

  /// 测试 XPath
  Future<String> _testXPath(Map<String, dynamic> input) async {
    final html = input['html'] as String;
    final xpath = input['xpath'] as String;
    final returnType = input['returnType'] as String? ?? 'text';

    try {
      AppLogger.instance.info('[SelectorTools] 测试 XPath: $xpath');

      final analyzer = AnalyzeByXPath(html);

      switch (returnType) {
        case 'list':
          final results = await analyzer.getStringList(xpath);
          return _formatListResult('XPath', xpath, results);

        case 'text':
        default:
          final result = await analyzer.getString(xpath);
          return _formatSingleResult('XPath', xpath, result);
      }
    } catch (e) {
      return 'XPath 错误: $e';
    }
  }

  /// 测试 JSONPath
  Future<String> _testJSONPath(Map<String, dynamic> input) async {
    final jsonStr = input['json'] as String;
    final path = input['path'] as String;

    try {
      AppLogger.instance.info('[SelectorTools] 测试 JSONPath: $path');

      final analyzer = AnalyzeByJSONPath(jsonStr);
      final result = await analyzer.getObject(path);

      if (result == null) {
        return 'JSONPath "$path" 无匹配结果';
      }

      if (result is List) {
        return _formatListResult(
          'JSONPath',
          path,
          result.map((e) => e?.toString() ?? 'null').toList(),
        );
      }

      return _formatSingleResult('JSONPath', path, result.toString());
    } catch (e) {
      return 'JSONPath 错误: $e';
    }
  }

  /// 测试正则表达式
  Future<String> _testRegex(Map<String, dynamic> input) async {
    final content = input['content'] as String;
    final pattern = input['pattern'] as String;
    final mode = input['mode'] as String? ?? 'match';
    final replacement = input['replacement'] as String? ?? '';

    try {
      AppLogger.instance.info('[SelectorTools] 测试正则: $pattern (模式: $mode)');

      switch (mode) {
        case 'test':
          final matches = AnalyzeByRegex.test(content, pattern);
          return '正则测试 "$pattern": ${matches ? "匹配" : "不匹配"}';

        case 'replace':
          final result = AnalyzeByRegex.replace(content, pattern, replacement);
          return '正则替换结果:\n$result';

        case 'matchAll':
          final matches = AnalyzeByRegex.matchAll(content, pattern);
          if (matches.isEmpty) {
            return '正则 "$pattern" 无匹配';
          }
          final buffer = StringBuffer('正则匹配结果 (共 ${matches.length} 个):\n');
          for (int i = 0; i < matches.length; i++) {
            final match = matches[i];
            buffer.writeln('匹配 ${i + 1}: ${match.join(", ")}');
          }
          return buffer.toString();

        case 'match':
        default:
          final match = AnalyzeByRegex.match(content, pattern);
          if (match == null) {
            return '正则 "$pattern" 无匹配';
          }
          final buffer = StringBuffer('正则匹配结果:\n');
          for (int i = 0; i < match.length; i++) {
            buffer.writeln('分组 $i: ${match[i]}');
          }
          return buffer.toString();
      }
    } catch (e) {
      return '正则错误: $e';
    }
  }

  /// 智能推荐选择器
  Future<String> _suggestSelectors(Map<String, dynamic> input) async {
    final html = input['html'] as String;
    final targetText = input['targetText'] as String;
    final targetType = input['targetType'] as String? ?? 'any';

    try {
      AppLogger.instance.info('[SelectorTools] 推荐选择器: 目标="$targetText"');

      final analyzer = AnalyzeByJSoup(html);
      final suggestions = <Map<String, dynamic>>[];

      // 根据目标类型生成候选选择器
      final candidateSelectors = _generateCandidateSelectors(
        targetType,
        targetText,
      );

      for (final selector in candidateSelectors) {
        try {
          final result = await analyzer.getString(selector);
          if (result != null && result.contains(targetText)) {
            suggestions.add({
              'selector': selector,
              'result': result.length > 100
                  ? '${result.substring(0, 100)}...'
                  : result,
              'exact': result.trim() == targetText.trim(),
            });
          }
        } catch (_) {
          // 选择器无效，跳过
        }
      }

      // 尝试通用选择器
      final commonSelectors = [
        'h1@text',
        'h2@text',
        'h3@text',
        'title@text',
        'a@text',
        'a@href',
        'p@text',
        'span@text',
        'div@text',
      ];

      for (final selector in commonSelectors) {
        try {
          final results = await analyzer.getStringList(selector);
          for (int i = 0; i < results.length; i++) {
            if (results[i].contains(targetText)) {
              final indexedSelector =
                  '${selector.split('@')[0]}.$i@${selector.split('@')[1]}';
              suggestions.add({
                'selector': indexedSelector,
                'result': results[i].length > 100
                    ? '${results[i].substring(0, 100)}...'
                    : results[i],
                'exact': results[i].trim() == targetText.trim(),
              });
            }
          }
        } catch (_) {}
      }

      if (suggestions.isEmpty) {
        return '未找到匹配 "$targetText" 的选择器\n\n建议:\n1. 检查目标文本是否存在于 HTML 中\n2. 尝试使用 analyze_html_structure 先分析页面结构';
      }

      // 优先显示精确匹配
      suggestions.sort((a, b) {
        if (a['exact'] == true && b['exact'] != true) return -1;
        if (b['exact'] == true && a['exact'] != true) return 1;
        return 0;
      });

      final buffer = StringBuffer('推荐选择器 (共 ${suggestions.length} 个):\n\n');
      for (int i = 0; i < suggestions.length && i < 5; i++) {
        final s = suggestions[i];
        buffer.writeln('${i + 1}. ${s['selector']}');
        buffer.writeln('   结果: ${s['result']}');
        buffer.writeln('   精确: ${s['exact']}');
        buffer.writeln();
      }

      return buffer.toString();
    } catch (e) {
      return '推荐失败: $e';
    }
  }

  /// 分析 HTML 结构
  Future<String> _analyzeHtmlStructure(Map<String, dynamic> input) async {
    final html = input['html'] as String;
    final focus = input['focus'] as String? ?? 'general';

    try {
      AppLogger.instance.info('[SelectorTools] 分析 HTML 结构: 重点=$focus');

      final analyzer = AnalyzeByJSoup(html);
      final buffer = StringBuffer();

      buffer.writeln('=== HTML 结构分析 ===\n');

      // 基本统计
      buffer.writeln('【基本信息】');
      buffer.writeln('- 页面长度: ${html.length} 字符');

      // 获取标题
      final title = await analyzer.getString('title@text');
      if (title != null && title.isNotEmpty) {
        buffer.writeln('- 页面标题: $title');
      }

      // 根据 focus 分析不同内容
      switch (focus) {
        case 'search':
          await _analyzeSearchPage(analyzer, buffer);
          break;
        case 'bookInfo':
          await _analyzeBookInfoPage(analyzer, buffer);
          break;
        case 'toc':
          await _analyzeTocPage(analyzer, buffer);
          break;
        case 'content':
          await _analyzeContentPage(analyzer, buffer);
          break;
        case 'rss':
          await _analyzeRssPage(analyzer, buffer);
          break;
        default:
          await _analyzeGeneralStructure(analyzer, buffer);
      }

      return buffer.toString();
    } catch (e) {
      return '分析失败: $e';
    }
  }

  // ============ 辅助方法 ============

  /// 格式化单个结果
  String _formatSingleResult(String type, String selector, String? result) {
    if (result == null || result.isEmpty) {
      return '$type "$selector" 无匹配结果';
    }
    final display = result.length > 500
        ? '${result.substring(0, 500)}...(共${result.length}字符)'
        : result;
    return '$type 匹配成功:\n选择器: $selector\n结果: $display';
  }

  /// 格式化列表结果
  String _formatListResult(String type, String selector, List<String> results) {
    if (results.isEmpty) {
      return '$type "$selector" 无匹配结果';
    }
    final buffer = StringBuffer('$type 匹配成功 (共 ${results.length} 项):\n');
    buffer.writeln('选择器: $selector\n');
    for (int i = 0; i < results.length && i < 10; i++) {
      final item = results[i];
      final display = item.length > 100 ? '${item.substring(0, 100)}...' : item;
      buffer.writeln('[$i] $display');
    }
    if (results.length > 10) {
      buffer.writeln('... 还有 ${results.length - 10} 项');
    }
    return buffer.toString();
  }

  /// 生成候选选择器
  List<String> _generateCandidateSelectors(
    String targetType,
    String targetText,
  ) {
    final selectors = <String>[];

    switch (targetType) {
      case 'title':
        selectors.addAll([
          'h1@text',
          'h2@text',
          'h3@text',
          '.title@text',
          '.book-title@text',
          '.novel-title@text',
          '#title@text',
          '#bookTitle@text',
          '.info h1@text',
          '.book-info h2@text',
        ]);
        break;
      case 'author':
        selectors.addAll([
          '.author@text',
          '.writer@text',
          'span.author@text',
          'a.author@text',
          '.book-author@text',
          '.novel-author@text',
        ]);
        break;
      case 'url':
        selectors.addAll([
          'a@href',
          '.item a@href',
          '.book a@href',
          '.result a@href',
          '.list a@href',
        ]);
        break;
      case 'list':
        selectors.addAll([
          'li@text',
          '.item@text',
          '.result@text',
          'tr@text',
          '.list-item@text',
        ]);
        break;
      case 'content':
        selectors.addAll([
          '#content@text',
          '.content@text',
          '#chapter-content@text',
          '.chapter-content@text',
          'article@text',
          '.article@text',
        ]);
        break;
      default:
        // any - 尝试所有常见选择器
        selectors.addAll([
          'h1@text',
          'h2@text',
          'h3@text',
          'p@text',
          '.title@text',
          '.author@text',
          '.content@text',
          'a@text',
          'a@href',
          'span@text',
          'div@text',
        ]);
    }

    return selectors;
  }

  /// 分析搜索页面
  Future<void> _analyzeSearchPage(
    AnalyzeByJSoup analyzer,
    StringBuffer buffer,
  ) async {
    buffer.writeln('\n【搜索页面分析】');

    // 查找搜索结果列表
    final listSelectors = [
      'li',
      '.item',
      '.result',
      '.book-item',
      '.search-result',
      'tr',
    ];
    for (final sel in listSelectors) {
      final elements = await analyzer.getElements(sel);
      if (elements.length > 1) {
        buffer.writeln('- 可能的列表选择器: $sel (${elements.length} 项)');
      }
    }

    // 查找链接
    final links = await analyzer.getElements('a');
    buffer.writeln('- 链接数量: ${links.length}');

    // 查找图片
    final images = await analyzer.getElements('img');
    buffer.writeln('- 图片数量: ${images.length}');
  }

  /// 分析书籍详情页面
  Future<void> _analyzeBookInfoPage(
    AnalyzeByJSoup analyzer,
    StringBuffer buffer,
  ) async {
    buffer.writeln('\n【书籍详情页面分析】');

    // 常见书籍信息选择器
    final infoSelectors = {
      '书名': ['h1@text', '.title@text', '.book-title@text', '#title@text'],
      '作者': ['.author@text', 'span.author@text', '.writer@text'],
      '简介': [
        '.intro@text',
        '.description@text',
        '.summary@text',
        '#intro@text',
      ],
      '封面': ['img.cover@src', '.cover img@src', '#cover@src'],
      '目录链接': ['a:contains(目录)@href', 'a:contains(章节)@href'],
    };

    for (final entry in infoSelectors.entries) {
      for (final sel in entry.value) {
        try {
          final result = await analyzer.getString(sel);
          if (result != null && result.isNotEmpty) {
            final display = result.length > 50
                ? '${result.substring(0, 50)}...'
                : result;
            buffer.writeln('- ${entry.key}: $sel → $display');
            break;
          }
        } catch (_) {}
      }
    }
  }

  /// 分析目录页面
  Future<void> _analyzeTocPage(
    AnalyzeByJSoup analyzer,
    StringBuffer buffer,
  ) async {
    buffer.writeln('\n【目录页面分析】');

    // 查找章节列表
    final chapterSelectors = [
      'li a',
      '.chapter a',
      '.list a',
      'dd a',
      '.catalog a',
    ];
    for (final sel in chapterSelectors) {
      final elements = await analyzer.getElements(sel);
      if (elements.length > 5) {
        buffer.writeln('- 可能的章节列表: $sel (${elements.length} 章)');

        // 获取前几个章节名
        final names = await analyzer.getStringList('$sel@text');
        if (names.isNotEmpty) {
          buffer.writeln('  前3章: ${names.take(3).join(", ")}');
        }
      }
    }
  }

  /// 分析正文页面
  Future<void> _analyzeContentPage(
    AnalyzeByJSoup analyzer,
    StringBuffer buffer,
  ) async {
    buffer.writeln('\n【正文页面分析】');

    // 常见正文容器
    final contentSelectors = [
      '#content',
      '.content',
      '#chapter-content',
      '.chapter',
      'article',
      '.article',
    ];
    for (final sel in contentSelectors) {
      try {
        final result = await analyzer.getString('$sel@text');
        if (result != null && result.length > 100) {
          buffer.writeln('- 正文容器: $sel (${result.length} 字符)');
          buffer.writeln(
            '  开头: ${result.substring(0, 50).replaceAll('\n', ' ')}...',
          );
        }
      } catch (_) {}
    }

    // 查找上下章链接
    final navSelectors = [
      'a:contains(上一章)@href',
      'a:contains(下一章)@href',
      '.prev@href',
      '.next@href',
    ];
    for (final sel in navSelectors) {
      try {
        final result = await analyzer.getString(sel);
        if (result != null && result.isNotEmpty) {
          buffer.writeln('- 导航链接: $sel → $result');
        }
      } catch (_) {}
    }
  }

  /// 分析 RSS 页面
  Future<void> _analyzeRssPage(
    AnalyzeByJSoup analyzer,
    StringBuffer buffer,
  ) async {
    buffer.writeln('\n【RSS 页面分析】');

    // RSS 文章列表
    final articleSelectors = [
      'article',
      '.post',
      '.entry',
      '.item',
      '.feed-item',
    ];
    for (final sel in articleSelectors) {
      final elements = await analyzer.getElements(sel);
      if (elements.isNotEmpty) {
        buffer.writeln('- 文章列表: $sel (${elements.length} 篇)');
      }
    }

    // 文章标题
    final titleSelectors = ['h2 a@text', '.title a@text', '.post-title@text'];
    for (final sel in titleSelectors) {
      try {
        final results = await analyzer.getStringList(sel);
        if (results.isNotEmpty) {
          buffer.writeln('- 标题选择器: $sel');
          buffer.writeln('  示例: ${results.take(3).join(", ")}');
          break;
        }
      } catch (_) {}
    }
  }

  /// 分析通用结构
  Future<void> _analyzeGeneralStructure(
    AnalyzeByJSoup analyzer,
    StringBuffer buffer,
  ) async {
    buffer.writeln('\n【通用结构分析】');

    // 统计主要元素
    final elementCounts = <String, int>{};
    final tags = [
      'div',
      'p',
      'a',
      'span',
      'li',
      'ul',
      'table',
      'tr',
      'img',
      'h1',
      'h2',
      'h3',
    ];

    for (final tag in tags) {
      final elements = await analyzer.getElements(tag);
      if (elements.isNotEmpty) {
        elementCounts[tag] = elements.length;
      }
    }

    buffer.writeln('元素统计:');
    final sortedTags = elementCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final entry in sortedTags.take(10)) {
      buffer.writeln('- <${entry.key}>: ${entry.value} 个');
    }

    // 查找 ID 属性的元素
    buffer.writeln('\n带 ID 的元素:');
    try {
      final idsResult = await analyzer.getStringList('[id]@id');
      for (final id in idsResult.take(10)) {
        buffer.writeln('- #$id');
      }
    } catch (_) {}

    // 查找常见 class
    buffer.writeln('\n常见 class:');
    final commonClasses = [
      'content',
      'title',
      'author',
      'list',
      'item',
      'header',
      'footer',
      'nav',
      'main',
    ];
    for (final cls in commonClasses) {
      final elements = await analyzer.getElements('.$cls');
      if (elements.isNotEmpty) {
        buffer.writeln('- .$cls (${elements.length} 个)');
      }
    }
  }
}
