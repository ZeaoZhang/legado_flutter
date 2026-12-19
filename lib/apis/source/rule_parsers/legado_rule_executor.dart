import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';
import 'package:legado_ios/services/script/balanced_template_scanner.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';
import 'package:legado_ios/apis/source/rule_parsers/css_selector_parser.dart';
import 'package:legado_ios/apis/source/rule_parsers/jsonpath_selector_parser.dart';

/// Legado 规则执行器
///
/// 负责执行 Legado 书源规则，解析 HTML 并提取数据
/// 支持：CSS选择器、JavaScript执行、XPath、JSONPath
class LegadoRuleExecutor {
  final CssSelectorParser _cssParser = CssSelectorParser();
  final RuleJsExecutor _jsExecutor = RuleJsExecutor.instance;
  final JsonPathSelectorParser _jsonPathParser = JsonPathSelectorParser();

  /// Current book source (for jsLib injection)
  BookSource? _currentSource;

  /// Rule analyzer for variable storage (@put/@get operations)
  RuleAnalyzer? _ruleAnalyzer;

  /// Set the current book source (for jsLib injection in JavaScript rules)
  void setBookSource(BookSource? source) {
    _currentSource = source;
  }

  /// Set the rule analyzer for variable operations
  void setRuleAnalyzer(RuleAnalyzer? analyzer) {
    _ruleAnalyzer = analyzer;
  }

  /// 检测是否为简单字段名
  /// 简单字段名是指只包含字母、数字、下划线、点号的标识符
  /// 例如：bookName, author, result.title, data.items
  /// 不包括：$.xxx, {{xxx}}, {$.xxx}, 含有空格或特殊字符的规则
  bool _isSimpleFieldName(String rule) {
    // 如果是空字符串，不是简单字段名
    if (rule.isEmpty) return false;

    // 如果以 $ 开头，不是简单字段名（是 JSONPath）
    if (rule.startsWith('\$')) return false;

    // 如果包含模板语法，不是简单字段名
    if (rule.contains('{{') || rule.contains('{')) return false;

    // 检查是否只包含有效字符：字母、数字、下划线、点号
    // 这匹配 Legado 中的简单字段名规则
    final validPattern = RegExp(r'^[a-zA-Z_][a-zA-Z0-9_.]*$');
    return validPattern.hasMatch(rule);
  }

  bool _isPlainJsonPathRule(String rule) {
    final path = rule.startsWith('-') ? rule.substring(1) : rule;
    return (path.startsWith(r'$') || _isSimpleFieldName(path)) &&
        !path.contains('<js>') &&
        !path.contains('{{') &&
        !path.contains(r'{$.') &&
        !path.contains(r'${') &&
        !path.contains('@put:');
  }

  bool _hasNonEmptyJsonPathResults(String jsonString, String jsonPath) {
    bool hasNonEmptyValue(dynamic value) {
      if (value == null) return false;
      if (value is String) return value.trim().isNotEmpty;
      if (value is List) return value.any(hasNonEmptyValue);
      if (value is Map) return value.isNotEmpty;
      return true;
    }

    final results = _jsonPathParser.executeJsonPathRaw(jsonString, jsonPath);
    return hasNonEmptyValue(results);
  }

  String _stripJsonModePrefix(String rule) {
    return rule
        .trim()
        .replaceFirst(RegExp(r'^@json:', caseSensitive: false), '')
        .trim();
  }

  List<String> _executeJsonPathRuleResults(
    String jsonString,
    String rule, {
    bool applyOrderPrefix = true,
  }) {
    final trimmedRule = rule.trim();
    final reverse = applyOrderPrefix && trimmedRule.startsWith('-');
    final hasOrderPrefix =
        applyOrderPrefix &&
        (trimmedRule.startsWith('-') || trimmedRule.startsWith('+'));
    final expression = hasOrderPrefix
        ? trimmedRule.substring(1).trimLeft()
        : trimmedRule;
    final splitter = AnalyzeRuleAnalyzer(expression);
    final parts = splitter.splitRule(['&&', '||', '%%']);

    late final List<String> results;
    if (parts.length == 1) {
      results = _jsonPathParser.executeJsonPath(
        jsonString,
        _stripJsonModePrefix(parts.single),
      );
    } else {
      final successful = <List<String>>[];
      for (final part in parts) {
        final normalizedPart = _stripJsonModePrefix(part);
        final nestedSplitter = AnalyzeRuleAnalyzer(normalizedPart);
        final isComposite =
            nestedSplitter.splitRule(['&&', '||', '%%']).length > 1;
        final partResults = isComposite
            ? _executeJsonPathRuleResults(
                jsonString,
                normalizedPart,
                applyOrderPrefix: false,
              )
            : _jsonPathParser.executeJsonPath(jsonString, normalizedPart);
        final hasResults = !isComposite && _isPlainJsonPathRule(normalizedPart)
            ? _hasNonEmptyJsonPathResults(jsonString, normalizedPart)
            : partResults.isNotEmpty;
        if (!hasResults) continue;
        if (splitter.elementsType == '||') {
          results = partResults;
          return reverse ? results.reversed.toList() : results;
        }
        successful.add(partResults);
      }

      results = splitter.elementsType == '%%'
          ? _interleaveRuleResults(successful)
          : successful.expand((partResults) => partResults).toList();
    }
    return reverse ? results.reversed.toList() : results;
  }

  List<String> _interleaveRuleResults(List<List<String>> lists) {
    if (lists.isEmpty) return [];
    final maxLength = lists.fold<int>(
      0,
      (max, list) => list.length > max ? list.length : max,
    );
    final results = <String>[];
    for (var index = 0; index < maxLength; index++) {
      for (final list in lists) {
        if (index < list.length) results.add(list[index]);
      }
    }
    return results;
  }

  bool _containsSharedVariableReference(String rule) {
    final analyzer = _ruleAnalyzer;
    if (analyzer == null) return false;
    if (RegExp(r'@get:\{[^}]+\}', caseSensitive: false).hasMatch(rule)) {
      return true;
    }

    final templates = RegExp(r'\{\{([^$}][^}]*)\}\}');
    return templates.allMatches(rule).any((match) {
      final key = match.group(1)!.trim();
      return RegExp(r'^\w+$').hasMatch(key) &&
          analyzer.getVariable(key) != null;
    });
  }

  String? _stringifyRuleResult(dynamic result) {
    if (result == null) return null;
    if (result is! List) return result.toString();
    final values = result
        .map((value) => value?.toString() ?? '')
        .where((value) => value.isNotEmpty)
        .toList();
    return values.isEmpty ? null : values.join('\n');
  }

  String? _resolveJsonUrl(String? value, String baseUrl) {
    if (value == null || value.trim().isEmpty) return value;
    final trimmed = value.trim();
    try {
      final uri = Uri.parse(trimmed);
      if (uri.hasScheme) return trimmed;
      final baseUri = Uri.parse(baseUrl);
      if (!baseUri.hasScheme) return value;
      return baseUri.resolveUri(uri).toString();
    } catch (_) {
      return value;
    }
  }

  /// 执行搜索规则
  ///
  /// 返回书籍列表
  Future<List<Map<String, dynamic>>> executeSearchRule(
    String html,
    String baseUrl,
    Map<String, dynamic> ruleSearch, {
    BookSource? source,
  }) async {
    developer.log(
      '[RULE_EXECUTOR] === Executing Search Rule ===',
      name: 'LegadoRuleExecutor',
    );

    try {
      // 获取书籍列表规则
      final bookListRule = ruleSearch['bookList'] as String?;
      if (bookListRule == null || bookListRule.isEmpty) {
        developer.log(
          '[RULE_EXECUTOR] Missing bookList rule',
          name: 'LegadoRuleExecutor',
        );
        return [];
      }

      developer.log(
        '[RULE_EXECUTOR] BookList rule: $bookListRule',
        name: 'LegadoRuleExecutor',
      );

      // 检测响应格式：JSON 或 HTML
      // 关键修复：只检查内容是否为 JSON，不额外要求规则以 $. 开头
      // Legado 原版行为：JSON 内容会自动使用 JSONPath 解析，即使规则是 data.xxx 格式
      final trimmedHtml = html.trim();
      final isJson = trimmedHtml.startsWith('{') || trimmedHtml.startsWith('[');

      if (isJson) {
        // JSON响应 → 使用 JSONPath 解析
        // 规则可以是 $.data.xxx 或 data.xxx 格式，都支持
        developer.log(
          '[RULE_EXECUTOR] Detected JSON response, using JSONPath parser',
          name: 'LegadoRuleExecutor',
        );
        return await _executeSearchRuleForJson(
          trimmedHtml,
          baseUrl,
          ruleSearch,
          bookListRule,
          source: source,
        );
      } else {
        // HTML响应 + CSS/XPath规则
        developer.log(
          '[RULE_EXECUTOR] Detected HTML response',
          name: 'LegadoRuleExecutor',
        );
        return await _executeSearchRuleForHtml(
          html,
          baseUrl,
          ruleSearch,
          bookListRule,
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        '[RULE_EXECUTOR] Error executing search rule',
        name: 'LegadoRuleExecutor',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// 执行HTML格式的搜索规则
  Future<List<Map<String, dynamic>>> _executeSearchRuleForHtml(
    String html,
    String baseUrl,
    Map<String, dynamic> ruleSearch,
    String bookListRule,
  ) async {
    // 1. 解析HTML
    final document = html_parser.parse(html);

    // 2. 执行规则获取书籍元素列表
    final bookElements = _getElementsFromRule(
      document.documentElement,
      bookListRule,
    );

    developer.log(
      '[RULE_EXECUTOR] Found ${bookElements.length} book elements',
      name: 'LegadoRuleExecutor',
    );

    // 3. 对每个书籍元素提取字段
    final books = <Map<String, dynamic>>[];
    for (var i = 0; i < bookElements.length; i++) {
      final element = bookElements[i];

      final book = {
        'name': await _extractField(element, ruleSearch['name'], baseUrl),
        'author': await _extractField(element, ruleSearch['author'], baseUrl),
        'bookUrl': await _extractField(element, ruleSearch['bookUrl'], baseUrl),
        'coverUrl': await _extractField(
          element,
          ruleSearch['coverUrl'],
          baseUrl,
        ),
        'intro': await _extractField(element, ruleSearch['intro'], baseUrl),
        'kind': await _extractField(element, ruleSearch['kind'], baseUrl),
        'wordCount': await _extractField(
          element,
          ruleSearch['wordCount'],
          baseUrl,
        ),
        'lastChapter': await _extractField(
          element,
          ruleSearch['lastChapter'],
          baseUrl,
        ),
      };

      // 只添加有效的书籍（至少有名称）
      if (book['name'] != null && book['name'].toString().isNotEmpty) {
        books.add(book);

        if (i < 3) {
          // 记录前3本书的详细信息用于调试
          developer.log(
            '[RULE_EXECUTOR] Book ${i + 1}: ${book['name']} by ${book['author']}',
            name: 'LegadoRuleExecutor',
          );
        }
      }
    }

    developer.log(
      '[RULE_EXECUTOR] Parsed ${books.length} valid books from HTML',
      name: 'LegadoRuleExecutor',
    );

    return books;
  }

  /// 执行JSON格式的搜索规则
  Future<List<Map<String, dynamic>>> _executeSearchRuleForJson(
    String jsonString,
    String baseUrl,
    Map<String, dynamic> ruleSearch,
    String bookListRule, {
    BookSource? source,
  }) async {
    final bookListResults = _executeJsonPathRuleResults(
      jsonString,
      bookListRule,
    );

    developer.log(
      '[RULE_EXECUTOR] Found ${bookListResults.length} book items from JSON',
      name: 'LegadoRuleExecutor',
    );

    // 2. 对每个JSON对象提取字段
    final books = <Map<String, dynamic>>[];
    for (final bookJson in bookListResults) {
      // 检查结果是否是数组的JSON字符串
      final trimmed = bookJson.trim();
      if (trimmed.startsWith('[')) {
        // 是数组，需要展开每个元素
        try {
          final List<dynamic> array = jsonDecode(bookJson);
          developer.log(
            '[RULE_EXECUTOR] Expanding array with ${array.length} items',
            name: 'LegadoRuleExecutor',
          );

          for (final item in array) {
            final itemJson = jsonEncode(item);
            final book = await _extractJsonBookFields(
              itemJson,
              ruleSearch,
              baseUrl: baseUrl,
              source: source,
            );

            // 只添加有效的书籍
            if (book['name'] != null && book['name'].toString().isNotEmpty) {
              books.add(book);
            }
          }
        } catch (e) {
          developer.log(
            '[RULE_EXECUTOR] Error expanding array',
            name: 'LegadoRuleExecutor',
            error: e,
          );
        }
      } else {
        // 不是数组，直接处理单个对象
        final book = await _extractJsonBookFields(
          bookJson,
          ruleSearch,
          baseUrl: baseUrl,
          source: source,
        );

        // 只添加有效的书籍
        if (book['name'] != null && book['name'].toString().isNotEmpty) {
          books.add(book);
        }
      }
    }

    developer.log(
      '[RULE_EXECUTOR] Parsed ${books.length} valid books from JSON',
      name: 'LegadoRuleExecutor',
    );

    return books;
  }

  /// 执行发现规则
  ///
  /// 返回书籍列表
  Future<List<Map<String, dynamic>>> executeExploreRule(
    String html,
    String baseUrl,
    Map<String, dynamic> ruleExplore, {
    BookSource? source,
  }) async {
    debugPrint('[RULE_EXECUTOR_DEBUG] === executeExploreRule 入口 ===');
    debugPrint('[RULE_EXECUTOR_DEBUG] html长度: ${html.length}');
    debugPrint('[RULE_EXECUTOR_DEBUG] baseUrl: $baseUrl');
    debugPrint(
      '[RULE_EXECUTOR_DEBUG] ruleExplore keys: ${ruleExplore.keys.toList()}',
    );

    developer.log(
      '[RULE_EXECUTOR] === Executing Explore Rule ===',
      name: 'LegadoRuleExecutor',
    );

    try {
      // 获取书籍列表规则
      final bookListRule = ruleExplore['bookList'] as String?;
      if (bookListRule == null || bookListRule.isEmpty) {
        developer.log(
          '[RULE_EXECUTOR] Missing bookList rule',
          name: 'LegadoRuleExecutor',
        );
        debugPrint('[RULE_EXECUTOR_DEBUG] bookList规则为空，返回空列表');
        return [];
      }

      developer.log(
        '[RULE_EXECUTOR] BookList rule: $bookListRule',
        name: 'LegadoRuleExecutor',
      );
      debugPrint('[RULE_EXECUTOR_DEBUG] bookListRule: $bookListRule');

      // 检测响应格式：JSON 或 HTML
      // 关键修复：只检查内容是否为 JSON，不额外要求规则以 $. 开头
      // Legado 原版行为：JSON 内容会自动使用 JSONPath 解析，即使规则是 result.xxx 格式
      final trimmedHtml = html.trim();
      final isJson = trimmedHtml.startsWith('{') || trimmedHtml.startsWith('[');

      debugPrint(
        '[RULE_EXECUTOR_DEBUG] 响应格式判断: isJson=$isJson, 前10字符=${trimmedHtml.substring(0, trimmedHtml.length > 10 ? 10 : trimmedHtml.length)}',
      );

      if (isJson) {
        // JSON响应 → 使用 JSONPath 解析
        // 规则可以是 $.result.xxx 或 result.xxx 格式，都支持
        developer.log(
          '[RULE_EXECUTOR] Detected JSON response, using JSONPath parser',
          name: 'LegadoRuleExecutor',
        );
        debugPrint('[RULE_EXECUTOR_DEBUG] 使用JSON解析器');
        return await _executeExploreRuleForJson(
          trimmedHtml,
          baseUrl,
          ruleExplore,
          bookListRule,
          source: source,
        );
      } else {
        // HTML响应 + CSS/XPath规则
        developer.log(
          '[RULE_EXECUTOR] Detected HTML response',
          name: 'LegadoRuleExecutor',
        );
        debugPrint('[RULE_EXECUTOR_DEBUG] 使用HTML解析器');
        return await _executeExploreRuleForHtml(
          html,
          baseUrl,
          ruleExplore,
          bookListRule,
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        '[RULE_EXECUTOR] Error executing explore rule',
        name: 'LegadoRuleExecutor',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// 执行HTML格式的发现规则
  Future<List<Map<String, dynamic>>> _executeExploreRuleForHtml(
    String html,
    String baseUrl,
    Map<String, dynamic> ruleExplore,
    String bookListRule,
  ) async {
    // 1. 解析HTML
    final document = html_parser.parse(html);

    // 2. 执行规则获取书籍元素列表
    final bookElements = _getElementsFromRule(
      document.documentElement,
      bookListRule,
    );

    developer.log(
      '[RULE_EXECUTOR] Found ${bookElements.length} book elements',
      name: 'LegadoRuleExecutor',
    );

    // 3. 对每个书籍元素提取字段
    final books = <Map<String, dynamic>>[];
    for (final element in bookElements) {
      final book = {
        'name': await _extractField(element, ruleExplore['name'], baseUrl),
        'author': await _extractField(element, ruleExplore['author'], baseUrl),
        'bookUrl': await _extractField(
          element,
          ruleExplore['bookUrl'],
          baseUrl,
        ),
        'coverUrl': await _extractField(
          element,
          ruleExplore['coverUrl'],
          baseUrl,
        ),
        'intro': await _extractField(element, ruleExplore['intro'], baseUrl),
        'kind': await _extractField(element, ruleExplore['kind'], baseUrl),
        'lastChapter': await _extractField(
          element,
          ruleExplore['lastChapter'],
          baseUrl,
        ),
      };

      // 只添加有效的书籍
      if (book['name'] != null && book['name'].toString().isNotEmpty) {
        books.add(book);
      }
    }

    developer.log(
      '[RULE_EXECUTOR] Parsed ${books.length} valid books from HTML',
      name: 'LegadoRuleExecutor',
    );

    return books;
  }

  /// 执行JSON格式的发现规则
  Future<List<Map<String, dynamic>>> _executeExploreRuleForJson(
    String jsonString,
    String baseUrl,
    Map<String, dynamic> ruleExplore,
    String bookListRule, {
    BookSource? source,
  }) async {
    debugPrint('[RULE_EXECUTOR_DEBUG] === _executeExploreRuleForJson 开始 ===');
    debugPrint('[RULE_EXECUTOR_DEBUG] bookListRule: $bookListRule');
    debugPrint(
      '[RULE_EXECUTOR_DEBUG] jsonString长度: ${jsonString.length}, 前100字符: ${jsonString.substring(0, jsonString.length > 100 ? 100 : jsonString.length)}',
    );

    final bookListResults = _executeJsonPathRuleResults(
      jsonString,
      bookListRule,
    );
    debugPrint(
      '[RULE_EXECUTOR_DEBUG] JSONPath执行结果: ${bookListResults.length} 项',
    );
    if (bookListResults.isNotEmpty) {
      final firstResult = bookListResults.first;
      debugPrint(
        '[RULE_EXECUTOR_DEBUG] 第一项长度: ${firstResult.length}, 前200字符: ${firstResult.substring(0, firstResult.length > 200 ? 200 : firstResult.length)}',
      );
    }

    developer.log(
      '[RULE_EXECUTOR] Found ${bookListResults.length} book items from JSON',
      name: 'LegadoRuleExecutor',
    );
    debugPrint(
      '[RULE_EXECUTOR_DEBUG] bookListResults数量: ${bookListResults.length}',
    );

    // 2. 对每个JSON对象提取字段
    final books = <Map<String, dynamic>>[];
    for (int idx = 0; idx < bookListResults.length; idx++) {
      final bookJson = bookListResults[idx];
      // 检查结果是否是数组的JSON字符串
      final trimmed = bookJson.trim();
      debugPrint(
        '[RULE_EXECUTOR_DEBUG] 处理bookListResults[$idx], 是否数组: ${trimmed.startsWith('[')}',
      );

      if (trimmed.startsWith('[')) {
        // 是数组，需要展开每个元素
        try {
          final List<dynamic> array = jsonDecode(bookJson);
          developer.log(
            '[RULE_EXECUTOR] Expanding array with ${array.length} items',
            name: 'LegadoRuleExecutor',
          );
          debugPrint('[RULE_EXECUTOR_DEBUG] 展开数组，共 ${array.length} 项');

          for (int i = 0; i < array.length; i++) {
            final item = array[i];
            final itemJson = jsonEncode(item);
            if (i < 3) {
              debugPrint(
                '[RULE_EXECUTOR_DEBUG] 处理第$i项，JSON前100字符: ${itemJson.substring(0, itemJson.length > 100 ? 100 : itemJson.length)}',
              );
            }

            final nameRule = ruleExplore['name'];
            final book = await _extractJsonBookFields(
              itemJson,
              ruleExplore,
              baseUrl: baseUrl,
              source: source,
            );
            if (i < 3) {
              debugPrint(
                '[RULE_EXECUTOR_DEBUG] 第$i项: nameRule=$nameRule, name=${book['name']}',
              );
            }
            book['bookUrl'] = _resolveJsonUrl(book['bookUrl'], baseUrl);
            book['coverUrl'] = _resolveJsonUrl(book['coverUrl'], baseUrl);

            // 只添加有效的书籍
            if (book['name'] != null && book['name'].toString().isNotEmpty) {
              books.add(book);
              if (i < 3) {
                debugPrint(
                  '[RULE_EXECUTOR_DEBUG] 第$i项添加成功: ${book['name']} by ${book['author']}',
                );
              }
            } else {
              if (i < 3) {
                debugPrint('[RULE_EXECUTOR_DEBUG] 第$i项name为空，跳过');
              }
            }
          }
        } catch (e, stackTrace) {
          developer.log(
            '[RULE_EXECUTOR] Error expanding array',
            name: 'LegadoRuleExecutor',
            error: e,
          );
          debugPrint('[RULE_EXECUTOR_DEBUG] 展开数组失败: $e');
          debugPrint('[RULE_EXECUTOR_DEBUG] 堆栈: $stackTrace');
        }
      } else {
        // 不是数组，直接处理单个对象
        debugPrint('[RULE_EXECUTOR_DEBUG] 处理单个对象');
        final book = await _extractJsonBookFields(
          bookJson,
          ruleExplore,
          baseUrl: baseUrl,
          source: source,
        );
        book['bookUrl'] = _resolveJsonUrl(book['bookUrl'], baseUrl);
        book['coverUrl'] = _resolveJsonUrl(book['coverUrl'], baseUrl);

        // 只添加有效的书籍
        if (book['name'] != null && book['name'].toString().isNotEmpty) {
          books.add(book);
          debugPrint(
            '[RULE_EXECUTOR_DEBUG] 单对象添加成功: ${book['name']} by ${book['author']}',
          );
        } else {
          debugPrint('[RULE_EXECUTOR_DEBUG] 单对象name为空，跳过');
        }
      }
    }

    developer.log(
      '[RULE_EXECUTOR] Parsed ${books.length} valid books from JSON',
      name: 'LegadoRuleExecutor',
    );
    debugPrint('[RULE_EXECUTOR_DEBUG] === 解析完成，共 ${books.length} 本有效书籍 ===');

    return books;
  }

  String _stringifyJsonFieldValue(dynamic value) {
    if (value == null) return '';
    if (value is String || value is num || value is bool) {
      return value.toString();
    }
    return jsonEncode(value);
  }

  String? _executeJsonPathFieldValue(
    String jsonString,
    String jsonPath, {
    bool asStringList = false,
  }) {
    final rawResults = _jsonPathParser.executeJsonPathRaw(jsonString, jsonPath);
    if (rawResults is! List) {
      return rawResults == null ? null : _stringifyJsonFieldValue(rawResults);
    }
    if (rawResults.isEmpty) return null;

    final values = rawResults.length == 1 && rawResults.first is List
        ? rawResults.first as List
        : rawResults;
    if (values.isEmpty) return '';
    return values.map(_stringifyJsonFieldValue).join(asStringList ? ',' : '\n');
  }

  Future<Map<String, dynamic>> _extractJsonBookFields(
    String jsonString,
    Map<String, dynamic> rules, {
    required String baseUrl,
    BookSource? source,
  }) async {
    Future<String?> extract(String field, {bool asStringList = false}) =>
        _extractFieldFromJson(
          jsonString,
          rules[field],
          baseUrl: baseUrl,
          source: source,
          asStringList: asStringList,
        );

    return {
      'name': await extract('name'),
      'author': await extract('author'),
      'bookUrl': await extract('bookUrl'),
      'coverUrl': await extract('coverUrl'),
      'intro': await extract('intro'),
      'kind': await extract('kind', asStringList: true),
      'wordCount': await extract('wordCount'),
      'lastChapter': await extract('lastChapter'),
    };
  }

  /// 从JSON对象中提取字段
  /// 支持模板变量格式：{{$.xxx}} 和 {$.xxx}（Legado 兼容）
  /// 支持 {{java.xxx}} 和一般 JavaScript 表达式模板
  Future<String?> _extractFieldFromJson(
    String jsonString,
    dynamic fieldRule, {
    String? baseUrl,
    BookSource? source,
    bool asStringList = false,
  }) async {
    if (fieldRule == null) return null;

    var rule = fieldRule.toString();
    if (rule.isEmpty) return null;

    try {
      if (_containsSharedVariableReference(rule)) {
        if (rule.contains('<js>')) {
          rule = _ruleAnalyzer!.replaceVariableReferences(rule);
        } else {
          final result = await _ruleAnalyzer!.analyze(rule, jsonString);
          return _stringifyRuleResult(result);
        }
      }

      final putRule = _parsePutRule(
        rule,
        implicitValueRule: rule.split('##').first.trim(),
      );
      rule = putRule.rule;
      if (putRule.assignments.isNotEmpty) {
        final analyzer = _ruleAnalyzer;
        if (analyzer == null) {
          developer.log(
            '[RULE_EXECUTOR] @put operator detected but RuleAnalyzer not available',
            name: 'LegadoRuleExecutor',
          );
        } else {
          for (final assignment in putRule.assignments) {
            final value = _jsonPathParser.executeJsonPathSingle(
              jsonString,
              _stripJsonModePrefix(assignment.valueRule),
            );
            if (value == null) continue;
            analyzer.putVariable(assignment.key, value);
            developer.log(
              '[RULE_EXECUTOR] Stored variable: ${assignment.key} = $value',
              name: 'LegadoRuleExecutor',
            );
          }
        }
      }

      // 处理文本清理规则（##）
      String? cleanRule;
      String selectorRule = rule;

      if (rule.contains('##')) {
        final parts = rule.split('##');
        selectorRule = parts[0].trim();
        cleanRule = '##${parts.sublist(1).join('##')}';
      }
      selectorRule = _stripJsonModePrefix(selectorRule);

      final combinationSplitter = AnalyzeRuleAnalyzer(selectorRule);
      final combinationParts = combinationSplitter.splitRule([
        '&&',
        '||',
        '%%',
      ]);
      if (combinationParts.length > 1 &&
          combinationSplitter.elementsType == '&&') {
        final results = <String>[];
        for (final part in combinationParts) {
          final fullPart = cleanRule != null ? '$part$cleanRule' : part;
          final value = await _extractFieldFromJson(
            jsonString,
            fullPart,
            baseUrl: baseUrl,
            source: source,
            asStringList: asStringList,
          );
          if (value != null && value.isNotEmpty) results.add(value);
        }
        return results.isNotEmpty
            ? results.join(asStringList ? ',' : ' ')
            : null;
      }

      if (combinationParts.length > 1 &&
          combinationSplitter.elementsType == '||') {
        for (final part in combinationParts) {
          final normalizedPart = _stripJsonModePrefix(part);
          if (_isPlainJsonPathRule(normalizedPart) &&
              !_hasNonEmptyJsonPathResults(jsonString, normalizedPart)) {
            continue;
          }
          final fullPart = cleanRule != null
              ? '$normalizedPart$cleanRule'
              : normalizedPart;
          final value = await _extractFieldFromJson(
            jsonString,
            fullPart,
            baseUrl: baseUrl,
            source: source,
            asStringList: asStringList,
          );
          if (value != null && value.isNotEmpty) return value;
        }
        return null;
      }

      if (combinationParts.length > 1 &&
          combinationSplitter.elementsType == '%%') {
        final resultLists = <List<String>>[];
        final separator = asStringList ? ',' : '\n';
        for (final part in combinationParts) {
          final fullPart = cleanRule != null ? '$part$cleanRule' : part;
          final value = await _extractFieldFromJson(
            jsonString,
            fullPart,
            baseUrl: baseUrl,
            source: source,
            asStringList: asStringList,
          );
          if (value != null && value.isNotEmpty) {
            resultLists.add(value.split(separator));
          }
        }
        final interleaved = _interleaveRuleResults(resultLists);
        return interleaved.isNotEmpty ? interleaved.join(separator) : null;
      }

      final mainRule = selectorRule;

      String? result;

      // 检查是否包含 <js>...</js> 标签
      // 格式示例：$.bid<js>java.put('bid',result);'http://xxx/'+result</js>
      if (mainRule.contains('<js>') && mainRule.contains('</js>')) {
        result = await _executeJsRuleForJson(
          jsonString,
          mainRule,
          baseUrl: baseUrl,
          source: source,
        );
      }
      // 如果规则是纯JSONPath（以$.开头且不包含模板变量）
      else if ((mainRule.startsWith(r'$.') || mainRule.startsWith(r'$[')) &&
          !mainRule.contains('{{') &&
          !mainRule.contains(r'{$.')) {
        result = _executeJsonPathFieldValue(
          jsonString,
          mainRule,
          asStringList: asStringList,
        );
      }
      // 如果规则包含模板变量（{{...}} 或 {$.xxx}）
      else if (mainRule.contains('{{') || mainRule.contains(r'{$.')) {
        result = await _replaceTemplateVariables(
          jsonString,
          mainRule,
          baseUrl: baseUrl,
          source: source,
        );
      }
      // 兼容 ${key} 模板变量（部分书源使用 JS 模板字符串风格）
      else if (mainRule.contains(r'${')) {
        result = _replaceDollarTemplateVariables(jsonString, mainRule);
      }
      // 关键修复：如果规则是简单字段名（不含 $. 前缀和特殊字符），尝试作为 JSONPath 解析
      // Legado 原版支持 bookName、author 等简单字段名规则，实际会被解析为 $.bookName
      // 检测方式：只包含字母、数字、下划线、点号的简单标识符
      else if (_isSimpleFieldName(mainRule)) {
        // 将简单字段名转换为 JSONPath 格式
        result = _executeJsonPathFieldValue(
          jsonString,
          mainRule,
          asStringList: asStringList,
        );
        developer.log(
          '[RULE_EXECUTOR] Converted simple field name "$mainRule" to JSONPath, result: $result',
          name: 'LegadoRuleExecutor',
        );
      }
      // 否则直接返回规则作为静态值（例如固定文本）
      else {
        result = mainRule;
      }

      // 应用文本清理
      return _applyCleanRule(result, cleanRule);
    } catch (e) {
      developer.log(
        '[RULE_EXECUTOR] Error extracting JSON field with rule: $rule',
        name: 'LegadoRuleExecutor',
        error: e,
      );
      return null;
    }
  }

  /// 执行包含 `<js>` 标签的 JSON 规则
  ///
  /// 规则格式：`$.jsonPath<js>JavaScript代码</js>`
  /// 示例：`$.bid<js>java.put('bid',result);'http://xxx/'+result</js>`
  ///
  /// 执行流程：
  /// 1. 分离 JSONPath 部分和 JavaScript 部分
  /// 2. 先执行 JSONPath 获取初始值（作为 result 变量传入 JS）
  /// 3. 执行 JavaScript 代码，返回结果
  Future<String?> _executeJsRuleForJson(
    String jsonString,
    String ruleStr, {
    String? baseUrl,
    BookSource? source,
  }) async {
    developer.log(
      '[RULE_EXECUTOR] Executing JS rule for JSON: ${ruleStr.length > 100 ? '${ruleStr.substring(0, 100)}...' : ruleStr}',
      name: 'LegadoRuleExecutor',
    );

    try {
      // 1. 分离 JSONPath 部分和 JS 部分
      final jsStart = ruleStr.indexOf('<js>');
      final jsEnd = ruleStr.indexOf('</js>');

      if (jsStart == -1 || jsEnd == -1 || jsEnd <= jsStart) {
        developer.log(
          '[RULE_EXECUTOR] Invalid JS rule format: $ruleStr',
          name: 'LegadoRuleExecutor',
          level: 800,
        );
        return null;
      }

      final jsonPathPart = ruleStr.substring(0, jsStart).trim();
      final jsPart = ruleStr.substring(jsStart, jsEnd + 5); // 包含 <js>...</js>

      developer.log(
        '[RULE_EXECUTOR] JSONPath part: $jsonPathPart',
        name: 'LegadoRuleExecutor',
      );
      developer.log(
        '[RULE_EXECUTOR] JS part: ${jsPart.length > 80 ? '${jsPart.substring(0, 80)}...' : jsPart}',
        name: 'LegadoRuleExecutor',
      );

      // 2. 执行 JSONPath 获取初始结果
      String? initialResult;
      if (jsonPathPart.isNotEmpty) {
        // 支持 $.xxx 格式和简单字段名
        if (jsonPathPart.startsWith('\$.') ||
            _isSimpleFieldName(jsonPathPart)) {
          initialResult = _jsonPathParser.executeJsonPathSingle(
            jsonString,
            jsonPathPart,
          );
        } else {
          // 如果不是 JSONPath，尝试作为模板处理
          initialResult = await _replaceTemplateVariables(
            jsonString,
            jsonPathPart,
            baseUrl: baseUrl,
            source: source,
          );
        }
      }

      developer.log(
        '[RULE_EXECUTOR] Initial result from JSONPath: $initialResult',
        name: 'LegadoRuleExecutor',
      );

      // 3. 构建 RuleContext 并执行 JavaScript
      final context = _createJsonTemplateContext(
        jsonString,
        baseUrl: baseUrl,
        source: source,
        resultOverride: initialResult ?? '',
      );

      final jsResult = await _jsExecutor.execute(jsPart, context);

      developer.log(
        '[RULE_EXECUTOR] JS execution result: $jsResult',
        name: 'LegadoRuleExecutor',
      );

      return jsResult?.toString();
    } catch (e, stackTrace) {
      developer.log(
        '[RULE_EXECUTOR] Error executing JS rule for JSON: $e',
        name: 'LegadoRuleExecutor',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  RuleContext _createJsonTemplateContext(
    String jsonString, {
    String? baseUrl,
    BookSource? source,
    String? resultOverride,
  }) {
    final customVariables = <String, dynamic>{};
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is Map) {
        final currentBook = Map<String, dynamic>.from(decoded);
        customVariables['book'] = currentBook;
        final currentChapter = currentBook['chapter'];
        if (currentChapter is Map) {
          customVariables['chapter'] = Map<String, dynamic>.from(
            currentChapter,
          );
        }
      }
    } catch (_) {
      // The current JSON item may be a scalar template input.
    }

    return RuleContext(
      result: resultOverride ?? jsonString,
      baseUrl: baseUrl,
      source: source ?? _currentSource,
      src: jsonString,
      customVariables: customVariables.isEmpty ? null : customVariables,
    );
  }

  String _stringifyJavaScriptTemplateResult(dynamic value) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is double && value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    if (value is List) {
      return value.map(_stringifyJavaScriptTemplateResult).join(',');
    }
    if (value is Map) return '[object Object]';
    return value.toString();
  }

  List<BalancedTemplate> _findDoubleBraceTemplates(String text) =>
      BalancedTemplateScanner.find(text);

  /// 替换模板变量（异步版本，用于JSON字段提取）
  /// 支持格式:
  /// - {{$.fieldName}} - 双花括号格式（标准格式）
  /// - {$.fieldName} - 单花括号格式（Legado 兼容格式）
  /// - {{java.xxx}} - JavaScript 模板（如 java.getString, java.timeFormat）
  /// - {{expression}} - 通用 JavaScript 表达式
  /// - 支持模板内 || 运算符，如 {{$.field1||$.field2}}
  Future<String> _replaceTemplateVariables(
    String jsonString,
    String template, {
    String? baseUrl,
    BookSource? source,
  }) async {
    // 快速路径：如果模板不包含 {{ 或 {$. 则直接返回
    if (!template.contains('{{') && !template.contains(r'{$.')) {
      return template;
    }

    var result = template;

    // 1. 先处理双花括号格式 {{...}}
    final doubleMatches = _findDoubleBraceTemplates(result);

    // Legacy evaluates SourceRule template tokens from right to left.
    for (final match in doubleMatches.reversed) {
      final content = match.expression.trim();

      // 1a. 处理 {{java.xxx}} JavaScript 模板
      // 例如：{{java.getString('$.isfinish')=='true'?'已完结':'连载中'}}
      //       {{java.timeFormat(java.getString('$.lastUpdatetime')*1000)}}
      if (content.contains('java.')) {
        developer.log(
          '[RULE_EXECUTOR] Processing JavaScript template: ${content.length > 100 ? '${content.substring(0, 100)}...' : content}',
          name: 'LegadoRuleExecutor',
        );

        try {
          // 准备 JS 上下文：result 变量需要设置为 JSON 字符串
          // java.getString 等方法依赖全局 result 变量
          final resultForJs = jsonEncode(jsonString);

          // 构建 JavaScript 代码
          final jsCode =
              '''
result = $resultForJs;
$content
''';

          // 执行 JavaScript
          final context = _createJsonTemplateContext(
            jsonString,
            baseUrl: baseUrl,
            source: source,
          );

          final jsResult = await _jsExecutor.execute(jsCode, context);
          final replacement = _stringifyJavaScriptTemplateResult(jsResult);
          developer.log(
            '[RULE_EXECUTOR] JavaScript template result: ${replacement.length > 50 ? '${replacement.substring(0, 50)}...' : replacement}',
            name: 'LegadoRuleExecutor',
          );

          result = result.replaceRange(match.start, match.end, replacement);
        } catch (e) {
          developer.log(
            '[RULE_EXECUTOR] Error executing JavaScript template: $content, error: $e',
            name: 'LegadoRuleExecutor',
            error: e,
          );
          // 执行失败时替换为空字符串
          result = result.replaceRange(match.start, match.end, '');
        }
        continue; // 继续处理下一个模板
      }

      // 1b. 如果是JSONPath表达式（以$.开头）
      final jsonPathContent = _stripJsonModePrefix(content);
      if (jsonPathContent.startsWith(r'$.') ||
          jsonPathContent.startsWith(r'$[')) {
        String? value;

        // 支持模板内 || 运算符，如 {{$.cateFineName||$.categoryName}}
        // 对齐 RuleAnalyzer._replaceJsonPathTemplates 的行为
        if (jsonPathContent.contains('||')) {
          final alternatives = jsonPathContent.split('||');
          for (final alt in alternatives) {
            final trimmedAlt = _stripJsonModePrefix(alt.trim());
            try {
              value = _jsonPathParser.executeJsonPathSingle(
                jsonString,
                trimmedAlt,
              );
              if (value != null && value.isNotEmpty) {
                developer.log(
                  '[RULE_EXECUTOR] Template || operator: $trimmedAlt = $value (from ${alternatives.length} alternatives)',
                  name: 'LegadoRuleExecutor',
                );
                break; // 找到有效值，停止尝试
              }
            } catch (e) {
              // 继续尝试下一个备选
            }
          }
        } else {
          // 没有 || 运算符，直接执行
          try {
            value = _jsonPathParser.executeJsonPathSingle(
              jsonString,
              jsonPathContent,
            );
          } catch (e) {
            developer.log(
              '[RULE_EXECUTOR] Error evaluating JSONPath in double-brace template: $content',
              name: 'LegadoRuleExecutor',
              error: e,
            );
          }
        }

        if (value != null) {
          result = result.replaceRange(match.start, match.end, value);
        } else {
          // 没有找到有效值时，替换为空字符串
          result = result.replaceRange(match.start, match.end, '');
        }
      } else if (content.startsWith('@') || content.startsWith('//')) {
        dynamic ruleResult;
        if (_ruleAnalyzer != null) {
          ruleResult = await _ruleAnalyzer!.analyze(
            content,
            jsonString,
            baseUrl: baseUrl,
          );
        }
        result = result.replaceRange(
          match.start,
          match.end,
          _stringifyRuleResult(ruleResult) ?? '',
        );
      } else {
        try {
          final jsResult = await _jsExecutor.evaluate(
            content,
            _createJsonTemplateContext(
              jsonString,
              baseUrl: baseUrl,
              source: source,
            ),
          );
          result = result.replaceRange(
            match.start,
            match.end,
            _stringifyJavaScriptTemplateResult(jsResult),
          );
        } catch (e, stackTrace) {
          developer.log(
            '[RULE_EXECUTOR] Error evaluating JavaScript template: $content',
            name: 'LegadoRuleExecutor',
            error: e,
            stackTrace: stackTrace,
          );
          result = result.replaceRange(match.start, match.end, '');
        }
      }
    }

    // 2. 再处理单花括号格式 {$.xxx}（Legado 兼容）
    // 使用平衡括号匹配，支持嵌套如 {$.data[0].name}
    result = _replaceSingleBraceJsonPath(jsonString, result);

    return result;
  }

  /// 处理单花括号 {$.xxx} 格式的 JSONPath 模板（Legado 兼容）
  ///
  /// 使用平衡括号匹配算法，支持嵌套括号如 {$.data[0].items[1].name}
  /// 支持模板内 || 运算符，如 {$.cateFineName||$.categoryName}
  /// 参考 Legado 原版 RuleAnalyzer.kt 的 innerRule 方法
  String _replaceSingleBraceJsonPath(String jsonString, String text) {
    final result = StringBuffer();
    var pos = 0;
    var lastEnd = 0;

    while (pos < text.length) {
      // 查找 {$. 开始标记
      final startIdx = text.indexOf(r'{$.', pos);
      if (startIdx == -1) {
        break;
      }

      // 检查是否是双花括号（已经处理过），跳过
      if (startIdx > 0 && text[startIdx - 1] == '{') {
        pos = startIdx + 1;
        continue;
      }

      // 使用平衡括号匹配找到结束位置
      final endIdx = _findBalancedBrace(text, startIdx);
      if (endIdx == -1) {
        // 没有找到匹配的右括号，跳过
        pos = startIdx + 1;
        continue;
      }

      // 提取 JSONPath 表达式（不包括外层花括号）
      final jsonPathExpr = text.substring(startIdx + 1, endIdx);

      // 执行 JSONPath 查询，支持 || 运算符
      String? value;

      if (jsonPathExpr.contains('||')) {
        // 支持模板内 || 运算符，如 {$.cateFineName||$.categoryName}
        final alternatives = jsonPathExpr.split('||');
        for (final alt in alternatives) {
          final trimmedAlt = alt.trim();
          try {
            value = _jsonPathParser.executeJsonPathSingle(
              jsonString,
              trimmedAlt,
            );
            if (value != null && value.isNotEmpty) {
              developer.log(
                '[RULE_EXECUTOR] Single-brace template || operator: $trimmedAlt = $value',
                name: 'LegadoRuleExecutor',
              );
              break; // 找到有效值，停止尝试
            }
          } catch (e) {
            // 继续尝试下一个备选
          }
        }
      } else {
        // 没有 || 运算符，直接执行
        try {
          value = _jsonPathParser.executeJsonPathSingle(
            jsonString,
            jsonPathExpr,
          );
        } catch (e) {
          developer.log(
            '[RULE_EXECUTOR] Error evaluating single-brace JSONPath: $jsonPathExpr',
            name: 'LegadoRuleExecutor',
            error: e,
          );
        }
      }

      // 添加匹配前的内容
      result.write(text.substring(lastEnd, startIdx));

      // 添加替换后的值（没有找到值时替换为空字符串）
      if (value != null) {
        result.write(value);
      }

      lastEnd = endIdx + 1;
      pos = endIdx + 1;
    }

    // 添加剩余内容
    if (lastEnd < text.length) {
      result.write(text.substring(lastEnd));
    }

    return lastEnd > 0 ? result.toString() : text;
  }

  /// 处理 ${...} 模板变量（兼容部分书源的 JS 模板字符串风格）
  ///
  /// 规则示例：
  /// - https://example.com/book?bid=${id}
  /// - https://example.com/book?bid=${$.id}
  /// - https://example.com/book?bid=${id||bookId}
  String _replaceDollarTemplateVariables(String jsonString, String template) {
    final pattern = RegExp(r'\$\{([^}]+)\}');
    if (!pattern.hasMatch(template)) return template;

    bool replaced = false;
    final replacedText = template.replaceAllMapped(pattern, (match) {
      final raw = match.group(1)?.trim() ?? '';
      if (raw.isEmpty) {
        replaced = true;
        return '';
      }

      final alternatives = raw.split('||');
      for (final alt in alternatives) {
        final expr = alt.trim();
        if (expr.isEmpty) continue;

        String jsonPath;
        if (expr.startsWith(r'$.') || expr.startsWith(r'$..')) {
          jsonPath = expr;
        } else {
          jsonPath = '\$.$expr';
        }

        try {
          final value = _jsonPathParser.executeJsonPathSingle(
            jsonString,
            jsonPath,
          );
          if (value != null && value.toString().isNotEmpty) {
            replaced = true;
            return value.toString();
          }
        } catch (_) {
          // 忽略解析错误，继续尝试下一个备选
        }

        if (_ruleAnalyzer != null) {
          final stored = _ruleAnalyzer!.getVariable(expr);
          if (stored != null && stored.isNotEmpty) {
            replaced = true;
            return stored;
          }
        }
      }

      replaced = true;
      return '';
    });

    if (!replaced) return template;

    // 清理 JS 模板字符串遗留的反引号
    var cleaned = replacedText.replaceAll('`', '');

    // 若存在无效的 url,{options} 结构，去除 options 部分
    cleaned = _stripInvalidUrlOptions(cleaned);

    return cleaned;
  }

  String _stripInvalidUrlOptions(String text) {
    final idx = text.lastIndexOf(',{');
    if (idx == -1) return text;
    final optionsPart = text.substring(idx + 1); // 从 '{' 开始
    if (!_hasBalancedBraces(optionsPart)) {
      return text.substring(0, idx).trim();
    }
    return text;
  }

  bool _hasBalancedBraces(String input) {
    int depth = 0;
    for (int i = 0; i < input.length; i++) {
      final char = input[i];
      if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth < 0) return false;
      }
    }
    return depth == 0;
  }

  List<int> _findTopLevelPutMarkers(String source) {
    const marker = '@put:';
    final normalized = source.toLowerCase();
    final indexes = <int>[];
    String? quote;
    var escaped = false;
    var braceDepth = 0;
    var bracketDepth = 0;
    var parenthesisDepth = 0;

    for (var index = 0; index < source.length; index++) {
      final char = source[index];
      if (quote != null) {
        if (escaped) {
          escaped = false;
        } else if (char.codeUnitAt(0) == 92) {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == "'" || char == '"') {
        quote = char;
      } else if (char == '{') {
        braceDepth++;
      } else if (char == '}') {
        if (braceDepth > 0) braceDepth--;
      } else if (char == '[') {
        bracketDepth++;
      } else if (char == ']') {
        if (bracketDepth > 0) bracketDepth--;
      } else if (char == '(') {
        parenthesisDepth++;
      } else if (char == ')') {
        if (parenthesisDepth > 0) parenthesisDepth--;
      } else if (braceDepth == 0 &&
          bracketDepth == 0 &&
          parenthesisDepth == 0 &&
          normalized.startsWith(marker, index)) {
        indexes.add(index);
        index += marker.length - 1;
      }
    }
    return indexes;
  }

  ({String rule, List<({String key, String valueRule})> assignments})
  _parsePutRule(String source, {String? implicitValueRule}) {
    final indexes = _findTopLevelPutMarkers(source);
    if (indexes.isEmpty) return (rule: source, assignments: []);

    final mainRule = source.substring(0, indexes.first).trim();
    final assignments = <({String key, String valueRule})>[];
    for (var index = 0; index < indexes.length; index++) {
      final contentStart = indexes[index] + '@put:'.length;
      final contentEnd = index + 1 < indexes.length
          ? indexes[index + 1]
          : source.length;
      var putContent = source.substring(contentStart, contentEnd).trim();
      if (putContent.startsWith('{') && putContent.endsWith('}')) {
        putContent = putContent.substring(1, putContent.length - 1).trim();
      }
      if (putContent.isEmpty) continue;

      for (final assignment in AnalyzeRuleAnalyzer(
        putContent,
      ).splitRule([','])) {
        final trimmed = assignment.trim();
        if (trimmed.isEmpty) continue;
        final separator = trimmed.indexOf(':');
        final key = (separator < 0 ? trimmed : trimmed.substring(0, separator))
            .trim();
        final valueRule = separator < 0
            ? implicitValueRule ?? mainRule
            : trimmed.substring(separator + 1).trim();
        if (key.isEmpty || valueRule.isEmpty) continue;
        assignments.add((key: key, valueRule: valueRule));
      }
    }
    return (rule: mainRule, assignments: assignments);
  }

  /// 查找与起始位置 { 匹配的 } 位置（支持嵌套括号）
  int _findBalancedBrace(String text, int start) {
    if (start >= text.length || text[start] != '{') {
      return -1;
    }

    var depth = 0;
    for (var i = start; i < text.length; i++) {
      final char = text[i];
      if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth == 0) {
          return i;
        }
      }
    }

    return -1; // 没有找到匹配的右括号
  }

  /// 从规则获取元素列表
  List<dom.Element> _getElementsFromRule(dom.Element? root, String rule) {
    if (root == null) return [];
    final normalized = rule.trim();
    const xpathPrefix = '@xpath:';
    final explicitXPath = normalized.toLowerCase().startsWith(xpathPrefix);
    final xpathRule = explicitXPath
        ? normalized.substring(xpathPrefix.length).trim()
        : normalized;
    if (explicitXPath || xpathRule.startsWith('/')) {
      final xpathContext =
          xpathRule.startsWith('/') && !xpathRule.startsWith('//')
          ? root.outerHtml
          : root;
      final result = EnhancedXPathParser.executeXPath(xpathRule, xpathContext);
      if (result is dom.Element) return [result];
      if (result is List) return result.whereType<dom.Element>().toList();
      return [];
    }
    return _cssParser.selectElements(root, rule);
  }

  /// 提取字段值（增强版，支持JS/XPath/JSONPath）
  Future<String?> _extractField(
    dom.Element element,
    dynamic fieldRule,
    String baseUrl,
  ) async {
    if (fieldRule == null) return null;

    var rule = fieldRule.toString();
    if (rule.isEmpty) return null;

    try {
      if (_containsSharedVariableReference(rule)) {
        if (rule.contains('<js>')) {
          rule = _ruleAnalyzer!.replaceVariableReferences(rule);
        } else {
          final result = await _ruleAnalyzer!.analyze(
            rule,
            element,
            baseUrl: baseUrl,
          );
          return _stringifyRuleResult(result);
        }
      }

      final splitter = AnalyzeRuleAnalyzer(rule);
      final parts = splitter.splitRule(['&&', '||', '%%']);
      if (parts.length > 1 && splitter.elementsType == '&&') {
        final results = <String>[];
        for (final part in parts) {
          final value = await _extractField(element, part, baseUrl);
          if (value != null && value.isNotEmpty) results.add(value);
        }
        return results.join(' ');
      }

      if (parts.length > 1 && splitter.elementsType == '||') {
        for (final part in parts) {
          final value = await _extractField(element, part, baseUrl);
          if (value != null && value.isNotEmpty) return value;
        }
        return null;
      }

      if (parts.length > 1 && splitter.elementsType == '%%') {
        final resultLists = <List<String>>[];
        for (final part in parts) {
          final value = await _extractField(element, part, baseUrl);
          if (value != null && value.isNotEmpty) {
            resultLists.add(value.split('\n'));
          }
        }
        final interleaved = _interleaveRuleResults(resultLists);
        return interleaved.isNotEmpty ? interleaved.join('\n') : null;
      }

      final putRule = _parsePutRule(rule);
      rule = putRule.rule;
      if (putRule.assignments.isNotEmpty) {
        final analyzer = _ruleAnalyzer;
        if (analyzer == null) {
          developer.log(
            '[RULE_EXECUTOR] @put operator detected but RuleAnalyzer not available',
            name: 'LegadoRuleExecutor',
          );
        } else {
          for (final assignment in putRule.assignments) {
            try {
              final value = await _extractField(
                element,
                assignment.valueRule,
                baseUrl,
              );
              if (value == null) continue;
              analyzer.putVariable(assignment.key, value);
              developer.log(
                '[RULE_EXECUTOR] Stored HTML variable: ${assignment.key} = $value',
                name: 'LegadoRuleExecutor',
              );
            } catch (e) {
              developer.log(
                '[RULE_EXECUTOR] Error processing HTML @put: $e',
                name: 'LegadoRuleExecutor',
                error: e,
              );
            }
          }
        }
      }

      return await _extractSingleField(element, rule, baseUrl);
    } catch (e) {
      developer.log(
        '[RULE_EXECUTOR] Error extracting field with rule: $rule',
        name: 'LegadoRuleExecutor',
        error: e,
      );
      return null;
    }
  }

  /// 提取单个字段值（支持CSS/JS/XPath/JSONPath）
  Future<String?> _extractSingleField(
    dom.Element element,
    String rule,
    String baseUrl,
  ) async {
    // 处理文本清理规则（##）
    String? cleanRule;
    String selectorRule = rule;

    if (rule.contains('##')) {
      final parts = rule.split('##');
      selectorRule = parts[0].trim();
      cleanRule = '##${parts.sublist(1).join('##')}';
    }

    // 1. 检查是否包含JavaScript
    if (selectorRule.contains('<js>') && selectorRule.contains('</js>')) {
      return await _executeJsRule(element, selectorRule, baseUrl, cleanRule);
    }

    final lowerSelectorRule = selectorRule.toLowerCase();
    if (lowerSelectorRule.startsWith('@xpath:')) {
      return _executeXPathRule(
        element,
        selectorRule.substring(7).trim(),
        cleanRule,
        baseUrl,
      );
    }
    if (selectorRule.startsWith('//') ||
        selectorRule.startsWith('/') ||
        selectorRule.startsWith('./')) {
      return _executeXPathRule(element, selectorRule, cleanRule, baseUrl);
    }

    // 3. 检查是否是JSONPath（以 $. 开头）
    if (selectorRule.startsWith('\$.')) {
      return _executeJsonPathRule(element, selectorRule, cleanRule);
    }

    // 4. 默认使用CSS选择器
    final results = _cssParser.executeRule(element, selectorRule);
    final result = results.isNotEmpty ? results.first : null;

    // 应用文本清理
    return _applyCleanRule(result, cleanRule);
  }

  /// 执行包含JavaScript的规则
  Future<String?> _executeJsRule(
    dom.Element element,
    String ruleStr,
    String baseUrl,
    String? cleanRule,
  ) async {
    developer.log(
      '[RULE_EXECUTOR] Executing JS rule',
      name: 'LegadoRuleExecutor',
    );

    // 1. 分离CSS部分和JS部分
    final jsStart = ruleStr.indexOf('<js>');
    final cssPart = ruleStr.substring(0, jsStart).trim();
    final jsPart = ruleStr.substring(jsStart);

    // 2. 先执行CSS规则获取初始结果
    String? initialResult;
    if (cssPart.isNotEmpty) {
      final results = _cssParser.executeRule(element, cssPart);
      initialResult = results.isNotEmpty ? results.first : '';
    } else {
      initialResult = element.text;
    }

    // 3. 构建 RuleContext 并执行JavaScript
    try {
      final context = RuleContext(
        result: initialResult,
        baseUrl: baseUrl,
        source: _currentSource,
        src: element.outerHtml, // Pass element HTML as src
      );

      final jsResult = await _jsExecutor.execute(jsPart, context);

      // 应用清理规则
      return _applyCleanRule(jsResult?.toString(), cleanRule);
    } catch (e) {
      developer.log(
        '[RULE_EXECUTOR] JS execution error: $e',
        name: 'LegadoRuleExecutor',
        error: e,
      );
      // Return initial result on error
      return _applyCleanRule(initialResult, cleanRule);
    }
  }

  /// 执行XPath规则
  String? _executeXPathRule(
    dom.Element element,
    String xpath,
    String? cleanRule,
    String baseUrl,
  ) {
    developer.log(
      '[RULE_EXECUTOR] Executing XPath rule: $xpath',
      name: 'LegadoRuleExecutor',
    );

    // Run XPath against the selected element first to preserve relative axes.
    dynamic xpathResult = EnhancedXPathParser.executeXPath(
      xpath,
      element,
      baseUrl: baseUrl,
    );
    final isAbsoluteDocumentPath =
        xpath.startsWith('/') &&
        !xpath.startsWith('//') &&
        !xpath.startsWith('./');
    final hasNoResult =
        xpathResult == null ||
        (xpathResult is List && xpathResult.isEmpty) ||
        (xpathResult is String && xpathResult.isEmpty);
    if (isAbsoluteDocumentPath && hasNoResult) {
      xpathResult = EnhancedXPathParser.executeXPath(
        xpath,
        element.outerHtml,
        baseUrl: baseUrl,
      );
    }

    String? result;
    if (xpathResult is List) {
      final values = xpathResult
          .map(
            (item) =>
                item is dom.Element ? item.text.trim() : item.toString().trim(),
          )
          .where((value) => value.isNotEmpty)
          .toList();
      result = values.join('\n');
    } else if (xpathResult is String) {
      result = xpathResult;
    }

    return _applyCleanRule(result, cleanRule);
  }

  /// 执行JSONPath规则
  String? _executeJsonPathRule(
    dom.Element element,
    String jsonPath,
    String? cleanRule,
  ) {
    developer.log(
      '[RULE_EXECUTOR] Executing JSONPath rule: $jsonPath',
      name: 'LegadoRuleExecutor',
    );

    // 假设元素内容是JSON
    final jsonString = element.text;
    final result = _jsonPathParser.executeJsonPathSingle(jsonString, jsonPath);

    return _applyCleanRule(result, cleanRule);
  }

  /// 应用文本清理规则
  String? _applyCleanRule(String? text, String? cleanRule) {
    if (text == null || text.isEmpty || cleanRule == null) {
      return text;
    }

    return _cssParser.cleanText(text, cleanRule);
  }
}
