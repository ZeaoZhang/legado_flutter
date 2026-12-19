import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart' as native;
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/http_client.dart' as http;
import 'package:legado_ios/services/login/login_service.dart';
import 'package:legado_ios/models/login/login_ui.dart';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/source_credential_state.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';
import 'package:sqflite/sqflite.dart';

class _NativePlatform extends native.InAppWebViewPlatform {
  @override
  native.PlatformCookieManager createPlatformCookieManager(
    native.PlatformCookieManagerCreationParams params,
  ) => _NativeJar(params);
}

class _NativeJar extends native.PlatformCookieManager {
  _NativeJar(super.params) : super.implementation();

  @override
  Future<List<native.Cookie>> getCookies({
    required native.WebUri url,
    native.PlatformInAppWebViewController? iosBelow11WebViewController,
    native.PlatformInAppWebViewController? webViewController,
  }) async => [];
}

class _Storage extends InMemorySharedPreferencesStore {
  bool reject = false;
  _Storage() : super.empty();

  @override
  Future<bool> setValue(String type, String key, Object value) =>
      reject ? Future.value(false) : super.setValue(type, key, value);
}

class _LoginAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async => ResponseBody.fromString(
    'ok',
    200,
    headers: {
      'set-cookie': ['sid=test; Path=/; Max-Age=3600'],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  final storage = _Storage();
  setUpAll(() {
    final platform = native.InAppWebViewPlatform.instance;
    final preferences = SharedPreferencesStorePlatform.instance;
    native.InAppWebViewPlatform.instance = _NativePlatform();
    SharedPreferencesStorePlatform.instance = storage;
    addTearDown(() {
      if (platform != null) native.InAppWebViewPlatform.instance = platform;
      SharedPreferencesStorePlatform.instance = preferences;
    });
  });
  test('退出清除排队登录头、会话、子域和实际登录域，保留其他网站', () async {
    final database = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE caches (key TEXT PRIMARY KEY, value TEXT NOT NULL, create_time INTEGER NOT NULL DEFAULT 0, deadline INTEGER NOT NULL DEFAULT 0)',
        );
        await db.execute(
          "CREATE TABLE cookies (url TEXT PRIMARY KEY, cookie TEXT NOT NULL DEFAULT '', updated_at INTEGER NOT NULL DEFAULT 0)",
        );
      },
    );
    final dbService = DatabaseService.instance;
    await dbService.setTestDatabase(database);
    final manager = CookieManager();
    await manager.initialize();
    await manager.clearAll();
    const sourceUrl = 'https://logout.test/';
    final cache = CacheRepository();
    final bridge = JsBridge(cacheRepository: cache);
    final attempt = JsBridge.beginLoginAttempt(sourceUrl);
    final engine = JsEngine.create(cacheRepository: cache);
    try {
      await manager.replaceCookie(sourceUrl, 'sid=saved');
      manager.saveSessionCookie('https://api.logout.test/', {'session': 'old'});
      await manager.replaceCookie('https://passport.auth.test/', 'sid=auth');
      await manager.replaceCookie('https://unrelated.test/', 'sid=keep');
      await cache.putCacheValue(
        'loginCookieUrls_$sourceUrl',
        jsonEncode([
          'https://api.logout.test/',
          'https://passport.auth.test/login',
        ]),
      );
      const loginUrl =
          'https://user:pass@passport.auth.test/login?field=sample#fragment';
      const scopedUrl = 'https://passport.auth.test/member/';
      await JsBridge.withLoginAttempt(
        attempt,
        () => manager.saveCookiesFromHeaders({
          'set-cookie': ['member=test; Path=/member; Max-Age=3600'],
        }, loginUrl),
      );
      await manager.saveCookiesFromHeaders({
        'set-cookie': ['keep=test; Path=/member; Max-Age=3600'],
      }, loginUrl);
      expect(manager.getCookie(scopedUrl), contains('member=test'));
      final index = await cache.getCacheValue('loginCookieUrls_$sourceUrl');
      expect(index, isNot(contains('field=sample')));
      expect(index, isNot(contains('user:pass')));
      expect(index, isNot(contains('#fragment')));
      expect(
        await SourceCredentialStore.instance.read(
          BookSource(bookSourceUrl: sourceUrl, bookSourceName: '测试源'),
        ),
        SourceCredentialState.saved,
      );

      final login = LoginService(
        httpClient: http.HttpClient(
          dio: Dio()..httpClientAdapter = _LoginAdapter(),
        ),
      );
      storage.reject = true;
      try {
        final loginResult = await login.executeFormLogin(
          BookSource(bookSourceUrl: sourceUrl, bookSourceName: '测试源'),
          const LoginUi(submitUrl: '/login', submitMethod: 'GET'),
          {'field': 'sample'},
        );
        expect(loginResult.success, isFalse);
        final failed = await SourceLoginFlowHelper.clearSourceCookies(
          source: BookSource(bookSourceUrl: sourceUrl, bookSourceName: '退出源'),
        );
        expect(failed.success, isFalse);
      } finally {
        storage.reject = false;
      }
      await cache.setSourceVariable(
        sourceUrl,
        '__loginInfo__',
        '{"用户名":"reader"}',
      );
      bridge.handleCallSync('source_put', [sourceUrl, 'locale', 'zh']);
      bridge.handleCallSync('source_putLoginHeader', [
        sourceUrl,
        '{"Authorization":"Bearer old"}',
      ]);
      final clear = await SourceLoginFlowHelper.clearSourceCookies(
        source: BookSource(bookSourceUrl: sourceUrl, bookSourceName: '退出源'),
      );
      expect(clear.errors, isEmpty);
      expect(clear.success, isTrue);
      expect(manager.getCookie(scopedUrl), 'keep=test');
      for (final stale in [attempt, null]) {
        expect(
          await SourceLoginFlowHelper.persistLoginResult(
            SourceLoginResult(
              attempt: stale,
              cookiesByUrl: {sourceUrl: 'sid=old'},
            ),
            sourceUrl: sourceUrl,
          ),
          isFalse,
        );
      }
      expect(await cache.getLoginHeader(sourceUrl), isNull);
      expect(bridge.handleCallSync('source_getLoginHeader', [sourceUrl]), '');
      expect(
        await SourceAuthHeaderResolver.resolveSourceHeaders(
          sourceUrl: sourceUrl,
        ),
        isEmpty,
      );
      expect(manager.getCookie(sourceUrl), isNull);
      expect(manager.getCookie('https://api.logout.test/'), isNull);
      expect(manager.getCookie('https://passport.auth.test/'), isNull);
      expect(manager.getCookie('https://unrelated.test/'), 'sid=keep');
      expect(await cache.getSourceVariable(sourceUrl, '__loginInfo__'), isNull);
      expect(await cache.getSourceVariable(sourceUrl, 'locale'), 'zh');
      await CookieManager.resetInstance();
      final reloaded = CookieManager();
      await reloaded.initialize();
      expect(reloaded.getCookie(sourceUrl), isNull);
      expect(reloaded.getCookie('https://passport.auth.test/'), isNull);
      expect(reloaded.getCookie(scopedUrl), 'keep=test');
      expect(
        await engine.evaluateWithContext(
          "source.get('locale')",
          context: {
            'source': {'bookSourceUrl': sourceUrl},
          },
        ),
        'zh',
      );
      final newAttempt = JsBridge.beginLoginAttempt(sourceUrl);
      expect(newAttempt, isNot(attempt));
      expect(
        await SourceLoginFlowHelper.persistLoginResult(
          SourceLoginResult(
            attempt: newAttempt,
            cookiesByUrl: {sourceUrl: 'sid=new'},
          ),
        ),
        isTrue,
      );
      expect(reloaded.getCookie(sourceUrl), 'sid=new');
    } finally {
      engine.dispose();
      await CookieManager().clearAll();
      await database.close();
      dbService.clearTestDatabase();
    }
  });
}
