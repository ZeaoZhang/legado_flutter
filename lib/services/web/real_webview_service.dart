import 'dart:async';

import 'package:dio/dio.dart' show CancelToken, DioException, RequestOptions;
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/web/chapter_dom_readiness.dart';
import 'package:legado_ios/services/web/webview_controller_lifecycle.dart';
import 'package:legado_ios/services/javascript/js_security_config.dart';
import 'package:legado_ios/services/network/cookie_sync_manager.dart';
import 'package:legado_ios/services/web/headless_webview_service.dart';
import 'package:legado_ios/services/web/webview_cache.dart';
import 'package:legado_ios/services/web/webview_overlay_manager.dart';
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/utils/logger.dart';

Future<T> _awaitCancelable<T>(
  Future<T> operation,
  CancelToken? cancelToken, {
  Future<void> Function()? onCancel,
}) {
  if (cancelToken == null) return operation;
  final completer = Completer<T>();
  var cancellationStarted = false;

  operation.then<void>(
    (value) {
      if (!cancellationStarted && !completer.isCompleted) {
        completer.complete(value);
      }
    },
    onError: (Object error, StackTrace stackTrace) {
      if (!cancellationStarted && !completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    },
  );
  cancelToken.whenCancel.then<void>((error) async {
    if (completer.isCompleted) return;
    cancellationStarted = true;
    try {
      await onCancel?.call();
    } catch (_) {
      // The WebView may already have been disposed by its owner.
    }
    if (!completer.isCompleted) completer.completeError(error);
  });

  return completer.future;
}

void _consumeCompleterErrors<T>(Completer<T> completer) {
  unawaited(
    completer.future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
  );
}

/// 信号量实现（并发控制）
class _WebViewSemaphore {
  final int _maxConcurrent;
  int _currentCount = 0;
  final List<Completer<void>> _waitQueue = [];

  _WebViewSemaphore(this._maxConcurrent);

  Future<void> acquire({CancelToken? cancelToken}) async {
    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: ''),
            reason: 'Request cancelled before WebView service queue',
          );
    }
    if (_currentCount < _maxConcurrent) {
      _currentCount++;
      if (cancelToken?.isCancelled == true) {
        release();
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: ''),
              reason: 'Request cancelled before WebView service start',
            );
      }
      return;
    }

    final completer = Completer<void>();
    _waitQueue.add(completer);
    try {
      final waiters = <Future<void>>[completer.future];
      if (cancelToken != null) {
        waiters.add(cancelToken.whenCancel.then<void>((error) => throw error));
      }
      await Future.any<void>(waiters);
    } catch (_) {
      if (!_waitQueue.remove(completer)) _wakeNextOrRelease();
      rethrow;
    }
    if (cancelToken?.isCancelled == true) {
      _wakeNextOrRelease();
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: ''),
            reason: 'Request cancelled in WebView service queue',
          );
    }
  }

  void release() {
    if (_waitQueue.isNotEmpty) {
      final completer = _waitQueue.removeAt(0);
      completer.complete();
    } else if (_currentCount > 0) {
      _currentCount--;
    }
  }

  void _wakeNextOrRelease() {
    if (_waitQueue.isNotEmpty) {
      _waitQueue.removeAt(0).complete();
    } else if (_currentCount > 0) {
      _currentCount--;
    }
  }

  int get currentCount => _currentCount;
  int get waitingCount => _waitQueue.length;
}

/// 真实 WebView 服务（iOS/macOS 平台）
///
/// 使用非 headless 的 InAppWebView，挂到隐藏 Overlay，
/// 模拟真实浏览器环境，绕过 headless 检测。
///
/// 与 Kotlin 版 BackstageWebView 对齐：
/// - 使用真实 WebView（非 headless）
/// - 在 UI 线程操作（通过 Overlay）
/// - 支持 Cookie 同步
/// - 支持 JS 执行重试（30 次）
class RealWebViewService implements WebViewService {
  static RealWebViewService? _instance;

  /// 获取单例实例
  static RealWebViewService get instance {
    _instance ??= RealWebViewService._();
    return _instance!;
  }

  final WebViewOverlayManager _overlayManager;
  final _WebViewSemaphore _semaphore;
  late final WebViewCache _cache;
  late JsSecurityConfig _securityConfig;

  String? _lastExtractedCookies;
  RedirectInfo? _lastRedirectInfo;

  RealWebViewService._()
    : _overlayManager = WebViewOverlayManager.instance,
      // Hidden overlay mode currently owns a single shared WebView instance.
      // Serialize access here so concurrent source searches queue instead of
      // throwing "WebView is already in use".
      _semaphore = _WebViewSemaphore(1) {
    _cache = WebViewCache(maxSize: 50, defaultTtl: const Duration(minutes: 5));
    _securityConfig = kReleaseMode
        ? JsSecurityConfig.production
        : JsSecurityConfig.development;

    if (kDebugMode) {
      AppLogger.instance.debug('[RealWebViewService] Initialized');
    }
  }

  @override
  String? get lastExtractedCookies => _lastExtractedCookies;

  @override
  RedirectInfo? get lastRedirectInfo => _lastRedirectInfo;

  @override
  JsSecurityConfig get securityConfig => _securityConfig;

  @override
  void updateSecurityConfig(JsSecurityConfig config) {
    _securityConfig = config;
  }

  @override
  bool isPlatformAvailable() {
    try {
      return InAppWebViewPlatform.instance != null;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RealWebViewService] Platform not available: $e',
        );
      }
      return false;
    }
  }

  Future<T> _retryOnceAfterDisposedController<T>({
    required String operation,
    required Future<T> Function() run,
  }) async {
    try {
      return await run();
    } catch (e) {
      if (!WebViewControllerLifecycle.isDisposedControllerError(e)) {
        rethrow;
      }

      await _overlayManager.invalidateController(
        reason: '$operation failed with disposed controller: $e',
      );

      try {
        return await run();
      } catch (secondError) {
        if (WebViewControllerLifecycle.isDisposedControllerError(secondError)) {
          throw WebViewUnavailableException(
            secondError.toString(),
            stage: operation,
            platform: defaultTargetPlatform.name,
          );
        }
        rethrow;
      }
    }
  }

  /// JS 结果归一化
  ///
  /// 对齐 Android: StringEscapeUtils.unescapeJson()
  String _normalizeJsResult(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'null') return '';

    if (raw.startsWith('"') && raw.endsWith('"')) {
      try {
        return raw
            .substring(1, raw.length - 1)
            .replaceAll(r'\"', '"')
            .replaceAll(r'\\', '\\')
            .replaceAll(r'\/', '/')
            .replaceAll(r'\n', '\n')
            .replaceAll(r'\r', '\r')
            .replaceAll(r'\t', '\t');
      } catch (_) {
        return raw.substring(1, raw.length - 1);
      }
    }

    return raw;
  }

  @override
  Future<String?> getSource({
    String? html,
    String? url,
    String? js,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    String? chapterContentRule,
    CancelToken? cancelToken,
  }) async {
    if (html == null && url == null) {
      throw ArgumentError('Either html or url must be provided');
    }

    // 域名验证
    if (url != null && !_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // JS 验证
    if (js != null && js.isNotEmpty) {
      final validationError = _securityConfig.validateCode(js);
      if (validationError != null) {
        throw SecurityException(validationError);
      }
    }

    // 超时验证
    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url ?? ''),
            reason: 'Request cancelled before WebView source lookup',
          );
    }

    final paragraphRule =
        html == null &&
            (js == null || js.isEmpty) &&
            (sourceRegex == null || sourceRegex.isEmpty) &&
            chapterParagraphSelector(chapterContentRule) != null
        ? chapterContentRule
        : null;
    // The chapter cache already owns parsed bodies. Do not mix a filtered
    // paragraph snapshot with raw HTML cached for other rules at this URL.
    final cacheable = (js == null || js.isEmpty) && paragraphRule == null;
    if (cacheable) {
      final cachedResult = _cache.get(url, html);
      if (cachedResult != null) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RealWebViewService] ✓ Cache hit (${cachedResult.length} chars)',
          );
        }
        return cachedResult;
      }
    }

    return await _retryOnceAfterDisposedController(
      operation: 'getSource',
      run: () async {
        // 获取信号量
        await _semaphore.acquire(cancelToken: cancelToken);

        var controllerAcquired = false;
        try {
          // 获取 WebView 控制器
          final controller = await _overlayManager.acquireWebView();
          controllerAcquired = true;

          // 注入 Cookie
          if (url != null) {
            try {
              await CookieSyncManager.instance.applyToWebView(url);
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[RealWebViewService] ✓ Cookie injected',
                );
              }
            } catch (e) {
              if (kDebugMode) {
                AppLogger.instance.warning(
                  '[RealWebViewService] Cookie injection failed (ignored): $e',
                );
              }
            }
          }

          // 加载并获取源码
          final result = await _loadAndGetSource(
            controller: controller,
            url: url,
            html: html,
            js: js,
            headers: headers,
            timeout: validatedTimeout,
            delayTime: delayTime,
            trackRedirect: trackRedirect,
            chapterContentRule: paragraphRule,
            cancelToken: cancelToken,
          );

          // 同步 Cookie 回 HTTP 存储
          if (url != null) {
            try {
              await CookieSyncManager.instance.syncFromWebView(url);
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[RealWebViewService] ✓ Cookie synced back',
                );
              }
            } catch (e) {
              if (kDebugMode) {
                AppLogger.instance.warning(
                  '[RealWebViewService] Cookie sync failed (ignored): $e',
                );
              }
            }
          }

          // 缓存结果
          if (cacheable && result != null && result.isNotEmpty) {
            _cache.put(url, html, result);
          }

          return result;
        } on MissingPluginException catch (e) {
          throw WebViewUnavailableException(
            e.toString(),
            stage: controllerAcquired ? 'loadUrl' : 'acquireController',
            platform: defaultTargetPlatform.name,
          );
        } finally {
          // 仅当成功获取控制器后才释放，避免在初始化失败时操作未获得的控制器
          if (controllerAcquired) {
            _overlayManager.releaseWebView();
          }
          _semaphore.release();
        }
      },
    );
  }

  /// 加载页面并获取源码
  ///
  /// 对齐 Kotlin 版 BackstageWebView.HtmlWebViewClient：
  /// - 默认延迟 1 秒 + delayTime，等待异步正文加载
  /// - JS 执行带重试（最多 30 次）
  Future<String?> _loadAndGetSource({
    required InAppWebViewController controller,
    String? url,
    String? html,
    String? js,
    Map<String, String>? headers,
    required Duration timeout,
    required Duration delayTime,
    required bool trackRedirect,
    required String? chapterContentRule,
    CancelToken? cancelToken,
  }) async {
    final completer = Completer<String?>();
    _consumeCompleterErrors(completer);
    String? initialUrl = url;
    String? finalUrl;
    Future<void>? cancellationCleanup;
    var loadRevision = 0;
    bool ended() =>
        completer.isCompleted ||
        cancellationCleanup != null ||
        cancelToken?.isCancelled == true;

    Future<void> cancelWebView() {
      return cancellationCleanup ??= (() async {
        try {
          await controller.stopLoading();
        } catch (_) {
          // The WebView may already have been disposed by its owner.
        }
      })();
    }

    cancelToken?.whenCancel.then((error) async {
      if (completer.isCompleted) return;
      await cancelWebView();
      if (!completer.isCompleted) completer.completeError(error);
    });

    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url ?? ''),
            reason: 'Request cancelled before WebView load',
          );
    }

    // 设置加载完成回调
    _overlayManager.setLoadStopCallback((currentUrl) async {
      if (ended()) return;
      // A redirect can finish while a previous load is still settling.
      final revision = ++loadRevision;
      bool finished() => ended() || revision != loadRevision;
      try {
        finalUrl = currentUrl?.toString();

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RealWebViewService] Load completed: $finalUrl',
          );
        }

        final activeRule = finalUrl == url ? chapterContentRule : null;
        final canCapture = await waitForWebViewSource(
          delayTime: delayTime,
          isFinished: finished,
        );
        if (!canCapture) return;

        // 执行可选的 JS
        if (js != null && js.isNotEmpty) {
          await controller.evaluateJavascript(source: js);
          await Future.delayed(const Duration(milliseconds: 500));
        }

        if (finished()) return;

        // 获取页面源码（带重试机制）
        // 对齐 Kotlin: EvalJsRunnable 最多重试 30 次
        String result = '';
        int retryCount = 0;
        const maxRetries = 30;
        final capture = chapterSourceScript(activeRule);

        while (retryCount < maxRetries && !finished()) {
          final source = await controller.evaluateJavascript(source: capture);

          result = _normalizeJsResult(source?.toString());

          if (result.isNotEmpty && result != 'null') {
            break;
          }

          retryCount++;
          if (retryCount < maxRetries) {
            await Future.delayed(const Duration(seconds: 1));
          }
        }

        if (finished()) return;
        // 保存重定向信息
        if (trackRedirect) {
          _lastRedirectInfo = RedirectInfo(
            initialUrl: initialUrl,
            finalUrl: finalUrl,
          );
        }

        // 提取 Cookie
        await _extractCookies(controller, finalUrl ?? url);

        if (!finished()) {
          completer.complete(result);
        }
      } on MissingPluginException catch (e) {
        if (!finished()) {
          completer.completeError(
            WebViewUnavailableException(
              e.toString(),
              stage: 'evaluateJavascript',
              platform: defaultTargetPlatform.name,
            ),
          );
        }
      } catch (e, stackTrace) {
        if (!finished()) {
          if (kDebugMode) {
            AppLogger.instance.error(
              '[RealWebViewService] Error in onLoadStop: $e',
              e,
              stackTrace,
            );
          }
          completer.completeError(e);
        }
      }
    });

    // 设置错误回调
    _overlayManager.setErrorCallback((request, error) {
      if (!completer.isCompleted) {
        if (kDebugMode) {
          AppLogger.instance.error(
            '[RealWebViewService] Load error: ${error.description}',
          );
        }
        // 不立即报错，某些资源加载失败是正常的
      }
    });
    // 加载 URL 或 HTML
    try {
      if (html != null) {
        await _awaitCancelable(
          controller.loadData(data: html),
          cancelToken,
          onCancel: cancelWebView,
        );
      } else if (url != null) {
        await _awaitCancelable(
          controller.loadUrl(
            urlRequest: URLRequest(url: WebUri(url), headers: headers),
          ),
          cancelToken,
          onCancel: cancelWebView,
        );
      }
    } on MissingPluginException catch (e) {
      if (!completer.isCompleted) {
        completer.completeError(
          WebViewUnavailableException(
            e.toString(),
            stage: html != null ? 'loadData' : 'loadUrl',
            platform: defaultTargetPlatform.name,
          ),
        );
      }
    } catch (e) {
      if (cancelToken?.isCancelled == true) rethrow;
      if (!completer.isCompleted) {
        completer.completeError(e);
      }
    }

    // 等待结果（带超时）
    return _awaitCancelable(
      completer.future.timeout(
        timeout,
        onTimeout: () async {
          if (kDebugMode) {
            AppLogger.instance.warning(
              '[RealWebViewService] Timeout after ${timeout.inSeconds}s',
            );
          }
          await cancelWebView();
          throw TimeoutException(
            'WebView source retrieval timed out after ${timeout.inSeconds}s',
            timeout,
          );
        },
      ),
      cancelToken,
      onCancel: cancelWebView,
    );
  }

  /// 提取 Cookie
  Future<void> _extractCookies(
    InAppWebViewController controller,
    String? url,
  ) async {
    if (url == null) return;

    try {
      final cookieManager = CookieManager.instance();
      final cookies = await cookieManager.getCookies(url: WebUri(url));

      if (cookies.isNotEmpty) {
        _lastExtractedCookies = cookies
            .map((c) => '${c.name}=${c.value}')
            .join('; ');
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RealWebViewService] Extracted ${cookies.length} cookies',
          );
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.warning(
          '[RealWebViewService] Cookie extraction failed: $e',
        );
      }
    }
  }

  @override
  Future<String?> executeJs({
    String? html,
    String? url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  }) async {
    if (html == null && url == null) {
      throw ArgumentError('Either html or url must be provided');
    }

    // 验证
    if (url != null && !_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    final validationError = _securityConfig.validateCode(js);
    if (validationError != null) {
      throw SecurityException(validationError);
    }

    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    return await _retryOnceAfterDisposedController(
      operation: 'executeJs',
      run: () async {
        await _semaphore.acquire(cancelToken: cancelToken);

        var controllerAcquired = false;
        try {
          final controller = await _overlayManager.acquireWebView();
          controllerAcquired = true;

          if (url != null) {
            try {
              await CookieSyncManager.instance.applyToWebView(url);
            } catch (_) {}
          }

          final result = await _loadAndExecuteJs(
            controller: controller,
            url: url,
            html: html,
            js: js,
            headers: headers,
            timeout: validatedTimeout,
            delayTime: delayTime,
            trackRedirect: trackRedirect,
            cancelToken: cancelToken,
          );

          if (url != null) {
            try {
              await CookieSyncManager.instance.syncFromWebView(url);
            } catch (_) {}
          }

          return result;
        } finally {
          if (controllerAcquired) _overlayManager.releaseWebView();
          _semaphore.release();
        }
      },
    );
  }

  Future<String?> _loadAndExecuteJs({
    required InAppWebViewController controller,
    String? url,
    String? html,
    required String js,
    Map<String, String>? headers,
    required Duration timeout,
    required Duration delayTime,
    required bool trackRedirect,
    CancelToken? cancelToken,
  }) async {
    final completer = Completer<String?>();
    _consumeCompleterErrors(completer);
    String? initialUrl = url;
    String? finalUrl;

    Future<void>? cancellationCleanup;
    Future<void> cancelWebView() {
      return cancellationCleanup ??= (() async {
        try {
          await controller.stopLoading();
        } catch (_) {
          // The WebView may already have been disposed by its owner.
        }
      })();
    }

    cancelToken?.whenCancel.then((error) async {
      if (completer.isCompleted) return;
      await cancelWebView();
      if (!completer.isCompleted) completer.completeError(error);
    });

    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url ?? ''),
            reason: 'Request cancelled before WebView JavaScript execution',
          );
    }

    _overlayManager.setLoadStopCallback((currentUrl) async {
      try {
        if (completer.isCompleted) return;

        finalUrl = currentUrl?.toString();

        const baseDelay = Duration(seconds: 1);
        final totalDelay = baseDelay + delayTime;
        await Future.delayed(totalDelay);

        if (completer.isCompleted) return;

        // 执行 JS
        final result = await controller.evaluateJavascript(source: js);
        final normalizedResult = _normalizeJsResult(result?.toString());

        if (trackRedirect) {
          _lastRedirectInfo = RedirectInfo(
            initialUrl: initialUrl,
            finalUrl: finalUrl,
          );
        }

        await _extractCookies(controller, finalUrl ?? url);

        if (!completer.isCompleted) {
          completer.complete(normalizedResult);
        }
      } catch (e) {
        if (!completer.isCompleted) {
          completer.completeError(e);
        }
      }
    });

    try {
      if (html != null) {
        await _awaitCancelable(
          controller.loadData(data: html),
          cancelToken,
          onCancel: cancelWebView,
        );
      } else if (url != null) {
        await _awaitCancelable(
          controller.loadUrl(
            urlRequest: URLRequest(url: WebUri(url), headers: headers),
          ),
          cancelToken,
          onCancel: cancelWebView,
        );
      }
    } catch (e) {
      if (cancelToken?.isCancelled == true) rethrow;
      if (!completer.isCompleted) {
        completer.completeError(e);
      }
    }

    return _awaitCancelable(
      completer.future.timeout(
        timeout,
        onTimeout: () async {
          try {
            await controller.stopLoading();
          } catch (_) {
            // The WebView may have been disposed while the timeout fired.
          }
          throw TimeoutException('JS execution timed out', timeout);
        },
      ),
      cancelToken,
      onCancel: cancelWebView,
    );
  }

  @override
  Future<String?> getOverrideUrl({
    String? html,
    String? url,
    String? js,
    required String overrideUrlRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    if (html == null && url == null) {
      throw ArgumentError('Either html or url must be provided');
    }

    if (url != null && !_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    final validatedTimeout = _securityConfig.validateTimeout(timeout);
    final regex = RegExp(overrideUrlRegex);

    return await _retryOnceAfterDisposedController(
      operation: 'getOverrideUrl',
      run: () async {
        await _semaphore.acquire(cancelToken: cancelToken);

        var controllerAcquired = false;
        try {
          final controller = await _overlayManager.acquireWebView();
          controllerAcquired = true;
          final completer = Completer<String?>();
          _consumeCompleterErrors(completer);
          Future<void>? cancellationCleanup;

          Future<void> cancelWebView() {
            return cancellationCleanup ??= (() async {
              try {
                await controller.stopLoading();
              } catch (_) {
                // The WebView may already have been disposed by its owner.
              }
            })();
          }

          cancelToken?.whenCancel.then((error) async {
            if (completer.isCompleted) return;
            await cancelWebView();
            if (!completer.isCompleted) completer.completeError(error);
          });
          if (cancelToken?.isCancelled == true) {
            throw cancelToken?.cancelError ??
                DioException.requestCancelled(
                  requestOptions: RequestOptions(path: url ?? ''),
                  reason: 'Request cancelled before redirect sniffing',
                );
          }

          if (url != null) {
            try {
              await CookieSyncManager.instance.applyToWebView(url);
            } catch (_) {}
          }
          if (cancelToken?.isCancelled == true) {
            throw cancelToken!.cancelError ??
                DioException.requestCancelled(
                  requestOptions: RequestOptions(path: url ?? ''),
                  reason: 'Request cancelled before redirect sniffing load',
                );
          }

          // 监听 URL 变化
          _overlayManager.setLoadStartCallback((loadUrl) {
            if (completer.isCompleted) return;
            final urlStr = loadUrl?.toString() ?? '';
            if (regex.hasMatch(urlStr)) {
              completer.complete(urlStr);
            }
          });

          _overlayManager.setLoadStopCallback((loadUrl) async {
            if (completer.isCompleted) return;
            final urlStr = loadUrl?.toString() ?? '';
            if (regex.hasMatch(urlStr)) {
              completer.complete(urlStr);
            }

            // 执行可选的 JS
            if (js != null && js.isNotEmpty) {
              await Future.delayed(const Duration(seconds: 1));
              if (!completer.isCompleted) {
                await controller.evaluateJavascript(source: js);
              }
            }
          });

          try {
            if (html != null) {
              await _awaitCancelable(
                controller.loadData(data: html),
                cancelToken,
                onCancel: cancelWebView,
              );
            } else if (url != null) {
              await _awaitCancelable(
                controller.loadUrl(
                  urlRequest: URLRequest(url: WebUri(url), headers: headers),
                ),
                cancelToken,
                onCancel: cancelWebView,
              );
            }
          } catch (e) {
            if (cancelToken?.isCancelled == true) rethrow;
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }

          return _awaitCancelable(
            completer.future.timeout(
              validatedTimeout,
              onTimeout: () async {
                try {
                  await controller.stopLoading();
                } catch (_) {
                  // The WebView may have been disposed while timing out.
                }
                return null;
              },
            ),
            cancelToken,
            onCancel: cancelWebView,
          );
        } finally {
          if (controllerAcquired) _overlayManager.releaseWebView();
          _semaphore.release();
        }
      },
    );
  }

  @override
  Future<List<String>> getLoadedResources({
    required String url,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = const Duration(seconds: 1),
  }) async {
    if (!_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    final validatedTimeout = _securityConfig.validateTimeout(timeout);
    // ignore: unused_local_variable - 预留用于后续资源过滤实现
    final regex = sourceRegex != null ? RegExp(sourceRegex) : null;
    final resources = <String>[];

    return await _retryOnceAfterDisposedController(
      operation: 'getLoadedResources',
      run: () async {
        await _semaphore.acquire();

        try {
          final controller = await _overlayManager.acquireWebView();
          final completer = Completer<List<String>>();

          try {
            await CookieSyncManager.instance.applyToWebView(url);
          } catch (_) {}

          _overlayManager.setLoadStopCallback((loadUrl) async {
            if (completer.isCompleted) return;

            await Future.delayed(delayTime);

            if (!completer.isCompleted) {
              completer.complete(resources);
            }
          });

          // 注意：InAppWebView 的资源加载监听需要额外设置
          // 这里简化实现，仅返回页面最终 URL

          try {
            await controller.loadUrl(
              urlRequest: URLRequest(url: WebUri(url), headers: headers),
            );
          } catch (e) {
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }

          return completer.future.timeout(
            validatedTimeout,
            onTimeout: () => resources,
          );
        } finally {
          _overlayManager.releaseWebView();
          _semaphore.release();
        }
      },
    );
  }

  @override
  Future<SourceResult?> getSourcePooled({
    String? html,
    String? url,
    String? js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
  }) async {
    final source = await getSource(
      html: html,
      url: url,
      js: js,
      headers: headers,
      timeout: timeout,
      delayTime: delayTime,
      trackRedirect: trackRedirect,
    );

    return SourceResult(source: source, redirectInfo: _lastRedirectInfo);
  }

  @override
  void clearCache() {
    _cache.clear();
    if (kDebugMode) {
      AppLogger.instance.debug('[RealWebViewService] Cache cleared');
    }
  }

  @override
  void clearExpiredCache() {
    _cache.clearExpired();
  }

  @override
  Map<String, dynamic> getCacheStats() {
    return _cache.getStats();
  }

  @override
  Future<Object?> evaluateJavaScript({
    required String url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  }) async {
    // 委托给 executeJs，返回结果
    final result = await executeJs(
      url: url,
      js: js,
      headers: headers,
      timeout: timeout,
      delayTime: delayTime,
      trackRedirect: trackRedirect,
      cancelToken: cancelToken,
    );
    return result;
  }

  @override
  Future<void> dispose() async {
    _cache.clear();
    _lastExtractedCookies = null;
    _lastRedirectInfo = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[RealWebViewService] Disposed');
    }
  }
}
