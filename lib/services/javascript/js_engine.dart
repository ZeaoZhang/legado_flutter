import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:legado_ios/services/javascript/source_login_policy.dart';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:legado_ios/services/javascript/js_runtime_compat.dart';
import 'package:legado_ios/apis/network/network_service_interface.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/javascript/javascript_exceptions.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/javascript/js_lib_cache.dart';
import 'package:legado_ios/apis/network/network_service.dart' as network_impl;
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/services/web/webview_factory.dart';

/// Enhanced JavaScript execution engine for book source rules
///
/// 支持依赖注入：可通过构造函数注入 [JsBridge] 或 [INetworkService]，
/// 用于测试时使用 MockNetworkService 实现离线测试。
///
/// 推荐使用 [JsEngine.instance] 获取共享单例，避免多次初始化开销。
class JsEngine {
  static const String _capturedJsExceptionMarker =
      '__legado_captured_js_exception__';
  static const bool _recycleRuntimeForE2e = bool.fromEnvironment(
    'LEGADO_E2E_JS_RUNTIME_RECYCLE',
    defaultValue: false,
  );
  static const bool _disableNativeJsTimers = bool.fromEnvironment(
    'LEGADO_DISABLE_NATIVE_JS_TIMERS',
    defaultValue: true,
  );
  static const bool _useMinimalRuntime = bool.fromEnvironment(
    'LEGADO_MINIMAL_JS_RUNTIME',
    defaultValue: true,
  );
  static const bool _recycleRuntimeForSearch = bool.fromEnvironment(
    'LEGADO_SEARCH_JS_RUNTIME_RECYCLE',
    defaultValue: false,
  );
  static const int _runtimeRecycleEvery = int.fromEnvironment(
    'LEGADO_JS_RUNTIME_RECYCLE_EVERY',
    defaultValue: 80,
  );

  // 单例实例
  static JsEngine? _instance;
  static int _sharedRecycleSuspendCount = 0;

  /// 获取共享的 JsEngine 单例
  ///
  /// 推荐在生产代码中使用此单例，避免多次创建 JsEngine 的开销。
  /// 测试代码可以使用构造函数创建独立实例。
  static JsEngine get instance {
    _instance ??= JsEngine._internal();
    return _instance!;
  }

  /// 重置单例（仅用于测试）
  @visibleForTesting
  static Future<void> resetInstance() {
    return resetSharedInstance();
  }

  /// 重置共享单例。
  ///
  /// 调用方可能来自搜索队列以外的旧调试入口，所以这里也通过 runtime
  /// 串行队列等待当前 evaluate 结束后再释放，避免 dispose/evaluate 竞态。
  static Future<void> resetSharedInstance() async {
    final instance = _instance;
    _instance = null;
    _sharedRecycleSuspendCount = 0;
    if (instance == null) {
      return;
    }
    await instance._resetSharedWhenIdle();
  }

  JavascriptRuntime? _runtime;
  bool _initialized = false;
  bool _disposed = false;
  bool _disposeRequested = false;
  Future<void>? _initializingFuture;
  Future<void> _runtimeOperationQueue = Future<void>.value();
  int _runtimeEvaluationCount = 0;
  int _runtimeGeneration = 0;
  int _runtimeOperationId = 0;
  int _runtimeQueuedOperationCount = 0;
  int _runtimeActiveOperationCount = 0;
  int? _currentRuntimeOperationId;
  int _recycleSuppressedCount = 0;
  bool _runtimeRecycleRequested = false;
  String? _runtimeRecycleReason;

  final bool _allowRuntimeReplacement;

  /// Maximum execution time for scripts (default: 30 seconds)
  Duration defaultTimeout = const Duration(seconds: 30);

  final JsBridge _jsBridge;

  // ===== HTTP 捕获模式（两阶段执行） =====
  /// HTTP响应缓存，用于两阶段执行模式
  final Map<String, String> _httpResponseCache = {};

  /// 两阶段执行期间缓存 startBrowserAwait 的结果，避免脚本回放重复打开登录页。
  final Map<String, dynamic> _startBrowserAwaitReplayCache = {};

  /// 待执行的HTTP请求列表（第一阶段捕获）
  final List<Map<String, dynamic>> _pendingHttpRequests = [];

  /// 是否处于HTTP请求捕获模式
  bool _httpCaptureMode = false;

  /// 是否处于“缺失请求捕获模式”（用于迭代回放）
  ///
  /// - 命中缓存的请求直接返回缓存响应
  /// - 未命中缓存的请求会被记录并返回空字符串占位（避免返回 Promise）
  bool _httpMissingCaptureMode = false;

  /// 全局脚本注入去重集合
  ///
  /// 用于 jsLib 等“全局注入一次即可”的脚本，避免重复注入导致：
  /// - Can't create duplicate variable
  /// - Can't create duplicate function
  final Set<String> _globalInjectedScriptKeys = {};

  /// 内部构造函数，用于单例
  JsEngine._internal()
    : _allowRuntimeReplacement = allowNativeRuntimeReplacement(),
      _jsBridge = JsBridge(
        networkService: network_impl.NetworkService(),
        cookieRepository: CookieRepository(),
        cacheRepository: CacheRepository(),
        webViewService: WebViewFactory.instance,
      );

  /// 创建独立的 JsEngine 实例（用于测试或特殊场景）
  ///
  /// [jsBridge] 可选的 JsBridge 实例，用于测试时注入 mock 依赖
  /// [networkService] 可选的网络服务，当 [jsBridge] 为 null 时使用
  /// [cookieRepository] Cookie 仓库
  /// [cacheRepository] 缓存仓库
  ///
  /// 注意：生产代码推荐使用 [JsEngine.instance] 单例
  JsEngine.create({
    JsBridge? jsBridge,
    INetworkService? networkService,
    CookieRepository? cookieRepository,
    CacheRepository? cacheRepository,
    WebViewService? webViewService,
    @visibleForTesting bool? allowRuntimeReplacement,
  }) : _allowRuntimeReplacement =
           allowRuntimeReplacement ?? allowNativeRuntimeReplacement(),
       _jsBridge =
           jsBridge ??
           JsBridge(
             networkService: networkService ?? network_impl.NetworkService(),
             cookieRepository: cookieRepository,
             cacheRepository: cacheRepository,
             webViewService: webViewService ?? WebViewFactory.instance,
           );

  /// 兼容旧的构造函数调用，但现在返回单例
  ///
  /// 保持向后兼容，但实际上会返回或创建单例。
  /// 如果需要独立实例，请使用 [JsEngine.create]。
  @Deprecated(
    'Use JsEngine.instance for singleton or JsEngine.create() for independent instance',
  )
  factory JsEngine({
    JsBridge? jsBridge,
    INetworkService? networkService,
    CookieRepository? cookieRepository,

    CacheRepository? cacheRepository,
    WebViewService? webViewService,
    @visibleForTesting bool? allowRuntimeReplacement,
  }) {
    // 如果传入了自定义参数，创建独立实例
    if (jsBridge != null ||
        networkService != null ||
        cookieRepository != null ||
        cacheRepository != null ||
        webViewService != null ||
        allowRuntimeReplacement != null) {
      return JsEngine.create(
        jsBridge: jsBridge,
        networkService: networkService,
        cookieRepository: cookieRepository,
        cacheRepository: cacheRepository,
        webViewService: webViewService,
        allowRuntimeReplacement: allowRuntimeReplacement,
      );
    }
    // 否则返回单例
    return instance;
  }

  Future<void> _initRuntime() async {
    if (_initializingFuture != null) {
      return _initializingFuture!;
    }

    final initFuture = _performInitRuntime();
    _initializingFuture = initFuture;

    try {
      await initFuture;
    } finally {
      _initializingFuture = null;
    }
  }

  Future<void> _performInitRuntime() async {
    if (_initialized && !_disposed) {
      return;
    }

    if (_disposed) {
      throw JavaScriptEngineInitException(
        'Engine has been disposed. Create a new instance.',
      );
    }

    try {
      _runtime = createLegadoJavascriptRuntime(minimal: _useMinimalRuntime);
      await _setupEnvironment();
      // 确保 CookieManager 已初始化：
      // - 让 JS 侧 cookie.getKey/getCookie 能同步读取到内存缓存
      // - 让 WebView/HTTP 写入的 Cookie 在脚本执行前可用
      final cookieManager = app_cookie.CookieManager();
      await cookieManager.initialize();
      _initialized = true;
      _runtimeGeneration++;
      _runtimeEvaluationCount = 0;
      AppLogger.instance.info(
        'Enhanced JavaScript engine initialized successfully '
        '(generation=$_runtimeGeneration)',
      );
    } catch (e) {
      throw JavaScriptEngineInitException(
        'Failed to initialize Enhanced JavaScript engine',
        e,
      );
    }
  }

  @visibleForTesting
  int get runtimeGeneration => _runtimeGeneration;

  @visibleForTesting
  int get runtimeQueuedOperationCount => _runtimeQueuedOperationCount;

  @visibleForTesting
  int get runtimeActiveOperationCount => _runtimeActiveOperationCount;

  @visibleForTesting
  int get recycleSuppressedCount => _recycleSuppressedCount;

  /// Evaluate JavaScript code with context variables
  Future<dynamic> evaluate(
    String script, {
    JSContext? jsContext,
    Duration? timeout,
    bool isolate = false,
    bool captureErrors = false,
    CancelToken? cancelToken,
  }) async {
    final executionTimeout = timeout ?? defaultTimeout;
    final elapsed = Stopwatch()..start();
    final preparedScript = _injectLegacyHelpers(script);
    final variables = jsContext?.variables;
    final sourceContext = variables?['source'];
    final libraryReference = sourceContext is Map
        ? sourceContext['jsLib']
        : null;
    if (cancelToken?.cancelError case final error?) throw error;
    final library = libraryReference is String && libraryReference.isNotEmpty
        ? await _loadSourceLibrary(
            libraryReference,
            executionTimeout,
            elapsed,
            cancelToken,
          )
        : '';

    return _withRuntimeLock(() async {
      void checkDeadline() {
        if (cancelToken?.cancelError case final error?) throw error;
        if (elapsed.elapsed >= executionTimeout) {
          throw JavaScriptTimeoutException(
            'Script execution timed out',
            executionTimeout,
          );
        }
      }

      checkDeadline();
      if (sourceContext is Map) {
        _jsBridge.loginSourceContext = Map<String, dynamic>.from(sourceContext);
      }
      final previousCancelToken = _jsBridge.setActiveRequestCancelToken(
        cancelToken,
      );
      try {
        final entryGeneration = _runtimeGeneration;
        final operationId = _currentRuntimeOperationId ?? _runtimeOperationId;
        final stopwatch = Stopwatch()..start();
        try {
          await _ensureRuntimeReadyLocked();

          // Set up context variables in JS runtime
          if (jsContext != null && variables != null) {
            final contextDeclarations = library.isEmpty
                ? _buildSafeContextDeclarations(variables, preparedScript)
                : variables.entries
                      .map((entry) {
                        return 'globalThis[${jsonEncode(entry.key)}] = ${jsonEncode(entry.value)};';
                      })
                      .join('\n');
            if (contextDeclarations.isNotEmpty) {
              _runtime!.evaluate(contextDeclarations);
            }

            // 预加载 source 相关的持久化变量，避免 JS 侧拿到 Promise 导致类型错误
            await _hydrateSourcePersistentFields(jsContext);

            // 如果有 source 对象，为其添加方法（对齐 Android BaseSource）
            _injectSourceMethods();
            if (variables['book'] is Map &&
                preparedScript.contains('getVariable')) {
              _runtime!.evaluate(_bookVariableGetter);
            }
          }

          final preprocessedScript = await _preprocessImportScriptCalls(
            preparedScript,
          );
          final scriptToRun = isolate
              ? _wrapScriptInIsolatedScope(preprocessedScript)
              : preprocessedScript;
          final guardedScript = captureErrors
              ? _wrapScriptWithExceptionCapture(scriptToRun)
              : scriptToRun;
          checkDeadline();
          final result = library.isEmpty
              ? _runtime!.evaluate(guardedScript)
              : _evaluateWithSourceLibrary(
                  library,
                  sourceContext as Map,
                  variables!.keys,
                  guardedScript,
                );
          checkDeadline();
          final convertedResult = _convertJsResult(result);
          _throwIfCapturedJsException(convertedResult);
          await _afterRuntimeEvaluationLocked();

          if (_runtimeGeneration != entryGeneration && entryGeneration != 0) {
            AppLogger.instance.error(
              '[JsEngine] runtime generation changed during evaluation; '
              '${_runtimeDiagnosticDetails(operationId: operationId, script: preprocessedScript, captureErrors: captureErrors, isolate: isolate, globalScope: false, stopwatch: stopwatch)}',
            );
          }

          return convertedResult;
        } catch (e) {
          _markRuntimeRecycleAfterError(e);
          AppLogger.instance.warning(
            '[JsEngine] JavaScript evaluation failed; '
            '${_runtimeDiagnosticDetails(operationId: operationId, script: preparedScript, captureErrors: captureErrors, isolate: isolate, globalScope: false, stopwatch: stopwatch, error: e)}',
          );
          if (e is JavaScriptEngineException) {
            rethrow;
          }
          throw JavaScriptExecutionException(
            'Failed to evaluate script',
            script: preparedScript,
            originalError: e,
          );
        }
      } finally {
        _jsBridge.setActiveRequestCancelToken(previousCancelToken);
      }
    });
  }

  /// 便捷方法：使用 Map 形式的 context 执行脚本
  ///
  /// 兼容 JavaScriptEngine 的调用方式
  Future<dynamic> evaluateWithContext(
    String script, {
    Map<String, dynamic>? context,
    Duration? timeout,
    bool globalScope = false,
    bool isolate = false,
    bool captureErrors = false,
    CancelToken? cancelToken,
  }) async {
    if (globalScope) {
      return _evaluateGlobalScope(
        script,
        context: context,
        timeout: timeout ?? defaultTimeout,
        captureErrors: captureErrors,
        cancelToken: cancelToken,
      );
    }

    // 普通模式：使用 JSContext
    final jsContext = context != null
        ? JSContext(initialVariables: context)
        : null;
    return evaluate(
      script,
      jsContext: jsContext,
      timeout: timeout,
      isolate: isolate,
      captureErrors: captureErrors,
      cancelToken: cancelToken,
    );
  }

  Future<dynamic> _evaluateGlobalScope(
    String script, {
    Map<String, dynamic>? context,
    required Duration timeout,
    bool captureErrors = false,
    CancelToken? cancelToken,
  }) async {
    return _withRuntimeLock(() async {
      final sourceContext = context?['source'];
      if (sourceContext is Map) {
        _jsBridge.loginSourceContext = Map<String, dynamic>.from(sourceContext);
      }
      final previousCancelToken = _jsBridge.setActiveRequestCancelToken(
        cancelToken,
      );
      try {
        return await _evaluateGlobalScopeLocked(
          script,
          context: context,
          timeout: timeout,
          captureErrors: captureErrors,
        );
      } finally {
        _jsBridge.setActiveRequestCancelToken(previousCancelToken);
      }
    });
  }

  Future<dynamic> _evaluateGlobalScopeLocked(
    String script, {
    Map<String, dynamic>? context,
    required Duration timeout,
    bool captureErrors = false,
  }) async {
    final preparedScript = _injectLegacyHelpers(script);
    final entryGeneration = _runtimeGeneration;
    final operationId = _currentRuntimeOperationId ?? _runtimeOperationId;
    final stopwatch = Stopwatch()..start();

    try {
      await _ensureRuntimeReadyLocked();

      if (context != null && context.isNotEmpty) {
        final contextDeclarations = _buildSafeContextDeclarations(
          context,
          preparedScript,
        );
        if (contextDeclarations.isNotEmpty) {
          _runtime!.evaluate(contextDeclarations);
        }

        await _hydrateSourcePersistentFields(
          JSContext(initialVariables: context),
        );
        _injectSourceMethods();
      }

      final preprocessedScript = await _preprocessImportScriptCalls(
        preparedScript,
      );
      final guardedScript = captureErrors
          ? _wrapScriptWithExceptionCapture(preprocessedScript)
          : preprocessedScript;
      final dynamic convertedResult = await _executeWithTimeout(
        () async => _convertJsResult(_runtime!.evaluate(guardedScript)),
        timeout,
        preprocessedScript,
      );
      _throwIfCapturedJsException(convertedResult);
      await _afterRuntimeEvaluationLocked();

      if (_runtimeGeneration != entryGeneration && entryGeneration != 0) {
        AppLogger.instance.error(
          '[JsEngine] runtime generation changed during global-scope evaluation; '
          '${_runtimeDiagnosticDetails(operationId: operationId, script: preprocessedScript, captureErrors: captureErrors, isolate: false, globalScope: true, stopwatch: stopwatch)}',
        );
      }

      return convertedResult;
    } catch (e) {
      _markRuntimeRecycleAfterError(e);
      AppLogger.instance.warning(
        '[JsEngine] JavaScript global-scope evaluation failed; '
        '${_runtimeDiagnosticDetails(operationId: operationId, script: preparedScript, captureErrors: captureErrors, isolate: false, globalScope: true, stopwatch: stopwatch, error: e)}',
      );
      if (e is JavaScriptEngineException) {
        rethrow;
      }
      throw JavaScriptExecutionException(
        'Failed to evaluate script',
        script: preparedScript,
        originalError: e,
      );
    }
  }

  /// Dispose the engine and clean up resources
  void dispose() {
    if (identical(_instance, this)) {
      AppLogger.instance.debug(
        '[JsEngine] ignored dispose() on shared singleton; '
        'use resetSharedInstance() for explicit teardown',
      );
      return;
    }
    if (_disposed || _disposeRequested) {
      return;
    }
    _disposeRequested = true;
    unawaited(_disposeWhenIdle());
  }

  Future<void> _disposeWhenIdle() {
    return _withRuntimeLock(() async {
      _disposeLocked();
    });
  }

  Future<void> _resetSharedWhenIdle() {
    return _withRuntimeLock(() async {
      if (!_allowRuntimeReplacement) {
        _detachSharedRuntimeLocked();
        return;
      }
      _disposeLocked();
    });
  }

  void _detachSharedRuntimeLocked() {
    _runtime = null;
    _initialized = false;
    _disposed = true;
    _disposeRequested = false;
    _httpResponseCache.clear();
    _startBrowserAwaitReplayCache.clear();
    _pendingHttpRequests.clear();
    _httpCaptureMode = false;
    _httpMissingCaptureMode = false;
    _globalInjectedScriptKeys.clear();
    _runtimeEvaluationCount = 0;
    _runtimeGeneration = 0;
    _runtimeRecycleRequested = false;
    _runtimeRecycleReason = null;
    AppLogger.instance.info(
      '[JsEngine] shared JavaScript runtime detached without native disposal '
      '(policy=process_lifetime)',
    );
  }

  Future<T> _withRuntimeLock<T>(Future<T> Function() operation) async {
    final allowInteractiveLogin = SourceLoginPolicy.allowInteractive;
    final loginSourceContext = SourceLoginPolicy.sourceContext;
    final loginAttempt = JsBridge.activeLoginAttempt;
    final previous = _runtimeOperationQueue;
    final gate = Completer<void>();
    final operationId = ++_runtimeOperationId;
    _runtimeQueuedOperationCount++;
    _runtimeOperationQueue = gate.future;

    await previous.catchError((_) {});

    _runtimeQueuedOperationCount--;
    _runtimeActiveOperationCount++;
    final previousOperationId = _currentRuntimeOperationId;
    _currentRuntimeOperationId = operationId;
    _jsBridge.allowInteractiveLogin = allowInteractiveLogin;
    _jsBridge.blockedLoginRequest = null;
    _jsBridge.loginSourceContext = loginSourceContext;
    _jsBridge.runtimeLoginAttempt = loginAttempt;
    try {
      final result = await operation();
      final blockedLogin = _jsBridge.blockedLoginRequest;
      if (blockedLogin != null) throw blockedLogin;
      return result;
    } catch (_) {
      // A script may throw after a denied browser call. Preserve the typed
      // login signal so an explicit source switch can offer authentication.
      final blockedLogin = _jsBridge.blockedLoginRequest;
      if (blockedLogin != null) throw blockedLogin;
      rethrow;
    } finally {
      _jsBridge.allowInteractiveLogin = false;
      _jsBridge.blockedLoginRequest = null;
      _jsBridge.loginSourceContext = const {};
      _jsBridge.runtimeLoginAttempt = null;
      _currentRuntimeOperationId = previousOperationId;
      _runtimeActiveOperationCount--;
      gate.complete();
    }
  }

  void _disposeLocked() {
    if (_disposed) {
      return;
    }

    _runtime?.dispose();
    _runtime = null;
    _initialized = false;
    _disposed = true;
    _disposeRequested = false;
    _httpResponseCache.clear();
    _startBrowserAwaitReplayCache.clear();
    _pendingHttpRequests.clear();
    _httpCaptureMode = false;
    _httpMissingCaptureMode = false;
    _globalInjectedScriptKeys.clear();
    _runtimeEvaluationCount = 0;
    _runtimeGeneration = 0;
    _runtimeRecycleRequested = false;
    _runtimeRecycleReason = null;
    AppLogger.instance.info('Enhanced JavaScript engine disposed');
  }

  Future<void> _maybeRecycleRuntimeLocked() async {
    if (_isRecycleSuspended) {
      if (_runtimeRecycleRequested) {
        AppLogger.instance.debug(
          '[JsEngine] runtime recycle deferred (suspended, reason=$_runtimeRecycleReason, '
          'generation=$_runtimeGeneration)',
        );
      }
      return;
    }

    if (_runtimeRecycleRequested) {
      final reason = _runtimeRecycleReason ?? 'requested';
      _runtimeRecycleRequested = false;
      _runtimeRecycleReason = null;
      if (!_allowRuntimeReplacement) {
        _recycleSuppressedCount++;
        AppLogger.instance.warning(
          '[JsEngine] runtime recycle suppressed '
          '(generation=$_runtimeGeneration, count=$_runtimeEvaluationCount, '
          'reason=$reason, policy=process_lifetime)',
        );
        return;
      }
      await _reinitializeRuntimeLocked(reason: reason);
      return;
    }

    final shouldRecycleByCount =
        _allowRuntimeReplacement &&
        (_recycleRuntimeForE2e || _recycleRuntimeForSearch) &&
        _runtimeRecycleEvery > 0 &&
        _runtimeEvaluationCount >= _runtimeRecycleEvery;
    if (shouldRecycleByCount) {
      await _reinitializeRuntimeLocked(
        reason: 'evaluation-threshold($_runtimeEvaluationCount)',
      );
    }
  }

  Future<void> _ensureRuntimeReadyLocked() async {
    if (_disposed || _disposeRequested) {
      throw JavaScriptEngineInitException(
        'Engine has been disposed. Create a new instance.',
      );
    }
    // Safety guard: if _initialized is true but _runtime is null, a recycle
    // or init partially failed and left the engine in an inconsistent state.
    // Recover by re-initializing rather than crashing in native JSC code.
    if (_initialized && _runtime == null) {
      AppLogger.instance.error(
        '[JsEngine] Inconsistent state detected: _initialized=true but _runtime is null '
        '(generation=$_runtimeGeneration). Recovering via re-init.',
      );
      _initialized = false;
    }
    if (!_initialized || _runtime == null) {
      await _initRuntime();
    }
    await _maybeRecycleRuntimeLocked();
  }

  Future<void> _afterRuntimeEvaluationLocked() async {
    _runtimeEvaluationCount++;
    // Yield to the event loop briefly so JavaScriptCore's internal GC threads
    // can make incremental progress between evaluations. Without this, rapid
    // consecutive evaluations on the shared runtime can trigger parallel GC
    // crashes (SIGSEGV in Heap Helper Thread) on macOS/iOS.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await _maybeRecycleRuntimeLocked();
  }

  String _scriptDigest(String script) =>
      sha256.convert(utf8.encode(script)).toString().substring(0, 12);

  String _runtimeDiagnosticDetails({
    required int operationId,
    required String script,
    required bool captureErrors,
    required bool isolate,
    required bool globalScope,
    required Stopwatch stopwatch,
    Object? error,
  }) {
    return 'operationId=$operationId, generation=$_runtimeGeneration, '
        'evaluationCount=$_runtimeEvaluationCount, '
        'queued=$_runtimeQueuedOperationCount, active=$_runtimeActiveOperationCount, '
        'elapsedMs=${stopwatch.elapsedMilliseconds}, '
        'scriptDigest=${_scriptDigest(script)}, captureErrors=$captureErrors, '
        'isolate=$isolate, globalScope=$globalScope, '
        'recycleRequested=$_runtimeRecycleRequested, '
        'recycleReason=$_runtimeRecycleReason, '
        'recycleSuppressed=$_recycleSuppressedCount'
        '${error == null ? '' : ', errorType=${error.runtimeType}'}';
  }

  /// 在下一次安全的 runtime 串行窗口中重建 JavaScriptCore runtime。
  ///
  /// 不直接从调用方 dispose 共享 runtime，避免搜索并发任务仍在执行 JS 时破坏
  /// JavaScriptCore 的内部 GC/Timer 状态。
  static void requestSharedRuntimeRecycle(String reason) {
    final instance = _instance;
    if (instance == null || instance._disposed) {
      return;
    }
    instance.requestRuntimeRecycle(reason);
  }

  @visibleForTesting
  void requestRuntimeRecycle(String reason) {
    _runtimeRecycleRequested = true;
    _runtimeRecycleReason = reason;
    AppLogger.instance.debug(
      '[JsEngine] runtime recycle requested: $reason '
      '(generation=$_runtimeGeneration, count=$_runtimeEvaluationCount)',
    );
  }

  /// Whether runtime recycling is currently suspended (e.g. during concurrent search).
  static bool get isRecycleSuspended => _sharedRecycleSuspendCount > 0;

  bool get _isRecycleSuspended => isRecycleSuspended;

  /// Suspend runtime recycling during concurrent search to prevent dispose()
  /// from racing with JavaScriptCore's active GC threads.
  ///
  /// Call [resumeRecycle] when the concurrent workload completes.
  static void suspendRecycle() {
    _sharedRecycleSuspendCount++;
    AppLogger.instance.debug(
      '[JsEngine] runtime recycle suspended '
      '(count=$_sharedRecycleSuspendCount)',
    );
  }

  /// Resume runtime recycling after a concurrent workload completes.
  static void resumeRecycle() {
    if (_sharedRecycleSuspendCount > 0) {
      _sharedRecycleSuspendCount--;
    }
    AppLogger.instance.debug(
      '[JsEngine] runtime recycle resumed '
      '(count=$_sharedRecycleSuspendCount)',
    );
  }

  void _markRuntimeRecycleAfterError(Object error) {
    if (_isRecycleSuspended) {
      return;
    }
    if (!_isPotentiallyUnsafeRuntimeError(error)) {
      return;
    }
    requestRuntimeRecycle('js-error:${error.runtimeType}');
  }

  bool _isPotentiallyUnsafeRuntimeError(Object error) {
    if (error is _CapturedJavaScriptEvaluationException) {
      return false;
    }
    if (error is JavaScriptTimeoutException) {
      return true;
    }
    if (error is JavaScriptEvaluationException ||
        error is JavaScriptExecutionException) {
      final text = error.toString();
      return text.contains('JSON Parse error') ||
          text.contains('Unexpected EOF') ||
          text.contains('JavaScriptCore') ||
          text.contains('JSC') ||
          text.contains('Block ') ||
          text.contains('marks not empty');
    }
    final text = error.toString();
    return text.contains('JavaScriptCore') ||
        text.contains('JSC') ||
        text.contains('marks not empty');
  }

  Future<String> _preprocessImportScriptCalls(String script) async {
    if (!script.contains('java.importScript')) {
      return script;
    }

    final pattern = RegExp(r'java\.importScript\s*\(\s*([^)]+?)\s*\)');
    final matches = pattern.allMatches(script).toList();
    if (matches.isEmpty) {
      return script;
    }

    var processed = script;
    for (final match in matches.reversed) {
      final fullCall = match.group(0);
      final rawArgument = match.group(1)?.trim();
      if (fullCall == null || rawArgument == null || rawArgument.isEmpty) {
        continue;
      }

      String? url;
      final quoted = RegExp(r'''^(['"])([\s\S]*)\1$''').firstMatch(rawArgument);
      if (quoted != null) {
        url = quoted.group(2);
      } else {
        url = _extractLiteralImportScriptUrl(
          script.substring(0, match.start),
          rawArgument,
        );
      }

      if (url == null || url.trim().isEmpty) {
        try {
          final result = _runtime!.evaluate(rawArgument);
          url = _convertJsResult(result)?.toString();
        } catch (e) {
          AppLogger.instance.debug(
            '[JsEngine] importScript 参数解析失败: $rawArgument, $e',
          );
        }
      }

      if (url == null || url.trim().isEmpty) {
        continue;
      }

      try {
        final content = await _jsBridge.handleCall('importScript', [
          url.trim(),
        ]);
        processed = processed.replaceRange(
          match.start,
          match.end,
          jsonEncode(content?.toString() ?? ''),
        );
      } catch (e) {
        AppLogger.instance.debug('[JsEngine] importScript 下载失败: $url, $e');
      }
    }

    return processed;
  }

  String? _extractLiteralImportScriptUrl(String prefix, String argument) {
    final identifier = argument.trim();
    if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(identifier)) {
      return null;
    }

    final assignment = RegExp(
      '(?:var|let|const)\\s+${RegExp.escape(identifier)}\\s*=\\s*([\'"`])([\\s\\S]*?)\\1\\s*;?',
      multiLine: true,
    ).allMatches(prefix).lastOrNull;
    return assignment?.group(2);
  }

  Future<void> _reinitializeRuntimeLocked({required String reason}) async {
    if (_disposed) {
      return;
    }

    // Mark engine as uninitialized IMMEDIATELY, before touching the native
    // runtime. This prevents _ensureRuntimeReadyLocked from short-circuiting
    // and using a stale runtime if something goes wrong during this method.
    _initialized = false;

    // Keep the old runtime alive until the new one is successfully created.
    // We defer disposal to after the new runtime is confirmed working.
    final oldRuntime = _runtime;
    _runtime = null;

    JavascriptRuntime? newRuntime;
    try {
      newRuntime = createLegadoJavascriptRuntime(minimal: _useMinimalRuntime);
    } catch (e) {
      // New runtime creation failed. Restore the old runtime so the engine
      // remains usable. The old runtime was never disposed.
      _runtime = oldRuntime;
      _initialized = true;
      AppLogger.instance.error(
        'Failed to create new JavaScript runtime during recycle; '
        'restored previous runtime (generation=$_runtimeGeneration, reason=$reason)',
        e,
      );
      return;
    }

    _runtime = newRuntime;
    _globalInjectedScriptKeys.clear();

    // Now safe to dispose the old runtime — the new one is assigned.
    try {
      oldRuntime?.dispose();
    } catch (_) {
      // Ignore disposal failures during best-effort recycle.
    }

    await _setupEnvironment();
    final cookieManager = app_cookie.CookieManager();
    await cookieManager.initialize();

    _initialized = true;
    _runtimeEvaluationCount = 0;
    _runtimeGeneration++;
    AppLogger.instance.info(
      'Enhanced JavaScript engine recycled successfully '
      '(generation=$_runtimeGeneration, reason=$reason)',
    );
  }

  /// 在全局作用域执行脚本（带去重保护）
  ///
  /// 典型用途：注入书源 jsLib。多次注入同一份 jsLib 容易触发重复变量声明错误，
  /// 该方法通过 [key] 去重，确保同一份脚本只注入一次。
  ///
  /// 返回：本次是否实际执行（false 表示已注入过，直接跳过）。
  Future<bool> evaluateGlobalOnce(
    String script, {
    required String key,
    Map<String, dynamic>? context,
  }) async {
    final trimmed = script.trim();
    if (trimmed.isEmpty) {
      return false;
    }

    return _withRuntimeLock(() async {
      if (_globalInjectedScriptKeys.contains(key)) {
        return false;
      }

      await _evaluateGlobalScopeLocked(
        trimmed,
        context: context,
        timeout: defaultTimeout,
      );
      _globalInjectedScriptKeys.add(key);
      return true;
    });
  }

  // ===== HTTP 捕获模式方法 =====

  /// 开启HTTP请求捕获模式
  ///
  /// 用于两阶段执行：第一阶段捕获JS中的HTTP请求参数
  void startHttpCaptureMode() {
    _httpCaptureMode = true;
    _httpMissingCaptureMode = false;
    _httpResponseCache.clear();
    _startBrowserAwaitReplayCache.clear();
    _pendingHttpRequests.clear();
    AppLogger.instance.debug('[JsEngine] 开启HTTP请求捕获模式');
  }

  /// 关闭HTTP请求捕获模式并返回捕获的请求列表
  List<Map<String, dynamic>> stopHttpCaptureMode() {
    _httpCaptureMode = false;
    final requests = List<Map<String, dynamic>>.from(_pendingHttpRequests);
    _pendingHttpRequests.clear();
    AppLogger.instance.debug(
      '[JsEngine] 关闭HTTP请求捕获模式，捕获 ${requests.length} 个请求',
    );
    return requests;
  }

  /// 开启“缺失请求捕获模式”（用于迭代回放）
  ///
  /// 说明：
  /// - 与 [startHttpCaptureMode] 不同：命中缓存的请求会直接返回缓存响应
  /// - 未命中缓存的请求会被记录，并返回空字符串占位（避免返回 Promise）
  /// - 外部应根据捕获到的请求执行网络请求并 [cacheHttpResponse]，然后重试脚本执行
  void startHttpMissingCaptureMode() {
    _httpMissingCaptureMode = true;
    _httpCaptureMode = false;
    _pendingHttpRequests.clear();
    AppLogger.instance.debug('[JsEngine] 开启缺失请求捕获模式');
  }

  /// 关闭“缺失请求捕获模式”并返回捕获的请求列表
  List<Map<String, dynamic>> stopHttpMissingCaptureMode() {
    _httpMissingCaptureMode = false;
    final requests = List<Map<String, dynamic>>.from(_pendingHttpRequests);
    _pendingHttpRequests.clear();
    AppLogger.instance.debug('[JsEngine] 关闭缺失请求捕获模式，捕获 ${requests.length} 个请求');
    return requests;
  }

  /// 缓存HTTP响应（用于第二阶段执行）
  void cacheHttpResponse(String url, String response) {
    _httpResponseCache[url] = response;
    AppLogger.instance.debug(
      '[JsEngine] 缓存HTTP响应: ${url.length > 50 ? '${url.substring(0, 50)}...' : url} (${response.length} bytes)',
    );
  }

  /// 按完整请求描述缓存HTTP响应，避免同一URL的不同方法/参数互相覆盖。
  void cacheHttpResponseForRequest(
    Map<String, dynamic> request,
    String response,
  ) {
    final key = _httpRequestCacheKey(request);
    _httpResponseCache[key] = response;
    final url = request['url']?.toString() ?? key;
    AppLogger.instance.debug(
      '[JsEngine] 缓存HTTP响应: ${url.length > 50 ? '${url.substring(0, 50)}...' : url} (${response.length} bytes)',
    );
  }

  /// 清除HTTP响应缓存
  void clearHttpCache() {
    _httpResponseCache.clear();
    _startBrowserAwaitReplayCache.clear();
    AppLogger.instance.debug('[JsEngine] 清除HTTP响应缓存');
  }

  /// 清除脚本缓存
  void clearCache() {
    clearHttpCache();
  }

  /// 获取待处理的HTTP请求列表
  List<Map<String, dynamic>> get pendingHttpRequests =>
      List.unmodifiable(_pendingHttpRequests);

  /// 是否处于HTTP捕获模式
  bool get isHttpCaptureMode => _httpCaptureMode;

  /// 获取缓存的HTTP响应
  String? getCachedHttpResponse(String url) {
    return _httpResponseCache[url];
  }

  /// 初始化引擎（兼容旧API）
  ///
  /// JsEngine 在构造时自动初始化，此方法仅为兼容性保留
  Future<void> initialize() async {
    if (!_initialized || _disposed) {
      await _initRuntime();
    }
  }

  /// 为 source 对象注入方法
  ///
  /// 对齐 Android BaseSource 的方法：getVariable, setVariable, getLoginHeader 等
  /// 这些方法通过 sendMessage 调用 JsBridge 实现持久化存储
  void _injectSourceMethods() {
    _runtime!.evaluate('''
      // 为 source 对象添加方法（如果 source 存在）
      if (typeof source !== 'undefined' && source !== null) {
        // 获取 sourceKey（使用 bookSourceUrl 或 sourceUrl）
        var __sourceKey__ = source.bookSourceUrl || source.sourceUrl || source.key || '';

        // 同步缓存字段（由 Dart 侧在执行前注入，避免 sendMessage 返回 Promise 导致脚本类型错误）
        if (typeof source.__variableStore__ !== 'string') {
          source.__variableStore__ = source.variable || '';
        }
        if (typeof source.__loginHeader__ !== 'string') {
          source.__loginHeader__ = '';
        }
        // 登录信息：存储用户在“登录信息”里填写的键值（对齐 Android BaseSource.getLoginInfo/getLoginInfoMap）
        if (typeof source.__loginInfo__ !== 'string') {
          source.__loginInfo__ = '';
        }
        if (typeof source.__loginInfoMap__ !== 'object' || source.__loginInfoMap__ === null) {
          source.__loginInfoMap__ = {};
        }
        if (typeof source.__kv__ !== 'object' || source.__kv__ === null) {
          source.__kv__ = {};
        }

        // getKey: 获取书源唯一标识（对齐 Android BaseSource.getKey()）
        source.getKey = function() {
          return String(__sourceKey__ || '');
        };

        // getVariable: 获取书源变量
        source.getVariable = function() {
          return String(this.__variableStore__ || '');
        };

        // setVariable: 设置书源变量
        source.setVariable = function(value) {
          if (typeof value === 'object') {
            value = JSON.stringify(value);
          }
          this.__variableStore__ = String(value || '');
          // 尝试持久化（异步返回值可能是 Promise，这里不等待，避免影响脚本执行）
          if (typeof sendMessage === 'function') {
            try {
              sendMessage('source_setVariable', JSON.stringify([__sourceKey__, this.__variableStore__]));
            } catch (e) {}
          }
          return this.__variableStore__;
        };

        // getLoginHeader: 获取登录头信息（返回 JSON 字符串）
        source.getLoginHeader = function() {
          return String(this.__loginHeader__ || '');
        };

        // getLoginHeaderMap: 获取登录头信息（返回对象）
        source.getLoginHeaderMap = function() {
          var header = this.getLoginHeader();
          if (!header) return null;
          try {
            return JSON.parse(header);
          } catch (e) {
            return null;
          }
        };

        // putLoginHeader: 保存登录头信息
        source.putLoginHeader = function(header) {
          if (typeof header === 'object') {
            header = JSON.stringify(header);
          }
          this.__loginHeader__ = String(header || '');
          if (typeof sendMessage === 'function') {
            try {
              sendMessage('source_putLoginHeader', JSON.stringify([__sourceKey__, this.__loginHeader__]));
            } catch (e) {}
          }
          return this.__loginHeader__;
        };

        // removeLoginHeader: 清除登录头信息（对齐 Android BaseSource.removeLoginHeader()）
        source.removeLoginHeader = function() {
          this.__loginHeader__ = '';
          if (typeof sendMessage === 'function') {
            try {
              sendMessage('source_putLoginHeader', JSON.stringify([__sourceKey__, '']));
            } catch (e) {}
          }
          return '';
        };

        // getLoginInfo: 获取登录信息（JSON 字符串）
        source.getLoginInfo = function() {
          return String(this.__loginInfo__ || '');
        };

        // putLoginInfo: 保存登录信息（JSON 字符串）
        source.putLoginInfo = function(info) {
          if (typeof info === 'object') {
            try {
              info = JSON.stringify(info);
            } catch (e) {
              info = String(info);
            }
          }
          this.__loginInfo__ = String(info || '');

          // 同步更新 Map 缓存，兼容 .get(key) 访问方式
          var m = {};
          if (this.__loginInfo__) {
            try {
              m = JSON.parse(this.__loginInfo__);
            } catch (e) {
              m = {};
            }
          }
          if (typeof m !== 'object' || m === null) {
            m = {};
          }
          if (typeof m.get !== 'function') {
            try {
              Object.defineProperty(m, 'get', {
                value: function(k) { return this[String(k)]; },
                enumerable: false
              });
            } catch (e) {
              m.get = function(k) { return this[String(k)]; };
            }
          }
          this.__loginInfoMap__ = m;

          // 持久化：复用 source_put 存储，避免新增 bridge 方法
          if (typeof sendMessage === 'function') {
            try {
              sendMessage('source_put', JSON.stringify([__sourceKey__, '__loginInfo__', this.__loginInfo__]));
            } catch (e) {}
          }
          return true;
        };

        // getLoginInfoMap: 获取登录信息（对象）
        // 兼容两种用法：
        // - source.getLoginInfoMap()['key']
        // - source.getLoginInfoMap().get('key')
        source.getLoginInfoMap = function() {
          var m = this.__loginInfoMap__;
          if (typeof m !== 'object' || m === null) {
            m = {};
          }

          // 若尚未解析过，尝试从 __loginInfo__ 解析一次
          if ((Object.keys(m).length === 0 || typeof m.get !== 'function') && this.__loginInfo__) {
            try {
              var parsed = JSON.parse(this.__loginInfo__);
              if (typeof parsed === 'object' && parsed !== null) {
                m = parsed;
              }
            } catch (e) {}
          }

          if (typeof m !== 'object' || m === null) {
            m = {};
          }

          if (typeof m.get !== 'function') {
            try {
              Object.defineProperty(m, 'get', {
                value: function(k) { return this[String(k)]; },
                enumerable: false
              });
            } catch (e) {
              m.get = function(k) { return this[String(k)]; };
            }
          }

          this.__loginInfoMap__ = m;
          return m;
        };

        // put: 保存键值对
        source.put = function(key, value) {
          if (key === null || key === undefined) return '';
          var k = String(key);
          var v = (value === null || value === undefined) ? '' : String(value);
          this.__kv__[k] = v;
          if (typeof sendMessage === 'function') {
            try {
              sendMessage('source_put', JSON.stringify([__sourceKey__, k, v]));
            } catch (e) {}
          }
          return v;
        };

        // get: 获取键值对
        source.get = function(key) {
          if (key === null || key === undefined) return '';
          var k = String(key);
          var cached = this.__kv__[k];
          if (cached !== null && cached !== undefined) {
            return String(cached);
          }
          if (typeof sendMessage === 'function') {
            try {
              var stored = sendMessage('source_get', JSON.stringify([__sourceKey__, k]));
              if (stored !== null && stored !== undefined && typeof stored !== 'object') {
                this.__kv__[k] = String(stored);
                return this.__kv__[k];
              }
            } catch (e) {}
          }
          return '';
        };

        // 将所有 source 方法标记为不可枚举，避免 for...in 遍历时泄漏方法名
        (function() {
          var _methods = ['getKey','getVariable','setVariable','getLoginHeader','getLoginHeaderMap',
            'putLoginHeader','removeLoginHeader','getLoginInfo','putLoginInfo','getLoginInfoMap','put','get'];
          for (var _i = 0; _i < _methods.length; _i++) {
            var _m = _methods[_i];
            if (typeof source[_m] === 'function') {
              Object.defineProperty(source, _m, {
                value: source[_m], enumerable: false, configurable: true, writable: true
              });
            }
          }
        })();
      }
    ''');
  }

  /// 预加载 source 相关的持久化字段到 JS source 对象上
  ///
  /// 背景：
  /// - flutter_js 在 Dart handler 为 async 时，JS 侧 `sendMessage` 返回 Promise
  /// - 许多书源脚本默认认为 `source.getLoginHeader()/getVariable()` 是同步返回字符串，
  ///   若拿到 Promise 会触发 `.split is not a function` 等类型错误，导致规则解析失败
  Future<void> _hydrateSourcePersistentFields(JSContext jsContext) async {
    // 提取 sourceKey
    String sourceKey = jsContext.source?.bookSourceUrl ?? '';
    dynamic sourceVar;
    if (sourceKey.isEmpty) {
      sourceVar =
          jsContext.initialVariables?['source'] ??
          jsContext.variables['source'];
      if (sourceVar is Map) {
        sourceKey =
            (sourceVar['bookSourceUrl'] ??
                    sourceVar['sourceUrl'] ??
                    sourceVar['key'] ??
                    '')
                .toString();
      }
    }

    if (sourceKey.isEmpty) {
      return;
    }

    // 从持久化缓存读取（可能为空）
    String variableStore = '';
    String loginHeader = '';
    String loginInfo = '';
    try {
      final dynamic loaded = await _jsBridge.handleCall('source_getVariable', [
        sourceKey,
      ]);
      variableStore = loaded?.toString() ?? '';
    } catch (_) {}
    try {
      final dynamic loaded = await _jsBridge.handleCall(
        'source_getLoginHeader',
        [sourceKey],
      );
      loginHeader = loaded?.toString() ?? '';
    } catch (_) {}
    try {
      // 登录信息：复用 BaseSource.put/get 的变量存储（v_{sourceKey}__loginInfo__）
      final dynamic loaded = await _jsBridge.handleCall('source_get', [
        sourceKey,
        '__loginInfo__',
      ]);
      loginInfo = loaded?.toString() ?? '';
    } catch (_) {}

    // 回退：如果缓存为空，尝试使用书源自身携带的 variable 字段
    if (variableStore.isEmpty && sourceVar is Map) {
      variableStore = sourceVar['variable']?.toString() ?? '';
    }

    // 注入到 JS source 对象（同步字段）
    _runtime!.evaluate('''
      if (typeof source !== 'undefined' && source !== null) {
        source.__sourceKey__ = ${jsonEncode(sourceKey)};
        source.__variableStore__ = ${jsonEncode(variableStore)};
        source.__loginHeader__ = ${jsonEncode(loginHeader)};
        source.__loginInfo__ = ${jsonEncode(loginInfo)};
        try {
          source.__loginInfoMap__ = source.__loginInfo__ ? JSON.parse(source.__loginInfo__) : {};
        } catch (e) {
          source.__loginInfoMap__ = {};
        }
        if (typeof source.__loginInfoMap__ !== 'object' || source.__loginInfoMap__ === null) {
          source.__loginInfoMap__ = {};
        }
        if (typeof source.__loginInfoMap__.get !== 'function') {
          try {
            Object.defineProperty(source.__loginInfoMap__, 'get', {
              value: function(k) { return this[String(k)]; },
              enumerable: false
            });
          } catch (e) {
            source.__loginInfoMap__.get = function(k) { return this[String(k)]; };
          }
        }
        if (typeof source.__kv__ !== 'object' || source.__kv__ === null) {
          source.__kv__ = {};
        }
      }
    ''');
  }

  Future<void> _setupEnvironment() async {
    try {
      // Basic console polyfill
      final consoleSetupResult = _runtime!.evaluate('''
        var console = {
          log: function() {},
          error: function() {},
          warn: function() {},
          info: function() {},
          debug: function() {}
        };
      ''');
      _convertJsResult(consoleSetupResult);

      if (_disableNativeJsTimers) {
        // flutter_js 的 JavaScriptCore 运行时会把 setTimeout 映射到原生 Timer。
        // 在长时间搜索里，这些跨书源残留定时器会持续回调 evaluate()，
        // 最近几轮 macOS crash report 正好落在 JSRunLoopTimer / Heap Helper Thread。
        // 改成“立即执行/不保留回调”，避免把定时器状态长期留在共享 runtime 中。
        final timerGuardSetupResult = _runtime!.evaluate(r'''
          (function() {
            if (typeof globalThis === 'undefined') {
              return;
            }
            if (globalThis.__LEGADO_E2E_TIMER_GUARD_INSTALLED__ === true) {
              return;
            }

            var __legadoE2eTimerId__ = 0;

            function __runLegadoE2eTimer__(callback) {
              try {
                if (typeof callback === 'function') {
                  return callback();
                }
                if (typeof callback === 'string' && callback.trim()) {
                  return Function(String(callback))();
                }
              } catch (e) {
                try {
                  console.warn('[LEGADO_E2E_TIMER_GUARD] ' + e);
                } catch (_) {}
              }
              return null;
            }

            globalThis.setTimeout = function(callback, delay) {
              __legadoE2eTimerId__ += 1;
              __runLegadoE2eTimer__(callback);
              return __legadoE2eTimerId__;
            };

            globalThis.clearTimeout = function(id) {
              return id;
            };

            globalThis.setInterval = function(callback, delay) {
              __legadoE2eTimerId__ += 1;
              __runLegadoE2eTimer__(callback);
              return __legadoE2eTimerId__;
            };

            globalThis.clearInterval = function(id) {
              return id;
            };

            if (typeof __NATIVE_FLUTTER_JS__setTimeoutCallbacks === 'object' &&
                __NATIVE_FLUTTER_JS__setTimeoutCallbacks !== null) {
              for (var __timerKey__ in __NATIVE_FLUTTER_JS__setTimeoutCallbacks) {
                delete __NATIVE_FLUTTER_JS__setTimeoutCallbacks[__timerKey__];
              }
            }

            globalThis.__LEGADO_E2E_TIMER_GUARD_INSTALLED__ = true;
          })();
        ''');
        _convertJsResult(timerGuardSetupResult);
      }

      // Register JsBridge methods - Network APIs
      _runtime!.onMessage('ajax', (dynamic args) {
        // HTTP 捕获模式：只记录请求参数，不实际发起网络请求
        if (_httpCaptureMode) {
          final request = _parseAjaxRequest(args);
          if (_requestUrl(request).isNotEmpty) {
            _pendingHttpRequests.add(request);
          }
          // 返回空字符串占位：第一阶段仅用于捕获请求，允许脚本后续解析失败
          return '';
        }

        // 二阶段执行：优先使用缓存响应
        final request = _parseAjaxRequest(args);
        final cached = _cachedHttpResponseForRequest(request);
        if (cached != null) {
          return cached;
        }

        // 缺失请求捕获模式：记录未命中缓存的请求，返回空字符串占位（避免返回 Promise）
        if (_httpMissingCaptureMode) {
          if (_requestUrl(request).isNotEmpty) {
            _pendingHttpRequests.add(request);
          }
          return '';
        }

        // 正常模式：直接走桥接网络请求
        return _jsBridge.handleCall('ajax', args);
      });

      _runtime!.onMessage('get', (dynamic args) {
        final request = _parseHttpMethodRequest('GET', args);
        if (_httpCaptureMode) {
          if (_requestUrl(request).isNotEmpty) {
            _pendingHttpRequests.add(request);
          }
          return '';
        }
        final cached = _cachedHttpResponseForRequest(request);
        if (cached != null) {
          return cached;
        }
        if (_httpMissingCaptureMode) {
          if (_requestUrl(request).isNotEmpty) {
            _pendingHttpRequests.add(request);
          }
          return '';
        }
        return _jsBridge.handleCall('get', args);
      });

      _runtime!.onMessage('post', (dynamic args) {
        final request = _parseHttpMethodRequest('POST', args);
        if (_httpCaptureMode) {
          if (_requestUrl(request).isNotEmpty) {
            _pendingHttpRequests.add(request);
          }
          return '';
        }
        final cached = _cachedHttpResponseForRequest(request);
        if (cached != null) {
          return cached;
        }
        if (_httpMissingCaptureMode) {
          if (_requestUrl(request).isNotEmpty) {
            _pendingHttpRequests.add(request);
          }
          return '';
        }
        return _jsBridge.handleCall('post', args);
      });

      _runtime!.onMessage('put', (dynamic args) async {
        return await _jsBridge.handleCall('put', args);
      });

      _runtime!.onMessage('head', (dynamic args) async {
        return await _jsBridge.handleCall('head', args);
      });

      _runtime!.onMessage('ajaxAll', (dynamic args) async {
        return await _jsBridge.handleCall('ajaxAll', args);
      });

      // Register JsBridge methods - Encoding/Decoding APIs
      // 这些方法需要同步返回值，否则 JS 侧会拿到 undefined
      _runtime!.onMessage('md5', (dynamic args) {
        return _jsBridge.handleCallSync('md5', args);
      });

      _runtime!.onMessage('base64Encode', (dynamic args) {
        return _jsBridge.handleCallSync('base64Encode', args);
      });

      _runtime!.onMessage('base64Decode', (dynamic args) {
        return _jsBridge.handleCallSync('base64Decode', args);
      });

      _runtime!.onMessage('urlEncode', (dynamic args) {
        return _jsBridge.handleCallSync('urlEncode', args);
      });

      _runtime!.onMessage('urlDecode', (dynamic args) {
        return _jsBridge.handleCallSync('urlDecode', args);
      });

      _runtime!.onMessage('htmlDecode', (dynamic args) {
        return _jsBridge.handleCallSync('htmlDecode', args);
      });

      _runtime!.onMessage('htmlEncode', (dynamic args) {
        return _jsBridge.handleCallSync('htmlEncode', args);
      });

      // Register JsBridge methods - Extended Encoding APIs (对齐 legado Android)
      _runtime!.onMessage('md5Encode16', (dynamic args) {
        return _jsBridge.handleCallSync('md5Encode16', args);
      });

      _runtime!.onMessage('hexEncode', (dynamic args) {
        return _jsBridge.handleCallSync('hexEncode', args);
      });

      _runtime!.onMessage('hexDecode', (dynamic args) {
        return _jsBridge.handleCallSync('hexDecode', args);
      });

      _runtime!.onMessage('hexDecodeToByteArray', (dynamic args) {
        return _jsBridge.handleCallSync('hexDecodeToByteArray', args);
      });

      _runtime!.onMessage('base64DecodeToByteArray', (dynamic args) {
        return _jsBridge.handleCallSync('base64DecodeToByteArray', args);
      });

      _runtime!.onMessage('strToBytes', (dynamic args) {
        return _jsBridge.handleCallSync('strToBytes', args);
      });

      _runtime!.onMessage('bytesToStr', (dynamic args) {
        return _jsBridge.handleCallSync('bytesToStr', args);
      });

      // Register JsBridge methods - Encoding Detection APIs
      _runtime!.onMessage('getEncode', (dynamic args) {
        return _jsBridge.handleCallSync('getEncode', args);
      });

      _runtime!.onMessage('getHtmlEncode', (dynamic args) {
        return _jsBridge.handleCallSync('getHtmlEncode', args);
      });

      // Register JsBridge methods - Utility APIs
      _runtime!.onMessage('sleep', (dynamic args) async {
        return await _jsBridge.handleCall('sleep', args);
      });

      _runtime!.onMessage('now', (dynamic args) {
        return _jsBridge.handleCallSync('now', args);
      });

      _runtime!.onMessage('randomUUID', (dynamic args) {
        return _jsBridge.handleCallSync('randomUUID', args);
      });

      _runtime!.onMessage('randomInt', (dynamic args) {
        return _jsBridge.handleCallSync('randomInt', args);
      });

      _runtime!.onMessage('randomDouble', (dynamic args) {
        return _jsBridge.handleCallSync('randomDouble', args);
      });

      // Register JsBridge methods - Cookie APIs
      // 注意：JavaScriptCore 下 sendMessage 返回值是同步的，若 Dart 侧返回 Future 会变成 undefined
      // 因此 Cookie 相关方法必须同步返回（内部持久化可异步进行）
      _runtime!.onMessage('getCookie', (dynamic args) {
        return _jsBridge.handleCallSync('getCookie', args);
      });

      _runtime!.onMessage('setCookie', (dynamic args) {
        return _jsBridge.handleCallSync('setCookie', args);
      });

      _runtime!.onMessage('removeCookie', (dynamic args) {
        return _jsBridge.handleCallSync('removeCookie', args);
      });

      // Register JsBridge methods - Cache/File APIs
      _runtime!.onMessage('cacheFile', (dynamic args) async {
        return await _jsBridge.handleCall('cacheFile', args);
      });

      _runtime!.onMessage('downloadFile', (dynamic args) async {
        return await _jsBridge.handleCall('downloadFile', args);
      });
      _runtime!.onMessage('importScript', (dynamic args) async {
        return await _jsBridge.handleCall('importScript', args);
      });

      // Register JsBridge methods - WebView APIs
      _runtime!.onMessage('webView', (dynamic args) async {
        return await _jsBridge.handleCall('webView', args);
      });

      _runtime!.onMessage('webViewGetSource', (dynamic args) async {
        return await _jsBridge.handleCall('webViewGetSource', args);
      });

      _runtime!.onMessage('webViewGetOverrideUrl', (dynamic args) async {
        return await _jsBridge.handleCall('webViewGetOverrideUrl', args);
      });

      _runtime!.onMessage('startBrowser', (dynamic args) async {
        return await _jsBridge.handleCall('startBrowser', args);
      });

      _runtime!.onMessage('startBrowserAwait', (dynamic args) async {
        final key = '${_jsBridge.allowInteractiveLogin}:${jsonEncode(args)}';
        if (_startBrowserAwaitReplayCache.containsKey(key)) {
          return _startBrowserAwaitReplayCache[key];
        }
        final response = await _jsBridge.handleCall('startBrowserAwait', args);
        if (_httpCaptureMode || _httpMissingCaptureMode) {
          _startBrowserAwaitReplayCache[key] = response;
        }
        return response;
      });

      // Register JsBridge methods - Crypto APIs (对齐 legado Android)
      _runtime!.onMessage('createSymmetricCrypto', (dynamic args) {
        return _jsBridge.handleCallSync('createSymmetricCrypto', args);
      });

      _runtime!.onMessage('symmetricEncrypt', (dynamic args) {
        return _jsBridge.handleCallSync('symmetricEncrypt', args);
      });

      _runtime!.onMessage('symmetricDecrypt', (dynamic args) {
        return _jsBridge.handleCallSync('symmetricDecrypt', args);
      });

      _runtime!.onMessage('digestHex', (dynamic args) {
        return _jsBridge.handleCallSync('digestHex', args);
      });

      _runtime!.onMessage('digestBase64Str', (dynamic args) {
        return _jsBridge.handleCallSync('digestBase64Str', args);
      });

      _runtime!.onMessage('HMacHex', (dynamic args) {
        return _jsBridge.handleCallSync('HMacHex', args);
      });

      _runtime!.onMessage('HMacBase64', (dynamic args) {
        return _jsBridge.handleCallSync('HMacBase64', args);
      });

      _runtime!.onMessage('aesBase64DecodeToString', (dynamic args) {
        return _jsBridge.handleCallSync('aesBase64DecodeToString', args);
      });

      _runtime!.onMessage('desEncodeToBase64String', (dynamic args) {
        return _jsBridge.handleCallSync('desEncodeToBase64String', args);
      });

      // Register JsBridge methods - Asymmetric Crypto APIs (对齐 legado Android)
      _runtime!.onMessage('createAsymmetricCrypto', (dynamic args) {
        return _jsBridge.handleCallSync('createAsymmetricCrypto', args);
      });

      _runtime!.onMessage('asymmetricEncrypt', (dynamic args) {
        return _jsBridge.handleCallSync('asymmetricEncrypt', args);
      });

      _runtime!.onMessage('asymmetricDecrypt', (dynamic args) {
        return _jsBridge.handleCallSync('asymmetricDecrypt', args);
      });

      _runtime!.onMessage('createSign', (dynamic args) {
        return _jsBridge.handleCallSync('createSign', args);
      });

      _runtime!.onMessage('sign', (dynamic args) {
        return _jsBridge.handleCallSync('sign', args);
      });

      _runtime!.onMessage('verifySign', (dynamic args) {
        return _jsBridge.handleCallSync('verifySign', args);
      });

      // Chapter metadata helpers
      _runtime!.onMessage('timeFormat', (dynamic args) {
        return _jsBridge.handleCallSync('timeFormat', args);
      });

      _runtime!.onMessage('timeFormatUTC', (dynamic args) {
        return _jsBridge.handleCallSync('timeFormatUTC', args);
      });

      _runtime!.onMessage('toNumChapter', (dynamic args) {
        return _jsBridge.handleCallSync('toNumChapter', args);
      });

      // Register JsBridge methods - Chinese Conversion APIs (繁简转换)
      _runtime!.onMessage('t2s', (dynamic args) {
        return _jsBridge.handleCallSync('t2s', args);
      });

      _runtime!.onMessage('s2t', (dynamic args) {
        return _jsBridge.handleCallSync('s2t', args);
      });

      // Register JsBridge methods - Java Variable Bridge APIs (对齐原版 Legado 架构)
      _runtime!.onMessage('java_get', (dynamic args) {
        return _jsBridge.handleCallSync('java_get', args);
      });

      _runtime!.onMessage('java_put', (dynamic args) {
        return _jsBridge.handleCallSync('java_put', args);
      });

      // Register JsBridge methods - AnalyzeRule APIs (供 JS 模板调用)
      _runtime!.onMessage('java.getString', (dynamic args) {
        return _jsBridge.handleCallSync('java.getString', args);
      });

      _runtime!.onMessage('java.getStringList', (dynamic args) {
        return _jsBridge.handleCallSync('java.getStringList', args);
      });

      _runtime!.onMessage('java.getElement', (dynamic args) {
        return jsonEncode(_jsBridge.handleCallSync('java.getElement', args));
      });

      // Register JsBridge methods - Source Variable APIs (书源变量)
      _runtime!.onMessage('source_getVariable', (dynamic args) {
        return _jsBridge.handleCallSync('source_getVariable', args);
      });

      _runtime!.onMessage('source_setVariable', (dynamic args) {
        return _jsBridge.handleCallSync('source_setVariable', args);
      });

      _runtime!.onMessage('source_getLoginHeader', (dynamic args) {
        return _jsBridge.handleCallSync('source_getLoginHeader', args);
      });

      _runtime!.onMessage('source_putLoginHeader', (dynamic args) {
        return _jsBridge.handleCallSync('source_putLoginHeader', args);
      });

      _runtime!.onMessage('source_put', (dynamic args) {
        return _jsBridge.handleCallSync('source_put', args);
      });

      _runtime!.onMessage('source_get', (dynamic args) {
        return _jsBridge.handleCallSync('source_get', args);
      });

      // Register JsBridge methods - getElements (对齐 legado Android java.getElements)
      // 必须同步返回：否则 JS 侧会拿到 Promise/undefined，导致 JSON.parse 失败
      _runtime!.onMessage('getElements', (dynamic args) {
        return _jsBridge.handleCallSync('getElements', args);
      });

      // Inject java.* namespace for Legado compatibility
      final legacyRuntimeScript = '''
        // java.put/java.get 的轻量级存储（对齐 legado Android 常见用法）
        var __javaStorage__ = (typeof __javaStorage__ !== 'undefined' && __javaStorage__) ? __javaStorage__ : {};
        var java = (typeof globalThis !== 'undefined' &&
                globalThis.java &&
                typeof globalThis.java === 'object')
            ? globalThis.java
            : ((typeof java !== 'undefined' &&
                        java !== null &&
                        typeof java === 'object')
                    ? java
                    : {});
        if (typeof globalThis !== 'undefined') {
          globalThis.java = java;
        }
        var __legacyCacheStore__ = (typeof globalThis !== 'undefined' &&
                globalThis.__legacyCacheStore__ &&
                typeof globalThis.__legacyCacheStore__ === 'object')
            ? globalThis.__legacyCacheStore__
            : {};
        if (typeof globalThis !== 'undefined') {
          globalThis.__legacyCacheStore__ = __legacyCacheStore__;
        }
        var __legacyMemoryCacheStore__ =
            (typeof globalThis !== 'undefined' &&
                    globalThis.__legacyMemoryCacheStore__ &&
                    typeof globalThis.__legacyMemoryCacheStore__ === 'object')
                ? globalThis.__legacyMemoryCacheStore__
                : {};
        if (typeof globalThis !== 'undefined') {
          globalThis.__legacyMemoryCacheStore__ = __legacyMemoryCacheStore__;
        }

        function __isUrlLike__(value) {
          if (typeof value !== 'string') return false;
          // scheme:xxx（包含 http/https/data 等）
          if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(value)) return true;
          // 协议相对或根路径
          if (value.length >= 2 && value.substring(0, 2) === '//') return true;
          if (value.length >= 1 && value.charAt(0) === '/') return true;
          // 典型 URL 特征：包含路径/查询/片段
          if (value.indexOf('/') >= 0 || value.indexOf('?') >= 0 || value.indexOf('#') >= 0) return true;
          return false;
        }

        function __normalizeConnectUrl__(value) {
          if (value === null || value === undefined) return '';
          var text = String(value).trim();
          if (!text) return '';
          if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\\/\\/[^/?#]+\\/?\$/.test(text)) {
            return text.charAt(text.length - 1) === '/' ? text : text + '/';
          }
          return text;
        }

        function __createConnectShim__(value) {
          var normalizedUrl = __normalizeConnectUrl__(value);
          var emptyHeaders = {
            get: function() { return ''; }
          };

          function createNode() {
            return {
              raw: function() { return this; },
              request: function() { return this; },
              response: function() { return this; },
              execute: function() { return this; },
              get: function() { return this; },
              post: function() { return this; },
              url: function() { return normalizedUrl; },
              body: function() { return ''; },
              text: function() { return ''; },
              header: function() { return ''; },
              headers: function() { return emptyHeaders; },
              statusCode: function() { return 200; },
              status: function() { return 200; },
              code: function() { return 200; }
            };
          }

          return createNode();
        }

        // StrResponse 兼容包装：对齐部分书源中 `java.get(...).body()` 的写法
        function __wrapStrResponse__(resp) {
          if (!resp || typeof resp !== 'object') return resp;
          // 已经是方法形式则直接返回
          if (typeof resp.body === 'function') return resp;

          // 保留原字段
          resp.bodyStr = resp.body;
          resp.urlStr = resp.url;
          resp.headersMap = resp.headers;
          resp.status = resp.statusCode;

          Object.defineProperty(resp, 'body', {
            value: function() {
              return resp.bodyStr === null || resp.bodyStr === undefined ? '' : String(resp.bodyStr);
            },
            enumerable: false, configurable: true, writable: true,
          });
          Object.defineProperty(resp, 'url', {
            value: function() {
              return resp.urlStr === null || resp.urlStr === undefined ? '' : String(resp.urlStr);
            },
            enumerable: false, configurable: true, writable: true,
          });
          Object.defineProperty(resp, 'headers', {
            value: function() { return resp.headersMap || {}; },
            enumerable: false, configurable: true, writable: true,
          });
          Object.defineProperty(resp, 'statusCode', {
            value: function() { return resp.status || 0; },
            enumerable: false, configurable: true, writable: true,
          });

          return resp;
        }

        // 兼容 legado Android 的 java.getStringList/java.getElements 返回值
        function __wrapJavaList__(input) {
          var arr;
          if (!input) {
            arr = [];
          } else if (Array.isArray(input)) {
            arr = input;
          } else if (typeof input.toArray === 'function') {
            arr = input.toArray();
          } else {
            arr = [input];
          }

          if (arr.__isJavaListWrapper) {
            return arr;
          }

          Object.defineProperty(arr, '__isJavaListWrapper', {
            value: true,
            enumerable: false,
            configurable: false,
            writable: false,
          });

          Object.defineProperty(arr, 'size', {
            value: function() { return this.length; },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'isEmpty', {
            value: function() { return this.length === 0; },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'get', {
            value: function(index) {
              var idx = Number(index);
              if (isNaN(idx)) return undefined;
              if (idx < 0) idx = this.length + idx;
              return this[idx];
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'set', {
            value: function(index, value) {
              var idx = Number(index);
              if (isNaN(idx)) return undefined;
              if (idx < 0) idx = this.length + idx;
              if (idx < 0) return undefined;
              this[idx] = value;
              return value;
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'toArray', {
            value: function() { return Array.prototype.slice.call(this); },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'add', {
            value: function(value) { this.push(value); return true; },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'addAll', {
            value: function(values) {
              if (!values) return this;
              var iterable = values;
              if (typeof values.toArray === 'function') {
                iterable = values.toArray();
              }
              if (!Array.isArray(iterable)) {
                iterable = [iterable];
              }
              for (var i = 0; i < iterable.length; i++) {
                this.push(iterable[i]);
              }
              return this;
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'remove', {
            value: function(arg) {
              var idx = Number(arg);
              if (!isNaN(idx)) {
                if (idx < 0) idx = this.length + idx;
                if (idx >= 0 && idx < this.length) {
                  return this.splice(idx, 1)[0];
                }
              }
              idx = this.indexOf(arg);
              if (idx >= 0) {
                return this.splice(idx, 1)[0];
              }
              return undefined;
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'clear', {
            value: function() { this.length = 0; },
            enumerable: false, configurable: true, writable: true,
          });

          return arr;
        }

        java.connect = java.connect || function(url) {
          return __createConnectShim__(url);
        };

        var getimg = (typeof globalThis !== 'undefined' && globalThis.getimg)
            ? globalThis.getimg
            : function(input) {
          var raw = input === null || input === undefined ? '' : String(input).trim();
          if (!raw) return '';

          var baseHint = '';
          try {
            if (typeof source !== 'undefined' && source) {
              if (typeof source.getKey === 'function') {
                baseHint = String(source.getKey() || '');
              } else if (source.bookSourceUrl || source.sourceUrl || source.key) {
                baseHint = String(source.bookSourceUrl || source.sourceUrl || source.key || '');
              }
            }
          } catch (e) {}
          if (!baseHint && typeof baseUrl !== 'undefined' && baseUrl) {
            baseHint = String(baseUrl);
          }

          baseHint = baseHint.replace(/#.*\$/, '');
          var originMatch = baseHint.match(/^(https?:\\/\\/[^/?#]+)/);
          var origin = originMatch ? originMatch[1] : '';

          var resolved = raw;
          if (!/^https?:\\/\\//.test(resolved) && origin) {
            resolved = resolved.charAt(0) === '/'
                ? origin + resolved
                : origin + '/' + resolved.replace(/^\\/+/, '');
          }

          var match = resolved.match(
            /^(https?:\\/\\/[^/?#]+)\\/book\\/(\\d+)\\/?(?:\$|[?#])/,
          );
          if (!match) {
            match = resolved.match(
              /^(https?:\\/\\/[^/?#]+)\\/book\\/(\\d+)\\/[^/?#]*(?:\$|[?#])/,
            );
          }

          if (match) {
            var bookId = match[2];
            var folder = String(Math.floor(parseInt(bookId, 10) / 1000));
            return match[1] + '/images/' + folder + '/' + bookId + '/' + bookId + 's.jpg';
          }

          return resolved;
        };
        if (typeof globalThis !== 'undefined') {
          globalThis.getimg = getimg;
        }
        java.getimg = java.getimg || getimg;

        // String.contains 兼容：部分书源脚本沿用 Java/Kotlin 的 contains 写法
        if (typeof String.prototype.contains !== 'function') {
          String.prototype.contains = function(search, start) {
            if (search instanceof RegExp) {
              throw new TypeError('first argument must not be a RegExp');
            }
            return this.indexOf(String(search), start || 0) !== -1;
          };
        }

        // 将 JS 值尽量“解包”为 HTML 字符串（用于选择器解析）
        function __unwrapHtml__(value) {
          if (value === null || value === undefined) return '';
          if (typeof value === 'string') return value;
          if (Array.isArray(value)) {
            var parts = [];
            for (var i = 0; i < value.length; i++) {
              var s = __unwrapHtml__(value[i]);
              if (s) parts.push(s);
            }
            return parts.join('\\n');
          }
          if (typeof value === 'object') {
            // JsElement
            if (typeof value.outerHtml === 'function') return value.outerHtml();
            if (typeof value.html === 'function') return value.html();
            // 元素数据 Map
            if (typeof value.html === 'string') return value.html;
            if (typeof value._html === 'string') return value._html;
          }
          try {
            return String(value);
          } catch (e) {
            return '';
          }
        }

        // Elements 兼容包装：在 __wrapJavaList__ 基础上补齐 Jsoup Elements 常用方法
        function __wrapJsElements__(input, tree, prefix) {
          var arr = __wrapJavaList__(input);
          if (arr.__isElementsWrapper) return arr;

          try {
            Object.defineProperty(arr, '__isElementsWrapper', {
              value: true,
              enumerable: false,
              configurable: false,
              writable: false,
            });
          } catch (e) {
            arr.__isElementsWrapper = true;
          }

          // 自动把“元素数据对象”包装成 JsElement
          for (var i = 0; i < arr.length; i++) {
            var item = arr[i];
            if (!item) continue;
            if (typeof JsElement === 'function' && item instanceof JsElement) continue;
            if (typeof item === 'object' && typeof item.html === 'string') {
              try {
                if (typeof item.path === 'string' && !tree) tree = {};
                arr[i] = new JsElement(item, tree, prefix);
              } catch (e) {}
            }
          }

          Object.defineProperty(arr, 'select', {
            value: function(rule) {
              var merged = [];
              var seen = new Map();
              for (var i = 0; i < this.length; i++) {
                var el = this[i];
                if (!el || typeof el.select !== 'function') continue;
                var sub = el.select(rule);
                for (var j = 0; j < sub.length; j++) {
                  var match = sub[j];
                  if (match._tree) {
                    var paths = seen.get(match._tree);
                    if (!paths) {
                      paths = new Set();
                      seen.set(match._tree, paths);
                    }
                    if (paths.has(match._path)) continue;
                    paths.add(match._path);
                  }
                  merged.push(match);
                }
              }
              return __wrapJsElements__(merged);
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'text', {
            value: function() {
              var text = '';
              for (var i = 0; i < this.length; i++) {
                var el = this[i];
                if (!el) continue;
                if (text) text += ' ';
                text += typeof el.text === 'function' ? el.text() : String(el);
              }
              return text;
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'outerHtml', {
            value: function() {
              var parts = [];
              for (var i = 0; i < this.length; i++) {
                var el = this[i];
                if (!el) continue;
                if (typeof el.outerHtml === 'function') parts.push(el.outerHtml());
                else if (typeof el.html === 'function') parts.push(el.html());
                else parts.push(String(el));
              }
              return parts.join('\\n');
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'html', {
            value: function() { return this.outerHtml(); },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'attr', {
            value: function(name) {
              for (var i = 0; i < this.length; i++) {
                var el = this[i];
                if (el && typeof el.hasAttr === 'function' && el.hasAttr(name)) {
                  return el.attr(name);
                }
              }
              return '';
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'hasClass', {
            value: function(className) {
              for (var i = 0; i < this.length; i++) {
                var el = this[i];
                if (el && typeof el.hasClass === 'function' && el.hasClass(className)) return true;
              }
              return false;
            },
            enumerable: false, configurable: true, writable: true,
          });

          Object.defineProperty(arr, 'first', {
            value: function() {
              return this.length ? ((typeof this.get === 'function') ? this.get(0) : this[0]) : null;
            },
            enumerable: false, configurable: true, writable: true,
          });

          // 兼容：RegExp.test(Elements) / String(Elements)
          Object.defineProperty(arr, 'toString', {
            value: function() { return this.outerHtml(); },
            enumerable: false, configurable: true, writable: true,
          });

          return arr;
        }

        // result 兼容包装：把 Dart 注入的元素数据 Map/List 自动转为 JsElement/Elements
        function __wrapJsoupResult__(value) {
          if (value === null || value === undefined) return value;
          try {
            if (typeof JsElement === 'function' && value instanceof JsElement) return value;
          } catch (e) {}

          if (Array.isArray(value)) {
            // 已经是 wrapper
            if (value.__isElementsWrapper) return value;
            // 元素数据数组
            if (value.length === 0) return __wrapJsElements__([]);
            var first = value[0];
            try {
              if (typeof JsElement === 'function' && first instanceof JsElement) {
                return __wrapJsElements__(value);
              }
            } catch (e) {}
            if (first && typeof first === 'object' && typeof first.html === 'string') {
              return __wrapJsElements__(value);
            }
            return value;
          }

          if (typeof value === 'object') {
            // 元素数据对象
            if (typeof value.html === 'string') {
              var h = String(value.html).replace(/^\\s+/, '');
              if (h && h.charAt(0) === '<') {
                try {
                  return new JsElement(value);
                } catch (e) {
                  return value;
                }
              }
            }
          }

          return value;
        }

        // Jsoup.parse 兼容：org.jsoup.Jsoup.parse(html).select(css)
        function JsDocument(html) {
          this._html = html || '';
        }
        JsDocument.prototype.html = function() {
          return this._html;
        };
        JsDocument.prototype.outerHtml = function() {
          return this._html;
        };
        JsDocument.prototype.text = function() {
          try {
            return this.select('body').text();
          } catch (e) {
            return '';
          }
        };
        JsDocument.prototype.select = function(rule) {
          if (!rule || !this._html) return __wrapJsElements__([]);
          try {
            var jsonStr = sendMessage('getElements', JSON.stringify([this._html, rule, 'css']));
            if (!jsonStr) return __wrapJsElements__([]);
            var elements = JSON.parse(jsonStr);
            if (!Array.isArray(elements)) return __wrapJsElements__([]);
            return __wrapJsElements__(elements);
          } catch (e) {
            return __wrapJsElements__([]);
          }
        };

        // org.jsoup.Jsoup 命名空间（兼容书源常见写法）
        var org = (typeof org !== 'undefined' && org) ? org : {};
        org.jsoup = org.jsoup || {};
        org.jsoup.Jsoup = org.jsoup.Jsoup || {};
        org.jsoup.Jsoup.parse = function(input) {
          var html = '';
          if (input === null || input === undefined) {
            html = '';
          } else if (typeof input === 'string') {
            html = input;
          } else if (typeof input.body === 'function') {
            html = input.body();
          } else {
            html = __unwrapHtml__(input);
          }
          return new JsDocument(html);
        };

        java = Object.assign(java, {
          ajax: function() {
            return sendMessage('ajax', JSON.stringify(Array.prototype.slice.call(arguments)));
          },
          // HTTP 方法（内部命名，供 get/put 重载调用）
          __httpGet: function(url) {
            return __wrapStrResponse__(JSON.parse(sendMessage('get', JSON.stringify([url]))));
          },
          __httpPost: function(url, body, headers) {
            return __wrapStrResponse__(
              JSON.parse(sendMessage('post', JSON.stringify([url, body, headers]))),
            );
          },
          __httpPut: function(url, body, headers) {
            return __wrapStrResponse__(
              JSON.parse(sendMessage('put', JSON.stringify([url, body, headers]))),
            );
          },
          __httpHead: function(url) {
            return __wrapStrResponse__(JSON.parse(sendMessage('head', JSON.stringify([url]))));
          },
          // get: 1参且非URL → 取存储；否则 → HTTP GET
          get: function(arg1) {
            if (arguments.length === 1 && typeof arg1 === 'string' && !__isUrlLike__(arg1)) {
              return __javaStorage__[String(arg1)] || '';
            }
            return this.__httpGet(arg1);
          },
          // post: 始终按 HTTP POST 处理（与书源常见用法一致）
          post: function(url, body, headers) {
            return this.__httpPost(url, body, headers);
          },
          // put: 2参且非URL → 存储；否则 → HTTP PUT
          put: function(arg1, arg2, arg3) {
            if (arguments.length === 2 && typeof arg1 === 'string' && !__isUrlLike__(arg1)) {
              var k = String(arg1);
              var v = (arg2 === null || arg2 === undefined) ? '' : String(arg2);
              __javaStorage__[k] = v;
              return v;
            }
            return this.__httpPut(arg1, arg2, arg3);
          },
          head: function(url) {
            return this.__httpHead(url);
          },
          ajaxAll: function(urls) {
            var arr = JSON.parse(sendMessage('ajaxAll', JSON.stringify([urls])));
            if (!Array.isArray(arr)) return arr;
            for (var i = 0; i < arr.length; i++) {
              arr[i] = __wrapStrResponse__(arr[i]);
            }
            return __wrapJavaList__(arr);
          },
          md5: function(str) {
            return sendMessage('md5', JSON.stringify([str]));
          },
          base64Encode: function(str) {
            return sendMessage('base64Encode', JSON.stringify([str]));
          },
          base64Decode: function(str) {
            return sendMessage('base64Decode', JSON.stringify([str]));
          },
          urlEncode: function(str) {
            return sendMessage('urlEncode', JSON.stringify([str]));
          },
          urlDecode: function(str) {
            return sendMessage('urlDecode', JSON.stringify([str]));
          },
          htmlDecode: function(str) {
            return sendMessage('htmlDecode', JSON.stringify([str]));
          },
          htmlEncode: function(str) {
            return sendMessage('htmlEncode', JSON.stringify([str]));
          },
          // Extended encoding methods (对齐 legado Android)
          md5Encode: function(str) {
            return sendMessage('md5', JSON.stringify([str]));
          },
          md5Encode16: function(str) {
            return sendMessage('md5Encode16', JSON.stringify([str]));
          },
          hexEncode: function(str) {
            return sendMessage('hexEncode', JSON.stringify([str]));
          },
          hexEncodeToString: function(str) {
            return sendMessage('hexEncode', JSON.stringify([str]));
          },
          hexDecode: function(hex) {
            return sendMessage('hexDecode', JSON.stringify([hex]));
          },
          hexDecodeToString: function(hex) {
            return sendMessage('hexDecode', JSON.stringify([hex]));
          },
          hexDecodeToByteArray: function(hex) {
            return JSON.parse(sendMessage('hexDecodeToByteArray', JSON.stringify([hex])));
          },
          base64DecodeToByteArray: function(str) {
            return JSON.parse(sendMessage('base64DecodeToByteArray', JSON.stringify([str])));
          },
          strToBytes: function(str, charset) {
            return JSON.parse(sendMessage('strToBytes', JSON.stringify([str, charset])));
          },
          bytesToStr: function(bytes, charset) {
            var bytesArg = Array.isArray(bytes) ? JSON.stringify(bytes) : bytes;
            return sendMessage('bytesToStr', JSON.stringify([bytesArg, charset]));
          },
          // Encoding detection methods (对齐 legado Android)
          getEncode: function(bytes) {
            var bytesArg = Array.isArray(bytes) ? JSON.stringify(bytes) : bytes;
            return sendMessage('getEncode', JSON.stringify([bytesArg]));
          },
          getHtmlEncode: function(bytes) {
            var bytesArg = Array.isArray(bytes) ? JSON.stringify(bytes) : bytes;
            return sendMessage('getHtmlEncode', JSON.stringify([bytesArg]));
          },
          sleep: function(ms) {
            return sendMessage('sleep', JSON.stringify([ms]));
          },
          now: function() {
            return sendMessage('now', JSON.stringify([]));
          },
          randomUUID: function() {
            return sendMessage('randomUUID', JSON.stringify([]));
          },
          randomInt: function(min, max) {
            return sendMessage('randomInt', JSON.stringify([min, max]));
          },
          randomDouble: function() {
            return sendMessage('randomDouble', JSON.stringify([]));
          },
          // Time formatting methods (对齐 legado Android)
          timeFormat: function(timestamp, format) {
            return sendMessage('timeFormat', JSON.stringify([timestamp, format]));
          },
          timeFormatUTC: function(timestamp, format, offset) {
            return sendMessage('timeFormatUTC', JSON.stringify([timestamp, format, offset]));
          },
          // Additional utility methods (对齐 legado Android)
          log: function(message) {
            return sendMessage('log', JSON.stringify([message]));
          },
          toast: function(message) {
            return sendMessage('toast', JSON.stringify([message]));
          },
          longToast: function(message) {
            return sendMessage('longToast', JSON.stringify([message]));
          },
          toNumChapter: function(chapterName) {
            return sendMessage('toNumChapter', JSON.stringify([chapterName]));
          },
          androidId: function() {
            return sendMessage('androidId', JSON.stringify([]));
          },
          deviceID: function() {
            return sendMessage('deviceID', JSON.stringify([]));
          },
          getCookie: function(tag, key) {
            return sendMessage('getCookie', JSON.stringify([tag, key]));
          },
          setCookie: function(tag, cookie) {
            return sendMessage('setCookie', JSON.stringify([tag, cookie]));
          },
          removeCookie: function(url) {
            return sendMessage('removeCookie', JSON.stringify([url]));
          },
          cacheFile: function(url, saveTime) {
            return sendMessage('cacheFile', JSON.stringify([url, saveTime]));
          },
          downloadFile: function(url) {
            return sendMessage('downloadFile', JSON.stringify([url]));
          },
          importScript: function(url) {
            return sendMessage('importScript', JSON.stringify([url]));
          },
          webView: function(content, js) {
            return sendMessage('webView', JSON.stringify([content, js]));
          },
          webViewGetSource: function(content, js, sourceRegex) {
            return sendMessage('webViewGetSource', JSON.stringify([content, js, sourceRegex]));
          },
          webViewGetOverrideUrl: function(content, js, overrideUrlRegex) {
            return sendMessage('webViewGetOverrideUrl', JSON.stringify([content, js, overrideUrlRegex]));
          },
          startBrowser: function(url, title) {
            return sendMessage('startBrowser', JSON.stringify([url, title]));
          },
          startBrowserAwait: function(url, title, refetchAfterSuccess) {
            var resp = sendMessage('startBrowserAwait', JSON.stringify([url, title, refetchAfterSuccess]));
            if (!resp) {
              return __wrapStrResponse__({
                url: String(url || ''),
                body: '',
                statusCode: 0,
                headers: {}
              });
            }
            if (typeof resp === 'string') {
              try {
                resp = JSON.parse(resp);
              } catch (e) {
                resp = {
                  url: String(url || ''),
                  body: String(resp),
                  statusCode: 200,
                  headers: {}
                };
              }
            }
            return __wrapStrResponse__(resp);
          },
          // Crypto methods (对齐 legado Android)
          // 说明：Legado 规则通常写法为 `java.createSymmetricCrypto(...).decryptStr(...)`
          // 因此这里先提供内部 ID 创建方法，稍后再把 createSymmetricCrypto 覆盖成返回对象实例。
          __createSymmetricCryptoId: function(transformation, key, iv) {
            return sendMessage('createSymmetricCrypto', JSON.stringify([transformation, key, iv]));
          },
          digestHex: function(data, algorithm) {
            return sendMessage('digestHex', JSON.stringify([data, algorithm]));
          },
          digestBase64Str: function(data, algorithm) {
            return sendMessage('digestBase64Str', JSON.stringify([data, algorithm]));
          },
          HMacHex: function(data, algorithm, key) {
            return sendMessage('HMacHex', JSON.stringify([data, algorithm, key]));
          },
          HMacBase64: function(data, algorithm, key) {
            return sendMessage('HMacBase64', JSON.stringify([data, algorithm, key]));
          },
          // Simplified crypto methods (对齐 legado Android)
          aesBase64DecodeToString: function(str, key, transformation, iv) {
            return sendMessage('aesBase64DecodeToString', JSON.stringify([str, key, transformation, iv]));
          },
          desEncodeToBase64String: function(data, key, transformation, iv) {
            return sendMessage('desEncodeToBase64String', JSON.stringify([data, key, transformation, iv]));
          },
          // Asymmetric crypto methods (对齐 legado Android)
          __createAsymmetricCryptoId: function(transformation, publicKey, privateKey) {
            return sendMessage('createAsymmetricCrypto', JSON.stringify([transformation, publicKey, privateKey]));
          },
          __createSignId: function(algorithm, privateKey, publicKey) {
            return sendMessage('createSign', JSON.stringify([algorithm, privateKey, publicKey]));
          },
          // getString: 从全局 result/src 变量中使用 JSONPath 提取值
          // 对齐 legado Android 的 java.getString 功能
          // Sync methods
          _resolveAnalyzeContent: function() {
            if (typeof __analyzeContent__ !== 'undefined' && __analyzeContent__ !== null) {
              return __analyzeContent__;
            }
            if (typeof result !== 'undefined' && result !== null) {
              return result;
            }
            if (typeof src !== 'undefined' && src !== null) {
              return src;
            }
            return '';
          },
          _resolveAnalyzeBaseUrl: function() {
            if (typeof __analyzeBaseUrl__ !== 'undefined' && __analyzeBaseUrl__ !== null) {
              return __analyzeBaseUrl__;
            }
            if (typeof baseUrl !== 'undefined' && baseUrl !== null) {
              return baseUrl;
            }
            return '';
          },
          setContent: function(c, b) {
            if (c !== undefined && c !== null) __analyzeContent__ = c;
            if (b !== undefined && b !== null) __analyzeBaseUrl__ = b;
          },
          getString: function(r, content) {
              var actualRule = r;
              var jsSuffix = null;
              if (typeof r === 'string' && r.indexOf('@js:') > -1) {
                  var parts = r.split('@js:');
                  actualRule = parts[0];
                  if (parts.length > 1) {
                     jsSuffix = parts.slice(1).join('@js:');
                  }
              }
              var hasContent = content != null && typeof content !== 'boolean';
              var analyzeContent = hasContent ? content : this._resolveAnalyzeContent();
              if (hasContent && typeof content.outerHtml === 'function') {
                analyzeContent = content.outerHtml();
              }
              var analyzeBaseUrl = this._resolveAnalyzeBaseUrl();
              var result = sendMessage('java.getString', JSON.stringify([actualRule, analyzeContent, analyzeBaseUrl]));
              // 对齐 legado：先查当前 result，失败后回退到 src（常见于 JSONPath+<js> 后缀）
              if (!hasContent && (result === null || result === '') &&
                  typeof src !== 'undefined' &&
                  src !== null &&
                  src !== analyzeContent) {
                  result = sendMessage('java.getString', JSON.stringify([actualRule, src, analyzeBaseUrl]));
              }
              if (jsSuffix) {
                  try {
                      return eval(jsSuffix); 
                  } catch (e) {
                      return result;
                  }
              }
              return result;
          },
          getStringList: function(r) {
              return sendMessage(
                'java.getStringList',
                JSON.stringify([r, this._resolveAnalyzeContent(), this._resolveAnalyzeBaseUrl()]),
              );
          },
          getElement: function(r) {
              var s = sendMessage('java.getElement', JSON.stringify([r, this._resolveAnalyzeContent(), this._resolveAnalyzeBaseUrl()]));
              if (!s) return null;
              var value = JSON.parse(s);
              return typeof r === 'string' && r.trim().charAt(0) === ':'
                ? value : __wrapJsoupResult__(value);
          },
          // Phase 4: Low Priority Methods
          getUserAgent: function() { return sendMessage('java.getUserAgent', JSON.stringify([])); },
          refreshTocUrl: function() { return sendMessage('java.refreshTocUrl', JSON.stringify([])); },
          refreshBookUrl: function() { return sendMessage('java.refreshBookUrl', JSON.stringify([])); },
          getStrResponse: function(resp, charset) { return sendMessage('java.getStrResponse', JSON.stringify([resp, charset])); },
          base64Decoder: function(str) { return sendMessage('java.base64Decoder', JSON.stringify([str])); },
          // Chinese conversion methods (对齐 legado Android StringUtils)
          t2s: function(str) {
            return sendMessage('t2s', JSON.stringify([str]));
          },
          s2t: function(str) {
            return sendMessage('s2t', JSON.stringify([str]));
          },
          
          _legacy_getString: function(jsonPath) {
            if (!jsonPath || typeof jsonPath !== 'string') return '';
            try {
              function parseJsonString(input) {
                if (typeof input !== 'string') return null;
                var s = input.trim();
                if (!s) return null;
                if (s[0] !== '{' && s[0] !== '[') return null;
                try {
                  return JSON.parse(s);
                } catch (e) {
                  return null;
                }
              }

              // 解析 JSONPath，支持简单的路径格式
              var path = jsonPath.trim();
              if (path.startsWith('\$')) path = path.substring(1);
              if (path.startsWith('.')) path = path.substring(1);

              // 按 . 分割路径，但需要处理数组索引 [n]
              var segments = [];
              var current = '';
              for (var i = 0; i < path.length; i++) {
                var c = path[i];
                if (c === '.') {
                  if (current) segments.push(current);
                  current = '';
                } else if (c === '[') {
                  if (current) segments.push(current);
                  current = '';
                  var j = i + 1;
                  while (j < path.length && path[j] !== ']') j++;
                  segments.push(parseInt(path.substring(i + 1, j)));
                  i = j;
                } else {
                  current += c;
                }
              }
              if (current) segments.push(current);

              function resolveValue(data) {
                if (!data) return undefined;
                var value = data;
                for (var k = 0; k < segments.length; k++) {
                  if (value == null) return undefined;
                  value = value[segments[k]];
                }
                return value;
              }

              // 先从 result 里取；取不到再 fallback 到 src（用于 JSONPath+JS 后缀场景）
              var data1 = (typeof result === 'string') ? parseJsonString(result) : result;
              var value = resolveValue(data1);

              if (value === undefined) {
                var data2 = (typeof src === 'string') ? parseJsonString(src) : src;
                value = resolveValue(data2);
              }

              if (value == null) return '';
              if (typeof value === 'object') return JSON.stringify(value);
              return String(value);
            } catch (e) {
              return '';
            }
          },
          // getStringList: 从全局 result 变量中使用 JSONPath 提取列表
          getStringList: function(jsonPath) {
            var str = this.getString(jsonPath);
            if (!str) return __wrapJavaList__([]);
            try {
              var parsed = JSON.parse(str);
              if (Array.isArray(parsed)) return __wrapJavaList__(parsed);
              return __wrapJavaList__([str]);
            } catch (e) {
              return __wrapJavaList__([str]);
            }
          },
          // getElements: 使用规则从当前内容中提取元素列表
          // 对齐 legado Android 的 java.getElements(rule) 功能
          // 返回 JsElement 数组，每个元素支持 .text(), .attr(), .select() 等方法
          getElements: function(rule) {
            if (!rule || typeof rule !== 'string') return __wrapJsElements__([]);
            try {
              // 获取当前内容（优先 result，其次 src）
              var raw = (typeof result !== 'undefined' && result !== null && result !== undefined) ? result :
                        ((typeof src !== 'undefined' && src !== null && src !== undefined) ? src : '');
              var path = rule.trim();
              var jsonPath = path.indexOf('\$.') === 0 || path.indexOf('\$[') === 0 ||
                  path.toLowerCase().indexOf('@json:') === 0;
              var content = jsonPath && typeof raw === 'object' ? JSON.stringify(raw) : __unwrapHtml__(raw);
              if (!content) return __wrapJsElements__([]);

              // 调用 Dart 侧解析
              var jsonStr = sendMessage('getElements', JSON.stringify([content, rule]));
              if (!jsonStr) return __wrapJsElements__([]);

              var elements = JSON.parse(jsonStr);
              if (!Array.isArray(elements)) return __wrapJsElements__([]);

              return jsonPath ? __wrapJavaList__(elements) : __wrapJsElements__(elements);
            } catch (e) {
              return __wrapJsElements__([]);
            }
          },
          // setContent: 设置当前解析内容（对齐 legado Android）
          setContent: function(content) {
            if (typeof content === 'string') {
              // 更新全局 result 变量
              if (typeof result !== 'undefined') {
                result = content;
              }
            }
          }
        });

        function __legacyCacheRead__(store, key) {
          if (!store || !Object.prototype.hasOwnProperty.call(store, key)) {
            return undefined;
          }
          var entry = store[key];
          if (!entry || typeof entry !== 'object') {
            return entry;
          }
          if (entry.expiresAt && entry.expiresAt <= Date.now()) {
            delete store[key];
            return undefined;
          }
          return entry.value;
        }

        function __legacyCacheWrite__(store, key, value, saveSeconds) {
          var expiresAt = null;
          if (typeof saveSeconds === 'number' && isFinite(saveSeconds) && saveSeconds > 0) {
            expiresAt = Date.now() + saveSeconds * 1000;
          }
          store[key] = {
            value: value,
            expiresAt: expiresAt
          };
          return value;
        }

        var cache = (typeof globalThis !== 'undefined' &&
                globalThis.cache &&
                typeof globalThis.cache === 'object')
            ? globalThis.cache
            : {};
        cache.get = cache.get || function(key) {
          return __legacyCacheRead__(__legacyCacheStore__, String(key));
        };
        cache.put = cache.put || function(key, value, saveSeconds) {
          return __legacyCacheWrite__(
            __legacyCacheStore__,
            String(key),
            value,
            saveSeconds,
          );
        };
        cache.set = cache.set || cache.put;
        cache.delete = cache.delete || function(key) {
          var normalizedKey = String(key);
          var existing = cache.get(normalizedKey);
          delete __legacyCacheStore__[normalizedKey];
          return existing;
        };
        cache.remove = cache.remove || cache.delete;
        cache.clear = cache.clear || function() {
          Object.keys(__legacyCacheStore__).forEach(function(key) {
            delete __legacyCacheStore__[key];
          });
        };
        cache.getFromMemory = cache.getFromMemory || function(key) {
          return __legacyCacheRead__(__legacyMemoryCacheStore__, String(key));
        };
        cache.putMemory = cache.putMemory || function(key, value, saveSeconds) {
          return __legacyCacheWrite__(
            __legacyMemoryCacheStore__,
            String(key),
            value,
            saveSeconds,
          );
        };
        cache.removeFromMemory = cache.removeFromMemory || function(key) {
          var normalizedKey = String(key);
          var existing = cache.getFromMemory(normalizedKey);
          delete __legacyMemoryCacheStore__[normalizedKey];
          return existing;
        };
        cache.deleteFromMemory = cache.deleteFromMemory || cache.removeFromMemory;
        if (typeof globalThis !== 'undefined') {
          globalThis.cache = cache;
        }

        // JsElement 包装类：模拟 Jsoup Element 的 JS 接口
        // 对齐 legado Android 中 Elements[i].text() / .attr() / .select() 等用法
        function JsElement(data, tree, prefix) {
          this._html = data.html || '';
          this._text = data.text || '';
          this._attrs = data.attrs || {};
          this._tagName = data.tagName || '';
          this._tree = tree;
          this._path = (prefix || '') + (data.path || '');
        }
        JsElement.prototype.text = function() {
          return this._text;
        };
        JsElement.prototype.html = function() {
          return this._html;
        };
        JsElement.prototype.outerHtml = function() {
          return this._html;
        };
        function __jsElementAttrKey__(attrs, name) {
          if (!name) return null;
          var key = String(name);
          var hasOwn = Object.prototype.hasOwnProperty;
          if (hasOwn.call(attrs, key)) return key;
          var lowerKey = key.toLowerCase();
          return lowerKey !== key && hasOwn.call(attrs, lowerKey) ? lowerKey : null;
        }
        JsElement.prototype.hasAttr = function(name) {
          return __jsElementAttrKey__(this._attrs, name) !== null;
        };
        JsElement.prototype.attr = function(name) {
          var key = __jsElementAttrKey__(this._attrs, name);
          return key === null ? '' : this._attrs[key];
        };
        JsElement.prototype.tagName = function() {
          return this._tagName;
        };
        JsElement.prototype.hasClass = function(className) {
          if (!className) return false;
          var cls = this._attrs['class'] || this._attrs['className'] || '';
          if (!cls) return false;
          var parts = String(cls).split(/\\s+/);
          for (var i = 0; i < parts.length; i++) {
            if (parts[i] === String(className)) return true;
          }
          return false;
        };
        // select: 在当前元素的 HTML 内继续使用规则选择子元素
        JsElement.prototype.select = function(rule) {
          if (!rule || !this._html) return __wrapJsElements__([]);
          try {
            var html = this._html;
            // 表格相关元素（tr/td/th/tbody/thead/tfoot）的 HTML 片段在独立解析时
            // 会被 HTML5 解析器丢弃，需要包裹在 <table> 中才能正确解析子元素
            var tag = (this._tagName || '').toLowerCase();
            if (tag === 'tr' || tag === 'td' || tag === 'th' ||
                tag === 'tbody' || tag === 'thead' || tag === 'tfoot') {
              html = '<table>' + html + '</table>';
            }
            var jsonStr = sendMessage('getElements', JSON.stringify([html, rule, 'element', tag]));
            if (!jsonStr) return __wrapJsElements__([]);
            var elements = JSON.parse(jsonStr);
            if (!Array.isArray(elements)) return __wrapJsElements__([]);
            if (!this._tree) this._tree = {};
            return __wrapJsElements__(elements, this._tree, this._path);
          } catch (e) {
            return __wrapJsElements__([]);
          }
        };
        // 支持 first() 方法
        JsElement.prototype.first = function() {
          return this;
        };
        // 兼容 JSON.stringify(JsElement) → {html,text,attrs,tagName}
        JsElement.prototype.toJSON = function() {
          return {
            html: this._html,
            text: this._text,
            attrs: this._attrs,
            tagName: this._tagName,
          };
        };
        // 兼容 String(JsElement) / RegExp.test(JsElement)
        JsElement.prototype.toString = function() {
          return this._html || '';
        };

        // 创建 SymmetricCrypto 包装类，对齐 legado Android 用法
        function SymmetricCrypto(transformation, key, iv) {
          this._id = java.__createSymmetricCryptoId(transformation, key, iv);
        }
        SymmetricCrypto.prototype.encrypt = function(data) {
          return sendMessage('symmetricEncrypt', JSON.stringify([this._id, data, 'base64']));
        };
        SymmetricCrypto.prototype.encryptBase64 = function(data) {
          return sendMessage('symmetricEncrypt', JSON.stringify([this._id, data, 'base64']));
        };
        SymmetricCrypto.prototype.encryptHex = function(data) {
          return sendMessage('symmetricEncrypt', JSON.stringify([this._id, data, 'hex']));
        };
        SymmetricCrypto.prototype.decrypt = function(data) {
          return sendMessage('symmetricDecrypt', JSON.stringify([this._id, data]));
        };
        SymmetricCrypto.prototype.decryptStr = function(data) {
          return sendMessage('symmetricDecrypt', JSON.stringify([this._id, data]));
        };

        // 对齐 Android：java.createSymmetricCrypto() 返回对象实例（含 decryptStr/encryptBase64 等）
        java.createSymmetricCrypto = function(transformation, key, iv) {
          return new SymmetricCrypto(transformation, key, iv);
        };

        // 创建 AsymmetricCrypto 包装类，对齐 legado Android 用法
        function AsymmetricCrypto(transformation, publicKey, privateKey) {
          this._id = java.__createAsymmetricCryptoId(transformation, publicKey, privateKey);
        }
        AsymmetricCrypto.prototype.encrypt = function(data) {
          return sendMessage('asymmetricEncrypt', JSON.stringify([this._id, data, 'base64']));
        };
        AsymmetricCrypto.prototype.encryptBase64 = function(data) {
          return sendMessage('asymmetricEncrypt', JSON.stringify([this._id, data, 'base64']));
        };
        AsymmetricCrypto.prototype.encryptHex = function(data) {
          return sendMessage('asymmetricEncrypt', JSON.stringify([this._id, data, 'hex']));
        };
        AsymmetricCrypto.prototype.decrypt = function(data) {
          return sendMessage('asymmetricDecrypt', JSON.stringify([this._id, data]));
        };
        AsymmetricCrypto.prototype.decryptStr = function(data) {
          return sendMessage('asymmetricDecrypt', JSON.stringify([this._id, data]));
        };

        // 对齐 Android：java.createAsymmetricCrypto() 返回对象实例
        java.createAsymmetricCrypto = function(transformation, publicKey, privateKey) {
          return new AsymmetricCrypto(transformation, publicKey, privateKey);
        };

        // 创建 Sign 包装类，对齐 legado Android 用法
        function Sign(algorithm, privateKey, publicKey) {
          this._id = java.__createSignId(algorithm, privateKey, publicKey);
        }
        Sign.prototype.sign = function(data) {
          return sendMessage('sign', JSON.stringify([this._id, data, 'base64']));
        };
        Sign.prototype.signBase64 = function(data) {
          return sendMessage('sign', JSON.stringify([this._id, data, 'base64']));
        };
        Sign.prototype.signHex = function(data) {
          return sendMessage('sign', JSON.stringify([this._id, data, 'hex']));
        };
        Sign.prototype.verify = function(data, signature) {
          return sendMessage('verifySign', JSON.stringify([this._id, data, signature])) === 'true';
        };

        // 对齐 Android：java.createSign() 返回对象实例
        java.createSign = function(algorithm, privateKey, publicKey) {
          return new Sign(algorithm, privateKey, publicKey);
        };

          // Inject cookie object for compatibility with some book sources
          var cookie = {};
          Object.defineProperties(cookie, {
            getKey: {
              value: function(tag, key) {
                return sendMessage('getCookie', JSON.stringify([tag, key]));
              },
              enumerable: false, configurable: true, writable: true,
            },
            getCookie: {
              value: function(tag, key) {
                return sendMessage('getCookie', JSON.stringify([tag, key]));
              },
              enumerable: false, configurable: true, writable: true,
            },
            setCookie: {
              value: function(tag, cookie) {
                return sendMessage('setCookie', JSON.stringify([tag, cookie]));
              },
              enumerable: false, configurable: true, writable: true,
            },
            removeCookie: {
              value: function(url) {
                return sendMessage('removeCookie', JSON.stringify([url]));
              },
              enumerable: false, configurable: true, writable: true,
            },
          });

        // Get/Put 函数 - 基础版本（仅处理特殊键）
        // 实际的变量桥接在执行时通过闭包注入覆盖
        // 这种设计确保并发执行时 contextId 不会被覆盖（闭包捕获）
        function Get(key) {
          // 特殊键：bookName 从 book 对象读取
          if (key === 'bookName' && typeof book !== 'undefined' && book && book.name) {
            return book.name;
          }
          // 特殊键：title 从 chapter 对象读取
          if (key === 'title' && typeof chapter !== 'undefined' && chapter && chapter.title) {
            return chapter.title;
          }
          // 未注入上下文时返回空串
          return '';
        }

        function Put(key, value) {
          // 未注入上下文时直接返回值
          return value;
        }

        // java.get/put 指向同一实现，与 Android 版本兼容
        // 执行时会被闭包版本覆盖
        java.get = Get;
        java.put = Put;

        // 日志与提示方法（对齐 Android，用于兼容部分书源脚本）
        // 说明：部分书源会直接调用 java.toast/java.longToast/java.log，
        // 若缺失会导致脚本直接异常中断。
        java.toast = java.toast || function(msg) {
          // iOS 侧暂不弹系统 Toast，避免依赖 UI 上下文；这里做兼容兜底
          return msg;
        };
        java.longToast = java.longToast || function(msg) {
          return msg;
        };
        java.log = java.log || function(msg) {
          return msg;
        };
        java.logType = java.logType || function(any) {
          var type = typeof any;
          if (any === null) type = 'null';
          else if (Array.isArray(any)) type = 'array';
          return type;
        };
        // 目录预处理/兼容脚本常见调用：iOS 侧先做兜底，避免脚本直接异常中断
        // 说明：Android(Rhino) 里这些方法会触发重新获取/刷新；iOS 侧暂以 no-op 兼容。
        java.refreshTocUrl = java.refreshTocUrl || function() { return ''; };
        java.reGetBook = java.reGetBook || function() { return ''; };

        // 兼容部分书源直接调用全局 startBrowser/startBrowserAwait
        function startBrowser(url, title) {
          return java.startBrowser(url, title);
        }
        function startBrowserAwait(url, title, refetchAfterSuccess) {
          return java.startBrowserAwait(url, title, refetchAfterSuccess);
        }

        var getimg = (typeof globalThis !== 'undefined' && globalThis.getimg)
            ? globalThis.getimg
            : function(input) {
          var raw = input === null || input === undefined ? '' : String(input).trim();
          if (!raw) return '';

          var baseHint = '';
          try {
            if (typeof source !== 'undefined' && source) {
              if (typeof source.getKey === 'function') {
                baseHint = String(source.getKey() || '');
              } else if (source.bookSourceUrl || source.sourceUrl || source.key) {
                baseHint = String(source.bookSourceUrl || source.sourceUrl || source.key || '');
              }
            }
          } catch (e) {}

          if (!baseHint && typeof baseUrl !== 'undefined' && baseUrl) {
            baseHint = String(baseUrl);
          }

          baseHint = baseHint.replace(/#.*\$/, '');
          var originMatch = baseHint.match(/^(https?:\\/\\/[^/?#]+)/);
          var origin = originMatch ? originMatch[1] : '';

          var resolved = raw;
          if (!/^https?:\\/\\//.test(resolved) && origin) {
            resolved = resolved.charAt(0) === '/'
                ? origin + resolved
                : origin + '/' + resolved.replace(/^\\/+/, '');
          }

          var match = resolved.match(
            /^(https?:\\/\\/[^/?#]+)\\/book\\/(\\d+)\\/?(?:\$|[?#])/,
          );
          if (!match) {
            match = resolved.match(
              /^(https?:\\/\\/[^/?#]+)\\/book\\/(\\d+)\\/[^/?#]*(?:\$|[?#])/,
            );
          }

          if (match) {
            var bookId = match[2];
            var folder = String(Math.floor(parseInt(bookId, 10) / 1000));
            return match[1] + '/images/' + folder + '/' + bookId + '/' + bookId + 's.jpg';
          }

          return resolved;
        };
        if (typeof globalThis !== 'undefined') {
          globalThis.getimg = getimg;
        }
        java.getimg = java.getimg || getimg;

        // 将所有 java 方法标记为不可枚举，避免 for...in 遍历时泄漏方法名
        (function() {
          var _keys = Object.keys(java);
          for (var _i = 0; _i < _keys.length; _i++) {
            var _k = _keys[_i];
            if (typeof java[_k] === 'function') {
              Object.defineProperty(java, _k, {
                value: java[_k], enumerable: false, configurable: true, writable: true
              });
            }
          }
        })();

        // 繁简转换函数（通过 sendMessage 调用 Dart 同步实现）
        function t2s(str) {
          return java.t2s(str);
        }
        function s2t(str) {
          return java.s2t(str);
        }
      ''';
      _convertJsResult(_runtime!.evaluate(legacyRuntimeScript));
    } catch (e) {
      throw JavaScriptEngineInitException(
        'Failed to set up JavaScript environment',
        e,
      );
    }
  }

  // ===== 执行包装/参数解析 =====

  /// Evaluates a rule against the library scope retained by this runtime.
  JsEvalResult _evaluateWithSourceLibrary(
    String library,
    Map<dynamic, dynamic> source,
    Iterable<String> bindings,
    String script,
  ) {
    final sourceKey =
        source['bookSourceUrl'] ?? source['sourceUrl'] ?? source['key'];
    final libraryKey = jsonEncode([
      sourceKey,
      sha256.convert(utf8.encode(library)).toString(),
    ]);
    final nativeResult = evaluateInAppleSourceScope(
      _runtime!,
      libraryKey,
      library,
      bindings,
      script,
    );
    if (nativeResult != null) return nativeResult;

    final encodedKey = jsonEncode(libraryKey);
    final arguments = bindings
        .map((name) => 'globalThis[${jsonEncode(name)}]')
        .join(', ');
    // Each library closes over its own declarations. Pass rule bindings into
    // a separate function so they shadow library declarations for this call.
    final evaluator = jsonEncode('''
(function(__legadoRuleScript${bindings.isEmpty ? '' : ', ${bindings.join(', ')}'}) {
  return eval(__legadoRuleScript);
})
''');
    final initializer = jsonEncode('''
(function() {
$library
  return function(__legadoEvaluator) { return eval(__legadoEvaluator); };
})()
''');
    return _runtime!.evaluate('''
(function() {
  const scopes = globalThis.__legadoSourceLibraries ??= new Map();
  if (!scopes.has($encodedKey)) scopes.set($encodedKey, eval($initializer));
  return scopes.get($encodedKey)($evaluator)(${jsonEncode(script)}${arguments.isEmpty ? '' : ', $arguments'});
})()
''');
  }

  /// 将脚本放入隔离作用域执行，避免多次执行时触发重复变量声明错误。
  ///
  /// 说明：
  /// - 书源的 `<js>`/`@js:` 中常见 `let/const` 顶层声明，在两阶段/重复执行时会导致
  ///   `Can't create duplicate variable`（JavaScriptCore/QuickJS 都可能触发）。
  /// - 不能使用 `eval(script)` 作为隔离手段：部分 JavaScriptCore 版本在 eval 代码中解析
  ///   ES6 语法（如箭头函数）会报 `Unexpected token '=>'`。
  /// Block scope preserves script completion values.
  String _wrapScriptInIsolatedScope(String script) {
    return '{\n$script\n}';
  }

  /// 捕获运行期 JS 异常，避免异常逃逸到 JavaScriptCore C API。
  ///
  /// macOS/iOS 的 JavaScriptCore 在长时间书源搜索中偶发会在
  /// `JSEvaluateScript` 的 API exception 上报路径内崩溃。把运行期异常先
  /// 转成普通 JSON completion value，再由 Dart 侧还原为
  /// [JavaScriptEvaluationException]，可以保持原有错误语义，同时避开原生
  /// inspector/reportAPIException 崩溃路径。
  String _wrapScriptWithExceptionCapture(String script) {
    return '''
try {
$script
} catch (__legadoJsError__) {
  JSON.stringify({
    "$_capturedJsExceptionMarker": true,
    "name": (__legadoJsError__ && __legadoJsError__.name) ? String(__legadoJsError__.name) : "Error",
    "message": (__legadoJsError__ && __legadoJsError__.message) ? String(__legadoJsError__.message) : String(__legadoJsError__),
    "stack": (__legadoJsError__ && __legadoJsError__.stack) ? String(__legadoJsError__.stack) : ""
  });
}
''';
  }

  void _throwIfCapturedJsException(dynamic result) {
    if (result is! Map || result[_capturedJsExceptionMarker] != true) {
      return;
    }

    final name = result['name']?.toString();
    final message = result['message']?.toString();
    final stack = result['stack']?.toString();
    final buffer = StringBuffer();
    if (name != null && name.isNotEmpty) {
      buffer.write(name);
      if (message != null && message.isNotEmpty) {
        buffer.write(': ');
      }
    }
    if (message != null && message.isNotEmpty) {
      buffer.write(message);
    }
    if (buffer.isEmpty) {
      buffer.write('Unknown JavaScript error');
    }
    if (stack != null && stack.isNotEmpty) {
      buffer.write('\n');
      buffer.write(stack);
    }

    throw _CapturedJavaScriptEvaluationException(
      'JavaScript evaluation returned an error',
      buffer.toString(),
    );
  }

  static const String _legacyGetImgHelper = r'''
var getimg = (typeof getimg !== 'undefined' && getimg)
    ? getimg
    : function(input) {
  var raw = input === null || input === undefined ? '' : String(input).trim();
  if (!raw) return '';

  var baseHint = '';
  try {
    if (typeof source !== 'undefined' && source) {
      if (typeof source.getKey === 'function') {
        baseHint = String(source.getKey() || '');
      } else if (source.bookSourceUrl || source.sourceUrl || source.key) {
        baseHint = String(source.bookSourceUrl || source.sourceUrl || source.key || '');
      }
    }
  } catch (e) {}

  if (!baseHint && typeof baseUrl !== 'undefined' && baseUrl) {
    baseHint = String(baseUrl);
  }

  baseHint = baseHint.replace(/#.*$/, '');
  var originMatch = baseHint.match(/^(https?:\/\/[^\/?#]+)/);
  var origin = originMatch ? originMatch[1] : '';

  var resolved = raw;
  if (!/^https?:\/\//.test(resolved) && origin) {
    resolved = resolved.charAt(0) === '/'
        ? origin + resolved
        : origin + '/' + resolved.replace(/^\/+/, '');
  }

  var match = resolved.match(/^(https?:\/\/[^\/?#]+)\/book\/(\d+)\/?(?:$|[?#])/);
  if (!match) {
    match = resolved.match(/^(https?:\/\/[^\/?#]+)\/book\/(\d+)\/[^\/?#]*(?:$|[?#])/);
  }

  if (match) {
    var bookId = match[2];
    var folder = String(Math.floor(parseInt(bookId, 10) / 1000));
    return match[1] + '/images/' + folder + '/' + bookId + '/' + bookId + 's.jpg';
  }

  return resolved;
};
''';

  static const List<String> _legacyChapterBooleanGetters = [
    'isVip',
    'isPay',
    'isVolume',
    'isCached',
  ];

  String _normalizeLegacyChapterBooleanGetterCalls(String script) {
    StringBuffer? buffer;
    var segmentStart = 0;
    var index = 0;
    var inSingleQuote = false;
    var inDoubleQuote = false;
    var inTemplateLiteral = false;
    var inLineComment = false;
    var inBlockComment = false;
    var escaped = false;
    var inRegexLiteral = false;
    var inRegexCharClass = false;

    while (index < script.length) {
      final char = script.codeUnitAt(index);

      if (inRegexLiteral) {
        if (escaped) {
          escaped = false;
        } else if (char == 0x5c) {
          escaped = true;
        } else if (char == 0x5b) {
          inRegexCharClass = true;
        } else if (char == 0x5d) {
          inRegexCharClass = false;
        } else if (char == 0x2f && !inRegexCharClass) {
          inRegexLiteral = false;
          index++;
          while (index < script.length &&
              _isAsciiIdentifierPart(script.codeUnitAt(index))) {
            index++;
          }
          continue;
        }
        index++;
        continue;
      }

      if (inLineComment) {
        if (char == 0x0a || char == 0x0d) {
          inLineComment = false;
        }
        index++;
        continue;
      }

      if (inBlockComment) {
        if (char == 0x2a &&
            index + 1 < script.length &&
            script.codeUnitAt(index + 1) == 0x2f) {
          inBlockComment = false;
          index += 2;
          continue;
        }
        index++;
        continue;
      }

      if (inSingleQuote || inDoubleQuote || inTemplateLiteral) {
        final terminator = inSingleQuote
            ? 0x27
            : inDoubleQuote
            ? 0x22
            : 0x60;
        if (escaped) {
          escaped = false;
        } else if (char == 0x5c) {
          escaped = true;
        } else if (char == terminator) {
          inSingleQuote = false;
          inDoubleQuote = false;
          inTemplateLiteral = false;
        }
        index++;
        continue;
      }

      if (char == 0x2f && index + 1 < script.length) {
        final next = script.codeUnitAt(index + 1);
        if (next == 0x2f) {
          inLineComment = true;
          index += 2;
          continue;
        }
        if (next == 0x2a) {
          inBlockComment = true;
          index += 2;
          continue;
        }
        if (_startsRegexLiteral(script, index)) {
          inRegexLiteral = true;
          inRegexCharClass = false;
          escaped = false;
          index++;
          continue;
        }
      }

      if (char == 0x27) {
        inSingleQuote = true;
        index++;
        continue;
      }
      if (char == 0x22) {
        inDoubleQuote = true;
        index++;
        continue;
      }
      if (char == 0x60) {
        inTemplateLiteral = true;
        index++;
        continue;
      }

      final match = _matchLegacyChapterBooleanGetterCall(script, index);
      if (match != null) {
        buffer ??= StringBuffer();
        buffer.write(script.substring(segmentStart, index));
        buffer.write('chapter.${match.getter}');
        index = match.endIndex;
        segmentStart = index;
        continue;
      }

      index++;
    }

    if (buffer == null) {
      return script;
    }

    buffer.write(script.substring(segmentStart));
    return buffer.toString();
  }

  ({String getter, int endIndex})? _matchLegacyChapterBooleanGetterCall(
    String script,
    int start,
  ) {
    const receiver = 'chapter.';
    if (!script.startsWith(receiver, start)) {
      return null;
    }
    if (start > 0) {
      final previous = script.codeUnitAt(start - 1);
      if (_isAsciiIdentifierPart(previous) || previous == 0x2e) {
        return null;
      }
    }

    final getterStart = start + receiver.length;
    for (final getter in _legacyChapterBooleanGetters) {
      if (!script.startsWith(getter, getterStart)) {
        continue;
      }

      var cursor = getterStart + getter.length;
      if (cursor < script.length &&
          _isAsciiIdentifierPart(script.codeUnitAt(cursor))) {
        continue;
      }
      while (cursor < script.length &&
          _isJsWhitespace(script.codeUnitAt(cursor))) {
        cursor++;
      }
      if (cursor >= script.length || script.codeUnitAt(cursor) != 0x28) {
        continue;
      }

      cursor++;
      while (cursor < script.length &&
          _isJsWhitespace(script.codeUnitAt(cursor))) {
        cursor++;
      }
      if (cursor >= script.length || script.codeUnitAt(cursor) != 0x29) {
        continue;
      }

      return (getter: getter, endIndex: cursor + 1);
    }
    return null;
  }

  bool _isAsciiIdentifierPart(int codeUnit) {
    return (codeUnit >= 0x30 && codeUnit <= 0x39) ||
        (codeUnit >= 0x41 && codeUnit <= 0x5a) ||
        codeUnit == 0x5f ||
        codeUnit == 0x24 ||
        (codeUnit >= 0x61 && codeUnit <= 0x7a);
  }

  bool _isJsWhitespace(int codeUnit) {
    return codeUnit == 0x09 ||
        codeUnit == 0x0a ||
        codeUnit == 0x0b ||
        codeUnit == 0x0c ||
        codeUnit == 0x0d ||
        codeUnit == 0x20;
  }

  bool _startsRegexLiteral(String script, int slashIndex) {
    var cursor = slashIndex - 1;
    while (cursor >= 0 && _isJsWhitespace(script.codeUnitAt(cursor))) {
      cursor--;
    }
    if (cursor < 0) {
      return true;
    }

    final previous = script.codeUnitAt(cursor);
    if (previous == 0x28 ||
        previous == 0x5b ||
        previous == 0x7b ||
        previous == 0x3a ||
        previous == 0x3b ||
        previous == 0x2c ||
        previous == 0x3d ||
        previous == 0x21 ||
        previous == 0x3f ||
        previous == 0x26 ||
        previous == 0x7c ||
        previous == 0x5e ||
        previous == 0x7e ||
        previous == 0x3c ||
        previous == 0x3e ||
        previous == 0x2b ||
        previous == 0x2d ||
        previous == 0x2a ||
        previous == 0x25) {
      return true;
    }

    if (!_isAsciiIdentifierPart(previous)) {
      return false;
    }

    final end = cursor + 1;
    while (cursor >= 0 && _isAsciiIdentifierPart(script.codeUnitAt(cursor))) {
      cursor--;
    }
    final keyword = script.substring(cursor + 1, end);
    return keyword == 'return' ||
        keyword == 'throw' ||
        keyword == 'case' ||
        keyword == 'delete' ||
        keyword == 'void' ||
        keyword == 'typeof' ||
        keyword == 'instanceof' ||
        keyword == 'in' ||
        keyword == 'of' ||
        keyword == 'await' ||
        keyword == 'yield';
  }

  String _injectLegacyHelpers(String script) {
    final normalizedScript = _normalizeLegacyChapterBooleanGetterCalls(script);
    if (normalizedScript.contains('getimg(') &&
        !_scriptDeclaresIdentifier(normalizedScript, 'getimg')) {
      return '$_legacyGetImgHelper\n$normalizedScript';
    }
    return normalizedScript;
  }

  bool _scriptDeclaresIdentifier(String script, String identifier) {
    final escaped = RegExp.escape(identifier);
    final declarationPattern = RegExp(
      '(?:^|[^\\w\$])(let|const|var|function|class)\\s+$escaped(?=\\b)',
      multiLine: true,
    );
    return declarationPattern.hasMatch(script);
  }

  // Match the rule API without adding enumerable fields to serialized books.
  static const _bookVariableGetter = r'''
    if (typeof book === 'object' && book && !book.getVariable) {
      Object.defineProperty(book, 'getVariable', {configurable: true, value: function(key) {
        try {
          var data = typeof this.variable === 'string' ? JSON.parse(this.variable) : this.variable;
          if (data && Object.prototype.hasOwnProperty.call(data, key) && data[key] != null) {
            return String(data[key]);
          }
        } catch (_) {}
        return '';
      }});
    }
  ''';

  String _buildSafeContextDeclarations(
    Map<String, dynamic> variables,
    String script,
  ) {
    return variables.entries
        .where((entry) => !_scriptDeclaresIdentifier(script, entry.key))
        .map((entry) {
          final jsonValue = jsonEncode(entry.value);
          return 'var ${entry.key} = $jsonValue;';
        })
        .join('\n');
  }

  static final RegExp _ajaxOptionSplitPattern = RegExp(r'\s*,\s*(?=\{)');

  /// 解析 java.ajax 的参数为可缓存/可回放的请求描述
  Map<String, dynamic> _parseAjaxRequest(dynamic args) {
    if (args is! List || args.isEmpty) {
      return {'method': 'AJAX', 'url': '', 'options': null};
    }

    final first = args[0];
    if (first is Map) {
      final options = Map<String, dynamic>.from(first);
      final url = options['url']?.toString() ?? '';
      final method = options['method']?.toString().toUpperCase() ?? 'GET';
      return {'method': method, 'url': url, 'options': options};
    }

    if (first is String) {
      final (url, optionFromString) = _splitUrlAndOption(first);
      final mergedOptions = <String, dynamic>{};
      if (optionFromString != null) {
        mergedOptions.addAll(optionFromString);
      }
      if (args.length > 1 && args[1] != null) {
        mergedOptions['method'] = args[1];
      }
      if (args.length > 2 && args[2] != null) {
        mergedOptions['headers'] = args[2];
      }
      if (args.length > 3 && args[3] != null) {
        mergedOptions['body'] = args[3];
      }
      final method = mergedOptions['method']?.toString().toUpperCase() ?? 'GET';
      return {
        'method': method,
        'url': url,
        'options': mergedOptions.isEmpty ? null : mergedOptions,
      };
    }

    return {'method': 'GET', 'url': first?.toString() ?? '', 'options': null};
  }

  Map<String, dynamic> _parseHttpMethodRequest(String method, dynamic args) {
    if (args is! List || args.isEmpty) {
      return {'method': method, 'url': '', 'options': null};
    }

    final options = <String, dynamic>{
      'method': method,
      '_legadoApi': method.toLowerCase(),
    };
    if (args.length > 1 && args[1] != null) {
      options['body'] = args[1];
    }
    if (args.length > 2 && args[2] != null) {
      options['headers'] = args[2];
    }

    return {
      'method': method,
      'url': args[0]?.toString() ?? '',
      'options': options,
    };
  }

  String _requestUrl(Map<String, dynamic> request) {
    return request['url']?.toString() ?? '';
  }

  String? _cachedHttpResponseForRequest(Map<String, dynamic> request) {
    return _httpResponseCache[_httpRequestCacheKey(request)] ??
        _httpResponseCache[_requestUrl(request)];
  }

  String _httpRequestCacheKey(Map<String, dynamic> request) {
    return jsonEncode({
      'method': request['method']?.toString().toUpperCase() ?? 'GET',
      'url': _requestUrl(request),
      'options': request['options'],
    });
  }

  /// 解析 `url, {json}` 风格的 ajax 参数
  ///
  /// 返回：(urlPart, optionMap?)
  (String, Map<String, dynamic>?) _splitUrlAndOption(String raw) {
    final text = raw.trim();
    final match = _ajaxOptionSplitPattern.firstMatch(text);
    if (match == null) {
      return (text, null);
    }

    final urlPart = text.substring(0, match.start).trim();
    final optionPart = text.substring(match.end).trim();

    try {
      final decoded = jsonDecode(optionPart);
      if (decoded is Map) {
        return (urlPart, Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // 忽略解析失败，降级为仅返回 URL
    }

    return (urlPart, null);
  }

  Future<String> _loadSourceLibrary(
    String reference,
    Duration timeout,
    Stopwatch elapsed,
    CancelToken? upstream,
  ) async {
    final token = CancelToken();
    if (upstream != null) {
      final pendingToken = WeakReference(token);
      unawaited(
        upstream.whenCancel.then((error) => pendingToken.target?.cancel(error)),
      );
    }
    final timer = Timer(timeout - elapsed.elapsed, () {
      token.cancel(
        JavaScriptTimeoutException('Source library load timed out', timeout),
      );
    });
    try {
      return await Future.any<String>([
        token.whenCancel.then((error) => throw (error.error ?? error)),
        JsLibCache.instance.load(reference, cancelToken: token),
      ]);
    } finally {
      timer.cancel();
    }
  }

  Future<T> _executeWithTimeout<T>(
    Future<T> Function() operation,
    Duration timeout,
    String script,
  ) async {
    try {
      return await operation().timeout(
        timeout,
        onTimeout: () {
          throw JavaScriptTimeoutException(
            'Script execution timed out',
            timeout,
          );
        },
      );
    } catch (e) {
      if (e is TimeoutException) {
        throw JavaScriptTimeoutException(
          'Script execution timed out',
          timeout,
          e,
        );
      }
      rethrow;
    }
  }

  dynamic _convertJsResult(JsEvalResult jsResult) {
    try {
      if (jsResult.isError) {
        throw JavaScriptEvaluationException(
          'JavaScript evaluation returned an error',
          jsResult.stringResult,
        );
      }

      dynamic convertStringResult(String stringResult) {
        final trimmed = stringResult.trim();
        if (trimmed.isEmpty) return '';
        if (trimmed == 'null' || trimmed == 'undefined') return null;

        // Attempt to parse as JSON if it looks like an object or array
        if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
          try {
            return _normalizeJsRuntimeValue(jsonDecode(trimmed));
          } catch (_) {
            // fall through
          }
        }

        // Try to parse as number
        final numResult = double.tryParse(trimmed);
        if (numResult != null) {
          return _normalizeJsRuntimeValue(numResult);
        }

        // Default to string (preserve original, do not trim)
        return stringResult;
      }

      final raw = jsResult.rawResult;
      // QuickJS runtime2 会把 JS 值直接转成 Dart 类型，但 Linux 下：
      // 1. 整数语义的 Number 可能被抬成 double
      // 2. 自定义 JS 对象数组可能在 rawResult 中退化成 null 占位
      // 因此 List/Map 优先走 stringify，num 先做一次归一化。
      if (raw is bool) return raw;
      if (raw is num) return _normalizeJsRuntimeValue(raw);
      if (raw is List || raw is Map) {
        final (hasJsonValue, jsonValue) = _tryDecodeJsonStringifiedResult(
          jsResult,
        );
        if (hasJsonValue) {
          return jsonValue;
        }
        return _normalizeJsRuntimeValue(raw);
      }
      if (raw is String) {
        return convertStringResult(raw);
      }

      final (hasJsonValue, jsonValue) = _tryDecodeJsonStringifiedResult(
        jsResult,
      );
      if (hasJsonValue) {
        return jsonValue;
      }

      // 先尝试从 stringResult 解析（兼容 JS 返回 JSON.stringify(...) 的场景）
      final parsedFromString = convertStringResult(jsResult.stringResult);
      if (parsedFromString is! String) {
        return _normalizeJsRuntimeValue(parsedFromString);
      }

      if (raw == null) return null;

      return parsedFromString;
    } catch (e) {
      if (e is JavaScriptEngineException) {
        rethrow;
      }
      throw JavaScriptEvaluationException(
        'Failed to convert JavaScript result',
        e,
      );
    }
  }

  dynamic _normalizeJsRuntimeValue(dynamic value) {
    if (value is double) {
      if (value.isFinite && value == value.truncateToDouble()) {
        return value.toInt();
      }
      return value;
    }

    if (value is List) {
      return value.map(_normalizeJsRuntimeValue).toList();
    }

    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key, _normalizeJsRuntimeValue(item)),
      );
    }

    return value;
  }

  dynamic _normalizeJsonStringifiedValue(dynamic value) {
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          return _normalizeJsRuntimeValue(jsonDecode(trimmed));
        } catch (_) {
          // 保留原始字符串
        }
      }
    }

    return _normalizeJsRuntimeValue(value);
  }

  (bool hasValue, dynamic value) _tryDecodeJsonStringifiedResult(
    JsEvalResult jsResult,
  ) {
    final runtime = _runtime;
    if (runtime == null) {
      return (false, null);
    }

    try {
      final jsonString = runtime.jsonStringify(jsResult).trim();
      if (jsonString.isEmpty || jsonString == 'undefined') {
        return (false, null);
      }

      return (true, _normalizeJsonStringifiedValue(jsonDecode(jsonString)));
    } catch (_) {
      return (false, null);
    }
  }
}

class _CapturedJavaScriptEvaluationException
    extends JavaScriptEvaluationException {
  _CapturedJavaScriptEvaluationException(super.message, [super.originalError]);
}

/// Context for JavaScript execution
class JSContext {
  final String? baseUrl;

  /// 书源规则执行的“上一步结果”，对齐 Android legado 的 result 变量语义。
  ///
  /// - 可能是 String（HTML/文本/JSON 字符串）
  /// - 也可能是 List/Map（例如 JSONPath 结果、元素数据等）
  /// - 必须可被 jsonEncode 序列化（用于注入 QuickJS）
  final Object? result;
  final BookSource? source;
  final Book? book;
  final BookChapter? chapter;
  final RssArticle? rssArticle;
  final Map<String, dynamic>? initialVariables;
  final String? title;
  final String? src;
  final String? nextChapterUrl;
  final int? page;
  final String? key;

  JSContext({
    this.baseUrl,
    this.result,
    this.source,
    this.book,
    this.chapter,
    this.rssArticle,
    this.initialVariables,
    this.title,
    this.src,
    this.nextChapterUrl,
    this.page,
    this.key,
  });

  Map<String, dynamic> get variables {
    final vars = <String, dynamic>{};
    if (baseUrl != null) vars['baseUrl'] = baseUrl;
    if (result != null) vars['result'] = result;
    if (source != null) {
      // JS 环境兼容字段：部分书源规则依赖 source.key/sourceUrl
      final sourceMap = source!.toRuleJson();
      final sourceKey = source!.bookSourceUrl;
      sourceMap.putIfAbsent('key', () => sourceKey);
      sourceMap.putIfAbsent('sourceUrl', () => sourceKey);
      vars['source'] = sourceMap; // Convert to JSON for JS
    }
    if (book != null) vars['book'] = book?.toJson();
    if (chapter != null) vars['chapter'] = chapter?.toJson();
    if (rssArticle != null) vars['rssArticle'] = rssArticle?.toJson();
    if (title != null) vars['title'] = title;
    if (src != null && src!.isNotEmpty) vars['src'] = src;
    if (nextChapterUrl != null) vars['nextChapterUrl'] = nextChapterUrl;
    if (page != null) vars['page'] = page;
    if (key != null) vars['key'] = key;
    if (initialVariables != null) vars.addAll(initialVariables!);
    return vars;
  }

  /// 复制并修改部分属性
  JSContext copyWith({
    String? baseUrl,
    Object? result,
    BookSource? source,
    Book? book,
    BookChapter? chapter,
    RssArticle? rssArticle,
    Map<String, dynamic>? initialVariables,
    String? title,
    String? src,
    String? nextChapterUrl,
    int? page,
    String? key,
  }) {
    return JSContext(
      baseUrl: baseUrl ?? this.baseUrl,
      result: result ?? this.result,
      source: source ?? this.source,
      book: book ?? this.book,
      chapter: chapter ?? this.chapter,
      rssArticle: rssArticle ?? this.rssArticle,
      initialVariables: initialVariables ?? this.initialVariables,
      title: title ?? this.title,
      src: src ?? this.src,
      nextChapterUrl: nextChapterUrl ?? this.nextChapterUrl,
      page: page ?? this.page,
      key: key ?? this.key,
    );
  }
}
