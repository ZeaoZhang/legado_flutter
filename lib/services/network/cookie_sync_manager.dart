import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show CookieManager, WebUri;
import 'package:legado_ios/apis/network/cookie_manager.dart' as http_cookie;
import 'package:legado_ios/utils/logger.dart';

/// Cookie 同步管理器
///
/// 统一管理 HTTP 客户端与 WebView 之间的 Cookie 同步
///
/// 对齐 Android 原版实现：
/// - applyToWebView: HTTP 存储 → WebView（加载页面前）
/// - syncFromWebView: WebView → HTTP 存储（加载页面后）
///
/// [PHASE: P0-2] Cookie 双向同步封装
class CookieSyncManager {
  static final CookieSyncManager _instance = CookieSyncManager._internal();
  static CookieSyncManager get instance => _instance;

  final http_cookie.CookieManager _cookieManager = http_cookie.CookieManager();

  CookieSyncManager._internal();

  /// 将 HTTP 存储的 Cookie 注入到 WebView
  ///
  /// 对齐 Android: CookieManager.applyToWebView()
  ///
  /// [url] 目标 URL，用于提取域名和获取相关 Cookie
  ///
  /// 调用时机：HeadlessWebView 加载页面之前
  ///
  /// [P0-2 修复] 使用完整 CookieData 注入，保留 HttpOnly/Secure/Domain/Path/Expires 属性
  Future<void> applyToWebView(String url, {bool preferExisting = false}) async {
    try {
      // 确保 CookieManager 已初始化
      await _cookieManager.initialize();

      // 解析 URL
      final uri = Uri.parse(url);
      final baseUrl = '${uri.scheme}://${uri.host}';

      final allCookies = _cookieManager.getCookiesForDomain(uri.host);

      if (allCookies.isEmpty) {
        if (kDebugMode) {
          developer.log(
            '[CookieSyncManager] applyToWebView: 无 Cookie 可注入 ($url)',
            name: 'CookieSyncManager',
          );
        }
        return;
      }

      // 获取 WebView 的 CookieManager
      final webViewCookieManager = CookieManager.instance();

      final existing = preferExisting
          ? await webViewCookieManager.getAllCookies()
          : [];
      int injectedCount = 0;
      for (final cookieData in allCookies.values) {
        if (cookieData.name.isEmpty) continue;
        if (existing.any(
          (cookie) =>
              cookie.name == cookieData.name &&
              (cookie.domain ?? uri.host).replaceFirst(RegExp(r'^\.'), '') ==
                  cookieData.domain &&
              (cookie.path ?? '/') == cookieData.path,
        )) {
          continue;
        }

        try {
          // [P0-2 修复] 传递完整 Cookie 属性
          await webViewCookieManager.setCookie(
            url: WebUri(baseUrl),
            name: cookieData.name,
            value: cookieData.value,
            domain: cookieData.hostOnly ? null : cookieData.domain,
            path: cookieData.path.isNotEmpty ? cookieData.path : '/',
            expiresDate: cookieData.expires?.millisecondsSinceEpoch,
            isHttpOnly: cookieData.httpOnly,
            isSecure: cookieData.secure,
          );
          injectedCount++;
        } catch (e) {
          if (kDebugMode) {
            // [P1 修复] 日志脱敏：仅输出 Cookie 名称，不输出 value
            developer.log(
              '[CookieSyncManager] 注入 Cookie 失败: ${cookieData.name}, error: $e',
              name: 'CookieSyncManager',
              level: 900,
            );
          }
        }
      }

      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] applyToWebView: 已注入 $injectedCount 条 Cookie 到 WebView ($url)',
          name: 'CookieSyncManager',
        );
        AppLogger.instance.debug(
          '[CookieSyncManager] ✓ 已注入 $injectedCount 条 Cookie 到 WebView',
        );
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] applyToWebView 失败: $e',
          name: 'CookieSyncManager',
          error: e,
          stackTrace: stackTrace,
          level: 1000,
        );
      }
    }
  }

  /// 从 WebView 同步 Cookie 到 HTTP 存储
  ///
  /// 对齐 Android: BackstageWebView.setCookie()
  ///
  /// [url] 页面 URL，用于提取域名和关联 Cookie
  ///
  /// 调用时机：HeadlessWebView 加载页面完成后
  Future<void> syncFromWebView(String url) async {
    try {
      final cookies = await readCookieData(url);
      await _cookieManager.saveWebViewCookies(url, cookies);

      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] syncFromWebView: 已同步 ${cookies.length} 条 Cookie 到 HTTP 存储 ($url)',
          name: 'CookieSyncManager',
        );
        AppLogger.instance.debug(
          '[CookieSyncManager] ✓ 已同步 ${cookies.length} 条 Cookie 到 HTTP 存储',
        );
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] syncFromWebView 失败: $e',
          name: 'CookieSyncManager',
          error: e,
          stackTrace: stackTrace,
          level: 1000,
        );
      }
    }
  }

  Future<List<http_cookie.CookieData>> readCookieData(String url) async {
    final uri = Uri.parse(url);
    final cookies = await CookieManager.instance().getCookies(url: WebUri(url));
    return cookies
        .map((cookie) {
          final domain = cookie.domain ?? uri.host;
          return http_cookie.CookieData(
            name: cookie.name,
            value: cookie.value,
            domain: domain.replaceFirst(RegExp(r'^\.'), '').toLowerCase(),
            path: cookie.path ?? '/',
            expires: cookie.expiresDate == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(cookie.expiresDate!),
            httpOnly: cookie.isHttpOnly ?? false,
            secure: cookie.isSecure ?? false,
            hostOnly: !domain.startsWith('.'),
            sessionOnly: cookie.isSessionOnly ?? cookie.expiresDate == null,
          );
        })
        .where((cookie) => cookie.matches(uri))
        .toList();
  }

  /// 获取指定 URL 的 Cookie 字符串
  ///
  /// [url] 目标 URL
  ///
  /// 返回格式：name1=value1; name2=value2
  Future<String?> getCookieString(String url) async {
    await _cookieManager.initialize();
    return _cookieManager.getCookie(url);
  }

  /// 清除指定 URL 的 Cookie
  ///
  /// [url] 目标 URL
  /// [clearWebView] 是否同时清除 WebView 的 Cookie
  Future<void> clearCookie(String url, {bool clearWebView = false}) async {
    final uri = Uri.parse(url);

    // 清除 HTTP 存储
    await _cookieManager.clearCookiesForDomain(uri.host);

    // 清除 WebView（可选）
    if (clearWebView) {
      try {
        final webViewCookieManager = CookieManager.instance();
        await webViewCookieManager.deleteCookies(
          url: WebUri(url),
          domain: uri.host,
        );

        if (kDebugMode) {
          developer.log(
            '[CookieSyncManager] clearCookie: 已清除 HTTP + WebView Cookie ($url)',
            name: 'CookieSyncManager',
          );
        }
      } catch (e) {
        if (kDebugMode) {
          developer.log(
            '[CookieSyncManager] 清除 WebView Cookie 失败: $e',
            name: 'CookieSyncManager',
            level: 900,
          );
        }
      }
    } else {
      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] clearCookie: 已清除 HTTP Cookie ($url)',
          name: 'CookieSyncManager',
        );
      }
    }
  }

  /// 清除所有 Cookie（HTTP + WebView）
  Future<void> clearAll() async {
    // 清除 HTTP 存储
    await _cookieManager.clearAll();

    // 清除 WebView
    try {
      final webViewCookieManager = CookieManager.instance();
      await webViewCookieManager.deleteAllCookies();

      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] clearAll: 已清除所有 Cookie',
          name: 'CookieSyncManager',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        developer.log(
          '[CookieSyncManager] 清除 WebView 所有 Cookie 失败: $e',
          name: 'CookieSyncManager',
          level: 900,
        );
      }
    }
  }

  /// 检查是否有 Cloudflare clearance cookie
  bool hasCloudflareClearance(String url) {
    return _cookieManager.hasCloudflareClearance(url);
  }

  /// 保存 Cookie 字符串到 HTTP 存储
  ///
  /// [url] 目标 URL
  /// [cookieString] Cookie 字符串，格式：name1=value1; name2=value2
  Future<void> saveCookie(String url, String cookieString) async {
    if (cookieString.isEmpty) return;
    await _cookieManager.replaceCookie(url, cookieString);
  }
}
