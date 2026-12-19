import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'package:legado_ios/apis/network/network_service.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/apis/source/rule_parsers/legado_rule_executor.dart';
import 'package:html/parser.dart' show parse;
import 'package:html/dom.dart' as dom;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/logger.dart';

/// Rule execution result
class RuleExecutionResult {
  final bool success;
  final dynamic result;
  final String? error;
  final Duration executionTime;
  final Map<String, dynamic>? debugInfo;

  RuleExecutionResult({
    required this.success,
    this.result,
    this.error,
    required this.executionTime,
    this.debugInfo,
  });

  Map<String, dynamic> toJson() => {
    'success': success,
    'result': result,
    'error': error,
    'executionTime': executionTime.inMilliseconds,
    'debugInfo': debugInfo,
  };
}

/// Rule type for different parsing scenarios
enum RuleType { search, bookInfo, toc, content, explore, custom }

/// Rule execution context
class RuleExecutionContext {
  final String html;
  final String baseUrl;
  final Map<String, dynamic> variables;
  final Map<String, String> headers;
  final RuleType ruleType;
  final BookSource? source;

  RuleExecutionContext({
    required this.html,
    required this.baseUrl,
    this.variables = const {},
    this.headers = const {},
    required this.ruleType,
    this.source,
  });
}

/// Optimized JavaScript rule execution engine for book sources
class BookSourceRuleEngine {
  static BookSourceRuleEngine? _instance;

  final JsEngine _jsEngine;
  final RuleAnalyzer _ruleAnalyzer = RuleAnalyzer();
  final LegadoRuleExecutor _legadoRuleExecutor = LegadoRuleExecutor();
  final Map<String, String> _compiledRuleCache = {};
  final Map<String, DateTime> _cacheTimestamps = {};
  static const int _maxCompiledScriptCacheSize = 150;

  /// 检测规则是否需要两阶段执行
  ///
  /// 当 JS 规则中包含 `java.ajax()` 等同步网络调用时，需要使用两阶段执行模式：
  /// - 第一阶段：捕获 JS 中的 HTTP 请求
  /// - Dart：执行请求并缓存响应
  /// - 第二阶段：重新执行 JS，从缓存同步读取响应
  bool _needsTwoPhaseExecution(String rule) {
    final isJsRule =
        rule.startsWith('<js>') ||
        rule.startsWith('@js:') ||
        rule.contains('<js>');
    if (!isJsRule) return false;

    bool containsFunctionCall(String name) {
      final needle = '$name(';
      var index = rule.indexOf(needle);
      while (index != -1) {
        if (index == 0) return true;
        final prev = rule[index - 1];
        if (!RegExp(r'[A-Za-z0-9_$.]').hasMatch(prev)) return true;
        index = rule.indexOf(needle, index + needle.length);
      }
      return false;
    }

    // 注意：本项目的 JS 注入会把 `java.get/java.put` 绑定为变量存取（对齐部分书源写法），
    // 因此这里不要用 `java.get(` / `java.put(` 作为网络调用判定条件，避免误触发两阶段执行。
    return rule.contains('java.ajax') ||
        rule.contains('java.ajaxAll') ||
        rule.contains('java.post(') ||
        rule.contains('java.head(') ||
        containsFunctionCall('ajax');
  }

  /// 两阶段执行的 HTTP 执行器（用于 RuleAnalyzer.analyzeWithTwoPhaseExecution）
  ///
  /// 返回值必须是“响应体字符串”，对齐 `java.ajax()` 的同步语义。
  Future<String> _executeTwoPhaseHttpRequest(
    String url,
    Map<String, dynamic>? options, {
    required String baseUrl,
    required Map<String, String> defaultHeaders,
  }) async {
    final resolvedUrl = _resolveUrlForTwoPhase(url, baseUrl);

    final method = (options?['method'] ?? options?['type'] ?? 'GET')
        .toString()
        .toUpperCase();

    final headers = <String, dynamic>{};
    headers.addAll(defaultHeaders);

    final optHeaders = options?['headers'] ?? options?['header'];
    if (optHeaders is Map) {
      optHeaders.forEach((key, value) {
        if (key == null) return;
        headers[key.toString()] = value;
      });
    }

    final body = options?['body'] ?? options?['data'];

    final response = await NetworkService().request(
      resolvedUrl,
      method: method,
      data: body,
      headers: headers.isEmpty ? null : headers,
      timeout: const Duration(seconds: 5),
    );

    // 即使状态码非 2xx，也尽量返回响应体，避免 JS 侧 JSON.parse 直接空值导致异常信息丢失
    return response.data ?? '';
  }

  String _resolveUrlForTwoPhase(String url, String baseUrl) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    try {
      return Uri.parse(baseUrl).resolve(trimmed).toString();
    } catch (_) {
      return trimmed;
    }
  }

  // Built-in utility functions for rule execution
  @visibleForTesting
  static const String utilityFunctions = ''';
    // Utility functions for book source rules
    var utils = {
      // Text processing utilities
      trim: function(str) {
        return typeof str === 'string' ? str.trim() : '';
      },

      cleanText: function(str) {
        if (typeof str !== 'string') return '';
        return str.replace(/\\s+/g, ' ')
                  .replace(/[\\r\\n\\t]/g, ' ')
                  .trim();
      },

      removeAds: function(str) {
        if (typeof str !== 'string') return '';
        return str.replace(/\\[广告\\]|\\[推广\\]|\\[AD\\]/g, '')
                  .replace(/广告.*?结束/g, '')
                  .trim();
      },

      // URL processing utilities
      absoluteUrl: function(url, baseUrl) {
        if (!url) return '';
        if (url.startsWith('http')) return url;
        if (url.startsWith('//')) return 'http:' + url;
        if (url.startsWith('/')) return baseUrl.replace(/\\/[^/]*\$/, '') + url;
        return baseUrl.replace(/\\/[^/]*\$/, '/') + url;
      },

      // Array utilities
      toArray: function(obj) {
        if (Array.isArray(obj)) return obj;
        if (obj && typeof obj === 'object' && obj.length !== undefined) {
          return Array.prototype.slice.call(obj);
        }
        return obj ? [obj] : [];
      },

      // Safe property access
      safeGet: function(obj, path, defaultValue) {
        if (!obj || !path) return defaultValue;

        var keys = path.split('.');
        var result = obj;

        for (var i = 0; i < keys.length; i++) {
          if (result == null || typeof result !== 'object') {
            return defaultValue;
          }
          result = result[keys[i]];
        }

        return result !== undefined ? result : defaultValue;
      },

      // Type conversion utilities
      toInt: function(value) {
        var num = parseInt(value);
        return isNaN(num) ? 0 : num;
      },

      toFloat: function(value) {
        var num = parseFloat(value);
        return isNaN(num) ? 0.0 : num;
      }
    };

    // Note: DOM manipulation is handled by Dart's RuleAnalyzer, not JavaScript
    // These utilities are kept minimal for JavaScript rules that need basic DOM operations
    var dom = {
      select: function(html, selector) {
        // This is a stub - actual DOM parsing should be done in Dart
        // JavaScript rules should use the result variable which contains parsed data
        console.warn('dom.select() should be avoided in JS rules - use pre-parsed data instead');
        return null;
      },

      selectAll: function(html, selector) {
        console.warn('dom.selectAll() should be avoided in JS rules - use pre-parsed data instead');
        return [];
      },

      text: function(element) {
        if (!element) return '';
        if (typeof element === 'string') return element;
        if (typeof element.text === 'function') return element.text();
        return element.toString();
      },

      attr: function(element, name) {
        if (!element || !name) return '';
        if (typeof element === 'object' && element[name]) return element[name];
        return '';
      }
    };

    // XPath is handled by Dart RuleAnalyzer
    var xpath = {
      select: function(html, expression) {
        console.warn('xpath.select() should be avoided in JS rules - use pre-parsed data instead');
        return [];
      }
    };

    // Regular expression utilities
    var regex = {
      match: function(str, pattern, flags) {
        if (typeof str !== 'string' || !pattern) return null;
        try {
          var re = new RegExp(pattern, flags || '');
          return str.match(re);
        } catch (e) {
          return null;
        }
      },

      replace: function(str, pattern, replacement, flags) {
        if (typeof str !== 'string' || !pattern) return str;
        try {
          var re = new RegExp(pattern, flags || 'g');
          return str.replace(re, replacement || '');
        } catch (e) {
          return str;
        }
      },

      test: function(str, pattern, flags) {
        if (typeof str !== 'string' || !pattern) return false;
        try {
          var re = new RegExp(pattern, flags || '');
          return re.test(str);
        } catch (e) {
          return false;
        }
      }
    };

    // Network utilities - HTTP should be done in Dart, not JavaScript
    var http = {
      get: function(url, options) {
        console.error('http.get() is not supported in JavaScript rules. Use Dart for network requests.');
        throw new Error('HTTP requests must be made in Dart, not JavaScript');
      },
      post: function(url, data, options) {
        console.error('http.post() is not supported in JavaScript rules. Use Dart for network requests.');
        throw new Error('HTTP requests must be made in Dart, not JavaScript');
      }
    };

    // JSON utilities
    var json = {
      parse: function(str) {
        try {
          return JSON.parse(str);
        } catch (e) {
          return null;
        }
      },

      stringify: function(obj, pretty) {
        try {
          return pretty ? JSON.stringify(obj, null, 2) : JSON.stringify(obj);
        } catch (e) {
          return '';
        }
      }
    };
  ''';

  static BookSourceRuleEngine get instance {
    _instance ??= BookSourceRuleEngine.internal(jsEngine: JsEngine.instance);
    return _instance!;
  }

  @visibleForTesting // Allow injecting mock for testing
  static set instance(BookSourceRuleEngine? value) => _instance = value;

  @visibleForTesting
  BookSourceRuleEngine.internal({required JsEngine jsEngine})
    : _jsEngine = jsEngine {
    // 连接 RuleAnalyzer 和 LegadoRuleExecutor，使其可以共享变量
    _legadoRuleExecutor.setRuleAnalyzer(_ruleAnalyzer);
    AppLogger.instance.debug(
      '[BookSourceRuleEngine] RuleAnalyzer实例: ${_ruleAnalyzer.hashCode}',
    );
    _initializeEngine();
  }

  /// 获取规则分析器实例（用于跨组件共享变量）
  RuleAnalyzer get ruleAnalyzer {
    AppLogger.instance.debug(
      '[BookSourceRuleEngine.ruleAnalyzer] 返回实例: ${_ruleAnalyzer.hashCode}',
    );
    return _ruleAnalyzer;
  }

  Future<void> _initializeEngine() async {
    try {
      // Initialize the JS engine with utility functions
      await _jsEngine.evaluate(utilityFunctions);
      AppLogger.instance.debug(
        '[BookSourceRuleEngine] Engine initialized with utility functions',
      );
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceRuleEngine] Failed to initialize engine: $e',
      );
    }
  }

  List<String>? _regexCaptureGroups(dynamic value) {
    if (value is! List ||
        value.isEmpty ||
        value.any((item) => item is! String)) {
      return null;
    }
    return value.cast<String>();
  }

  dom.Element? _elementFromRegexCaptureGroups(List<String> groups) {
    if (groups.isEmpty || groups.first.isEmpty) return null;
    final document = parse(groups.first);
    final body = document.body;
    if (body != null && body.children.isNotEmpty) {
      return body.children.first;
    }
    return document.documentElement;
  }

  String _expandRegexCaptureReferences(String rule, List<String> groups) {
    return _ruleAnalyzer.expandRegexGroupReferences(rule, groups);
  }

  String? _pureRegexCaptureValue(String rule, List<String> groups) {
    final match = RegExp(r'^\$(\d{1,2})$').firstMatch(rule.trim());
    if (match == null) return null;
    final index = int.parse(match.group(1)!);
    return index < groups.length ? groups[index] : null;
  }

  /// Execute search rules
  /// FIXED: Delegate to LegadoRuleExecutor for better JSON/HTML handling
  Future<RuleExecutionResult> executeSearchRule(
    Map<String, dynamic> ruleSearch,
    RuleExecutionContext context,
  ) async {
    final stopwatch = Stopwatch()..start();

    try {
      AppLogger.instance.debug('[BookSourceRuleEngine] Executing search rule');

      // 获取 bookList 规则
      final bookListRule = ruleSearch['bookList'] as String?;
      if (bookListRule == null || bookListRule.isEmpty) {
        AppLogger.instance.error(
          '[BookSourceRuleEngine] ERROR: bookList rule is missing',
        );
        stopwatch.stop();
        return RuleExecutionResult(
          success: false,
          error: 'bookList rule is required',
          executionTime: stopwatch.elapsed,
        );
      }

      // 检测响应类型：JSON 或 HTML
      // 关键修复：只检查内容是否为 JSON，不额外要求规则以 $. 开头
      // Legado 原版行为：JSON 内容会自动使用 JSONPath 解析，即使规则是 data.xxx 格式
      // 参考：AnalyzeRule.kt 中的 isJson 判断逻辑
      final trimmedHtml = context.html.trim();
      final isJson = trimmedHtml.startsWith('{') || trimmedHtml.startsWith('[');

      List<Map<String, dynamic>> parsedBooks;

      if (isJson) {
        // JSON 响应 → 使用 JSONPath 解析
        // 规则可以是 $.data.xxx 或 data.xxx 格式，都支持
        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Detected JSON response, using JSONPath parser',
        );

        final executor = _legadoRuleExecutor;
        parsedBooks = await executor.executeSearchRule(
          context.html,
          context.baseUrl,
          ruleSearch,
          source: context.source,
        );

        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Found ${parsedBooks.length} search results',
        );
      } else {
        // HTML 响应 + CSS/XPath 规则 → 使用原有逻辑
        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Detected HTML response',
        );

        final document = parse(context.html);
        parsedBooks = <Map<String, dynamic>>[];

        final bookElements = bookListRule.trimLeft().startsWith(':')
            ? _ruleAnalyzer.analyzeLegacyAllInOneSync(
                bookListRule,
                document.documentElement,
                allMatches: true,
              )
            : await _ruleAnalyzer.analyze(
                bookListRule,
                document.documentElement,
                baseUrl: context.baseUrl,
              );

        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Found ${bookElements is List ? bookElements.length : 1} book elements',
        );

        // 2. Extract fields from each book element
        final bookList = bookElements is List ? bookElements : [bookElements];
        for (var bookItem in bookList) {
          if (bookItem == null) continue;

          final bookData = <String, dynamic>{};

          // Parse book element HTML
          dom.Element? bookElement;
          final regexCaptureGroups = _regexCaptureGroups(bookItem);
          if (bookItem is dom.Element) {
            bookElement = bookItem;
          } else if (bookItem is String) {
            final bookDoc = parse(bookItem);
            bookElement = bookDoc.documentElement;
          } else if (regexCaptureGroups != null) {
            bookElement = _elementFromRegexCaptureGroups(regexCaptureGroups);
          }

          if (bookElement == null) continue;

          // Extract each field using RuleAnalyzer
          for (final entry in ruleSearch.entries) {
            if (entry.key == 'bookList' || entry.value == null) continue;

            final fieldRule = entry.value.toString();
            if (fieldRule.isEmpty) continue;

            try {
              final captureValue = regexCaptureGroups == null
                  ? null
                  : _pureRegexCaptureValue(fieldRule, regexCaptureGroups);
              if (captureValue != null) {
                if (captureValue.isNotEmpty) {
                  bookData[entry.key] = captureValue;
                }
                continue;
              }

              final expandedFieldRule = regexCaptureGroups == null
                  ? fieldRule
                  : _expandRegexCaptureReferences(
                      fieldRule,
                      regexCaptureGroups,
                    );
              final fieldValue = await _ruleAnalyzer.analyze(
                expandedFieldRule,
                bookElement,
                baseUrl: context.baseUrl,
              );

              // Convert result to string
              // 注意：RuleAnalyzer 在“无匹配”时可能返回空 List，直接 toString() 会变成 "[]"
              // 进而被当作合法字段参与 URL 拼接（例如 /shuku/[]），导致 404。
              String? stringValue;
              if (fieldValue is List) {
                if (fieldValue.isNotEmpty) {
                  stringValue = fieldValue.first?.toString();
                } else {
                  stringValue = null;
                }
              } else if (fieldValue != null) {
                stringValue = fieldValue.toString();
              }
              if ((stringValue == null || stringValue.isEmpty) &&
                  expandedFieldRule != fieldRule) {
                stringValue = expandedFieldRule;
              }

              if (stringValue != null && stringValue.isNotEmpty) {
                bookData[entry.key] = stringValue;
              }
            } catch (e) {
              AppLogger.instance.error(
                '[BookSourceRuleEngine] Error extracting field ${entry.key}: $e',
              );
            }
          }

          if (bookData.isNotEmpty) {
            parsedBooks.add(bookData);
          }
        }

        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Parsed ${parsedBooks.length} books from HTML',
        );
      }

      // 3. Pass parsed books to JavaScript for post-processing
      final script = _getCompiledScript(
        _buildScriptCacheKey('search', ruleSearch),
        () => _buildSearchScript(ruleSearch, context),
      );
      final result = await _executeWithTimeout(script, [
        context.html,
        context.baseUrl,
        ruleSearch,
        parsedBooks,
      ]);

      stopwatch.stop();

      // JavaScript 引擎可能返回 JSON 字符串（特别是在 JavaScriptCore 上对象/数组会被 toString()），尝试解析
      dynamic finalResult = result;
      if (result is String && result.isNotEmpty) {
        try {
          final decoded = jsonDecode(result);
          if (decoded is List) {
            finalResult = decoded;
          }
        } catch (e) {
          AppLogger.instance.error(
            '[BookSourceRuleEngine] Search JSON decode failed: $e',
          );
        }
      }

      if (finalResult is List) {
        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Search completed successfully with ${finalResult.length} results',
        );
        return RuleExecutionResult(
          success: true,
          result: finalResult,
          executionTime: stopwatch.elapsed,
          debugInfo: {'ruleType': 'search', 'resultCount': finalResult.length},
        );
      }

      return RuleExecutionResult(
        success: false,
        error:
            'Search rule returned invalid result type: ${result.runtimeType}',
        executionTime: stopwatch.elapsed,
      );
    } catch (e, stackTrace) {
      stopwatch.stop();
      AppLogger.instance.error(
        '[BookSourceRuleEngine] Search rule error: $e\n$stackTrace',
      );
      return RuleExecutionResult(
        success: false,
        error: e.toString(),
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// Execute book info rules
  /// FIXED: Parse rules using RuleAnalyzer
  Future<RuleExecutionResult> executeBookInfoRule(
    Map<String, dynamic> ruleBookInfo,
    RuleExecutionContext context,
  ) async {
    final stopwatch = Stopwatch()..start();

    try {
      AppLogger.instance.debug(
        '[BookSourceRuleEngine] Executing book info rule',
      );

      final document = parse(context.html);
      final bookInfo = <String, dynamic>{};

      // Extract each field using RuleAnalyzer
      for (final entry in ruleBookInfo.entries) {
        if (entry.value == null) continue;

        final fieldRule = entry.value.toString();
        if (fieldRule.isEmpty) continue;

        try {
          final fieldValue = await _ruleAnalyzer.analyze(
            fieldRule,
            document.documentElement,
            baseUrl: context.baseUrl,
          );

          String? stringValue;
          if (fieldValue is List) {
            if (fieldValue.isNotEmpty) {
              stringValue = fieldValue.first?.toString();
            } else {
              stringValue = null;
            }
          } else if (fieldValue != null) {
            stringValue = fieldValue.toString();
          }

          if (stringValue != null && stringValue.isNotEmpty) {
            bookInfo[entry.key] = stringValue;
          }
        } catch (e) {
          AppLogger.instance.error(
            '[BookSourceRuleEngine] Error extracting field ${entry.key}: $e',
          );
        }
      }

      // Pass to JavaScript for post-processing
      final script = _getCompiledScript(
        _buildScriptCacheKey('bookInfo', ruleBookInfo),
        () => _buildBookInfoScript(ruleBookInfo, context),
      );
      final result = await _executeWithTimeout(script, [
        context.html,
        context.baseUrl,
        ruleBookInfo,
        bookInfo,
      ]);

      stopwatch.stop();

      // JavaScript 引擎可能返回 JSON 字符串，尝试解析
      dynamic finalResult = result;
      if (result is String && result.isNotEmpty) {
        try {
          final decoded = jsonDecode(result);
          if (decoded is Map) {
            finalResult = decoded;
          }
        } catch (e) {
          AppLogger.instance.error(
            '[BookSourceRuleEngine] Book info JSON decode failed: $e',
          );
        }
      }

      if (finalResult is Map) {
        return RuleExecutionResult(
          success: true,
          result: finalResult,
          executionTime: stopwatch.elapsed,
          debugInfo: {
            'ruleType': 'bookInfo',
            'fieldsCount': finalResult.keys.length,
          },
        );
      }

      return RuleExecutionResult(
        success: false,
        error: 'Book info rule returned invalid result type',
        executionTime: stopwatch.elapsed,
      );
    } catch (e, stackTrace) {
      stopwatch.stop();
      AppLogger.instance.error(
        '[BookSourceRuleEngine] Book info error: $e\n$stackTrace',
      );
      return RuleExecutionResult(
        success: false,
        error: e.toString(),
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// Execute TOC rules
  Future<RuleExecutionResult> executeTocRule(
    Map<String, dynamic> ruleToc,
    RuleExecutionContext context,
  ) async {
    final stopwatch = Stopwatch()..start();

    try {
      AppLogger.instance.debug('[BookSourceRuleEngine] Executing TOC rule');

      final document = parse(context.html);
      final parsedChapters = <Map<String, dynamic>>[];

      // 1. 获取章节列表元素
      final chapterListRule = ruleToc['chapterList'] as String?;
      if (chapterListRule == null || chapterListRule.isEmpty) {
        AppLogger.instance.error(
          '[BookSourceRuleEngine] ERROR: chapterList rule is missing',
        );
        stopwatch.stop();
        return RuleExecutionResult(
          success: false,
          error: 'chapterList rule is required for TOC',
          executionTime: stopwatch.elapsed,
        );
      }

      final chapterElements = await _ruleAnalyzer.analyze(
        chapterListRule,
        document.documentElement,
        baseUrl: context.baseUrl,
      );

      AppLogger.instance.debug(
        '[BookSourceRuleEngine] Found ${chapterElements is List ? chapterElements.length : 1} chapter items',
      );

      // 2. 从每个章节元素提取字段
      final chapterList = chapterElements is List
          ? chapterElements
          : [chapterElements];
      final chapterNameRule = ruleToc['chapterName'] as String? ?? 'text';
      final chapterUrlRule = ruleToc['chapterUrl'] as String? ?? 'href';

      for (var i = 0; i < chapterList.length; i++) {
        final chapterItem = chapterList[i];
        if (chapterItem == null) continue;

        dom.Element? chapterElement;
        if (chapterItem is dom.Element) {
          chapterElement = chapterItem;
        } else if (chapterItem is String) {
          final chapterDoc = parse(chapterItem);
          chapterElement = chapterDoc.documentElement;
        }

        if (chapterElement == null) continue;

        // 提取章节名称
        String? chapterName;
        if (chapterNameRule == 'text') {
          chapterName = chapterElement.text.trim();
        } else {
          final nameResult = await _ruleAnalyzer.analyze(
            chapterNameRule,
            chapterElement,
            baseUrl: context.baseUrl,
          );
          chapterName = nameResult?.toString();
        }

        // 提取章节URL
        String? chapterUrl;
        if (chapterUrlRule == 'href') {
          chapterUrl = chapterElement.attributes['href'];
        } else if (chapterUrlRule.startsWith('@')) {
          // @href 格式
          final attrName = chapterUrlRule.substring(1);
          chapterUrl = chapterElement.attributes[attrName];
        } else {
          final urlResult = await _ruleAnalyzer.analyze(
            chapterUrlRule,
            chapterElement,
            baseUrl: context.baseUrl,
          );
          chapterUrl = urlResult?.toString();
        }

        // 转换为绝对URL
        if (chapterUrl != null && chapterUrl.isNotEmpty) {
          if (!chapterUrl.startsWith('http')) {
            final baseUri = Uri.tryParse(context.baseUrl);
            if (baseUri != null) {
              chapterUrl = baseUri.resolve(chapterUrl).toString();
            }
          }
        }

        if (chapterName != null && chapterName.isNotEmpty) {
          parsedChapters.add({
            'chapterName': chapterName,
            'chapterUrl': chapterUrl ?? '',
            'index': i,
          });
        }
      }

      AppLogger.instance.debug(
        '[BookSourceRuleEngine] Parsed ${parsedChapters.length} chapters',
      );

      stopwatch.stop();
      return RuleExecutionResult(
        success: true,
        result: parsedChapters,
        executionTime: stopwatch.elapsed,
        debugInfo: {'ruleType': 'toc', 'chapterCount': parsedChapters.length},
      );
    } catch (e, stackTrace) {
      stopwatch.stop();
      AppLogger.instance.error(
        '[BookSourceRuleEngine] TOC error: $e\n$stackTrace',
      );
      return RuleExecutionResult(
        success: false,
        error: e.toString(),
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// Execute content rules
  Future<RuleExecutionResult> executeContentRule(
    Map<String, dynamic> ruleContent,
    RuleExecutionContext context,
  ) async {
    final stopwatch = Stopwatch()..start();

    try {
      AppLogger.instance.debug('[BookSourceRuleEngine] Executing content rule');

      final document = parse(context.html);
      final resultMap = <String, dynamic>{};

      // 1. 提取章节标题
      final titleRule = ruleContent['title'] as String? ?? 'h1';
      String? title;
      try {
        if (titleRule == 'text') {
          title = document.documentElement?.text.trim();
        } else {
          final titleResult = await _ruleAnalyzer.analyze(
            titleRule,
            document.documentElement,
            baseUrl: context.baseUrl,
          );
          if (titleResult is String) {
            title = titleResult.trim();
          } else if (titleResult is List && titleResult.isNotEmpty) {
            title = titleResult.first?.toString().trim();
          }
        }
      } catch (e) {
        AppLogger.instance.error(
          '[BookSourceRuleEngine] Title extraction error: $e',
        );
      }
      resultMap['title'] = title ?? '';

      // 2. 提取正文内容
      final contentRule = ruleContent['content'] as String? ?? '.content';
      String? content;
      try {
        final contentResult = await _ruleAnalyzer.analyze(
          contentRule,
          document.documentElement,
          baseUrl: context.baseUrl,
        );
        if (contentResult is String) {
          content = contentResult;
        } else if (contentResult is dom.Element) {
          content = contentResult.text;
        } else if (contentResult is List && contentResult.isNotEmpty) {
          // 如果返回多个元素，合并它们的文本
          final textParts = <String>[];
          for (final item in contentResult) {
            if (item is dom.Element) {
              textParts.add(item.text);
            } else if (item is String) {
              textParts.add(item);
            }
          }
          content = textParts.join('\n\n');
        }
      } catch (e) {
        AppLogger.instance.error(
          '[BookSourceRuleEngine] Content extraction error: $e',
        );
      }

      // 3. 清理内容
      if (content != null && content.isNotEmpty) {
        // 移除多余空白
        content = content.replaceAll(RegExp(r'\n\s*\n'), '\n\n');
        content = content.replaceAll(RegExp(r'[ \t]+'), ' ');
        content = content.replaceAll(RegExp(r'\n{3,}'), '\n\n');
        content = content.trim();
      }
      resultMap['content'] = content ?? '';

      // 4. 提取下一页URL（如果有）
      final nextUrlRule = ruleContent['nextUrl'] as String?;
      if (nextUrlRule != null && nextUrlRule.isNotEmpty) {
        try {
          final nextResult = await _ruleAnalyzer.analyze(
            nextUrlRule,
            document.documentElement,
            baseUrl: context.baseUrl,
          );
          if (nextResult is String && nextResult.isNotEmpty) {
            // 转换为绝对URL
            String nextUrl = nextResult;
            if (!nextUrl.startsWith('http')) {
              final baseUri = Uri.tryParse(context.baseUrl);
              if (baseUri != null) {
                nextUrl = baseUri.resolve(nextUrl).toString();
              }
            }
            resultMap['nextUrl'] = nextUrl;
          }
        } catch (e) {
          AppLogger.instance.error(
            '[BookSourceRuleEngine] NextUrl extraction error: $e',
          );
        }
      }

      AppLogger.instance.debug(
        '[BookSourceRuleEngine] Content parsed: title=${title?.substring(0, title.length > 20 ? 20 : title.length) ?? "无"}, contentLength=${content?.length ?? 0}',
      );

      stopwatch.stop();
      return RuleExecutionResult(
        success: true,
        result: resultMap,
        executionTime: stopwatch.elapsed,
        debugInfo: {
          'ruleType': 'content',
          'contentLength': content?.length ?? 0,
          'hasTitle': title?.isNotEmpty == true,
        },
      );
    } catch (e, stackTrace) {
      stopwatch.stop();
      AppLogger.instance.error(
        '[BookSourceRuleEngine] Content error: $e\n$stackTrace',
      );
      return RuleExecutionResult(
        success: false,
        error: e.toString(),
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// Execute explore rules
  /// FIXED: Parse rules using RuleAnalyzer (similar to search rules)
  Future<RuleExecutionResult> executeExploreRule(
    Map<String, dynamic> ruleExplore,
    RuleExecutionContext context,
  ) async {
    final stopwatch = Stopwatch()..start();

    try {
      AppLogger.instance.debug('[BookSourceRuleEngine] Executing explore rule');

      final parsedBooks = <Map<String, dynamic>>[];

      // 1. Get book list rule
      final bookListRule = ruleExplore['bookList'] as String?;
      if (bookListRule == null || bookListRule.isEmpty) {
        AppLogger.instance.error(
          '[BookSourceRuleEngine] ERROR: bookList rule is missing in explore rule',
        );
        stopwatch.stop();
        return RuleExecutionResult(
          success: false,
          error: 'bookList rule is required for explore',
          executionTime: stopwatch.elapsed,
        );
      }

      // 2. 检测响应类型：JSON 或 HTML
      // 关键修复：只检查内容是否为 JSON，不额外要求规则以 $ 开头
      // Legado 原版行为：JSON 内容会自动使用 JSONPath 解析，即使规则是 result.xxx 格式
      // 参考：AnalyzeRule.kt 中的 isJson 判断逻辑
      final trimmedHtml = context.html.trim();
      final isJson = trimmedHtml.startsWith('{') || trimmedHtml.startsWith('[');

      if (isJson) {
        // JSON 响应 → 使用 JSONPath 解析
        // 规则可以是 $.result.xxx 或 result.xxx 格式，都支持
        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Detected JSON response, using JSONPath parser',
        );

        // 使用 LegadoRuleExecutor 处理 JSON
        final executor = _legadoRuleExecutor;
        final books = await executor.executeExploreRule(
          context.html,
          context.baseUrl,
          ruleExplore,
          source: context.source,
        );

        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Found ${books.length} explore items',
        );

        parsedBooks.addAll(books);
      } else {
        // HTML 响应 + CSS/XPath 规则
        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Detected HTML response',
        );

        final document = parse(context.html);
        final source = context.source;
        final variables = source == null
            ? context.variables
            : <String, dynamic>{'source': source.toJson(), ...context.variables};

        // 对于 JS + java.ajax() 的书源（如“七猫小说🎃”这类占位 URL），需要两阶段执行
        dynamic bookElements;
        if (_needsTwoPhaseExecution(bookListRule)) {
          AppLogger.instance.debug(
            '[BookSourceRuleEngine] bookList contains java.ajax, using two-phase execution',
          );
          bookElements = await _ruleAnalyzer.analyzeWithTwoPhaseExecution(
            bookListRule,
            document.documentElement,
            baseUrl: context.baseUrl,
            context: variables,
            httpExecutor: (url, args) => _executeTwoPhaseHttpRequest(
              url,
              args,
              baseUrl: context.baseUrl,
              defaultHeaders: context.headers,
            ),
          );
        } else if (bookListRule.trimLeft().startsWith(':')) {
          bookElements = _ruleAnalyzer.analyzeLegacyAllInOneSync(
            bookListRule,
            document.documentElement,
            allMatches: true,
          );
        } else {
          bookElements = await _ruleAnalyzer.analyze(
            bookListRule,
            document.documentElement,
            baseUrl: context.baseUrl,
            context: variables,
          );
        }

        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Found ${bookElements is List ? bookElements.length : 1} explore items',
        );

        // Extract fields from each book element
        final bookList = bookElements is List ? bookElements : [bookElements];
        for (var bookItem in bookList) {
          if (bookItem == null) continue;

          final bookData = <String, dynamic>{};

          // 支持 3 种 item 类型：
          // - dom.Element：HTML 节点
          // - String：HTML 片段字符串
          // - Map：JSON 对象（常见于 JS 规则返回 JSON 数据）
          dynamic analyzeTarget;
          final regexCaptureGroups = _regexCaptureGroups(bookItem);
          if (bookItem is dom.Element) {
            analyzeTarget = bookItem;
          } else if (bookItem is String) {
            analyzeTarget = parse(bookItem).documentElement;
          } else if (regexCaptureGroups != null) {
            analyzeTarget = _elementFromRegexCaptureGroups(regexCaptureGroups);
          } else if (bookItem is Map) {
            analyzeTarget = bookItem;
          } else {
            continue;
          }
          if (analyzeTarget == null) continue;

          // Extract each field
          for (final entry in ruleExplore.entries) {
            if (entry.key == 'bookList' || entry.value == null) continue;

            final fieldRule = entry.value.toString();
            if (fieldRule.isEmpty) continue;

            try {
              final captureValue = regexCaptureGroups == null
                  ? null
                  : _pureRegexCaptureValue(fieldRule, regexCaptureGroups);
              if (captureValue != null) {
                if (captureValue.isNotEmpty) {
                  bookData[entry.key] = captureValue;
                }
                continue;
              }

              final expandedFieldRule = regexCaptureGroups == null
                  ? fieldRule
                  : _expandRegexCaptureReferences(
                      fieldRule,
                      regexCaptureGroups,
                    );
              final fieldValue = await _ruleAnalyzer.analyze(
                expandedFieldRule,
                analyzeTarget,
                baseUrl: context.baseUrl,
                context: variables,
              );

              String? stringValue;
              if (fieldValue is List) {
                if (fieldValue.isNotEmpty) {
                  stringValue = fieldValue.first?.toString();
                } else {
                  stringValue = null;
                }
              } else if (fieldValue != null) {
                stringValue = fieldValue.toString();
              }
              if ((stringValue == null || stringValue.isEmpty) &&
                  expandedFieldRule != fieldRule) {
                stringValue = expandedFieldRule;
              }

              if (stringValue != null && stringValue.isNotEmpty) {
                bookData[entry.key] = stringValue;
              }
            } catch (e) {
              AppLogger.instance.error(
                '[BookSourceRuleEngine] Error extracting explore field ${entry.key}: $e',
              );
            }
          }

          if (bookData.isNotEmpty) {
            parsedBooks.add(bookData);
          }
        }

        AppLogger.instance.debug(
          '[BookSourceRuleEngine] Parsed ${parsedBooks.length} explore items',
        );
      }

      // 3. 直接返回 Dart 解析的结果
      // [修复] 跳过 JavaScript 后处理，避免数据丢失
      // 之前的 JS 后处理逻辑可能导致 author 和 lastChapter 字段丢失
      stopwatch.stop();

      return RuleExecutionResult(
        success: true,
        result: parsedBooks,
        executionTime: stopwatch.elapsed,
        debugInfo: {'ruleType': 'explore', 'resultCount': parsedBooks.length},
      );
    } catch (e, stackTrace) {
      stopwatch.stop();
      AppLogger.instance.error(
        '[BookSourceRuleEngine] Explore rule error: $e\n$stackTrace',
      );
      return RuleExecutionResult(
        success: false,
        error: e.toString(),
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// Execute custom rule
  Future<RuleExecutionResult> executeCustomRule(
    String ruleScript,
    RuleExecutionContext context,
  ) async {
    final stopwatch = Stopwatch()..start();

    try {
      final result = await _executeWithTimeout(ruleScript, [
        context.html,
        context.baseUrl,
        context.variables,
      ]);

      stopwatch.stop();

      return RuleExecutionResult(
        success: true,
        result: result,
        executionTime: stopwatch.elapsed,
        debugInfo: {'ruleType': 'custom', 'scriptLength': ruleScript.length},
      );
    } catch (e) {
      stopwatch.stop();
      return RuleExecutionResult(
        success: false,
        error: e.toString(),
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// 构造脚本缓存 key
  String _buildScriptCacheKey(String prefix, Map<String, dynamic> ruleConfig) {
    try {
      return '$prefix:${jsonEncode(ruleConfig)}';
    } catch (_) {
      return '$prefix:${ruleConfig.hashCode}';
    }
  }

  /// 获取或新增脚本缓存
  String _getCompiledScript(String cacheKey, String Function() builder) {
    final cached = _compiledRuleCache[cacheKey];
    if (cached != null) {
      _cacheTimestamps[cacheKey] = DateTime.now();
      AppLogger.instance.debug('[BookSourceRuleEngine] 缓存命中脚本: $cacheKey');
      return cached;
    }

    final script = builder();
    if (_compiledRuleCache.length >= _maxCompiledScriptCacheSize) {
      _trimCompiledScriptCache();
    }
    _compiledRuleCache[cacheKey] = script;
    _cacheTimestamps[cacheKey] = DateTime.now();

    AppLogger.instance.debug(
      '[BookSourceRuleEngine] 缓存新脚本: $cacheKey, size=${_compiledRuleCache.length}',
    );
    return script;
  }

  /// 移除最久未使用脚本
  void _trimCompiledScriptCache() {
    while (_compiledRuleCache.length >= _maxCompiledScriptCacheSize &&
        _compiledRuleCache.isNotEmpty) {
      String? oldestKey;
      DateTime? oldestTime;
      _cacheTimestamps.forEach((key, timestamp) {
        if (oldestTime == null || timestamp.isBefore(oldestTime!)) {
          oldestKey = key;
          oldestTime = timestamp;
        }
      });
      oldestKey ??= _compiledRuleCache.keys.first;
      _compiledRuleCache.remove(oldestKey);
      _cacheTimestamps.remove(oldestKey);
      AppLogger.instance.debug('[BookSourceRuleEngine] 淘汰脚本缓存: $oldestKey');
    }
  }

  /// Build search rule script
  /// FIXED: Use real Dart-side parsing instead of mock data
  String _buildSearchScript(
    Map<String, dynamic> ruleSearch,
    RuleExecutionContext context,
  ) {
    // Extract and execute rules using RuleAnalyzer on Dart side
    // JavaScript should only handle post-processing if needed
    return '''
      // JavaScript receives pre-parsed data from Dart
      // Arguments: [html, baseUrl, ruleSearch, parsedBooks]
      var html = arguments[0];
      var baseUrl = arguments[1];
      var rule = arguments[2];
      var parsedBooks = arguments[3] || [];  // Pre-parsed book list from Dart

      var results = [];

      try {
        // Process pre-parsed books from Dart
        for (var i = 0; i < parsedBooks.length; i++) {
          var book = parsedBooks[i];

          // JavaScript can perform additional transformations here
          results.push({
            name: book.name || '',
            author: book.author || '',
            bookUrl: book.bookUrl ? utils.absoluteUrl(book.bookUrl, baseUrl) : '',
            coverUrl: book.coverUrl ? utils.absoluteUrl(book.coverUrl, baseUrl) : '',
            intro: book.intro ? utils.removeAds(book.intro) : '',
            kind: book.kind || '',
            wordCount: book.wordCount || '',
            lastChapter: book.lastChapter || '',
          });
        }
      } catch (e) {
        console.log('Search rule post-processing error:', e);
      }

      JSON.stringify(results);
    ''';
  }

  /// Build book info rule script
  /// FIXED: Use real Dart-side parsing instead of mock data
  String _buildBookInfoScript(
    Map<String, dynamic> ruleBookInfo,
    RuleExecutionContext context,
  ) {
    return '''
      // JavaScript receives pre-parsed book info from Dart
      // Arguments: [html, baseUrl, ruleBookInfo, parsedInfo]
      var html = arguments[0];
      var baseUrl = arguments[1];
      var rule = arguments[2];
      var parsedInfo = arguments[3] || {};

      var bookInfo = {};

      try {
        // Process pre-parsed info from Dart and apply transformations
        bookInfo.name = parsedInfo.name || '';
        bookInfo.author = parsedInfo.author || '';
        bookInfo.coverUrl = parsedInfo.coverUrl ? utils.absoluteUrl(parsedInfo.coverUrl, baseUrl) : '';
        bookInfo.intro = parsedInfo.intro ? utils.removeAds(parsedInfo.intro) : '';
        bookInfo.kind = parsedInfo.kind || '';
        bookInfo.wordCount = parsedInfo.wordCount || '';
        bookInfo.lastChapter = parsedInfo.lastChapter || '';
        // 如果没有指定 tocUrl，默认使用 baseUrl（书籍详情页URL）
        bookInfo.tocUrl = parsedInfo.tocUrl ? utils.absoluteUrl(parsedInfo.tocUrl, baseUrl) : baseUrl;
        bookInfo.status = parsedInfo.status || '';
        bookInfo.updateTime = parsedInfo.updateTime || '';

        // Include any additional fields
        for (var key in parsedInfo) {
          if (!bookInfo.hasOwnProperty(key)) {
            bookInfo[key] = parsedInfo[key];
          }
        }
      } catch (e) {
        console.log('Book info post-processing error:', e);
      }

      JSON.stringify(bookInfo);
    ''';
  }

  /// Execute script with timeout
  Future<dynamic> _executeWithTimeout(String script, List<dynamic> args) async {
    final jsContext = JSContext(initialVariables: {'arguments': args});
    return await _jsEngine
        .evaluate(script, jsContext: jsContext)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => throw TimeoutException(
            'Rule execution timeout',
            const Duration(seconds: 5),
          ),
        );
  }

  /// Get performance statistics
  Map<String, dynamic> getPerformanceStats() {
    return {
      'cacheSize': _compiledRuleCache.length,
      'cacheHitRate': 0.0, // Would be calculated in real implementation
      'avgExecutionTime': 0, // Would be calculated from execution history
      'totalExecutions': 0, // Would be tracked
    };
  }

  /// Clear rule cache
  void clearCache() {
    _compiledRuleCache.clear();
    _cacheTimestamps.clear();
    _ruleAnalyzer.clearRuleCache();
  }

  /// Dispose engine
  void dispose() {
    _jsEngine.dispose();
    clearCache();
  }
}
