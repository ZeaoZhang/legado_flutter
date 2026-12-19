import 'dart:async';
import 'dart:developer' as developer;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/source/book_source_antibot_handler.dart';
import 'package:legado_ios/services/network/cookie_sync_manager.dart';
import 'package:legado_ios/services/network/domain_failure_gate.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:legado_ios/services/web/webview_concurrency_controller.dart';
import 'package:legado_ios/services/web/webview_factory.dart';
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/services/web/webview_controller_lifecycle.dart';
import 'package:legado_ios/utils/logger.dart';

/// 自适应请求结果
class AdaptiveFetchResult {
  /// 响应数据
  final NetworkStrResponse response;

  /// 使用的策略
  final DomainStrategyType usedStrategy;

  /// 尝试次数
  final int attempts;

  /// 是否来自缓存策略
  final bool fromCachedStrategy;

  /// 总耗时（毫秒）
  final int elapsedMs;

  AdaptiveFetchResult({
    required this.response,
    required this.usedStrategy,
    required this.attempts,
    required this.fromCachedStrategy,
    required this.elapsedMs,
  });

  @override
  String toString() {
    return 'AdaptiveFetchResult('
        'strategy: ${usedStrategy.name}, '
        'attempts: $attempts, '
        'cached: $fromCachedStrategy, '
        'elapsed: ${elapsedMs}ms)';
  }
}

/// WebView 运行环境不可用异常
///
/// 用于标记"理论上应升级到 WebView，但当前运行环境无法提供 WebView"。
/// 包含失败阶段、平台信息，以及适配器边界识别方法。
class WebViewUnavailableException implements Exception {
  final String message;
  final String? stage;
  final String? platform;
  final String? antiBotDetection;

  const WebViewUnavailableException(
    this.message, {
    this.stage,
    this.platform,
    this.antiBotDetection,
  });

  @override
  String toString() {
    final buf = StringBuffer('WebViewUnavailableException: $message');
    if (stage != null) {
      buf.write(' [stage=$stage');
      if (platform != null) buf.write(', platform=$platform');
      buf.write(']');
    }
    return buf.toString();
  }

  /// 识别 WebView 不可用相关错误。
  ///
  /// 返回 `true` 仅对 [WebViewUnavailableException] 实例
  /// 和来自 Flutter 方法通道的 [MissingPluginException]。
  /// 不将任意 [StateError]、超时、HTTP 错误或页面错误归类为 WebView 不可用。
  static bool isWebViewUnavailableError(Object error) {
    if (error is WebViewUnavailableException) return true;
    if (error is MissingPluginException) return true;
    return WebViewControllerLifecycle.isDisposedControllerError(error);
  }
}

/// 自适应请求器（2级简化版）
///
/// 简单直接：HTTP 失败就用 WebView
///
/// 请求阶段（共2级）：
/// 1. HTTP（默认，只带书源配置的头 + Cookie）
/// 2. WebView（处理 JS 渲染/反爬/登录态）
///
/// 核心特性：
/// - 根据域名缓存策略决定从哪级开始
/// - 自动检测 Cloudflare/AntiBot 并升级策略
/// - 成功后记录策略供后续请求使用
/// - 连续成功后自动降级尝试更轻策略
/// WebView 运行时能力状态（进程级缓存）
enum _WebViewCapabilityState { unknown, available, unavailable }

class AdaptiveFetcher {
  static final AdaptiveFetcher _instance = AdaptiveFetcher._internal();
  static AdaptiveFetcher get instance => _instance;

  final HttpClient _httpClient;
  final CookieManager _cookieManager;

  /// 允许测试注入 WebView 服务，绕过全局工厂。
  final WebViewService? _injectedWebViewService;

  /// 允许测试预设 WebView 初始化状态。
  final bool? _injectedWebViewInitialized;
  final Future<void> Function() _initializeWebView;

  /// WebView 服务（优先使用注入，否则回退到全局工厂）。
  WebViewService get _webViewService =>
      _injectedWebViewService ?? WebViewFactory.instance;

  final BookSourceAntiBotHandler _antiBotHandler;
  final DomainStrategyCache _strategyCache;
  final CookieSyncManager _cookieSyncManager;
  final DomainFailureGate _domainFailureGate;

  /// —— 进程级 WebView 能力缓存 ——
  _WebViewCapabilityState _webViewCapability = _WebViewCapabilityState.unknown;
  String? _webViewUnavailableReason;
  String? _webViewUnavailableStage;

  /// 阶段间延迟（避免触发速率限制）
  static const Duration _stageDelay = Duration(milliseconds: 500);

  AdaptiveFetcher._internal()
    : _httpClient = HttpClient(),
      _cookieManager = CookieManager(),
      _injectedWebViewService = null,
      _injectedWebViewInitialized = null,
      _initializeWebView = WebViewFactory.initialize,
      _antiBotHandler = BookSourceAntiBotHandler.instance,
      _strategyCache = DomainStrategyCache.instance,
      _cookieSyncManager = CookieSyncManager.instance,
      _domainFailureGate = DomainFailureGate.shared;

  /// 测试专用构造函数：注入 WebView 服务并可预设初始化状态。
  @visibleForTesting
  AdaptiveFetcher.forTesting({
    required WebViewService webViewService,
    HttpClient? httpClient,
    bool webViewInitialized = false,
    Future<void> Function()? initializeWebView,
  }) : _httpClient = httpClient ?? HttpClient(),
       _cookieManager = CookieManager(),
       _injectedWebViewService = webViewService,
       _injectedWebViewInitialized = webViewInitialized,
       _initializeWebView = initializeWebView ?? WebViewFactory.initialize,
       _antiBotHandler = BookSourceAntiBotHandler.instance,
       _strategyCache = DomainStrategyCache.instance,
       _cookieSyncManager = CookieSyncManager.instance,
       _domainFailureGate = DomainFailureGate.shared;

  /// 重置 WebView 能力缓存，供测试使用。
  @visibleForTesting
  void resetWebViewCapabilityForTesting() {
    _webViewCapability = _WebViewCapabilityState.unknown;
    _webViewUnavailableReason = null;
    _webViewUnavailableStage = null;
  }

  /// 执行自适应请求
  ///
  /// [url] 请求 URL
  /// [method] HTTP 方法
  /// [headers] 自定义请求头
  /// [body] 请求体
  /// [timeout] 超时时间
  /// [cancelToken] 取消令牌
  /// [forceWebView] 是否强制使用 WebView
  ///
  /// 返回 [AdaptiveFetchResult]，包含响应和使用的策略
  Future<AdaptiveFetchResult> fetch({
    required String url,
    String method = 'GET',
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    Duration timeout = const Duration(seconds: 5),
    int statusRetries = 0,
    CancelToken? cancelToken,
    bool forceWebView = false,
    Duration webViewDelayTime = Duration.zero,
    bool autoResolveLoginRequired = false,
    bool recordDomainFailures = true,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: url),
        reason: 'Request cancelled',
      );
    }

    final stopwatch = Stopwatch()..start();
    int attempts = 0;
    final String host = Uri.tryParse(url)?.host ?? '';

    if (recordDomainFailures && _domainFailureGate.shouldSkip(host)) {
      if (kDebugMode) {
        developer.log(
          '[AdaptiveFetcher] 域名冷却跳过: $host',
          name: 'AdaptiveFetcher',
          level: 900,
        );
      }
      throw DomainFailureCooldownException(host);
    }

    // 获取缓存的策略
    final cachedStrategy = _strategyCache.getStrategy(url);
    final startStrategy = forceWebView
        ? DomainStrategyType.webView
        : cachedStrategy;

    if (kDebugMode) {
      developer.log(
        '[AdaptiveFetcher] 开始请求: $url, 初始策略: ${startStrategy.name}',
        name: 'AdaptiveFetcher',
      );
    }

    // HTTP success and ordinary transport errors must not initialize WebKit.
    final startsWithWebView = startStrategy == DomainStrategyType.webView;
    var webViewReady = startsWithWebView && await _ensureWebViewRuntimeReady();
    // A cached WebView strategy may outlive runtime availability. Try HTTP
    // in that case, but don't probe again after its response.
    final strategies = startsWithWebView
        ? [webViewReady ? DomainStrategyType.webView : DomainStrategyType.http]
        : [DomainStrategyType.http, DomainStrategyType.webView];

    if (forceWebView && !webViewReady) {
      throw WebViewUnavailableException(
        '强制 WebView 模式，但当前环境无法初始化 WebView',
        stage: _webViewUnavailableStage ?? 'initialize',
        platform: defaultTargetPlatform.name,
      );
    }

    Exception? lastException;
    String? lastFailureReason;

    for (final strategy in strategies) {
      if (cancelToken?.isCancelled == true) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: url),
          reason: 'Request cancelled',
        );
      }
      attempts++;

      try {
        if (kDebugMode) {
          developer.log(
            '[AdaptiveFetcher] 尝试阶段 $attempts: ${strategy.name}',
            name: 'AdaptiveFetcher',
          );
        }

        final response = await _executeStrategy(
          strategy: strategy,
          url: url,
          method: method,
          headers: headers,
          body: body,
          requestCharset: requestCharset,
          responseCharset: responseCharset,
          timeout: timeout,
          statusRetries: statusRetries,
          cancelToken: cancelToken,
          webViewDelayTime: webViewDelayTime,
        );

        final detection = _antiBotHandler.detectOnly(response);
        if (detection == AntiBotDetectionResult.cloudflareChallenge) {
          stopwatch.stop();
          return AdaptiveFetchResult(
            response: NetworkStrResponse.withAntiBotError(
              base: response,
              antiBotError: '站点要求进行 Cloudflare 或其他人机验证，请完成验证后重试。',
            ),
            usedStrategy: strategy,
            attempts: attempts,
            fromCachedStrategy: strategy == cachedStrategy,
            elapsedMs: stopwatch.elapsedMilliseconds,
          );
        }

        // 空的成功响应交给业务层按操作语义处理。
        if (response.isSuccess && (response.body?.trim().isEmpty ?? true)) {
          _strategyCache.recordSuccess(url, strategy);
          _domainFailureGate.recordSuccess(host);
          stopwatch.stop();
          return AdaptiveFetchResult(
            response: response,
            usedStrategy: strategy,
            attempts: attempts,
            fromCachedStrategy: strategy == cachedStrategy,
            elapsedMs: stopwatch.elapsedMilliseconds,
          );
        }

        if (detection == AntiBotDetectionResult.normalPage) {
          // 成功！记录策略
          _strategyCache.recordSuccess(url, strategy);

          stopwatch.stop();

          if (kDebugMode) {
            developer.log(
              '[AdaptiveFetcher] 成功: ${strategy.name}, 耗时: ${stopwatch.elapsedMilliseconds}ms',
              name: 'AdaptiveFetcher',
            );
          }

          _domainFailureGate.recordSuccess(host);

          return AdaptiveFetchResult(
            response: response,
            usedStrategy: strategy,
            attempts: attempts,
            fromCachedStrategy: strategy == cachedStrategy,
            elapsedMs: stopwatch.elapsedMilliseconds,
          );
        }

        // 检测到反爬页面，记录并继续下一阶段（只有反爬检测才升级 WebView）

        // A login form is actionable only in the foreground flow. Background
        // searches must not open a hidden WebView; return a typed semantic
        // failure so the caller can guide the user through explicit login.
        if (detection == AntiBotDetectionResult.loginRequired &&
            !autoResolveLoginRequired) {
          stopwatch.stop();
          return AdaptiveFetchResult(
            response: NetworkStrResponse.withAntiBotError(
              base: response,
              antiBotError: '该页面需要登录，请先在浏览器中登录后重试。',
            ),
            usedStrategy: strategy,
            attempts: attempts,
            fromCachedStrategy: strategy == cachedStrategy,
            elapsedMs: stopwatch.elapsedMilliseconds,
          );
        }
        lastFailureReason = detection.name;

        if (detection == AntiBotDetectionResult.loginRequired) {
          _strategyCache.recordFailure(
            url,
            strategy,
            'loginRequired',
            requiresCookie: true,
          );
        } else {
          _strategyCache.recordFailure(url, strategy, detection.name);
        }

        if (strategy == DomainStrategyType.webView) {
          throw Exception('WebView 返回反爬验证页面(${detection.name})');
        }

        // Probe only once HTTP has produced an escalation signal. If this
        // request already tried a cached WebView strategy, do not probe twice.
        if (!startsWithWebView && cancelToken?.isCancelled != true) {
          webViewReady = await _ensureWebViewRuntimeReady();
        }
        if (cancelToken?.isCancelled == true) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: url),
            reason: 'Request cancelled',
          );
        }
        if (!webViewReady) {
          // 已经没有下一阶段时做“硬/软”分流：
          // - 登录页：必须依赖 WebView，继续抛错。
          // - 软信号（probe/jsRequired/unknown）：降级返回 HTTP 结果，避免失败率被放大。
          if (detection == AntiBotDetectionResult.loginRequired) {
            throw WebViewUnavailableException(
              '检测到反爬验证(${detection.name})，但当前环境不可用 WebView 进行验证',
              stage: 'antiBot',
              platform: defaultTargetPlatform.name,
              antiBotDetection: detection.name,
            );
          }

          if (kDebugMode) {
            developer.log(
              '[AdaptiveFetcher] 检测到软反爬信号(${detection.name})且无可用 WebView，降级继续使用 HTTP 结果',
              name: 'AdaptiveFetcher',
              level: 900,
            );
          }

          // 直接返回当前 HTTP 响应（不再硬失败）
          _strategyCache.recordSuccess(url, strategy);
          stopwatch.stop();
          return AdaptiveFetchResult(
            response: response,
            usedStrategy: strategy,
            attempts: attempts,
            fromCachedStrategy: strategy == cachedStrategy,
            elapsedMs: stopwatch.elapsedMilliseconds,
          );
        }

        if (kDebugMode) {
          developer.log(
            '[AdaptiveFetcher] 检测到反爬: ${detection.name}, 继续下一阶段',
            name: 'AdaptiveFetcher',
          );
        }

        // 阶段间延迟
        await Future.delayed(_stageDelay);
      } catch (e) {
        lastException = e is Exception ? e : Exception(e.toString());
        lastFailureReason = e.toString();

        _strategyCache.recordFailure(url, strategy, e.toString());
        if (recordDomainFailures && _shouldRecordDomainFailure(e)) {
          _domainFailureGate.recordFailure(host);
        }

        if (kDebugMode) {
          developer.log(
            '[AdaptiveFetcher] 阶段 ${strategy.name} 失败: $e',
            name: 'AdaptiveFetcher',
            level: 900,
          );
        }

        // 检查是否取消
        if (cancelToken?.isCancelled == true) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: url),
            reason: 'Request cancelled',
          );
        }

        // [优化] 网络错误不升级 WebView，直接抛出异常
        // 只有反爬检测（在 try 块内处理）才会升级到 WebView
        // 网络超时、连接失败等问题，WebView 也解决不了
        if (strategy == DomainStrategyType.http) {
          if (kDebugMode) {
            developer.log(
              '[AdaptiveFetcher] HTTP 网络错误，不升级 WebView（WebView 无法解决网络问题）',
              name: 'AdaptiveFetcher',
            );
          }
          // 直接抛出，不尝试 WebView
          rethrow;
        }
      }
    }

    // 所有阶段都失败（走到这里说明是反爬检测失败，不是网络错误）
    stopwatch.stop();

    // 标记需要 WebView（下次直接从 WebView 开始）
    // 仅当当前运行时可用 WebView 时标记，避免在测试/无 UI 环境污染策略缓存。
    if (webViewReady) {
      _strategyCache.markRequiresWebView(url);
    }

    if (kDebugMode) {
      AppLogger.instance.error(
        '[AdaptiveFetcher] 所有阶段失败: $url, 原因: $lastFailureReason',
      );
    }

    throw lastException ??
        Exception('All fetch stages failed: $lastFailureReason');
  }

  /// 执行特定策略的请求
  Future<NetworkStrResponse> _executeStrategy({
    required DomainStrategyType strategy,
    required String url,
    required String method,
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    required Duration timeout,
    int statusRetries = 0,
    CancelToken? cancelToken,
    Duration webViewDelayTime = Duration.zero,
  }) async {
    switch (strategy) {
      case DomainStrategyType.http:
        return await _executeHttp(
          url: url,
          method: method,
          headers: headers,
          body: body,
          requestCharset: requestCharset,
          responseCharset: responseCharset,
          timeout: timeout,
          statusRetries: statusRetries,
          cancelToken: cancelToken,
        );

      case DomainStrategyType.webView:
        return await _executeWebView(
          url: url,
          headers: headers,
          timeout: timeout,
          cancelToken: cancelToken,
          delayTime: webViewDelayTime,
        );
    }
  }

  /// 检查并尝试准备 WebView 运行时（带进程级能力缓存）。
  ///
  /// 状态机：
  ///   unknown → available (初次初始化 + 控制器获取成功)
  ///   unknown → unavailable (初始化/控制器异常)
  ///   available → unavailable (MissingPluginException from acquire/load/evaluate)
  ///
  /// 一旦变为 unavailable，进程生命周期内不再重试。
  Future<bool> _ensureWebViewRuntimeReady() async {
    // —— 快速路径：缓存已决 ——
    if (_webViewCapability == _WebViewCapabilityState.available) return true;
    if (_webViewCapability == _WebViewCapabilityState.unavailable) return false;

    // —— unknown：探测 ——
    // 注入的测试服务跳过全局工厂检查
    if (_injectedWebViewInitialized == true) {
      _webViewCapability = _WebViewCapabilityState.available;
      return true;
    }

    try {
      await _initializeWebView();
      // 标记为 available：让第一次真实的 WebView 执行来分类能力。
      // isPlatformAvailable 是轻量检查，不触发真正的插件通道；
      // 实际能力由 _executeWebView 中的 MissingPluginException 分类。
      _webViewCapability = _WebViewCapabilityState.available;
      return true;
    } on MissingPluginException catch (e) {
      if (kDebugMode) {
        developer.log(
          '[AdaptiveFetcher] WebView 初始化失败 (MissingPlugin): $e',
          name: 'AdaptiveFetcher',
          level: 900,
        );
      }
      _webViewCapability = _WebViewCapabilityState.unavailable;
      _webViewUnavailableReason = e.toString();
      _webViewUnavailableStage = 'initialize';
      return false;
    } on WebViewUnavailableException catch (e) {
      if (kDebugMode) {
        developer.log(
          '[AdaptiveFetcher] WebView 初始化失败 (WebViewUnavailable): $e',
          name: 'AdaptiveFetcher',
          level: 900,
        );
      }
      _webViewCapability = _WebViewCapabilityState.unavailable;
      _webViewUnavailableReason = e.message;
      _webViewUnavailableStage = e.stage ?? 'initialize';
      return false;
    } catch (e) {
      // 其他错误（StateError、超时等）不标记为 unavailable，
      // 保留 unknown 状态允许未来的成功探测。
      if (kDebugMode) {
        developer.log(
          '[AdaptiveFetcher] WebView 初始化遇到暂时错误（保持 unknown）: $e',
          name: 'AdaptiveFetcher',
          level: 900,
        );
      }
      return false;
    }
  }

  /// HTTP 请求（带 Cookie 管理）
  ///
  /// Cookie 处理流程：
  /// 1. 请求前：从 CookieManager 获取 Cookie 并附加到请求头
  /// 2. 请求后：从响应头提取 Set-Cookie 并保存到 CookieManager
  Future<NetworkStrResponse> _executeHttp({
    required String url,
    required String method,
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    required Duration timeout,
    int statusRetries = 0,
    CancelToken? cancelToken,
  }) async {
    // 确保 CookieManager 已初始化
    await _cookieManager.initialize();

    final inputHeaders = headers == null
        ? <String, String>{}
        : _normalizeHeaderKeys(headers);

    // 构建请求头
    final requestHeaders = <String, dynamic>{
      // 默认 UA（如果调用方没传）
      if (_getHeaderIgnoreCase(inputHeaders, 'User-Agent') == null)
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      ...inputHeaders,
    };

    // 附加 Cookie（合并持久 + Session）
    final existingCookie = _cookieManager.getCookie(url);
    if (existingCookie != null && existingCookie.isNotEmpty) {
      // 合并调用方传入的 Cookie 和存储的 Cookie
      final headerCookie = _getHeaderIgnoreCase(requestHeaders, 'Cookie');
      _removeHeaderIgnoreCase(requestHeaders, 'Cookie');

      if (headerCookie != null && headerCookie.isNotEmpty) {
        final merged = _cookieManager.mergeRequestCookies(
          existingCookie,
          headerCookie,
        );
        if (merged != null && merged.isNotEmpty) {
          requestHeaders['Cookie'] = _cookieManager.limitCookieSize(
            merged,
            maxSize: CookieManager.maxRequestCookieSize,
            preferAuthCookies: true,
          );
        }
      } else {
        requestHeaders['Cookie'] = _cookieManager.limitCookieSize(
          existingCookie,
          maxSize: CookieManager.maxRequestCookieSize,
          preferAuthCookies: true,
        );
      }

      if (kDebugMode) {
        developer.log(
          '[AdaptiveFetcher] 附加 Cookie: ${existingCookie.length} 字符',
          name: 'AdaptiveFetcher',
        );
      }
    }

    final response = await _httpClient.request(
      url: url,
      method: method,
      headers: requestHeaders,
      data: body,
      requestCharset: requestCharset,
      responseCharset: responseCharset,
      timeout: timeout,
      statusRetries: statusRetries,
      enableCookieJar: true,
      cancelToken: cancelToken,
    );

    // 保存响应中的 Set-Cookie
    final setCookies = response.headers['set-cookie'];
    if (setCookies != null && setCookies.isNotEmpty) {
      final headersMap = <String, List<String>>{'set-cookie': setCookies};
      await _cookieManager.saveCookiesFromHeaders(headersMap, url);

      if (kDebugMode) {
        developer.log(
          '[AdaptiveFetcher] 保存 ${setCookies.length} 条 Set-Cookie',
          name: 'AdaptiveFetcher',
        );
      }
    }

    return NetworkStrResponse.fromResponse(response);
  }

  /// WebView 请求（带 Cookie 同步和并发控制）
  ///
  /// 使用 WebViewConcurrencyController 限制同时进行的 WebView 请求数量，避免：
  /// - 内存不足导致崩溃
  /// - WebView 资源竞争
  /// - 系统资源耗尽
  Future<NetworkStrResponse> _executeWebView({
    required String url,
    Map<String, String>? headers,
    required Duration timeout,
    CancelToken? cancelToken,
    Duration delayTime = Duration.zero,
  }) async {
    // —— 如果能力缓存已标记 unavailable，直接抛出，不再尝试 ——
    if (_webViewCapability == _WebViewCapabilityState.unavailable) {
      throw WebViewUnavailableException(
        'WebView 不可用：${_webViewUnavailableReason ?? "未知原因"}',
        stage: _webViewUnavailableStage,
        platform: defaultTargetPlatform.name,
      );
    }

    return await WebViewConcurrencyController.instance.execute(() async {
      // 先注入 Cookie 到 WebView
      await _cookieSyncManager.applyToWebView(url);

      // 缩短 WebView 超时时间，避免长时间占用资源
      // 最长 30 秒，避免单个请求阻塞太久
      final effectiveTimeout = timeout > const Duration(seconds: 30)
          ? const Duration(seconds: 30)
          : timeout;

      try {
        final source = await _webViewService.getSource(
          url: url,
          headers: headers,
          timeout: effectiveTimeout,
          delayTime: delayTime,
          cancelToken: cancelToken,
        );

        if (source == null || source.isEmpty) {
          throw Exception('WebView returned empty content');
        }

        // 同步 Cookie 回 HTTP 存储
        await _cookieSyncManager.syncFromWebView(url);

        // 成功 → 标记能力为 available
        _webViewCapability = _WebViewCapabilityState.available;

        return NetworkStrResponse.fromHtml(
          body: source,
          url: url,
          statusCode: 200,
        );
      } on MissingPluginException catch (e) {
        // 分类为 WebView 不可用
        _webViewCapability = _WebViewCapabilityState.unavailable;
        _webViewUnavailableReason = e.toString();
        _webViewUnavailableStage = 'loadUrl';
        throw WebViewUnavailableException(
          e.toString(),
          stage: 'loadUrl',
          platform: defaultTargetPlatform.name,
        );
      } on WebViewUnavailableException catch (e) {
        // 从 RealWebViewService 抛出的已分类异常 → 保持能力缓存并持久化阶段/原因
        _webViewCapability = _WebViewCapabilityState.unavailable;
        _webViewUnavailableStage = e.stage ?? _webViewUnavailableStage;
        _webViewUnavailableReason = e.message;
        rethrow;
      } catch (e) {
        if (WebViewControllerLifecycle.isDisposedControllerError(e)) {
          _webViewCapability = _WebViewCapabilityState.unavailable;
          _webViewUnavailableReason = e.toString();
          _webViewUnavailableStage = 'disposedController';
          throw WebViewUnavailableException(
            e.toString(),
            stage: 'disposedController',
            platform: defaultTargetPlatform.name,
          );
        }
        rethrow;
      }
    }, cancelToken: cancelToken);
  }

  /// 清除域名策略缓存
  void clearStrategyCache() {
    _strategyCache.clearAll();
  }

  /// 获取策略缓存统计
  Map<String, dynamic> getStrategyStats() {
    return _strategyCache.getStats();
  }

  bool _isHardNetworkFailure(Object error) {
    if (error is DioException) {
      return error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout;
    }
    final String message = error.toString().toLowerCase();
    return message.contains('connection refused') ||
        message.contains('failed host lookup') ||
        message.contains('connection timeout') ||
        message.contains('receive timeout');
  }

  bool _shouldRecordDomainFailure(Object error) {
    if (_isHardNetworkFailure(error)) {
      return true;
    }

    final String message = error.toString().toLowerCase();
    return message.contains('webview source retrieval timed out') ||
        message.contains('probepage') ||
        message.contains('反爬验证页面') ||
        message.contains('webview returned empty content');
  }

  @visibleForTesting
  bool shouldRecordDomainFailureForTesting(Object error) {
    return _shouldRecordDomainFailure(error);
  }

  String? _getHeaderIgnoreCase(Map<String, dynamic> headers, String name) {
    final target = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) {
        return entry.value.toString();
      }
    }
    return null;
  }

  void _removeHeaderIgnoreCase(Map<String, dynamic> headers, String name) {
    final target = name.toLowerCase();
    final keys = headers.keys.where((k) => k.toLowerCase() == target).toList();
    for (final key in keys) {
      headers.remove(key);
    }
  }

  Map<String, String> _normalizeHeaderKeys(Map<String, String> headers) {
    if (headers.isEmpty) return headers;

    const canonicalMap = <String, String>{
      'cookie': 'Cookie',
      'user-agent': 'User-Agent',
      'content-type': 'Content-Type',
      'referer': 'Referer',
      'origin': 'Origin',
    };

    final normalized = <String, String>{};
    String? mergedCookie;

    headers.forEach((key, value) {
      final canonicalKey = canonicalMap[key.toLowerCase()] ?? key;
      if (canonicalKey == 'Cookie') {
        mergedCookie =
            _cookieManager.mergeCookies(mergedCookie, value) ?? value;
        return;
      }
      normalized[canonicalKey] = value;
    });

    if (mergedCookie != null && mergedCookie!.isNotEmpty) {
      normalized['Cookie'] = mergedCookie!;
    }

    return normalized;
  }
}
