import 'package:legado_ios/services/javascript/source_login_policy.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/performance_config.dart';
import 'package:legado_ios/services/performance/optimized_js_engine.dart';
import 'package:legado_ios/services/javascript/js_lib_cache.dart';
import 'package:legado_ios/services/javascript/js_security_config.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';

/// Rule execution context for JavaScript engine
///
/// Contains all context variables needed for rule execution, matching Android's AnalyzeRule context
class RuleContext {
  /// Base URL for resolving relative URLs
  final String? baseUrl;

  /// HTML/JSON result from previous operation (used in chained rules)
  final String? result;

  /// Raw image response bytes for ContentRule.imageDecode.
  final Uint8List? resultBytes;

  /// Current book source
  final BookSource? source;

  /// Current RSS source (for RSS operations)
  final RssSource? rssSource;

  /// Current book
  final Book? book;

  /// Current chapter
  final BookChapter? chapter;

  /// RSS article (for RSS sources)
  final RssArticle? rssArticle;

  /// Title (for various contexts)
  final String? title;

  /// Source content (HTML/JSON)
  final String? src;

  /// Next chapter URL
  final String? nextChapterUrl;

  /// Current page number (for paginated content)
  final int? page;

  /// Search key (for search operations)
  final String? key;

  /// Additional custom variables
  final Map<String, dynamic>? customVariables;

  const RuleContext({
    this.baseUrl,
    this.result,
    this.resultBytes,
    this.source,
    this.rssSource,
    this.book,
    this.chapter,
    this.rssArticle,
    this.title,
    this.src,
    this.nextChapterUrl,
    this.page,
    this.key,
    this.customVariables,
  });

  /// Convert context to JavaScript variables map
  Map<String, dynamic> toJsVariables() {
    final vars = <String, dynamic>{};

    if (baseUrl != null) vars['baseUrl'] = baseUrl;
    if (result != null) vars['result'] = result;
    if (resultBytes != null) vars['result'] = resultBytes!.toList();
    // 对于 JS 执行，source 变量应该指向当前源（BookSource 或 RssSource）
    if (source != null) {
      vars['source'] = source!.toRuleJson();
    } else if (rssSource != null) {
      final rssJson = Map<String, dynamic>.from(rssSource!.toJson());
      rssJson.addAll(<String, dynamic>{
        'sourceUrl': rssSource!.sourceUrl,
        'sourceName': rssSource!.sourceName,
        'sourceIcon': rssSource!.sourceIcon,
        'sourceGroup': rssSource!.sourceGroup,
        'sourceComment': rssSource!.sourceComment,
        'variableComment': rssSource!.variableComment,
        'jsLib': rssSource!.jsLib,
        'enabledCookieJar': rssSource!.enabledCookieJar,
        'concurrentRate': rssSource!.concurrentRate,
        'loginUrl': rssSource!.loginUrl,
        'loginUi': rssSource!.loginUi,
        'loginCheckJs': rssSource!.loginCheckJs,
        'coverDecodeJs': rssSource!.coverDecodeJs,
        'sortUrl': rssSource!.sortUrl,
        'singleUrl': rssSource!.singleUrl,
        'articleStyle': rssSource!.articleStyle,
        'ruleArticles': rssSource!.ruleArticles,
        'ruleNextPage': rssSource!.ruleNextPage,
        'ruleTitle': rssSource!.ruleTitle,
        'rulePubDate': rssSource!.rulePubDate,
        'ruleDescription': rssSource!.ruleDescription,
        'ruleImage': rssSource!.ruleImage,
        'ruleLink': rssSource!.ruleLink,
        'ruleContent': rssSource!.ruleContent,
        'contentWhitelist': rssSource!.contentWhitelist,
        'contentBlacklist': rssSource!.contentBlacklist,
        'shouldOverrideUrlLoading': rssSource!.shouldOverrideUrlLoading,
        'enableJs': rssSource!.enableJs,
        'loadWithBaseUrl': rssSource!.loadWithBaseUrl,
        'injectJs': rssSource!.injectJs,
        'contentRenderMode': rssSource!.contentRenderMode,
        'lastUpdateTime': rssSource!.lastUpdateTime,
        'customOrder': rssSource!.customOrder,
      });
      vars['source'] = rssJson;
    }
    if (book != null) vars['book'] = book!.toJson();
    if (chapter != null) vars['chapter'] = chapter!.toJson();
    if (rssArticle != null) vars['rssArticle'] = rssArticle!.toJson();
    if (title != null) vars['title'] = title;
    if (src != null) vars['src'] = src;
    if (nextChapterUrl != null) vars['nextChapterUrl'] = nextChapterUrl;
    if (page != null) vars['page'] = page;
    if (key != null) vars['key'] = key;
    if (customVariables != null) vars.addAll(customVariables!);

    return vars;
  }

  /// Create a copy with updated values
  RuleContext copyWith({
    String? baseUrl,
    String? result,
    Uint8List? resultBytes,
    BookSource? source,
    RssSource? rssSource,
    Book? book,
    BookChapter? chapter,
    RssArticle? rssArticle,
    String? title,
    String? src,
    String? nextChapterUrl,
    int? page,
    String? key,
    Map<String, dynamic>? customVariables,
  }) {
    return RuleContext(
      baseUrl: baseUrl ?? this.baseUrl,
      result: result ?? this.result,
      resultBytes: resultBytes ?? this.resultBytes,
      source: source ?? this.source,
      rssSource: rssSource ?? this.rssSource,
      book: book ?? this.book,
      chapter: chapter ?? this.chapter,
      rssArticle: rssArticle ?? this.rssArticle,
      title: title ?? this.title,
      src: src ?? this.src,
      nextChapterUrl: nextChapterUrl ?? this.nextChapterUrl,
      page: page ?? this.page,
      key: key ?? this.key,
      customVariables: customVariables ?? this.customVariables,
    );
  }
}

/// Unified JavaScript executor for Legado book source rules
///
/// This executor integrates:
/// - Context pooling and script caching from OptimizedJsEngine
/// - Enhanced JS capabilities from JsEngine
/// - Timeout control and performance monitoring
/// - jsLib injection and caching via JsLibCache
/// - Future extension points for java.* APIs
class RuleJsExecutor {
  static RuleJsExecutor? _instance;
  late final OptimizedJsEngine _engine;
  late final JsLibCache _jsLibCache;
  late final JsSecurityConfig _securityConfig;
  bool _disposed = false;

  /// Default timeout for script execution (10 seconds)
  static const Duration defaultTimeout = Duration(seconds: 10);

  /// Get singleton instance
  static RuleJsExecutor get instance {
    _instance ??= RuleJsExecutor._();
    return _instance!;
  }

  /// Create executor with custom configuration
  factory RuleJsExecutor({
    JsEngineConfig? config,
    JsLibCache? jsLibCache,
    JsSecurityConfig? securityConfig,
  }) {
    return RuleJsExecutor._(
      config: config,
      jsLibCache: jsLibCache,
      securityConfig: securityConfig,
    );
  }

  RuleJsExecutor._({
    JsEngineConfig? config,
    JsLibCache? jsLibCache,
    JsSecurityConfig? securityConfig,
  }) {
    _engine = OptimizedJsEngine(
      config:
          config ??
          const JsEngineConfig(
            enablePooling: true,
            enableScriptCache: true,
            enableAutoGc: true,
            poolSize: 3,
            scriptCacheSize: 100,
            scriptCacheTtl: 3600, // 1 hour
            gcInterval: 300, // 5 minutes
          ),
    );
    _jsLibCache = jsLibCache ?? JsLibCache.instance;
    _securityConfig =
        securityConfig ??
        (kReleaseMode
            ? JsSecurityConfig.production
            : JsSecurityConfig.development);

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[RuleJsExecutor] Initialized with optimizations enabled',
      );
      AppLogger.instance.debug(
        '[RuleJsExecutor] Security config: $_securityConfig',
      );
    }
  }

  /// Execute a rule with full context
  ///
  /// This is the primary method for executing book source rules that may contain JavaScript.
  /// The rule can be:
  /// - Pure JavaScript: will be executed directly
  /// - JavaScript wrapped in `<js>`...`</js>`: tags will be removed before execution
  /// - Expression with @js: prefix: prefix will be removed and code executed
  ///
  /// [rule] - The rule to execute (may contain JS code)
  /// [context] - Rule execution context containing all variables
  /// [timeout] - Optional timeout (defaults to 10 seconds)
  ///
  /// Returns the execution result (type varies based on script output)
  Future<dynamic> execute(
    String rule,
    RuleContext context, {
    Duration? timeout,
  }) async {
    if (_disposed) {
      throw StateError('RuleJsExecutor has been disposed');
    }

    // Clean the rule (remove `<js>` tags, @js: prefix, etc.)
    final cleanedRule = _cleanRule(rule);

    // Validate code security
    final validationError = _securityConfig.validateCode(cleanedRule);
    if (validationError != null) {
      throw SecurityException(validationError);
    }

    if (kDebugMode) {
      final preview = cleanedRule.length > 100
          ? '${cleanedRule.substring(0, 100)}...'
          : cleanedRule;
      AppLogger.instance.debug('[RuleJsExecutor] Executing rule: $preview');
      AppLogger.instance.debug(
        '[RuleJsExecutor] Context variables: ${context.toJsVariables().keys}',
      );
    }

    try {
      // Build the complete script with context injection and jsLib
      final script = await _buildScript(cleanedRule, context);

      // Inject security checks
      final secureScript = _securityConfig.injectSecurityChecks(script);

      // Validate and clamp timeout
      final validatedTimeout = _securityConfig.validateTimeout(
        timeout ?? defaultTimeout,
      );

      // Execute using optimized engine
      final sourceContext = context.toJsVariables()['source'];
      final result = await SourceLoginPolicy.withSource(
        sourceContext is Map
            ? Map<String, dynamic>.from(sourceContext)
            : const <String, dynamic>{},
        () => _engine.execute(
          secureScript,
          [], // Context variables are injected into the script.
          timeout: validatedTimeout,
        ),
      );

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleJsExecutor] Execution successful: ${result.runtimeType}',
        );
      }

      return result;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug('[RuleJsExecutor] Execution failed: $e');
      }
      rethrow;
    }
  }

  /// Evaluate a JavaScript expression with context
  ///
  /// Similar to execute() but optimized for simple expressions that return a value.
  /// This method is suitable for:
  /// - Variable transformations
  /// - URL construction
  /// - Simple calculations
  ///
  /// [expression] - The JavaScript expression to evaluate
  /// [context] - Rule execution context
  /// [timeout] - Optional timeout (defaults to 10 seconds)
  ///
  /// Returns the evaluated result
  Future<dynamic> evaluate(
    String expression,
    RuleContext context, {
    Duration? timeout,
  }) async {
    // For simple expressions, we wrap them in a return statement
    final wrappedExpression = expression.trim().startsWith('return ')
        ? expression
        : '(function() { return $expression; })()';

    return execute(wrappedExpression, context, timeout: timeout);
  }

  /// Clean rule by removing tags and prefixes
  String _cleanRule(String rule) {
    var cleaned = rule.trim();

    // Remove <js> and </js> tags
    if (cleaned.startsWith('<js>') && cleaned.endsWith('</js>')) {
      cleaned = cleaned.substring(4, cleaned.length - 5).trim();
    }

    // Remove @js: prefix
    if (cleaned.startsWith('@js:')) {
      cleaned = cleaned.substring(4).trim();
    }

    // Remove {{...}} wrappers (Legado template syntax)
    if (cleaned.startsWith('{{') && cleaned.endsWith('}}')) {
      cleaned = cleaned.substring(2, cleaned.length - 2).trim();
    }

    return cleaned;
  }

  /// Build complete script with context variable injection and jsLib
  ///
  /// 对齐 Android Legado 行为：
  /// - 注入 source 对象及其方法（getVariable/setVariable 等）
  /// - 注入 jsLib（BookSource 或 RssSource）
  /// - 注入上下文变量（baseUrl, result, page 等）
  Future<String> _buildScript(String code, RuleContext context) async {
    final buffer = StringBuffer();

    // 获取源 URL 用于变量存储键
    final sourceUrl =
        context.source?.bookSourceUrl ?? context.rssSource?.sourceUrl ?? '';

    // 预加载变量值（异步转同步：在 JS 执行前加载）
    String? variableValue;
    if (sourceUrl.isNotEmpty) {
      variableValue = await RssTemplateEngine.instance.getVariableAsync(
        sourceUrl,
      );
    }

    // 注入 jsLib（BookSource）
    if (context.source != null &&
        context.source!.jsLib != null &&
        context.source!.jsLib!.isNotEmpty) {
      try {
        final jsLib = await _jsLibCache.load(context.source!.jsLib!);
        if (jsLib.isNotEmpty) {
          buffer.writeln('// ===== BookSource jsLib =====');
          buffer.writeln(jsLib);
          buffer.writeln('// ===== end jsLib =====');
          buffer.writeln();
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RuleJsExecutor] Failed to load BookSource jsLib: $e',
          );
        }
      }
    }

    // 注入 jsLib（RssSource）
    if (context.rssSource != null &&
        context.rssSource!.jsLib != null &&
        context.rssSource!.jsLib!.isNotEmpty) {
      try {
        final jsLib = await _jsLibCache.load(context.rssSource!.jsLib!);
        if (jsLib.isNotEmpty) {
          buffer.writeln('// ===== RssSource jsLib =====');
          buffer.writeln(jsLib);
          buffer.writeln('// ===== end jsLib =====');
          buffer.writeln();
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RuleJsExecutor] Failed to load RssSource jsLib: $e',
          );
        }
      }
    }

    // 注入上下文变量
    final variables = context.toJsVariables();
    for (var entry in variables.entries) {
      final key = entry.key;
      final value = entry.value;

      // Serialize value to JSON for JS; binary `result` is reconstructed as a
      // typed array to match Legado's ByteArray imageDecode contract.
      final jsonValue = jsonEncode(value);
      final jsValue = key == 'result' && context.resultBytes != null
          ? 'new Uint8Array($jsonValue)'
          : jsonValue;
      buffer.writeln('var $key = $jsValue;');
    }

    // 为 source 对象注入方法（对齐 Android BaseSource）
    // 注意：这里的 source 是已经注入的 JSON 对象，需要扩展其方法
    if (sourceUrl.isNotEmpty) {
      final escapedVariable = jsonEncode(variableValue ?? '');
      buffer.writeln();
      buffer.writeln('// ===== source methods injection =====');
      buffer.writeln('if (typeof source !== "undefined" && source !== null) {');
      buffer.writeln('  source.__variableStore__ = $escapedVariable;');
      buffer.writeln('  source.getVariable = function() {');
      buffer.writeln('    return String(this.__variableStore__ || "");');
      buffer.writeln('  };');
      buffer.writeln('  source.setVariable = function(value) {');
      buffer.writeln('    if (typeof value === "object") {');
      buffer.writeln('      value = JSON.stringify(value);');
      buffer.writeln('    }');
      buffer.writeln('    this.__variableStore__ = String(value || "");');
      buffer.writeln('    return this.__variableStore__;');
      buffer.writeln('  };');
      buffer.writeln('  source.getLoginHeader = function() { return ""; };');
      buffer.writeln(
        '  source.getLoginHeaderMap = function() { return null; };',
      );
      buffer.writeln('  source.putLoginHeader = function(h) { return ""; };');
      buffer.writeln('  source.removeLoginHeader = function() { return ""; };');
      buffer.writeln('  source.getLoginInfo = function() { return ""; };');
      buffer.writeln('  source.putLoginInfo = function(i) { return ""; };');
      buffer.writeln('}');
      buffer.writeln('// ===== end source methods =====');
      buffer.writeln();
    }

    // 初始化 java.getString/getStringList/getElement 依赖的全局变量
    // 优先使用 result（HTML响应），其次使用 src
    final analyzeContent =
        context.resultBytes?.toList() ?? context.result ?? context.src ?? '';
    final analyzeBaseUrl = context.baseUrl ?? '';
    buffer.writeln();
    buffer.writeln('// ===== analyze context variables =====');
    buffer.writeln('var __analyzeContent__ = ${jsonEncode(analyzeContent)};');
    buffer.writeln('var __analyzeBaseUrl__ = ${jsonEncode(analyzeBaseUrl)};');
    buffer.writeln('// ===== end analyze context =====');
    buffer.writeln();

    // Add the user code
    buffer.writeln(code);

    return buffer.toString();
  }

  /// Get performance statistics from the underlying engine
  Map<String, dynamic> getStatistics() {
    return _engine.getStatistics();
  }

  /// Clear all caches
  void clearCache() {
    _engine.clearCache();
  }

  /// Warm up cache with frequently used scripts
  ///
  /// This can be called at app startup with common rule patterns
  /// to improve first-use performance
  Future<void> warmUpCache(List<String> scripts) async {
    await _engine.warmUpCache(scripts);
  }

  /// Get security configuration
  JsSecurityConfig get securityConfig => _securityConfig;

  /// Update security configuration
  ///
  /// This creates a new configuration based on the existing one
  void updateSecurityConfig(
    JsSecurityConfig Function(JsSecurityConfig) update,
  ) {
    _securityConfig = update(_securityConfig);
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[RuleJsExecutor] Security config updated: $_securityConfig',
      );
    }
  }

  /// Dispose the executor and clean up resources
  void dispose() {
    if (_disposed) return;

    _disposed = true;
    _engine.dispose();
    _instance = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[RuleJsExecutor] Disposed');
    }
  }
}

/// Exception thrown when JavaScript code fails security validation
class SecurityException implements Exception {
  final String message;

  SecurityException(this.message);

  @override
  String toString() => 'SecurityException: $message';
}
