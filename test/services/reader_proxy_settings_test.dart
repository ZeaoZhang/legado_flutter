import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart' as network;
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/proxy_storage_service.dart';
import 'package:legado_ios/apis/network/proxy_transport.dart';
import 'package:legado_ios/models/anti_crawler_config.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/proxy_provider.dart';
import 'package:legado_ios/services/book_source_fetch_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socks5_proxy/socks_server.dart';

class _LoopbackClient extends HttpOverrides {}

void main() {
  Future<Response<String>> fetch(ProxyConfig proxy) async {
    return HttpOverrides.runWithHttpOverrides(() async {
      final client = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 2),
          receiveTimeout: const Duration(seconds: 2),
          responseType: ResponseType.plain,
        ),
      );
      try {
        await configureProxyTransport(client, proxy);
        return await client.get<String>('http://127.0.0.1:1/page');
      } finally {
        client.close(force: true);
      }
    }, _LoopbackClient());
  }

  test('HTTP 代理认证不污染书源请求头', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final expected = 'Basic ${base64Encode(utf8.encode('reader:sample'))}';
    server.listen((request) async {
      if (request.headers.value('proxy-authorization') != expected) {
        request.response.statusCode = 407;
        request.response.headers.set(
          'proxy-authenticate',
          'Basic realm="reader"',
        );
      } else {
        request.response.write(request.headers.value('authorization') ?? 'ok');
      }
      await request.response.close();
    });
    final result = await fetch(
      ProxyConfig(
        id: 'auth',
        host: '127.0.0.1',
        port: server.port,
        username: 'reader',
        password: 'sample',
      ),
    );
    expect(result.data, 'ok');
  });

  test('HTTPS 代理拒绝不支持 TLS 的服务，不退回明文代理', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final received = <int>[];
    server.listen((client) async {
      received.addAll(await client.first);
      client.destroy();
    });
    await expectLater(
      fetch(
        ProxyConfig(
          id: 'tls',
          host: '127.0.0.1',
          port: server.port,
          type: ProxyType.https,
          username: 'reader',
          password: 'sample',
        ),
      ),
      throwsA(isA<DioException>()),
    );
    expect(received, isNotEmpty);
    expect(latin1.decode(received), isNot(contains('GET /page')));
    expect(latin1.decode(received), isNot(contains('Proxy-Authorization')));
  });

  test('SOCKS5 通过已配置的本机服务接收内容并使用所填账号', () async {
    var authenticated = false;
    final server = SocksServer(
      authHandler: (name, value) {
        authenticated = name == 'reader' && value == 'sample';
        return authenticated;
      },
    );
    await server.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.stop);
    server.connections.listen((connection) async {
      // Terminate locally. Never forward connections outside this test.
      await connection.accept(connect: false);
      await connection.first;
      connection.add(
        ascii.encode(
          'HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok',
        ),
      );
      await connection.flush();
      await connection.close();
    });
    final result = await fetch(
      ProxyConfig(
        id: 'socks',
        host: '127.0.0.1',
        port: server.proxies.keys.single,
        type: ProxyType.socks5,
        username: 'reader',
        password: 'sample',
      ),
    );
    expect(authenticated, isTrue);
    expect(result.data, 'ok');
  });

  test(
    'legacy database retains book sources and persists network options across edits',
    () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      final database = DatabaseService.instance;
      addTearDown(() async {
        database.clearTestDatabase();
        await db.close();
      });
      await database.recreateSchemaForTest(db);
      await db.execute(
        "INSERT INTO book_sources(book_source_url,book_source_name) VALUES('local','已保存')",
      );
      for (final column in ['anti_crawler_config', 'web_view_delay_time']) {
        final columns = await db.rawQuery('PRAGMA table_info(book_sources)');
        if (columns.any((row) => row['name'] == column)) {
          await db.execute('ALTER TABLE book_sources DROP COLUMN $column');
        }
      }
      await database.setTestDatabase(db);
      final repo = BookSourceRepository();
      final existing = await repo.getBookSourceByUrl('local');
      expect(existing?.bookSourceName, '已保存');
      final config = const AntiCrawlerConfig(enableProxy: true).toJsonString();
      final edited = BookSource(
        bookSourceUrl: 'local',
        bookSourceName: '已保存',
        antiCrawlerConfig: config,
        webViewDelayTime: 1250,
      );
      await repo.insertOrUpdateBookSource(edited);
      final reopened = await repo.getBookSourceByUrl('local');
      expect(reopened?.antiCrawlerConfig, config);
      expect(reopened?.webViewDelayTime, 1250);
      await repo.insertOrUpdateBookSource(existing!);
      expect(
        (await repo.getBookSourceByUrl('local'))?.antiCrawlerConfig,
        isNull,
      );
    },
  );

  test(
    'book source requests honor the persisted proxy opt-in and live edits without affecting direct requests',
    () async {
      SharedPreferences.setMockInitialValues({});
      final direct = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => direct.close(force: true));
      addTearDown(() => proxy.close(force: true));
      final visits = <String>[];
      for (final server in [direct, proxy]) {
        server.listen((request) async {
          final label = server == proxy ? 'proxy' : 'direct';
          visits.add('$label:${request.uri.path}');
          request.response.headers.contentType = ContentType.html;
          request.response.write('<html><body>$label</body></html>');
          await request.response.close();
        });
      }
      final config = ProxyConfig(
        id: 'one',
        host: '127.0.0.1',
        port: proxy.port,
      );
      expect(await ProxyStorageService.saveProxies([config]), isTrue);
      final url = 'http://127.0.0.1:${direct.port}';
      final source = BookSource(
        bookSourceUrl: url,
        bookSourceName: '本机测试',
        enabledCookieJar: false,
        antiCrawlerConfig: const AntiCrawlerConfig(
          enableProxy: true,
        ).toJsonString(),
      );

      await HttpOverrides.runWithHttpOverrides(() async {
        final result = await BookSourceFetchService.instance
            .fetchPageWithAntiBot(
              source: source,
              originalUrl: '$url/book',
              baseUrl: url,
            );
        expect(result.body, contains('proxy'));
        expect(result.raw.extra['usedProxy'], true);
        final client = network.HttpClient();
        final settings = ProxyProvider(proxyManager: client.proxyManager);
        addTearDown(settings.dispose);
        await settings.initialize();
        expect(settings.statistics['totalSuccess'], 1);
        await client.request(url: '$url/plain');
        expect(
          await settings.updateProxy(config.copyWith(enabled: false)),
          isTrue,
        );
        await expectLater(
          client.request(url: '$url/disabled', enableProxy: true),
          throwsA(isA<StateError>()),
        );
        expect(visits, ['proxy:/book', 'direct:/plain']);
      }, _LoopbackClient());
    },
  );
}
