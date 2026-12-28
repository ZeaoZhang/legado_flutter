import 'dart:async';
import 'dart:developer' as developer;
import 'package:dio/dio.dart' show CancelToken, DioException, RequestOptions;
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/services/javascript/js_security_config.dart';
import 'package:legado_ios/services/network/cookie_sync_manager.dart';
import 'package:legado_ios/services/web/webview_cache.dart';
import 'package:legado_ios/services/web/webview_pool.dart';
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/utils/logger.dart';

Future<T> _awaitCancelable<T>(Future<T> operation, CancelToken? cancelToken) {
  if (cancelToken == null) return operation;
  return Future.any<T>(<Future<T>>[
    operation,
    cancelToken.whenCancel.then<T>((error) => throw error),
  ]);
}

void _consumeCompleterErrors<T>(Completer<T> completer) {
  unawaited(
    completer.future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
  );
}

/// 重定向信息结果类
///
/// 包含 WebView 加载过程中的重定向信息
class RedirectInfo {
  /// 初始请求的 URL
  final String? initialUrl;

  /// 最终加载完成的 URL
  final String? finalUrl;

  /// 是否发生了重定向
  final bool isRedirect;

  RedirectInfo({required this.initialUrl, required this.finalUrl})
    : isRedirect =
          initialUrl != null && finalUrl != null && initialUrl != finalUrl;

  @override
  String toString() {
    return 'RedirectInfo(initial: $initialUrl, final: $finalUrl, isRedirect: $isRedirect)';
  }
}

/// WebView 源码获取结果
///
/// 包含页面源码和重定向信息
class SourceResult {
  /// 页面 HTML 源码
  final String? source;

  /// 重定向信息
  final RedirectInfo? redirectInfo;

  SourceResult({required this.source, this.redirectInfo});
}

/// Headless WebView service for executing JavaScript in a browser context
///
/// This service provides WebView fallback capabilities for book sources
/// that require JavaScript execution in a real browser environment.
///
/// 实现 WebViewService 接口，与 RealWebViewService 共享统一 API
class HeadlessWebViewService implements WebViewService {
  static HeadlessWebViewService? _instance;
  late final JsSecurityConfig _securityConfig;
  late final WebViewCache _cache;

  /// 最后一次提取的Cookies（格式：name1=value1; name2=value2）
  String? _lastExtractedCookies;

  /// 获取最后一次提取的Cookies
  @override
  String? get lastExtractedCookies => _lastExtractedCookies;

  /// 检查 WebView 平台是否已初始化并可用
  ///
  /// 在测试环境中，flutter_inappwebview 的平台实现可能未初始化，
  /// 导致创建 HeadlessInAppWebView 时抛出 AssertionError。
  /// 此方法用于在调用 WebView 功能前检查平台是否可用。
  ///
  /// 返回值：
  /// - `true`: 平台已初始化，可以安全使用 WebView 功能
  /// - `false`: 平台未初始化（如测试环境），应避免使用 WebView
  ///
  /// 使用场景：
  /// ```dart
  /// if (HeadlessWebViewService.checkPlatformAvailable()) {
  ///   // 安全使用 WebView
  ///   final content = await service.getSource(...);
  /// } else {
  ///   // 降级处理，例如返回空结果或抛出异常
  ///   return [];
  /// }
  /// ```
  static bool checkPlatformAvailable() {
    try {
      // 尝试访问平台实例
      // 在测试环境中，InAppWebViewPlatform.instance 会触发断言失败
      return InAppWebViewPlatform.instance != null;
    } catch (e) {
      // 捕获任何异常（包括 AssertionError）
      // 在测试环境中访问 instance 会抛出异常
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Platform not available: $e',
        );
      }
      return false;
    }
  }

  /// 实例方法：检查平台是否可用（实现 WebViewService 接口）
  @override
  bool isPlatformAvailable() => checkPlatformAvailable();

  /// Get singleton instance
  static HeadlessWebViewService get instance {
    _instance ??= HeadlessWebViewService._();
    return _instance!;
  }

  HeadlessWebViewService._({JsSecurityConfig? securityConfig}) {
    _securityConfig =
        securityConfig ??
        (kReleaseMode
            ? JsSecurityConfig.production
            : JsSecurityConfig.development);

    // 初始化缓存
    _cache = WebViewCache(maxSize: 50, defaultTtl: const Duration(minutes: 5));

    if (kDebugMode) {
      AppLogger.instance.debug('[HeadlessWebViewService] Initialized');
      AppLogger.instance.debug(
        '[HeadlessWebViewService] Security config: $_securityConfig',
      );
      AppLogger.instance.debug(
        '[HeadlessWebViewService] Cache initialized: maxSize=50, TTL=5min',
      );
    }
  }

  /// P0 修复: JS 结果归一化
  /// 对齐 Android: StringEscapeUtils.unescapeJson()
  ///
  /// 处理 evaluateJavascript 返回的 JSON 字符串格式结果
  /// 例如: "\"hello\"" -> "hello"
  String _normalizeJsResult(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'null') return '';

    // 检测是否为 JSON 字符串格式 (带引号)
    if (raw.startsWith('"') && raw.endsWith('"')) {
      try {
        // 去引号 + JSON 反转义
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

  /// Load HTML/URL in headless WebView and execute JavaScript
  ///
  /// Parameters:
  /// - [html]: HTML content to load
  /// - [url]: URL to load (if html is null)
  /// - [js]: JavaScript code to execute after page load
  /// - [headers]: Optional HTTP headers for URL requests
  /// - [timeout]: Maximum time to wait for execution
  /// - [delayTime]: Delay before executing JavaScript (默认为零延迟)
  /// - [trackRedirect]: 是否跟踪重定向信息 (默认为 true)
  ///
  /// Returns the result of JavaScript execution as a string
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

    // Validate URL domain if provided
    if (url != null && !_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // Validate JavaScript code
    final validationError = _securityConfig.validateCode(js);
    if (validationError != null) {
      throw SecurityException(validationError);
    }

    // Validate timeout
    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    final completer = Completer<String?>();
    _consumeCompleterErrors(completer);
    HeadlessInAppWebView? headlessWebView;

    // 重定向跟踪变量
    String? initialUrl;
    String? finalUrl;

    try {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Creating headless WebView',
        );
      }

      headlessWebView = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          useHybridComposition: true,
          // Disable media playback
          mediaPlaybackRequiresUserGesture: false,
          // Cache settings
          cacheEnabled: true,
          // Security settings
          allowFileAccessFromFileURLs: false,
          allowUniversalAccessFromFileURLs: false,
        ),
        onLoadStart: (controller, requestUrl) {
          // 记录初始 URL
          if (trackRedirect && requestUrl != null) {
            initialUrl ??= requestUrl.toString();
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Load started: $initialUrl',
              );
            }
          }
        },
        onLoadStop: (controller, currentUrl) async {
          try {
            // 记录最终 URL
            if (trackRedirect && currentUrl != null) {
              finalUrl = currentUrl.toString();
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] Page loaded: $finalUrl',
                );
              }
            } else if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Page loaded: $currentUrl',
              );
            }

            // 应用延迟时间(如果配置了)
            if (delayTime > Duration.zero) {
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] Applying delay: ${delayTime.inMilliseconds}ms',
                );
              }
              await Future.delayed(delayTime);
            }

            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Executing JS: ${js.length > 100 ? "${js.substring(0, 100)}..." : js}',
              );
            }

            final result = await controller.evaluateJavascript(source: js);

            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] JS result: ${result?.toString().substring(0, result.toString().length > 200 ? 200 : result.toString().length)}',
              );
            }

            // 保存重定向信息
            if (trackRedirect) {
              _lastRedirectInfo = RedirectInfo(
                initialUrl: initialUrl,
                finalUrl: finalUrl,
              );

              if (kDebugMode && _lastRedirectInfo!.isRedirect) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] ✓ Redirect detected:',
                );
                AppLogger.instance.debug(
                  '[HeadlessWebViewService]   Initial: ${_lastRedirectInfo!.initialUrl}',
                );
                AppLogger.instance.debug(
                  '[HeadlessWebViewService]   Final: ${_lastRedirectInfo!.finalUrl}',
                );
              }
            }

            if (!completer.isCompleted) {
              completer.complete(result?.toString());
            }
          } catch (e) {
            if (kDebugMode) {
              AppLogger.instance.error(
                '[HeadlessWebViewService] JS execution error: $e',
              );
            }
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }
        },
        onReceivedError: (controller, request, error) {
          if (kDebugMode) {
            AppLogger.instance.error(
              '[HeadlessWebViewService] Load error: ${error.description} (type: ${error.type})',
            );
          }
          if (!completer.isCompleted) {
            completer.completeError(
              Exception('WebView load error: ${error.description}'),
            );
          }
        },
        onConsoleMessage: (controller, consoleMessage) {
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[HeadlessWebView Console] ${consoleMessage.message}',
            );
          }
        },
      );

      if (cancelToken?.isCancelled == true) {
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless WebView start',
            );
      }
      cancelToken?.whenCancel.then((error) {
        if (!completer.isCompleted) completer.completeError(error);
      });
      await _awaitCancelable(headlessWebView.run(), cancelToken);
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless WebView load',
            );
      }

      // [P0-1] 加载前注入 Cookie（对齐 Android applyToWebView）
      if (url != null) {
        try {
          await CookieSyncManager.instance.applyToWebView(url);
        } catch (e) {
          if (kDebugMode) {
            developer.log(
              '[HeadlessWebViewService] executeJs: 注入 Cookie 失败: $e',
              name: 'HeadlessWebViewService',
            );
          }
        }
      }
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless WebView navigation',
            );
      }

      if (html != null) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] Loading HTML content (${html.length} chars)',
          );
        }
        final controller = headlessWebView.webViewController;
        if (controller != null) {
          await _awaitCancelable(controller.loadData(data: html), cancelToken);
        }
      } else if (url != null) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] Loading URL: $url',
          );
        }
        final controller = headlessWebView.webViewController;
        if (controller != null) {
          await _awaitCancelable(
            controller.loadUrl(
              urlRequest: URLRequest(url: WebUri(url), headers: headers),
            ),
            cancelToken,
          );
        }
      }

      return await _awaitCancelable(
        completer.future.timeout(
          validatedTimeout,
          onTimeout: () {
            throw TimeoutException(
              'WebView execution timed out after ${validatedTimeout.inSeconds}s',
            );
          },
        ),
        cancelToken,
      );
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[HeadlessWebViewService] Error: $e');
      }
      rethrow;
    } finally {
      if (kDebugMode) {
        AppLogger.instance.debug('[HeadlessWebViewService] Disposing WebView');
      }
      await headlessWebView?.dispose();
    }
  }

  /// 执行 JavaScript 并返回执行结果
  ///
  /// 该方法会在 Headless WebView 中加载指定 [url]，然后执行 [js]。
  /// 执行完成后会尝试提取并更新 [lastExtractedCookies]（若有）。
  ///
  /// 注意：这是一个独立的加载与执行流程，不会复用 `getSource` 中的 WebView 实例。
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
    // Validate URL domain
    if (!_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // Validate JavaScript code
    final validationError = _securityConfig.validateCode(js);
    if (validationError != null) {
      throw SecurityException(validationError);
    }

    // Validate timeout
    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    final completer = Completer<Object?>();
    _consumeCompleterErrors(completer);
    HeadlessInAppWebView? headlessWebView;

    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url),
            reason: 'Request cancelled before Headless JavaScript execution',
          );
    }

    // 重定向跟踪变量
    String? initialUrl;
    String? finalUrl;

    try {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Evaluating JS via headless WebView',
        );
      }

      headlessWebView = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          useHybridComposition: true,
          cacheEnabled: true,
        ),
        onLoadStart: (controller, requestUrl) {
          if (trackRedirect && requestUrl != null) {
            initialUrl ??= requestUrl.toString();
          }
        },
        onLoadStop: (controller, currentUrl) async {
          try {
            if (completer.isCompleted) {
              return;
            }

            if (trackRedirect && currentUrl != null) {
              finalUrl = currentUrl.toString();
            }

            if (delayTime > Duration.zero) {
              await Future.delayed(delayTime);
            }

            final result = await controller.evaluateJavascript(source: js);

            // 提取 Cookies（使用最终URL优先）
            final cookieUrl = (finalUrl != null && finalUrl!.isNotEmpty)
                ? finalUrl!
                : url;
            try {
              final cookieManager = CookieManager.instance();
              final cookies = await cookieManager.getCookies(
                url: WebUri(cookieUrl),
              );
              if (cookies.isNotEmpty) {
                _lastExtractedCookies = cookies
                    .map((c) => '${c.name}=${c.value}')
                    .join('; ');
              } else {
                _lastExtractedCookies = null;
              }
            } catch (_) {
              _lastExtractedCookies = null;
            }

            // 保存重定向信息
            if (trackRedirect) {
              _lastRedirectInfo = RedirectInfo(
                initialUrl: initialUrl,
                finalUrl: finalUrl,
              );
            }

            if (!completer.isCompleted) {
              completer.complete(result);
            }
          } catch (e) {
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }
        },
        onReceivedError: (controller, request, error) {
          if (!completer.isCompleted) {
            completer.completeError(
              Exception('WebView load error: ${error.description}'),
            );
          }
        },
      );

      cancelToken?.whenCancel.then((error) {
        if (!completer.isCompleted) completer.completeError(error);
      });
      await _awaitCancelable(headlessWebView.run(), cancelToken);
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url),
              reason: 'Request cancelled before Headless JavaScript load',
            );
      }

      // [P0-1] 加载前注入 Cookie（对齐 Android applyToWebView）
      try {
        await CookieSyncManager.instance.applyToWebView(url);
      } catch (e) {
        if (kDebugMode) {
          developer.log(
            '[HeadlessWebViewService] evaluateJavaScript: 注入 Cookie 失败: $e',
            name: 'HeadlessWebViewService',
          );
        }
      }

      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url),
              reason: 'Request cancelled before Headless JavaScript navigation',
            );
      }

      final controller = headlessWebView.webViewController;
      if (controller != null) {
        await _awaitCancelable(
          controller.loadUrl(
            urlRequest: URLRequest(url: WebUri(url), headers: headers),
          ),
          cancelToken,
        );
      }

      return await _awaitCancelable(
        completer.future.timeout(
          validatedTimeout,
          onTimeout: () {
            throw TimeoutException(
              'WebView execution timed out after ${validatedTimeout.inSeconds}s',
            );
          },
        ),
        cancelToken,
      );
    } finally {
      await headlessWebView?.dispose();
    }
  }

  /// 最后一次获取的重定向信息
  RedirectInfo? _lastRedirectInfo;

  /// 获取最后一次的重定向信息
  @override
  RedirectInfo? get lastRedirectInfo => _lastRedirectInfo;

  /// Get page source after JavaScript execution
  ///
  /// This executes optional JS and then retrieves the page HTML source.
  /// Optionally filters the source using a regex pattern.
  ///
  /// Parameters:
  /// - [html]: HTML content to load
  /// - [url]: URL to load (if html is null)
  /// - [js]: Optional JavaScript to execute before getting source
  /// - [sourceRegex]: Optional regex pattern to extract specific parts
  /// - [headers]: Optional HTTP headers
  /// - [timeout]: Maximum time to wait
  /// - [delayTime]: Delay before executing JavaScript and getting source (默认为零延迟)
  /// - [trackRedirect]: 是否跟踪重定向信息 (默认为 true)
  ///
  /// Returns the page source (potentially filtered by regex)
  @override
  Future<String?> getSource({
    String? html,
    String? url,
    String? js,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    String? chapterContentRule,
    CancelToken? cancelToken,
  }) async {
    if (html == null && url == null) {
      throw ArgumentError('Either html or url must be provided');
    }

    // Validate URL domain if provided
    if (url != null && !_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // Validate JavaScript code if provided
    if (js != null && js.isNotEmpty) {
      final validationError = _securityConfig.validateCode(js);
      if (validationError != null) {
        throw SecurityException(validationError);
      }
    }

    // Validate timeout
    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url ?? ''),
            reason: 'Request cancelled before Headless source lookup',
          );
    }

    // 检查缓存（仅当没有自定义JS时）
    if (js == null || js.isEmpty) {
      final cachedResult = _cache.get(url, html);
      if (cachedResult != null) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] ✓ Cache hit (${cachedResult.length} chars)',
          );
          final stats = _cache.getStats();
          AppLogger.instance.debug(
            '[HeadlessWebViewService] Cache stats: ${stats['size']}/${stats['maxSize']} entries',
          );
        }
        return cachedResult;
      } else if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] ✗ Cache miss, executing WebView',
        );
      }
    } else if (kDebugMode) {
      AppLogger.instance.debug(
        '[HeadlessWebViewService] Skipping cache (custom JS provided)',
      );
    }

    final completer = Completer<String?>();
    _consumeCompleterErrors(completer);
    HeadlessInAppWebView? headlessWebView;

    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url ?? ''),
            reason: 'Request cancelled before Headless WebView start',
          );
    }

    // 重定向跟踪变量
    String? initialUrl;
    String? finalUrl;

    try {
      if (kDebugMode) {
        AppLogger.instance.debug('[HeadlessWebViewService] Getting source');
      }

      // [P0-4] 在创建 WebView 之前，将 HTTP 存储的 Cookie 注入到 WebView
      // 对齐 Android: CookieManager.applyToWebView()
      if (url != null) {
        try {
          await CookieSyncManager.instance.applyToWebView(url);
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[HeadlessWebViewService] ✓ Cookie 已注入到 WebView',
            );
          }
        } catch (e) {
          if (kDebugMode) {
            AppLogger.instance.warning(
              '[HeadlessWebViewService] Cookie 注入失败(忽略): $e',
            );
          }
        }
      }

      headlessWebView = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          useHybridComposition: true,
          cacheEnabled: true,
          // P0 修复: 禁用图片加载（性能优化，对齐 Android）
          blockNetworkImage: true,
          loadsImagesAutomatically: false,
          // P0 修复: 设置 User-Agent（从 headers 提取或使用默认）
          userAgent:
              headers?['User-Agent']?.toString() ??
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          // 安全设置
          allowFileAccessFromFileURLs: false,
          allowUniversalAccessFromFileURLs: false,
          // 混合内容模式（允许 HTTPS 页面加载 HTTP 资源）
          mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
        ),
        onLoadStart: (controller, requestUrl) {
          // 记录初始 URL
          if (trackRedirect && requestUrl != null) {
            initialUrl ??= requestUrl.toString();
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Load started: $initialUrl',
              );
            }
          }
        },
        onLoadStop: (controller, currentUrl) async {
          try {
            // 检查 completer 是否已完成（可能因超时而提前完成）
            if (completer.isCompleted) {
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] onLoadStop: completer already completed, skipping',
                );
              }
              return;
            }

            // 记录最终 URL
            if (trackRedirect && currentUrl != null) {
              finalUrl = currentUrl.toString();
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] Load completed: $finalUrl',
                );
              }
            }

            // 应用延迟时间
            // 与 Legado 对齐: mHandler.postDelayed(runnable!!, 1000 + delayTime)
            // 基础延迟 1 秒 + 用户配置的额外延迟
            const baseDelay = Duration(seconds: 1);
            final totalDelay = baseDelay + delayTime;
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Applying delay: ${totalDelay.inMilliseconds}ms (base: 1000ms + custom: ${delayTime.inMilliseconds}ms)',
              );
            }
            await Future.delayed(totalDelay);
            // 延迟后再次检查
            if (completer.isCompleted) return;

            // Execute optional JS first
            if (js != null && js.isNotEmpty) {
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] Executing JS before getting source',
                );
              }
              await controller.evaluateJavascript(source: js);
              // Wait a bit for any DOM updates (固定额外延迟)
              await Future.delayed(const Duration(milliseconds: 500));
              // 延迟后再次检查
              if (completer.isCompleted) return;
            }

            // Get page source with retry mechanism (对齐 Android BackstageWebView.EvalJsRunnable)
            // 参考: BackstageWebView.kt:211-219
            // 减少重试次数避免长时间阻塞（原 30 次，现 10 次）
            String result = '';
            int retryCount = 0;
            const maxRetries = 10; // 减少重试次数，避免单个请求阻塞太久
            const retryInterval = Duration(seconds: 1); // 每次间隔 1 秒

            while (retryCount < maxRetries && !completer.isCompleted) {
              try {
                final source = await controller.evaluateJavascript(
                  source: 'document.documentElement.outerHTML',
                );

                result = _normalizeJsResult(source?.toString());
              } catch (e) {
                // WebView 可能已被 dispose（超时情况）
                if (kDebugMode) {
                  AppLogger.instance.error(
                    '[HeadlessWebViewService] evaluateJavascript failed (WebView may be disposed): $e',
                  );
                }
                break;
              }

              // 检查结果是否有效（非空且不是 'null' 字符串）
              // 与 Legado 对齐: if (result.isNotEmpty() && result != "null")
              if (result.isNotEmpty && result != 'null') {
                // 真实内容
                if (kDebugMode && retryCount > 0) {
                  AppLogger.instance.debug(
                    '[HeadlessWebViewService] ✓ Got real content after $retryCount retries (${result.length} chars)',
                  );
                }
                break;
              }

              retryCount++;

              if (retryCount < maxRetries) {
                if (kDebugMode) {
                  AppLogger.instance.debug(
                    '[HeadlessWebViewService] Retry $retryCount/$maxRetries: Got empty/null result, waiting ${retryInterval.inSeconds}s...',
                  );
                }
                await Future.delayed(retryInterval);
              } else {
                if (kDebugMode) {
                  AppLogger.instance.error(
                    '[HeadlessWebViewService] ✗ Failed to get valid source after $maxRetries retries',
                  );
                }
              }
            }

            // Apply regex filter if provided
            if (sourceRegex != null && sourceRegex.isNotEmpty) {
              try {
                final regex = RegExp(sourceRegex, dotAll: true);
                final match = regex.firstMatch(result);
                if (match != null) {
                  result = match.group(0) ?? result;
                  if (kDebugMode) {
                    AppLogger.instance.debug(
                      '[HeadlessWebViewService] Regex matched, extracted ${result.length} chars',
                    );
                  }
                }
              } catch (e) {
                if (kDebugMode) {
                  AppLogger.instance.error(
                    '[HeadlessWebViewService] Regex error: $e',
                  );
                }
              }
            }

            // 提取Cookies（仅当有URL时）
            if (url != null && url.isNotEmpty) {
              try {
                final cookieManager = CookieManager.instance();
                final cookies = await cookieManager.getCookies(
                  url: WebUri(url),
                );

                if (cookies.isNotEmpty) {
                  // 转换为字符串格式：name1=value1; name2=value2
                  final cookieString = cookies
                      .map((c) => '${c.name}=${c.value}')
                      .join('; ');

                  // 存储最后提取的cookies
                  _lastExtractedCookies = cookieString;

                  if (kDebugMode) {
                    AppLogger.instance.debug(
                      '[HeadlessWebViewService] ✓ Extracted ${cookies.length} cookies from WebView',
                    );
                    AppLogger.instance.debug(
                      '[HeadlessWebViewService] Cookie string: ${cookieString.length > 100 ? "${cookieString.substring(0, 100)}..." : cookieString}',
                    );
                  }
                } else {
                  _lastExtractedCookies = null;
                  if (kDebugMode) {
                    AppLogger.instance.debug(
                      '[HeadlessWebViewService] No cookies found for $url',
                    );
                  }
                }
              } catch (e) {
                _lastExtractedCookies = null;
                if (kDebugMode) {
                  AppLogger.instance.error(
                    '[HeadlessWebViewService] Failed to extract cookies: $e',
                  );
                }
                // Cookie提取失败不影响页面内容返回
              }
            } else {
              _lastExtractedCookies = null;
            }

            // P0 修复: 将 WebView 提取的 Cookie 同步到 CookieManager
            // 对齐 Android: BackstageWebView.kt Cookie 同步机制
            if (url != null &&
                _lastExtractedCookies != null &&
                _lastExtractedCookies!.isNotEmpty) {
              try {
                final cookieManager = app_cookie.CookieManager();
                await cookieManager.initialize();
                await cookieManager.replaceCookie(url, _lastExtractedCookies!);

                if (kDebugMode) {
                  AppLogger.instance.debug(
                    '[HeadlessWebViewService] Cookie 已同步到 CookieManager (${_lastExtractedCookies!.length} 字符)',
                  );
                }
              } catch (e) {
                AppLogger.instance.error(
                  '[HeadlessWebViewService] Cookie 同步失败: $e',
                );
              }
            }

            // 保存重定向信息
            if (trackRedirect) {
              _lastRedirectInfo = RedirectInfo(
                initialUrl: initialUrl,
                finalUrl: finalUrl,
              );

              if (kDebugMode && _lastRedirectInfo!.isRedirect) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] ✓ Redirect detected:',
                );
                AppLogger.instance.debug(
                  '[HeadlessWebViewService]   Initial: ${_lastRedirectInfo!.initialUrl}',
                );
                AppLogger.instance.debug(
                  '[HeadlessWebViewService]   Final: ${_lastRedirectInfo!.finalUrl}',
                );
              }
            }

            if (!completer.isCompleted) {
              completer.complete(result);
            }
          } catch (e) {
            if (kDebugMode) {
              AppLogger.instance.error(
                '[HeadlessWebViewService] Error getting source: $e',
              );
            }
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }
        },
        onReceivedError: (controller, request, error) {
          if (!completer.isCompleted) {
            completer.completeError(
              Exception('WebView load error: ${error.description}'),
            );
          }
        },
      );

      cancelToken?.whenCancel.then((error) {
        if (!completer.isCompleted) completer.completeError(error);
      });
      await _awaitCancelable(headlessWebView.run(), cancelToken);
      if (cancelToken?.isCancelled == true) {
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless WebView load',
            );
      }

      if (html != null) {
        final controller = headlessWebView.webViewController;
        if (controller != null) {
          await _awaitCancelable(controller.loadData(data: html), cancelToken);
        }
      } else if (url != null) {
        final controller = headlessWebView.webViewController;
        if (controller != null) {
          await _awaitCancelable(
            controller.loadUrl(
              urlRequest: URLRequest(url: WebUri(url), headers: headers),
            ),
            cancelToken,
          );
        }
      }

      return await _awaitCancelable(
        completer.future
            .timeout(
              validatedTimeout,
              onTimeout: () {
                // WebView 超时处理策略：
                // 超时后在 finally 块中销毁 WebView；CancelToken 会提前触发同一清理。
                if (kDebugMode) {
                  AppLogger.instance.debug(
                    '[HeadlessWebViewService] ✗ Timeout after ${validatedTimeout.inSeconds}s, will dispose WebView in finally block',
                  );
                }
                throw TimeoutException(
                  'WebView source retrieval timed out after ${validatedTimeout.inSeconds}s',
                  validatedTimeout,
                );
              },
            )
            .then((result) {
              // 保存成功结果到缓存（仅当没有自定义JS时）
              if (result != null && (js == null || js.isEmpty)) {
                _cache.put(url, html, result);
                if (kDebugMode) {
                  AppLogger.instance.debug(
                    '[HeadlessWebViewService] ✓ Saved to cache (${result.length} chars)',
                  );
                }
              }
              return result;
            }),
        cancelToken,
      );
    } finally {
      await headlessWebView?.dispose();
    }
  }

  /// Get override URL after JavaScript execution and navigation
  ///
  /// This is useful for detecting redirects or dynamically changed URLs.
  ///
  /// Parameters:
  /// - [html]: HTML content to load
  /// - [url]: URL to load (if html is null)
  /// - [js]: Optional JavaScript to execute
  /// - [overrideUrlRegex]: Regex pattern to match against final URL
  /// - [headers]: Optional HTTP headers
  /// - [timeout]: Maximum time to wait
  ///
  /// Returns the final URL if it matches the regex, null otherwise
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

    // Validate URL domain if provided
    if (url != null && !_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // Validate JavaScript code if provided
    if (js != null && js.isNotEmpty) {
      final validationError = _securityConfig.validateCode(js);
      if (validationError != null) {
        throw SecurityException(validationError);
      }
    }

    // Validate timeout
    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    final completer = Completer<String?>();
    _consumeCompleterErrors(completer);
    HeadlessInAppWebView? headlessWebView;
    String? lastUrl;

    try {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Getting override URL with regex: $overrideUrlRegex',
        );
      }

      headlessWebView = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          useHybridComposition: true,
          cacheEnabled: true,
        ),
        onLoadStop: (controller, currentUrl) async {
          try {
            lastUrl = currentUrl?.toString();

            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Page loaded, current URL: $lastUrl',
              );
            }

            // Execute optional JS
            if (js != null && js.isNotEmpty) {
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] Executing JS',
                );
              }
              await controller.evaluateJavascript(source: js);
              // Wait for potential navigation
              await Future.delayed(const Duration(milliseconds: 1000));

              // Get URL again after JS execution
              lastUrl = (await controller.getUrl())?.toString();
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] URL after JS: $lastUrl',
                );
              }
            }

            // Check if URL matches the regex
            if (lastUrl != null) {
              try {
                final regex = RegExp(overrideUrlRegex);
                if (regex.hasMatch(lastUrl!)) {
                  if (kDebugMode) {
                    AppLogger.instance.debug(
                      '[HeadlessWebViewService] URL matches regex: $lastUrl',
                    );
                  }
                  if (!completer.isCompleted) {
                    completer.complete(lastUrl);
                  }
                  return;
                }
              } catch (e) {
                if (kDebugMode) {
                  AppLogger.instance.error(
                    '[HeadlessWebViewService] Regex error: $e',
                  );
                }
              }
            }

            if (!completer.isCompleted) {
              completer.complete(null);
            }
          } catch (e) {
            if (kDebugMode) {
              AppLogger.instance.error('[HeadlessWebViewService] Error: $e');
            }
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }
        },
        onReceivedError: (controller, request, error) {
          if (!completer.isCompleted) {
            completer.completeError(
              Exception('WebView load error: ${error.description}'),
            );
          }
        },
      );

      if (cancelToken?.isCancelled == true) {
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless redirect sniffing',
            );
      }
      cancelToken?.whenCancel.then((error) {
        if (!completer.isCompleted) completer.completeError(error);
      });
      await _awaitCancelable(headlessWebView.run(), cancelToken);
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless page load',
            );
      }

      // [P0-1] 加载前注入 Cookie（对齐 Android applyToWebView）
      if (url != null) {
        try {
          await CookieSyncManager.instance.applyToWebView(url);
        } catch (e) {
          if (kDebugMode) {
            developer.log(
              '[HeadlessWebViewService] getOverrideUrl: 注入 Cookie 失败: $e',
              name: 'HeadlessWebViewService',
            );
          }
        }
      }
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: url ?? ''),
              reason: 'Request cancelled before Headless redirect navigation',
            );
      }

      if (html != null) {
        final controller = headlessWebView.webViewController;
        if (controller != null) {
          await _awaitCancelable(controller.loadData(data: html), cancelToken);
        }
      } else if (url != null) {
        final controller = headlessWebView.webViewController;
        if (controller != null) {
          await _awaitCancelable(
            controller.loadUrl(
              urlRequest: URLRequest(url: WebUri(url), headers: headers),
            ),
            cancelToken,
          );
        }
      }

      return await _awaitCancelable(
        completer.future.timeout(
          validatedTimeout,
          onTimeout: () {
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Timeout, last URL: $lastUrl',
              );
            }
            return lastUrl; // Return last known URL on timeout
          },
        ),
        cancelToken,
      );
    } finally {
      await headlessWebView?.dispose();
    }
  }

  /// 获取页面加载的资源列表
  ///
  /// 使用 JavaScript Performance API 获取所有已加载资源的 URL 列表。
  /// 可以通过 sourceRegex 过滤特定资源。
  ///
  /// Parameters:
  /// - [url]: 要加载的 URL
  /// - [sourceRegex]: 可选的正则表达式,用于过滤资源 URL
  /// - [headers]: 可选的 HTTP 头部
  /// - [timeout]: 超时时间
  /// - [delayTime]: 页面加载后的等待时间(默认 1 秒,等待资源加载)
  ///
  /// Returns: 匹配的资源 URL 列表
  @override
  Future<List<String>> getLoadedResources({
    required String url,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = const Duration(seconds: 1),
  }) async {
    // Validate URL domain
    if (!_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // Validate timeout
    final validatedTimeout = _securityConfig.validateTimeout(timeout);

    final completer = Completer<List<String>>();
    HeadlessInAppWebView? headlessWebView;

    try {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Getting loaded resources from: $url',
        );
        if (sourceRegex != null && sourceRegex.isNotEmpty) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] Using resource regex: $sourceRegex',
          );
        }
      }

      headlessWebView = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          useHybridComposition: true,
          cacheEnabled: true,
        ),
        onLoadStop: (controller, currentUrl) async {
          try {
            // 等待资源加载完成
            if (delayTime > Duration.zero) {
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] Waiting ${delayTime.inMilliseconds}ms for resources to load',
                );
              }
              await Future.delayed(delayTime);
            }

            // 使用 Performance API 获取所有加载的资源
            const jsCode = '''
              (function() {
                const resources = performance.getEntriesByType('resource');
                return resources.map(r => r.name);
              })();
            ''';

            final result = await controller.evaluateJavascript(source: jsCode);

            if (result == null) {
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[HeadlessWebViewService] No resources found',
                );
              }
              if (!completer.isCompleted) {
                completer.complete([]);
              }
              return;
            }

            // 解析资源列表
            List<String> resourceUrls = [];
            if (result is List) {
              resourceUrls = result.map((e) => e.toString()).toList();
            }

            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Found ${resourceUrls.length} resources',
              );
            }

            // 应用正则过滤
            if (sourceRegex != null && sourceRegex.isNotEmpty) {
              try {
                final regex = RegExp(sourceRegex);
                final matchedUrls = resourceUrls
                    .where((url) => regex.hasMatch(url))
                    .toList();

                if (kDebugMode) {
                  AppLogger.instance.debug(
                    '[HeadlessWebViewService] Regex matched ${matchedUrls.length} resources',
                  );
                  for (final matchedUrl in matchedUrls) {
                    AppLogger.instance.debug(
                      '[HeadlessWebViewService]   - $matchedUrl',
                    );
                  }
                }

                if (!completer.isCompleted) {
                  completer.complete(matchedUrls);
                }
              } catch (e) {
                if (kDebugMode) {
                  AppLogger.instance.error(
                    '[HeadlessWebViewService] Regex error: $e',
                  );
                }
                if (!completer.isCompleted) {
                  completer.complete(resourceUrls);
                }
              }
            } else {
              if (!completer.isCompleted) {
                completer.complete(resourceUrls);
              }
            }
          } catch (e) {
            if (kDebugMode) {
              AppLogger.instance.error(
                '[HeadlessWebViewService] Error getting resources: $e',
              );
            }
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
          }
        },
        onReceivedError: (controller, request, error) {
          if (!completer.isCompleted) {
            completer.completeError(
              Exception('WebView load error: ${error.description}'),
            );
          }
        },
      );

      await headlessWebView.run();

      // [P0-1] 加载前注入 Cookie（对齐 Android applyToWebView）
      try {
        await CookieSyncManager.instance.applyToWebView(url);
      } catch (e) {
        if (kDebugMode) {
          developer.log(
            '[HeadlessWebViewService] getLoadedResources: 注入 Cookie 失败: $e',
            name: 'HeadlessWebViewService',
          );
        }
      }

      await headlessWebView.webViewController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(url), headers: headers),
      );

      return await completer.future.timeout(
        validatedTimeout,
        onTimeout: () {
          throw TimeoutException('Resource loading timed out');
        },
      );
    } finally {
      await headlessWebView?.dispose();
    }
  }

  /// Get security configuration
  @override
  JsSecurityConfig get securityConfig => _securityConfig;

  /// Update security configuration
  ///
  /// 接口要求直接设置 config，但内部保持现有的更新逻辑
  @override
  void updateSecurityConfig(JsSecurityConfig config) {
    _securityConfig = config;
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[HeadlessWebViewService] Security config updated: $_securityConfig',
      );
    }
  }

  /// 清除所有缓存
  @override
  void clearCache() {
    _cache.clear();
    if (kDebugMode) {
      AppLogger.instance.debug('[HeadlessWebViewService] Cache cleared');
    }
  }

  /// 清除过期缓存
  @override
  void clearExpiredCache() {
    _cache.clearExpired();
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[HeadlessWebViewService] Expired cache entries cleared',
      );
    }
  }

  /// 获取缓存统计信息
  @override
  Map<String, dynamic> getCacheStats() {
    return _cache.getStats();
  }

  /// 使用 WebView 池获取页面源码（性能优化版本）
  ///
  /// 与 getSource 功能相同，但使用池化的 WebView 实例，
  /// 避免频繁创建/销毁 WebView 的开销。
  ///
  /// Parameters:
  /// - [html]: 可选的 HTML 内容
  /// - [url]: 要加载的 URL
  /// - [js]: 可选的 JavaScript 代码（页面加载后执行）
  /// - [headers]: 可选的 HTTP 头部
  /// - [timeout]: 超时时间（默认 30 秒）
  /// - [delayTime]: 页面加载后的等待时间
  /// - [trackRedirect]: 是否跟踪重定向
  ///
  /// Returns: SourceResult 包含源码和重定向信息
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
    // 使用 getSource 获取源码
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

  /// 使用 WebView 池获取页面源码（内部优化版本，返回 String）
  ///
  /// 保留原有实现，供内部使用
  Future<String?> getSourcePooledString({
    required String url,
    String? js,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
  }) async {
    // 检查平台可用性
    if (!isPlatformAvailable()) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Platform not available, falling back to getSource',
        );
      }
      return getSource(
        url: url,
        js: js,
        sourceRegex: sourceRegex,
        headers: headers,
        timeout: timeout,
        delayTime: delayTime,
      );
    }

    // 验证 URL 域名
    if (!_securityConfig.validateDomain(url)) {
      throw SecurityException('URL domain not allowed: $url');
    }

    // 验证 JavaScript 代码
    if (js != null && js.isNotEmpty) {
      final validationError = _securityConfig.validateCode(js);
      if (validationError != null) {
        throw SecurityException(validationError);
      }
    }

    // 验证超时时间（池化版本使用内部超时机制）
    _securityConfig.validateTimeout(timeout);

    // 检查缓存（仅当没有自定义JS时）
    if (js == null || js.isEmpty) {
      final cachedResult = _cache.get(url, null);
      if (cachedResult != null) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] ✓ Pool cache hit (${cachedResult.length} chars)',
          );
        }
        return cachedResult;
      }
    }

    PooledWebView? pooled;

    try {
      // 初始化池（如果尚未初始化）
      await WebViewPool.instance.initialize();

      // 从池中获取 WebView 实例
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Acquiring WebView from pool...',
        );
      }
      pooled = await WebViewPool.instance.acquire().timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          throw TimeoutException('Failed to acquire WebView from pool');
        },
      );

      final controller = pooled.controller;
      if (controller == null) {
        throw StateError('WebView controller is null');
      }

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HeadlessWebViewService] ✓ Acquired pooled WebView, loading: $url',
        );
        final stats = WebViewPool.instance.getStats();
        AppLogger.instance.debug(
          '[HeadlessWebViewService] Pool stats: ${stats['inUse']}/${stats['poolSize']} in use, reuse rate: ${stats['reuseRate']}%',
        );
      }

      // [P0-4] 在加载 URL 之前，将 HTTP 存储的 Cookie 注入到 WebView
      // 对齐 Android: CookieManager.applyToWebView()
      try {
        await CookieSyncManager.instance.applyToWebView(url);
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] ✓ Cookie 已注入到池化 WebView',
          );
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[HeadlessWebViewService] 池化 WebView Cookie 注入失败(忽略): $e',
          );
        }
      }

      // 加载 URL
      await controller.loadUrl(
        urlRequest: URLRequest(url: WebUri(url), headers: headers),
      );

      // 等待页面加载完成（使用轮询方式）
      String result = '';
      int retryCount = 0;
      const maxRetries = 30;
      const retryInterval = Duration(seconds: 1);

      // 先等待基础延迟
      await Future.delayed(const Duration(seconds: 1) + delayTime);

      while (retryCount < maxRetries) {
        try {
          // 执行可选的 JS
          if (js != null && js.isNotEmpty) {
            await controller.evaluateJavascript(source: js);
            await Future.delayed(const Duration(milliseconds: 500));
          }

          // 获取页面源码
          final source = await controller.evaluateJavascript(
            source: 'document.documentElement.outerHTML',
          );

          result = _normalizeJsResult(source?.toString());

          // 检查结果是否有效
          if (result.isNotEmpty && result != 'null') {
            if (kDebugMode && retryCount > 0) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] ✓ Pool: Got content after $retryCount retries (${result.length} chars)',
              );
            }
            break;
          }
        } catch (e) {
          if (kDebugMode) {
            AppLogger.instance.error(
              '[HeadlessWebViewService] Pool: evaluateJavascript failed: $e',
            );
          }
          break;
        }

        retryCount++;
        if (retryCount < maxRetries) {
          if (kDebugMode && retryCount % 5 == 0) {
            AppLogger.instance.debug(
              '[HeadlessWebViewService] Pool: Retry $retryCount/$maxRetries...',
            );
          }
          await Future.delayed(retryInterval);
        }
      }

      // 应用正则过滤
      if (sourceRegex != null && sourceRegex.isNotEmpty) {
        try {
          final regex = RegExp(sourceRegex, dotAll: true);
          final match = regex.firstMatch(result);
          if (match != null) {
            result = match.group(0) ?? result;
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Pool: Regex matched (${result.length} chars)',
              );
            }
          }
        } catch (e) {
          if (kDebugMode) {
            AppLogger.instance.error(
              '[HeadlessWebViewService] Pool: Regex error: $e',
            );
          }
        }
      }

      // 提取 Cookies 并同步到 HTTP 存储
      try {
        final cookieManager = CookieManager.instance();
        final cookies = await cookieManager.getCookies(url: WebUri(url));
        if (cookies.isNotEmpty) {
          _lastExtractedCookies = cookies
              .map((c) => '${c.name}=${c.value}')
              .join('; ');
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[HeadlessWebViewService] Pool: Extracted ${cookies.length} cookies',
            );
          }

          // [P0-4] 同步 Cookie 到 HTTP 存储
          // 对齐 Android: BackstageWebView.setCookie()
          try {
            await CookieSyncManager.instance.saveCookie(
              url,
              _lastExtractedCookies!,
            );
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[HeadlessWebViewService] Pool: ✓ Cookie 已同步到 HTTP 存储',
              );
            }
          } catch (syncError) {
            if (kDebugMode) {
              AppLogger.instance.warning(
                '[HeadlessWebViewService] Pool: Cookie 同步失败(忽略): $syncError',
              );
            }
          }
        }
      } catch (e) {
        _lastExtractedCookies = null;
      }

      // 保存到缓存
      if (result.isNotEmpty && (js == null || js.isEmpty)) {
        _cache.put(url, null, result);
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] Pool: Saved to cache (${result.length} chars)',
          );
        }
      }

      return result;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error(
          '[HeadlessWebViewService] Pool error: $e, falling back to getSource',
        );
      }
      // 发生错误时回退到原始方法
      return getSource(
        url: url,
        js: js,
        sourceRegex: sourceRegex,
        headers: headers,
        timeout: timeout,
        delayTime: delayTime,
      );
    } finally {
      // 释放回池（重置状态）
      if (pooled != null) {
        await WebViewPool.instance.release(pooled, reset: true);
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HeadlessWebViewService] ✓ Released WebView back to pool',
          );
        }
      }
    }
  }

  /// 释放资源
  ///
  /// 清理缓存和状态
  @override
  Future<void> dispose() async {
    _cache.clear();
    _lastExtractedCookies = null;
    _lastRedirectInfo = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[HeadlessWebViewService] Disposed');
    }
  }
}
