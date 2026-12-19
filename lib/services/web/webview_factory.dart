import 'package:flutter/foundation.dart';
import 'package:legado_ios/services/web/real_webview_service.dart';
import 'package:legado_ios/services/web/webview_overlay_manager.dart';
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// WebView 服务工厂
///
/// 全平台统一使用 RealWebViewService（真实 WebView），绕过 headless 检测。
///
/// 使用方式：
/// ```dart
/// // 初始化（在 MaterialApp 构建后调用）
/// await WebViewFactory.initialize();
///
/// // 获取服务实例
/// final service = WebViewFactory.instance;
///
/// // 使用服务
/// final source = await service.getSource(url: 'https://example.com');
/// ```
class WebViewFactory {
  static WebViewService? _instance;
  static bool _isInitialized = false;
  static Future<void>? _initializingFuture;

  /// 获取 WebView 服务实例
  ///
  /// 全平台统一使用 RealWebViewService
  static WebViewService get instance {
    _instance ??= RealWebViewService.instance;
    return _instance!;
  }

  /// 初始化 WebView 服务
  ///
  /// 必须在 MaterialApp 构建后调用（如在 initState 的 addPostFrameCallback 中）
  static Future<void> initialize() async {
    if (_isInitialized) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewFactory] Already initialized, skipping',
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

  static Future<void> _performInitialize() async {
    if (_isInitialized) {
      return;
    }

    try {
      await WebViewOverlayManager.instance.initialize();
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewFactory] WebView Overlay initialized',
        );
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        AppLogger.instance.error(
          '[WebViewFactory] Failed to initialize overlay: $e',
          e,
          stackTrace,
        );
      }
      // 初始化失败，后续调用时会尝试重新初始化
      rethrow;
    }

    _isInitialized = true;
  }

  /// 释放资源
  static Future<void> dispose() async {
    await _instance?.dispose();
    _instance = null;
    await WebViewOverlayManager.instance.dispose();
    _isInitialized = false;
    _initializingFuture = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewFactory] Disposed');
    }
  }

  /// 重置工厂状态
  ///
  /// 用于测试或需要完全重新初始化时
  static void reset() {
    _instance = null;
    _isInitialized = false;
    _initializingFuture = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewFactory] Reset');
    }
  }

  /// 获取当前使用的服务类型名称
  static String get currentServiceType => 'RealWebViewService';

  /// 检查是否已初始化
  static bool get isInitialized => _isInitialized;
}
