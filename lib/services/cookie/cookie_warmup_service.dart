import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/services/web/webview_factory.dart';
import 'package:legado_ios/utils/logger.dart';

/// Cookie 预热服务（无感知）
///
/// 背景：
/// - 部分书源脚本会直接调用 `cookie.getKey(domain, key)` 读取关键 Cookie（如 `sessionid` / `_csrfToken`）。
/// - 若本地尚无该 Cookie，会导致请求失败或频繁提示用户去“获取 Cookie/登录”。
/// - 对于这类“可通过访问页面自动下发”的 Cookie，可以用 Headless WebView 进行一次轻量预热，
///   将 Cookie 同步到应用内 [app_cookie.CookieManager]，避免用户手动点击。
class CookieWarmupService {
  static final CookieWarmupService instance = CookieWarmupService._();

  CookieWarmupService._();

  /// 同一域名短时间内最多预热一次，避免重复创建 WebView
  static const Duration _minWarmupInterval = Duration(minutes: 10);

  final Map<String, DateTime> _lastWarmupTimeByDomain = {};
  final Map<String, Future<void>> _inflightByDomain = {};

  /// 从一段规则文本里解析出 cookie.getKey/getCookie 依赖，并按需进行预热
  Future<void> warmupFromText(
    String text, {
    Duration timeout = const Duration(seconds: 5),
    int maxDomains = 5,
  }) async {
    if (text.isEmpty) return;

    // 快速路径：没有 cookie 关键字直接跳过
    if (!text.contains('cookie.getKey') && !text.contains('cookie.getCookie')) {
      return;
    }

    final requirements = _extractCookieRequirements(text);
    if (requirements.isEmpty) return;

    // 归并到 domain -> keys
    final Map<String, Set<String>> keysByDomain = {};
    for (final req in requirements) {
      keysByDomain.putIfAbsent(req.domain, () => {}).add(req.key);
      if (keysByDomain.length >= maxDomains) {
        // 保护：避免一个超大脚本触发过多域名预热
        break;
      }
    }

    for (final entry in keysByDomain.entries) {
      final domain = entry.key;
      final keys = entry.value;

      // 任意一个 key 缺失就尝试预热一次
      final needWarmup = await _anyKeyMissing(domain, keys);
      if (!needWarmup) continue;

      await warmupDomain(domain, timeout: timeout);
    }
  }

  /// 按域名进行一次预热（若近期已预热则跳过）
  Future<void> warmupDomain(
    String domain, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final normalizedDomain = _normalizeDomain(domain);
    if (normalizedDomain.isEmpty) return;

    if (!WebViewFactory.isInitialized) {
      // WebView 未初始化时直接降级
      return;
    }

    final now = DateTime.now();
    final last = _lastWarmupTimeByDomain[normalizedDomain];
    if (last != null && now.difference(last) < _minWarmupInterval) {
      return;
    }

    final inflight = _inflightByDomain[normalizedDomain];
    if (inflight != null) {
      return inflight;
    }

    final future = _doWarmup(normalizedDomain, timeout: timeout);
    _inflightByDomain[normalizedDomain] = future;

    try {
      await future;
      _lastWarmupTimeByDomain[normalizedDomain] = DateTime.now();
    } finally {
      _inflightByDomain.remove(normalizedDomain);
    }
  }

  Future<void> _doWarmup(String domain, {required Duration timeout}) async {
    final url = 'https://$domain/';

    try {
      if (kDebugMode) {
        AppLogger.instance.debug('[CookieWarmup] 预热开始: $domain');
      }

      // WebViewFactory 会在执行后自动提取并同步 Cookie 到 app_cookie.CookieManager
      await WebViewFactory.instance.executeJs(
        url: url,
        js: 'true',
        timeout: timeout,
      );

      if (kDebugMode) {
        AppLogger.instance.debug('[CookieWarmup] 预热完成: $domain');
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug('[CookieWarmup] 预热失败: $domain, error: $e');
      }
    }
  }

  Future<bool> _anyKeyMissing(String domain, Set<String> keys) async {
    final cookieManager = app_cookie.CookieManager();
    await cookieManager.initialize();

    final url = 'https://$domain/';
    final cookieHeader = cookieManager.getCookie(url) ?? '';
    final cookieMap = cookieManager.cookieToMap(cookieHeader);

    for (final key in keys) {
      final value = cookieMap[key];
      if (value == null || value.isEmpty) {
        return true;
      }
    }

    return false;
  }

  List<_CookieRequirement> _extractCookieRequirements(String text) {
    final cookiePattern = RegExp(
      r'''cookie\.(getKey|getCookie)\s*\(\s*["']([^"']+)["']\s*,\s*["']([^"']+)["']''',
      caseSensitive: false,
    );

    final results = <_CookieRequirement>[];
    for (final match in cookiePattern.allMatches(text)) {
      final raw = match.group(2);
      final key = match.group(3);
      if (raw == null || key == null) continue;

      final host = _extractHost(raw);
      if (host.isEmpty) continue;

      results.add(_CookieRequirement(domain: host, key: key));
    }

    return results;
  }

  String _normalizeDomain(String domain) {
    final host = _extractHost(domain);
    if (host.isEmpty) return '';

    return host.toLowerCase().replaceFirst(
      RegExp(r'^(www\\.|m\\.)', caseSensitive: false),
      '',
    );
  }

  String _extractHost(String urlOrDomain) {
    final trimmed = urlOrDomain.trim();
    if (trimmed.isEmpty) return '';

    try {
      final uri =
          trimmed.startsWith('http://') || trimmed.startsWith('https://')
          ? Uri.parse(trimmed)
          : Uri.parse('https://$trimmed');
      if (uri.host.isNotEmpty) return uri.host;
    } catch (_) {
      // ignore
    }

    return trimmed
        .replaceAll(RegExp(r'^https?://', caseSensitive: false), '')
        .split('/')
        .first;
  }
}

class _CookieRequirement {
  final String domain;
  final String key;

  const _CookieRequirement({required this.domain, required this.key});
}
