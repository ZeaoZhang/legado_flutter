/// Core parsing helpers for legado deep links.
class DeepLinkHandlerCore {
  static const String scheme = 'legado';

  /// Parse a legado URL and extract its components.
  static Map<String, String> parseUrl(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != scheme) {
      return <String, String>{};
    }

    final bool hasHost = uri.host.isNotEmpty;
    final List<String> segments = uri.pathSegments;
    final String action = hasHost
        ? uri.host
        : (segments.isNotEmpty ? segments.first : '');
    final String type = hasHost
        ? (segments.isNotEmpty ? segments.first : '')
        : (segments.length > 1 ? segments[1] : '');

    final Map<String, String> result = <String, String>{
      'scheme': uri.scheme,
      'action': action,
      'type': type,
    };
    result.addAll(uri.queryParameters);
    return result;
  }

  /// Build a legado import URL from a type and source.
  static String generateImportUrl({
    required String type,
    required String sourceUrl,
  }) {
    return 'legado://import/$type?src=${Uri.encodeComponent(sourceUrl)}';
  }

  /// Check whether the provided URL uses the legado scheme.
  static bool isLegadoUrl(String url) {
    final Uri? uri = Uri.tryParse(url);
    return uri != null && uri.scheme == scheme;
  }
}
