/// Core rule analysis engine for Legado book sources
/// This is the Dart/Flutter equivalent of Android's AnalyzeRule.kt
///
/// Supports multiple rule types:
/// - CSS selectors (JSoup-like)
/// - XPath expressions
/// - JSONPath expressions
/// - Regex patterns
/// - JavaScript execution
///
/// Rule syntax examples:
/// - CSS: @CSS:.book-item@text
/// - XPath: @XPath://div[@class='content']
/// - JSON: @Json:$.data.list
/// - Regex: `<regex pattern>`##`<replacement>`
/// - JS: {{js code}} or `<js:code>`
library;

import 'package:legado_ios/utils/lenient_json_decoder.dart';

import 'package:legado_ios/services/script/analyze_by_jsoup.dart';
import 'package:legado_ios/services/script/analyze_by_xpath.dart';
import 'package:legado_ios/services/script/analyze_by_jsonpath.dart';
import 'package:legado_ios/services/script/analyze_by_regex.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/javascript_exceptions.dart';
import 'package:legado_ios/utils/logger.dart';

/// Rule mode enumeration
enum RuleMode {
  /// Default mode (CSS selector / JSoup)
  defaultMode,

  /// XPath mode
  xpath,

  /// JSONPath mode
  json,

  /// JavaScript mode
  js,

  /// Regex mode
  regex,

  /// Mixed literal text plus {{...}} placeholders
  template,
}

/// Rule data interface for providing context during rule execution
abstract class RuleDataInterface {
  /// Get a variable value
  String? getVariable(String key);

  /// Put a variable value
  void putVariable(String key, String value);

  /// Get all variables
  Map<String, String> get variables;
}

/// Source rule representing a single rule in a rule chain
class SourceRule {
  /// The rule string (after processing)
  String rule;

  /// The rule mode
  RuleMode mode;

  /// Replacement regex pattern
  String replaceRegex;

  /// Replacement string
  String replacement;

  /// Whether to replace only the first match
  bool replaceFirst;

  /// Put map for storing variables
  Map<String, String> putMap;

  /// Rule parameters (for {{}} and @get: patterns)
  List<String> ruleParam;

  /// Rule types (for regex group references)
  List<int> ruleType;

  SourceRule({
    required this.rule,
    this.mode = RuleMode.defaultMode,
    this.replaceRegex = '',
    this.replacement = '',
    this.replaceFirst = false,
    Map<String, String>? putMap,
    List<String>? ruleParam,
    List<int>? ruleType,
  }) : putMap = putMap ?? {},
       ruleParam = ruleParam ?? [],
       ruleType = ruleType ?? [];

  /// Get number of parameters
  int getParamSize() => ruleParam.length;
}

/// Main rule analyzer class - equivalent to Android's AnalyzeRule
class AnalyzeRule {
  /// The content to analyze
  dynamic _content;

  /// Base URL for resolving relative URLs
  String? _baseUrl;

  /// Redirect URL
  String? _redirectUrl;

  /// Whether the content is JSON
  bool _isJSON = false;

  /// Whether in regex mode
  final bool _isRegex = false;

  /// Book source (optional)

  /// Rule data interface for variable storage
  final RuleDataInterface? _ruleData;

  /// Cached analyzers
  AnalyzeByJSoup? _analyzeByJSoup;
  AnalyzeByXPath? _analyzeByXPath;
  AnalyzeByJSONPath? _analyzeByJSONPath;

  /// JavaScript engine instance
  JsEngine? _jsEngine;

  /// Rule cache
  final Map<String, List<SourceRule>> _stringRuleCache = {};
  final Map<String, RegExp> _regexCache = {};

  /// Constructor
  AnalyzeRule({RuleDataInterface? ruleData}) : _ruleData = ruleData;

  /// Set content to analyze
  AnalyzeRule setContent(dynamic content, [String? baseUrl]) {
    if (content == null) {
      throw ArgumentError('Content cannot be null');
    }

    _content = content;
    _isJSON = _isJSONContent(content);
    if (baseUrl != null) {
      _baseUrl = baseUrl;
    }

    // Reset cached analyzers
    _analyzeByJSoup = null;
    _analyzeByXPath = null;
    _analyzeByJSONPath = null;

    return this;
  }

  /// Set base URL
  AnalyzeRule setBaseUrl(String? baseUrl) {
    _baseUrl = baseUrl;
    return this;
  }

  /// Set redirect URL
  AnalyzeRule setRedirectUrl(String? url) {
    _redirectUrl = url;
    return this;
  }

  /// Check if content is JSON
  bool _isJSONContent(dynamic content) {
    if (content is Map || content is List) {
      return true;
    }
    if (content is String) {
      final trimmed = content.trim();
      return trimmed.startsWith('{') || trimmed.startsWith('[');
    }
    return false;
  }

  /// Get string using rule
  Future<String> getString(String? ruleStr, {bool isUrl = false}) async {
    if (ruleStr == null || ruleStr.isEmpty) {
      return '';
    }

    final ruleList = _splitSourceRule(ruleStr);
    return _getStringFromRules(ruleList, isUrl: isUrl);
  }

  /// Get string list using rule
  Future<List<String>> getStringList(
    String? ruleStr, {
    bool isUrl = false,
  }) async {
    if (ruleStr == null || ruleStr.isEmpty) {
      return [];
    }

    final ruleList = _splitSourceRule(ruleStr);
    return _getStringListFromRules(ruleList, isUrl: isUrl);
  }

  /// Get elements using rule
  Future<List<dynamic>> getElements(String ruleStr) async {
    if (ruleStr.isEmpty) {
      return [];
    }

    final ruleList = _splitSourceRule(ruleStr);
    return _getElementsFromRules(ruleList);
  }

  /// Internal: Get string from rule list
  Future<String> _getStringFromRules(
    List<SourceRule> ruleList, {
    dynamic mContent,
    bool isUrl = false,
  }) async {
    if (ruleList.isEmpty) {
      return '';
    }

    dynamic result = mContent ?? _content;
    if (result == null) {
      return '';
    }

    for (final sourceRule in ruleList) {
      // Put variables from putMap
      for (final entry in sourceRule.putMap.entries) {
        final value = await getString(entry.value);
        _putVariable(entry.key, value);
      }

      // Make up rule with parameters
      await _makeUpRule(sourceRule, result);

      if (result == null) {
        continue;
      }

      final rule = sourceRule.rule;

      if (rule.isNotEmpty) {
        result = await _executeRule(sourceRule, result);
      }

      // Apply replacement
      if (sourceRule.replaceRegex.isNotEmpty && result != null) {
        result = _replaceRegex(result.toString(), sourceRule);
      }
    }

    if (result == null) {
      return '';
    }

    String resultStr = result.toString();

    // Unescape HTML entities
    if (resultStr.contains('&')) {
      resultStr = _unescapeHtml(resultStr);
    }

    // Handle URL resolution
    if (isUrl) {
      if (resultStr.isEmpty) {
        return _baseUrl ?? '';
      }
      return _resolveUrl(resultStr);
    }

    return resultStr;
  }

  /// Internal: Get string list from rule list
  Future<List<String>> _getStringListFromRules(
    List<SourceRule> ruleList, {
    dynamic mContent,
    bool isUrl = false,
  }) async {
    if (ruleList.isEmpty) {
      return [];
    }

    dynamic result = mContent ?? _content;
    if (result == null) {
      return [];
    }

    for (final sourceRule in ruleList) {
      // Put variables from putMap
      for (final entry in sourceRule.putMap.entries) {
        final value = await getString(entry.value);
        _putVariable(entry.key, value);
      }

      // Make up rule with parameters
      await _makeUpRule(sourceRule, result);

      if (result == null) {
        continue;
      }

      final rule = sourceRule.rule;

      if (rule.isNotEmpty) {
        result = await _executeRule(sourceRule, result);
      }

      // Apply replacement to list items
      if (sourceRule.replaceRegex.isNotEmpty && result is List) {
        result = result.map((item) {
          return _replaceRegex(item.toString(), sourceRule);
        }).toList();
      } else if (sourceRule.replaceRegex.isNotEmpty && result != null) {
        result = _replaceRegex(result.toString(), sourceRule);
      }
    }

    if (result == null) {
      return [];
    }

    // Convert result to string list
    List<String> stringList;
    if (result is String) {
      stringList = result.split('\n').where((s) => s.isNotEmpty).toList();
    } else if (result is List) {
      stringList = result.map((e) => e.toString()).toList();
    } else {
      stringList = [result.toString()];
    }

    // Handle URL resolution
    if (isUrl) {
      final urlList = <String>[];
      for (final url in stringList) {
        final absoluteUrl = _resolveUrl(url);
        if (absoluteUrl.isNotEmpty && !urlList.contains(absoluteUrl)) {
          urlList.add(absoluteUrl);
        }
      }
      return urlList;
    }

    return stringList;
  }

  /// Internal: Get elements from rule list
  Future<List<dynamic>> _getElementsFromRules(List<SourceRule> ruleList) async {
    if (ruleList.isEmpty) {
      return [];
    }

    dynamic result = _content;
    if (result == null) {
      return [];
    }

    for (final sourceRule in ruleList) {
      // Put variables from putMap
      for (final entry in sourceRule.putMap.entries) {
        final value = await getString(entry.value);
        _putVariable(entry.key, value);
      }

      if (result == null) {
        continue;
      }

      // 使用专门的元素提取方法
      result = await _executeRuleForElements(sourceRule, result);
    }

    if (result == null) {
      return [];
    }

    if (result is List) {
      return result;
    }

    return [result];
  }

  /// Execute a rule for extracting elements (not strings)
  Future<dynamic> _executeRuleForElements(
    SourceRule sourceRule,
    dynamic content,
  ) async {
    final rule = sourceRule.rule;

    switch (sourceRule.mode) {
      case RuleMode.js:
        return await _executeJavaScript(rule, content);

      case RuleMode.json:
        // 使用 AnalyzeByJSONPath.getList() 提取元素
        return await _getAnalyzeByJSONPath(content).getList(rule) ?? [];

      case RuleMode.xpath:
        // 使用 AnalyzeByXPath.getElements() 提取元素
        return await _getAnalyzeByXPath(content).getElements(rule) ?? [];

      case RuleMode.regex:
        return AnalyzeByRegex.getElements(content.toString(), [rule]);

      case RuleMode.defaultMode:
        // 关键修复:使用 getElements() 而不是 getString()
        return _getAnalyzeByJSoup(content).getElements(rule);

      case RuleMode.template:
        return content;
    }
  }

  /// Execute a rule based on its mode
  Future<dynamic> _executeRule(SourceRule sourceRule, dynamic content) async {
    final rule = sourceRule.rule;

    switch (sourceRule.mode) {
      case RuleMode.js:
        return await _executeJavaScript(rule, content);

      case RuleMode.json:
        return _getAnalyzeByJSONPath(content).getString(rule);

      case RuleMode.xpath:
        return _getAnalyzeByXPath(content).getString(rule);

      case RuleMode.regex:
        return AnalyzeByRegex.getElements(content.toString(), [rule]);

      case RuleMode.defaultMode:
        return _getAnalyzeByJSoup(content).getString(rule);

      case RuleMode.template:
        return rule;
    }
  }

  /// Execute JavaScript code
  Future<dynamic> _executeJavaScript(String script, dynamic content) async {
    try {
      // Initialize JS engine if not already initialized
      _jsEngine ??= JsEngine.instance;
      await _jsEngine!.initialize();

      // Prepare context variables
      final context = <String, dynamic>{
        'result': _contentToString(content),
        'baseUrl': _baseUrl ?? '',
      };

      // Add all rule data variables
      if (_ruleData != null) {
        context.addAll(_ruleData.variables);
      }

      // Execute JavaScript
      final jsResult = await _jsEngine!.evaluateWithContext(
        script,
        context: context,
      );

      AppLogger.instance.debug('JS execution result: $jsResult');
      return jsResult;
    } on JavaScriptExecutionException catch (e) {
      AppLogger.instance.warning('JS execution error: ${e.message}');
      return null; // Fallback to null on error
    } catch (e, st) {
      AppLogger.instance.error('Unexpected JS error', e, st);
      return null;
    }
  }

  /// Convert content to string for JS context
  String _contentToString(dynamic content) {
    if (content == null) return '';
    if (content is String) return content;
    if (content is List) return content.join('\n');
    return content.toString();
  }

  /// Make up rule with parameters ({{}} and @get:)
  Future<void> _makeUpRule(SourceRule sourceRule, dynamic result) async {
    if (sourceRule.ruleParam.isEmpty) {
      return;
    }

    final buffer = StringBuffer();
    final indexes = sourceRule.mode == RuleMode.template
        ? List<int>.generate(sourceRule.ruleParam.length, (i) => i)
        : List<int>.generate(sourceRule.ruleParam.length, (i) => i).reversed;

    for (final i in indexes) {
      final param = sourceRule.ruleParam[i];
      final type = sourceRule.ruleType[i];

      if (type == -1) {
        // {{...}} 既可能是 JS，也可能是当前内容上的规则取值。
        // 对于 $.vod_id / @get:key / 普通规则串，优先按规则求值，
        // 只有明显不是规则表达式时才回退到 JS 执行。
        final trimmedParam = param.trim();
        final looksLikeRuleReference = _looksLikeInlineRuleReference(
          trimmedParam,
        );
        if (looksLikeRuleReference) {
          try {
            final inlineRuleResult = await _getStringFromRules(
              _splitSourceRule(trimmedParam),
              mContent: result,
            );
            buffer.write(inlineRuleResult);
          } catch (e) {
            AppLogger.instance.warning(
              'Inline rule param evaluation failed: $e',
            );
            buffer.write('');
          }
        } else {
          try {
            final jsResult = await _executeJavaScript(trimmedParam, result);
            buffer.write(jsResult?.toString() ?? '');
          } catch (e) {
            AppLogger.instance.warning('JS param evaluation failed: $e');
            buffer.write('');
          }
        }
      } else if (type == -2) {
        // @get: variable retrieval
        buffer.write(_getVariable(param) ?? '');
      } else if (type == 0) {
        buffer.write(param);
      } else if (type > 0) {
        // Regex group reference
        if (result is List && result.length > type) {
          buffer.write(result[type]?.toString() ?? '');
        }
      }
    }

    sourceRule.rule = buffer.toString();

    // Split regex replacement parts
    final parts = sourceRule.rule.split('##');
    sourceRule.rule = parts[0].trim();
    if (parts.length > 1) {
      sourceRule.replaceRegex = parts[1];
    }
    if (parts.length > 2) {
      sourceRule.replacement = parts[2];
    }
    if (parts.length > 3) {
      sourceRule.replaceFirst = true;
    }
  }

  bool _looksLikeInlineRuleReference(String value) {
    if (value.isEmpty) return false;

    if (value.startsWith('@get:')) return true;
    if (value.startsWith(r'$.') || value.startsWith(r'$[')) return true;
    if (value.startsWith('@css:') ||
        value.startsWith('@CSS:') ||
        value.startsWith('@xpath:') ||
        value.startsWith('@XPath:') ||
        value.startsWith('@json:') ||
        value.startsWith('@Json:') ||
        value.startsWith('@@')) {
      return true;
    }

    // 常见规则串：选择器/属性访问/模板拼接，通常不包含语句级 JS 关键字
    final hasRuleMarkers =
        value.contains('@') ||
        value.contains('##') ||
        value.contains('||') ||
        value.contains('&&');
    if (hasRuleMarkers) {
      return true;
    }

    final jsStatementPattern = RegExp(
      r'\b(return|var|let|const|if|else|for|while|function|new)\b',
    );
    if (jsStatementPattern.hasMatch(value)) {
      return false;
    }

    // 对于简单字段/路径访问表达式，优先按规则求值。
    if (RegExp(r'^[a-zA-Z0-9_\.\[\]\-\:\(\)]+$').hasMatch(value)) {
      return true;
    }

    return false;
  }

  /// Apply regex replacement
  String _replaceRegex(String text, SourceRule rule) {
    if (rule.replaceRegex.isEmpty) {
      return text;
    }

    try {
      final regex = _getRegex(rule.replaceRegex);
      if (regex == null) {
        return text.replaceAll(rule.replaceRegex, rule.replacement);
      }

      if (rule.replaceFirst) {
        final match = regex.firstMatch(text);
        if (match != null) {
          return match.group(0)!.replaceFirst(regex, rule.replacement);
        }
        return rule.replacement;
      } else {
        return text.replaceAll(regex, rule.replacement);
      }
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeRule] Regex replacement error: $e');
      return text;
    }
  }

  /// Get or create RegExp with caching
  RegExp? _getRegex(String pattern) {
    return _regexCache.putIfAbsent(pattern, () {
      try {
        return RegExp(pattern);
      } catch (e) {
        AppLogger.instance.debug(
          '[AnalyzeRule] Invalid regex pattern: $pattern',
        );
        return RegExp(RegExp.escape(pattern)); // Fallback to literal match
      }
    });
  }

  /// Split source rule into rule list
  List<SourceRule> _splitSourceRule(String ruleStr) {
    // Check cache first
    if (_stringRuleCache.containsKey(ruleStr)) {
      return _stringRuleCache[ruleStr]!;
    }

    final ruleList = <SourceRule>[];
    RuleMode mode = _isRegex ? RuleMode.regex : RuleMode.defaultMode;

    // Handle all-in-one regex mode
    if (ruleStr.startsWith(':')) {
      mode = RuleMode.regex;
      ruleStr = ruleStr.substring(1);
    }

    // Split by JS patterns
    final jsSplitResult = _splitByJS(ruleStr);

    for (final part in jsSplitResult) {
      if (part['isJS'] == true) {
        final content = part['content']! as String;
        final isExplicitJs = part['isExplicitJs'] == true;
        if (isExplicitJs) {
          ruleList.add(SourceRule(rule: content, mode: RuleMode.js));
        } else {
          final templateRule = SourceRule(rule: '', mode: mode);
          templateRule.ruleParam.add(content);
          templateRule.ruleType.add(-1);
          ruleList.add(templateRule);
        }
      } else {
        ruleList.add(_parseSourceRule(part['content']!, mode));
      }
    }

    final hasInlineTemplateParam = jsSplitResult.any(
      (part) => part['isJS'] == true && part['isExplicitJs'] != true,
    );
    final hasLiteralPart = jsSplitResult.any(
      (part) => part['isJS'] != true && (part['content'] as String).isNotEmpty,
    );
    if (hasInlineTemplateParam && hasLiteralPart) {
      final templateRule = SourceRule(rule: '', mode: RuleMode.template);
      for (final part in jsSplitResult) {
        final content = part['content']! as String;
        if (part['isJS'] == true) {
          templateRule.ruleParam.add(content);
          templateRule.ruleType.add(-1);
        } else {
          templateRule.ruleParam.add(content);
          templateRule.ruleType.add(0);
        }
      }
      ruleList
        ..clear()
        ..add(templateRule);
    }

    // Cache the result
    if (_stringRuleCache.length < 100) {
      _stringRuleCache[ruleStr] = ruleList;
    }

    return ruleList;
  }

  /// Parse a single source rule
  SourceRule _parseSourceRule(String ruleStr, RuleMode defaultMode) {
    RuleMode mode = defaultMode;
    String rule = ruleStr;

    // Detect rule mode by prefix (case-insensitive comparison)
    final ruleLower = rule.toLowerCase();
    if (ruleLower.startsWith('@css:')) {
      mode = RuleMode.defaultMode;
      rule = rule.substring(5);
    } else if (rule.startsWith('@@')) {
      mode = RuleMode.defaultMode;
      rule = rule.substring(2);
    } else if (ruleLower.startsWith('@xpath:')) {
      mode = RuleMode.xpath;
      rule = rule.substring(7);
    } else if (ruleLower.startsWith('@json:')) {
      mode = RuleMode.json;
      rule = rule.substring(6);
    } else if (_isJSON || rule.startsWith('\$.') || rule.startsWith('\$[')) {
      mode = RuleMode.json;
    } else if (rule.startsWith('/')) {
      // XPath has obvious pattern
      mode = RuleMode.xpath;
    }

    // Extract @put: variables
    final putMap = <String, String>{};
    rule = _extractPutRule(rule, putMap);

    return SourceRule(rule: rule, mode: mode, putMap: putMap);
  }

  /// Split rule string by JavaScript patterns
  List<Map<String, dynamic>> _splitByJS(String ruleStr) {
    final result = <Map<String, dynamic>>[];
    final jsPattern = RegExp(r'<js>([\s\S]*?)</js>|\{\{([\s\S]*?)\}\}');

    int lastEnd = 0;
    for (final match in jsPattern.allMatches(ruleStr)) {
      // Add non-JS part before this match
      if (match.start > lastEnd) {
        final nonJS = ruleStr.substring(lastEnd, match.start);
        if (nonJS.isNotEmpty) {
          result.add({'content': nonJS, 'isJS': false});
        }
      }

      // Add JS part
      final jsCode = match.group(1) ?? match.group(2) ?? '';
      result.add({
        'content': jsCode,
        'isJS': true,
        'isExplicitJs': match.group(1) != null,
      });

      lastEnd = match.end;
    }

    // Add remaining non-JS part
    if (lastEnd < ruleStr.length) {
      result.add({'content': ruleStr.substring(lastEnd), 'isJS': false});
    }

    // If no JS patterns found, return the whole string as non-JS
    if (result.isEmpty) {
      result.add({'content': ruleStr, 'isJS': false});
    }

    return result;
  }

  /// 提取 @put: 规则
  /// 支持非标准JSON（单引号、无引号键名等）
  String _extractPutRule(String ruleStr, Map<String, String> putMap) {
    final putPattern = RegExp(r'@put:(\{[^}]+?\})', caseSensitive: false);
    var result = ruleStr;

    for (final match in putPattern.allMatches(ruleStr)) {
      result = result.replaceAll(match.group(0)!, '');
      final jsonStr = match.group(1)!;

      final json = LenientJsonDecoder.decodeMap(jsonStr);
      if (json != null) {
        json.forEach((key, value) {
          putMap[key] = value.toString();
        });
      } else {
        AppLogger.instance.debug(
          '[AnalyzeRule] Failed to parse @put JSON: $jsonStr',
        );
      }
    }

    return result;
  }

  /// Get JSoup analyzer
  AnalyzeByJSoup _getAnalyzeByJSoup(dynamic content) {
    if (content == _content && _analyzeByJSoup != null) {
      return _analyzeByJSoup!;
    }

    final analyzer = AnalyzeByJSoup(content);
    if (content == _content) {
      _analyzeByJSoup = analyzer;
    }
    return analyzer;
  }

  /// Get XPath analyzer
  AnalyzeByXPath _getAnalyzeByXPath(dynamic content) {
    if (content == _content && _analyzeByXPath != null) {
      return _analyzeByXPath!;
    }

    final analyzer = AnalyzeByXPath(content);
    if (content == _content) {
      _analyzeByXPath = analyzer;
    }
    return analyzer;
  }

  /// Get JSONPath analyzer
  AnalyzeByJSONPath _getAnalyzeByJSONPath(dynamic content) {
    if (content == _content && _analyzeByJSONPath != null) {
      return _analyzeByJSONPath!;
    }

    final analyzer = AnalyzeByJSONPath(content);
    if (content == _content) {
      _analyzeByJSONPath = analyzer;
    }
    return analyzer;
  }

  /// Resolve relative URL to absolute
  String _resolveUrl(String url) {
    if (url.isEmpty) {
      return '';
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    final baseUrl = _redirectUrl ?? _baseUrl;
    if (baseUrl == null || baseUrl.isEmpty) {
      return url;
    }

    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(url);
      return resolved.toString();
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeRule] URL resolution error: $e');
      return url;
    }
  }

  /// Unescape HTML entities
  String _unescapeHtml(String text) {
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ');
  }

  /// Put variable
  void _putVariable(String key, String value) {
    _ruleData?.putVariable(key, value);
  }

  /// Get variable
  String? _getVariable(String key) {
    // Special built-in variables
    if (key == 'baseUrl') {
      return _baseUrl;
    }

    return _ruleData?.getVariable(key);
  }
}
