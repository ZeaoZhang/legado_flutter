/// Only explicitly marked builds use the store distribution channel.
const bool isStoreRelease = bool.fromEnvironment('LEGADO_STORE_RELEASE');

const storeReleaseMaterials = StoreReleaseMaterials(
  publisher: String.fromEnvironment('LEGADO_STORE_PUBLISHER'),
  storeUrl: String.fromEnvironment('LEGADO_STORE_URL'),
  supportUrl: String.fromEnvironment('LEGADO_SUPPORT_URL'),
  privacyPolicyUrl: String.fromEnvironment('LEGADO_PRIVACY_POLICY_URL'),
);

List<String> validateStoreIdentifiers(String bundle, String product) {
  final bundlePattern = RegExp(r'^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$');
  final productPattern = RegExp(r'^[A-Za-z0-9_.-]{1,100}$');
  return [
    if (!bundlePattern.hasMatch(bundle) ||
        bundle.toLowerCase().startsWith('com.example.'))
      'LEGADO_BUNDLE_ID',
    if (!productPattern.hasMatch(product)) 'LEGADO_PRO_PRODUCT_ID',
  ];
}

class StoreReleaseMaterials {
  const StoreReleaseMaterials({
    this.publisher = '',
    this.storeUrl = '',
    this.supportUrl = '',
    this.privacyPolicyUrl = '',
  });

  final String publisher;
  final String storeUrl;
  final String supportUrl;
  final String privacyPolicyUrl;

  Uri? get storeUri {
    final uri = _httpsPage(storeUrl);
    if (uri == null || uri.host != 'apps.apple.com') return null;
    // App Store product pages may have a country code and a display slug.
    if (!RegExp(
      r'^/(?:[a-z]{2}/)?app/(?:[^/]+/)?id[0-9]+/?$',
    ).hasMatch(uri.path)) {
      return null;
    }
    return uri;
  }

  Uri? get supportUri => _httpsPage(supportUrl);
  Uri? get privacyPolicyUri => _httpsPage(privacyPolicyUrl);

  /// Define names for missing or unusable material. Ownership and policy
  /// contents still need to be reviewed by the publisher before submission.
  List<String> validate() => [
    if (publisher.trim().isEmpty) 'LEGADO_STORE_PUBLISHER',
    if (storeUri == null) 'LEGADO_STORE_URL',
    if (supportUri == null) 'LEGADO_SUPPORT_URL',
    if (privacyPolicyUri == null) 'LEGADO_PRIVACY_POLICY_URL',
  ];

  static Uri? _httpsPage(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.port != 443) {
      return null;
    }
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    final path = uri.pathSegments.map((part) => part.toLowerCase());
    if (host == 'gedoor.github.io' ||
        (host == 'github.com' && path.firstOrNull == 'gedoor') ||
        (host == 't.me' && path.firstOrNull == 'yuedu') ||
        path.any((part) => part.endsWith('.ipa') || part.endsWith('.apk'))) {
      return null;
    }
    return uri;
  }
}
