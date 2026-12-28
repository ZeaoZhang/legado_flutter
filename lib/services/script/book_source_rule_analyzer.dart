import 'dart:async' show Zone, runZoned;
import 'dart:collection';
import 'dart:core';
import 'dart:core' as core;
import 'dart:convert' show jsonEncode, jsonDecode;
import 'package:dio/dio.dart' show CancelToken;
import 'package:html/parser.dart' show parse;
import 'package:html/dom.dart' as dom;
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';
import 'package:legado_ios/services/script/balanced_template_scanner.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';
import 'package:legado_ios/utils/css_selector_utils.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';

/// 书源规则解析器
///
/// 使用 RuleContext 实现变量隔离：
/// - analyze() 方法：创建临时 RuleContext 供单次调用使用
/// - analyzeWithContext() 方法：使用传入的 RuleContext，支持跨调用变量共享
///
/// 公共方法 (getVariable/putVariable/clearVariables 等) 操作当前活动的 RuleContext
class RuleAnalyzer {
  RuleAnalyzer({JsEngine? jsEngine}) : _jsEngineOverride = jsEngine;

  final JsEngine? _jsEngineOverride;

  JsEngine get _jsEngine => _jsEngineOverride ?? JsEngine.instance;

  String expandRegexGroupReferences(String rule, List<String?> captures) {
    return rule.replaceAllMapped(RegExp(r'\$(\d{1,2})'), (match) {
      final index = int.parse(match.group(1)!);
      return index < captures.length ? captures[index] ?? '' : match.group(0)!;
    });
  }

  String _expandRegexGroupReferencesFromContent(String rule, dynamic content) {
    if (content is! List ||
        content.any((value) => value != null && value is! String)) {
      return rule;
    }
    return expandRegexGroupReferences(rule, content.cast<String?>());
  }

  /// 当前执行上下文（用于变量存储）
  ///
  /// - analyze() 调用时创建临时上下文
  /// - analyzeWithContext() 调用时使用传入的上下文
  /// - 公共 API (getVariable/putVariable 等) 操作此上下文
  final RuleContext _defaultContext = RuleContext();
  RuleContext get _currentContext =>
      Zone.current[_ruleContextZoneKey] as RuleContext? ?? _defaultContext;

  static final Object _cancelTokenZoneKey = Object();
  static final Object _ruleContextZoneKey = Object();

  CancelToken? get _activeCancelToken =>
      Zone.current[_cancelTokenZoneKey] as CancelToken? ??
      _currentContext.cancelToken;

  /// Cancellation token associated with the current rule execution, if any.
  CancelToken? get activeCancelToken => _activeCancelToken;

  /// Runs a complete rule call tree with an isolated mutable variable context.
  Future<T> withRuleContext<T>(
    RuleContext ruleContext,
    Future<T> Function() operation,
  ) {
    return runZoned<Future<T>>(
      operation,
      zoneValues: <Object, Object?>{_ruleContextZoneKey: ruleContext},
    );
  }

  /// Runs a CSS selector using the same JSoup extensions as book-source rules.
  /// This is also used by synchronous `org.jsoup.Jsoup.parse(...).select(...)`
  /// calls routed through the JavaScript bridge.
  List<dom.Element> querySelectorAllWithJsoupExtensions(
    dynamic target,
    String selector,
  ) => _querySelectorAllWithJsoupExtensions(target, selector);

  /// Runs a complete rule-analysis call tree with a source cancellation token.
  /// Zone scoping keeps parallel sources isolated while nested JS rule calls
  /// inherit the token without threading it through every parser helper.
  Future<T> withCancelToken<T>(
    CancelToken? cancelToken,
    Future<T> Function() operation,
  ) {
    return runZoned<Future<T>>(
      operation,
      zoneValues: <Object, Object?>{_cancelTokenZoneKey: cancelToken},
    );
  }

  /// 已编译规则缓存（LRU）- 共享只读，线程安全
  static const int _maxCompiledRuleCacheSize = 150;
  final LinkedHashMap<String, List<RulePart>> _compiledRuleCache =
      LinkedHashMap<String, List<RulePart>>();

  /// 生成闭包捕获的变量桥接注入代码
  ///
  /// 使用 IIFE（立即执行函数表达式）将 contextId 通过闭包捕获，
  /// 避免全局变量在并发执行时被覆盖。
  /// 这是对原 `__varContextId__ = 'xxx'` 方案的增强。
  ///
  /// 注意：使用 `var` 声明局部变量，避免覆盖全局 Get/Put（书源 jsLib 可能自定义）
  static String _buildVariableBridgeInjection(String contextId) {
    final escapedContextId = jsonEncode(contextId);
    return '''(function(__ctx__) {
  var __java__ = (typeof globalThis !== 'undefined' &&
          globalThis.java &&
          typeof globalThis.java === 'object')
      ? globalThis.java
      : ((typeof java !== 'undefined' &&
                  java !== null &&
                  typeof java === 'object')
              ? java
              : {});
  if (typeof globalThis !== 'undefined') {
    globalThis.java = __java__;
  }
  var _Get = function(key) {
    if (key === 'bookName' && typeof book !== 'undefined' && book && book.name) return book.name;
    if (key === 'title' && typeof chapter !== 'undefined' && chapter && chapter.title) return chapter.title;
    if (arguments.length === 1 &&
        typeof key === 'string' &&
        typeof __isUrlLike__ === 'function' &&
        __isUrlLike__(key) &&
        __java__ &&
        typeof __java__.__httpGet === 'function') {
      return __java__.__httpGet(key);
    }
    if (!__ctx__) return '';
    return sendMessage('java_get', JSON.stringify([__ctx__, key]));
  };
  var _Put = function(key, value) {
    if (!__ctx__) return value;
    sendMessage('java_put', JSON.stringify([__ctx__, key, value]));
    return value;
  };
  __java__.get = _Get;
  __java__.put = _Put;
})($escapedContextId);
''';
  }

  /// 解析规则并获取结果
  ///
  /// [rule] 规则字符串
  /// [content] 可以是字符串或 DOM 元素
  /// [baseUrl] 基础 URL，用于解析相对 URL
  /// [context] 额外的上下文变量
  Future<dynamic> analyze(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) async {
    if (rule.isEmpty) return null;

    // 兼容以换行分隔的多段规则（常见形式：<js>...</js>\n.css 选择器）
    // 保留 <js>...</js> 内的换行，不在其中拆分
    if (_shouldSplitByNewline(rule)) {
      final rules = _splitByNewlinePreserveJs(rule);
      if (rules.length > 1) {
        dynamic result = content;
        for (final subRule in rules) {
          if (subRule.trim().isEmpty) continue;
          result = await _analyzeSingleRule(
            subRule.trim(),
            result,
            baseUrl: baseUrl,
            context: context,
          );
          if (result == null) break;
        }
        return result;
      }
    }

    return await _analyzeSingleRule(
      rule,
      content,
      baseUrl: baseUrl,
      context: context,
    );
  }

  /// 同步解析规则（仅支持非 JS 规则）
  ///
  /// 用于 JsBridge 的 getString 等方法，它们需要在 Dart 侧同步返回
  /// 不支持 `@js:`, `<js>`, `@put` 等涉及异步操作或副作用的规则
  dynamic analyzeSync(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) {
    if (rule.isEmpty) return null;

    // 兼容以换行分隔的多段规则
    if (_shouldSplitByNewline(rule)) {
      final rules = _splitByNewlinePreserveJs(rule);
      if (rules.length > 1) {
        dynamic result = content;
        for (final subRule in rules) {
          if (subRule.trim().isEmpty) continue;
          result = _analyzeSingleRuleSync(
            subRule.trim(),
            result,
            baseUrl: baseUrl,
            context: context,
          );
          if (result == null) break;
        }
        return result;
      }
    }

    return _analyzeSingleRuleSync(
      rule,
      content,
      baseUrl: baseUrl,
      context: context,
    );
  }

  /// Executes the legacy allInOne raw-colon Regex mode used by getElement(s).
  Future<dynamic> analyzeLegacyAllInOne(
    String rule,
    dynamic content, {
    bool allMatches = false,
    String? baseUrl,
  }) async {
    if (!rule.trimLeft().startsWith(':')) {
      return analyze(rule, content, baseUrl: baseUrl);
    }
    return analyzeLegacyAllInOneSync(rule, content, allMatches: allMatches);
  }

  /// Synchronous counterpart for JavaScriptCore bridge calls.
  dynamic analyzeLegacyAllInOneSync(
    String rule,
    dynamic content, {
    bool allMatches = false,
    String? baseUrl,
  }) {
    final normalizedRule = rule.trimLeft();
    if (!normalizedRule.startsWith(':')) {
      return analyzeSync(rule, content, baseUrl: baseUrl);
    }
    final source = content is dom.Element || content is dom.Document
        ? content.outerHtml
        : content?.toString() ?? '';
    final pattern = normalizedRule.substring(1);
    return allMatches
        ? EnhancedRegexParser.executeLegacyRegexElements(pattern, source)
        : EnhancedRegexParser.executeLegacyRegexElement(pattern, source);
  }

  static final _legacyCaptureReference = RegExp(r'\$(\d+)');

  /// Expand only the template, never the captured text. Split off the regex
  /// replacement first so captured text cannot introduce rule syntax.
  String? legacyCaptureValue(String rule, List<String> captures) {
    final parts = _splitReplaceRegex(rule);
    final template = parts.baseRule.trim();
    final first = _legacyCaptureReference.firstMatch(template);
    if (first == null) return null;
    int? captureIndex(Match match) {
      final index = int.tryParse(match[1]!);
      return index != null && index < captures.length ? index : null;
    }

    final String value;
    if (first.start == 0 && first.end == template.length) {
      final index = captureIndex(first);
      if (index == null) return '';
      value = captures[index];
    } else {
      value = template.replaceAllMapped(_legacyCaptureReference, (match) {
        final index = captureIndex(match);
        return index == null ? '' : captures[index];
      });
    }
    final pattern = parts.replaceRegex;
    return pattern == null
        ? value
        : _replaceText(value, pattern, parts.replacement, parts.replaceFirst);
  }

  static final _emptyTransformationKey = Object();

  /// For TOC titles, a transformation that erases a value suppresses the row;
  /// an absent selector result still permits the caller to supply a title.
  Future<String?> distinguishErasedTitle(
    Future<String?> Function() extract,
  ) async {
    var erased = false;
    void markErased() {
      erased = true;
    }

    final title = await runZoned(
      extract,
      zoneValues: {_emptyTransformationKey: markErased},
    );
    return title == '' && !erased ? null : title;
  }

  void _recordErasedText(dynamic before, dynamic after) {
    final markErased =
        Zone.current[_emptyTransformationKey] as void Function()?;
    if (markErased == null || after is! String || after.trim().isNotEmpty) {
      return;
    }
    // Inspect DOM text before JS serialization turns elements into maps.
    if (before == null ||
        (before is String && before.trim().isEmpty) ||
        (before is dom.Element && before.text.trim().isEmpty) ||
        (before is List &&
            before.every(
              (item) => item is dom.Element && item.text.trim().isEmpty,
            ))) {
      return;
    }
    markErased();
  }

  /// 解析规则并获取结果（支持请求上下文隔离）
  ///
  /// [rule] 规则字符串
  /// [content] 可以是字符串或 DOM 元素
  /// [baseUrl] 基础 URL，用于解析相对 URL
  /// [context] 额外的上下文变量
  /// [ruleContext] 规则执行上下文，用于变量隔离（推荐使用）
  Future<dynamic> analyzeWithContext(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    required RuleContext ruleContext,
  }) async {
    if (rule.isEmpty) return null;

    // 兼容以换行分隔的多段规则
    if (_shouldSplitByNewline(rule)) {
      final rules = _splitByNewlinePreserveJs(rule);
      if (rules.length > 1) {
        dynamic result = content;
        for (final subRule in rules) {
          if (subRule.trim().isEmpty) continue;
          result = await _analyzeSingleRuleWithContext(
            subRule.trim(),
            result,
            baseUrl: baseUrl,
            context: context,
            ruleContext: ruleContext,
          );
          if (result == null) break;
        }
        return result;
      }
    }

    return await _analyzeSingleRuleWithContext(
      rule,
      content,
      baseUrl: baseUrl,
      context: context,
      ruleContext: ruleContext,
    );
  }

  /// 分析单个规则（支持请求上下文隔离）
  ///
  /// 内部方法，通过设置 _currentContext 实现变量读写隔离
  Future<dynamic> _analyzeSingleRuleWithContext(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    required RuleContext ruleContext,
  }) {
    return withRuleContext(
      ruleContext,
      () =>
          _analyzeSingleRule(rule, content, baseUrl: baseUrl, context: context),
    );
  }

  /// 是否需要按换行拆分多段规则
  ///
  /// 对齐 Kotlin：`url,{...}` 形式本质是单条 URL 规则，允许 JSON 选项内部换行，
  /// 不能被当作多段链式规则拆开，否则会导致 tocUrl/searchUrl 解析为空。
  bool _shouldSplitByNewline(String rule) {
    if (!rule.contains('\n')) return false;
    return !_isMultilineUrlRuleWithOptions(rule);
  }

  /// 判断规则是否为带多行 JSON 选项的 URL 规则（如 `https://...,{ ... }`）
  bool _isMultilineUrlRuleWithOptions(String rule) {
    final trimmed = rule.trim();
    if (!trimmed.contains('\n')) return false;

    final match = RegExp(r',\s*\{', dotAll: true).firstMatch(trimmed);
    if (match == null || match.start <= 0) {
      return false;
    }

    final prefix = trimmed.substring(0, match.start).trim();
    final looksLikeUrl =
        prefix.startsWith('http://') ||
        prefix.startsWith('https://') ||
        prefix.startsWith('data:') ||
        prefix.startsWith('/') ||
        (prefix.startsWith('{{') && prefix.contains('}}/')) ||
        (prefix.startsWith('@get:{') && prefix.contains('}/')) ||
        prefix.contains('://');
    if (!looksLikeUrl) {
      return false;
    }

    final optionsPart = trimmed.substring(match.start + 1).trim();
    if (!optionsPart.startsWith('{') || !optionsPart.endsWith('}')) {
      return false;
    }

    return _hasBalancedBracesOutsideQuotes(optionsPart);
  }

  /// 检查花括号是否配对（忽略单双引号内的括号）
  bool _hasBalancedBracesOutsideQuotes(String input) {
    var depth = 0;
    var inSingleQuote = false;
    var inDoubleQuote = false;
    var escaped = false;

    for (int i = 0; i < input.length; i++) {
      final ch = input[i];

      if (escaped) {
        escaped = false;
        continue;
      }

      if ((inSingleQuote || inDoubleQuote) && ch == r'\') {
        escaped = true;
        continue;
      }

      if (!inDoubleQuote && ch == '\'') {
        inSingleQuote = !inSingleQuote;
        continue;
      }
      if (!inSingleQuote && ch == '"') {
        inDoubleQuote = !inDoubleQuote;
        continue;
      }

      if (inSingleQuote || inDoubleQuote) {
        continue;
      }

      if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth < 0) return false;
      }
    }

    return depth == 0 && !inSingleQuote && !inDoubleQuote;
  }

  /// 按换行拆分规则，并保留 `<js>`...`</js>`、@put:{...}、@js:、@css: 和 {{...}} 块中的换行
  List<String> _splitByNewlinePreserveJs(String rule) {
    final parts = <String>[];
    final buffer = StringBuffer();
    int i = 0;
    bool inJs = false;
    bool inPut = false;
    bool inJsBlock = false; // 用于标记 @js: 块
    bool inCssBlock = false; // 用于标记 @css: 块
    bool inTemplate = false;

    while (i < rule.length) {
      if (inTemplate) {
        if (i + 1 < rule.length && rule.substring(i, i + 2) == '}}') {
          inTemplate = false;
          buffer.write('}}');
          i += 2;
        } else {
          buffer.write(rule[i]);
          i++;
        }
        continue;
      }

      if (i + 1 < rule.length && rule.substring(i, i + 2) == '{{') {
        inTemplate = true;
        buffer.write('{{');
        i += 2;
        continue;
      }

      // 检测 <js> 开始
      if (!inJs &&
          !inPut &&
          !inJsBlock &&
          !inCssBlock &&
          i + 4 <= rule.length &&
          rule.substring(i, i + 4) == '<js>') {
        inJs = true;
        buffer.write('<js>');
        i += 4;
        continue;
      }
      // 检测 </js> 结束
      if (inJs && i + 5 <= rule.length && rule.substring(i, i + 5) == '</js>') {
        inJs = false;
        buffer.write('</js>');
        i += 5;
        continue;
      }
      // 检测 @put:{ 开始
      if (!inJs &&
          !inPut &&
          !inJsBlock &&
          !inCssBlock &&
          i + 6 <= rule.length &&
          rule.substring(i, i + 6) == '@put:{') {
        inPut = true;
        buffer.write('@put:{');
        i += 6;
        continue;
      }
      // 检测 @put:{...} 结束（找到配对的}）
      if (inPut && rule[i] == '}') {
        inPut = false;
        buffer.write('}');
        i++;
        continue;
      }

      // 检测 @js: 块开始
      // 有两种情况：
      // 1. @js: 在行首或换行后 - 独立的 JS 块
      // 2. @js: 在规则中间（如 JSONPath@js:） - 复合规则的一部分
      if (!inJs &&
          !inPut &&
          !inJsBlock &&
          !inCssBlock &&
          i + 4 <= rule.length &&
          rule.substring(i, i + 4) == '@js:') {
        final isLineStart = (i == 0 || (i > 0 && rule[i - 1] == '\n'));

        if (isLineStart) {
          // 情况1：独立的 JS 块（在行首）
          // 如果buffer有内容，先保存当前段
          if (buffer.toString().trim().isNotEmpty) {
            parts.add(buffer.toString());
            buffer.clear();
          }
          inJsBlock = true;
          buffer.write('@js:');
          i += 4;
          continue;
        } else {
          // 情况2：复合规则（JSONPath@js: 等）
          // 标记进入 JS 块，但不分割 buffer（保留前面的规则作为一个整体）
          inJsBlock = true;
          buffer.write('@js:');
          i += 4;
          continue;
        }
      }

      // 检测 @css: 块开始（在行首或换行后）
      if (!inJs &&
          !inPut &&
          !inJsBlock &&
          !inCssBlock &&
          i + 5 <= rule.length &&
          rule.substring(i, i + 5) == '@css:' &&
          (i == 0 || (i > 0 && rule[i - 1] == '\n'))) {
        // 如果buffer有内容，先保存当前段
        if (buffer.toString().trim().isNotEmpty) {
          parts.add(buffer.toString());
          buffer.clear();
        }
        inCssBlock = true;
        buffer.write('@css:');
        i += 5;
        continue;
      }

      // A replacement on its own line runs on the JS result. Keep ##
      // inside ordinary script lines (including strings) untouched.
      if (inJsBlock && rule.startsWith('\n##', i)) {
        parts.add(buffer.toString());
        buffer.clear();
        inJsBlock = false;
        i++;
        continue;
      }

      // 检测 @js: 或 @css: 块的结束（遇到下一个 @ 标记）
      if ((inJsBlock || inCssBlock) &&
          rule[i] == '\n' &&
          i + 1 < rule.length &&
          rule[i + 1] == '@') {
        // 检查下一行是否是新的 @xxx: 标记
        bool isNewBlock = false;
        bool isJsAfterCss = false;

        if (i + 5 < rule.length && rule.substring(i + 1, i + 6) == '@css:') {
          isNewBlock = true;
        } else if (i + 4 < rule.length &&
            rule.substring(i + 1, i + 5) == '@js:') {
          // 特殊处理：如果当前在 CSS 块中，@js: 是 CSS@js: 复合规则的一部分
          if (inCssBlock) {
            isJsAfterCss = true;
            // 不结束 CSS 块，继续将 @js: 作为 CSS 块的一部分
          } else {
            isNewBlock = true;
          }
        }

        if (isNewBlock && !isJsAfterCss) {
          // 结束当前块
          parts.add(buffer.toString());
          buffer.clear();
          inJsBlock = false;
          inCssBlock = false;
          buffer.write('\n');
          i++;
          continue;
        }
      }

      final ch = rule[i];
      if (ch == '\n' && !inJs && !inPut && !inJsBlock && !inCssBlock) {
        parts.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
      i++;
    }

    if (buffer.isNotEmpty) {
      parts.add(buffer.toString());
    }
    return parts;
  }

  /// 解析单个规则
  ///
  /// [rule] 规则字符串
  /// [content] 可以是字符串或 DOM 元素
  dynamic _analyzeSingleRuleSync(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    bool resolveUrlAttributes = true,
    bool expandRegexGroups = true,
  }) {
    try {
      if (expandRegexGroups) {
        final expandedRule = _expandRegexGroupReferencesFromContent(
          rule,
          content,
        );
        if (expandedRule != rule) {
          return _analyzeSingleRuleSync(
            expandedRule,
            content,
            baseUrl: baseUrl,
            context: context,
            resolveUrlAttributes: resolveUrlAttributes,
            expandRegexGroups: false,
          );
        }
      }

      // 1. Detect ## regex replacement pattern
      String pureRule = rule;
      String? replacementRegex;

      // Handle ## regex syntax
      if (rule.contains('##')) {
        final parts = rule.split('##');
        if (parts.isNotEmpty) {
          pureRule = parts[0];
          if (parts.length > 1) {
            replacementRegex = rule.substring(pureRule.length + 2);
          }
        }
      }

      // 1.1. 检测@put后缀并获取要存储的变量名
      final (cleanRule, variableName) = _detectPutRule(pureRule);

      // JSON @put 规则忽略
      if (variableName == '_JSON_PUT_') {
        _currentContext.pendingPutRule = null;
        return null;
      }
      if (variableName == '_KEYVALUE_PUT_') {
        _currentContext.pendingPutRule = null;
      }

      // Perform initial extraction using valid internal logic
      // We call our internal extraction method which contains the original logic
      final rawResult = _extractRawResultSync(
        cleanRule,
        content,
        baseUrl: baseUrl,
        context: context,
        resolveUrlAttributes: resolveUrlAttributes,
      );

      if (rawResult == null) return null;

      // Apply Regex Replacement if needed
      if (replacementRegex != null) {
        return _replaceRegexSync(rawResult, replacementRegex);
      }

      return rawResult;
    } catch (e) {
      return null;
    }
  }

  /// Internal extraction logic (extracted from original body)
  dynamic _extractRawResultSync(
    String cleanRule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    bool resolveUrlAttributes = true,
  }) {
    try {
      String rule = cleanRule;
      // 1.6. 检测是否为纯@get规则
      final isPureGet = _isPureGetRule(cleanRule);
      // 1.7. 检测是否为 @get + 简单操作符模式
      final isGetWithSimpleOp = _isGetWithSimpleOperator(cleanRule);
      // 1.8. 检测是否为纯JSONPath模板规则
      final isPureJsonPathTemplate = _isPureJsonPathTemplate(cleanRule);
      // 1.9. 检测原始规则是否包含变量引用
      final containsVariableRef =
          cleanRule.contains('@get:') ||
          cleanRule.contains('{{') ||
          cleanRule.contains(r'{$.') ||
          cleanRule.contains(r'${');

      // 2. 替换@get变量引用
      var processedRule = _replaceGetVariables(cleanRule, context: context);

      // 2.5. 替换JSONPath模板变量
      processedRule = _replaceJsonPathTemplates(processedRule, content);

      // 2.55. 替换 ${...} 模板变量（兼容部分书源的 JS 模板字符串风格）
      processedRule = _replaceDollarTemplateVariables(processedRule, content);

      // 2.6. JS 模板变量忽略（不支持 async）
      if (processedRule.contains('{{java.')) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.ruleAnalyzer,
          'Sync analyze does not support JS templates: $processedRule',
        );
        // 尝试继续，或者返回 error string?
        // 通常 getString 用于提取简单选择器，不涉及 JS 模板
      }

      // Convert content to string... (simplified)
      String contentStr = content.toString();
      if (content is dom.Element) contentStr = content.outerHtml;

      // Pure JSONPath template
      if (isPureJsonPathTemplate) return processedRule;

      if (processedRule.trim().isEmpty) return null;

      if (isPureGet && processedRule.isNotEmpty) return processedRule;

      if (containsVariableRef && !_containsSelectorSyntax(processedRule)) {
        return processedRule;
      }

      if (isGetWithSimpleOp && processedRule.isNotEmpty) {
        final beforeOperator = processedRule
            .replaceAll(
              RegExp(r'@(text|html|src|href|id|class)$', caseSensitive: false),
              '',
            )
            .trim();
        // ... looksLikeCss check ...
        // Simplify for sync: if not looks like css, return value
        final looksLikeCss =
            beforeOperator.startsWith(RegExp(r'[.#\[]')) ||
            beforeOperator.contains(RegExp(r'[@.]')) ||
            (beforeOperator.isNotEmpty &&
                beforeOperator.codeUnitAt(0) >= 97 &&
                beforeOperator.codeUnitAt(0) <= 122);

        if (!looksLikeCss) return beforeOperator;
      }

      rule = processedRule;
      final firstLogicalOperator = _firstLogicalOperator(rule);

      // && operator
      if (firstLogicalOperator == '&&' &&
          !_isRegexRule(rule) &&
          !_isJavaScriptRule(rule)) {
        final andRules = _splitByAndOperator(rule);
        if (andRules.length > 1) {
          // ... merge logic sync ...
          // For brevity, defaulting to string concatenation for now unless selector logic implies list
          // Actually, implementing properly:
          final mergedList = <dynamic>[];
          for (final part in andRules) {
            final res = _analyzeSingleRuleSync(
              part.trim(),
              content,
              baseUrl: baseUrl,
              context: context,
              resolveUrlAttributes: resolveUrlAttributes,
            );
            if (res != null) {
              if (res is List) {
                mergedList.addAll(res);
              } else {
                mergedList.add(res);
              }
            }
          }
          if (mergedList.isNotEmpty) {
            // Check if we should join (if text rule) or return list (if selector rule)
            // Simplified: return list if we have list, let caller handle join if needed
            // But wait, existing logic is specific.
            return mergedList; // Simplified
          }
          return null;
        }
      }

      // || operator
      if (firstLogicalOperator == '||' &&
          !_isRegexRule(rule) &&
          !_isJavaScriptRule(rule)) {
        final orRules = _splitByOrOperator(rule);
        for (final orRule in orRules) {
          final res = _analyzeSingleRuleSync(
            orRule.trim(),
            content,
            baseUrl: baseUrl,
            context: context,
            resolveUrlAttributes: resolveUrlAttributes,
          );
          if (res != null) {
            if (res is List && res.isNotEmpty) return res;
            if (res is! List && res.toString().isNotEmpty) return res;
          }
        }
        return null;
      }

      // %% operator
      if (firstLogicalOperator == '%%' &&
          !_isRegexRule(rule) &&
          !_isJavaScriptRule(rule)) {
        final parts = _splitByPercentOperator(rule);
        if (parts.length >= 2) {
          final r1 = _analyzeSingleRuleSync(
            parts[0].trim(),
            content,
            baseUrl: baseUrl,
          );
          final results = <dynamic>[r1];
          for (final part in parts.skip(1)) {
            results.add(
              _analyzeSingleRuleSync(part.trim(), content, baseUrl: baseUrl),
            );
          }
          final merged = _interleavePercentResults(results);
          return merged.isEmpty ? null : merged;
        }
      }

      // JS Rules -> Throw or return null
      if (_isJavaScriptRule(rule) || rule.startsWith('<js>')) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.ruleAnalyzer,
          'Sync analyze does not support JS rules: $rule',
        );
        return null;
      }

      // Simple Field Name (JSON/Map)
      if (_isSimpleFieldName(processedRule)) {
        // ... logic for Map extraction sync ...
        if (content is Map) {
          if (content.containsKey(processedRule)) {
            return content[processedRule]?.toString();
          }
        }
        // DOM simple field
        final isSimpleField = _isSimpleFieldName(processedRule);
        if (isSimpleField) {
          final domVal = _extractSimpleFieldFromDomContent(
            processedRule,
            content,
            baseUrl: baseUrl,
            resolveUrlAttributes: resolveUrlAttributes,
          );
          if (domVal != null) return domVal;
        }
      }

      // Priority 1: @CSS:
      final lowerRule = rule.toLowerCase();
      if (lowerRule.startsWith('@css:')) {
        return _executeCssSelectorSync(
          rule.substring(5),
          content,
          baseUrl: baseUrl,
          resolveUrlAttributes: resolveUrlAttributes,
        );
      }

      // Priority 2: @@
      if (rule.startsWith('@@')) {
        return _executeCssSelectorSync(
          rule.substring(2),
          content,
          baseUrl: baseUrl,
          resolveUrlAttributes: resolveUrlAttributes,
        );
      }

      // Priority 3: @XPath:
      if (lowerRule.startsWith('@xpath:')) {
        return _executeXPathSync(
          rule.substring(7),
          content,
          baseUrl: baseUrl,
          resolveUrlAttributes: resolveUrlAttributes,
        );
      }

      // Priority 4: @Json:
      if (lowerRule.startsWith('@json:')) {
        return _executeJsonPathSync(rule.substring(6), content);
      }

      final isJsonContent = _isJsonContentString(contentStr);
      if (rule.startsWith(':') && isJsonContent) {
        return _executeJsonPathSync(rule, contentStr);
      }

      // Default logic (CSS/Json/XPath detection)
      // Explicit regex check
      if (_isRegexRule(rule)) {
        // e.g. :regex
        return _executeRegexSync(rule, contentStr);
      }

      if (isJsonContent) {
        // Try JSONPath
        if (_isJsonPathRule(rule) ||
            rule.startsWith(r'$.') ||
            rule.startsWith(r'$[')) {
          return _executeJsonPathSync(rule, contentStr);
        }
      } else {
        // Default to CSS or XPath
        if (rule.startsWith('//') || rule.startsWith('/')) {
          return _executeXPathSync(rule, content, baseUrl: baseUrl);
        }
        return _executeCssSelectorSync(
          rule,
          content,
          baseUrl: baseUrl,
          resolveUrlAttributes: resolveUrlAttributes,
        );
      }

      return null;
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.ruleAnalyzer,
        'Sync analyze failed',
        error: e,
      );
      return null;
    }
  }

  /// 同步版本：执行 CSS 选择器
  dynamic _executeCssSelectorSync(
    String rule,
    dynamic content, {
    String? baseUrl,
    bool resolveUrlAttributes = true,
  }) {
    var processedRule = rule;
    if (rule.startsWith('@css:')) processedRule = rule.substring(5).trim();

    final parsedParts = _parseRule(processedRule);
    dynamic currentContent = content;

    for (final part in parsedParts) {
      // if (part.isSeparator) continue;

      if (part.selector.isNotEmpty) {
        currentContent = _applyCssSelectorSync(part.selector, currentContent);
      }

      if (part.indices != null && currentContent is List) {
        currentContent = part.selectIndices(currentContent);
      } else if (part.index != null) {
        if (currentContent is List) {
          int idx = part.index!;
          if (idx < 0) idx += currentContent.length;
          if (idx >= 0 && idx < currentContent.length) {
            currentContent = currentContent[idx];
          } else {
            return null;
          }
        }
      } else if (part.indexRange != null) {
        if (currentContent is List) {
          currentContent = part.excludeMode
              ? part.indexRange!.applyExclude(currentContent)
              : part.indexRange!.apply(currentContent);
        }
      }

      if (part.attribute != null) {
        currentContent = _extractAttributeSync(
          currentContent,
          part.attribute!,
          baseUrl,
          resolveUrlAttributes,
        );
      }
    }
    return currentContent;
  }

  dynamic _applyCssSelectorSync(String selector, dynamic content) {
    final normalizedSelector = _normalizeSelector(selector);
    if (content is dom.Element) {
      return _safeQuerySelectorAll(content, normalizedSelector);
    } else if (content is List) {
      final res = <dom.Element>[];
      for (final item in content) {
        if (item is dom.Element) {
          res.addAll(_safeQuerySelectorAll(item, normalizedSelector));
        }
      }
      return res;
    } else if (content is dom.Document) {
      return _safeQuerySelectorAll(content, normalizedSelector);
    } else if (_isJsElementDataMap(content)) {
      final element = _tryParseDomElementFromJsElementData(content);
      if (element != null) {
        return _safeQuerySelectorAll(element, normalizedSelector);
      }
      return <dom.Element>[];
    } else if (content is String) {
      try {
        final document = parse(content);
        final root = document.body ?? document.documentElement;
        if (root == null) {
          return <dom.Element>[];
        }
        return _safeQuerySelectorAll(root, normalizedSelector);
      } catch (error) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.ruleAnalyzer,
          '同步 CSS 选择器解析失败: '
          '${DiagnosticLogger.truncate(normalizedSelector)} ($error)',
        );
        return <dom.Element>[];
      }
    }
    return <dom.Element>[];
  }

  dynamic _extractAttributeSync(
    dynamic content,
    String attribute,
    String? baseUrl,
    bool resolve,
  ) {
    List<String> collectTextValues(dynamic value) {
      final values = <String>[];

      void addValue(dynamic item) {
        if (item == null) return;
        if (item is List) {
          for (final nested in item) {
            addValue(nested);
          }
          return;
        }
        final text = item.toString().trim();
        if (text.isNotEmpty) {
          values.add(text);
        }
      }

      addValue(value);
      return values;
    }

    if (content is List) {
      final values = <String>[];
      for (final item in content) {
        final extracted = _extractAttributeSync(
          item,
          attribute,
          baseUrl,
          resolve,
        );
        values.addAll(collectTextValues(extracted));
      }
      if (values.isEmpty) {
        return null;
      }
      return values.length == 1 ? values.first : values;
    }

    if (content is! dom.Element) {
      return null;
    }

    final attrKey = attribute.trim();
    if (attrKey.isEmpty) {
      return null;
    }

    final lowerAttr = attrKey.toLowerCase();

    // 同步分支与异步分支对齐：补齐 @innerHtml 语义
    if (lowerAttr == 'innerhtml') {
      final clone = content.clone(true);
      clone.querySelectorAll('script').forEach((e) => e.remove());
      clone.querySelectorAll('style').forEach((e) => e.remove());
      final innerHtml = clone.innerHtml.trim();
      return innerHtml.isEmpty ? null : innerHtml;
    }

    // 与异步分支复用同一套简单字段提取语义，避免 java.getString 与主流程行为分叉
    final simpleFieldValue = _extractSimpleFieldFromDomElement(
      attrKey,
      content,
      baseUrl: baseUrl,
      resolveUrlAttributes: resolve,
    );
    if (simpleFieldValue != null && simpleFieldValue.isNotEmpty) {
      return simpleFieldValue;
    }

    String? value;
    if (content.attributes.containsKey(attrKey)) {
      value = content.attributes[attrKey];
    } else if (content.attributes.containsKey(lowerAttr)) {
      value = content.attributes[lowerAttr];
    }

    if (value == null) {
      return null;
    }

    final trimmedValue = value.trim();
    if (trimmedValue.isEmpty) {
      return null;
    }

    if (resolve &&
        baseUrl != null &&
        (lowerAttr == 'href' || lowerAttr == 'src')) {
      return _resolveUrl(trimmedValue, baseUrl);
    }

    return trimmedValue;
  }

  dynamic _executeXPathSync(
    String rule,
    dynamic content, {
    String? baseUrl,
    bool resolveUrlAttributes = true,
  }) {
    final xpathContent = content is dom.Element
        ? content
        : content?.toString() ?? '';
    return EnhancedXPathParser.executeXPath(
      rule,
      xpathContent,
      baseUrl: resolveUrlAttributes ? baseUrl : null,
    );
  }

  dynamic _executeJsonPathSync(String rule, dynamic content) {
    String contentStr;
    if (content is String) {
      contentStr = content;
    } else if (content is Map || content is List) {
      contentStr = jsonEncode(content);
    } else {
      contentStr = content.toString();
    }
    return EnhancedJsonPathParser.executeJsonPath(rule, contentStr);
  }

  dynamic _executeRegexSync(String rule, String content) {
    String regexRule = rule;
    if (regexRule.startsWith(':')) {
      regexRule = regexRule.substring(1);
    } else if (regexRule.startsWith('regex:')) {
      regexRule = regexRule.substring(6);
    }
    // Handle :regex without rule (unlikely in direct call but safe check)
    if (regexRule.isEmpty) return content;

    return EnhancedRegexParser.executeRegex(regexRule, content);
  }

  /// 解析单个规则（异步，支持 JS）
  Future<dynamic> _analyzeSingleRule(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    bool resolveUrlAttributes = true,
    bool expandRegexGroups = true,
  }) async {
    try {
      if (expandRegexGroups) {
        final expandedRule = _expandRegexGroupReferencesFromContent(
          rule,
          content,
        );
        if (expandedRule != rule) {
          return await _analyzeSingleRule(
            expandedRule,
            content,
            baseUrl: baseUrl,
            context: context,
            resolveUrlAttributes: resolveUrlAttributes,
            expandRegexGroups: false,
          );
        }
      }

      // 1. 检测@put后缀并获取要存储的变量名
      final (cleanRule, variableName) = _detectPutRule(rule);

      // 1.5. 如果是JSON格式的@put，特殊处理
      if (variableName == '_JSON_PUT_') {
        final putRule = _currentContext.pendingPutRule ?? rule;
        _currentContext.pendingPutRule = null;
        await _processJsonPut(putRule, content);
        return null; // JSON @put规则返回null
      }

      // 1.55. 如果是键值对格式的@put，处理副作用但继续执行主规则
      if (variableName == '_KEYVALUE_PUT_' &&
          _currentContext.pendingPutRule != null) {
        // 处理@put部分（作为副作用）
        await _processJsonPut(_currentContext.pendingPutRule!, content);
        // 清空临时变量
        _currentContext.pendingPutRule = null;
        // 继续处理主规则（不返回）
      }

      // 1.57. 检测并处理复合规则（例如：JSONPath@js: 或 CSS@js:）
      // 这种规则包含两部分：前缀规则（JSONPath/CSS/XPath 等）+ @js: 后处理
      // 例如：$.data.current_chapter.chapter_img_list@js:\nheader={...}
      if (cleanRule.contains('@js:') &&
          !cleanRule.startsWith('@js:') &&
          !cleanRule.startsWith('<js>')) {
        final jsIndex = cleanRule.indexOf('@js:');
        if (jsIndex > 0) {
          // 分割规则：前缀规则 + JavaScript 处理
          final prefixRule = cleanRule.substring(0, jsIndex).trim();
          final jsRule = cleanRule.substring(jsIndex).trim(); // 包含 @js:

          DiagnosticLogger.log(
            DiagnosticLogger.ruleAnalyzer,
            '检测到复合规则：前缀规则="${DiagnosticLogger.truncate(prefixRule)}" + JS处理(${jsRule.length}字符)',
          );

          // 步骤1：执行前缀规则获取中间结果
          final intermediateResult = await _analyzeSingleRule(
            prefixRule,
            content,
            baseUrl: baseUrl,
            context: context,
            resolveUrlAttributes: false,
          );

          if (intermediateResult == null) {
            DiagnosticLogger.logWarning(
              DiagnosticLogger.ruleAnalyzer,
              '复合规则的前缀规则返回 null，跳过 JS 处理',
            );
            return null;
          }

          // 步骤2：将中间结果作为内容传递给 JavaScript 处理
          // JavaScript 可以通过 result 变量访问这个中间结果
          // 重要：根据数组元素类型决定如何传递
          // - Element 列表：保持原样传递，由 JavaScript 执行器转换为 JS 对象
          // - 简单类型列表：转换为换行符分隔的字符串（JSONPath 结果）
          DiagnosticLogger.log(
            DiagnosticLogger.ruleAnalyzer,
            '复合规则中间结果 - 类型: ${intermediateResult.runtimeType}, 值预览: ${DiagnosticLogger.truncate(intermediateResult.toString(), maxLength: 200)}',
          );

          dynamic contentForJs = intermediateResult;
          if (intermediateResult is List) {
            // 检查是否为 Element 列表（包括空列表的情况）
            final isElementList =
                intermediateResult.isEmpty ||
                (intermediateResult.isNotEmpty &&
                    intermediateResult.first is dom.Element);

            if (isElementList) {
              // Element 列表（包括空列表）：保持原样传递
              DiagnosticLogger.log(
                DiagnosticLogger.ruleAnalyzer,
                'Element 列表，保持原样传递到 JavaScript，共 ${intermediateResult.length} 项',
              );
              contentForJs = intermediateResult;
            } else {
              // 简单类型列表：转换为换行符分隔字符串
              contentForJs = intermediateResult.join('\n');
              DiagnosticLogger.log(
                DiagnosticLogger.ruleAnalyzer,
                '将数组结果转换为换行符分隔的字符串，共 ${intermediateResult.length} 项',
              );
            }
          } else {
            DiagnosticLogger.log(
              DiagnosticLogger.ruleAnalyzer,
              '中间结果不是数组，直接使用 (类型: ${intermediateResult.runtimeType})',
            );
          }

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            '执行 JS 处理，中间结果类型: ${intermediateResult.runtimeType}，转换后: ${contentForJs.runtimeType}',
          );

          final finalResult = await _analyzeSingleRule(
            jsRule,
            contentForJs,
            baseUrl: baseUrl,
            context: context,
            resolveUrlAttributes: resolveUrlAttributes,
          );

          // 如果有变量名，存储最终结果
          _storeRuleResult(variableName, finalResult);
          return finalResult;
        }
      }

      // 1.6. 检测是否为纯@get规则（只包含@get，没有其他内容）
      final isPureGet = _isPureGetRule(cleanRule);
      // 1.7. 检测是否为 @get + 简单操作符模式
      final isGetWithSimpleOp = _isGetWithSimpleOperator(cleanRule);
      // 1.8. 检测是否为纯JSONPath模板规则（支持 {{$.xxx}} 和 {$.xxx} 格式）
      final isPureJsonPathTemplate = _isPureJsonPathTemplate(cleanRule);
      // 1.9. 检测原始规则是否包含变量引用（在替换之前）
      // 支持 @get:、{{$.xxx}} 和 {$.xxx} 格式
      final containsVariableRef =
          cleanRule.contains('@get:') ||
          cleanRule.contains('{{') ||
          cleanRule.contains(r'{$.') ||
          cleanRule.contains(r'${');

      // 2. 替换@get变量引用
      var processedRule = _replaceGetVariables(cleanRule, context: context);

      // 2.5. 替换JSONPath模板变量
      // 支持两种格式：{{$.xxx}} 和 {$.xxx}（Legado 兼容）
      // 这些变量不是从 RuleContext 中获取，而是从当前content（JSON）中提取
      processedRule = _replaceJsonPathTemplates(processedRule, content);

      // 2.6. 替换 JavaScript 模板变量
      // 处理 {{java.xxx}} 格式的模板，需要通过 JS 引擎执行
      // 例如：{{java.getString('$.isfinish')=='true'?'已完结':'连载中'}}
      processedRule = await _replaceJsTemplates(
        processedRule,
        content,
        baseUrl: baseUrl,
        context: context,
      );

      // 2.7. 替换 ${...} 模板变量（兼容部分书源的 JS 模板字符串风格）
      processedRule = _replaceDollarTemplateVariables(processedRule, content);

      // Convert content to string for logging
      String contentStr;
      if (content is dom.Element) {
        contentStr = content.outerHtml;
      } else if (content is List &&
          content.isNotEmpty &&
          content.first is dom.Element) {
        // Element 列表：使用描述性字符串，避免序列化失败
        contentStr = 'List<Element>(${content.length} items)';
      } else if (_isJsElementDataMap(content)) {
        // JS 元素数据（来自 @js 返回）：按 HTML 处理，避免被误判为 JSON
        contentStr = (content['html'] ?? '').toString();
      } else if (content is List &&
          content.isNotEmpty &&
          _isJsElementDataMap(content.first)) {
        // JS 元素数据列表：拼接 HTML，避免被误判为 JSON
        contentStr = content
            .map((e) => e is Map ? (e['html'] ?? '').toString() : '')
            .where((e) => e.isNotEmpty)
            .join('\n');
      } else if (content is Map || content is List) {
        contentStr = jsonEncode(content);
      } else {
        contentStr = content.toString();
      }

      // Log rule analysis start for debugging
      if (processedRule.length < 200) {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'Analyzing rule: ${DiagnosticLogger.truncate(processedRule)} (content type: ${content.runtimeType}, length: ${contentStr.length})',
        );
      }

      // 特殊处理：如果原规则是纯JSONPath模板，直接返回替换后的值
      // 注意：即使替换结果为空也要返回空字符串，表示模板变量不存在
      // 必须在空规则检查之前，否则空字符串会被当作 null 返回
      if (isPureJsonPathTemplate) {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'Pure JSONPath template rule, returning value directly: "${DiagnosticLogger.truncate(processedRule)}"',
        );
        return processedRule;
      }

      // 如果处理后的规则为空，返回null
      if (processedRule.trim().isEmpty) {
        // 如果规则为空但有变量名，也返回null（不存储）
        return null;
      }

      // 特殊处理：如果原规则是纯@get，直接返回替换后的值
      if (isPureGet && processedRule.isNotEmpty) {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'Pure @get rule, returning value directly',
        );
        return processedRule;
      }

      // 特殊处理：如果原规则包含 JSONPath 模板变量（但不是纯模板），
      // 且替换后的结果不再包含选择器语法，直接返回替换后的文本
      // 例如：{{$.cateFineName||$.categoryName}}-{{$.latestChapterTime}}
      // 替换后变成：玄幻-2024-01-01（纯文本，不再是选择器）
      if (containsVariableRef && !_containsSelectorSyntax(processedRule)) {
        // 注意：即使 processedRule 为空也要返回，表示模板替换结果为空
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'JSONPath template replaced to plain text, returning directly: ${DiagnosticLogger.truncate(processedRule)}',
        );
        return processedRule;
      }

      // 特殊处理：如果是 @get + 简单操作符，且替换后不像CSS规则，直接返回变量值
      if (isGetWithSimpleOp && processedRule.isNotEmpty) {
        // 检查替换后的字符串是否看起来像CSS选择器
        // CSS选择器通常以 . # [ 或字母开头（标签选择器），且不包含@text等后缀前的中文或纯文本
        final beforeOperator = processedRule
            .replaceAll(
              RegExp(r'@(text|html|src|href|id|class)$', caseSensitive: false),
              '',
            )
            .trim();

        // 如果去掉操作符后，开头不是CSS选择器符号，则认为是纯文本值
        final looksLikeCss =
            beforeOperator.startsWith(RegExp(r'[.#\[]')) ||
            beforeOperator.contains(RegExp(r'[@.]')) ||
            (beforeOperator.isNotEmpty &&
                beforeOperator.codeUnitAt(0) >= 97 &&
                beforeOperator.codeUnitAt(0) <= 122); // a-z

        if (!looksLikeCss) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            '@get with simple operator on non-CSS value, returning variable value: ${DiagnosticLogger.truncate(beforeOperator)}',
          );
          // 返回纯变量值（已去除操作符）
          return beforeOperator;
        }
      }

      // 使用处理后的规则替换原规则
      rule = processedRule;

      // 对齐 Legado：在 AND/OR 等操作符之前处理 `##` 正则替换
      //
      // 关键修复：
      // - 旧实现遇到 `##` 会走同步解析路径，而同步 CSS 解析不支持 String→DOM，
      //   导致 `.novelcontent@html##...` 等常见正文规则返回 null（最终章节内容为空）。
      // - 这里按 Kotlin 逻辑：先执行 baseRule（可为空，表示使用当前 content），再应用 replaceRegex。
      final (:baseRule, :replaceRegex, :replacement, :replaceFirst) =
          _splitReplaceRegex(rule);
      if (replaceRegex != null) {
        final trimmedBaseRule = baseRule.trim();

        dynamic rawResult;
        if (trimmedBaseRule.isEmpty) {
          rawResult = content;
        } else {
          rawResult = await _analyzeSingleRule(
            trimmedBaseRule,
            content,
            baseUrl: baseUrl,
            context: context,
            resolveUrlAttributes: resolveUrlAttributes,
          );
        }

        if (rawResult == null) {
          _storeRuleResult(variableName, null);
          return null;
        }

        final replaced = _applyReplaceRegex(
          rawResult,
          replaceRegex,
          replacement,
          replaceFirst,
        );
        _storeRuleResult(variableName, replaced);
        return replaced;
      }

      final trimmedRule = rule.trim();
      if (trimmedRule.contains('<js>') &&
          trimmedRule.contains('</js>') &&
          !trimmedRule.endsWith('</js>') &&
          !trimmedRule.startsWith('<js>')) {
        final jsEndIndex = trimmedRule.indexOf('</js>');
        if (jsEndIndex != -1) {
          final jsRule = trimmedRule.substring(0, jsEndIndex + 5).trim();
          final suffixRule = trimmedRule.substring(jsEndIndex + 5).trim();

          if (suffixRule.isNotEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.ruleAnalyzer,
              '检测到 selector/js 后缀链式规则，拆分执行：前缀="${DiagnosticLogger.truncate(jsRule)}" + 后缀="${DiagnosticLogger.truncate(suffixRule)}"',
            );

            final jsResult = await _analyzeSingleRule(
              jsRule,
              content,
              baseUrl: baseUrl,
              context: context,
              resolveUrlAttributes: resolveUrlAttributes,
            );

            if (jsResult == null) {
              _storeRuleResult(variableName, null);
              return null;
            }

            final chainedResult = await analyze(
              suffixRule,
              jsResult,
              baseUrl: baseUrl,
              context: context,
            );
            _storeRuleResult(variableName, chainedResult);
            return chainedResult;
          }
        }
      }

      // 处理 && (AND) 操作符
      // 根据首个顶层逻辑分隔符决定分组，保持 Legado 的输入顺序语义。
      final firstLogicalOperator = _firstLogicalOperator(rule);
      if (firstLogicalOperator == '&&' &&
          !_isRegexRule(rule) &&
          !_isJavaScriptRule(rule)) {
        final andRules = _splitByAndOperator(rule);
        if (andRules.length > 1) {
          // 判断是否包含模板占位符或纯文本
          final hasTemplatePlaceholder =
              cleanRule.contains(r'{$.') || cleanRule.contains(r'{{$.');
          bool hasSelectorRule = false;
          bool hasJsonPathRule = false;
          final partResults = <dynamic>[];

          // 检查是否有选择器或 JSONPath 规则
          for (final part in andRules) {
            final trimmed = part.trim();
            if (trimmed.isEmpty) continue;
            if (_isCssSelector(trimmed) || _isXPathRule(trimmed)) {
              hasSelectorRule = true;
            } else if (_isJsonPathRule(trimmed)) {
              hasJsonPathRule = true;
            }
          }

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            'Processing AND rules: ${andRules.length} parts',
          );

          for (int i = 0; i < andRules.length; i++) {
            final andRule = andRules[i].trim();
            if (andRule.isEmpty) continue;

            DiagnosticLogger.logVerbose(
              DiagnosticLogger.ruleAnalyzer,
              'Executing AND rule ${i + 1}/${andRules.length}: ${DiagnosticLogger.truncate(andRule)}',
            );
            try {
              final result = await _analyzeSingleRule(
                andRule,
                content,
                baseUrl: baseUrl,
                context: context,
                resolveUrlAttributes: resolveUrlAttributes,
              );
              if (result != null) {
                partResults.add(result);
              }
            } catch (e) {
              DiagnosticLogger.logVerbose(
                DiagnosticLogger.ruleAnalyzer,
                'AND rule ${i + 1} failed: $e',
              );
            }
          }

          if (partResults.isEmpty) {
            return null;
          }

          final hasStructuredSelectorResult = partResults.any(
            _containsStructuredAndResult,
          );
          final shouldMergeAsList =
              !hasTemplatePlaceholder &&
              (hasSelectorRule || hasJsonPathRule) &&
              hasStructuredSelectorResult;

          if (shouldMergeAsList) {
            final mergedList = <dynamic>[];
            for (final result in partResults) {
              if (result is List) {
                mergedList.addAll(result);
              } else {
                mergedList.add(result);
              }
            }
            if (mergedList.isNotEmpty) {
              DiagnosticLogger.logVerbose(
                DiagnosticLogger.ruleAnalyzer,
                'AND rules merged list: ${mergedList.length} elements',
              );
              return mergedList;
            }
            return null;
          }

          final textFragments = <String>[];
          for (final result in partResults) {
            if (result is List) {
              for (final item in result) {
                final text = item?.toString().trim();
                if (text != null && text.isNotEmpty) {
                  textFragments.add(text);
                }
              }
            } else {
              final text = result.toString().trim();
              if (text.isNotEmpty) {
                textFragments.add(text);
              }
            }
          }

          if (textFragments.isNotEmpty) {
            final separator =
                !hasTemplatePlaceholder && (hasSelectorRule || hasJsonPathRule)
                ? '\n'
                : ' ';
            final combined = textFragments.join(separator);
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.ruleAnalyzer,
              'AND rules combined text: ${DiagnosticLogger.truncate(combined)}',
            );
            _storeRuleResult(variableName, combined);
            return combined;
          }
          return null;
        }
      }

      // 处理 %% (PERCENT) 操作符：按索引交错多个结果列表，和 Legado一致。
      if (firstLogicalOperator == '%%' &&
          !_isRegexRule(rule) &&
          !_isJavaScriptRule(rule)) {
        final parts = _splitByPercentOperator(rule);
        if (parts.length >= 2) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            'Processing PERCENT rules: interleave ${parts.length} parts',
          );

          try {
            final results = <dynamic>[];
            for (final part in parts) {
              results.add(
                await _analyzeSingleRule(
                  part.trim(),
                  content,
                  baseUrl: baseUrl,
                  context: context,
                  resolveUrlAttributes: resolveUrlAttributes,
                ),
              );
            }
            final merged = _interleavePercentResults(results);
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.ruleAnalyzer,
              'PERCENT rules interleaved: ${merged.length} items',
            );
            if (merged.isNotEmpty) return merged;
          } catch (e) {
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.ruleAnalyzer,
              'PERCENT rule failed: $e',
            );
          }
          return null;
        }
      }

      // 处理 || (OR) 操作符 - 逐个尝试直到有规则成功
      if (firstLogicalOperator == '||' &&
          !_isRegexRule(rule) &&
          !_isJavaScriptRule(rule)) {
        final orRules = _splitByOrOperator(rule);
        if (orRules.length > 1) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            'Processing OR rules: ${orRules.length} alternatives',
          );
          for (int i = 0; i < orRules.length; i++) {
            final orRule = orRules[i];
            final trimmedRule = orRule.trim();
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.ruleAnalyzer,
              'Trying OR rule ${i + 1}/${orRules.length}: ${DiagnosticLogger.truncate(trimmedRule)}',
            );
            try {
              final result = await _analyzeSingleRule(
                trimmedRule,
                content,
                baseUrl: baseUrl,
                context: context,
                resolveUrlAttributes: resolveUrlAttributes,
              );
              // Return the first non-null, non-empty result
              if (result != null) {
                if (result is List && result.isNotEmpty) {
                  DiagnosticLogger.logVerbose(
                    DiagnosticLogger.ruleAnalyzer,
                    'OR rule ${i + 1} succeeded with ${result.length} results',
                  );
                  return result;
                } else if (result is! List && result.toString().isNotEmpty) {
                  DiagnosticLogger.logVerbose(
                    DiagnosticLogger.ruleAnalyzer,
                    'OR rule ${i + 1} succeeded',
                  );
                  return result;
                }
              }
            } catch (e, stackTrace) {
              // 某个规则失败时记录日志并继续尝试后续规则
              DiagnosticLogger.logError(
                DiagnosticLogger.ruleAnalyzer,
                'OR rule ${i + 1}/${orRules.length} 解析失败: ${DiagnosticLogger.truncate(trimmedRule)}',
                error: e,
                stackTrace: stackTrace,
              );
            }
          }
          // All rules failed, return null
          DiagnosticLogger.logWarning(
            DiagnosticLogger.ruleAnalyzer,
            'All ${orRules.length} OR rules failed for: ${DiagnosticLogger.truncate(rule)}',
          );
          return null;
        }
      }

      // 特殊处理：支持 `<js>...</js>` 后直接拼接选择器规则（对齐 Legado 常见写法）
      // 例如：<js>JSON.stringify(list)</js>$[*]
      // 旧实现会把 `</js>` 后的内容一并当作 JS 执行，导致 `Unexpected token '<'`

      if (trimmedRule.startsWith('<js>') &&
          trimmedRule.contains('</js>') &&
          !trimmedRule.endsWith('</js>')) {
        final jsEndIndex = trimmedRule.lastIndexOf('</js>');
        if (jsEndIndex != -1) {
          final jsRule = trimmedRule.substring(0, jsEndIndex + 5).trim();
          final suffixRule = trimmedRule.substring(jsEndIndex + 5).trim();

          if (suffixRule.isNotEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.ruleAnalyzer,
              '检测到 <js> 后缀链式规则，拆分执行：JS(${jsRule.length}字符) + 后缀="${DiagnosticLogger.truncate(suffixRule)}"',
            );

            final jsResult = await _executeJavaScript(
              jsRule,
              content, // 传递原始 content（可能是 List<Element>）
              baseUrl: baseUrl,
              context: context,
            );

            // JS 执行失败或返回 null：直接返回 null（不再继续解析后缀）
            if (jsResult == null) {
              _storeRuleResult(variableName, null);
              return null;
            }

            final chainedResult = await _analyzeSingleRule(
              suffixRule,
              jsResult,
              baseUrl: baseUrl,
              context: context,
              resolveUrlAttributes: resolveUrlAttributes,
            );

            _storeRuleResult(variableName, chainedResult);
            return chainedResult;
          }
        }
      }

      // JavaScript规则
      if (_isJavaScriptRule(rule)) {
        final result = await _executeJavaScript(
          rule,
          content, // 传递原始 content（可能是 List<Element>）而不是 contentStr
          baseUrl: baseUrl,
          context: context,
        );
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'JS rule result type: ${result.runtimeType}',
        );
        _storeRuleResult(variableName, result);
        return result;
      }

      // 特殊处理：如果规则是 URL 模板（以 http:// 或 https:// 开头）且包含变量引用
      // 直接返回替换后的 URL，不当作选择器处理
      // 这种情况常见于 tocUrl 等配置项，它们是固定的 URL 模板，只需要替换变量
      // 必须在 CSS 选择器检查之前，因为 URL 包含 : 和 . 会被误判为 CSS 选择器
      if (containsVariableRef &&
          (rule.startsWith('http://') || rule.startsWith('https://'))) {
        // 规则是 URL 模板，已经被 _replaceGetVariables 替换过
        // 直接返回替换后的 URL 字符串（processedRule，不是 rule！）
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          '规则是 URL 模板且包含变量引用，直接返回替换后的 URL: ${DiagnosticLogger.truncate(processedRule)}',
        );
        return processedRule; // 修复：返回 processedRule 而不是 rule
      }

      // 特殊处理：如果规则包含变量引用且内容为空，也直接返回替换后的规则
      // 这处理了一些边缘情况，比如测试中传入空字符串的情况
      if (containsVariableRef &&
          (content == null ||
              contentStr.isEmpty ||
              contentStr.trim().isEmpty)) {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          '规则包含变量引用且内容为空，直接返回替换后的规则: ${DiagnosticLogger.truncate(processedRule)}',
        );
        return processedRule; // 修复：返回 processedRule 而不是 rule
      }

      // 特殊处理：如果 content 是 Map/JSON字符串 且规则是简单字段名，直接提取值
      // 这是 Legado 原版的行为：当内容是 JSON 对象时，简单字段名会被当作 JSON 属性访问
      // 例如：规则 "text" 对应 Map["text"]，规则 "href" 对应 Map["href"]
      // 简单字段名的判断：不包含 CSS/XPath/JSONPath 的特殊字符（.#@[]/: 等）
      // 修复：支持 JSON 字符串作为 content（常见于 init 规则返回对象后被 jsonEncode 的情况）
      if (_isSimpleFieldName(processedRule)) {
        Map<String, dynamic>? contentMap;

        if (content is Map) {
          // 直接使用 Map，安全转换（防止非 String key 导致 TypeError）
          try {
            contentMap = Map<String, dynamic>.from(content);
          } catch (_) {
            // Map 包含非 String key，直接用原 Map 做索引（不转换）
            if (content.containsKey(processedRule)) {
              final fieldValue = content[processedRule];
              DiagnosticLogger.log(
                DiagnosticLogger.ruleAnalyzer,
                'Map 字段直接提取（原 Map）: 规则="$processedRule", 值=${fieldValue?.toString().length ?? 0}字符',
              );
              _storeRuleResult(variableName, fieldValue?.toString());
              return fieldValue?.toString();
            }
          }
        } else if (content is String && content.trim().startsWith('{')) {
          // 尝试解析 JSON 字符串为 Map
          try {
            final decoded = jsonDecode(content);
            if (decoded is Map) {
              contentMap = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {
            // 解析失败，忽略，继续其他规则类型处理
          }
        }

        if (contentMap != null) {
          dynamic fieldValue;

          if (contentMap.containsKey(processedRule)) {
            fieldValue = contentMap[processedRule];
          } else {
            // 兼容 JS 元素数据：属性通常存放在 attrs 里（例如 href/src/class）
            final attrs = contentMap['attrs'];
            if (attrs is Map && attrs.containsKey(processedRule)) {
              fieldValue = attrs[processedRule];
            }
          }

          if (fieldValue != null) {
            var fieldString = fieldValue.toString();
            // 对齐 DOM 行为：href/src 可按 baseUrl 解析为绝对路径
            if (resolveUrlAttributes &&
                baseUrl != null &&
                (processedRule == 'href' || processedRule == 'src')) {
              fieldString = _resolveUrl(fieldString, baseUrl);
            }

            DiagnosticLogger.log(
              DiagnosticLogger.ruleAnalyzer,
              'JSON/Map 字段直接提取: 规则="$processedRule", 值=${fieldString.length}字符',
            );
            _storeRuleResult(variableName, fieldString);
            return fieldString;
          }
        }
      }

      // 特殊处理：如果 content 是 DOM 元素/元素列表 且规则是简单字段名，
      // 直接从元素中提取值（对齐 legado 原版：章节规则常见 chapterName="text", chapterUrl="href"）
      final isSimpleField = _isSimpleFieldName(processedRule);
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'DOM 简单字段检查: rule="$processedRule", isSimpleField=$isSimpleField, contentType=${content.runtimeType}',
      );
      if (isSimpleField) {
        final domFieldValue = _extractSimpleFieldFromDomContent(
          processedRule,
          content,
          baseUrl: baseUrl,
          resolveUrlAttributes: resolveUrlAttributes,
        );
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'DOM 简单字段提取结果: value=${domFieldValue?.toString().length ?? 0}字符',
        );
        if (domFieldValue != null) {
          _storeRuleResult(variableName, domFieldValue);
          return domFieldValue;
        }
      }

      // ========== 规则类型判断 ==========
      // 与 Legado 原版对齐 (AnalyzeRule.kt:546-579)
      // 优先级顺序：
      // 1. 显式前缀 (@CSS:, @@, @XPath:, @Json:) - 最高优先级
      // 2. 隐式 JSON (isJSON || $. || $[)
      // 3. 隐式 XPath (/ 开头)
      // 4. 默认 CSS/JSOUP

      final lowerRule = rule.toLowerCase();

      // 检测内容是否为 JSON
      final bool isJsonContent = _isJsonContentString(contentStr);

      // 优先级1: 显式 @CSS: 前缀 → CSS/JSOUP
      if (lowerRule.startsWith('@css:')) {
        final cssRule = rule.substring(5); // 去掉 @css: 前缀
        final result = await _executeCssSelector(
          cssRule,
          content,
          baseUrl: baseUrl,
          context: context,
          resolveUrlAttributes: resolveUrlAttributes,
        );
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级2: @@ 转义前缀 → CSS/JSOUP (去掉 @@ 后按默认处理)
      if (rule.startsWith('@@')) {
        final escapedRule = rule.substring(2);
        if (content is dom.Element && _isSimpleFieldName(escapedRule)) {
          final field = _extractSimpleFieldFromDomContent(
            escapedRule,
            content,
            baseUrl: baseUrl,
            resolveUrlAttributes: resolveUrlAttributes,
          );
          if (field != null) {
            _storeRuleResult(variableName, field);
            return field;
          }
        }
        final result = await _executeCssSelector(
          escapedRule,
          content,
          baseUrl: baseUrl,
          context: context,
          resolveUrlAttributes: resolveUrlAttributes,
        );
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级3: 显式 @XPath: 前缀 → XPath
      if (lowerRule.startsWith('@xpath:')) {
        final xpathRule = rule.substring(7); // 去掉 @xpath: 前缀
        // 检测是否有 <js> 后缀
        if (xpathRule.contains('<js>') && xpathRule.contains('</js>')) {
          final result = await _executeXPathWithJs(
            xpathRule,
            content,
            baseUrl: baseUrl,
            context: context,
          );
          _storeRuleResult(variableName, result);
          return result;
        }
        // 优先传递 dom.Element，避免重新解析丢失表格结构
        // 兼容：@js 返回的元素数据 Map 需要先转回 dom.Element
        final xpathContent = content is dom.Element
            ? content
            : (_tryParseDomElementFromJsElementData(content) ?? contentStr);
        final result = EnhancedXPathParser.executeXPath(
          xpathRule,
          xpathContent,
          baseUrl: baseUrl,
        );
        if (result is List) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.execXPath,
            'XPath (explicit) returned ${result.length} elements',
          );
        }
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级4: 显式 @Json: 前缀 → JSONPath
      if (lowerRule.startsWith('@json:')) {
        final jsonPathRule = rule.substring(6); // 去掉 @json: 前缀
        // 支持 JSONPath + <js> 后缀（例如 UC 小说 chapterList）
        if (jsonPathRule.contains('<js>') && jsonPathRule.contains('</js>')) {
          final result = await _executeJsonPathWithJs(
            jsonPathRule,
            contentStr,
            baseUrl: baseUrl,
            context: context,
          );
          _storeRuleResult(variableName, result);
          return result;
        }
        final result = EnhancedJsonPathParser.executeJsonPath(
          jsonPathRule,
          contentStr,
        );
        if (result is List) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.execJsonPath,
            'JSONPath (explicit) returned ${result.length} elements',
          );
        }
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级5: 隐式 JSON (isJSON || $. || $[) → JSONPath
      // 当内容是 JSON 时，所有无前缀规则都使用 JSONPath
      String checkRule = rule;
      if (rule.startsWith('-') || rule.startsWith('+')) {
        checkRule = rule.substring(1); // 处理排序前缀
      }
      if (isJsonContent ||
          checkRule.startsWith('\$.') ||
          checkRule.startsWith('\$[')) {
        // 对齐 legado Android：当内容是 JSON 时，部分规则只是“URL/文本模板”，不应当作 JSONPath 执行。
        // 典型场景：bookUrl/tocUrl 由固定前缀 + {{$.id}} 拼接而成，例如：
        //   /novel/{{$.novelId}}/chapters?readNum=1
        // 若走 JSONPath 解析会返回空，导致后续目录/详情解析失败。
        if (isJsonContent) {
          final trimmedRule = rule.trim();
          final isUrlText =
              trimmedRule.startsWith('http://') ||
              trimmedRule.startsWith('https://') ||
              trimmedRule.startsWith('data:') ||
              trimmedRule.startsWith('/');
          if (isUrlText) {
            _storeRuleResult(variableName, trimmedRule);
            return trimmedRule;
          }
        }

        // 支持 JSONPath + <js> 后缀
        if (rule.contains('<js>') && rule.contains('</js>')) {
          final result = await _executeJsonPathWithJs(
            rule,
            contentStr,
            baseUrl: baseUrl,
            context: context,
          );
          _storeRuleResult(variableName, result);
          return result;
        }
        final result = EnhancedJsonPathParser.executeJsonPath(rule, contentStr);
        if (result is List) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.execJsonPath,
            'JSONPath (implicit, isJson=$isJsonContent) returned ${result.length} elements',
          );
        }
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级6: 隐式 XPath (/ 开头) → XPath
      if (rule.startsWith('/') ||
          rule.startsWith('./') ||
          rule.startsWith('//')) {
        // 检测是否有 <js> 后缀
        if (rule.contains('<js>') && rule.contains('</js>')) {
          final result = await _executeXPathWithJs(
            rule,
            content,
            baseUrl: baseUrl,
            context: context,
          );
          _storeRuleResult(variableName, result);
          return result;
        }
        // 优先传递 dom.Element，避免重新解析丢失表格结构
        // 兼容：@js 返回的元素数据 Map 需要先转回 dom.Element
        final xpathContent = content is dom.Element
            ? content
            : (_tryParseDomElementFromJsElementData(content) ?? contentStr);
        final result = EnhancedXPathParser.executeXPath(
          rule,
          xpathContent,
          baseUrl: baseUrl,
        );
        if (result is List) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.execXPath,
            'XPath (implicit) returned ${result.length} elements',
          );
        }
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级7: 正则表达式规则 (:前缀 或 regex: 前缀)
      if (_isRegexRule(rule)) {
        String regexRule = rule;
        if (rule.startsWith(':') && rule.length > 1) {
          regexRule = rule.substring(1);
        }
        final result = EnhancedRegexParser.executeRegex(regexRule, contentStr);
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execRegex,
          'Regex result type: ${result.runtimeType}',
        );
        _storeRuleResult(variableName, result);
        return result;
      }

      // 优先级8: 默认 → CSS/JSOUP
      final result = await _executeCssSelector(
        rule,
        content,
        baseUrl: baseUrl,
        context: context,
        resolveUrlAttributes: resolveUrlAttributes,
      );
      _storeRuleResult(variableName, result);
      return result;
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        DiagnosticLogger.ruleAnalyzer,
        '规则执行失败',
        error: e,
        stackTrace: stackTrace,
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        '规则: ${DiagnosticLogger.truncate(rule)}',
      );
      return null; // Return null instead of empty array to distinguish from no results
    }
  }

  /// Split rule by || operator while preserving nested/quoted separators.
  List<String> _splitByOrOperator(String rule) =>
      AnalyzeRuleAnalyzer(rule).splitRule(const ['||']);

  /// Split rule by && operator while preserving nested/quoted separators.
  List<String> _splitByAndOperator(String rule) =>
      AnalyzeRuleAnalyzer(rule).splitRule(const ['&&']);

  List<String> _splitByPercentOperator(String rule) =>
      AnalyzeRuleAnalyzer(rule).splitRule(const ['%%']);

  String? _firstLogicalOperator(String rule) {
    if (_isRegexRule(rule) || _isJavaScriptRule(rule)) return null;
    final analyzer = AnalyzeRuleAnalyzer(rule);
    analyzer.splitRule(const ['&&', '||', '%%']);
    return analyzer.elementsType.isEmpty ? null : analyzer.elementsType;
  }

  List<String> _extractAdjacentJsBlocks(String rule) {
    final source = rule.trim();
    final blocks = <String>[];
    var index = 0;

    while (index < source.length) {
      while (index < source.length && source[index].trim().isEmpty) {
        index++;
      }
      if (index >= source.length) break;
      if (!source.startsWith('<js>', index)) return const [];

      final end = source.indexOf('</js>', index + 4);
      if (end < 0) return const [];
      blocks.add(source.substring(index + 4, end));
      index = end + 5;
    }

    return blocks.length > 1 ? blocks : const [];
  }

  /// 执行JavaScript规则
  ///
  /// 对齐原版 Legado 架构：
  /// - 变量存储在 Dart 侧 (_currentContext.variables)
  /// - JS 通过 sendMessage 桥接访问变量（java.get/java.put）
  Future<dynamic> _evaluateRuleScript(
    String script,
    Map<String, dynamic> variables,
  ) {
    return _jsEngine.evaluateWithContext(
      script,
      context: variables,
      isolate: true,
      captureErrors: true,
      cancelToken: _activeCancelToken,
    );
  }

  Future<dynamic> _executeJavaScript(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) async {
    final adjacentBlocks = _extractAdjacentJsBlocks(rule);
    if (adjacentBlocks.isNotEmpty) {
      dynamic stageResult = content;
      for (final block in adjacentBlocks) {
        stageResult = await _executeJavaScript(
          block,
          stageResult,
          baseUrl: baseUrl,
          context: context,
        );
        if (stageResult == null) return null;
      }
      return stageResult;
    }

    // 提取JS代码
    String jsCode = rule;
    if (rule.startsWith('<js>') && rule.endsWith('</js>')) {
      jsCode = rule.substring(4, rule.length - 5).trim();
    } else if (rule.startsWith('@js:')) {
      jsCode = rule.substring(4).trim();
    }

    // 规范化 result 变量：JS 环境中的 result 应尽量是“可 JSON 序列化”的类型
    final normalizedResult = _normalizeJsResultContent(content);

    // 注册变量上下文到 JsBridge，获取上下文 ID
    final contextId = JsBridge.registerVariableContext(
      _currentContext.mutableVariables,
    );

    try {
      // 使用闭包捕获注入上下文 ID（并发安全）
      final contextIdInjection = _buildVariableBridgeInjection(contextId);
      // 对齐 Android：当 result 为 Elements/Element 时，JS 规则会直接调用 result.select/attr/text 等。
      // iOS 侧通过 __wrapJsoupResult__ 做一层兼容包装（未注入该函数时自动降级为无操作）。
      final finalJsCode =
          '''
$contextIdInjection
if (typeof __wrapJsoupResult__ === 'function' && typeof result !== 'undefined') {
  try { result = __wrapJsoupResult__(result); } catch (e) {}
}
$jsCode
''';

      DiagnosticLogger.log(
        DiagnosticLogger.ruleAnalyzer,
        'JS_EXEC: 使用变量上下文 contextId=$contextId, 变量数=${_currentContext.variables.length}',
      );

      // 创建执行上下文
      final jsContext = JSContext(
        baseUrl: baseUrl,
        result: normalizedResult,
        src: content is String && jsCode.contains('src') ? content : null,
        initialVariables: context,
      );

      // 使用隔离作用域执行，避免多次执行时因顶层 let/const 重复声明导致报错
      final result = await _evaluateRuleScript(
        finalJsCode,
        jsContext.variables,
      );
      _recordErasedText(content, result);
      return result;
    } finally {
      // 无论成功失败，都注销变量上下文
      JsBridge.unregisterVariableContext(contextId);
    }
  }

  /// 将 JS 规则的输入内容转换为可注入的 result 值
  ///
  /// 目标：尽量保持与 Android legado 一致的“对象语义”，而不是一律转成字符串。
  /// - String：原样注入
  /// - dom.Element：转换为元素数据 Map（html/text/attrs/tagName）
  /// - `List<dom.Element>`：转换为元素数据 `List<Map>`
  /// - Map/List（可 JSON 序列化）：原样注入
  /// - 其他类型：降级为字符串
  Object _normalizeJsResultContent(dynamic content) {
    if (content == null) return '';

    if (content is String) return content;

    // HTML DOM
    if (content is dom.Element) {
      return _convertDomElementToJsElementData(content);
    }

    if (content is List) {
      if (content.isEmpty) return <dynamic>[];

      final normalizedList = content.map((e) {
        if (e is dom.Element) {
          return _convertDomElementToJsElementData(e);
        }
        return e;
      }).toList();

      // 确保可 JSON 序列化，不可序列化则降级为字符串列表
      try {
        jsonEncode(normalizedList);
        return normalizedList;
      } catch (_) {
        return normalizedList.map((e) => e?.toString() ?? '').toList();
      }
    }

    if (content is Map) {
      // 确保可 JSON 序列化
      try {
        jsonEncode(content);
        return content;
      } catch (_) {
        return content.toString();
      }
    }

    // 其他：降级为字符串
    return content.toString();
  }

  /// 将 dom.Element 转为 JS 侧可用的元素数据对象
  ///
  /// 说明：用于在 JS 环境中模拟 Jsoup Element/Elements 的常见操作（attr/text/select 等）。
  Map<String, dynamic> _convertDomElementToJsElementData(dom.Element element) {
    return {
      'html': element.outerHtml,
      'text': element.text,
      'tagName': element.localName ?? '',
      'attrs': Map<String, String>.from(element.attributes),
    };
  }

  /// 判断是否为 JS 侧“元素数据”对象（用于模拟 Jsoup Element）
  ///
  /// 约定结构：{html,text,attrs,tagName}
  bool _isJsElementDataMap(dynamic value) {
    if (value is! Map) return false;
    final html = value['html'];
    final attrs = value['attrs'];
    // attrs 允许为空，但若存在必须是 Map
    if (attrs != null && attrs is! Map) return false;
    if (html is! String) return false;
    final trimmed = html.trimLeft();
    if (trimmed.isEmpty || !trimmed.startsWith('<')) return false;
    return true;
  }

  /// 将 JS 侧“元素数据”对象转换回 dom.Element（用于后续 CSS/XPath 解析）
  dom.Element? _tryParseDomElementFromJsElementData(dynamic value) {
    if (!_isJsElementDataMap(value)) return null;
    final htmlStr = (value as Map)['html']?.toString() ?? '';
    if (htmlStr.isEmpty) return null;
    try {
      final document = parse(htmlStr);
      final body = document.body;
      if (body == null) return null;
      if (body.children.isNotEmpty) return body.children.first;
      // 兜底：body 本身（极少数片段可能无根元素）
      return body;
    } catch (_) {
      return null;
    }
  }

  /// 标准化CSS选择器
  ///
  /// 将Legado自定义语法转换为标准CSS选择器
  /// 支持的语法：
  /// 1. 管道符号：[property~=category|status|update_time] 转换为 [property~=category], [property~=status], [property~=update_time]
  /// 2. 问号（可选字符）：[property~=las?test] 转换为 [property~=lastest], [property~=latest]（展开所有可能的组合）
  String _normalizeSelector(String selector) {
    // 检测属性选择器中的管道符号和问号
    final attrPattern = RegExp(r'\[([^\]]+)\]');
    final matches = attrPattern.allMatches(selector);

    if (matches.isEmpty) {
      return selector;
    }

    var normalized = selector;
    for (final match in matches) {
      final attrContent = match.group(1)!;

      // JSoup defines ~= as a regular-expression match. Its regex syntax uses
      // characters such as ? and |, so do not rewrite those patterns as
      // Legado's optional-character/OR selector shorthand.
      if (attrContent.contains('~=')) continue;

      // 解析属性选择器：property~=value
      final parts = attrContent.split('=');
      if (parts.length != 2) continue;

      final attrName = parts[0].trim();
      var value = parts[1].trim();
      final isQuotedValue =
          (value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'"));
      if (isQuotedValue) continue;

      // 处理问号（可选字符）：las?t 表示 s 可选，生成 last 和 lat
      if (value.contains('?')) {
        final expandedValues = _expandQuestionMarks(value);
        // 对每个展开的值处理管道符号
        final allSelectors = <String>[];
        for (final expandedValue in expandedValues) {
          if (expandedValue.contains('|')) {
            final subValues = expandedValue.split('|');
            allSelectors.addAll(subValues.map((v) => '[$attrName=$v]'));
          } else {
            allSelectors.add('[$attrName=$expandedValue]');
          }
        }
        final result = allSelectors.join(', ');
        normalized = normalized.replaceAll(match.group(0)!, result);

        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'NORMALIZE: Converted ${match.group(0)} to $result',
        );
      }
      // 处理管道符号：category|status|update_time
      else if (value.contains('|')) {
        final values = value.split('|');
        final selectors = values.map((v) => '[$attrName=$v]').join(', ');
        normalized = normalized.replaceAll(match.group(0)!, selectors);

        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'NORMALIZE: Converted ${match.group(0)} to $selectors',
        );
      }
    }

    return normalized;
  }

  /// 处理 JSoup 扩展选择器及 Legado 的位置伪类。
  List<dom.Element> _safeQuerySelectorAll(dynamic target, String selector) {
    final customSelector = selector.trim();
    if (customSelector == 'children') {
      if (target is dom.Element) return target.children.toList();
      if (target is dom.Document) return target.children.toList();
    }
    if (customSelector.startsWith('text.')) {
      final text = customSelector.substring(5);
      if (target is dom.Element || target is dom.Document) {
        return target
            .querySelectorAll('*')
            .where((element) => _elementOwnText(element).contains(text))
            .toList();
      }
    }

    try {
      return _querySelectorAllWithJsoupExtensions(target, selector);
    } catch (e) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.ruleAnalyzer,
        'CSS 选择器解析失败: ${DiagnosticLogger.truncate(selector)} ($e)',
      );
      return <dom.Element>[];
    }
  }

  List<dom.Element> _querySelectorAllWithJsoupExtensions(
    dynamic target,
    String selector,
  ) {
    if (target is dom.Element) {
      return CssSelectorUtils.querySelectorAllSafe(target, selector);
    }
    if (target is dom.Document) {
      return CssSelectorUtils.queryDocumentSelectorAllSafe(target, selector);
    }
    return <dom.Element>[];
  }

  String _elementOwnText(dom.Element element) => element.nodes
      .where((node) => node.nodeType == dom.Node.TEXT_NODE)
      .map((node) => node.text ?? '')
      .where((text) => text.trim().isNotEmpty)
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// 展开问号（可选字符）
  /// 例如：las?test 展开为 [lastest, latest]（包含问号前的字符和不包含）
  /// 支持多个问号：a?b?c 展开为 [abc, bc, ac, c]
  List<String> _expandQuestionMarks(String value) {
    if (!value.contains('?')) {
      return [value];
    }

    // 找到所有问号位置
    var results = [value];

    while (results.any((r) => r.contains('?'))) {
      final newResults = <String>[];
      for (final result in results) {
        final qIndex = result.indexOf('?');
        if (qIndex == -1) {
          newResults.add(result);
          continue;
        }

        if (qIndex == 0) {
          // ? 在开头，无效
          newResults.add(result.replaceFirst('?', ''));
          continue;
        }

        // 生成两个版本：包含问号前的字符和不包含
        final before = result.substring(0, qIndex);
        final after = result.substring(qIndex + 1);

        // 包含问号前的字符（即完整版本）
        newResults.add(before + after);

        // 不包含问号前的字符（即省略该字符）
        newResults.add(before.substring(0, before.length - 1) + after);
      }
      results = newResults;
    }

    return results;
  }

  List<dynamic> _interleavePercentResults(Iterable<dynamic> values) {
    final resultLists = <List<dynamic>>[];
    for (final value in values) {
      if (value == null) continue;
      final list = value is List ? value.toList() : <dynamic>[value];
      if (list.isEmpty) continue;
      resultLists.add(list);
    }

    final merged = <dynamic>[];
    // Legado uses the first non-empty result list as the row count.
    final rowCount = resultLists.isEmpty ? 0 : resultLists.first.length;
    for (var index = 0; index < rowCount; index++) {
      for (final resultList in resultLists) {
        if (index < resultList.length) {
          merged.add(resultList[index]);
        }
      }
    }
    return merged;
  }

  /// 执行CSS选择器规则
  ///
  /// [rule] CSS 选择器规则
  /// [content] 可以是字符串或 DOM 元素
  Future<dynamic> _executeCssSelector(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    bool resolveUrlAttributes = true,
  }) async {
    // 移除 @css: 前缀（如果存在）
    // 这个前缀会干扰 _parseRule 方法的 split('@') 操作
    String processedRule = rule;
    if (rule.startsWith('@css:')) {
      processedRule = rule.substring(5).trim();
    }

    // 检测并处理输出模板格式：{{CSS规则}}文字
    // 这种规则格式中，{{...}} 内是CSS/XPath等规则，需要先执行再替换
    // 注意：不处理 {{$.xxx}} 格式，那是 JSONPath 模板，在 _analyzeSingleRule 中已处理
    if (processedRule.contains('{{') && processedRule.contains('}}')) {
      // 匹配 {{非$开头的规则}} 格式
      final templatePattern = RegExp(r'\{\{([^$][^}]*)\}\}');
      if (templatePattern.hasMatch(processedRule)) {
        var result = processedRule;
        final matches = templatePattern.allMatches(processedRule).toList();
        for (final match in matches) {
          final innerRule = match.group(1)!;
          try {
            // 递归调用 _analyzeSingleRule 执行内部规则
            final innerResult = await _analyzeSingleRule(
              innerRule,
              content,
              baseUrl: baseUrl,
              resolveUrlAttributes: resolveUrlAttributes,
            );
            final replacement = innerResult?.toString() ?? '';
            result = result.replaceFirst(match.group(0)!, replacement);
          } catch (e) {
            // 替换为空字符串
            result = result.replaceFirst(match.group(0)!, '');
          }
        }
        return result;
      }
    }

    // 检测并处理 CSS+<js> 后缀
    if (processedRule.contains('<js>') && processedRule.contains('</js>')) {
      return await _executeCssSelectorWithJs(
        processedRule,
        content,
        baseUrl: baseUrl,
        context: context,
        resolveUrlAttributes: resolveUrlAttributes,
      );
    }

    // 检测并处理 CSS+## 正则组合
    if (processedRule.contains('##')) {
      return await _executeCssSelectorWithRegex(
        processedRule,
        content,
        baseUrl: baseUrl,
        resolveUrlAttributes: resolveUrlAttributes,
      );
    }

    // 如果 content 已经是 DOM 元素，使用它作为起点
    // 否则解析字符串
    late dom.Document document;
    late List<dom.Element> startElements;

    if (content is dom.Element) {
      // 如果是 DOM 元素，创建一个临时文档并将元素作为起点
      document = dom.Document();
      startElements = [content];
    } else if (content is dom.Document) {
      document = content;
      startElements = [];
    } else if (_isJsElementDataMap(content)) {
      // 兼容：@js 返回的元素数据 Map（html/text/attrs/tagName）
      final htmlStr = (content['html'] ?? '').toString();
      document = parse(htmlStr);
      final body = document.body;
      if (body != null && body.children.isNotEmpty) {
        startElements = [body.children.first];
      } else {
        startElements = [];
      }
    } else if (content is List &&
        content.isNotEmpty &&
        _isJsElementDataMap(content.first)) {
      // 兼容：@js 返回的元素数据列表
      final htmlStr = content
          .map((e) => e is Map ? (e['html'] ?? '').toString() : '')
          .where((e) => e.isNotEmpty)
          .join('\n');
      document = parse(htmlStr);
      startElements = document.body?.children.toList() ?? [];
    } else {
      // 解析字符串内容
      final contentStr = content.toString();
      document = parse(contentStr);
      startElements = [];
    }

    final parts = _getCompiledRuleParts(processedRule);

    List<dom.Element> elements = startElements;

    for (final part in parts) {
      if (part.selector.isNotEmpty) {
        // 标准化选择器（处理Legado自定义语法）
        final normalizedSelector = _normalizeSelector(part.selector);

        if (elements.isEmpty) {
          // 从文档根开始查询
          elements = _safeQuerySelectorAll(document, normalizedSelector);
        } else {
          // 从已有元素开始查询
          final newElements = <dom.Element>[];
          for (final element in elements) {
            // 先查找子元素
            final childElements = _safeQuerySelectorAll(
              element,
              normalizedSelector,
            );
            newElements.addAll(childElements);
            // 如果没找到子元素，检查元素本身是否匹配
            if (childElements.isEmpty &&
                _elementMatches(element, normalizedSelector)) {
              newElements.add(element);
            }
          }
          elements = newElements;
        }

        if (part.indices != null) {
          elements = part.selectIndices(elements);
        }
        // 如果第一段有区间或索引，在选择器执行后应用（在提取属性之前）
        if (part.indexRange != null && part.attribute == null) {
          if (part.excludeMode) {
            // 排除模式：移除区间内的元素
            elements = part.indexRange!.applyExclude(elements);
          } else {
            // 选择模式：只保留区间内的元素
            elements = part.indexRange!.apply(elements);
          }
        }

        if (part.index != null && part.attribute == null) {
          final idx = part.index!;
          final normalizedIdx = idx < 0 ? elements.length + idx : idx;
          elements = normalizedIdx >= 0 && normalizedIdx < elements.length
              ? [elements[normalizedIdx]]
              : [];
        }
      }

      // A failed intermediate step must not restart the chain at the root.
      if (part.selector.isNotEmpty && elements.isEmpty) return elements;

      // 提取属性或文本
      if (part.attribute != null) {
        if (part.attribute == 'text') {
          final texts = elements
              .map((e) => e.text.trim())
              .where((t) => t.isNotEmpty)
              .toList();
          final processedTexts = part.indexRange != null
              ? part.indexRange!.apply(texts)
              : texts;
          if (part.index != null &&
              part.index! >= 0 &&
              part.index! < processedTexts.length) {
            return processedTexts[part.index!];
          }
          // 如果只有一个元素，返回单个值
          return processedTexts.length == 1
              ? processedTexts.first
              : processedTexts;
        } else if (part.attribute == 'ownText') {
          // ownText: 只提取直属文本节点（不包括子元素的文本）
          final ownTexts = elements
              .map((e) {
                return e.nodes
                    .where((node) => node.nodeType == dom.Node.TEXT_NODE)
                    .map((node) => node.text?.trim() ?? '')
                    .where((text) => text.isNotEmpty)
                    .join(' ')
                    .trim();
              })
              .where((t) => t.isNotEmpty)
              .toList();
          final processedOwnTexts = part.indexRange != null
              ? part.indexRange!.apply(ownTexts)
              : ownTexts;
          if (part.index != null &&
              part.index! >= 0 &&
              part.index! < processedOwnTexts.length) {
            return processedOwnTexts[part.index!];
          }
          return processedOwnTexts.length == 1
              ? processedOwnTexts.first
              : processedOwnTexts;
        } else if (part.attribute == 'textNodes') {
          // Each selected element contributes one direct-text entry.
          final textNodes = <String>[];
          for (final element in elements) {
            final nodes = element.nodes
                .where((node) => node.nodeType == dom.Node.TEXT_NODE)
                .map((node) => node.text?.trim() ?? '')
                .where((text) => text.isNotEmpty)
                .toList();
            if (nodes.isNotEmpty) textNodes.add(nodes.join('\n'));
          }
          final processedTextNodes = part.indexRange != null
              ? part.indexRange!.apply(textNodes)
              : textNodes;
          if (part.index != null &&
              part.index! >= 0 &&
              part.index! < processedTextNodes.length) {
            return processedTextNodes[part.index!];
          }
          return processedTextNodes.length == 1
              ? processedTextNodes.first
              : processedTextNodes;
        } else if (part.attribute == 'html') {
          // html: 对齐 legado 原版，返回 outerHtml（不是 innerHtml）
          final htmls = elements.map((e) {
            var html = e.outerHtml;
            // 移除 script 和 style 标签
            html = html.replaceAll(
              RegExp(r'<script[^>]*>.*?</script>', dotAll: true),
              '',
            );
            html = html.replaceAll(
              RegExp(r'<style[^>]*>.*?</style>', dotAll: true),
              '',
            );
            return html.trim();
          }).toList();
          final processedHtmls = part.indexRange != null
              ? part.indexRange!.apply(htmls)
              : htmls;
          if (part.index != null &&
              part.index! >= 0 &&
              part.index! < processedHtmls.length) {
            return processedHtmls[part.index!];
          }
          return processedHtmls.isEmpty ? null : processedHtmls.join('\n');
        } else if (part.attribute == 'all') {
          // all: 返回完整的 outerHtml（包含标签本身）
          final allHtmls = elements.map((e) => e.outerHtml).toList();
          final processedAllHtmls = part.indexRange != null
              ? part.indexRange!.apply(allHtmls)
              : allHtmls;
          if (part.index != null &&
              part.index! >= 0 &&
              part.index! < processedAllHtmls.length) {
            return processedAllHtmls[part.index!];
          }
          return processedAllHtmls.join('\n');
        } else {
          final attrs = elements
              .map((e) => e.attributes[part.attribute!] ?? '')
              .where((a) => a.isNotEmpty)
              .toSet()
              .toList();
          if ((part.attribute == 'href' || part.attribute == 'src') &&
              resolveUrlAttributes) {
            // 处理相对URL
            final resolvedAttrs = attrs
                .map((attr) => _resolveUrl(attr, baseUrl))
                .toList();
            final processedResolved = part.indexRange != null
                ? part.indexRange!.apply(resolvedAttrs)
                : resolvedAttrs;
            if (part.index != null &&
                part.index! >= 0 &&
                part.index! < processedResolved.length) {
              return processedResolved[part.index!];
            }
            return processedResolved.length == 1
                ? processedResolved.first
                : processedResolved;
          }
          final processedAttrs = part.indexRange != null
              ? part.indexRange!.apply(attrs)
              : attrs;
          if (part.index != null &&
              part.index! >= 0 &&
              part.index! < processedAttrs.length) {
            return processedAttrs[part.index!];
          }
          return processedAttrs.length == 1
              ? processedAttrs.first
              : processedAttrs;
        }
      }
    }

    // 默认返回 DOM 元素列表（保留 DOM 结构，以便后续规则可以继续操作）
    // 这是 Legado 的正确行为：没有属性后缀时返回元素，而不是文本
    // 注意：始终返回 List，即使只有一个元素，以确保调用方处理一致
    return elements;
  }

  /// 执行CSS选择器+正则组合规则
  ///
  /// Legado 正则替换语法：
  /// - 规则##正则 - 提取匹配内容（无替换，返回匹配结果或捕获组）
  /// - 规则##正则##替换内容 - 全量替换（将匹配内容替换为指定文本）
  /// - 规则##正则##替换内容### - 只替换第一个匹配
  /// - 规则##正则##$1 - 提取指定捕获组
  ///
  /// 例如：
  /// - .book-item@text##作者：(.+) - 提取"作者：xxx"中的xxx
  /// - tag.a@href##/book/##/read/ - 将/book/替换为/read/
  /// - ##/book/(\d+)##https://img.xxx.com/cover/$1.jpg### - 只替换第一个匹配
  Future<dynamic> _executeCssSelectorWithRegex(
    String rule,
    dynamic content, {
    String? baseUrl,
    bool resolveUrlAttributes = true,
  }) async {
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execRegex,
      'Rule: ${DiagnosticLogger.truncate(rule)}',
    );

    // 解析规则：分离CSS选择器和正则表达式部分
    final parts = rule.split('##');
    if (parts.length < 2) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.execRegex,
        'Invalid rule format, need at least 2 parts',
      );
      return null;
    }

    final cssSelector = parts[0];
    final regexPattern = parts[1];
    // [对齐 Kotlin AnalyzeRule.kt:708-718]
    // 两部分规则（css##regex）时，replacement 默认为空字符串（删除匹配内容）
    // 三部分及以上规则时，replacement 由第三段决定
    String? replacement = parts.length == 2 ? '' : null;
    bool replaceFirst = false;
    int? captureGroup;

    // 解析第三段（如果存在）
    if (parts.length >= 3) {
      final thirdPart = parts[2];
      if (thirdPart.startsWith('\$')) {
        // ##$1, ##$2 等 - 提取捕获组模式
        // 需要将 replacement 重置为 null 以进入提取逻辑
        try {
          captureGroup = int.parse(thirdPart.substring(1));
          replacement = null; // 捕获组模式不使用替换
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.execRegex,
            'Capture group mode: $captureGroup',
          );
        } catch (e) {
          // 解析失败，当作替换内容
          replacement = thirdPart;
        }
      } else {
        // 替换内容模式
        replacement = thirdPart;
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execRegex,
          'Replacement mode: ${DiagnosticLogger.truncate(replacement)}',
        );
      }
    }

    // 检查是否只替换第一个（第四段存在或第三段以###结尾）
    if (parts.length > 3) {
      replaceFirst = true;
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execRegex,
        'Replace first mode enabled (4+ parts)',
      );
    } else if (replacement != null && rule.endsWith('###')) {
      // 处理 ###结尾 的情况（实际上第三段会是空字符串，这里需要特殊处理）
      replaceFirst = true;
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execRegex,
        'Replace first mode enabled (### suffix)',
      );
    }

    // 1. 先执行CSS选择器
    final cssResult = await _executeCssSelector(
      cssSelector,
      content,
      baseUrl: baseUrl,
      resolveUrlAttributes: resolveUrlAttributes,
    );
    if (cssResult == null) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execRegex,
        'CSS selector returned null',
      );
      return null;
    }

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execRegex,
      'CSS result type: ${cssResult.runtimeType}',
    );

    // 2. 对CSS结果应用正则
    try {
      final regex = RegExp(regexPattern, multiLine: true, dotAll: true);

      bool hasCapturingGroup(String pattern) {
        var escaped = false;
        for (var i = 0; i < pattern.length; i++) {
          final c = pattern[i];
          if (escaped) {
            escaped = false;
            continue;
          }
          if (c == r'\') {
            escaped = true;
            continue;
          }
          if (c == '(') {
            // (?:...) 非捕获分组
            if (i + 2 < pattern.length &&
                pattern[i + 1] == '?' &&
                pattern[i + 2] == ':') {
              continue;
            }
            return true;
          }
        }
        return false;
      }

      final patternHasCapturingGroup = hasCapturingGroup(regexPattern);

      // 辅助函数：对单个字符串应用正则
      String? applyRegexToString(String text) {
        // 如果有替换内容，执行替换操作
        if (replacement != null) {
          if (replaceFirst) {
            // replaceFirst 模式：先匹配，只对匹配部分进行替换
            final match = regex.firstMatch(text);
            if (match == null) {
              return ''; // Kotlin 版在找不到匹配时返回空字符串
            }
            // 对匹配到的文本进行替换
            return text.replaceFirst(regex, replacement);
          } else {
            // 全量替换
            return text.replaceAll(regex, replacement);
          }
        }

        // 没有替换内容，执行提取操作
        final match = regex.firstMatch(text);

        // 如果指定了捕获组或正则有捕获组，则执行提取
        if (captureGroup != null) {
          // 明确指定了捕获组，没有匹配时返回 null
          if (match == null) return null;
          return match.group(captureGroup);
        } else if (match != null && match.groupCount > 0) {
          // 正则有捕获组，提取第一个捕获组
          return match.group(1);
        } else if (match != null) {
          // 正则无捕获组但匹配成功，返回整个匹配
          return match.group(0);
        } else {
          // 没有匹配：
          // - 若正则包含捕获组（提取模式），返回 null
          // - 若无捕获组（过滤/替换辅助模式），保留原文本
          return patternHasCapturingGroup ? null : text;
        }
      }

      // 处理不同类型的CSS结果
      if (cssResult is String) {
        // 单个字符串
        final result = applyRegexToString(cssResult);
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execRegex,
          'String result: ${DiagnosticLogger.truncate(result ?? 'null')}',
        );
        return result;
      } else if (cssResult is List) {
        // 字符串列表
        final results = <String>[];
        for (final item in cssResult) {
          final itemStr = item.toString();
          final result = applyRegexToString(itemStr);
          if (result != null) {
            results.add(result);
          }
        }
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execRegex,
          'List results: ${results.length} items',
        );
        return results.isEmpty
            ? null
            : (results.length == 1 ? results.first : results);
      } else {
        // 其他类型，转为字符串处理
        final result = applyRegexToString(cssResult.toString());
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execRegex,
          'Other type result: ${DiagnosticLogger.truncate(result ?? 'null')}',
        );
        return result;
      }
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.execRegex,
        'Regex error',
        error: e,
      );
      return null;
    }
  }

  /// 执行CSS选择器+JavaScript后缀规则
  ///
  /// 格式：css选择器`<js>`JavaScript代码`</js>`
  /// 例如：.price@text`<js>`parseFloat(result)`</js>`
  Future<dynamic> _executeCssSelectorWithJs(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    bool resolveUrlAttributes = true,
  }) async {
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'Rule: ${DiagnosticLogger.truncate(rule)}',
    );

    // 解析规则：分离CSS选择器和JS代码部分
    final jsStartIndex = rule.indexOf('<js>');
    final jsEndIndex = rule.indexOf('</js>');

    if (jsStartIndex == -1 || jsEndIndex == -1 || jsEndIndex <= jsStartIndex) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.execJs,
        'Invalid rule format',
      );
      return null;
    }

    final cssSelector = rule.substring(0, jsStartIndex);
    final jsCode = rule.substring(jsStartIndex + 4, jsEndIndex).trim();
    final suffixRule = rule.substring(jsEndIndex + 5).trim();

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'CSS selector: ${DiagnosticLogger.truncate(cssSelector)}',
    );
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'JS code: ${DiagnosticLogger.truncate(jsCode)}',
    );
    if (suffixRule.isNotEmpty) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execJs,
        'CSS+JS suffix: ${DiagnosticLogger.truncate(suffixRule)}',
      );
    }

    // 1. 先执行CSS选择器
    final resolveCssUrlAttributes =
        resolveUrlAttributes && !_shouldPreserveRawUrlForJsSuffix(cssSelector);
    final cssResult = await _executeCssSelector(
      cssSelector,
      content,
      baseUrl: baseUrl,
      resolveUrlAttributes: resolveCssUrlAttributes,
    );
    if (cssResult == null) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execJs,
        'CSS selector returned null',
      );
      return null;
    }

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'CSS result type: ${cssResult.runtimeType}',
    );

    // 2. 对CSS结果应用JavaScript处理（对齐原版 Legado 架构）
    // 注册变量上下文到 JsBridge
    final contextId = JsBridge.registerVariableContext(
      _currentContext.mutableVariables,
    );

    try {
      // 使用闭包捕获注入上下文 ID（并发安全）
      final contextIdInjection = _buildVariableBridgeInjection(contextId);

      // 辅助函数：对单个值应用JS
      Future<dynamic> applyJsToValue(dynamic value) async {
        // 规范化结果值，保留 Element 结构（对齐 _executeJavaScript 的处理方式）
        final normalizedResult = _normalizeJsResultContent(value);

        final jsContext = JSContext(
          baseUrl: baseUrl,
          result: normalizedResult,
          initialVariables: context,
        );

        // 注入上下文ID和 __wrapJsoupResult__ 包装，确保 Element 数据对象
        // 在 JS 侧被正确包装为 JsElement（对齐 _executeJavaScript 的行为）
        final finalJsCode =
            '''
$contextIdInjection
if (typeof __wrapJsoupResult__ === 'function' && typeof result !== 'undefined') {
  try { result = __wrapJsoupResult__(result); } catch (e) {}
}
$jsCode
''';

        // 执行JS代码
        final jsResult = await _evaluateRuleScript(
          finalJsCode,
          jsContext.variables,
        );
        _recordErasedText(value, jsResult);

        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'JS input: ${DiagnosticLogger.truncate(normalizedResult.toString())}, output: ${DiagnosticLogger.truncate(jsResult?.toString() ?? 'null')}',
        );

        return jsResult;
      }

      Future<dynamic> applySuffixIfNeeded(dynamic value) async {
        if (suffixRule.isEmpty || value == null) {
          return value;
        }
        return analyze(suffixRule, value, baseUrl: baseUrl, context: context);
      }

      // 处理不同类型的CSS结果
      if (cssResult is List) {
        // 对列表中的每个元素应用JS
        final results = <dynamic>[];
        for (final item in cssResult) {
          final jsResult = await applyJsToValue(item);
          final chainedResult = await applySuffixIfNeeded(jsResult);
          if (chainedResult != null) {
            results.add(chainedResult);
          }
        }
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'List results: ${results.length} items',
        );
        return results.isEmpty
            ? null
            : (results.length == 1 ? results.first : results);
      } else {
        // 单个值，直接应用JS
        final result = await applyJsToValue(cssResult);
        final chainedResult = await applySuffixIfNeeded(result);
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'Single result: ${DiagnosticLogger.truncate(chainedResult?.toString() ?? 'null')}',
        );
        return chainedResult;
      }
    } catch (e) {
      DiagnosticLogger.logError(DiagnosticLogger.execJs, 'JS error', error: e);
      return null;
    } finally {
      // 注销变量上下文
      JsBridge.unregisterVariableContext(contextId);
    }
  }

  /// 执行XPath选择器+JavaScript后缀规则
  ///
  /// 格式：XPath选择器`<js>`JavaScript代码`</js>`
  /// 例如：//a[@class="title"]/@href`<js>`result.match(/\d+/)[0]`</js>`
  Future<dynamic> _executeXPathWithJs(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) async {
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'XPath+JS Rule: ${DiagnosticLogger.truncate(rule)}',
    );

    // 解析规则：分离XPath选择器和JS代码部分
    final jsStartIndex = rule.indexOf('<js>');
    final jsEndIndex = rule.indexOf('</js>');

    if (jsStartIndex == -1 || jsEndIndex == -1 || jsEndIndex <= jsStartIndex) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.execJs,
        'Invalid XPath+JS rule format',
      );
      return null;
    }

    final xpathSelector = rule.substring(0, jsStartIndex);
    final jsCode = rule.substring(jsStartIndex + 4, jsEndIndex).trim();

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'XPath selector: ${DiagnosticLogger.truncate(xpathSelector)}',
    );
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'JS code: ${DiagnosticLogger.truncate(jsCode)}',
    );

    // 1. 先执行XPath选择器
    // 优先传递 dom.Element，避免重新解析丢失表格结构
    final xpathContent = content is dom.Element
        ? content
        : content?.toString() ?? '';
    final xpathResult = EnhancedXPathParser.executeXPath(
      xpathSelector,
      xpathContent,
      baseUrl: baseUrl,
    );

    if (xpathResult == null) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execJs,
        'XPath selector returned null',
      );
      return null;
    }

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'XPath result type: ${xpathResult.runtimeType}, value: ${DiagnosticLogger.truncate(xpathResult.toString())}',
    );

    // 2. 对XPath结果应用JavaScript处理（对齐原版 Legado 架构）
    // 注册变量上下文到 JsBridge
    final contextId = JsBridge.registerVariableContext(
      _currentContext.mutableVariables,
    );

    try {
      // 使用闭包捕获注入上下文 ID（并发安全）
      final contextIdInjection = _buildVariableBridgeInjection(contextId);

      // 辅助函数：对单个值应用JS
      Future<dynamic> applyJsToValue(dynamic value) async {
        // 规范化结果值，保留 Element 结构（对齐 _executeJavaScript 的处理方式）
        final normalizedResult = _normalizeJsResultContent(value);

        final jsContext = JSContext(
          baseUrl: baseUrl,
          result: normalizedResult,
          initialVariables: context,
        );

        // 注入上下文ID和 __wrapJsoupResult__ 包装，确保 Element 数据对象
        // 在 JS 侧被正确包装为 JsElement（对齐 _executeJavaScript 的行为）
        final finalJsCode =
            '''
$contextIdInjection
if (typeof __wrapJsoupResult__ === 'function' && typeof result !== 'undefined') {
  try { result = __wrapJsoupResult__(result); } catch (e) {}
}
$jsCode
''';

        // 执行JS代码
        final jsResult = await _evaluateRuleScript(
          finalJsCode,
          jsContext.variables,
        );
        _recordErasedText(value, jsResult);

        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'JS input: ${DiagnosticLogger.truncate(normalizedResult.toString())}, output: ${DiagnosticLogger.truncate(jsResult?.toString() ?? 'null')}',
        );

        return jsResult;
      }

      // 处理不同类型的XPath结果
      if (xpathResult is List) {
        if (xpathResult.isEmpty) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.execJs,
            'XPath returned empty list',
          );
          return null;
        }
        // 对列表中的每个元素应用JS
        final results = <dynamic>[];
        for (final item in xpathResult) {
          final jsResult = await applyJsToValue(item);
          if (jsResult != null) {
            results.add(jsResult);
          }
        }
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'XPath+JS List results: ${results.length} items',
        );
        return results.isEmpty
            ? null
            : (results.length == 1 ? results.first : results);
      } else {
        // 单个值，直接应用JS
        final result = await applyJsToValue(xpathResult);
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.execJs,
          'XPath+JS Single result: ${DiagnosticLogger.truncate(result?.toString() ?? 'null')}',
        );
        return result;
      }
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.execJs,
        'XPath+JS error',
        error: e,
      );
      return null;
    } finally {
      // 注销变量上下文
      JsBridge.unregisterVariableContext(contextId);
    }
  }

  /// 执行JSONPath选择器+JavaScript后缀规则
  ///
  /// 格式：`JSONPath<js>JavaScript代码</js>`
  /// 例如：`$.data.list<js>result</js>`
  Future<dynamic> _executeJsonPathWithJs(
    String rule,
    String contentStr, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) async {
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.execJs,
      'JSONPath+JS Rule: ${DiagnosticLogger.truncate(rule)}',
    );

    final jsStartIndex = rule.indexOf('<js>');
    final jsEndIndex = rule.indexOf('</js>');

    if (jsStartIndex == -1 || jsEndIndex == -1 || jsEndIndex <= jsStartIndex) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.execJs,
        'Invalid JSONPath+JS rule format',
      );
      return null;
    }

    final jsonPathSelector = rule.substring(0, jsStartIndex).trim();
    final jsCode = rule.substring(jsStartIndex + 4, jsEndIndex).trim();

    final jsonPathResult = EnhancedJsonPathParser.executeJsonPath(
      jsonPathSelector,
      contentStr,
    );
    if (jsonPathResult == null) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execJs,
        'JSONPath selector returned null',
      );
      return null;
    }

    final contextId = JsBridge.registerVariableContext(
      _currentContext.mutableVariables,
    );

    try {
      final contextIdInjection = _buildVariableBridgeInjection(contextId);
      final normalizedResult = _normalizeJsResultContent(jsonPathResult);
      final jsContext = JSContext(
        baseUrl: baseUrl,
        result: normalizedResult,
        src: contentStr,
        initialVariables: context,
      );
      final finalJsCode =
          '''
$contextIdInjection
if (typeof __wrapJsoupResult__ === 'function' && typeof result !== 'undefined') {
  try { result = __wrapJsoupResult__(result); } catch (e) {}
}
$jsCode
''';

      final jsResult = await _evaluateRuleScript(
        finalJsCode,
        jsContext.variables,
      );
      _recordErasedText(normalizedResult, jsResult);

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.execJs,
        'JSONPath+JS output: ${DiagnosticLogger.truncate(jsResult?.toString() ?? 'null')}',
      );

      return jsResult;
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.execJs,
        'JSONPath+JS error',
        error: e,
      );
      return null;
    } finally {
      JsBridge.unregisterVariableContext(contextId);
    }
  }

  /// 判断是否为JavaScript规则
  bool _isJavaScriptRule(String rule) {
    return rule.startsWith('<js>') || rule.startsWith('@js:');
  }

  /// 判断模板内容是否为规则表达式（对齐 Legado isRule 判断）
  bool _isRuleExpression(String text) {
    final trimmed = text.trim();
    return trimmed.startsWith('@') ||
        trimmed.startsWith(r'$.') ||
        trimmed.startsWith(r'$[') ||
        trimmed.startsWith('//');
  }

  /// 分离规则中的 ## 正则替换部分
  ///
  /// 对齐 Legado Kotlin 版本 (AnalyzeRule.kt:707-718)
  /// 规则格式：`baseRule##replaceRegex##replacement###`
  /// - `##replaceRegex`: 要匹配的正则表达式
  /// - `##replacement`: 替换内容（可选，默认为空字符串）
  /// - `###`: 如果存在第四个 `##` 分隔符，则只替换第一个匹配（replaceFirst）
  ///
  /// 返回: (baseRule, replaceRegex, replacement, replaceFirst)
  ({
    String baseRule,
    String? replaceRegex,
    String replacement,
    bool replaceFirst,
  })
  _splitReplaceRegex(String rule) {
    // 检查是否包含 ## 且不在 JS 块内
    // 注意：<js>...</js> 或 @js: 规则内的 ## 不应被处理
    if (!rule.contains('##')) {
      return (
        baseRule: rule,
        replaceRegex: null,
        replacement: '',
        replaceFirst: false,
      );
    }

    // 如果是纯 JS 规则，不处理 ##
    if (rule.startsWith('<js>') || rule.startsWith('@js:')) {
      return (
        baseRule: rule,
        replaceRegex: null,
        replacement: '',
        replaceFirst: false,
      );
    }

    // 分割规则
    final parts = rule.split('##');
    final baseRule = parts[0];
    String? replaceRegex;
    String replacement = '';
    bool replaceFirst = false;

    if (parts.length > 1 && parts[1].isNotEmpty) {
      replaceRegex = parts[1];
    }
    if (parts.length > 2) {
      replacement = parts[2];
    }
    if (parts.length > 3) {
      replaceFirst = true;
    }

    return (
      baseRule: baseRule,
      replaceRegex: replaceRegex,
      replacement: replacement,
      replaceFirst: replaceFirst,
    );
  }

  /// 应用正则替换到结果
  ///
  /// 对齐 Legado Kotlin 版本 (AnalyzeRule.kt:436-460)
  dynamic _applyReplaceRegex(
    dynamic result,
    String replaceRegex,
    String replacement,
    bool replaceFirst,
  ) {
    if (result == null) return null;

    // 处理列表结果
    if (result is List) {
      return result
          .map((item) {
            if (item == null) return null;
            return _replaceText(
              item.toString(),
              replaceRegex,
              replacement,
              replaceFirst,
            );
          })
          .where((s) => s != null && s.toString().isNotEmpty)
          .toList();
    }

    // 处理字符串结果
    return _replaceText(
      result.toString(),
      replaceRegex,
      replacement,
      replaceFirst,
    );
  }

  String _replaceText(
    String text,
    String regex,
    String replacement,
    bool replaceFirst,
  ) {
    final result = _applyReplaceRegexToString(
      text,
      regex,
      replacement,
      replaceFirst,
    );
    _recordErasedText(text, result);
    return result;
  }

  /// 应用正则替换到单个字符串
  String _applyReplaceRegexToString(
    String text,
    String replaceRegex,
    String replacement,
    bool replaceFirst,
  ) {
    if (text.isEmpty) return text;

    try {
      final regex = RegExp(replaceRegex);
      final firstMatch = regex.firstMatch(text);

      // 对齐 Kotlin Regex 替换语义：
      // - replacement 支持 $1/$2... 捕获组引用
      // - replaceFirst 模式返回“首个匹配片段”替换后的结果（不是整串替换）
      String expandReplacement(Match match) {
        if (replacement.isEmpty) return '';
        final buffer = StringBuffer();
        for (int i = 0; i < replacement.length; i++) {
          final ch = replacement[i];

          // 支持转义：\$ -> 字面量 $，\\ -> 字面量 \
          if (ch == r'\') {
            if (i + 1 < replacement.length) {
              final next = replacement[i + 1];
              if (next == r'$' || next == r'\') {
                buffer.write(next);
                i++;
                continue;
              }
            }
            buffer.write(ch);
            continue;
          }

          if (ch == r'$') {
            var j = i + 1;
            if (j < replacement.length) {
              final codeUnit = replacement.codeUnitAt(j);
              if (codeUnit >= 48 && codeUnit <= 57) {
                var groupNumber = 0;
                while (j < replacement.length) {
                  final digitUnit = replacement.codeUnitAt(j);
                  if (digitUnit < 48 || digitUnit > 57) break;
                  groupNumber = groupNumber * 10 + (digitUnit - 48);
                  j++;
                }
                buffer.write(match.group(groupNumber) ?? '');
                i = j - 1;
                continue;
              }
            }
            // $ 后面不是数字：按字面量处理
            buffer.write(r'$');
            continue;
          }

          buffer.write(ch);
        }
        return buffer.toString();
      }

      if (replaceFirst) {
        final match = firstMatch;
        if (match == null) return '';
        return expandReplacement(match);
      }

      return text.replaceAllMapped(regex, expandReplacement);
    } catch (e) {
      // 正则编译失败，尝试字符串替换
      DiagnosticLogger.logWarning(
        DiagnosticLogger.ruleAnalyzer,
        '正则替换编译失败，降级为字符串替换: $replaceRegex',
      );
      // 对齐 Kotlin：replaceFirst 模式编译失败时直接返回 replacement
      if (replaceFirst) {
        return replacement;
      }
      return text.replaceAll(replaceRegex, replacement);
    }
  }

  /// 判断是否为简单字段名（用于从 Map 中直接提取值）
  /// 简单字段名不包含任何 CSS/XPath/JSONPath/正则表达式的特殊字符
  /// 例如：text, href, name, author 等都是简单字段名
  /// 而 .class, #id, $.path, @xpath:, @json: 等不是
  ///
  /// 注意：如果规则包含 ##，先分离出基础规则再检查
  bool _isSimpleFieldName(String rule) {
    // 先分离 ## 正则替换部分
    final (:baseRule, :replaceRegex, :replacement, :replaceFirst) =
        _splitReplaceRegex(rule);
    final ruleToCheck = baseRule;
    if (ruleToCheck.isEmpty) return false;

    // 排除带有前缀的规则类型
    if (ruleToCheck.startsWith('@') ||
        ruleToCheck.startsWith('\$') ||
        ruleToCheck.startsWith('/') ||
        ruleToCheck.startsWith('#') ||
        ruleToCheck.startsWith('.') ||
        ruleToCheck.startsWith('[') ||
        ruleToCheck.startsWith('<') ||
        ruleToCheck.startsWith(':')) {
      return false;
    }

    // 排除包含特殊字符的规则
    // 这些字符是 CSS/XPath/JSONPath/正则表达式的标志
    if (ruleToCheck.contains('.') ||
        ruleToCheck.contains('#') ||
        ruleToCheck.contains('@') ||
        ruleToCheck.contains('[') ||
        ruleToCheck.contains(']') ||
        ruleToCheck.contains('/') ||
        ruleToCheck.contains(':') ||
        ruleToCheck.contains('(') ||
        ruleToCheck.contains(')') ||
        ruleToCheck.contains('*') ||
        ruleToCheck.contains('+') ||
        ruleToCheck.contains('|') ||
        ruleToCheck.contains('\\') ||
        ruleToCheck.contains('^') ||
        ruleToCheck.contains('\$') ||
        ruleToCheck.contains('{{') ||
        ruleToCheck.contains('}}')) {
      return false;
    }

    // 排除 HTML 标签名（小写字母组成，但不应该从 Map 中取）
    // 简单字段名应该是驼峰式或下划线分隔的标识符
    // 但为了兼容性，我们允许纯小写的简单名称
    // 因为 Legado 规则中 text, href 就是这种形式

    // 确保是有效的标识符（字母、数字、下划线，不以数字开头）
    final identifierPattern = RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$');
    return identifierPattern.hasMatch(ruleToCheck);
  }

  /// 从 DOM 元素或元素列表中提取简单字段
  ///
  /// 兼容大量书源的写法：
  /// - `text` / `textNodes` / `ownText` / `html` / `all`
  /// - `href` / `src` / `id` / `class` 等属性名
  /// - 支持 `##正则` 后缀进行文本替换
  ///
  /// 返回类型：
  /// - 单个元素：返回 `String`（可能为空字符串）
  /// - 元素列表：返回 `String` 或 `List<String>`（与 CSS 属性提取行为一致）
  dynamic _extractSimpleFieldFromDomContent(
    String field,
    dynamic content, {
    required String? baseUrl,
    required bool resolveUrlAttributes,
  }) {
    // 分离 ## 正则替换部分
    final (:baseRule, :replaceRegex, :replacement, :replaceFirst) =
        _splitReplaceRegex(field);

    dynamic result;

    if (content is dom.Element) {
      result = _extractSimpleFieldFromDomElement(
        baseRule,
        content,
        baseUrl: baseUrl,
        resolveUrlAttributes: resolveUrlAttributes,
      );
    } else if (content is List &&
        content.isNotEmpty &&
        content.first is dom.Element) {
      final values = <String>[];
      for (final item in content) {
        if (item is! dom.Element) continue;
        final value = _extractSimpleFieldFromDomElement(
          baseRule,
          item,
          baseUrl: baseUrl,
          resolveUrlAttributes: resolveUrlAttributes,
        );
        if (value == null) continue;
        final text = value.trim();
        if (text.isNotEmpty) {
          values.add(text);
        }
      }

      if (values.isEmpty) {
        result = null;
      } else {
        result = values.length == 1 ? values.first : values;
      }
    }

    // 应用正则替换
    if (result != null && replaceRegex != null) {
      result = _applyReplaceRegex(
        result,
        replaceRegex,
        replacement,
        replaceFirst,
      );
    }

    return result;
  }

  String? _extractSimpleFieldFromDomElement(
    String field,
    dom.Element element, {
    required String? baseUrl,
    required bool resolveUrlAttributes,
  }) {
    final key = field.trim();
    if (key.isEmpty) return null;

    final lowerKey = key.toLowerCase();

    // 关键字：文本/HTML/直属文本等
    if (lowerKey == 'text') {
      return element.text.trim();
    }

    // textNodes: 提取直接子文本节点，用换行符拼接
    // 对齐 Legado Kotlin 版本 (AnalyzeByJSoup.kt:239-250)
    if (lowerKey == 'textnodes') {
      final textNodes = <String>[];
      for (final node in element.nodes) {
        if (node.nodeType == dom.Node.TEXT_NODE) {
          final text = node.text?.trim() ?? '';
          if (text.isNotEmpty) {
            textNodes.add(text);
          }
        }
      }
      return textNodes.isEmpty ? null : textNodes.join('\n');
    }

    if (lowerKey == 'owntext') {
      return element.nodes
          .where((node) => node.nodeType == dom.Node.TEXT_NODE)
          .map((node) => node.text?.trim() ?? '')
          .where((text) => text.isNotEmpty)
          .join(' ')
          .trim();
    }

    if (lowerKey == 'html') {
      // html: 对齐 legado 原版，返回 outerHtml（不是 innerHtml）
      var html = element.outerHtml;
      html = html.replaceAll(
        RegExp(
          r'<script[^>]*>.*?</script>',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      );
      html = html.replaceAll(
        RegExp(r'<style[^>]*>.*?</style>', caseSensitive: false, dotAll: true),
        '',
      );
      return html.trim();
    }

    if (lowerKey == 'all' || lowerKey == 'outerhtml') {
      return element.outerHtml;
    }

    if (lowerKey == 'id') {
      return element.id.trim();
    }

    if (lowerKey == 'class') {
      return element.className.trim();
    }

    // 属性：href/src/任意属性名（尽量兼容大小写）
    String? attrValue;
    if (element.attributes.containsKey(key)) {
      attrValue = element.attributes[key];
    } else if (element.attributes.containsKey(lowerKey)) {
      attrValue = element.attributes[lowerKey];
    }

    if (attrValue == null) {
      return null;
    }

    final trimmed = attrValue.trim();
    if ((lowerKey == 'href' || lowerKey == 'src') && resolveUrlAttributes) {
      return _resolveUrl(trimmed, baseUrl);
    }

    return trimmed;
  }

  /// 判断是否为CSS选择器
  bool _isCssSelector(String rule) {
    // 先排除其他规则类型
    if (_isRegexRule(rule) ||
        _isXPathRule(rule) ||
        _isJsonPathRule(rule) ||
        _isJavaScriptRule(rule)) {
      return false;
    }
    final trimmedRule = rule.trim();
    if (trimmedRule == 'children' || trimmedRule.startsWith('text.')) {
      return true;
    }
    // 然后判断CSS选择器特征
    return rule.contains('.') ||
        rule.contains('#') ||
        rule.contains('[') ||
        rule.contains(':');
  }

  /// 判断是否为XPath规则
  bool _isXPathRule(String rule) {
    final lowerRule = rule.toLowerCase();
    return lowerRule.startsWith('@xpath:') ||
        rule.startsWith('/') ||
        rule.startsWith('./') ||
        rule.startsWith('//');
  }

  /// 判断是否为JSONPath规则
  bool _isJsonPathRule(String rule) {
    final lowerRule = rule.toLowerCase();
    // 处理排序前缀 - 或 +
    String checkRule = rule;
    if (rule.startsWith('-') || rule.startsWith('+')) {
      checkRule = rule.substring(1);
    }
    return lowerRule.startsWith('@json:') ||
        checkRule.startsWith('\$.') ||
        checkRule.startsWith('\$[') ||
        checkRule.startsWith('jsonPath');
  }

  /// 检测字符串内容是否为 JSON
  /// 与 Legado 原版对齐：StringExtensions.kt 的 isJson() 方法
  bool _isJsonContentString(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return false;
    // JSON 必须以 { 或 [ 开头
    return trimmed.startsWith('{') || trimmed.startsWith('[');
  }

  /// 检测字符串是否包含选择器语法（CSS/XPath/JSONPath）
  ///
  /// 用于判断模板变量替换后的结果是否仍然是选择器规则
  /// 如果不包含选择器语法，说明已经是纯文本，可以直接返回
  bool _containsSelectorSyntax(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;

    // JSONPath 语法：$. 或 $[
    if (trimmed.startsWith('\$.') || trimmed.startsWith('\$[')) {
      return true;
    }

    // XPath 语法：// 或 / 开头（后跟字母）
    if (trimmed.startsWith('//') ||
        (trimmed.startsWith('/') &&
            trimmed.length > 1 &&
            _isLetter(trimmed[1]))) {
      return true;
    }

    // 显式前缀：@css:, @xpath:, @json:, @js:
    final lowerTrimmed = trimmed.toLowerCase();
    if (lowerTrimmed.startsWith('@css:') ||
        lowerTrimmed.startsWith('@xpath:') ||
        lowerTrimmed.startsWith('@json:') ||
        lowerTrimmed.startsWith('@js:') ||
        trimmed.startsWith('<js>')) {
      return true;
    }

    // CSS 选择器语法：以 . # [ 开头，或包含 @text @href 等属性提取器
    if (trimmed.startsWith('.') ||
        trimmed.startsWith('#') ||
        trimmed.startsWith('[')) {
      return true;
    }

    // 属性提取器：@text, @href, @src 等
    if (RegExp(
      r'@(text|href|src|html|id|class)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return true;
    }

    return false;
  }

  /// 检测字符是否是字母
  bool _isLetter(String char) {
    if (char.isEmpty) return false;
    final code = char.codeUnitAt(0);
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
  }

  /// 判断是否为正则表达式规则
  bool _isRegexRule(String rule) {
    // Raw `:` Regex mode is reserved for Legacy allInOne getElement(s) entrypoints.
    // Ordinary RuleAnalyzer string rules must keep CSS pseudo selectors/default mode.
    // 纯正则表达式特征
    if (rule.startsWith('regex:')) return true;
    if (rule.startsWith('/') && rule.endsWith('/')) return true;

    // 如果包含##，需要判断是纯正则还是CSS+##组合
    if (rule.contains('##')) {
      // 如果包含CSS选择器特征，则是CSS+##组合，不是纯正则
      // CSS特征：. # [ : @ tag. class. id.
      if (rule.contains('@') ||
          rule.contains('tag.') ||
          rule.contains('class.') ||
          rule.contains('id.') ||
          RegExp(r'[.#\[\]:]').hasMatch(rule.split('##').first)) {
        return false; // 是CSS+##组合，不是纯正则
      }
      // 否则是纯正则 pattern##groupIndex 格式
      return true;
    }

    return false;
  }

  /// 判断是否为HTML标签
  bool _isHtmlTag(String segment) {
    // 常见的HTML标签
    const commonTags = {
      'a',
      'div',
      'span',
      'p',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'img',
      'ul',
      'ol',
      'li',
      'dl',
      'dt',
      'dd',
      'table',
      'tr',
      'td',
      'th',
      'tbody',
      'thead',
      'form',
      'input',
      'button',
      'select',
      'option',
      'textarea',
      'strong',
      'em',
      'b',
      'i',
      'u',
      'br',
      'hr',
      'section',
      'article',
      'nav',
      'header',
      'footer',
      'main',
      'aside',
      'figure',
      'figcaption',
      'time',
      'mark',
      'small',
    };
    return commonTags.contains(segment.toLowerCase());
  }

  /// 获取编译后的规则（带LRU缓存）
  List<RulePart> _getCompiledRuleParts(String rule) {
    if (rule.isEmpty) {
      return _parseRule(rule);
    }

    final cacheKey = rule.trim();
    final cachedParts = _compiledRuleCache.remove(cacheKey);

    if (cachedParts != null) {
      // 命中缓存，重新插入以维持 LRU 顺序
      _compiledRuleCache[cacheKey] = cachedParts;
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'RULE_CACHE: 命中 ${DiagnosticLogger.truncate(cacheKey, maxLength: 80)} | size=${_compiledRuleCache.length}',
      );
      return _cloneRuleParts(cachedParts);
    }

    // 未命中缓存，解析新规则
    final parsedParts = _parseRule(rule);
    _compiledRuleCache[cacheKey] = _cloneRuleParts(parsedParts);
    _trimCompiledRuleCache();

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.ruleAnalyzer,
      'RULE_CACHE: 新增 ${DiagnosticLogger.truncate(cacheKey, maxLength: 80)} | size=${_compiledRuleCache.length}',
    );
    return parsedParts;
  }

  /// 深拷贝规则节点，避免复用缓存实例被修改
  List<RulePart> _cloneRuleParts(List<RulePart> source) {
    return source
        .map(
          (part) => RulePart()
            ..selector = part.selector
            ..attribute = part.attribute
            ..index = part.index
            ..indexRange = part.indexRange
            ..indices = part.indices
            ..excludeMode = part.excludeMode
            ..filters = Map<String, String>.from(part.filters),
        )
        .toList(growable: false);
  }

  /// 限制缓存大小，按 LRU 淘汰
  void _trimCompiledRuleCache() {
    while (_compiledRuleCache.length > _maxCompiledRuleCacheSize) {
      final oldestKey = _compiledRuleCache.keys.first;
      _compiledRuleCache.remove(oldestKey);
      DiagnosticLogger.log(
        DiagnosticLogger.ruleAnalyzer,
        'RULE_CACHE: 淘汰 ${DiagnosticLogger.truncate(oldestKey, maxLength: 80)}',
      );
    }
  }

  /// 解析规则
  List<RulePart> _parseRule(String rule) {
    final parts = <RulePart>[];
    final segments = AnalyzeRuleAnalyzer(rule).splitRule(const ['@']);

    final bracketListPattern = RegExp(r'\[(!?)(-?\d+(?:\s*,\s*-?\d+)*)\]$');
    final bracketRangePattern = RegExp(r'\[(-?\d*)?:(-?\d*)?\]$');
    final dotRangePattern = RegExp(r'\.(-?\d*):(-?\d*)$');
    final dotIndexPattern = RegExp(r'\.(-?\d+)$');
    // Legacy !0:1:... lists individual indices, including negative offsets.
    final excludeListPattern = RegExp(r'!(-?\d+(?::-?\d+)*)$');
    final excludeRangePattern = RegExp(r'!(-?\d*):(-?\d*)$');

    int? parseNullableInt(String? value) {
      if (value == null || value.isEmpty) {
        return null;
      }
      return int.tryParse(value);
    }

    String extractPositionHints(String value, RulePart part, String segment) {
      var result = value.trim();

      final indices = bracketListPattern.firstMatch(result);
      if (indices != null) {
        part.indices = indices[2]!
            .split(',')
            .map(int.parse)
            .toList(growable: false);
        part.excludeMode = indices[1] == '!';
        return result.substring(0, indices.start).trim();
      }
      // 1. 优先检查常规方括号写法 [1:3]
      final bracketMatch = bracketRangePattern.firstMatch(result);
      if (bracketMatch != null) {
        final range = IndexRange(
          start: parseNullableInt(bracketMatch.group(1)),
          end: parseNullableInt(bracketMatch.group(2)),
        );
        part.indexRange = range;
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'PARSE_RULE: 匹配区间: segment="$segment", start=${range.start}, end=${range.end}',
        );
        result = result.substring(0, bracketMatch.start).trim();
        return result;
      }

      final exclusions = excludeListPattern.firstMatch(result);
      if (exclusions != null) {
        part.excludeMode = true;
        part.indices = exclusions[1]!
            .split(':')
            .map(int.parse)
            .toList(growable: false);
        return result.substring(0, exclusions.start).trim();
      }

      // An open-ended exclusion such as !2:
      final excludeRangeMatch = excludeRangePattern.firstMatch(result);
      if (excludeRangeMatch != null) {
        final range = IndexRange(
          start: parseNullableInt(excludeRangeMatch.group(1)),
          end: parseNullableInt(excludeRangeMatch.group(2)),
        );
        part.indexRange = range;
        part.excludeMode = true;
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'PARSE_RULE: 排除区间匹配: segment="$segment", start=${range.start}, end=${range.end}',
        );
        result = result.substring(0, excludeRangeMatch.start).trim();
        return result;
      }

      // 4. 检查选择区间 .0:2
      final dotRangeMatch = dotRangePattern.firstMatch(result);
      if (dotRangeMatch != null) {
        final range = IndexRange(
          start: parseNullableInt(dotRangeMatch.group(1)),
          end: parseNullableInt(dotRangeMatch.group(2)),
        );
        part.indexRange = range;
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'PARSE_RULE: .range 匹配: segment="$segment", start=${range.start}, end=${range.end}',
        );
        result = result.substring(0, dotRangeMatch.start).trim();
        return result;
      }

      // 5. 检查选择索引 .0
      final indexMatch = dotIndexPattern.firstMatch(result);
      if (indexMatch != null) {
        part.index = int.parse(indexMatch.group(1)!);
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'PARSE_RULE: 索引匹配: segment="$segment", selector="$result", index=${part.index}',
        );
        result = result.substring(0, indexMatch.start).trim();
        return result;
      }

      return result;
    }

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.ruleAnalyzer,
      'PARSE_RULE: Rule: ${DiagnosticLogger.truncate(rule)} => Segments: $segments',
    );

    String normalizeClassSelector(String classNames) {
      final names = classNames
          .trim()
          .split(RegExp(r'\s+'))
          .where((name) => name.isNotEmpty)
          .toList(growable: false);
      if (names.isEmpty) {
        return '';
      }
      return '.${names.join('.')}';
    }

    final startsWithAttribute = rule.startsWith('@') && segments.length == 1;
    for (int i = 0; i < segments.length; i++) {
      final segment = segments[i].trim();
      if (segment.isEmpty) continue;

      final part = RulePart();

      if (i == 0 && startsWithAttribute) {
        final attribute = extractPositionHints(segment, part, segment);
        part.attribute = attribute;
      } else if (i == 0) {
        // 第一段是选择器，处理特殊格式
        String selector = segment;

        // 处理 tag.xxx 格式
        if (selector.startsWith('tag.')) {
          selector = selector.substring(4);
        } else if (selector.startsWith('class.')) {
          // 提取类名部分
          final classNames = selector.substring(6);
          selector = normalizeClassSelector(classNames);
          if (classNames.contains(RegExp(r'\s+'))) {
            DiagnosticLogger.log(
              DiagnosticLogger.ruleAnalyzer,
              'PARSE_RULE: 多类名转换: "$classNames" → "$selector"',
            );
          }
        } else if (selector.startsWith('id.')) {
          selector = '#${selector.substring(3)}';
        }

        selector = extractPositionHints(selector, part, segment);
        part.selector = selector;
      } else {
        // 后续段落可能是属性、过滤器或选择器
        if (segment.startsWith('tag.')) {
          String selector = segment.substring(4);
          selector = extractPositionHints(selector, part, segment);
          part.selector = selector;
        } else if (segment.startsWith('class.')) {
          String selector = normalizeClassSelector(segment.substring(6));
          selector = extractPositionHints(selector, part, segment);
          part.selector = selector;
        } else if (segment.startsWith('id.')) {
          String selector = '#${segment.substring(3)}';
          selector = extractPositionHints(selector, part, segment);
          part.selector = selector;
        } else {
          final token = extractPositionHints(segment, part, segment);
          // Classify after stripping positional suffixes. dd!0, li a,
          // .item and h3.title, li are all selectors, not attribute names.
          if (_isHtmlTag(token) || RegExp(r'[.#\[\s,>~:+]').hasMatch(token)) {
            part.selector = token;
          } else {
            part.attribute = token;
          }
        }
      }

      parts.add(part);
    }

    return parts.isEmpty ? [RulePart()] : parts;
  }

  /// 解析URL
  String _resolveUrl(String url, String? baseUrl) {
    final trimmedUrl = url.trim();
    final lowerUrl = trimmedUrl.toLowerCase();
    if (lowerUrl.startsWith('http//')) {
      return 'http://${trimmedUrl.substring(6)}';
    }
    if (lowerUrl.startsWith('https//')) {
      return 'https://${trimmedUrl.substring(7)}';
    }
    if (trimmedUrl.startsWith('http://') || trimmedUrl.startsWith('https://')) {
      return trimmedUrl;
    }

    if (baseUrl == null) return trimmedUrl;

    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(trimmedUrl);
      return resolved.toString();
    } catch (e) {
      return trimmedUrl;
    }
  }

  bool _shouldPreserveRawUrlForJsSuffix(String selectorRule) {
    final normalized = selectorRule.trim().toLowerCase();
    return normalized.contains('@href') ||
        normalized.contains('@src') ||
        normalized.contains('/@href') ||
        normalized.contains('/@src');
  }

  bool _containsStructuredAndResult(dynamic result) {
    if (result is dom.Element || result is Map) {
      return true;
    }
    if (result is List) {
      for (final item in result) {
        if (item is dom.Element || item is Map || item is List) {
          return true;
        }
      }
    }
    return false;
  }

  /// 检查元素是否匹配选择器
  bool _elementMatches(dom.Element element, String selector) {
    try {
      if (selector.contains('~=')) {
        return CssSelectorUtils.matchesOwnRegexAttribute(element, selector);
      }
      // 简单的标签名匹配
      if (!selector.contains('.') &&
          !selector.contains('#') &&
          !selector.contains('[')) {
        return element.localName == selector.toLowerCase();
      }

      // An element selected by the previous rule may itself be h3.title.
      final tagClass = RegExp(
        r'^([a-zA-Z][\w-]*)\.([\w-]+)$',
      ).firstMatch(selector);
      if (tagClass != null) {
        return element.localName == tagClass[1]!.toLowerCase() &&
            element.classes.contains(tagClass[2]);
      }

      // 类名匹配
      if (selector.startsWith('.')) {
        final className = selector.substring(1);
        return element.classes.contains(className);
      }

      // ID 匹配
      if (selector.startsWith('#')) {
        final id = selector.substring(1);
        return element.id == id;
      }

      return false;
    } catch (e) {
      return false;
    }
  }

  /// 处理JSON格式的@put规则
  ///
  /// 格式：@put:{key1:"rule1",key2:"rule2"}
  /// 执行每个规则并存储到对应的变量
  /// 注意：支持JavaScript对象格式，不一定是标准JSON
  Future<void> _processJsonPut(String rule, dynamic content) async {
    try {
      // 移除@put:前缀，提取对象部分
      var objStr = rule.substring(5).trim(); // 移除 "@put:"

      // 移除外层的大括号
      if (objStr.startsWith('{') && objStr.endsWith('}')) {
        objStr = objStr.substring(1, objStr.length - 1);
      }

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_JSON: Processing: {${DiagnosticLogger.truncate(objStr, maxLength: 80)}...}',
      );

      // 手动解析键值对（支持JavaScript对象格式）
      final pairs = <String, String>{};

      // 使用状态机解析键值对
      var i = 0;
      while (i < objStr.length) {
        // 跳过空白和逗号
        while (i < objStr.length &&
            (objStr[i] == ' ' ||
                objStr[i] == ',' ||
                objStr[i] == '\n' ||
                objStr[i] == '\r')) {
          i++;
        }
        if (i >= objStr.length) break;

        // 读取键
        var keyStart = i;
        var keyEnd = i;
        while (keyEnd < objStr.length && objStr[keyEnd] != ':') {
          keyEnd++;
        }
        if (keyEnd >= objStr.length) break;

        var key = objStr.substring(keyStart, keyEnd).trim();
        // 移除键的引号（如果有）
        if (key.startsWith('"') && key.endsWith('"')) {
          key = key.substring(1, key.length - 1);
        }

        i = keyEnd + 1; // 跳过冒号

        // 读取值
        while (i < objStr.length && objStr[i] == ' ') {
          i++; // 跳过空白
        }

        if (i >= objStr.length) break;

        String value;
        if (objStr[i] == '"') {
          // 引号包围的值
          i++; // 跳过开始引号
          var valueStart = i;
          var valueEnd = i;
          // 查找结束引号（处理转义）
          while (valueEnd < objStr.length) {
            if (objStr[valueEnd] == '"' &&
                (valueEnd == 0 || objStr[valueEnd - 1] != '\\')) {
              break;
            }
            valueEnd++;
          }
          value = objStr.substring(valueStart, valueEnd);
          i = valueEnd + 1; // 跳过结束引号
        } else {
          // 无引号的值（读到逗号或结束）
          var valueStart = i;
          var valueEnd = i;
          while (valueEnd < objStr.length && objStr[valueEnd] != ',') {
            valueEnd++;
          }
          value = objStr.substring(valueStart, valueEnd).trim();
          i = valueEnd;
        }

        pairs[key] = value;
      }

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_JSON: Parsed ${pairs.length} pairs: ${pairs.keys.join(", ")}',
      );

      // 对每个键值对，执行规则并存储
      for (final entry in pairs.entries) {
        final key = entry.key;
        final ruleStr = entry.value;

        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'PUT_JSON: Executing rule for "$key": ${DiagnosticLogger.truncate(ruleStr)}',
        );

        // 执行规则
        final result = await analyze(ruleStr, content);

        // 存储结果
        if (result != null) {
          final value = result.toString();
          _currentContext.setVariable(key, value);

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            'PUT_JSON: Stored: $key = ${DiagnosticLogger.truncate(value)}',
          );
        } else {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            'PUT_JSON: Skipped $key (result is null)',
          );
        }
      }

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_JSON: Processed ${pairs.length} variables',
      );
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_JSON: Error processing @put',
        error: e,
      );
    }
  }

  /// 检测规则是否为纯@get（只包含@get:{xxx}，没有其他内容）
  bool _isPureGetRule(String rule) {
    final trimmed = rule.trim();
    // 检测是否只包含@get:{xxx}格式，且移除后为空
    final getPattern = RegExp(r'@get:\{[^}]+\}');
    final withoutGet = trimmed.replaceAll(getPattern, '').trim();
    return withoutGet.isEmpty && getPattern.hasMatch(trimmed);
  }

  /// 检测规则是否为纯JSONPath模板
  /// 支持两种格式：
  /// - {{$.xxx}} - 双花括号格式（标准格式）
  /// - {$.xxx} - 单花括号格式（Legado 兼容格式）
  bool _isPureJsonPathTemplate(String rule) {
    final trimmed = rule.trim();
    // 检测是否只包含JSONPath模板格式
    // 1. 双花括号格式 {{$.xxx}}
    final doublePattern = RegExp(r'\{\{\$\.[^}]+\}\}');
    // 2. 单花括号格式 {$.xxx}（但不是双花括号的一部分）
    final singlePattern = RegExp(r'(?<!\{)\{\$\.[^}]+\}(?!\})');

    var withoutTemplate = trimmed;
    withoutTemplate = withoutTemplate.replaceAll(doublePattern, '').trim();
    withoutTemplate = withoutTemplate.replaceAll(singlePattern, '').trim();

    final hasDoubleTemplate = doublePattern.hasMatch(trimmed);
    final hasSingleTemplate = singlePattern.hasMatch(trimmed);

    return withoutTemplate.isEmpty && (hasDoubleTemplate || hasSingleTemplate);
  }

  /// 检测是否为 @get 后接简单操作符的模式
  ///
  /// 例如：@get:{n}@text, @get:{var}@html, @get:{x}@src
  /// 这种情况下，如果变量存储的是纯文本值，后面的操作符没有意义
  /// 应该直接返回变量值
  bool _isGetWithSimpleOperator(String rule) {
    final trimmed = rule.trim();
    // 匹配 @get:{xxx} 后面只跟一个简单操作符（@text, @html, @src等）
    final pattern = RegExp(
      r'^@get:\{[^}]+\}@(text|html|src|href|id|class)$',
      caseSensitive: false,
    );
    return pattern.hasMatch(trimmed);
  }

  List<({int start, int end, String body})> _extractPutMarkers(String rule) {
    final markers = <({int start, int end, String body})>[];
    final lowerRule = rule.toLowerCase();
    var searchFrom = 0;

    while (searchFrom < rule.length) {
      final start = lowerRule.indexOf('@put:{', searchFrom);
      if (start < 0) break;
      final openBrace = start + 5;
      final closeBrace = _findBalancedBrace(rule, openBrace);
      if (closeBrace < 0) {
        searchFrom = openBrace + 1;
        continue;
      }
      markers.add((
        start: start,
        end: closeBrace + 1,
        body: rule.substring(openBrace + 1, closeBrace),
      ));
      searchFrom = closeBrace + 1;
    }

    return markers;
  }

  /// 检测并处理@put规则
  ///
  /// 支持三种格式：
  /// 1. 简单格式：规则@put:{key} - 将规则执行结果存储到变量key中
  /// 2. JSON格式：@put:{key1:"rule1",key2:"rule2"} - 执行多个规则并存储
  /// 3. 键值对格式：规则@put:{key:value} - 执行value规则并存储到key，规则正常返回
  /// 返回值：(去除@put后的规则, 变量名或null)
  (String, String?) _detectPutRule(String rule) {
    final markers = _extractPutMarkers(rule);
    if (markers.length > 1 &&
        markers.every((marker) => marker.body.contains(':'))) {
      final cleanedRule = StringBuffer();
      var cursor = 0;
      for (final marker in markers) {
        cleanedRule.write(rule.substring(cursor, marker.start));
        cursor = marker.end;
      }
      cleanedRule.write(rule.substring(cursor));

      final combinedPutRule =
          '@put:{${markers.map((marker) => marker.body.trim()).join(',')}}';
      _currentContext.pendingPutRule = combinedPutRule;
      final mainRule = cleanedRule.toString().trim();
      return mainRule.isEmpty
          ? ('', '_JSON_PUT_')
          : (mainRule, '_KEYVALUE_PUT_');
    }

    // 检测JSON格式：@put:{key:"rule"} 或 @put:{key1:"rule1",key2:"rule2"}
    if (rule.startsWith('@put:{') && rule.endsWith('}')) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_VAR: Detected @put JSON format',
      );
      // 这是JSON格式，需要在执行完成后特殊处理
      // 返回空规则和特殊标记
      return ('', '_JSON_PUT_');
    }

    // 检测键值对格式：规则@put:{key:value} 或 规则@put:{key1:value1,key2:value2}
    // 必须包含冒号（与简单格式区分）
    final keyValuePattern = RegExp(
      r'@put:\{[^}]+:[^}]+\}$',
      caseSensitive: false,
    );
    final keyValueMatch = keyValuePattern.firstMatch(rule);

    if (keyValueMatch != null) {
      final putPart = keyValueMatch.group(0)!; // 例如：@put:{bid:$.comic_id}
      final mainRule = rule
          .substring(0, keyValueMatch.start)
          .trim(); // 例如：$.comic_name

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_VAR: Detected @put key-value format: ${DiagnosticLogger.truncate(putPart)}',
      );

      // 保存@put部分到当前上下文，稍后处理
      _currentContext.pendingPutRule = putPart;

      return (mainRule, '_KEYVALUE_PUT_');
    }

    // 检测简单格式：规则@put:{key}
    final putPattern = RegExp(r'@put:\{([^}:"]+)\}$', caseSensitive: false);
    final match = putPattern.firstMatch(rule);

    if (match != null) {
      final variableName = match.group(1)!.trim();
      var cleanRule = rule.replaceAll(match.group(0)!, '').trim();

      if (_shouldPromotePutRegexCapture(cleanRule)) {
        cleanRule = '$cleanRule##\$1###';
      }

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_VAR: Detected @put simple format: {$variableName}, normalizedRule=${DiagnosticLogger.truncate(cleanRule)}',
      );

      return (cleanRule, variableName);
    }

    return (rule, null);
  }

  bool _shouldPromotePutRegexCapture(String rule) {
    final (:baseRule, :replaceRegex, :replacement, :replaceFirst) =
        _splitReplaceRegex(rule);

    if (baseRule.trim().isEmpty ||
        replaceRegex == null ||
        replacement.isNotEmpty ||
        replaceFirst) {
      return false;
    }

    return _regexPatternHasCapturingGroup(replaceRegex);
  }

  bool _regexPatternHasCapturingGroup(String pattern) {
    var escaped = false;
    for (var i = 0; i < pattern.length; i++) {
      final c = pattern[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (c == r'\') {
        escaped = true;
        continue;
      }
      if (c == '(') {
        if (i + 2 < pattern.length &&
            pattern[i + 1] == '?' &&
            pattern[i + 2] == ':') {
          continue;
        }
        return true;
      }
    }
    return false;
  }

  /// 存储规则执行结果到变量
  void _storeRuleResult(String? variableName, dynamic result) {
    if (variableName == null || result == null) return;

    // 如果结果是空数组，不存储
    if (result is List && result.isEmpty) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'PUT_VAR: Skipped storing $variableName (empty result)',
      );
      return;
    }

    final value = result.toString();
    _currentContext.setVariable(variableName, value);

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.ruleAnalyzer,
      'PUT_VAR: Stored: $variableName = ${DiagnosticLogger.truncate(value)}',
    );
  }

  String? _resolveGetVariable(String key, Map<String, dynamic>? context) {
    final storedValue = _currentContext.getVariable(key);
    if (storedValue != null) return storedValue;
    if (context == null) return null;

    String? readMapValue(dynamic value, String field) {
      if (value is Map && value.containsKey(field)) {
        final scopedValue = value[field];
        return scopedValue?.toString();
      }
      return null;
    }

    final directValue = context[key];
    if (directValue != null) return directValue.toString();
    if (key == 'bookName') {
      final bookName = readMapValue(context['book'], 'name');
      if (bookName != null) return bookName;
    }
    if (key == 'title') {
      final chapterTitle = readMapValue(context['chapter'], 'title');
      if (chapterTitle != null) return chapterTitle;
    }

    for (final scopeName in const ['chapter', 'book', 'ruleData', 'source']) {
      final value = readMapValue(context[scopeName], key);
      if (value != null) return value;
    }

    final source = context['source'];
    if (source is Map) {
      final variableStore = source['variableStore'];
      if (variableStore is Map) {
        return readMapValue(variableStore, key);
      }
      if (variableStore is String && variableStore.isNotEmpty) {
        try {
          final decoded = jsonDecode(variableStore);
          final value = readMapValue(decoded, key);
          if (value != null) return value;
        } catch (_) {
          // Malformed source variableStore remains an absent fallback.
        }
      }
    }
    return null;
  }

  /// 替换@get变量引用
  ///
  /// 格式：@get:{key} 或 {{key}}（仅限简单变量名，不包含$开头的JSONPath）
  /// 返回替换后的字符串
  String _replaceGetVariables(String text, {Map<String, dynamic>? context}) {
    var result = text;

    // 处理 @get:{key} 格式
    final getPattern = RegExp(r'@get:\{([^}]+)\}', caseSensitive: false);
    result = result.replaceAllMapped(getPattern, (match) {
      final key = match.group(1)!;
      final value = _resolveGetVariable(key, context) ?? '';
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'GET_VAR: @get:{$key} = ${DiagnosticLogger.truncate(value)}',
      );
      return value;
    });

    // 处理 {{key}} 格式（仅限不以$开头的简单变量名）
    // 以$开头的JSONPath表达式由 _replaceJsonPathTemplates 处理
    // 以java.开头的模板由 _replaceJsTemplates 处理（需要JS引擎执行）
    final bracketPattern = RegExp(r'\{\{([^$}][^}]*)\}\}');
    result = result.replaceAllMapped(bracketPattern, (match) {
      final key = match.group(1)!.trim();
      // 跳过 java.xxx 格式的模板，这些需要 JS 引擎执行
      // 例如：{{java.getString('$.isfinish')}} 不应该被当作普通变量处理
      if (key.startsWith('java.') || key.contains('java.')) {
        return match.group(0)!; // 保留原样，稍后由 _replaceJsTemplates 处理
      }
      // 仅处理简单变量名，其余交给 JS/规则模板处理（对齐 Legado）
      if (!RegExp(r'^\w+$').hasMatch(key)) {
        return match.group(0)!;
      }
      final value = _resolveGetVariable(key, context);
      if (value == null) {
        // 变量不存在时保留模板，供 JS 执行（如 {{page}} / {{book.xxx}}）
        return match.group(0)!;
      }
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'GET_VAR: {{$key}} = ${DiagnosticLogger.truncate(value)}',
      );
      return value;
    });

    return result;
  }

  /// 替换JSONPath模板变量
  ///
  /// 支持两种格式：
  /// - {{$.xxx}} - 双花括号格式（标准格式）
  /// - {$.xxx} - 单花括号格式（Legado 兼容格式）
  ///
  /// 例如：{{$.chapter_newid}} 或 {$.grade} 会从JSON对象中提取对应字段
  ///
  /// 同步执行正则替换
  dynamic _replaceRegexSync(dynamic content, String regexParams) {
    if (content == null) return null;

    // Parse regex params: regex##replacement
    final parts = regexParams.split('##');
    final pattern = parts[0];
    String replacement = '';
    bool replaceFirst = false;

    if (parts.length >= 2) {
      replacement = parts[1];
    }

    // Handle ### suffix for replaceFirst
    if (regexParams.endsWith('###')) {
      replaceFirst = true;
    }

    try {
      final regex = RegExp(pattern, multiLine: true, dotAll: true);

      String apply(String text) {
        if (replaceFirst) {
          return _applyReplaceRegexToString(text, pattern, replacement, true);
        }
        return text.replaceAll(regex, replacement);
      }

      if (content is List) {
        final resList = [];
        for (var item in content) {
          resList.add(apply(item.toString()));
        }
        return resList;
      } else {
        return apply(content.toString());
      }
    } catch (e) {
      return content;
    }
  }

  /// - _replaceGetVariables: 从 RuleContext 中获取已存储的变量
  /// - _replaceJsonPathTemplates: 从当前content（JSON）中动态提取
  String _replaceJsonPathTemplates(String text, dynamic content) {
    var result = text;

    // 1. 先处理双花括号格式 {{$.xxx}}
    result = _replaceSingleJsonPathPattern(
      result,
      content,
      RegExp(r'\{\{\$\.([^}]+)\}\}'),
      '{{',
      '}}',
    );

    // 2. 再处理单花括号格式 {$.xxx}（Legado 兼容）
    // 使用平衡括号匹配，支持嵌套如 {$.data[0].name}
    result = _replaceSingleBraceJsonPath(result, content);

    return result;
  }

  /// 处理 ${...} 模板变量（兼容部分书源的 JS 模板字符串风格）
  ///
  /// 示例：
  /// - `https://example.com/book?bid=${id}`
  /// - `https://example.com/book?bid=${$.id}`
  /// - `https://example.com/book?bid=${id||bookId}`
  String _replaceDollarTemplateVariables(String text, dynamic content) {
    if (!text.contains(r'${')) return text;

    // 纯 JS 规则里的 `${}` 属于 JS 语法本身，不应在规则引擎层替换
    if (_isJavaScriptRule(text)) {
      return text;
    }

    final pattern = RegExp(r'\$\{([^}]+)\}');
    if (!pattern.hasMatch(text)) return text;

    bool replaced = false;
    final replacedText = text.replaceAllMapped(pattern, (match) {
      final rawExpr = match.group(1)?.trim() ?? '';
      if (rawExpr.isEmpty) {
        replaced = true;
        return '';
      }

      final alternatives = rawExpr.split('||');
      for (final alt in alternatives) {
        final expr = alt.trim();
        if (expr.isEmpty) continue;

        String? value;
        if (expr.startsWith('\$.') ||
            expr.startsWith('\$..') ||
            expr.startsWith('\$[')) {
          value = _executeJsonPathOnContent(expr, content);
        } else {
          value = _executeJsonPathOnContent('\$.$expr', content);
          value ??= _currentContext.getVariable(expr);
        }

        if (value != null && value.isNotEmpty) {
          replaced = true;
          return value;
        }
      }

      replaced = true;
      return '';
    });

    if (!replaced) return text;

    // 清理 JS 模板字符串遗留反引号
    var cleaned = replacedText.replaceAll('`', '');
    cleaned = _stripInvalidUrlOptionsIfMalformed(cleaned);
    return cleaned;
  }

  /// 若 `url,{options}` 的 options 部分括号不配对，则视为脏尾巴并剔除
  String _stripInvalidUrlOptionsIfMalformed(String text) {
    final idx = text.lastIndexOf(',{');
    if (idx == -1) return text;

    final optionsPart = text.substring(idx + 1);
    if (_isBalancedBraces(optionsPart)) return text;

    return text.substring(0, idx).trim();
  }

  bool _isBalancedBraces(String input) {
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

  /// 替换 JavaScript 模板变量（异步）
  ///
  /// 处理 {{...}} 格式的模板，对齐 Legado：
  /// - 若模板内容看起来是规则（@ / $. / // 等），则走规则解析
  /// - 否则当作 JS 表达式执行
  ///
  /// 对齐 Legado Android 的 AnalyzeUrl.replaceKeyPageJs 方法：
  /// 使用 RuleAnalyzer.innerRule("{{", "}}") 提取模板内容，然后用 evalJS 执行
  Future<String> _replaceJsTemplates(
    String text,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) async {
    if (!text.contains('{{')) {
      return text;
    }

    final matches = BalancedTemplateScanner.find(text);
    if (matches.isEmpty) {
      return text;
    }

    var result = text;

    // 对齐原版 Legado 架构：注册变量上下文到 JsBridge
    final contextId = JsBridge.registerVariableContext(
      _currentContext.mutableVariables,
    );
    final contextIdInjection = _buildVariableBridgeInjection(contextId);

    String stringifyRuleResult(dynamic value) {
      if (value == null) return '';
      if (value is List) {
        if (value.isEmpty) return '';
        final parts = <String>[];
        for (final item in value) {
          if (item == null) continue;
          if (item is dom.Element) {
            final text = item.text.trim();
            if (text.isNotEmpty) parts.add(text);
          } else {
            final text = item.toString().trim();
            if (text.isNotEmpty) parts.add(text);
          }
        }
        if (parts.isEmpty) return '';
        return parts.length == 1 ? parts.first : parts.join('\n');
      }
      if (value is dom.Element) {
        return value.text.trim();
      }
      return value.toString();
    }

    try {
      for (final match in matches.reversed) {
        final rawTemplate = match.expression;
        final templateContent = rawTemplate.trim();
        if (templateContent.isEmpty) {
          result = result.replaceRange(match.start, match.end, '');
          continue;
        }

        // 规则模板：直接走规则解析（如 {{@@.title@text}}、{{@css:.title}}）
        if (_isRuleExpression(templateContent)) {
          try {
            final ruleResult = await _analyzeSingleRule(
              templateContent,
              content,
              baseUrl: baseUrl,
              context: context,
            );
            final replacement = stringifyRuleResult(ruleResult);
            result = result.replaceRange(match.start, match.end, replacement);
          } catch (e) {
            DiagnosticLogger.logWarning(
              DiagnosticLogger.ruleAnalyzer,
              'RULE_TEMPLATE: 执行失败: $e, 模板: $templateContent',
            );
            result = result.replaceRange(match.start, match.end, '');
          }
          continue;
        }

        DiagnosticLogger.log(
          DiagnosticLogger.ruleAnalyzer,
          'JS_TEMPLATE: 执行 JavaScript 模板: ${DiagnosticLogger.truncate(templateContent, maxLength: 100)}',
        );

        try {
          // result 变量需要设置为 JSON 字符串，因为 java.getString 会做 JSON.parse(result)
          String resultForJs;
          if (content is String) {
            resultForJs = jsonEncode(content);
          } else if (content is Map || content is List) {
            resultForJs = jsonEncode(jsonEncode(content));
          } else {
            resultForJs = jsonEncode(content?.toString() ?? '');
          }

          final encodedBaseUrl = jsonEncode(baseUrl ?? '');

          final jsCode =
              '''
${contextIdInjection}result = $resultForJs;
if (typeof java !== 'undefined' && java && typeof java.setContent === 'function') {
  java.setContent(result, $encodedBaseUrl);
}
$templateContent
''';

          final evalContext = <String, dynamic>{
            // 提供默认对象，避免模板直接访问 `book.xxx/chapter.xxx` 时抛 ReferenceError
            'book': <String, dynamic>{},
            'chapter': <String, dynamic>{},
          };
          if (baseUrl != null) {
            evalContext['baseUrl'] = baseUrl;
          }
          if (context != null) {
            evalContext.addAll(context);
          }
          if (evalContext['book'] == null) {
            evalContext['book'] = <String, dynamic>{};
          }
          if (evalContext['chapter'] == null) {
            evalContext['chapter'] = <String, dynamic>{};
          }

          final jsResult = await _evaluateRuleScript(jsCode, evalContext);

          String replacement;
          if (jsResult == null) {
            replacement = '';
          } else if (jsResult is String) {
            replacement = jsResult;
          } else if (jsResult is num) {
            if (jsResult is double && jsResult == jsResult.truncateToDouble()) {
              replacement = jsResult.toInt().toString();
            } else {
              replacement = jsResult.toString();
            }
          } else {
            replacement = jsResult.toString();
          }

          result = result.replaceRange(match.start, match.end, replacement);
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.ruleAnalyzer,
            'JS_TEMPLATE: 执行失败: $e, 模板: $templateContent',
          );
          result = result.replaceRange(match.start, match.end, '');
        }
      }

      return result;
    } finally {
      JsBridge.unregisterVariableContext(contextId);
    }
  }

  /// 处理双花括号 {{$.xxx}} 格式的 JSONPath 模板
  ///
  /// 支持模板内的 || 运算符，如 {{$.cateFineName||$.categoryName}}
  /// 对齐 Kotlin 原版 AnalyzeByJSonPath.getString 的行为：
  /// - 用 || 分割后逐个尝试
  /// - 找到第一个有效结果就返回
  String _replaceSingleJsonPathPattern(
    String text,
    dynamic content,
    RegExp pattern,
    String startDelim,
    String endDelim,
  ) {
    var result = text;
    final matches = pattern.allMatches(result).toList();

    for (final match in matches) {
      final fieldPath = match.group(1)!;

      // 支持模板内 || 运算符，如 {{$.cateFineName||$.categoryName}}
      // 对齐 Kotlin 原版行为：逐个尝试，找到第一个有效结果就停止
      String? value;
      if (fieldPath.contains('||')) {
        final alternatives = fieldPath.split('||');
        for (final alt in alternatives) {
          final trimmedAlt = alt.trim();
          // 处理 $.xxx 或纯 xxx 两种格式
          final jsonPathRule = trimmedAlt.startsWith('\$.')
              ? trimmedAlt
              : '\$.$trimmedAlt';
          value = _executeJsonPathOnContent(jsonPathRule, content);
          if (value != null && value.isNotEmpty) {
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.ruleAnalyzer,
              'JSONPATH_TEMPLATE_OR: $jsonPathRule = ${DiagnosticLogger.truncate(value)} (从 ${alternatives.length} 个备选中)',
            );
            break; // 找到有效值，停止尝试
          }
        }
      } else {
        final jsonPathRule = '\$.$fieldPath';
        value = _executeJsonPathOnContent(jsonPathRule, content);
      }

      if (value != null) {
        result = result.replaceAll(match.group(0)!, value);
      } else {
        // 替换失败时替换为空字符串
        result = result.replaceAll(match.group(0)!, '');
      }
    }

    return result;
  }

  /// 处理单花括号 {$.xxx} 格式的 JSONPath 模板（Legado 兼容）
  ///
  /// 使用平衡括号匹配算法，支持嵌套括号如 {$.data[0].items[1].name}
  /// 支持模板内的 || 运算符，如 {$.cateFineName||$.categoryName}
  /// 参考 Legado 原版 RuleAnalyzer.kt 的 innerRule 方法
  String _replaceSingleBraceJsonPath(String text, dynamic content) {
    final result = StringBuffer();
    var pos = 0;
    var lastEnd = 0;

    while (pos < text.length) {
      // 查找 {$. 开始标记
      final startIdx = text.indexOf(r'{$.', pos);
      if (startIdx == -1) {
        break;
      }

      // 双花括号已处理。${$.id} 由模板逻辑或 JS 在每一行的上下文中求值。
      if (startIdx > 0 &&
          (text[startIdx - 1] == '{' || text[startIdx - 1] == r'$')) {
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
      final value = _executeJsonPathWithOrOperator(jsonPathExpr, content);

      // 添加匹配前的内容
      result.write(text.substring(lastEnd, startIdx));

      // 添加替换后的值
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

  /// 执行 JSONPath 查询，支持 || 运算符
  ///
  /// 对齐 Kotlin 原版 AnalyzeByJSonPath.getString 的行为：
  /// - 用 || 分割后逐个尝试
  /// - 找到第一个有效结果就返回
  String? _executeJsonPathWithOrOperator(String jsonPathExpr, dynamic content) {
    // 支持 || 运算符，如 $.cateFineName||$.categoryName
    if (jsonPathExpr.contains('||')) {
      final alternatives = jsonPathExpr.split('||');
      for (final alt in alternatives) {
        final trimmedAlt = alt.trim();
        final value = _executeJsonPathOnContent(trimmedAlt, content);
        if (value != null && value.isNotEmpty) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.ruleAnalyzer,
            'JSONPATH_TEMPLATE_OR: $trimmedAlt = ${DiagnosticLogger.truncate(value)} (从 ${alternatives.length} 个备选中)',
          );
          return value;
        }
      }
      return null;
    }

    return _executeJsonPathOnContent(jsonPathExpr, content);
  }

  /// 查找与起始位置 { 匹配的 } 位置（支持嵌套括号）
  int _findBalancedBrace(String text, int start) {
    if (start >= text.length || text[start] != '{') {
      return -1;
    }

    var depth = 0;
    String? quote;
    var escaped = false;
    for (var index = start; index < text.length; index++) {
      final char = text[index];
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
      if (char == '"' || char == "'" || char == '`') {
        quote = char;
      } else if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth == 0) return index;
      }
    }

    return -1;
  }

  /// 在 content 上执行 JSONPath 查询并返回字符串结果
  String? _executeJsonPathOnContent(String jsonPathRule, dynamic content) {
    try {
      // 将content转换为JSON字符串（如果不是字符串）
      String contentStr;
      if (content is String) {
        contentStr = content;
      } else if (content is Map || content is List) {
        contentStr = jsonEncode(content);
      } else {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'JSONPath模板变量 $jsonPathRule 无法处理，content类型: ${content.runtimeType}',
        );
        return null;
      }

      // 使用EnhancedJsonPathParser执行JSONPath查询
      final value = EnhancedJsonPathParser.executeJsonPath(
        jsonPathRule,
        contentStr,
      );

      // 将结果转换为字符串
      if (value != null) {
        String valueStr;
        if (value is List) {
          // 如果结果是列表，取第一个元素
          valueStr = value.isNotEmpty ? value.first.toString() : '';
        } else {
          valueStr = value.toString();
        }

        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          'JSONPATH_TEMPLATE: $jsonPathRule = ${DiagnosticLogger.truncate(valueStr)}',
        );

        return valueStr;
      }
    } catch (e) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        'JSONPath模板变量替换失败: $jsonPathRule, 错误: $e',
      );
    }

    return null;
  }

  /// Replace shared @get and defined {{key}} references without executing a rule.
  String replaceVariableReferences(String rule) => _replaceGetVariables(rule);

  /// 获取变量值
  String? getVariable(String key) {
    return _currentContext.getVariable(key);
  }

  /// 设置变量值
  void putVariable(String key, String value) {
    _currentContext.setVariable(key, value);
    DiagnosticLogger.log(
      DiagnosticLogger.ruleAnalyzer,
      '✅ PUT_VAR: $key = ${DiagnosticLogger.truncate(value)} | 当前变量总数: ${_currentContext.variables.length}',
    );
  }

  /// 清除所有变量
  void clearVariables() {
    final count = _currentContext.variables.length;
    final keys = _currentContext.variables.keys.toList();
    _currentContext.clearVariables();
    DiagnosticLogger.log(
      DiagnosticLogger.ruleAnalyzer,
      '🗑️  CLEAR_VARS: 清除了 $count 个变量 ${keys.isNotEmpty ? "(${keys.join(", ")})" : ""}',
    );
  }

  /// 获取所有变量（用于调试）
  Map<String, String> getAllVariables() {
    return Map.from(_currentContext.variables);
  }

  /// 清理规则编译缓存
  void clearRuleCache() {
    final removed = _compiledRuleCache.length;
    _compiledRuleCache.clear();
    DiagnosticLogger.log(
      DiagnosticLogger.ruleAnalyzer,
      'RULE_CACHE: 清空缓存，释放 $removed 条规则',
    );
  }

  /// 保存当前变量状态快照
  Map<String, String> snapshotVariables() {
    return Map.of(_currentContext.variables);
  }

  /// 恢复变量状态
  void restoreVariables(Map<String, String> snapshot) {
    _currentContext.clearVariables();
    _currentContext.setVariables(snapshot);
  }

  // ===== 两阶段执行支持 =====

  /// 开启HTTP请求捕获模式
  void startHttpCaptureMode() {
    _jsEngine.startHttpCaptureMode();
  }

  /// 关闭HTTP请求捕获模式并返回捕获的请求列表
  List<Map<String, dynamic>> stopHttpCaptureMode() {
    return _jsEngine.stopHttpCaptureMode();
  }

  /// 缓存HTTP响应
  void cacheHttpResponse(String url, String response) {
    _jsEngine.cacheHttpResponse(url, response);
  }

  /// 清除HTTP响应缓存
  void clearHttpCache() {
    _jsEngine.clearHttpCache();
  }

  /// 获取待处理的HTTP请求
  List<Map<String, dynamic>> get pendingHttpRequests =>
      _jsEngine.pendingHttpRequests;

  /// 两阶段执行JavaScript规则
  ///
  /// 第一阶段：捕获HTTP请求参数
  /// 第二阶段：使用预缓存的HTTP响应执行JavaScript
  ///
  /// [rule] JavaScript规则
  /// [content] 内容
  /// [baseUrl] 基础URL
  /// [httpExecutor] HTTP执行器函数，接收URL和参数，返回响应字符串
  Future<dynamic> analyzeWithTwoPhaseExecution(
    String rule,
    dynamic content, {
    String? baseUrl,
    Map<String, dynamic>? context,
    required Future<String> Function(String url, Map<String, dynamic>? args)
    httpExecutor,
  }) async {
    // 第一阶段：捕获HTTP请求
    DiagnosticLogger.log(
      DiagnosticLogger.ruleAnalyzer,
      '两阶段执行 - 第一阶段：捕获HTTP请求',
    );
    List<Map<String, dynamic>> pendingRequests;
    try {
      startHttpCaptureMode();
      // 尝试执行JavaScript，这会捕获HTTP请求
      await analyze(rule, content, baseUrl: baseUrl, context: context);
    } catch (e) {
      if (_activeCancelToken?.isCancelled == true) rethrow;
      // 第一阶段可能会因为缺少HTTP响应而失败，这是预期的
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.ruleAnalyzer,
        '第一阶段执行（预期可能失败）: $e',
      );
    } finally {
      pendingRequests = stopHttpCaptureMode();
    }

    if (pendingRequests.isEmpty) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.ruleAnalyzer,
        '两阶段执行 - 未捕获到HTTP请求',
      );
      // 没有HTTP请求，可能是纯计算规则，直接执行
      try {
        return await analyze(rule, content, baseUrl: baseUrl, context: context);
      } finally {
        clearHttpCache();
      }
    }

    final executedRequestKeys = <String>{};
    await _executeAndCacheTwoPhaseRequests(
      pendingRequests,
      executedRequestKeys,
      httpExecutor,
    );

    while (true) {
      List<Map<String, dynamic>> missingRequests;
      try {
        _jsEngine.startHttpMissingCaptureMode();
        await analyze(rule, content, baseUrl: baseUrl, context: context);
      } catch (e) {
        if (_activeCancelToken?.isCancelled == true) rethrow;
        // 命中已缓存响应后脚本可能继续执行到新的 HTTP 调用并再次失败，这是预期的。
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.ruleAnalyzer,
          '缺失请求捕获（预期可能失败）: $e',
        );
      } finally {
        missingRequests = _jsEngine.stopHttpMissingCaptureMode();
      }

      final newRequests = missingRequests.where((request) {
        return executedRequestKeys.add(_twoPhaseRequestKey(request));
      }).toList();
      if (newRequests.isEmpty) {
        break;
      }
      await _executeAndCacheTwoPhaseRequests(
        newRequests,
        executedRequestKeys,
        httpExecutor,
        markExecuted: false,
      );
    }

    // 第二阶段：使用缓存的HTTP响应执行JavaScript
    DiagnosticLogger.log(
      DiagnosticLogger.ruleAnalyzer,
      '两阶段执行 - 第二阶段：使用缓存响应执行',
    );

    try {
      final result = await analyze(
        rule,
        content,
        baseUrl: baseUrl,
        context: context,
      );

      // 清除缓存
      clearHttpCache();

      return result;
    } finally {
      // 确保清除缓存
      clearHttpCache();
    }
  }

  Future<void> _executeAndCacheTwoPhaseRequests(
    List<Map<String, dynamic>> requests,
    Set<String> executedRequestKeys,
    Future<String> Function(String url, Map<String, dynamic>? args)
    httpExecutor, {
    bool markExecuted = true,
  }) async {
    DiagnosticLogger.log(
      DiagnosticLogger.ruleAnalyzer,
      '两阶段执行 - 执行 ${requests.length} 个HTTP请求',
    );

    for (final request in requests) {
      if (markExecuted) {
        executedRequestKeys.add(_twoPhaseRequestKey(request));
      }

      final url = request['url'] as core.String;
      final options = request['options'];

      DiagnosticLogger.log(
        DiagnosticLogger.ruleAnalyzer,
        '执行HTTP请求: ${url.length > 80 ? url.substring(0, 80) : url}...',
      );

      try {
        final response = await httpExecutor(
          url,
          options is core.Map ? Map<String, dynamic>.from(options) : null,
        );
        _jsEngine.cacheHttpResponseForRequest(request, response);
        DiagnosticLogger.log(
          DiagnosticLogger.ruleAnalyzer,
          'HTTP响应缓存成功: ${response.length} bytes',
        );
      } catch (e) {
        DiagnosticLogger.logError(
          DiagnosticLogger.ruleAnalyzer,
          'HTTP请求失败: $url',
          error: e,
        );
        clearHttpCache();
        rethrow;
      }
    }
  }

  String _twoPhaseRequestKey(Map<String, dynamic> request) {
    return jsonEncode({
      'method': request['method']?.toString().toUpperCase() ?? 'GET',
      'url': request['url']?.toString() ?? '',
      'options': request['options'],
    });
  }
}

/// 规则部分
class RulePart {
  String selector = '';
  String? attribute;
  int? index;
  IndexRange? indexRange;
  List<int>? indices;

  List<T> selectIndices<T>(List<T> items) {
    final selected = {for (final i in indices!) i < 0 ? items.length + i : i};
    if (!excludeMode) {
      return [
        for (final i in selected)
          if (i >= 0 && i < items.length) items[i],
      ];
    }
    return [
      for (var i = 0; i < items.length; i++)
        if (!selected.contains(i)) items[i],
    ];
  }

  Map<String, String> filters = {};

  /// 是否为排除模式（`!` 前缀），true 表示排除指定索引，false 表示选择指定索引
  bool excludeMode = false;

  @override
  String toString() {
    return 'RulePart(selector: $selector, attribute: $attribute, index: $index, range: $indexRange, excludeMode: $excludeMode)';
  }
}

/// 索引区间描述
class IndexRange {
  final int? start;
  final int? end;

  const IndexRange({this.start, this.end});

  /// 将区间应用到列表，支持负数索引
  List<T> apply<T>(List<T> items) {
    if (items.isEmpty) {
      return <T>[];
    }

    var startIndex = start ?? 0;
    var endIndex = end ?? items.length;

    if (startIndex < 0) {
      startIndex = items.length + startIndex;
    }
    if (endIndex < 0) {
      endIndex = items.length + endIndex;
    }

    if (startIndex < 0) startIndex = 0;
    if (startIndex > items.length) startIndex = items.length;
    if (endIndex < 0) endIndex = 0;
    if (endIndex > items.length) endIndex = items.length;

    if (endIndex < startIndex) {
      return <T>[];
    }

    return items.sublist(startIndex, endIndex);
  }

  /// 排除模式：从列表中移除区间内的元素，返回剩余元素
  List<T> applyExclude<T>(List<T> items) {
    if (items.isEmpty) {
      return <T>[];
    }

    var startIndex = start ?? 0;
    var endIndex = end ?? items.length;

    // 处理负数索引
    if (startIndex < 0) {
      startIndex = items.length + startIndex;
    }
    if (endIndex < 0) {
      endIndex = items.length + endIndex;
    }

    // 边界处理
    if (startIndex < 0) startIndex = 0;
    if (startIndex > items.length) startIndex = items.length;
    if (endIndex < 0) endIndex = 0;
    if (endIndex > items.length) endIndex = items.length;

    // 如果区间无效或为空，返回原列表
    if (endIndex <= startIndex) {
      return List.from(items);
    }

    // 生成要排除的索引集合
    final excludeIndexes = <int>{};
    for (var i = startIndex; i < endIndex; i++) {
      excludeIndexes.add(i);
    }

    // 返回不在排除集合中的元素
    final result = <T>[];
    for (var i = 0; i < items.length; i++) {
      if (!excludeIndexes.contains(i)) {
        result.add(items[i]);
      }
    }
    return result;
  }

  @override
  String toString() => 'IndexRange(start: $start, end: $end)';
}
