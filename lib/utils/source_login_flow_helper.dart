import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'dart:convert';
import 'package:legado_ios/models/source_credential_state.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as native;
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/cookie.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/utils/domain_utils.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';

/// 书源登录流程辅助工具
///
/// 统一处理：
/// - NeedsLoginException 的提示文案
/// - 跳转书源登录页
/// - Cookie 持久化（数据库 + 内存 CookieManager）
class SourceLoginFlowHelper {
  SourceLoginFlowHelper._();

  /// Share the same login UI/script pipeline with subscription sources.
  static BookSource rssLoginSource(RssSource source) => BookSource(
    bookSourceUrl: source.sourceUrl,
    bookSourceName: source.sourceName,
    loginUrl: source.loginUrl,
    loginUi: source.loginUi,
    loginCheckJs: source.loginCheckJs,
    header: source.header,
    jsLib: source.jsLib,
    enabledCookieJar: source.enabledCookieJar,
  );

  /// 响应用户主动发起的登录或网页验证。后台请求仅保留异常状态。
  ///
  /// 返回：
  /// - true: 已读取并保存 Cookie 或登录头
  /// - false: 用户取消、未读取到凭证或保存失败
  static Future<bool> handleNeedsLogin({
    required BuildContext context,
    required NeedsLoginException exception,
    BookSource? source,
    Future<void> Function(String cookies)? onCookieSaved,
  }) async {
    if (exception.isTokenExpired) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(exception.userFriendlyMessage)),
      );
      return false;
    }

    final loginUrl = _buildLoginUrl(exception: exception, source: source);
    final isVerification = exception.cookieKey == 'cf_clearance';
    final loginResult = await context.pushToSourceLogin(
      loginUrl: loginUrl,
      baseUrl: source?.bookSourceUrl ?? exception.bookSourceUrl,
      sourceUrl: exception.bookSourceUrl,
      source: source,
      forceWebView: isVerification,
    );
    if (loginResult == null ||
        !loginResult.hasCredentials ||
        !context.mounted) {
      return false;
    }

    final cookiesSaved = await persistLoginResult(
      loginResult,
      sourceUrl: source?.bookSourceUrl ?? exception.bookSourceUrl,
    );
    if (!cookiesSaved) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('登录信息保存失败，请重试')));
      }
      return false;
    }

    final sourceCookies = source == null
        ? loginResult.firstCookie
        : loginResult.cookieForUrl(source.bookSourceUrl);
    if (onCookieSaved != null &&
        sourceCookies != null &&
        loginResult.cookieDataByUrl.isEmpty) {
      await onCookieSaved(sourceCookies);
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('登录信息已保存，请通过实际访问确认'),
          backgroundColor: Colors.green,
        ),
      );
    }
    return true;
  }

  /// 手动登录书源（统一走 WebView，由用户在网页中完成登录）
  ///
  /// 返回：
  /// - true: 已读取并保存 Cookie 或登录头
  /// - false: 用户取消、未读取到凭证或保存失败
  static Future<bool> handleManualLogin({
    required BuildContext context,
    required BookSource source,
    Future<void> Function(String cookies)? onCookieSaved,
    bool showSuccessToast = true,
    String? loginUrlOverride,
  }) async {
    final loginUrl = loginUrlOverride?.trim().isNotEmpty == true
        ? loginUrlOverride!.trim()
        : _resolveManualLoginUrl(source);
    final loginResult = await context.pushToSourceLogin(
      loginUrl: loginUrl,
      baseUrl: source.bookSourceUrl,
      source: source,
    );

    if (loginResult == null ||
        !loginResult.hasCredentials ||
        !context.mounted) {
      return false;
    }

    final cookiesSaved = await persistLoginResult(
      loginResult,
      sourceUrl: source.bookSourceUrl,
    );
    if (!cookiesSaved) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('登录信息保存失败，请重试')));
      }
      return false;
    }

    final sourceCookies = loginResult.cookieForUrl(source.bookSourceUrl);

    if (onCookieSaved != null &&
        sourceCookies != null &&
        loginResult.cookieDataByUrl.isEmpty) {
      await onCookieSaved(sourceCookies);
    }

    if (showSuccessToast && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('登录信息已保存，请通过实际访问确认'),
          backgroundColor: Colors.green,
        ),
      );
    }
    return true;
  }

  /// 清理此书源访问过的 Cookie，包括登录请求使用的父域 Cookie。
  ///
  /// Every storage failure is retained; the URL registry stays for a retry.
  static Future<SourceCredentialClearResult> clearSourceCookies({
    required BookSource source,
  }) async {
    try {
      late SourceCredentialClearResult result;
      await JsBridge.runSourceCacheWriteBarrier(source.bookSourceUrl, () async {
        result = await _clearSourceCookies(source);
      });
      return result;
    } catch (_) {
      return const SourceCredentialClearResult(errors: ['读取或清理登录信息失败']);
    } finally {
      SourceCredentialStore.instance.credentialsChanged();
    }
  }

  static Future<SourceCredentialClearResult> _clearSourceCookies(
    BookSource source,
  ) async {
    final errors = <String>[];
    final cookieRepository = CookieRepository();
    final cookieManager = app_cookie.CookieManager();
    await cookieManager.initialize();

    final cache = CacheRepository();
    try {
      await cache.deleteCache('loginHeader_${source.bookSourceUrl}');
      JsBridge.clearLoginHeaderCache(source.bookSourceUrl);
      await cache.deleteCache('v_${source.bookSourceUrl}___loginInfo__');
      JsBridge.clearLoginInfoCache(source.bookSourceUrl);
      await cache.deleteCache('userInfo_${source.bookSourceUrl}');
    } catch (_) {
      errors.add('清理登录请求头或表单信息失败');
    }
    final savedUrls = await cache.getCacheValue(
      'loginCookieUrls_${source.bookSourceUrl}',
    );
    final mainDomains = <String>{};
    final cookieUrls = <String>{};
    var cookieScopes = <app_cookie.CookieScope>{};
    void collectMainDomain(String? rawUrl) {
      if (rawUrl == null || rawUrl.trim().isEmpty) return;
      final normalized =
          _normalizeUrl(rawUrl.trim(), source.bookSourceUrl) ??
          _extractBrowserUrl(rawUrl);
      final candidate = normalized ?? rawUrl.trim();
      final uri = Uri.tryParse(candidate);
      if (uri != null &&
          uri.host.isNotEmpty &&
          (uri.scheme == 'http' || uri.scheme == 'https')) {
        cookieUrls.add(uri.toString());
      }
      final domain = DomainUtils.extractDomain(candidate);
      if (domain == null || domain.isEmpty) return;
      mainDomains.add(DomainUtils.normalizeDomain(domain));
    }

    collectMainDomain(source.bookSourceUrl);
    collectMainDomain(source.loginUrl);
    if (savedUrls != null) {
      try {
        final index = jsonDecode(savedUrls) as List;
        cookieScopes = JsBridge.readLoginCookieScopes(index);
        for (final url in index.whereType<String>()) {
          collectMainDomain(url);
        }
      } catch (_) {
        errors.add('读取登录 Cookie 地址失败');
      }
    }

    final databaseHosts = <String>{
      ...cookieUrls.map((url) => Uri.parse(url).host),
      ...cookieScopes.map((scope) => scope.domain),
      ...cookieUrls.expand(
        (url) =>
            cookieManager.cookiesForUrl(url).map((cookie) => cookie.domain),
      ),
    };
    try {
      final nativeManager = native.CookieManager.instance();
      final deletedNativeCookies = <String>{};
      for (final scope in cookieScopes) {
        final uri = Uri(scheme: 'https', host: scope.domain, path: scope.path);
        final url = native.WebUri(uri.toString());
        for (final cookie in await nativeManager.getCookies(url: url)) {
          final domain = cookie.domain?.replaceFirst(RegExp(r'^\.'), '');
          if (cookie.name != scope.name ||
              (cookie.path ?? '/') != scope.path ||
              (domain ?? uri.host) != scope.domain) {
            continue;
          }
          if (!deletedNativeCookies.add(
            '${scope.domain}|${scope.path}|${scope.name}',
          )) {
            continue;
          }
          final deleted = await nativeManager.deleteCookie(
            url: url,
            name: scope.name,
            domain: cookie.domain,
            path: scope.path,
          );
          if (!deleted) errors.add('清理网页登录 Cookie 失败');
        }
      }
      for (final url in cookieUrls) {
        final cookies = await nativeManager.getCookies(url: native.WebUri(url));
        for (final cookie in cookies) {
          final domain = cookie.domain?.replaceFirst(RegExp(r'^\.'), '');
          if (domain != null && domain.isNotEmpty) {
            databaseHosts.add(domain);
          }
          final key =
              '${domain ?? Uri.parse(url).host}|${cookie.path ?? '/'}|${cookie.name}';
          if (!deletedNativeCookies.add(key)) continue;
          final deleted = await nativeManager.deleteCookie(
            url: native.WebUri(url),
            name: cookie.name,
            domain: cookie.domain,
            path: cookie.path ?? '/',
          );
          if (!deleted) errors.add('清理网页登录 Cookie 失败');
        }
      }
    } catch (error) {
      errors.add('清理网页登录 Cookie 失败');
      AppLogger.instance.warning('[SourceLoginFlow] 清除原生 Cookie 失败: $error');
    }

    try {
      databaseHosts.addAll(
        await cookieManager.clearCookiesForUrls(
          cookieUrls,
          scopes: cookieScopes,
        ),
      );
    } catch (e) {
      errors.add('清理运行时 Cookie 失败');
      AppLogger.instance.debug('[SourceLoginFlow] 删除内存 Cookie 失败: $e');
    }
    try {
      await cookieRepository.deleteCookiesForHosts(databaseHosts);
    } catch (e) {
      errors.add('清理已保存 Cookie 失败');
      AppLogger.instance.debug('[SourceLoginFlow] 删除数据库 Cookie 失败: $e');
    }

    if (errors.isEmpty) {
      try {
        await cache.deleteCache('loginCookieUrls_${source.bookSourceUrl}');
      } catch (_) {
        errors.add('清理登录信息索引失败');
      }
    }
    return SourceCredentialClearResult(
      clearedDomains: errors.isEmpty ? mainDomains.length : 0,
      errors: errors.toSet().toList(),
    );
  }

  /// 构建登录 URL（优先异常携带地址，其次书源配置）
  static String _buildLoginUrl({
    required NeedsLoginException exception,
    BookSource? source,
  }) {
    final exceptionLogin = exception.loginUrl?.trim();
    if (exceptionLogin != null && exceptionLogin.isNotEmpty) {
      // 保留原始值，交由 SourceLoginPage.resolveLoginUrl 解析（支持 @js/startBrowser）
      return exceptionLogin;
    }

    final sourceLogin = source?.loginUrl?.trim();
    if (sourceLogin != null && sourceLogin.isNotEmpty) {
      // 保留原始值，交由 SourceLoginPage.resolveLoginUrl 解析（支持 @js/startBrowser）
      return sourceLogin;
    }

    final domain =
        exception.domain ??
        DomainUtils.extractDomain(
          source?.bookSourceUrl ?? exception.bookSourceUrl,
        );
    if (domain != null && domain.isNotEmpty) {
      return 'https://$domain';
    }
    return source?.bookSourceUrl ?? exception.bookSourceUrl;
  }

  /// 手动登录时优先使用书源登录地址，未配置则回退书源地址
  static String _resolveManualLoginUrl(BookSource source) {
    final loginUrl = source.loginUrl?.trim();
    if (loginUrl != null && loginUrl.isNotEmpty) {
      return loginUrl;
    }

    final normalized = _normalizeUrl(
      source.bookSourceUrl,
      source.bookSourceUrl,
    );
    return normalized ?? source.bookSourceUrl;
  }

  /// URL 归一化：
  /// - 绝对 URL 直接返回
  /// - `//host/path` 补 `https:`
  /// - 相对路径使用 baseUrl 解析
  /// - `example.com/login` 这类无 scheme 地址自动补全 `https://`
  /// - 其他无法解析时返回 null
  static String? _normalizeUrl(String raw, String? baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // 脚本片段（@js/<js>）不作为可直接打开的 URL
    if (trimmed.startsWith('@js:') || trimmed.startsWith('<js>')) {
      return null;
    }

    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }

    final absolute = Uri.tryParse(trimmed);
    if (absolute != null && absolute.hasScheme && absolute.host.isNotEmpty) {
      return trimmed;
    }

    // 常见场景：无 scheme 的完整 host（例如 example.com/login）
    final looksLikeHost = RegExp(
      r'^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}(?::\d+)?(?:/.*)?$',
    ).hasMatch(trimmed);
    if (looksLikeHost) {
      return 'https://$trimmed';
    }

    final base = Uri.tryParse(baseUrl ?? '');
    if (base != null && base.hasScheme && base.host.isNotEmpty) {
      try {
        return base.resolve(trimmed).toString();
      } on FormatException {
        return null;
      }
    }

    return null;
  }

  /// 持久化 Cookie 到数据库与运行时 CookieManager。
  ///
  /// 只保存到采集地址，不将认证信息复制到其他域名。
  /// enabledCookieJar 只控制自动保存响应 Cookie，不影响主动登录。
  static Future<void> persistCookies({
    required String cookies,
    BookSource? source,
    NeedsLoginException? exception,
    Iterable<String> additionalUrls = const [],
  }) async {
    if (cookies.trim().isEmpty) {
      return;
    }

    final cookieRepository = CookieRepository();
    final cookieManager = app_cookie.CookieManager();
    await cookieManager.initialize();

    final captureUrl =
        additionalUrls.firstOrNull ??
        exception?.loginUrl ??
        source?.bookSourceUrl;
    final normalized = captureUrl == null
        ? null
        : _normalizeUrl(captureUrl, source?.bookSourceUrl);
    final urls = <String>[?normalized];
    if (urls.isEmpty) {
      AppLogger.instance.debug('[SourceLoginFlow] 无法推断域名，跳过 Cookie 持久化');
      return;
    }

    for (final url in urls) {
      try {
        await cookieRepository.saveCookie(Cookie(url: url, cookie: cookies));
        await cookieManager.replaceCookie(url, cookies);
      } catch (e) {
        final domain = DomainUtils.extractDomain(url) ?? '<unknown>';
        AppLogger.instance.debug('[SourceLoginFlow] 保存 Cookie 失败($domain): $e');
        rethrow;
      }
    }
  }

  /// 解析登录完成后需要覆盖的 Cookie URL，供持久化和测试复用。
  static List<String> resolveCookieUrls({
    BookSource? source,
    NeedsLoginException? exception,
    Iterable<String> additionalUrls = const [],
  }) {
    final mainDomains = <String>{};

    void collectDomain(String? raw, {String? baseUrl}) {
      if (raw == null || raw.trim().isEmpty) return;
      final normalized = _normalizeUrl(raw, baseUrl) ?? _extractBrowserUrl(raw);
      final domain = DomainUtils.extractDomain(normalized ?? '');
      if (domain == null || domain.isEmpty) return;
      mainDomains.add(DomainUtils.normalizeDomain(domain));
    }

    final explicitDomain = exception?.domain?.trim();
    if (explicitDomain != null && explicitDomain.isNotEmpty) {
      mainDomains.add(DomainUtils.normalizeDomain(explicitDomain));
    }

    collectDomain(source?.bookSourceUrl, baseUrl: source?.bookSourceUrl);
    collectDomain(source?.loginUrl, baseUrl: source?.bookSourceUrl);
    collectDomain(exception?.bookSourceUrl, baseUrl: source?.bookSourceUrl);
    collectDomain(exception?.loginUrl, baseUrl: source?.bookSourceUrl);
    for (final url in additionalUrls) {
      collectDomain(url, baseUrl: source?.bookSourceUrl);
    }

    final urls = <String>{};
    for (final mainDomain in mainDomains) {
      for (final domain in DomainUtils.inferCookieDomains(mainDomain)) {
        urls.add('https://$domain/');
      }
    }
    return urls.toList(growable: false);
  }

  /// Save native cookie attributes without flattening them through legacy storage.
  static Future<bool> persistLoginResult(
    SourceLoginResult result, {
    String? sourceUrl,
  }) async {
    if (!result.hasCredentials) return false;
    final sourceKey = sourceUrl ?? result.attempt?.sourceUrl;
    if (result.attempt case final attempt?
        when attempt.sourceUrl != sourceKey) {
      return false;
    }
    try {
      if (sourceKey == null) return await _persistLoginResult(result, null);
      final attempt = result.attempt;
      if (attempt == null) return false;
      final saved = await JsBridge.enqueueLoginWrite(
        attempt,
        () => _persistLoginResult(result, sourceKey),
      );
      return saved && JsBridge.acceptsLoginAttempt(attempt);
    } catch (error) {
      AppLogger.instance.warning('[SourceLoginFlow] 保存登录信息失败: $error');
      return false;
    } finally {
      SourceCredentialStore.instance.credentialsChanged();
    }
  }

  static Future<bool> _persistLoginResult(
    SourceLoginResult result,
    String? sourceUrl,
  ) async {
    if (sourceUrl != null && result.hasLoginHeader) {
      final header = await CacheRepository().getLoginHeader(sourceUrl);
      final hasCookies = SourceLoginResult(
        cookiesByUrl: result.cookiesByUrl,
        cookieDataByUrl: result.cookieDataByUrl,
      ).hasCredentials;
      if (!hasCookies &&
          SourceAuthHeaderResolver.parseHeaderString(header).isEmpty) {
        return false;
      }
    }
    // A present URL is authoritative; an empty snapshot clears its old cookies.
    final cookieDataEntries = result.cookieDataByUrl.entries.toList(
      growable: false,
    );
    final cookieDataUrls = cookieDataEntries.map((entry) => entry.key).toSet();
    final legacy = Map<String, String>.from(result.cookiesByUrl)
      ..removeWhere((url, _) => cookieDataUrls.contains(url));
    final cache = CacheRepository();
    final cookieUrls = <String>{
      ...result.cookiesByUrl.entries
          .where((entry) => entry.value.trim().isNotEmpty)
          .map((entry) => entry.key),
      ...cookieDataUrls,
    };
    if (sourceUrl != null) {
      await JsBridge.registerLoginCookieUrls(cache, sourceUrl, cookieUrls);
    }
    final manager = app_cookie.CookieManager();
    for (final entry in cookieDataEntries) {
      await manager.saveWebViewCookies(
        entry.key,
        entry.value,
        record: sourceUrl == null
            ? null
            : (scopes) => JsBridge.registerLoginCookieUrls(
                cache,
                sourceUrl,
                [],
                scopes: scopes,
              ),
      );
    }
    if (sourceUrl == null) return persistCookiesByUrl(legacy);
    for (final entry in legacy.entries) {
      if (entry.value.trim().isEmpty) continue;
      final url = _normalizeUrl(entry.key, entry.key) ?? entry.key;
      await manager.replaceCookie(
        url,
        entry.value,
        record: (scopes) => JsBridge.registerLoginCookieUrls(cache, sourceUrl, [
          url,
        ], scopes: scopes),
      );
    }
    return true;
  }

  /// Save each cookie set only under the URL from which it was collected.
  static Future<bool> persistCookiesByUrl(
    Map<String, String> cookiesByUrl,
  ) async {
    final entries = cookiesByUrl.entries
        .where((entry) => entry.value.trim().isNotEmpty)
        .toList(growable: false);
    if (entries.isEmpty) return true;

    final cookieRepository = CookieRepository();
    final cookieManager = app_cookie.CookieManager();
    try {
      await cookieManager.initialize();
    } catch (error) {
      AppLogger.instance.debug('[SourceLoginFlow] 初始化 Cookie 管理器失败: $error');
      return false;
    }

    var allSaved = true;
    for (final entry in entries) {
      final url = _normalizeUrl(entry.key, entry.key) ?? entry.key;
      try {
        await cookieRepository.saveCookie(
          Cookie(url: url, cookie: entry.value),
        );
        await cookieManager.replaceCookie(url, entry.value);
      } catch (error) {
        allSaved = false;
        final domain = DomainUtils.extractDomain(url) ?? '<unknown>';
        AppLogger.instance.debug(
          '[SourceLoginFlow] 保存 Cookie 失败($domain): $error',
        );
      }
    }
    return allSaved;
  }

  static String? _extractBrowserUrl(String script) {
    final match = RegExp(
      r'''startBrowser(?:Await)?\s*\(\s*["'](https?://[^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(script);
    return match?.group(1);
  }
}
