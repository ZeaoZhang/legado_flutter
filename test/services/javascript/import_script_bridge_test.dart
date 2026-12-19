@Tags(['js'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/network_response.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/network_service_interface.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqflite/sqflite.dart';

class _FakeNetworkService implements INetworkService {
  final Map<String, String> scripts;
  final List<String> requestedUrls = <String>[];
  CancelToken? lastCancelToken;

  _FakeNetworkService(this.scripts);

  @override
  Future<NetworkResponse> request(
    String url, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
    String? encoding,
    CancelToken? cancelToken,
  }) async {
    requestedUrls.add(url);
    lastCancelToken = cancelToken;
    return NetworkResponse.mock(
      data: scripts[url] ?? '',
      statusCode: scripts.containsKey(url) ? 200 : 404,
    );
  }

  @override
  Future<NetworkResponse> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'GET',
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  @override
  Future<NetworkResponse> post(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'POST',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  @override
  Future<NetworkResponse> put(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'PUT',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  @override
  Future<NetworkResponse> delete(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'DELETE',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }
}

class _RejectingPreferences extends InMemorySharedPreferencesStore {
  _RejectingPreferences() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

class _RejectingCookieIndex extends CacheRepository {
  @override
  Future<void> putCacheValue(String key, String value, {Duration? ttl}) async {
    throw StateError('无法写入测试索引');
  }
}

class _DelayedCacheRepository extends CacheRepository {
  _DelayedCacheRepository(DatabaseService databaseService)
    : super(databaseService: databaseService);

  final Map<String, String> loginHeaders = {};
  final Map<String, String> sourceVariables = {};
  final firstWriteStarted = Completer<void>();
  final releaseFirstWrite = Completer<void>();
  int _writeCount = 0;

  Future<void> _waitForFirstWriteRelease() async {
    if (_writeCount++ != 0) return;
    firstWriteStarted.complete();
    await releaseFirstWrite.future;
  }

  @override
  Future<String?> getLoginHeader(String sourceUrl) async =>
      loginHeaders[sourceUrl];

  @override
  Future<void> setLoginHeader(
    String sourceUrl,
    String header, {
    Duration? ttl,
  }) async {
    await _waitForFirstWriteRelease();
    loginHeaders[sourceUrl] = header;
  }

  @override
  Future<String?> getSourceVariable(
    String sourceUrl,
    String variableName,
  ) async => sourceVariables['$sourceUrl\n$variableName'];

  @override
  Future<void> setSourceVariable(
    String sourceUrl,
    String variableName,
    String value, {
    Duration? ttl,
  }) async {
    await _waitForFirstWriteRelease();
    sourceVariables['$sourceUrl\n$variableName'] = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('java.importScript', () {
    late JsEngine engine;
    late _FakeNetworkService networkService;
    late Database testDb;
    final dbService = DatabaseService.instance;

    setUp(() async {
      testDb = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE caches (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL,
              create_time INTEGER NOT NULL DEFAULT 0,
              deadline INTEGER NOT NULL DEFAULT 0
            )
          ''');
        },
      );
      await dbService.setTestDatabase(testDb);
      networkService = _FakeNetworkService({
        'https://example.com/login.js': '''
[
  {
    loginUrl: "function Login(){ source.putLoginInfo(JSON.stringify(result)); return 'done'; }"
  }
]
''',
      });
      engine = JsEngine.create(
        networkService: networkService,
        cacheRepository: CacheRepository(databaseService: dbService),
      );
      await engine.initialize();
    });

    tearDown(() async {
      engine.dispose();
      await testDb.close();
      dbService.clearTestDatabase();
    });

    test('同步返回远程脚本内容，兼容 eval(java.importScript(url)) 写法', () async {
      final result = await engine.evaluateWithContext(
        '''
var lycurl = 'https://example.com/login.js';
var loginUrl = eval(java.importScript(lycurl) + '')[0].loginUrl;
eval(loginUrl);
Login();
''',
        context: {
          'source': {
            'bookSourceUrl': 'https://m.19shuyuan.com#test',
            'bookSourceName': '19书院',
          },
          'result': {'用户名': 'alice', '密码': 'secret'},
        },
      );

      expect(result, equals('done'));
      expect(networkService.requestedUrls, ['https://example.com/login.js']);
    });

    test('JS 网络请求继承源取消令牌并在源取消时停止', () async {
      final bridge = JsBridge(networkService: networkService);
      final sourceCancelToken = CancelToken();
      bridge.setActiveRequestCancelToken(sourceCancelToken);

      await bridge.handleCall('get', ['https://example.com/book']);

      final requestCancelToken = networkService.lastCancelToken!;
      expect(requestCancelToken, isNot(same(sourceCancelToken)));
      sourceCancelToken.cancel('source timed out');
      await Future<void>.delayed(Duration.zero);
      expect(requestCancelToken.isCancelled, isTrue);
    });

    test('远程登录脚本写入的 loginInfo 可被后续规则同步读取', () async {
      final bridge = JsBridge(
        networkService: networkService,
        cacheRepository: CacheRepository(databaseService: dbService),
      );

      await bridge.handleCall('source_put', [
        'https://m.19shuyuan.com#test',
        '__loginInfo__',
        '{"用户名":"alice","密码":"secret"}',
      ]);

      final cached = await CacheRepository(
        databaseService: dbService,
      ).getSourceVariable('https://m.19shuyuan.com#test', '__loginInfo__');
      expect(cached, contains('"用户名":"alice"'));

      final stored = await bridge.handleCall('source_get', [
        'https://m.19shuyuan.com#test',
        '__loginInfo__',
      ]);
      expect(stored, contains('"用户名":"alice"'));
    });

    test('source.put 写入的键值可被后续 JS 上下文通过 source.get 同步读取', () async {
      const sourceKey = 'https://m.19shuyuan.com#test';
      final context = {
        'source': {'bookSourceUrl': sourceKey, 'bookSourceName': '19书院'},
      };

      final putResult = await engine.evaluateWithContext(
        "source.put('token', 'abc123')",
        context: context,
      );
      final getResult = await engine.evaluateWithContext(
        "source.get('token')",
        context: context,
      );

      expect(putResult, equals('abc123'));
      expect(getResult, equals('abc123'));
    });

    test('脚本登录写入的 loginHeader 可被后续请求头解析读取', () async {
      final bridge = JsBridge(
        networkService: networkService,
        cacheRepository: CacheRepository(databaseService: dbService),
      );

      await bridge.handleCall('source_putLoginHeader', [
        'https://m.19shuyuan.com#test',
        'sessionid=abc123',
      ]);

      final stored = await bridge.handleCall('source_getLoginHeader', [
        'https://m.19shuyuan.com#test',
      ]);
      expect(stored, equals('sessionid=abc123'));
    });

    test(
      'legacy login prelude and source.putLoginHeader complete synchronously',
      () async {
        const sourceKey = 'https://legacy-script-login.test/';
        const header = '{"Authorization":"Bearer token"}';
        final result = await engine
            .evaluateWithContext(
              '''
var result = {};
if (typeof source !== 'undefined' && source && typeof source.putLoginInfo === 'function') {
  source.putLoginInfo(JSON.stringify(result));
}
function Login(){source.putLoginHeader('$header'); return 'done';}
Login();
''',
              context: {
                'source': {
                  'bookSourceUrl': sourceKey,
                  'bookSourceName': 'test',
                },
                'result': <String, String>{},
              },
              isolate: false,
            )
            .timeout(const Duration(seconds: 3));

        expect(result, 'done');
        await JsBridge.flushLoginHeaderWrites(
          sourceKey,
        ).timeout(const Duration(seconds: 3));
        final cache = CacheRepository(databaseService: dbService);
        expect(await cache.getSourceVariable(sourceKey, '__loginInfo__'), '{}');
        expect(await cache.getLoginHeader(sourceKey), header);
      },
    );

    test('同步putLoginHeader可flush并从缓存读取首次写入', () async {
      const sourceKey = 'https://first-login-header.test/';
      const header = '{"Authorization":"Bearer token"}';
      final bridge = JsBridge(
        networkService: networkService,
        cacheRepository: CacheRepository(databaseService: dbService),
      );

      expect(
        bridge.handleCallSync('source_putLoginHeader', [sourceKey, header]),
        header,
      );
      await JsBridge.flushLoginHeaderWrites(
        sourceKey,
      ).timeout(const Duration(seconds: 3));
      expect(
        await CacheRepository(
          databaseService: dbService,
        ).getLoginHeader(sourceKey),
        header,
      );
    });

    test('较早async loginHeader完成不得覆盖较新的sync header', () async {
      const sourceKey = 'https://header-write-race.test/';
      const oldHeader = '{"Cookie":"sid=old"}';
      const newHeader = '{"Cookie":"sid=new"}';
      final cookies = CookieManager();
      await cookies.initialize();
      final repository = _DelayedCacheRepository(dbService);
      final bridge = JsBridge(
        networkService: networkService,
        cacheRepository: repository,
      );
      JsBridge.clearLoginHeaderCache(sourceKey);

      final oldWrite = bridge.handleCall('source_putLoginHeader', [
        sourceKey,
        oldHeader,
      ]);
      try {
        await repository.firstWriteStarted.future.timeout(
          const Duration(seconds: 3),
        );
        expect(
          bridge.handleCallSync('source_putLoginHeader', [
            sourceKey,
            newHeader,
          ]),
          newHeader,
        );
        expect(bridge.handleCallSync('getCookie', [sourceKey]), 'sid=new');
      } finally {
        repository.releaseFirstWrite.complete();
        await oldWrite.timeout(const Duration(seconds: 3));
        await JsBridge.flushLoginHeaderWrites(
          sourceKey,
        ).timeout(const Duration(seconds: 3));
      }
      expect(
        bridge.handleCallSync('source_getLoginHeader', [sourceKey]),
        newHeader,
      );
      expect(await repository.getLoginHeader(sourceKey), newHeader);
      expect(cookies.getCookie(sourceKey), 'sid=new');
      await CookieManager.resetInstance();
      final reloaded = CookieManager();
      await reloaded.initialize();
      expect(reloaded.getCookie(sourceKey), 'sid=new');
    });

    test('只更新登录头时保留之前提交的 Cookie', () async {
      const sourceKey = 'https://header-only-write-order.test/';
      const header = '{"Authorization":"Bearer test"}';
      final repository = _DelayedCacheRepository(dbService);
      final bridge = JsBridge(cacheRepository: repository);
      final first = bridge.handleCall('source_putLoginHeader', [
        sourceKey,
        '{"Cookie":"layout=list"}',
      ]);
      try {
        await repository.firstWriteStarted.future.timeout(
          const Duration(seconds: 3),
        );
        expect(
          bridge.handleCallSync('source_putLoginHeader', [sourceKey, header]),
          header,
        );
      } finally {
        repository.releaseFirstWrite.complete();
        await first.timeout(const Duration(seconds: 3));
        await JsBridge.flushLoginHeaderWrites(
          sourceKey,
        ).timeout(const Duration(seconds: 3));
      }
      expect(await repository.getLoginHeader(sourceKey), header);
      expect(CookieManager().getCookie(sourceKey), 'layout=list');
    });

    test('Cookie 持久化失败时仍尝试写入登录头', () async {
      const sourceKey = 'https://cookie-write-error.test/';
      const header = '{"Cookie":"layout=list"}';
      final repository = CacheRepository(databaseService: dbService);
      final bridge = JsBridge(cacheRepository: repository);
      final preferences = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _RejectingPreferences();
      try {
        expect(
          await bridge.handleCall('source_putLoginHeader', [sourceKey, header]),
          isEmpty,
        );
        expect(await repository.getLoginHeader(sourceKey), header);
        const syncHeader = '{"Cookie":"layout=grid"}';
        expect(
          bridge.handleCallSync('source_putLoginHeader', [
            sourceKey,
            syncHeader,
          ]),
          syncHeader,
        );
        await expectLater(
          JsBridge.flushLoginHeaderWrites(sourceKey),
          throwsStateError,
        );
        expect(await repository.getLoginHeader(sourceKey), syncHeader);

        SharedPreferencesStorePlatform.instance = preferences;
        const nextHeader = '{"Authorization":"Bearer test"}';
        expect(
          await bridge.handleCall('source_putLoginHeader', [
            sourceKey,
            nextHeader,
          ]),
          nextHeader,
        );
        expect(await repository.getLoginHeader(sourceKey), nextHeader);
      } finally {
        SharedPreferencesStorePlatform.instance = preferences;
        await CookieManager().clearCookiesForDomain('cookie-write-error.test');
      }
    });

    test('同步与异步登录 Cookie 按提交顺序保存', () async {
      const source = 'https://ordered-cookies.test/';
      final attempt = JsBridge.beginLoginAttempt(source);
      final bridge = JsBridge(cacheRepository: CacheRepository());
      final gate = Completer<void>();
      final queued = JsBridge.enqueueLoginWrite(attempt, () async {
        await gate.future;
        return true;
      });
      final first = JsBridge.withLoginAttempt(
        attempt,
        () => bridge.handleCall('setCookie', [source, 'sid=first']),
      );
      try {
        JsBridge.withLoginAttempt(attempt, () {
          bridge.handleCallSync('setCookie', [source, 'sid=second']);
          expect(bridge.handleCallSync('getCookie', [source]), 'sid=second');
        });
      } finally {
        gate.complete();
        await queued;
        await first;
        await JsBridge.flushLoginHeaderWrites(source);
      }
      await CookieManager.resetInstance();
      final reloaded = CookieManager();
      await reloaded.initialize();
      expect(reloaded.getCookie(source), 'sid=second');
    });

    test('登录 Cookie 索引写入失败时不提交 Cookie', () async {
      const source = 'https://cookie-index-failure.test/';
      final attempt = JsBridge.beginLoginAttempt(source);
      final bridge = JsBridge(cacheRepository: _RejectingCookieIndex());
      JsBridge.withLoginAttempt(attempt, () {
        bridge.handleCallSync('setCookie', [source, 'sid=test']);
      });
      await expectLater(
        JsBridge.flushLoginHeaderWrites(source),
        throwsStateError,
      );
      expect(bridge.handleCallSync('getCookie', [source]), isEmpty);
      await CookieManager.resetInstance();
      final reloaded = CookieManager();
      await reloaded.initialize();
      expect(reloaded.getCookie(source), isNull);
    });

    test('较早async source.put完成不得覆盖较新的sync变量', () async {
      const sourceKey = 'https://source-variable-write-race.test/';
      const variable = '__loginInfo__';
      const oldValue = 'old';
      const newValue = 'new';
      final repository = _DelayedCacheRepository(dbService);
      final bridge = JsBridge(
        networkService: networkService,
        cacheRepository: repository,
      );
      JsBridge.clearLoginInfoCache(sourceKey);

      final oldWrite = bridge.handleCall('source_put', [
        sourceKey,
        variable,
        oldValue,
      ]);
      await repository.firstWriteStarted.future.timeout(
        const Duration(seconds: 3),
      );
      expect(
        bridge.handleCallSync('source_put', [sourceKey, variable, newValue]),
        newValue,
      );
      repository.releaseFirstWrite.complete();

      await oldWrite.timeout(const Duration(seconds: 3));
      await JsBridge.flushLoginHeaderWrites(
        sourceKey,
      ).timeout(const Duration(seconds: 3));
      expect(
        bridge.handleCallSync('source_get', [sourceKey, variable]),
        newValue,
      );
      expect(await repository.getSourceVariable(sourceKey, variable), newValue);
    });

    test(
      'logout cache barrier rejects source writes during delayed deletion',
      () async {
        const sourceKey = 'https://logout-write-barrier.test/';
        const variable = '__loginInfo__';
        const newHeader = '{"Authorization":"Bearer new"}';
        final repository = _DelayedCacheRepository(dbService);
        final bridge = JsBridge(
          networkService: networkService,
          cacheRepository: repository,
        );
        final deleteStarted = Completer<void>();
        final releaseDelete = Completer<void>();
        Future<dynamic>? pageSizeWrite;
        const preference = 'preferredLayout';
        const pageSize = 'pageSize';

        final clear = JsBridge.runSourceCacheWriteBarrier(sourceKey, () async {
          deleteStarted.complete();
          await releaseDelete.future;
          repository.loginHeaders.remove(sourceKey);
          repository.sourceVariables.remove('$sourceKey\n$variable');
          JsBridge.clearLoginHeaderCache(sourceKey);
          JsBridge.clearLoginInfoCache(sourceKey);
        });
        try {
          await deleteStarted.future.timeout(const Duration(seconds: 3));
          expect(JsBridge.isSourceCacheWriteBlocked(sourceKey), isTrue);

          expect(
            bridge.handleCallSync('source_putLoginHeader', [
              sourceKey,
              newHeader,
            ]),
            newHeader,
          );
          expect(
            bridge.handleCallSync('source_put', [sourceKey, variable, 'sync']),
            'sync',
          );
          expect(
            await bridge.handleCall('source_putLoginHeader', [
              sourceKey,
              'async',
            ]),
            'async',
          );
          expect(
            await bridge.handleCall('source_put', [
              sourceKey,
              variable,
              'async',
            ]),
            'async',
          );
          expect(
            bridge.handleCallSync('source_put', [
              sourceKey,
              preference,
              'list',
            ]),
            'list',
          );
          pageSizeWrite = bridge.handleCall('source_put', [
            sourceKey,
            pageSize,
            '20',
          ]);
        } finally {
          repository.releaseFirstWrite.complete();
          releaseDelete.complete();
          await clear.timeout(const Duration(seconds: 3));
          await pageSizeWrite?.timeout(const Duration(seconds: 3));
        }
        expect(await pageSizeWrite, '20');
        await JsBridge.flushLoginHeaderWrites(
          sourceKey,
        ).timeout(const Duration(seconds: 3));

        expect(repository.loginHeaders, isEmpty);
        expect(await repository.getSourceVariable(sourceKey, variable), isNull);
        expect(
          await repository.getSourceVariable(sourceKey, preference),
          'list',
        );
        expect(await repository.getSourceVariable(sourceKey, pageSize), '20');
        expect(
          bridge.handleCallSync('source_getLoginHeader', [sourceKey]),
          isEmpty,
        );
        expect(
          bridge.handleCallSync('source_get', [sourceKey, variable]),
          isEmpty,
        );
        expect(JsBridge.isSourceCacheWriteBlocked(sourceKey), isFalse);
      },
    );
  });
}
