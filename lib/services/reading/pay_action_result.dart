enum PayActionResultKind { none, openUrl, refreshChapterList }

class PayActionResult {
  const PayActionResult._(this.kind, {this.url});

  const PayActionResult.none() : this._(PayActionResultKind.none);
  const PayActionResult.openUrl(String value)
    : this._(PayActionResultKind.openUrl, url: value);
  const PayActionResult.refreshChapterList()
    : this._(PayActionResultKind.refreshChapterList);

  final PayActionResultKind kind;
  final String? url;

  factory PayActionResult.fromRuleValue(dynamic value, {String? baseUrl}) {
    if (value is String) {
      final candidate = value.trim();
      final uri = Uri.tryParse(candidate);
      final scheme = uri?.scheme.toLowerCase();
      if (uri != null &&
          uri.host.isNotEmpty &&
          (scheme == 'http' || scheme == 'https')) {
        return PayActionResult.openUrl(candidate);
      }

      final base = Uri.tryParse(baseUrl ?? '');
      final baseScheme = base?.scheme.toLowerCase();
      if (uri != null &&
          !uri.hasScheme &&
          _isUrlLikeRelativeReference(candidate) &&
          base != null &&
          base.host.isNotEmpty &&
          (baseScheme == 'http' || baseScheme == 'https')) {
        final resolved = base.resolveUri(uri);
        return PayActionResult.openUrl(resolved.toString());
      }
    }

    return _isTruthy(value)
        ? const PayActionResult.refreshChapterList()
        : const PayActionResult.none();
  }

  static bool _isUrlLikeRelativeReference(String value) {
    return value.startsWith('/') ||
        value.startsWith('./') ||
        value.startsWith('../') ||
        value.startsWith('?') ||
        value.startsWith('#') ||
        (!value.contains(RegExp(r'\s')) &&
            (value.contains('/') || value.contains('?')));
  }

  static bool _isTruthy(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value is num) return value != 0 && !value.isNaN;
    if (value is String) return value.isNotEmpty;
    return true;
  }
}
