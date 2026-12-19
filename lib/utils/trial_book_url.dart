/// Storage identity for an unshelved edition. Reader repositories and caches
/// use this key, while source rules receive the original book URL.
abstract final class TrialBookUrl {
  static const _scheme = 'legado-trial';

  static String scoped(String bookUrl, String origin) => Uri(
    scheme: _scheme,
    queryParameters: {'book': bookUrl, 'origin': origin},
  ).toString();

  static String sourceUrl(String bookUrl) {
    if (!bookUrl.startsWith('$_scheme:')) return bookUrl;
    return Uri.parse(bookUrl).queryParameters['book']!;
  }
}
