import 'dart:convert';
import 'package:dio/dio.dart' show CancelToken, DioException, RequestOptions;
import 'package:http/http.dart' as http;
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';
import 'package:legado_ios/apis/source/ajax_request_batch.dart';
import 'package:legado_ios/apis/source/ajax_execution_metrics.dart';
import 'package:legado_ios/apis/source/ajax_fetcher.dart';

/// Ajax 预请求执行引擎
///
/// 功能:
/// 1. 迭代式执行 JavaScript，逐步收集和执行 ajax 请求
/// 2. 管理 ajax 缓存，避免重复请求
/// 3. 状态快照和恢复，确保多次执行的一致性
/// 4. 批量并发 HTTP 请求，优化性能
/// 5. 支持 WebView 降级（通过 BookSourceAjaxFetcher）
class AjaxPreRequestEngine {
  /// 使用 http.Client 创建引擎（向后兼容）
  ///
  /// 这种方式不支持 WebView 降级，适用于单元测试或简单场景
  AjaxPreRequestEngine({
    this.maxIterations = 3,
    this.timeout = const Duration(seconds: 5),
    required http.Client httpClient,
    this.maxConcurrent = 5,
  }) : _fetcher = SimpleAjaxFetcher(
         httpClient: httpClient,
         timeout: timeout,
         maxConcurrent: maxConcurrent,
       );

  /// 使用 AjaxFetcher 创建引擎
  ///
  /// 支持自定义的请求策略，推荐使用 BookSourceAjaxFetcher 以获得 WebView 降级能力
  ///
  /// 注意: timeout 和 maxConcurrent 由 fetcher 自身控制，此处参数仅用于引擎内部逻辑
  AjaxPreRequestEngine.withFetcher({
    this.maxIterations = 3,
    required AjaxFetcher fetcher,
    this.timeout = const Duration(seconds: 30),
    this.maxConcurrent = 5,
  }) : _fetcher = fetcher;

  /// 最大迭代次数
  final int maxIterations;

  /// HTTP 请求超时时间（仅用于 SimpleAjaxFetcher 构造）
  final Duration timeout;

  /// 最大并发请求数（仅用于 SimpleAjaxFetcher 构造）
  final int maxConcurrent;

  /// Ajax 请求获取器
  final AjaxFetcher _fetcher;

  /// 当前迭代次数
  int currentIteration = 0;

  /// Ajax 缓存: cacheKey -> 响应内容
  final Map<String, String> ajaxCache = {};

  /// 待请求的 URL + options 字符串列表
  final List<String> pendingUrls = [];

  /// 状态历史记录
  final List<Map<String, String>> stateHistory = [];

  /// 性能指标
  final AjaxExecutionMetrics metrics = AjaxExecutionMetrics();

  /// 主执行入口
  ///
  /// 参数:
  /// - [jsCode]: 待执行的 JavaScript 代码
  /// - [jsEngine]: JavaScript 引擎实例
  /// - [variableStorage]: 变量存储 (java.put/get)
  ///
  /// 返回:
  /// - String: JavaScript 执行结果
  Future<String> executeWithPreRequest({
    required String jsCode,
    required JsEngine jsEngine,
    required Map<String, String> variableStorage,
    Map<String, dynamic>? context,
    CancelToken? cancelToken,
  }) async {
    // 初始化
    ajaxCache.clear();
    pendingUrls.clear();
    stateHistory.clear();
    currentIteration = 0;
    metrics.reset();
    metrics.recordStart();

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] 开始预请求执行',
      details: {'JS代码长度': jsCode.length, '最大迭代次数': maxIterations},
    );

    String result = '';

    // 迭代执行
    while (currentIteration < maxIterations) {
      _throwIfCancelled(cancelToken);
      currentIteration++;
      metrics.recordIteration();

      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] 开始第 $currentIteration/$maxIterations 次迭代',
      );

      // 保存状态快照
      _saveSnapshot(variableStorage);

      // 执行 JavaScript 迭代（记录执行时间）
      final jsStartTime = DateTime.now();
      result = await _executeJavaScriptIteration(
        jsCode: jsCode,
        jsEngine: jsEngine,
        variableStorage: variableStorage,
        context: context,
        cancelToken: cancelToken,
      );
      _throwIfCancelled(cancelToken);
      final jsExecutionTime = DateTime.now()
          .difference(jsStartTime)
          .inMilliseconds;
      metrics.recordJsExecutionTime(jsExecutionTime);

      // 检查是否有待请求的 URL
      if (pendingUrls.isEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '[AJAX_ENGINE] 无待请求 URL，执行完成',
        );
        break;
      }

      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] 发现 ${pendingUrls.length} 个待请求 URL: ${pendingUrls.join(", ")}',
      );

      // 批量执行 HTTP 请求
      await _executePendingRequests(cancelToken: cancelToken);

      // 恢复状态快照（准备下一次迭代）
      if (currentIteration < maxIterations) {
        _restoreSnapshot(variableStorage);
      }
    }

    // 检查是否超过最大迭代次数
    if (currentIteration >= maxIterations && pendingUrls.isNotEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] ⚠️ 警告: 达到最大迭代次数 $maxIterations，仍有 ${pendingUrls.length} 个待请求 URL',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] 未完成的 URL: ${pendingUrls.join(", ")}',
      );
    }

    // 记录结束时间并生成性能摘要
    metrics.recordEnd();

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] 预请求执行完成',
      details: metrics.toSummary(),
    );

    return result;
  }

  /// 执行单次 JavaScript 迭代
  ///
  /// 参数:
  /// - [jsCode]: 原始 JavaScript 代码
  /// - [jsEngine]: JavaScript 引擎实例
  /// - [variableStorage]: 变量存储
  ///
  /// 返回:
  /// - String: JavaScript 执行结果
  Future<String> _executeJavaScriptIteration({
    required String jsCode,
    required JsEngine jsEngine,
    required Map<String, String> variableStorage,
    Map<String, dynamic>? context,
    CancelToken? cancelToken,
  }) async {
    // 步骤1：注入ajax处理函数并执行，收集待请求URLs
    final setupCode = _setupAjaxHandler();
    await jsEngine.evaluateWithContext(
      setupCode,
      globalScope: true,
      cancelToken: cancelToken,
    );

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] 执行原始 JS 代码 (${jsCode.length} 字符)',
    );

    // 步骤2：执行原始代码，获取返回值
    // 使用隔离作用域执行，避免多次迭代时触发顶层 let/const 重复声明。
    //
    // 重要：预请求引擎采用“先收集 java.ajax 待请求，再回放执行”的策略。
    // 真实书源脚本往往会在第一次执行时立即依赖 ajax 响应（例如从 HTML 中提取 vw/sign 等变量），
    // 若 java.ajax 首轮返回占位符空串，脚本可能抛出 ReferenceError 并导致整个预请求流程提前中断。
    // 这里用 try/catch 包裹用户脚本，吞掉首轮异常，让引擎至少能收集 pendingUrls 并进入下一轮回放。
    final wrappedJsCode =
        'var __ajax_engine_last_error__ = null;\n'
        'try {\n'
        '$jsCode\n'
        '} catch (e) {\n'
        '  __ajax_engine_last_error__ = (e && e.toString) ? e.toString() : String(e);\n'
        '  "";\n'
        '}\n';

    final evalResult = await jsEngine.evaluateWithContext(
      wrappedJsCode,
      context: context,
      isolate: true,
      captureErrors: true,
      cancelToken: cancelToken,
    );

    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] JS 执行结果类型: ${evalResult?.runtimeType}',
    );
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] JS 执行结果值: "$evalResult"',
    );

    // 步骤3：收集待请求URLs
    const pendingUrlsCode = 'JSON.stringify(__pendingUrls)';
    final pendingUrlsResult = await jsEngine.evaluateWithContext(
      pendingUrlsCode,
      cancelToken: cancelToken,
    );

    if (pendingUrlsResult != null) {
      try {
        // 兼容 JsEngine 的自动 JSON 解析：
        // - pendingUrlsCode 返回 JSON 字符串（"["..."]"）
        // - JsEngine 可能已将其 jsonDecode 成 Dart List
        final List<dynamic> urls;
        if (pendingUrlsResult is List) {
          urls = pendingUrlsResult;
        } else {
          final text = pendingUrlsResult.toString().trim();
          if (text.isEmpty) {
            urls = const [];
          } else {
            final decoded = jsonDecode(text);
            urls = decoded is List ? decoded : const [];
          }
        }

        pendingUrls.addAll(
          urls.map((u) => u.toString()).where((u) => u.isNotEmpty),
        );

        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '[AJAX_ENGINE] 提取到 ${urls.length} 个待请求 URL',
        );
      } catch (e) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '[AJAX_ENGINE] 无法解析待请求URLs: $e',
        );
      }
    }

    // 步骤4：收集缓存统计数据
    final cacheHitsResult = await jsEngine.evaluateWithContext(
      '__cacheHits',
      cancelToken: cancelToken,
    );
    final cacheMissesResult = await jsEngine.evaluateWithContext(
      '__cacheMisses',
      cancelToken: cancelToken,
    );

    if (cacheHitsResult != null) {
      final hits = int.tryParse(cacheHitsResult.toString()) ?? 0;
      for (var i = 0; i < hits; i++) {
        metrics.recordCacheHit();
      }
    }

    if (cacheMissesResult != null) {
      final misses = int.tryParse(cacheMissesResult.toString()) ?? 0;
      for (var i = 0; i < misses; i++) {
        metrics.recordCacheMiss();
      }
    }

    // 返回原始代码的执行结果
    return evalResult?.toString() ?? '';
  }

  /// 设置 ajax 处理函数
  ///
  /// 在JavaScript环境中设置ajax缓存和重写java.ajax()函数
  ///
  /// 返回:
  /// - String: 设置代码
  String _setupAjaxHandler() {
    return '''
      // Polyfill: 让 match 返回 null 时改为返回空数组，避免 [index] 访问报错
      (function() {
        var originalMatch = String.prototype.match;
        String.prototype.match = function(regexp) {
          var result = originalMatch.call(this, regexp);
          return result === null ? [] : result;
        };
      })();

      // Ajax 缓存（从 Dart 同步）
      var __ajaxCache = ${jsonEncode(ajaxCache)};
      var __pendingUrls = [];
      var __cacheHits = 0;
      var __cacheMisses = 0;

      function __buildAjaxCacheKey(urlStr) {
        if (!urlStr) {
          return null;
        }
        var trimmed = String(urlStr).trim();
        if (!trimmed) {
          return null;
        }
        // 匹配 `url, { ... }` 形式的 options（允许换行）
        // 注意：Dart 字符串里需要对 `\\s` 做转义
        var optionsMatch = trimmed.match(/,\\s*(\\{[\\s\\S]*\\})\\s*\$/);
        if (!optionsMatch || !optionsMatch[1]) {
          return 'GET:' + trimmed + ':';
        }

        var optionsFull = optionsMatch[0] || '';
        var urlPart = trimmed.substring(0, trimmed.length - optionsFull.length).trim();
        var optionsText = optionsMatch[1];
        var optionsObj = null;

        try {
          optionsObj = JSON.parse(optionsText);
        } catch (err) {
          try {
            var fixed = optionsText
              .replace(/([,{]\\s*)([a-zA-Z_][a-zA-Z0-9_]*)(\\s*:)/g, '\$1"\$2"\$3')
              .replace(/'/g, '"');
            optionsObj = JSON.parse(fixed);
          } catch (err2) {
            return 'GET:' + (urlPart || trimmed) + ':';
          }
        }

        var method = (optionsObj.method || 'GET').toString().toUpperCase();
        var body = optionsObj.body || optionsObj.data || '';
        var normalizedBody = '';
        if (body !== undefined && body !== null) {
          normalizedBody = typeof body === 'string' ? body : JSON.stringify(body);
        }
        return method + ':' + (urlPart || trimmed) + ':' + normalizedBody;
      }

      // 重写 java.ajax() 函数
      java.ajax = function(url) {
        var urlStr = String(url);
        var cacheKey = __buildAjaxCacheKey(urlStr);

        if (cacheKey && __ajaxCache[cacheKey] !== undefined) {
          console.log('[AJAX] 缓存命中(KEY): ' + cacheKey);
          __cacheHits++;
          return __ajaxCache[cacheKey];
        }

        if (__ajaxCache[urlStr] !== undefined) {
          console.log('[AJAX] 缓存命中(精确): ' + urlStr);
          __cacheHits++;
          return __ajaxCache[urlStr];
        }

        var getKey = 'GET:' + urlStr + ':';
        if (__ajaxCache[getKey] !== undefined) {
          console.log('[AJAX] 缓存命中(GET): ' + urlStr);
          __cacheHits++;
          return __ajaxCache[getKey];
        }

        console.log('[AJAX] 记录待请求: ' + urlStr);
        __cacheMisses++;
        __pendingUrls.push(urlStr);
        return '';  // 返回空字符串作为占位符
      };
    ''';
  }

  /// 批量执行待请求的 HTTP 请求
  Future<void> _executePendingRequests({CancelToken? cancelToken}) async {
    if (pendingUrls.isEmpty) return;
    _throwIfCancelled(cancelToken);

    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] 批量执行 ${pendingUrls.length} 个 HTTP 请求',
    );

    final requests = pendingUrls
        .map((url) => AjaxRequest.parse(url))
        .where((request) => request.url.isNotEmpty)
        .toList();

    if (requests.isEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] 无有效 HTTP 请求，跳过执行',
      );
      pendingUrls.clear();
      return;
    }

    // 使用 AjaxFetcher 执行请求（支持 WebView 降级）
    final networkStartTime = DateTime.now();
    final results = await _fetcher.executeBatch(requests);
    _throwIfCancelled(cancelToken);
    final networkRequestTime = DateTime.now()
        .difference(networkStartTime)
        .inMilliseconds;
    metrics.recordNetworkRequestTime(networkRequestTime);

    // 更新缓存
    for (final request in requests) {
      final cacheKey = request.cacheKey;
      final response = results[cacheKey];
      if (response == null) {
        continue;
      }
      ajaxCache[cacheKey] = response;
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] 缓存更新: $cacheKey -> ${response.length} 字符',
      );
    }

    // 清空待请求列表
    pendingUrls.clear();
  }

  void _throwIfCancelled(CancelToken? cancelToken) {
    if (cancelToken?.isCancelled != true) return;
    throw cancelToken?.cancelError ??
        DioException.requestCancelled(
          requestOptions: RequestOptions(path: ''),
          reason: 'Source request cancelled during AJAX pre-request',
        );
  }

  /// 保存状态快照
  ///
  /// 参数:
  /// - [variableStorage]: 变量存储
  void _saveSnapshot(Map<String, String> variableStorage) {
    // 深拷贝存储状态
    final snapshot = Map<String, String>.from(variableStorage);
    stateHistory.add(snapshot);

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] 保存状态快照 (${snapshot.length} 个变量)',
    );
  }

  /// 恢复状态快照
  ///
  /// 参数:
  /// - [variableStorage]: 变量存储
  void _restoreSnapshot(Map<String, String> variableStorage) {
    if (stateHistory.isEmpty) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_ENGINE] 无状态快照可恢复',
      );
      return;
    }

    // 恢复最后的快照
    final snapshot = stateHistory.last;
    variableStorage.clear();
    variableStorage.addAll(snapshot);

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_ENGINE] 恢复状态快照 (${snapshot.length} 个变量)',
    );
  }
}
