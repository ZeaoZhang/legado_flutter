import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/utils/url_option_parser.dart';

class RssMediaRequestContext {
  const RssMediaRequestContext({required this.url, this.headers});

  final String url;
  final Map<String, String>? headers;
}

Future<RssMediaRequestContext> resolveRssMediaRequestContext({
  required String rawUrl,
  RssSource? source,
  String? fallbackReferer,
}) async {
  final trimmedUrl = rawUrl.trim();
  if (trimmedUrl.isEmpty) {
    return const RssMediaRequestContext(url: '');
  }

  final parsedUrl = UrlOptionParser.parseUrlWithHeaders(trimmedUrl);
  final url = parsedUrl.url.trim();
  final headers = <String, String>{};

  if (source != null) {
    headers.addAll(SourceAuthHeaderResolver.parseHeaderString(source.header));
  }
  final inlineHeaders = parsedUrl.headers;
  if (inlineHeaders != null && inlineHeaders.isNotEmpty) {
    headers.addAll(inlineHeaders);
  }

  final referer = fallbackReferer?.trim();
  if (referer != null &&
      referer.isNotEmpty &&
      !_containsHeader(headers, 'referer')) {
    headers['Referer'] = referer;
  }

  if (source?.enabledCookieJar == true && !_containsHeader(headers, 'cookie')) {
    try {
      final cookieManager = CookieManager();
      await cookieManager.initialize();
      final cookie = cookieManager.getCookieHeader(url)?.trim();
      if (cookie != null && cookie.isNotEmpty) {
        headers['Cookie'] = cookie;
      }
    } catch (_) {
      // Widget image rendering should continue with the headers resolved so far.
    }
  }

  return RssMediaRequestContext(
    url: url,
    headers: headers.isEmpty ? null : Map.unmodifiable(headers),
  );
}

bool _containsHeader(Map<String, String> headers, String lowerCaseName) {
  return headers.keys.any((key) => key.toLowerCase() == lowerCaseName);
}
