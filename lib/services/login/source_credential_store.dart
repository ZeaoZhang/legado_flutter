import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/source_credential_state.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';

/// Broadcasts persisted changes so visible login controls reread local state.
class SourceCredentialStore extends ChangeNotifier {
  SourceCredentialStore._();
  static final instance = SourceCredentialStore._();

  static bool canLogin(BookSource source) =>
      source.loginUrl?.trim().isNotEmpty == true;

  void credentialsChanged() => notifyListeners();

  Future<SourceCredentialState> read(BookSource source) async {
    try {
      final cache = CacheRepository();
      final header = await cache.getLoginHeader(source.bookSourceUrl);
      if (SourceAuthHeaderResolver.parseHeaderString(header).isNotEmpty) {
        return SourceCredentialState.saved;
      }
      final urls = <String>{source.bookSourceUrl};
      final login = source.loginUrl?.trim() ?? '';
      final uri = Uri.tryParse(login);
      if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
        urls.add(login);
      } else if (login.startsWith('/') && !login.startsWith('//')) {
        urls.add(Uri.parse(source.bookSourceUrl).resolve(login).toString());
      }
      final registry = await cache.getCacheValue(
        'loginCookieUrls_${source.bookSourceUrl}',
      );
      if (registry != null) {
        final index = jsonDecode(registry) as List;
        final manager = CookieManager();
        await manager.initialize();
        if (JsBridge.readLoginCookieScopes(
          index,
        ).any(manager.containsCookieScope)) {
          return SourceCredentialState.saved;
        }
        urls.addAll(index.whereType<String>());
      }
      final repository = CookieRepository();
      for (final url in urls) {
        final cookie = await repository.getCookieByUrl(
          url,
          rethrowErrors: true,
        );
        if (cookie?.hasCookie == true) return SourceCredentialState.saved;
      }
      return SourceCredentialState.none;
    } catch (_) {
      return SourceCredentialState.readFailed;
    }
  }
}
