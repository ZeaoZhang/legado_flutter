import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tldts/tldts.dart' as tldts;
import 'package:tldts/core/options.dart' as tldts_core;
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/database/database_service.dart'
    as db_service;

typedef CookieScope = ({String domain, String path, String name});
typedef CookieScopeRecorder = Future<void> Function(Iterable<CookieScope>);
typedef _ResponseCookieWriter =
    Future<void> Function(
      String url,
      Future<void> Function(CookieScopeRecorder) save,
    );

/// Cookie 数据模型
class CookieData {
  final String name;
  final String value;
  final String domain;
  final String path;
  final DateTime? expires;
  final bool httpOnly;
  final bool secure;
  final bool hostOnly;
  final bool sessionOnly;

  CookieData({
    required this.name,
    required this.value,
    required String domain,
    this.path = '/',
    this.expires,
    this.httpOnly = false,
    this.secure = false,
    this.hostOnly = true,
    this.sessionOnly = false,
  }) : domain = domain.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');

  bool get isExpired {
    if (expires == null) return false;
    return DateTime.now().isAfter(expires!);
  }

  String get storageKey => '$path\u0000$name';

  CookieScope get scope => (domain: domain, path: path, name: name);

  bool matches(Uri uri) {
    if (isExpired || (secure && uri.scheme != 'https')) return false;
    final host = uri.host.toLowerCase();
    final cookieDomain = domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    if (!hostOnly && CookieManager.isPublicSuffix(cookieDomain)) return false;
    if (host != cookieDomain &&
        (hostOnly || !host.endsWith('.$cookieDomain'))) {
      return false;
    }
    final requestPath = uri.path.isEmpty ? '/' : uri.path;
    return requestPath == path ||
        (requestPath.startsWith(path) &&
            (path.endsWith('/') ||
                requestPath.substring(path.length).startsWith('/')));
  }

  /// 从 Set-Cookie 头解析
  factory CookieData.fromSetCookie(
    String setCookie,
    String defaultDomain, {
    String defaultPath = '/',
  }) {
    final parts = setCookie.split(';').map((s) => s.trim()).toList();
    final mainPart = parts[0].split('=');

    String name = mainPart[0].trim();
    String value = mainPart.length > 1
        ? mainPart.sublist(1).join('=').trim()
        : '';
    String domain = defaultDomain;
    String path = defaultPath;
    int? maxAgeSeconds;
    DateTime? expires;
    bool httpOnly = false;
    bool secure = false;
    bool hostOnly = true;

    for (int i = 1; i < parts.length; i++) {
      final part = parts[i].toLowerCase();

      if (part.startsWith('domain=')) {
        hostOnly = false;
        domain = parts[i].substring(7).trim().toLowerCase();
        if (domain.startsWith('.')) domain = domain.substring(1);
      } else if (part.startsWith('path=')) {
        path = parts[i].substring(5).trim();
      } else if (part.startsWith('expires=')) {
        try {
          expires = HttpDate.parse(parts[i].substring(8).trim());
        } catch (e) {
          // 解析失败，忽略
        }
      } else if (part.startsWith('max-age=')) {
        try {
          maxAgeSeconds = int.parse(parts[i].substring(8).trim());
        } catch (e) {
          // 解析失败，忽略
        }
      } else if (part == 'httponly') {
        httpOnly = true;
      } else if (part == 'secure') {
        secure = true;
      }
    }

    if (maxAgeSeconds != null) {
      expires = DateTime.now().add(Duration(seconds: maxAgeSeconds));
    }
    if (!path.startsWith('/')) path = defaultPath;
    return CookieData(
      name: name,
      value: value,
      domain: domain,
      path: path,
      expires: expires,
      httpOnly: httpOnly,
      secure: secure,
      hostOnly: hostOnly,
      sessionOnly: expires == null,
    );
  }

  /// 转换为 Cookie 头格式
  String toCookieString() {
    return '$name=$value';
  }

  /// 序列化为 JSON
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'value': value,
      'domain': domain,
      'path': path,
      'expires': expires?.toIso8601String(),
      'httpOnly': httpOnly,
      'secure': secure,
      'hostOnly': hostOnly,
      'sessionOnly': sessionOnly,
    };
  }

  /// 从 JSON 反序列化
  factory CookieData.fromJson(Map<String, dynamic> json) {
    return CookieData(
      name: json['name'],
      value: json['value'],
      domain: json['domain'],
      path: json['path'] ?? '/',
      expires: json['expires'] != null ? DateTime.parse(json['expires']) : null,
      httpOnly: json['httpOnly'] ?? false,
      secure: json['secure'] ?? false,
      hostOnly: json['hostOnly'] ?? true,
      sessionOnly: json['sessionOnly'] ?? false,
    );
  }
}

/// Cookie 管理器（完全对齐 Android 原版）
///
/// 负责：
/// 1. 跨请求持久化 Cookie
/// 2. 按域名管理 Cookie
/// 3. 支持 Cloudflare cf_clearance cookie
/// 4. 自动清理过期 Cookie
/// 5. Session Cookie 分离管理（对齐 Android）
/// 6. Cookie 大小限制（16KB，允许更大的 Cookie）
/// 7. Cookie 合并逻辑（对齐 Android）
class CookieManager {
  static CookieManager? _instance;
  static const String _storageKey = 'legado_cookie_store';
  static const String _scopeKey = 'legado_cookie_scoped_hosts';
  final Set<String> _scopedHosts = {};

  bool hasStructuredCookies(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    return _scopedHosts.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
  }

  /// Cookie 大小限制（16KB，允许更大的 Cookie 以支持复杂网站）
  static const int maxCookieSize = 16384;

  /// 请求头中的 Cookie 安全阈值（对齐 Android，避免触发 HTTP 431）
  static const int maxRequestCookieSize = 4096;

  static final Map<String, bool> _publicSuffixCache = {};

  /// Returns whether [domain] is a public suffix (for example `com` or
  /// `co.uk`) and therefore cannot be used as a Domain cookie scope.
  static bool isPublicSuffix(String domain) {
    final normalized = domain.trim().toLowerCase().replaceFirst(
      RegExp(r'^\.'),
      '',
    );
    if (normalized.isEmpty) return false;
    return _publicSuffixCache.putIfAbsent(normalized, () {
      final suffix = tldts
          .parse(normalized, tldts_core.Options(allowPrivateDomains: true))
          .publicSuffix
          ?.toLowerCase();
      return suffix == normalized;
    });
  }

  /// 持久 Cookie 存储（domain -> (name -> CookieData)）
  final Map<String, Map<String, CookieData>> _cookieStore = {};

  /// Session Cookie 存储（内存，应用关闭清除，对齐 Android）
  final Map<String, Map<String, CookieData>> _sessionCookies = {};

  bool _initialized = false;
  Future<void>? _initialization;
  Future<void> _persistQueue = Future.value();

  CookieManager._internal();

  factory CookieManager() {
    _instance ??= CookieManager._internal();
    return _instance!;
  }

  @visibleForTesting
  static Future<void> resetInstance() async {
    await _instance?._persistQueue;
    _instance = null;
  }

  /// 初始化：优先从数据库加载（对齐 Android），降级到 SharedPreferences
  Future<void> initialize() => _initialized
      ? Future<void>.value()
      : (_initialization ??= _loadCookies());

  Future<void> _loadCookies() async {
    try {
      final metadataPrefs = await SharedPreferences.getInstance();
      _scopedHosts.addAll(metadataPrefs.getStringList(_scopeKey) ?? []);
      final metadata = metadataPrefs.getString(_storageKey);
      if (metadata != null) {
        final data = jsonDecode(metadata) as Map<String, dynamic>;
        for (final entry in data.entries) {
          final stored = entry.value as Map<String, dynamic>;
          _cookieStore[entry.key] = {};
          for (final value in stored.values) {
            final cookie = CookieData.fromJson(
              Map<String, dynamic>.from(value),
            );
            if (!cookie.isExpired) {
              _cookieStore[entry.key]![cookie.storageKey] = cookie;
            }
          }
        }
        _initialized = true;
        return;
      }
      // 兼容迁移：旧数据库只保存 Cookie 字符串。
      try {
        final cookieDao = db_service.cookieDao;
        final allCookies = await cookieDao.getAll();

        if (allCookies.isNotEmpty) {
          // 从数据库成功加载
          for (final entry in allCookies.entries) {
            // 历史兼容：旧逻辑可能把完整 URL（如 https://xxx/）作为 key 存入 cookies 表；
            // CookieManager 内部以“域名”为索引，因此这里统一归一化为 host。
            final domain = _normalizeDomainKey(entry.key);
            final cookieString = entry.value;

            if (domain.isEmpty || cookieString.isEmpty) {
              continue;
            }

            _cookieStore[domain] ??= {};
            final cookieMap = cookieToMap(cookieString);

            for (final cookieEntry in cookieMap.entries) {
              _cookieStore[domain]!['/\u0000${cookieEntry.key}'] = CookieData(
                name: cookieEntry.key,
                value: cookieEntry.value,
                domain: domain,
              );
            }
          }

          if (kDebugMode) {
            AppLogger.instance.debug(
              '[CookieManager] 从数据库加载 ${_cookieStore.length} 个域名的 Cookie',
            );
          }

          _initialized = true;
          return;
        }
      } catch (dbError) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[CookieManager] 数据库加载失败，降级到 SharedPreferences',
            dbError,
          );
        }
      }

      // 降级：从 SharedPreferences 加载
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);

      if (stored != null) {
        final Map<String, dynamic> data = jsonDecode(stored);

        for (final entry in data.entries) {
          final domain = entry.key;
          final cookies = entry.value as Map<String, dynamic>;

          _cookieStore[domain] = {};
          for (final cookieEntry in cookies.entries) {
            final cookieData = CookieData.fromJson(cookieEntry.value);
            if (!cookieData.isExpired) {
              _cookieStore[domain]![cookieData.storageKey] = cookieData;
            }
          }
        }

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[CookieManager] 从 SharedPreferences 加载 ${_cookieStore.length} 个域名的 Cookie',
          );
        }
      }

      _initialized = true;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[CookieManager] 初始化失败', e);
      }
      _initialized = true; // 即使失败也标记为已初始化，避免重复尝试
    }
  }

  /// 保存 Cookie（优先使用数据库，降级到 SharedPreferences）
  Future<void> _persist() {
    // 串行化持久化任务，避免并发写入导致 _cookieStore 迭代时发生并发修改异常
    _persistQueue = _persistQueue
        .catchError((_) {})
        .then((_) => _persistInternal());

    return _persistQueue;
  }

  Future<void> _persistInternal() async {
    try {
      // 对 _cookieStore 做一次快照，避免持久化过程中被并发修改
      final storeSnapshot = <String, Map<String, CookieData>>{};
      for (final entry in _cookieStore.entries) {
        storeSnapshot[entry.key] = Map<String, CookieData>.from(entry.value);
      }

      // 保存完整 Cookie 属性，数据库字符串仅用于旧接口兼容。
      final prefs = await SharedPreferences.getInstance();

      final Map<String, dynamic> data = {};
      for (final entry in storeSnapshot.entries) {
        data[entry.key] = {};
        for (final cookieEntry in entry.value.entries) {
          data[entry.key][cookieEntry.key] = cookieEntry.value.toJson();
        }
      }

      if (!await prefs.setString(_storageKey, jsonEncode(data)) ||
          !await prefs.setStringList(_scopeKey, _scopedHosts.toList())) {
        throw StateError('Cookie 属性持久化失败');
      }

      // 优先尝试保存到数据库
      try {
        final cookieDao = db_service.cookieDao;

        for (final entry in storeSnapshot.entries) {
          final domain = entry.key;
          final cookieString = getCookieHeader('https://$domain/') ?? '';

          // 应用大小限制
          final limitedCookie = limitCookieSize(cookieString);

          await cookieDao.insert(domain, limitedCookie);
        }

        if (kDebugMode) {
          AppLogger.instance.debug('[CookieManager] Cookie 已保存到数据库');
        }
        return;
      } catch (dbError) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[CookieManager] 数据库保存失败，降级到 SharedPreferences',
            dbError,
          );
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[CookieManager] 持久化失败: $e');
      }
      rethrow;
    }
  }

  static final _responseWriteScope = Object();

  static bool get hasResponseCookieWriter =>
      Zone.current[_responseWriteScope] != null;

  bool containsCookieScope(CookieScope scope) {
    final key = '${scope.path}\u0000${scope.name}';
    return _cookieStore[scope.domain]?[key]?.isExpired == false ||
        _sessionCookies[scope.domain]?[key]?.isExpired == false;
  }

  /// Routes login response writes, including intermediate redirects, through
  /// the credential queue without changing ordinary HTTP requests.
  static T withResponseCookieWriter<T>(
    Future<void> Function(String, Future<void> Function(CookieScopeRecorder))
    writer,
    T Function() run,
  ) => runZoned(run, zoneValues: {_responseWriteScope: writer});

  /// 从 Set-Cookie 响应头保存 Cookie
  Future<void> saveCookiesFromHeaders(
    Map<String, List<String>> headers,
    String url,
  ) {
    final writer = Zone.current[_responseWriteScope] as _ResponseCookieWriter?;
    if (writer == null) return _saveResponseCookies(headers, url);
    if (!headers.keys.any((name) => name.toLowerCase() == 'set-cookie')) {
      return Future<void>.value();
    }
    return writer(url, (record) => _saveResponseCookies(headers, url, record));
  }

  Future<void> _saveResponseCookies(
    Map<String, List<String>> headers,
    String url, [
    CookieScopeRecorder? record,
  ]) async {
    if (!_initialized) await initialize();

    final setCookieHeaders = headers.entries
        .where((entry) => entry.key.toLowerCase() == 'set-cookie')
        .expand((entry) => entry.value)
        .toList();
    if (setCookieHeaders.isEmpty) return;

    final uri = Uri.parse(url);
    final domain = _extractDomain(uri.host);
    final updates = <CookieData>[];

    for (final setCookie in setCookieHeaders) {
      try {
        final responsePath = uri.path;
        final defaultPath =
            responsePath.startsWith('/') && responsePath.lastIndexOf('/') > 0
            ? responsePath.substring(0, responsePath.lastIndexOf('/'))
            : '/';
        final cookie = CookieData.fromSetCookie(
          setCookie,
          domain,
          defaultPath: defaultPath,
        );

        if ((!cookie.hostOnly && isPublicSuffix(cookie.domain)) ||
            (uri.host != cookie.domain &&
                !uri.host.endsWith('.${cookie.domain}'))) {
          continue;
        }
        updates.add(cookie);
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.error('[CookieManager] 解析 Set-Cookie 失败: $e');
        }
      }
    }
    if (updates.isEmpty) return;
    if (record != null) await record(updates.map((cookie) => cookie.scope));
    _applyCookieUpdates(updates);

    await _persist();
  }

  /// 获取指定域名的所有有效 Cookie
  Map<String, CookieData> getCookiesForDomain(
    String host, {
    bool includeSession = true,
  }) {
    if (!_initialized) return {};
    final domain = _extractDomain(host);
    final result = <String, CookieData>{};
    for (final store in [_cookieStore, if (includeSession) _sessionCookies]) {
      for (final cookies in store.values) {
        for (final cookie in cookies.values) {
          if (!cookie.isExpired &&
              (cookie.hostOnly || !isPublicSuffix(cookie.domain)) &&
              (domain == cookie.domain ||
                  (!cookie.hostOnly && domain.endsWith('.${cookie.domain}')))) {
            result['${cookie.domain}\u0000${cookie.storageKey}'] = cookie;
          }
        }
      }
    }
    return result;
  }

  List<CookieData> cookiesForUrl(String url, {bool includeSession = true}) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty || !_initialized) return [];
    final cookies = getCookiesForDomain(
      uri.host,
      includeSession: includeSession,
    ).values.where((cookie) => cookie.matches(uri)).toList();
    cookies.sort((a, b) => b.path.length.compareTo(a.path.length));
    return cookies;
  }

  String? getCookieHeader(String url) {
    final cookies = cookiesForUrl(url, includeSession: false);
    if (cookies.isEmpty) return null;
    return cookies.map((c) => c.toCookieString()).join('; ');
  }

  /// Native Cookie snapshots retain their scope and replace only matching scopes.
  Future<void> saveCookieData(Iterable<CookieData> cookies) async {
    await initialize();
    _applyCookieUpdates(cookies);
    await _persist();
  }

  void _applyCookieUpdates(Iterable<CookieData> cookies) {
    for (final cookie in cookies) {
      final domain = cookie.domain;
      if (!cookie.hostOnly && isPublicSuffix(domain)) continue;
      _scopedHosts.add(domain);
      _cookieStore[domain]?.remove(cookie.storageKey);
      _sessionCookies[domain]?.remove(cookie.storageKey);
      if (!cookie.isExpired) {
        final store = cookie.sessionOnly ? _sessionCookies : _cookieStore;
        (store[domain] ??= {})[cookie.storageKey] = cookie;
      }
    }
  }

  /// Replace cookies visible at this URL with an authoritative native snapshot.
  Future<void> saveWebViewCookies(
    String url,
    Iterable<CookieData> cookies, {
    CookieScopeRecorder? record,
  }) async {
    await initialize();
    final uri = Uri.parse(url);
    final updates = cookies
        .where((cookie) => cookie.hostOnly || !isPublicSuffix(cookie.domain))
        .toList();
    if (record != null) await record(updates.map((cookie) => cookie.scope));
    _scopedHosts.add(uri.host);
    for (final store in [_cookieStore, _sessionCookies]) {
      for (final scoped in store.values) {
        scoped.removeWhere((_, cookie) => cookie.matches(uri));
      }
    }
    _applyCookieUpdates(updates);
    await _persist();
  }

  /// 清除指定域名的 Cookie
  Future<void> clearCookiesForDomain(String host) async {
    if (!_initialized) await initialize();

    final domain = _extractDomain(host);
    for (final store in [_cookieStore, _sessionCookies]) {
      store.removeWhere(
        (host, _) => host == domain || host.endsWith('.$domain'),
      );
    }
    _scopedHosts.add(domain);

    if (kDebugMode) {
      AppLogger.instance.debug('[CookieManager] 已清除域名 $domain 的 Cookie');
    }

    await _persist();
  }

  /// Remove only cookies that would be sent to one of the supplied URLs.
  /// This clears parent-domain cookies used by a source without deleting
  /// unrelated host-only cookies stored for sibling subdomains.
  Future<Set<String>> clearCookiesForUrls(
    Iterable<String> urls, {
    Set<CookieScope> scopes = const {},
  }) async {
    if (!_initialized) await initialize();
    final uris = urls
        .map(Uri.tryParse)
        .whereType<Uri>()
        .where(
          (uri) =>
              uri.host.isNotEmpty &&
              (uri.scheme == 'http' || uri.scheme == 'https'),
        )
        .toList(growable: false);
    if (uris.isEmpty && scopes.isEmpty) return const {};

    final removedDomains = scopes.map((scope) => scope.domain).toSet();
    for (final store in [_cookieStore, _sessionCookies]) {
      final emptyDomains = <String>[];
      for (final entry in store.entries) {
        entry.value.removeWhere((_, cookie) {
          final matches =
              scopes.contains(cookie.scope) || uris.any(cookie.matches);
          if (matches) removedDomains.add(cookie.domain);
          return matches;
        });
        if (entry.value.isEmpty) emptyDomains.add(entry.key);
      }
      for (final domain in emptyDomains) {
        store.remove(domain);
      }
    }

    // A retry must persist even when a prior attempt already removed the
    // matching cookies from memory but failed to save that deletion.
    await _persist();
    return removedDomains;
  }

  /// 清除所有 Cookie
  Future<void> clearAll() async {
    if (!_initialized) await initialize();

    _cookieStore.clear();
    _sessionCookies.clear();
    _scopedHosts.clear();

    await _persist();
    try {
      await db_service.cookieDao.deleteAll();
    } catch (error) {
      AppLogger.instance.debug('[CookieManager] 清除旧数据库 Cookie 失败: $error');
    }

    if (kDebugMode) {
      AppLogger.instance.debug('[CookieManager] 已清除所有 Cookie');
    }
  }

  /// Host-only cookies must keep the exact host, including www.
  String _extractDomain(String host) =>
      host.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');

  /// 将数据库 key 归一化为可用域名
  ///
  /// 数据库中可能存在以下形式的 key：
  /// - 域名：`fanqienovel.com`
  /// - 完整 URL：`https://fanqienovel.com/`
  /// - 带 fragment 的 URL：`http://api.xxx.com#`
  ///
  /// CookieManager 内部使用“域名”作为索引，因此统一提取实际 host，保留子域。
  String _normalizeDomainKey(String rawKey) {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) return '';

    try {
      final uri = trimmed.contains('://')
          ? Uri.parse(trimmed)
          : Uri.parse('https://$trimmed');
      if (uri.host.isNotEmpty) {
        return _extractDomain(uri.host.toLowerCase());
      }
    } catch (_) {
      // ignore
    }

    // 兜底：按 / 分割取首段，并移除 scheme
    final host = trimmed
        .replaceAll(RegExp(r'^https?://', caseSensitive: false), '')
        .split('/')
        .first;
    return _extractDomain(host.toLowerCase());
  }

  /// 检查是否有 Cloudflare clearance cookie
  bool hasCloudflareClearance(String url) {
    if (!_initialized) return false;

    return cookiesForUrl(url).any((cookie) => cookie.name == 'cf_clearance');
  }

  // ==================== 新增：对齐 Android 原版功能 ====================

  /// 保存 Session Cookie（仅内存，应用关闭清除）
  ///
  /// 对齐 Android: CookieManager.saveSessionCookie()
  void saveSessionCookie(String url, Map<String, String> cookies) {
    final domain = _extractDomain(Uri.parse(url).host);
    _sessionCookies[domain] ??= {};

    for (final entry in cookies.entries) {
      _sessionCookies[domain]!['/\u0000${entry.key}'] = CookieData(
        name: entry.key,
        value: entry.value,
        domain: domain,
        sessionOnly: true,
      );
    }

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[CookieManager] 保存 Session Cookie: ${cookies.length} 个 for $domain',
      );
    }
  }

  /// 获取 Session Cookie
  ///
  /// 对齐 Android: CookieManager.getSessionCookie()
  Map<String, CookieData> getSessionCookies(String url) {
    final domain = _extractDomain(Uri.parse(url).host);
    return _sessionCookies[domain] ?? {};
  }

  /// 获取 Cookie（合并持久 + Session）
  ///
  /// 对齐 Android: CookieStore.getCookie()
  String? getCookie(String url) {
    if (!_initialized) return null;

    final cookies = cookiesForUrl(url);
    if (cookies.isEmpty) return null;
    final merged = cookies.map((cookie) => cookie.toCookieString()).join('; ');

    // 请求发送前做一次严格限长，降低 431 风险。
    return limitCookieSize(
      merged,
      maxSize: maxRequestCookieSize,
      preferAuthCookies: true,
    );
  }

  /// 仅获取持久 Cookie（不包含 Session）
  ///
  /// 对齐 Android: CookieStore.getCookieNoSession()
  String? getCookieNoSession(String url) {
    return getCookieHeader(url);
  }

  /// 清除所有 Session Cookie
  void clearAllSessionCookies() {
    _sessionCookies.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[CookieManager] 已清除所有 Session Cookie');
    }
  }

  /// Cookie 字符串转 Map（对齐 Android: cookieToMap）
  Map<String, String> cookieToMap(String cookieString) {
    final map = <String, String>{};
    if (cookieString.isEmpty) return map;

    final pairs = cookieString.split(';').map((s) => s.trim());

    for (final pair in pairs) {
      final parts = pair.split('=');
      if (parts.length >= 2) {
        final key = parts[0].trim();
        final value = parts.sublist(1).join('=').trim();

        if (key.isNotEmpty && (value.isNotEmpty || value == 'null')) {
          map[key] = value;
        }
      }
    }

    return map;
  }

  /// Map 转 Cookie 字符串（对齐 Android: mapToCookie）
  String mapToCookie(Map<String, String> map) {
    if (map.isEmpty) return '';
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// 合并多个 Cookie 字符串（对齐 Android: mergeCookies）
  ///
  /// 后面的 Cookie 覆盖前面的同名 Cookie
  String? mergeCookies(String? cookie1, String? cookie2) {
    if ((cookie1 == null || cookie1.isEmpty) &&
        (cookie2 == null || cookie2.isEmpty)) {
      return null;
    }

    if (cookie1 == null || cookie1.isEmpty) return cookie2;
    if (cookie2 == null || cookie2.isEmpty) return cookie1;

    final map1 = cookieToMap(cookie1);
    final map2 = cookieToMap(cookie2);

    map1.addAll(map2);

    return mapToCookie(map1);
  }

  /// Merge request headers without collapsing same-name cookies at different paths.
  /// Explicit source/login headers override all stored values with the same name.
  String? mergeRequestCookies(String? stored, String? overrides) {
    List<String> pairs(String? value) => (value ?? '')
        .split(';')
        .map((pair) => pair.trim())
        .where((pair) => pair.indexOf('=') > 0)
        .toList();
    String name(String pair) => pair.substring(0, pair.indexOf('=')).trim();
    final explicit = pairs(overrides);
    final names = explicit.map(name).toSet();
    final merged = [
      ...pairs(stored).where((pair) => !names.contains(name(pair))),
      ...explicit,
    ];
    return merged.isEmpty ? null : merged.join('; ');
  }

  /// Cookie 大小限制
  ///
  /// [maxSize] 默认 16KB（存储场景）；请求发送前建议使用 4KB。
  /// [preferAuthCookies] 为 true 时优先保留认证/会话类 Cookie。
  String limitCookieSize(
    String cookieString, {
    int maxSize = maxCookieSize,
    bool preferAuthCookies = false,
  }) {
    if (cookieString.length <= maxSize) {
      return cookieString;
    }

    final authKeywords = <String>[
      'token',
      'auth',
      'session',
      'sess',
      'sid',
      'jwt',
      'csrf',
      'passport',
      'cf_clearance',
      '__cf_bm',
      'phpsessid',
      'jsessionid',
    ];
    final trackingPrefixes = <String>[
      '_ga',
      '_gid',
      '_gat',
      '_gcl',
      '_fbp',
      '__utm',
      '_ym',
      'hm_',
      '_pk_',
      'amp_',
    ];

    bool isAuthCookie(String key) {
      final lower = key.toLowerCase();
      for (final keyword in authKeywords) {
        if (lower.contains(keyword)) {
          return true;
        }
      }
      return false;
    }

    bool isTrackingCookie(String key) {
      final lower = key.toLowerCase();
      for (final prefix in trackingPrefixes) {
        if (lower.startsWith(prefix)) {
          return true;
        }
      }
      return false;
    }

    if (kDebugMode) {
      AppLogger.instance.warning(
        '[CookieManager] Cookie 超过限制 (${cookieString.length} > $maxSize 字节)，自动删减',
      );
    }

    final pairs = cookieString
        .split(';')
        .map((pair) => pair.trim())
        .where((pair) => pair.indexOf('=') > 0)
        .toList();
    String name(String pair) => pair.substring(0, pair.indexOf('=')).trim();
    String buildCookie() => pairs.join('; ');
    void removePairs(List<String> candidates) {
      for (final pair in candidates) {
        if (buildCookie().length <= maxSize) break;
        pairs.remove(pair);
      }
    }

    // Retain the original path ordering and duplicate names in retained cookies.
    removePairs(pairs.where((pair) => isTrackingCookie(name(pair))).toList());
    final nonAuth =
        pairs
            .where((pair) => !preferAuthCookies || !isAuthCookie(name(pair)))
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    removePairs(nonAuth);
    final remaining = List<String>.from(pairs)
      ..sort((a, b) => b.length.compareTo(a.length));
    removePairs(remaining);
    final result = buildCookie();

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[CookieManager] Cookie 删减完成: ${cookieString.length} → ${result.length} 字节',
      );
    }

    return result;
  }

  /// 替换 Cookie（对齐 Android: replaceCookie）
  ///
  /// 将新 Cookie 与现有 Cookie 合并后保存
  Future<void> replaceCookie(
    String url,
    String newCookie, {
    CookieScopeRecorder? record,
  }) async {
    await initialize();
    final updates = previewCookieUpdate(url, newCookie);
    if (updates.isEmpty) return;
    if (record != null) await record(updates.map((cookie) => cookie.scope));
    _applyCookieUpdates(updates);
    await _persist();
  }

  /// 同步替换 Cookie（立即更新内存，持久化异步进行）
  ///
  /// 使用场景：
  /// - JS 引擎（JavaScriptCore）要求 sendMessage 同步返回，否则 JS 侧拿到 undefined
  /// - 书源脚本可能会在同一段 JS 中 `cookie.setCookie()` 后立即 `cookie.getKey()` 或发起请求
  ///
  /// 初始化后立即更新内存；返回的 Future 在持久化后完成。
  Future<void> replaceCookieSync(String url, String newCookie) {
    if (!_initialized) {
      return initialize().then((_) => replaceCookieSync(url, newCookie));
    }
    final updates = previewCookieUpdate(url, newCookie);
    if (updates.isEmpty) return Future<void>.value();
    _applyCookieUpdates(updates);
    return _persist();
  }

  /// Calculate a string update without publishing it to the shared jar.
  List<CookieData> previewCookieUpdate(
    String url,
    String newCookie, {
    Iterable<CookieData> pending = const [],
  }) {
    final uri = Uri.parse(url);
    final host = _extractDomain(uri.host);
    if (host.isEmpty) return [];

    final known = getCookiesForDomain(host);
    for (final cookie in pending) {
      if (host == cookie.domain ||
          (!cookie.hostOnly && host.endsWith('.${cookie.domain}'))) {
        known['${cookie.domain}\u0000${cookie.storageKey}'] = cookie;
      }
    }
    final updates = <CookieData>[];
    for (final entry in cookieToMap(limitCookieSize(newCookie)).entries) {
      final sameName = known.values.where((cookie) => cookie.name == entry.key);
      final matches = sameName.where((cookie) => cookie.matches(uri)).iterator;
      final existing = matches.moveNext() ? matches.current : null;
      if (matches.moveNext() || (existing == null && sameName.isNotEmpty)) {
        continue;
      }
      final updated = CookieData(
        name: entry.key,
        value: entry.value,
        domain: existing?.domain ?? host,
        path: existing?.path ?? '/',
        expires: existing?.expires,
        httpOnly: existing?.httpOnly ?? false,
        secure: existing?.secure ?? false,
        hostOnly: existing?.hostOnly ?? true,
        sessionOnly: existing?.sessionOnly ?? false,
      );
      updates.add(updated);
    }
    return updates;
  }

  /// 同步清理指定域名 Cookie（立即更新内存，持久化异步进行）
  void clearCookiesForDomainSync(String host) {
    if (!_initialized) {
      unawaited(initialize().then((_) => clearCookiesForDomain(host)));
      return;
    }

    final domain = _extractDomain(host);
    for (final store in [_cookieStore, _sessionCookies]) {
      store.removeWhere(
        (host, _) => host == domain || host.endsWith('.$domain'),
      );
    }
    _scopedHosts.add(domain);
    unawaited(_persist());
  }
}
