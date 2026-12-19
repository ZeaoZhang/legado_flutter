import 'dart:convert';
import 'dart:math';

/// A scan authorizes a browser only for the lifetime of this server instance.
/// The invitation is not a cookie, and neither value goes into preferences.
class WebAccessSession {
  static String _nonce() {
    final random = Random.secure();
    return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
  }

  final invitation = _nonce();
  final _cookie = 'reader=${_nonce()}';

  String? pair(String? code) => code == invitation ? _cookie : null;

  bool acceptsCookie(String? header) =>
      header?.split(';').any((value) => value.trim() == _cookie) ?? false;
}
