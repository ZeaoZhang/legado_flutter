import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:legado_ios/utils/logger.dart';

/// WebView Overlay 管理器
///
/// 在 Flutter Widget 树中维护一个隐藏的 InAppWebView，
/// 用于 iOS/macOS 平台绕过 headless 检测。
///
/// 与 Kotlin 版 BackstageWebView 对齐：
/// - 使用真实 WebView（非 headless）
/// - 在 UI 线程操作
/// - 提供独占访问控制
///
/// 使用方式：
/// 1. 在 MaterialApp 中设置 navigatorKey
/// 2. 在应用启动后调用 initialize()
/// 3. 使用 acquireWebView() / releaseWebView() 获取和释放 WebView
class WebViewOverlayManager {
  static WebViewOverlayManager? _instance;

  /// 获取单例实例
  static WebViewOverlayManager get instance {
    _instance ??= WebViewOverlayManager._();
    return _instance!;
  }

  /// 全局 Navigator Key
  ///
  /// 必须在 MaterialApp 中设置：
  /// ```dart
  /// MaterialApp(
  ///   navigatorKey: WebViewOverlayManager.navigatorKey,
  ///   ...
  /// )
  /// ```
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  OverlayEntry? _overlayEntry;
  InAppWebViewController? _controller;
  Completer<InAppWebViewController>? _controllerCompleter;
  bool _isInUse = false;
  bool _isInitialized = false;
  Future<void>? _initializingFuture;

  /// 页面加载完成回调
  void Function(Uri?)? _onLoadStopCallback;

  /// 页面加载开始回调
  void Function(Uri?)? _onLoadStartCallback;

  /// 错误回调
  void Function(WebResourceRequest, WebResourceError)? _onErrorCallback;

  WebViewOverlayManager._();

  /// 是否已初始化
  bool get isInitialized => _isInitialized;

  /// 是否正在使用
  bool get isInUse => _isInUse;

  /// 设置加载完成回调
  void setLoadStopCallback(void Function(Uri?) callback) {
    _onLoadStopCallback = callback;
  }

  /// 设置加载开始回调
  void setLoadStartCallback(void Function(Uri?) callback) {
    _onLoadStartCallback = callback;
  }

  /// 设置错误回调
  void setErrorCallback(
    void Function(WebResourceRequest, WebResourceError) callback,
  ) {
    _onErrorCallback = callback;
  }

  /// 初始化 Overlay
  ///
  /// 必须在 MaterialApp 构建后调用（如在 initState 的 addPostFrameCallback 中）
  ///
  /// 抛出 StateError 如果 Navigator context 不可用
  Future<void> initialize() async {
    if (_isInitialized) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewOverlayManager] Already initialized, skipping',
        );
      }
      return;
    }

    if (_initializingFuture != null) {
      await _initializingFuture!;
      return;
    }

    final initFuture = _performInitialize();
    _initializingFuture = initFuture;

    try {
      await initFuture;
    } finally {
      _initializingFuture = null;
    }
  }

  Future<void> _performInitialize() async {
    if (_isInitialized) {
      return;
    }

    // 仅在 iOS/macOS 上初始化
    if (!Platform.isIOS && !Platform.isMacOS) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewOverlayManager] Skipping initialization on non-Apple platform',
        );
      }
      _isInitialized = true;
      return;
    }

    final context = navigatorKey.currentContext;
    if (context == null) {
      throw StateError(
        'Navigator context not available. '
        'Ensure WebViewOverlayManager.navigatorKey is set on MaterialApp '
        'and initialize() is called after the widget tree is built.',
      );
    }

    _controllerCompleter = Completer<InAppWebViewController>();

    // 创建隐藏的 WebView Overlay
    // 使用屏幕外的 Positioned 实现隐藏（保持渲染但不可见）
    _overlayEntry = OverlayEntry(
      builder: (context) => Positioned(
        // 放置在屏幕外（-10000 确保任何屏幕尺寸都看不到）
        left: -10000,
        top: -10000,
        // 最小尺寸（1x1 像素）以减少渲染开销
        width: 1,
        height: 1,
        child: InAppWebView(
          initialSettings: _createWebViewSettings(),
          onWebViewCreated: (controller) {
            _controller = controller;
            if (!_controllerCompleter!.isCompleted) {
              _controllerCompleter!.complete(controller);
            }
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[WebViewOverlayManager] WebView created',
              );
            }
          },
          onLoadStart: (controller, url) {
            _onLoadStartCallback?.call(url);
          },
          onLoadStop: (controller, url) {
            _onLoadStopCallback?.call(url);
          },
          onReceivedError: (controller, request, error) {
            if (kDebugMode) {
              AppLogger.instance.error(
                '[WebViewOverlayManager] Load error: ${error.description}',
              );
            }
            _onErrorCallback?.call(request, error);
          },
          onConsoleMessage: (controller, message) {
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[WebViewOverlay Console] ${message.message}',
              );
            }
          },
          onJsAlert: (controller, jsAlertRequest) async {
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[WebViewOverlayManager] Suppressed JS alert: ${jsAlertRequest.message}',
              );
            }
            return JsAlertResponse(
              handledByClient: true,
              action: JsAlertResponseAction.CONFIRM,
            );
          },
          onJsConfirm: (controller, jsConfirmRequest) async {
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[WebViewOverlayManager] Suppressed JS confirm: ${jsConfirmRequest.message}',
              );
            }
            return JsConfirmResponse(
              handledByClient: true,
              action: JsConfirmResponseAction.CONFIRM,
            );
          },
          onJsPrompt: (controller, jsPromptRequest) async {
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[WebViewOverlayManager] Suppressed JS prompt: ${jsPromptRequest.message}',
              );
            }
            return JsPromptResponse(
              handledByClient: true,
              action: JsPromptResponseAction.CONFIRM,
              value: jsPromptRequest.defaultValue ?? '',
            );
          },
        ),
      ),
    );

    // 插入到 Overlay
    final overlay = Overlay.of(context);
    overlay.insert(_overlayEntry!);

    // 等待 WebView 创建完成
    await _controllerCompleter!.future;

    _isInitialized = true;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewOverlayManager] Initialized');
    }
  }

  /// 获取 WebView 控制器（独占访问）
  ///
  /// 调用后必须调用 releaseWebView() 释放
  ///
  /// 抛出 StateError 如果：
  /// - WebView 已被其他调用者占用
  /// - 未初始化
  Future<InAppWebViewController> acquireWebView() async {
    if (_isInUse) {
      throw StateError(
        'WebView is already in use. '
        'Call releaseWebView() before acquiring again.',
      );
    }

    if (!_isInitialized) {
      await initialize();
    }

    if (_controller == null) {
      throw StateError(
        'WebView controller is null. '
        'Initialization may have failed.',
      );
    }

    _isInUse = true;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewOverlayManager] WebView acquired');
    }

    return _controller!;
  }

  /// Releases exclusive use of the shared controller.
  ///
  /// The next acquisition loads its own URL. Loading `about:blank` here would
  /// run asynchronously after the lease was released and can trigger the next
  /// request's callbacks on macOS.
  void releaseWebView() {
    _isInUse = false;
    _onLoadStopCallback = null;
    _onLoadStartCallback = null;
    _onErrorCallback = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewOverlayManager] WebView released');
    }
  }

  Future<void> invalidateController({required String reason}) async {
    if (kDebugMode) {
      AppLogger.instance.warning(
        '[WebViewOverlayManager] Invalidating WebView controller: $reason',
      );
    }

    _onLoadStopCallback = null;
    _onLoadStartCallback = null;
    _onErrorCallback = null;
    _isInUse = false;
    _controller = null;
    _controllerCompleter = null;
    _isInitialized = false;

    final entry = _overlayEntry;
    _overlayEntry = null;
    if (entry != null) {
      try {
        entry.remove();
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[WebViewOverlayManager] Overlay removal during invalidation failed: $e',
          );
        }
      }
    }
  }

  /// 销毁 Overlay
  ///
  /// 释放所有资源
  Future<void> dispose() async {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _controller = null;
    _controllerCompleter = null;
    _isInUse = false;
    _isInitialized = false;
    _initializingFuture = null;
    _onLoadStopCallback = null;
    _onLoadStartCallback = null;
    _onErrorCallback = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewOverlayManager] Disposed');
    }
  }

  /// 创建 WebView 配置
  ///
  /// 对齐 Kotlin 版 BackstageWebView 的配置
  InAppWebViewSettings _createWebViewSettings() {
    return InAppWebViewSettings(
      // 启用 JavaScript（必须）
      javaScriptEnabled: true,
      // 隐藏 WebView 不需要页面自行拉起新窗口/对话框。
      javaScriptCanOpenWindowsAutomatically: false,
      // 启用 DOM 存储
      domStorageEnabled: true,
      // 启用数据库
      databaseEnabled: true,
      // 启用缓存
      cacheEnabled: true,
      // 混合渲染（iOS 需要）
      useHybridComposition: true,

      // 禁用图片加载（性能优化，对齐 Android: settings.blockNetworkImage = true）
      blockNetworkImage: true,
      loadsImagesAutomatically: false,

      // User-Agent（模拟真实 Safari 浏览器）
      // 对齐 Android: settings.userAgentString = headerMap?.get(UA_NAME) ?: AppConfig.userAgent
      userAgent:
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15',

      // 允许混合内容（HTTPS 页面加载 HTTP 资源）
      // 对齐 Android: settings.mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,

      // 安全设置
      allowFileAccessFromFileURLs: false,
      allowUniversalAccessFromFileURLs: false,
    );
  }
}
