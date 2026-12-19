import 'dart:async';

import 'package:flutter/material.dart';
import 'package:legado_ios/pages/browser/start_browser_page.dart';
import 'package:legado_ios/services/web/webview_overlay_manager.dart';
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// startBrowser 调度服务（对齐 legado SourceVerificationHelp 设计意图）
///
/// 负责把 JS 调用切换到“可见 WebView 页面”：
/// - startBrowser: 打开页面，不阻塞 JS
/// - startBrowserAwait: 打开页面并等待“完成”后返回源码
class StartBrowserService {
  StartBrowserService({required WebViewService webViewService})
    : _webViewService = webViewService;

  final WebViewService _webViewService;
  static const bool _preferHeadlessInE2e = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );

  DateTime? _lastOpenAt;
  String? _lastOpenUrl;

  Future<void> open({
    required String url,
    String title = '',
    bool allowInteractiveLogin = true,
  }) async {
    if (!allowInteractiveLogin) return;
    final normalized = url.trim();
    if (normalized.isEmpty) return;

    // 防止短时间重复弹出同一个 startBrowser 页面
    final now = DateTime.now();
    if (_lastOpenUrl == normalized &&
        _lastOpenAt != null &&
        now.difference(_lastOpenAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastOpenUrl = normalized;
    _lastOpenAt = now;

    if (_preferHeadlessInE2e) {
      AppLogger.instance.info(
        '[StartBrowserService] E2E mode active, skipping visible browser for $normalized',
      );
      unawaited(_fallbackGetSource(normalized));
      return;
    }

    final navigator = await _waitNavigatorState();
    if (navigator == null) {
      AppLogger.instance.warning(
        '[StartBrowserService] navigator unavailable, skip visible browser',
      );
      return;
    }

    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => StartBrowserPage(
            url: normalized,
            title: title,
            awaitResult: false,
          ),
          settings: const RouteSettings(name: 'startBrowser'),
        ),
      ),
    );
  }

  Future<String> openAndAwait({
    required String url,
    String title = '',
    bool refetchAfterSuccess = true,
    bool allowInteractiveLogin = true,
  }) async {
    if (!allowInteractiveLogin) return '';
    final normalized = url.trim();
    if (normalized.isEmpty) return '';

    if (_preferHeadlessInE2e) {
      AppLogger.instance.info(
        '[StartBrowserService] E2E mode active, using hidden webview for $normalized',
      );
      return _fallbackGetSource(normalized);
    }

    final navigator = await _waitNavigatorState();
    if (navigator == null) {
      AppLogger.instance.warning(
        '[StartBrowserService] navigator unavailable, fallback hidden webview',
      );
      return _fallbackGetSource(normalized);
    }

    final result = await navigator.push<String>(
      MaterialPageRoute<String>(
        builder: (_) => StartBrowserPage(
          url: normalized,
          title: title,
          awaitResult: true,
          refetchAfterSuccess: refetchAfterSuccess,
        ),
        settings: const RouteSettings(name: 'startBrowserAwait'),
      ),
    );
    return result ?? '';
  }

  Future<String> _fallbackGetSource(String url) async {
    try {
      final source = await _webViewService.getSource(
        url: url,
        timeout: const Duration(seconds: 45),
      );
      return source ?? '';
    } catch (e) {
      AppLogger.instance.warning(
        '[StartBrowserService] fallback getSource failed: $e',
      );
      return '';
    }
  }

  Future<NavigatorState?> _waitNavigatorState({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final navigator = WebViewOverlayManager.navigatorKey.currentState;
      if (navigator != null && navigator.mounted) {
        return navigator;
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    final navigator = WebViewOverlayManager.navigatorKey.currentState;
    if (navigator != null && navigator.mounted) {
      return navigator;
    }
    return null;
  }
}
