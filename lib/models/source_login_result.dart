import 'package:legado_ios/apis/network/cookie_manager.dart';

/// Identifies the source and credential generation at login start.
typedef SourceLoginAttempt = ({String sourceUrl, int generation});

/// Credentials collected by the source login page, kept separate by URL.
///
/// Cookies are not interchangeable across unrelated hosts. The login header
/// is stored by the source script bridge and is only reported here so callers
/// can distinguish a successful header-based login from an empty result.
class SourceLoginResult {
  final Map<String, String> cookiesByUrl;
  final bool hasLoginHeader;
  final Map<String, List<CookieData>> cookieDataByUrl;
  final SourceLoginAttempt? attempt;

  const SourceLoginResult({
    this.cookiesByUrl = const <String, String>{},
    this.hasLoginHeader = false,
    this.cookieDataByUrl = const {},
    this.attempt,
  });

  bool get hasCredentials =>
      hasLoginHeader ||
      cookieDataByUrl.values.any(
        (cookies) => cookies.any((c) => !c.isExpired),
      ) ||
      cookiesByUrl.values.any((value) => value.trim().isNotEmpty);

  String? get firstCookie {
    for (final cookie in cookiesByUrl.values) {
      if (cookie.trim().isNotEmpty) return cookie;
    }
    return null;
  }

  /// Finds the cookie string captured for [url], preferring the exact URL and
  /// then the same host. It never falls back to an unrelated login host.
  String? cookieForUrl(String url) {
    if (cookieDataByUrl.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri == null) return null;
      final matched = <String, CookieData>{};
      for (final cookies in cookieDataByUrl.values) {
        for (final cookie in cookies) {
          if (cookie.matches(uri)) {
            matched['${cookie.domain}\u0000${cookie.storageKey}'] = cookie;
          }
        }
      }
      if (matched.isEmpty) return null;
      final cookies = matched.values.toList()
        ..sort((a, b) => b.path.length.compareTo(a.path.length));
      return cookies.map((c) => c.toCookieString()).join('; ');
    }
    final exact = cookiesByUrl[url];
    if (exact != null && exact.trim().isNotEmpty) return exact;

    final targetHost = Uri.tryParse(url)?.host.toLowerCase();
    if (targetHost == null || targetHost.isEmpty) return null;
    for (final entry in cookiesByUrl.entries) {
      final capturedHost = Uri.tryParse(entry.key)?.host.toLowerCase();
      final capturedUri = Uri.tryParse(entry.key);
      final targetUri = Uri.tryParse(url);
      if (capturedHost == targetHost &&
          capturedUri?.path == targetUri?.path &&
          entry.value.trim().isNotEmpty) {
        return entry.value;
      }
    }
    return null;
  }
}
