import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/models/explore_result.dart';
import 'package:legado_ios/apis/source/book_source_rule_engine.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/utils/debug_logger.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:legado_ios/services/cookie/cookie_warmup_service.dart';
import 'package:legado_ios/services/book_source_fetch_service.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/js_lib_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/utils/anti_bot_login_helper.dart';

/// 书源发现服务类
/// 负责处理书源的发现功能,包括规则解析、发现请求执行和结果解析
///
/// [PHASE 3 ENHANCED] 增强的发现功能，包含详细日志和错误处理
class BookSourceExploreService {
  static const String _exploreKindsPrefsKeyPrefix = 'explore_kinds_';

  final BookSourceRuleEngine _ruleEngine;
  final BookSourceFetchService _fetchService;

  /// ExploreKinds 缓存，避免重复解析
  final Map<String, List<ExploreKind>> _exploreKindsCache = {};
  final Map<String, DateTime> _expiresAt = {};
  final Map<String, ({Object token, Future<List<ExploreKind>> result})> _inFlight =
      {};
  static const _cacheLifetime = Duration(hours: 24);
  // JS 引擎的 HTTP 捕获和回放缓存由各书源共享，不能交错执行。
  static Future<void> _jsTail = Future.value();

  DateTime? exploreKindsExpiry(String key) => _expiresAt[key];

  /// 持久化缓存（对齐 Android：缓存 exploreUrl 的 JS 执行结果）
  SharedPreferences? _prefs;

  BookSourceExploreService({
    BookSourceRuleEngine? ruleEngine,
    BookSourceFetchService? fetchService,
  }) : _ruleEngine = ruleEngine ?? BookSourceRuleEngine.instance,
       _fetchService = fetchService ?? BookSourceFetchService.instance;

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  /// 书源编辑后即使 exploreUrl 相同，也不复用旧脚本上下文的结果。
  String buildExploreKindsKey(BookSource source) {
    final input =
        '${source.bookSourceUrl}\n${source.lastUpdateTime}\n${source.exploreUrl ?? ''}';
    final digest = md5.convert(utf8.encode(input));
    return digest.toString();
  }

  /// 获取书源的发现规则列表（同步版本，不支持 JS）
  ///
  /// [source] 书源对象
  ///
  /// 返回发现规则列表,如果书源没有发现功能则返回空列表
  /// 注意：如果 exploreUrl 包含 JS 脚本，此方法返回空列表
  /// 请使用 getExploreKindsAsync 获取完整的规则列表
  List<ExploreKind> getExploreKinds(BookSource source) {
    developer.log(
      '[EXPLORE] Getting explore kinds for: ${source.bookSourceName}',
      name: 'BookSourceExploreService',
    );

    // Android 实现以是否配置 exploreUrl 为准，不额外要求 enabledExplore
    // 许多第三方书源未维护该标志，导致功能被错误屏蔽

    if (source.exploreUrl == null || source.exploreUrl!.isEmpty) {
      developer.log(
        '[EXPLORE] No explore URL for: ${source.bookSourceName}',
        name: 'BookSourceExploreService',
      );
      return [];
    }

    // 检查缓存
    final cacheKey = _getExploreKindsCacheKey(source);
    final cached = _cachedKinds(cacheKey);
    if (cached != null) return cached;

    final rules = ExploreKind.parseFromExploreUrl(source.exploreUrl);
    developer.log(
      '[EXPLORE] Found ${rules.length} explore rules for: ${source.bookSourceName}',
      name: 'BookSourceExploreService',
    );

    // 缓存结果（非 JS 规则）
    if (!ExploreKind.requiresJsExecution(source.exploreUrl)) {
      _exploreKindsCache[cacheKey] = rules;
    }

    return rules;
  }

  /// 获取书源的发现规则列表（异步版本，支持 JS 动态生成）
  ///
  /// [source] 书源对象
  ///
  /// 返回发现规则列表，支持 JS 脚本动态生成
  Future<List<ExploreKind>> getExploreKindsAsync(BookSource source) async {
    if (!requiresJsExecution(source)) return getExploreKinds(source);
    final key = buildExploreKindsKey(source);
    final cached = _cachedKinds(key);
    if (cached != null) return cached;
    final existing = _inFlight[key];
    if (existing != null) return existing.result;

    final token = Object();
    final result = _loadDynamicKinds(source, key, token);
    _inFlight[key] = (token: token, result: result);
    try {
      return await result;
    } finally {
      if (_inFlight[key]?.token == token) _inFlight.remove(key);
    }
  }

  List<ExploreKind>? _cachedKinds(String key) {
    final expires = _expiresAt[key];
    if (expires != null && !expires.isAfter(DateTime.now())) {
      _expiresAt.remove(key);
      _exploreKindsCache.remove(key);
    }
    return _exploreKindsCache[key];
  }

  Future<List<ExploreKind>> _loadDynamicKinds(
    BookSource source,
    String key,
    Object token,
  ) async {
    final cached = await _loadExploreKindsRuleStrCache(source);
    if (cached != null) {
      final rules = ExploreKind.parseFromExploreUrl(cached.text);
      if (_inFlight[key]?.token == token) {
        _expiresAt[key] = cached.expires;
        _exploreKindsCache[key] = rules;
      }
      return rules;
    }

    late String text;
    final result = _jsTail.then(
      (_) => ExploreKind.parseFromExploreUrlAsync(
        source.exploreUrl,
        jsEvaluator: (code) async {
          text = (await _executeExploreUrlJs(source, code)).trim();
          return text;
        },
      ),
    );
    _jsTail = result.then<void>((_) {}, onError: (Object _) {});
    final rules = await result;
    if (_inFlight[key]?.token == token) {
      final expires = DateTime.now().add(_cacheLifetime);
      _expiresAt[key] = expires;
      _exploreKindsCache[key] = rules;
      await _saveExploreKindsRuleStrCache(source, text, expires);
    }
    return rules;
  }

  /// 生成缓存键
  String _getExploreKindsCacheKey(BookSource source) {
    // 使用稳定的 md5 键，避免 hashCode 不稳定导致缓存失效
    return buildExploreKindsKey(source);
  }

  /// 清除指定书源的 exploreKinds 缓存
  Future<void> clearExploreKindsCache(BookSource source) async {
    final cacheKey = _getExploreKindsCacheKey(source);
    _inFlight.remove(cacheKey);
    _expiresAt.remove(cacheKey);
    _exploreKindsCache.remove(cacheKey);
    await _clearExploreKindsRuleStrCache(source);
    developer.log(
      '[EXPLORE] Cleared explore kinds cache for: ${source.bookSourceName}',
      name: 'BookSourceExploreService',
    );
  }

  /// 清除所有 exploreKinds 缓存
  Future<void> clearAllExploreKindsCache() async {
    _inFlight.clear();
    _expiresAt.clear();
    _exploreKindsCache.clear();
    await _clearAllExploreKindsRuleStrCache();
    developer.log(
      '[EXPLORE] Cleared all explore kinds cache',
      name: 'BookSourceExploreService',
    );
  }

  /// 仅从持久化缓存加载发现规则（不会执行 JS）
  ///
  /// 返回 null 表示没有缓存。
  Future<List<ExploreKind>?> getExploreKindsFromCacheOnly(
    BookSource source,
  ) async {
    if (!ExploreKind.requiresJsExecution(source.exploreUrl)) {
      return null;
    }

    final cached = await _loadExploreKindsRuleStrCache(source);
    return cached == null ? null : ExploreKind.parseFromExploreUrl(cached.text);
  }

  String _buildExploreKindsPrefsKey(BookSource source) {
    return '$_exploreKindsPrefsKeyPrefix${buildExploreKindsKey(source)}';
  }

  Future<({String text, DateTime expires})?> _loadExploreKindsRuleStrCache(
    BookSource source,
  ) async {
    try {
      final prefs = await _getPrefs();
      final key = _buildExploreKindsPrefsKey(source);
      final value = prefs.getString(key);
      if (value == null) return null;
      final separator = value.indexOf('\n');
      final timestamp = separator < 0
          ? null
          : int.tryParse(value.substring(0, separator));
      if (timestamp == null ||
          timestamp <= DateTime.now().millisecondsSinceEpoch) {
        await prefs.remove(key);
        return null;
      }
      return (
        text: value.substring(separator + 1),
        expires: DateTime.fromMillisecondsSinceEpoch(timestamp),
      );
    } catch (e) {
      developer.log(
        '[EXPLORE] Load explore kinds cache failed: $e',
        name: 'BookSourceExploreService',
      );
      return null;
    }
  }

  Future<void> _saveExploreKindsRuleStrCache(
    BookSource source,
    String ruleStr,
    DateTime expires,
  ) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setString(
        _buildExploreKindsPrefsKey(source),
        '${expires.millisecondsSinceEpoch}\n$ruleStr',
      );
    } catch (e) {
      developer.log(
        '[EXPLORE] Save explore kinds cache failed: $e',
        name: 'BookSourceExploreService',
      );
    }
  }

  Future<void> _clearExploreKindsRuleStrCache(BookSource source) async {
    try {
      final prefs = await _getPrefs();
      await prefs.remove(_buildExploreKindsPrefsKey(source));
    } catch (e) {
      developer.log(
        '[EXPLORE] Clear explore kinds cache failed: $e',
        name: 'BookSourceExploreService',
      );
    }
  }

  Future<void> _clearAllExploreKindsRuleStrCache() async {
    try {
      final prefs = await _getPrefs();
      final keys = prefs
          .getKeys()
          .where((k) => k.startsWith(_exploreKindsPrefsKeyPrefix))
          .toList();
      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (e) {
      developer.log(
        '[EXPLORE] Clear all explore kinds cache failed: $e',
        name: 'BookSourceExploreService',
      );
    }
  }

  /// 执行 exploreUrl 中的 JS 脚本
  ///
  /// 支持“缺失请求迭代回放”模式：
  /// - JS 执行遇到 `java.ajax` 缓存未命中时，先记录请求并返回空串占位（避免返回 Promise）
  /// - Dart 侧预取并缓存响应后重试执行，直到脚本能完整运行或达到最大迭代次数
  Future<String> _executeExploreUrlJs(BookSource source, String jsCode) async {
    final startTime = DateTime.now();
    final requestId = DateTime.now().millisecondsSinceEpoch
        .toString()
        .substring(8);

    // 一些第三方书源（尤其是 Android 生态）会写出非标准箭头函数参数形式，例如：
    //   arr.map([a,b]=>a+b)
    // 这在 JavaScriptCore/QuickJS 中会报：
    //   Unexpected token '=>'. Expected ')' to end an argument list.
    // 这里做一次轻量级预处理，将其修正为标准写法：
    //   arr.map(([a,b])=>a+b)
    final originalJsCode = jsCode;
    jsCode = _preprocessExploreUrlJsCode(jsCode);

    // 无感知 Cookie 预热：
    // - 典型场景：番茄/起点等书源会在 exploreUrl 中直接使用 cookie.getKey("domain","key")
    // - 若本地尚无 Cookie，会导致脚本报错或频繁提示用户去“获取 Cookie”
    // - 这里使用 Headless WebView 轻量访问一次域名，自动下发并同步 Cookie（若平台可用）
    try {
      await CookieWarmupService.instance.warmupFromText(
        jsCode,
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {
      // 预热失败不影响主流程：脚本可自行处理缺失 Cookie，或后续触发登录异常
    }

    developer.log(
      '[EXPLORE_JS][$requestId] ========== JS 执行开始 ==========',
      name: 'BookSourceExploreService',
    );
    developer.log(
      '[EXPLORE_JS][$requestId] 书源: ${source.bookSourceName}',
      name: 'BookSourceExploreService',
    );
    developer.log(
      '[EXPLORE_JS][$requestId] JS代码长度: ${jsCode.length}字符',
      name: 'BookSourceExploreService',
    );
    if (originalJsCode != jsCode) {
      developer.log(
        '[EXPLORE_JS][$requestId] ⚠️ JS代码已预处理（兼容非标准语法），长度: ${originalJsCode.length} -> ${jsCode.length}',
        name: 'BookSourceExploreService',
      );
    }
    developer.log(
      '[EXPLORE_JS][$requestId] JS代码预览: ${jsCode.length > 100 ? '${jsCode.substring(0, 100)}...' : jsCode}',
      name: 'BookSourceExploreService',
    );

    final jsEngine = JsEngine.instance;
    await jsEngine.initialize();
    developer.log(
      '[EXPLORE_JS][$requestId] JS引擎初始化完成',
      name: 'BookSourceExploreService',
    );

    try {
      // 注入 jsLib（如果书源有定义）
      // jsLib 包含书源定义的全局函数，如 getArguments、decrypt 等
      if (source.jsLib != null && source.jsLib!.isNotEmpty) {
        try {
          final jsLib = await JsLibCache.instance.load(source.jsLib!);
          if (jsLib.isNotEmpty) {
            developer.log(
              '[EXPLORE_JS][$requestId] 注入 jsLib: ${jsLib.length} 字符',
              name: 'BookSourceExploreService',
            );
            await jsEngine.evaluateWithContext(jsLib, globalScope: true);
            developer.log(
              '[EXPLORE_JS][$requestId] jsLib 注入成功',
              name: 'BookSourceExploreService',
            );
          }
        } catch (e) {
          developer.log(
            '[EXPLORE_JS][$requestId] ⚠️ jsLib 加载/注入失败: $e',
            name: 'BookSourceExploreService',
          );
          // 继续执行，不中断
        }
      }

      // 构建 JS 上下文变量
      final sourceJson = source.toRuleJson();
      // 常见兼容字段：部分第三方书源习惯使用 source.key/sourceUrl/sourceComment
      sourceJson['key'] = source.bookSourceUrl;
      sourceJson['sourceUrl'] = source.bookSourceUrl;
      sourceJson['sourceComment'] = source.bookSourceComment ?? '';

      final context = <String, dynamic>{
        'baseUrl': source.bookSourceUrl,
        'source': sourceJson,
      };

      // 迭代回放：执行脚本 → 捕获缺失请求 → 预取并缓存 → 重试
      //
      // 背景：
      // - 许多第三方书源会写 `JSON.parse(java.ajax(url))` 这种同步写法；
      // - flutter_js 的 sendMessage 若返回 Future，会在 JS 侧变成 Promise，
      //   进而触发 `JSON Parse error: Unexpected identifier "object"` 等错误；
      // - 因此这里采用“缺失请求捕获模式”：cache miss 时不返回 Promise，而是记录请求并返回空串，
      //   由 Dart 侧发起网络请求并缓存后重试，直到脚本能够完整执行。
      final httpClient = HttpClient();
      const maxIterations = 8;

      for (int iteration = 1; iteration <= maxIterations; iteration++) {
        developer.log(
          '[EXPLORE_JS][$requestId] ➡️ 迭代执行: 第 $iteration/$maxIterations 次',
          name: 'BookSourceExploreService',
        );

        jsEngine.startHttpMissingCaptureMode();

        dynamic evalResult;
        Object? evalError;
        StackTrace? evalStackTrace;
        try {
          evalResult = await jsEngine.evaluateWithContext(
            jsCode,
            context: context,
            isolate: true,
          );
        } catch (e, st) {
          evalError = e;
          evalStackTrace = st;
        }

        final missingRequests = jsEngine.stopHttpMissingCaptureMode();
        if (missingRequests.isNotEmpty) {
          developer.log(
            '[EXPLORE_JS][$requestId] 📋 捕获到 ${missingRequests.length} 个缺失 HTTP 请求，开始预取并缓存',
            name: 'BookSourceExploreService',
          );

          // 去重：同一轮执行中可能重复请求相同 URL
          final unique = <String, Map<String, dynamic>>{};
          for (final req in missingRequests) {
            final url = req['url']?.toString() ?? '';
            if (url.isEmpty) continue;
            unique.putIfAbsent(url, () => req);
          }

          int successCount = 0;
          int index = 0;
          for (final entry in unique.entries) {
            index++;
            final url = entry.key;
            final request = entry.value;
            final optionsRaw = request['options'];
            final options = optionsRaw is Map
                ? Map<String, dynamic>.from(optionsRaw)
                : null;

            final method =
                (options?['method']?.toString().toUpperCase() ?? 'GET').trim();

            final mergedHeaders = <String, dynamic>{}
              ..addAll(_parseHeaders(source.header));
            final extraHeadersRaw = options?['headers'];
            if (extraHeadersRaw is Map) {
              for (final headerEntry in extraHeadersRaw.entries) {
                mergedHeaders[headerEntry.key.toString()] = headerEntry.value;
              }
            }

            final body = options?['body'];

            try {
              developer.log(
                '[EXPLORE_JS][$requestId]   🔄 预取 $index/${unique.length}: ${url.length > 80 ? '${url.substring(0, 80)}...' : url}',
                name: 'BookSourceExploreService',
              );
              final reqStartTime = DateTime.now();

              final response = await httpClient.request(
                url: url,
                method: method.isEmpty ? 'GET' : method,
                headers: mergedHeaders,
                data: body,
              );

              final responseBody = response.data?.toString() ?? '';
              jsEngine.cacheHttpResponse(url, responseBody);

              final reqElapsedMs = DateTime.now()
                  .difference(reqStartTime)
                  .inMilliseconds;
              developer.log(
                '[EXPLORE_JS][$requestId]   ✅ 预取成功 (${reqElapsedMs}ms, ${responseBody.length}字节)',
                name: 'BookSourceExploreService',
              );
              successCount++;
            } catch (e) {
              developer.log(
                '[EXPLORE_JS][$requestId]   ❌ 预取失败: $e',
                name: 'BookSourceExploreService',
              );
              rethrow;
            }
          }

          developer.log(
            '[EXPLORE_JS][$requestId] 预取完成: 成功 $successCount',
            name: 'BookSourceExploreService',
          );

          // 继续下一轮迭代重试执行脚本
          continue;
        }

        // 本轮未出现 cache miss：要么脚本成功执行，要么是脚本本身错误
        if (evalError == null) {
          final totalElapsedMs = DateTime.now()
              .difference(startTime)
              .inMilliseconds;
          final resultStr = _normalizeJsResultToString(evalResult);

          developer.log(
            '[EXPLORE_JS][$requestId] ✅ JS 执行完成 (总耗时: ${totalElapsedMs}ms)',
            name: 'BookSourceExploreService',
          );
          developer.log(
            '[EXPLORE_JS][$requestId] 结果长度: ${resultStr.length}字符',
            name: 'BookSourceExploreService',
          );
          if (resultStr.isNotEmpty) {
            developer.log(
              '[EXPLORE_JS][$requestId] 结果预览: ${resultStr.length > 200 ? '${resultStr.substring(0, 200)}...' : resultStr}',
              name: 'BookSourceExploreService',
            );
          }

          return resultStr;
        }

        Error.throwWithStackTrace(
          evalError,
          evalStackTrace ?? StackTrace.current,
        );
      }

      throw StateError('[ExploreUrl][JS] 达到最大迭代次数仍未能完成执行（可能存在循环依赖或请求持续失败）');
    } finally {
      jsEngine.clearCache();
    }
  }

  /// 将 JS 执行结果转换为可被 ExploreKind 解析的字符串
  ///
  /// 说明：
  /// - JsEngine 会把形如 `[...]` / `{...}` 的返回值自动 jsonDecode 成 Dart 对象
  /// - ExploreKind.parseFromExploreUrlAsync 期望拿到字符串（旧格式或 JSON 字符串）
  String _normalizeJsResultToString(dynamic result) {
    if (result == null) return '';
    if (result is String) return result;

    try {
      return jsonEncode(result);
    } catch (_) {
      return result.toString();
    }
  }

  /// 预处理 exploreUrl 的 JS 代码，修复部分第三方书源的非标准写法
  ///
  /// 目前主要处理：箭头函数的解构参数缺少括号
  /// - 错误：`.map([a,b]=>...)`
  /// - 正确：`.map(([a,b])=>...)`
  ///
  /// 说明：该修复是启发式的，尽量做到“最小改动”，只针对常见高频模式。
  String _preprocessExploreUrlJsCode(String jsCode) {
    var processed = jsCode;

    // 修复数组解构参数缺少括号：.map([a,b]=>...) / .forEach([a,b]=>...) 等
    final arrayDestructuringArrow = RegExp(
      r'(\.\s*(?:map|forEach|filter|reduce|some|every)\s*\(\s*)\[([^\]]+)\](\s*=>)',
      multiLine: true,
    );
    processed = processed.replaceAllMapped(arrayDestructuringArrow, (m) {
      final prefix = m.group(1) ?? '';
      final inner = m.group(2) ?? '';
      final arrow = m.group(3) ?? '=>';
      return '$prefix([$inner])$arrow';
    });

    // 修复对象解构参数缺少括号：.map({a,b}=>...)（较少见，但保持对称）
    final objectDestructuringArrow = RegExp(
      r'(\.\s*(?:map|forEach|filter|reduce|some|every)\s*\(\s*)\{([^}]+)\}(\s*=>)',
      multiLine: true,
    );
    processed = processed.replaceAllMapped(objectDestructuringArrow, (m) {
      final prefix = m.group(1) ?? '';
      final inner = m.group(2) ?? '';
      final arrow = m.group(3) ?? '=>';
      return '$prefix({$inner})$arrow';
    });

    return processed;
  }

  /// 解析 header 字符串为 Map
  Map<String, String> _parseHeaders(String? headerStr) {
    if (headerStr == null || headerStr.isEmpty) {
      return {};
    }

    try {
      // 尝试解析 JSON 格式
      final decoded = Map<String, dynamic>.from(
        headerStr.startsWith('{')
            ? (LenientJsonDecoder.decode(headerStr) as Map? ?? {})
            : {},
      );
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (e) {
      return {};
    }
  }

  /// 执行发现规则（增强版，包含详细日志和重试机制）
  ///
  /// [source] 书源对象
  /// [rule] 发现规则
  /// [page] 页码(默认1)
  /// [timeout] 超时时间(默认30秒)
  /// [retryCount] 重试次数(默认1次)
  ///
  /// 返回发现结果
  Future<ExploreResult> explore(
    BookSource source,
    ExploreKind rule, {
    int page = 1,
    Duration timeout = const Duration(seconds: 5),
    int retryCount = 1,
    CancelToken? cancelToken,
  }) async {
    final startTime = DateTime.now();

    developer.log(
      '[EXPLORE] === Explore Started ===',
      name: 'BookSourceExploreService',
    );
    developer.log(
      '[EXPLORE] Source: ${source.bookSourceName}',
      name: 'BookSourceExploreService',
    );
    developer.log(
      '[EXPLORE] Rule: ${rule.title}',
      name: 'BookSourceExploreService',
    );
    developer.log('[EXPLORE] Page: $page', name: 'BookSourceExploreService');
    developer.log(
      '[EXPLORE] Timeout: ${timeout.inSeconds}s',
      name: 'BookSourceExploreService',
    );

    // 实现重试逻辑
    for (int attempt = 0; attempt <= retryCount; attempt++) {
      if (attempt > 0) {
        developer.log(
          '[EXPLORE] Retry attempt $attempt/$retryCount',
          name: 'BookSourceExploreService',
        );
      }

      try {
        final result = await _exploreInternal(
          source,
          rule,
          page: page,
          timeout: timeout,
          cancelToken: cancelToken,
        );

        final duration = DateTime.now().difference(startTime);
        developer.log(
          '[EXPLORE] === Explore Completed ===',
          name: 'BookSourceExploreService',
        );
        developer.log(
          '[EXPLORE] Duration: ${duration.inMilliseconds}ms',
          name: 'BookSourceExploreService',
        );
        developer.log(
          '[EXPLORE] Success: ${result.isSuccess}',
          name: 'BookSourceExploreService',
        );
        developer.log(
          '[EXPLORE] Books found: ${result.books.length}',
          name: 'BookSourceExploreService',
        );

        if (result.isSuccess || attempt >= retryCount) {
          return result;
        }

        // 失败且还有重试机会，等待一段时间再重试
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      } on NeedsLoginException catch (e) {
        // 需要登录的异常不进行重试，直接向上传播
        developer.log(
          '[EXPLORE] Login required: ${e.message}',
          name: 'BookSourceExploreService',
        );
        developer.log(
          '[EXPLORE] Domain: ${e.domain}, Cookie Key: ${e.cookieKey}',
          name: 'BookSourceExploreService',
        );
        rethrow; // 让 UI 层处理登录流程
      } catch (e, stackTrace) {
        developer.log(
          '[EXPLORE] Attempt ${attempt + 1} failed: $e',
          name: 'BookSourceExploreService',
          error: e,
          stackTrace: stackTrace,
        );

        if (attempt >= retryCount) {
          final duration = DateTime.now().difference(startTime);
          developer.log(
            '[EXPLORE] === Explore Failed (All retries exhausted) ===',
            name: 'BookSourceExploreService',
          );
          developer.log(
            '[EXPLORE] Duration: ${duration.inMilliseconds}ms',
            name: 'BookSourceExploreService',
          );

          return ExploreResult.error(error: '发现失败: $e', currentPage: page);
        }

        // 等待后重试
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }

    // 不应该到达这里
    return ExploreResult.error(error: '未知错误', currentPage: page);
  }

  /// 内部发现实现
  Future<ExploreResult> _exploreInternal(
    BookSource source,
    ExploreKind rule, {
    required int page,
    required Duration timeout,
    CancelToken? cancelToken,
  }) async {
    final sourceUrl = source.bookSourceUrl;

    // 设置调试源并重置计时器
    DebugLogger.setDebugSource(sourceUrl);

    // 创建请求上下文，实现变量隔离
    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: timeout,
      bookSourceUrl: sourceUrl,
      requestType: 'explore',
    );

    developer.log(
      '[EXPLORE] 创建请求上下文: traceId=${requestContext.traceId}',
      name: 'BookSourceExploreService',
    );

    // 不再调用 _fetchService.clearVariables()，使用请求上下文隔离变量

    // 记录发现请求开始
    DebugLogger.logStart('发现页面解析', sourceUrl: sourceUrl);
    DebugLogger.logDetail('书源', source.bookSourceName, sourceUrl: sourceUrl);
    DebugLogger.logDetail('规则', rule.title, sourceUrl: sourceUrl);
    DebugLogger.logInput('页码: $page', sourceUrl: sourceUrl);

    // 构建并记录 URL
    final finalUrl = rule.buildPageUrl(page);
    DebugLogger.logDetail('请求URL', finalUrl, sourceUrl: sourceUrl);

    // 提取并检测 User-Agent
    final userAgent = _extractUserAgent(source.header);
    DebugLogger.logDetail('User-Agent', userAgent, sourceUrl: sourceUrl);

    // 检测移动端 User-Agent 并发出警告
    if (UserAgentRotator.isMobileUserAgent(userAgent)) {
      DebugLogger.logWarning(
        '检测到移动端 User-Agent,可能导致重定向到移动站点',
        sourceUrl: sourceUrl,
      );
      DebugLogger.logStatus('建议使用桌面版 User-Agent 或检查书源配置', sourceUrl: sourceUrl);
    }

    // 使用统一抓取服务（带反爬能力）
    DebugLogger.logStatus('开始网络请求', sourceUrl: sourceUrl);
    final networkResponse = await _fetchService.fetchPageWithAntiBot(
      source: source,
      originalUrl: rule.url,
      baseUrl: source.bookSourceUrl,
      variables: {'page': page},
      isExplore: true,
      enableCookieJar: source.enabledCookieJar,
      timeout: timeout,
      cancelToken: cancelToken,
      requestContext: requestContext,
    );

    // 检查响应状态
    if (!networkResponse.isSuccess) {
      final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
        source: source,
        operation: '发现失败',
        antiBotError: networkResponse.antiBotError,
        fallbackError: networkResponse.error,
        requestUrl: finalUrl,
        responseUrl: networkResponse.url,
      );
      if (needsLogin != null) {
        throw needsLogin;
      }

      // 根据响应特征区分错误类型
      final errorType = _determineErrorType(networkResponse);

      DebugLogger.logError(
        '发现请求失败: ${networkResponse.error}',
        sourceUrl: sourceUrl,
      );
      DebugLogger.logDetail('错误类型', errorType.toString(), sourceUrl: sourceUrl);
      DebugLogger.logEnd('发现页面解析', sourceUrl: sourceUrl);

      return ExploreResult.error(
        error: networkResponse.error ?? '请求失败',
        errorType: errorType,
        currentPage: page,
      );
    }

    // 记录响应信息
    final bodySize = networkResponse.body?.length ?? 0;
    final statusCode = networkResponse.statusCode;
    DebugLogger.logDetail('状态码', '$statusCode', sourceUrl: sourceUrl);
    DebugLogger.logDetail('响应大小', '$bodySize 字符', sourceUrl: sourceUrl);
    DebugLogger.logDetail('实际URL', networkResponse.url, sourceUrl: sourceUrl);

    // 检测空响应
    if (bodySize == 0) {
      DebugLogger.logWarning('响应内容为空', sourceUrl: sourceUrl);
    }

    // 解析响应内容
    DebugLogger.logStatus('开始解析响应内容', sourceUrl: sourceUrl);

    final parseStartTime = DateTime.now();
    final books = await _parseExploreResult(
      source,
      networkResponse.body ?? '',
      rule,
      networkResponse.url,
    );

    final parseDuration = DateTime.now().difference(parseStartTime);
    DebugLogger.logStatus(
      '解析完成,耗时 ${parseDuration.inMilliseconds}ms',
      sourceUrl: sourceUrl,
    );

    // 记录解析结果
    if (books.isEmpty) {
      DebugLogger.logWarning('未解析到任何书籍', sourceUrl: sourceUrl);
      // 追加关键信息：响应预览与 JSON 摘要（避免“有响应但无内容”难定位）
      final body = networkResponse.body ?? '';
      if (body.isNotEmpty) {
        DebugLogger.logDetail(
          '空结果响应预览',
          _truncateForLog(
            body.replaceAll('\n', r'\n').replaceAll('\r', ''),
            300,
          ),
          sourceUrl: sourceUrl,
        );
        final summary = _summarizeJsonForLog(body);
        if (summary != null && summary.isNotEmpty) {
          DebugLogger.logDetail('空结果JSON摘要', summary, sourceUrl: sourceUrl);
        }
      }
    } else {
      DebugLogger.logResult('成功解析 ${books.length} 本书', sourceUrl: sourceUrl);
      // 记录前3本书的信息作为示例
      for (int i = 0; i < books.length && i < 3; i++) {
        DebugLogger.log(
          '  ${i + 1}. ${books[i].name} - ${books[i].author}',
          sourceUrl: sourceUrl,
        );
      }
    }

    // 判断是否有下一页
    final nextPageUrl = rule.supportsPagination
        ? rule.buildPageUrl(page + 1)
        : null;
    DebugLogger.logStatus(
      nextPageUrl != null ? '存在下一页' : '无下一页',
      sourceUrl: sourceUrl,
    );

    // 记录总耗时
    final totalTime = DebugLogger.getFormattedResponseTime();
    DebugLogger.logResult('总耗时: $totalTime', sourceUrl: sourceUrl);
    DebugLogger.logEnd('发现页面解析', sourceUrl: sourceUrl);

    return ExploreResult.success(
      books: books,
      nextPageUrl: nextPageUrl,
      currentPage: page,
    );
  }

  /// 从 header 字符串中提取 User-Agent
  ///
  /// 参考 legado Android HttpHelper.kt
  String _extractUserAgent(String? header) {
    if (header == null || header.isEmpty) {
      return UserAgentRotator.userAgent;
    }

    // 解析 header 字符串（格式: "key1: value1\nkey2: value2"）
    final lines = header.split('\n');
    for (final line in lines) {
      final parts = line.split(':');
      if (parts.length >= 2) {
        final key = parts[0].trim();
        if (key.toLowerCase() == 'user-agent') {
          return parts.sublist(1).join(':').trim();
        }
      }
    }

    return UserAgentRotator.userAgent;
  }

  /// 截断字符串用于日志输出，避免日志膨胀
  ///
  /// [str] 原始字符串
  /// [maxLen] 最大长度，默认 100
  String _truncateForLog(String str, [int maxLen = 100]) {
    if (str.length <= maxLen) return str;
    return '${str.substring(0, maxLen)}... (${str.length} chars)';
  }

  /// 将响应内容尝试解析为 JSON 摘要，便于定位“响应正常但无内容”的原因
  ///
  /// 返回示例：
  /// - `keys=[code,msg,data], code=401, msg=未登录, dataType=null`
  /// - `jsonArray length=0`
  String? _summarizeJsonForLog(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return null;

    try {
      final decoded = LenientJsonDecoder.decode(trimmed);

      if (decoded is List) {
        return 'jsonArray length=${decoded.length}';
      }

      if (decoded is Map) {
        final keys = decoded.keys.map((k) => k.toString()).take(12).join(', ');

        final code =
            decoded['code'] ??
            decoded['status'] ??
            decoded['statusCode'] ??
            decoded['error_code'] ??
            decoded['errcode'];
        final msg =
            decoded['msg'] ??
            decoded['message'] ??
            decoded['error'] ??
            decoded['error_msg'];
        final dataType = decoded['data']?.runtimeType.toString() ?? 'null';

        final msgStr = msg?.toString() ?? '';
        final msgPreview = msgStr.isEmpty
            ? ''
            : _truncateForLog(msgStr.replaceAll('\n', ' '), 80);

        return 'keys=[$keys], code=$code, msg=$msgPreview, dataType=$dataType';
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  /// 解析发现结果（增强版，包含详细日志）
  ///
  /// [source] 书源对象
  /// [html] HTML响应内容
  /// [rule] 发现规则
  /// [baseUrl] 基础URL
  ///
  /// 返回搜索书籍列表
  Future<List<SearchBook>> _parseExploreResult(
    BookSource source,
    String html,
    ExploreKind rule,
    String baseUrl,
  ) async {
    try {
      // 1. 验证HTML内容
      if (html.isEmpty) {
        developer.log(
          '[EXPLORE] HTML content is empty',
          name: 'BookSourceExploreService',
          level: 800, // Warning
        );
        return [];
      }

      // 2. 检查探索规则
      // [对齐 legado Android: BookList.kt:84-88]
      // 如果 ruleExplore 为空或 ruleExplore.bookList 为空，回退使用 ruleSearch

      // 使用局部变量简化空安全判断
      final exploreBookList = source.ruleExplore?.bookList?.trim();
      final searchBookList = source.ruleSearch?.bookList?.trim();
      final hasValidExploreRule =
          exploreBookList != null && exploreBookList.isNotEmpty;
      final hasValidSearchRule =
          searchBookList != null && searchBookList.isNotEmpty;

      Map<String, dynamic> ruleMap;
      bool usingSearchRuleFallback = false;

      if (!hasValidExploreRule) {
        // 尝试回退到 ruleSearch
        if (hasValidSearchRule) {
          developer.log(
            '[EXPLORE] ruleExplore.bookList is empty, falling back to ruleSearch',
            name: 'BookSourceExploreService',
          );
          ruleMap = source.ruleSearch!.toJson();
          usingSearchRuleFallback = true;
        } else {
          developer.log(
            '[EXPLORE] Both ruleExplore and ruleSearch are empty in source: ${source.bookSourceName}',
            name: 'BookSourceExploreService',
            level: 800, // Warning (dart:developer 800=warning)
          );
          return [];
        }
      } else {
        ruleMap = source.ruleExplore!.toJson();
      }

      // 3. 执行规则引擎

      final context = RuleExecutionContext(
        html: html,
        baseUrl: baseUrl,
        ruleType: usingSearchRuleFallback ? RuleType.search : RuleType.explore,
        source: source,
      );

      // 使用 Stopwatch 计时，与引擎内部风格一致
      final stopwatch = Stopwatch()..start();
      // [对齐 legado Android: BookList.kt:84-88]
      // 如果使用 ruleSearch 回退，则调用 executeSearchRule
      final result = usingSearchRuleFallback
          ? await _ruleEngine.executeSearchRule(ruleMap, context)
          : await _ruleEngine.executeExploreRule(ruleMap, context);
      stopwatch.stop();

      if (!result.success) {
        developer.log(
          '[EXPLORE] Rule execution failed: ${result.error}',
          name: 'BookSourceExploreService',
          level: 800, // Warning
        );
        return [];
      }

      // 4. 验证结果类型
      if (result.result is! List) {
        developer.log(
          '[EXPLORE] Rule result is not a list: ${result.result.runtimeType}',
          name: 'BookSourceExploreService',
          level: 800, // Warning
        );
        return [];
      }

      final booksList = result.result as List;
      developer.log(
        '[EXPLORE] Raw result count: ${booksList.length}',
        name: 'BookSourceExploreService',
      );

      // 5. 转换结果为 SearchBook 列表
      final books = <SearchBook>[];
      int validCount = 0;
      int invalidCount = 0;

      for (int i = 0; i < booksList.length; i++) {
        final bookData = booksList[i];

        if (bookData is! Map) {
          invalidCount++;
          developer.log(
            '[EXPLORE] Book $i is not a Map: ${bookData.runtimeType}',
            name: 'BookSourceExploreService',
            level: 900, // Debug
          );
          continue;
        }

        try {
          final book = SearchBook(
            name: bookData['name']?.toString() ?? '',
            author: bookData['author']?.toString() ?? '',
            bookUrl: bookData['bookUrl']?.toString() ?? '',
            coverUrl: bookData['coverUrl']?.toString(),
            intro: bookData['intro']?.toString(),
            kind: bookData['kind']?.toString(),
            latestChapterTitle: bookData['lastChapter']?.toString(),
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            type: source.bookSourceType,
          );

          if (book.name.isEmpty) {
            invalidCount++;
            developer.log(
              '[EXPLORE] Book $i has empty name',
              name: 'BookSourceExploreService',
              level: 900, // Debug
            );
            continue;
          }

          if (book.bookUrl.isEmpty) {
            invalidCount++;
            developer.log(
              '[EXPLORE] Book $i has empty bookUrl',
              name: 'BookSourceExploreService',
              level: 900, // Debug
            );
            continue;
          }

          books.add(book);
          validCount++;
        } catch (e) {
          invalidCount++;
          developer.log(
            '[EXPLORE] Error converting book $i: $e',
            name: 'BookSourceExploreService',
            error: e,
            level: 800, // Warning
          );
        }
      }

      developer.log(
        '[EXPLORE] Successfully parsed $validCount books ($invalidCount invalid)',
        name: 'BookSourceExploreService',
      );

      return books;
    } catch (e, stackTrace) {
      developer.log(
        '[EXPLORE] Error parsing explore result: $e',
        name: 'BookSourceExploreService',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// 获取下一页URL
  ///
  /// [source] 书源对象
  /// [rule] 发现规则
  /// [currentPage] 当前页码
  ///
  /// 返回下一页URL,如果没有下一页则返回null
  String? getNextPageUrl(BookSource source, ExploreKind rule, int currentPage) {
    if (!rule.supportsPagination) {
      return null;
    }

    return rule.buildPageUrl(currentPage + 1);
  }

  /// 批量加载发现结果(用于预加载)
  ///
  /// [source] 书源对象
  /// [rule] 发现规则
  /// [startPage] 起始页码
  /// [pageCount] 加载页数
  /// [timeout] 超时时间
  ///
  /// 返回合并后的发现结果
  Future<ExploreResult> exploreMultiplePages(
    BookSource source,
    ExploreKind rule, {
    int startPage = 1,
    int pageCount = 3,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    developer.log(
      '[EXPLORE] Exploring multiple pages: $startPage to ${startPage + pageCount - 1}',
      name: 'BookSourceExploreService',
    );

    try {
      final futures = <Future<ExploreResult>>[];

      for (int i = 0; i < pageCount; i++) {
        final page = startPage + i;
        futures.add(explore(source, rule, page: page, timeout: timeout));
      }

      final results = await Future.wait(futures);

      // 合并所有结果
      ExploreResult? mergedResult;
      for (final result in results) {
        if (mergedResult == null) {
          mergedResult = result;
        } else {
          mergedResult = mergedResult.merge(result);
        }
      }

      final finalResult = mergedResult ?? ExploreResult.empty();
      developer.log(
        '[EXPLORE] Multiple pages result: ${finalResult.books.length} books',
        name: 'BookSourceExploreService',
      );

      return finalResult;
    } catch (e, stackTrace) {
      developer.log(
        '[EXPLORE] Error exploring multiple pages: $e',
        name: 'BookSourceExploreService',
        error: e,
        stackTrace: stackTrace,
      );
      return ExploreResult.error(error: e.toString());
    }
  }

  /// 刷新发现结果(从第一页开始)
  ///
  /// [source] 书源对象
  /// [rule] 发现规则
  /// [timeout] 超时时间
  ///
  /// 返回发现结果
  Future<ExploreResult> refresh(
    BookSource source,
    ExploreKind rule, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    developer.log(
      '[EXPLORE] Refreshing: ${source.bookSourceName} - ${rule.title}',
      name: 'BookSourceExploreService',
    );
    return explore(source, rule, page: 1, timeout: timeout);
  }

  /// 判断书源是否支持发现功能
  ///
  /// [source] 书源对象
  ///
  /// 返回是否支持
  bool isExploreEnabled(BookSource source) {
    // 与 Android 保持一致：只要配置了 exploreUrl 即认为支持发现
    return source.exploreUrl != null && source.exploreUrl!.isNotEmpty;
  }

  /// 获取发现规则数量
  ///
  /// [source] 书源对象
  ///
  /// 返回规则数量
  /// 注意：对于 JS 动态生成的 exploreUrl，同步方法无法解析，返回 0
  /// 应使用 requiresJsExecution 判断是否需要异步加载
  int getExploreKindCount(BookSource source) {
    return getExploreKinds(source).length;
  }

  /// 检查 exploreUrl 是否需要 JS 执行（异步加载）
  ///
  /// 对于 `@js:` 或 `<js>` 开头的 exploreUrl，同步方法无法解析
  /// 调用方应使用 [getExploreKindsAsync] 异步获取规则列表
  bool requiresJsExecution(BookSource source) {
    return ExploreKind.requiresJsExecution(source.exploreUrl);
  }

  /// 测试发现功能是否可用
  ///
  /// [source] 书源对象
  /// [timeout] 超时时间
  ///
  /// 返回是否可用和响应时间(毫秒)
  Future<(bool, int)> testExplore(
    BookSource source, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    developer.log(
      '[EXPLORE] Testing explore: ${source.bookSourceName}',
      name: 'BookSourceExploreService',
    );

    if (!isExploreEnabled(source)) {
      developer.log(
        '[EXPLORE] Explore not enabled',
        name: 'BookSourceExploreService',
      );
      return (false, 0);
    }

    final rules = getExploreKinds(source);
    if (rules.isEmpty) {
      developer.log(
        '[EXPLORE] No explore rules found',
        name: 'BookSourceExploreService',
      );
      return (false, 0);
    }

    final startTime = DateTime.now();

    try {
      // 测试第一个规则
      final result = await explore(
        source,
        rules.first,
        page: 1,
        timeout: timeout,
      );

      final responseTime = DateTime.now().difference(startTime).inMilliseconds;

      developer.log(
        '[EXPLORE] Test result: ${result.isSuccess}, books: ${result.books.length}, time: ${responseTime}ms',
        name: 'BookSourceExploreService',
      );

      return (result.isSuccess && result.books.isNotEmpty, responseTime);
    } catch (e) {
      final responseTime = DateTime.now().difference(startTime).inMilliseconds;
      developer.log(
        '[EXPLORE] Test failed: $e, time: ${responseTime}ms',
        name: 'BookSourceExploreService',
        error: e,
      );
      return (false, responseTime);
    }
  }

  /// 根据响应特征判断错误类型
  ExploreErrorType _determineErrorType(NetworkStrResponse response) {
    // 1. 优先检查 AntiBot 语义错误
    if (response.antiBotError != null && response.antiBotError!.isNotEmpty) {
      return ExploreErrorType.antiBotBlocked;
    }

    // 2. 检查是否为网络/超时错误
    final errorMsg = response.error?.toLowerCase() ?? '';
    if (errorMsg.contains('timeout') ||
        errorMsg.contains('超时') ||
        errorMsg.contains('connection') ||
        errorMsg.contains('连接') ||
        response.statusCode == 408 ||
        response.statusCode == 504) {
      return ExploreErrorType.networkError;
    }

    // 3. 其他 HTTP 错误默认为未知类型
    return ExploreErrorType.unknown;
  }
}
