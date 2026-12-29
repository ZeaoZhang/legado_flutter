import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart' as network;
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/proxy_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LoopbackOverrides extends HttpOverrides {}

void main() {
  const timeout = Duration(seconds: 2);
  late network.HttpClient client;
  late List<String> visits;
  late String url;

  Future<HttpServer> serve(
    String name,
    FutureOr<void> Function(HttpRequest) respond,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      visits.add('$name:${request.method}:${request.uri.path}');
      await respond(request);
      await request.response.close();
    });
    return server;
  }

  Future<void> addProxy(String id, HttpServer server, {bool enabled = true}) =>
      client.proxyManager.addProxy(
        ProxyConfig(
          id: id,
          host: '127.0.0.1',
          port: server.port,
          enabled: enabled,
        ),
        persist: false,
      );

  Future<Response<dynamic>> request({
    String method = 'GET',
    CancelToken? token,
    int maxRetries = 3,
    int statusRetries = 3,
    Object postBody = 'write once',
    bool enableProxy = true,
  }) => HttpOverrides.runWithHttpOverrides(
    () => client.request(
      url: '$url/start',
      method: method,
      headers: {'X-Reader': 'kept', 'Cookie': 'reader=1'},
      queryParameters: {'p': '2'},
      data: method == 'POST' ? postBody : null,
      enableProxy: enableProxy,
      sendStoredCookies: false,
      statusRetries: statusRetries,
      timeout: timeout,
      maxRetries: maxRetries,
      cancelToken: token,
    ),
    _LoopbackOverrides(),
  );

  void reject(HttpRequest request) {
    request.response.statusCode = 407;
    request.response.headers.set('proxy-authenticate', 'Basic realm="local"');
  }

  void respondOk(HttpRequest request) => request.response.write('proxied');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    visits = [];
    final direct = await serve('direct', respondOk);
    url = 'http://127.0.0.1:${direct.port}';
  });

  for (final method in ['GET', 'HEAD']) {
    test(
      '$method switches after a 407 and preserves request and redirect options',
      () async {
        client = network.HttpClient(dio: Dio());
        addTearDown(client.dispose);
        final seen = <String?>[];
        await addProxy(
          'good',
          await serve('good', (request) {
            seen.addAll([
              request.headers.value('x-reader'),
              request.headers.value('cookie'),
            ]);
            if (request.uri.path == '/start') {
              seen.add(request.uri.queryParameters['p']);
              request.response.statusCode = 302;
              request.response.headers.set('location', '/finish');
            } else {
              respondOk(request);
            }
          }),
        );
        await addProxy('bad', await serve('bad', reject));

        final response = await request(method: method);
        expect(response.statusCode, 200);
        expect(response.extra['usedProxy'], isTrue);
        expect(response.redirects.single.location.path, '/finish');
        expect(seen, ['kept', 'reader=1', '2', 'kept', 'reader=1']);
        expect(visits, [
          'bad:$method:/start',
          'good:$method:/start',
          'good:$method:/finish',
        ]);
        expect(
          client.proxyManager.getAllHealthStatus()['bad']!.failureCount,
          1,
        );
      },
    );
  }

  test(
    'a refused HTTP proxy connection switches to the next enabled node',
    () async {
      client = network.HttpClient(dio: Dio());
      addTearDown(client.dispose);
      await addProxy('good', await serve('good', respondOk));
      final closedPort = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = closedPort.port;
      await closedPort.close();
      await client.proxyManager.addProxy(
        ProxyConfig(id: 'refused', host: '127.0.0.1', port: port),
        persist: false,
      );

      expect((await request()).data, 'proxied');
      expect(visits, ['good:GET:/start']);
      expect(
        client.proxyManager.getAllHealthStatus()['refused']!.failureCount,
        1,
      );
    },
  );

  test('a SOCKS password rejection also switches to the next node', () async {
    client = network.HttpClient(dio: Dio());
    addTearDown(client.dispose);
    await addProxy('good', await serve('good', respondOk));

    final socks = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(socks.close);
    var authAttempts = 0;
    socks.listen((socket) async {
      final stream = StreamIterator(socket);
      try {
        if (!await stream.moveNext()) return;
        socket.add([5, 2]); // Request username/password authentication.
        await socket.flush();
        if (!await stream.moveNext()) return;
        authAttempts++;
        socket.add([1, 1]); // Reject the supplied credentials.
        await socket.flush();
      } finally {
        await socket.close();
        await stream.cancel();
      }
    });
    await client.proxyManager.addProxy(
      ProxyConfig(
        id: 'socks-auth',
        host: '127.0.0.1',
        port: socks.port,
        type: ProxyType.socks5,
        username: 'reader',
        password: 'wrong',
      ),
      persist: false,
    );

    expect((await request()).data, 'proxied');
    expect(authAttempts, 1);
    expect(visits, ['good:GET:/start']);
    expect(
      client.proxyManager.getAllHealthStatus()['socks-auth']!.failureCount,
      1,
    );
  });

  test(
    'exhaustion never repeats a node, uses a disabled node or goes direct',
    () async {
      client = network.HttpClient(dio: Dio());
      addTearDown(client.dispose);
      await addProxy('first', await serve('first', reject));
      await addProxy(
        'disabled',
        await serve('disabled', respondOk),
        enabled: false,
      );
      await addProxy('second', await serve('second', reject));

      expect((await request()).statusCode, 407);
      expect(visits, ['second:GET:/start', 'first:GET:/start']);
    },
  );

  test(
    'a zero retry budget and a POST cannot fail over or status-retry a 407',
    () async {
      client = network.HttpClient(dio: Dio());
      addTearDown(client.dispose);
      await addProxy('bad', await serve('bad', reject));
      await addProxy('good', await serve('good', respondOk));

      // The first selection is the second node; consume it before each failure.
      expect((await request()).statusCode, 200);
      expect((await request(maxRetries: 0)).statusCode, 407);
      expect((await request()).statusCode, 200);
      expect((await request(method: 'POST')).statusCode, 407);
      expect(visits, [
        'good:GET:/start',
        'bad:GET:/start',
        'good:GET:/start',
        'bad:POST:/start',
      ]);
    },
  );

  test('an explicit POST status retry sends the same body on the same proxy', () async {
    client = network.HttpClient(dio: Dio());
    addTearDown(client.dispose);
    await addProxy('other', await serve('other', respondOk));
    final bodies = <String>[];
    await addProxy(
      'origin-facing',
      await serve('origin-facing', (request) async {
        bodies.add(await utf8.decoder.bind(request).join());
        if (bodies.length == 1) {
          request.response.statusCode = 503;
        } else {
          respondOk(request);
        }
      }),
    );

    final response = await request(method: 'POST', statusRetries: 1);
    expect(response.statusCode, 200);
    expect(response.extra['usedProxy'], isTrue);
    expect(bodies, ['write once', 'write once']);
    expect(visits, ['origin-facing:POST:/start', 'origin-facing:POST:/start']);
  });

  test('POST returns a proxy 503 without opting into status retries', () async {
    client = network.HttpClient(dio: Dio());
    addTearDown(client.dispose);
    await addProxy(
      'unavailable',
      await serve('unavailable', (request) async {
        await request.drain<void>();
        request.response.statusCode = 503;
      }),
    );

    final response = await HttpOverrides.runWithHttpOverrides(
      () => client.request(
        url: '$url/start',
        method: 'POST',
        data: 'write once',
        enableProxy: true,
        sendStoredCookies: false,
        timeout: timeout,
      ),
      _LoopbackOverrides(),
    );
    expect(response.statusCode, 503);
    expect(visits, ['unavailable:POST:/start']);
  });

  test('a proxied POST never status-retries a Cloudflare challenge', () async {
    client = network.HttpClient(dio: Dio());
    addTearDown(client.dispose);
    await addProxy(
      'challenge',
      await serve('challenge', (request) async {
        await request.drain<void>();
        request.response.statusCode = 503;
        request.response.headers.set('cf-mitigated', 'challenge');
      }),
    );

    expect((await request(method: 'POST')).statusCode, 503);
    expect(visits, ['challenge:POST:/start']);
  });

  for (final useProxy in [false, true]) {
    for (final multipart in [false, true]) {
      test('status retries do not replay ${multipart ? 'multipart' : 'stream'} '
          'bodies (${useProxy ? 'proxy' : 'direct'})', () async {
        client = network.HttpClient(dio: Dio());
        addTearDown(client.dispose);
        final server = await serve('unavailable', (request) async {
          await request.drain<void>();
          request.response.statusCode = 503;
        });
        if (useProxy) {
          await addProxy('other', await serve('other', respondOk));
          await addProxy('unavailable', server);
        } else {
          url = 'http://127.0.0.1:${server.port}';
        }
        final body = multipart
            ? FormData.fromMap({'text': 'write once'})
            : Stream<List<int>>.value([1, 2, 3]);

        final response = await request(
          method: 'POST',
          postBody: body,
          enableProxy: useProxy,
        );
        expect(response.statusCode, 503);
        expect(visits, ['unavailable:POST:/start']);
      });
    }
  }

  test(
    'cancelling an in-flight request does not fail over or mark a failure',
    () async {
      client = network.HttpClient(dio: Dio());
      addTearDown(client.dispose);
      final entered = Completer<void>();
      final release = Completer<void>();
      await addProxy('good', await serve('good', respondOk));
      await addProxy(
        'slow',
        await serve('slow', (_) async {
          entered.complete();
          await release.future;
        }),
      );
      addTearDown(release.complete);
      final token = CancelToken();
      final cancelled = expectLater(
        request(token: token),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      await entered.future;
      token.cancel('reader closed');
      await cancelled;
      expect(visits, ['slow:GET:/start']);
      expect(client.proxyManager.getAllHealthStatus()['slow']!.failureCount, 0);
    },
  );

  test(
    'a cooled-down proxy can recover with traffic while another request uses the healthy node',
    () async {
      client = network.HttpClient(
        dio: Dio(),
        proxyManager: ProxyManager(recoveryCooldown: Duration.zero),
      );
      addTearDown(client.dispose);
      final entered = Completer<void>();
      final release = Completer<void>();
      await addProxy('good', await serve('good', respondOk));
      await addProxy(
        'recovering',
        await serve('recovering', (request) async {
          entered.complete();
          await release.future;
          respondOk(request);
        }),
      );
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      for (var i = 0; i < 3; i++) {
        client.proxyManager.markProxyFailure(
          'recovering',
          'connection refused',
        );
      }

      final trial = request();
      await entered.future;
      expect((await request()).statusCode, 200);
      release.complete();
      expect((await trial).statusCode, 200);
      expect(visits, ['recovering:GET:/start', 'good:GET:/start']);
      expect(
        client.proxyManager.getAllHealthStatus()['recovering']!.isHealthy,
        isTrue,
      );
    },
  );

  test(
    'cancelling during SOCKS DNS lookup stops without a health failure',
    () async {
      final entered = Completer<void>();
      final pendingLookup = Completer<List<InternetAddress>>();
      client = network.HttpClient(
        dio: Dio(),
        lookupProxyHost: (_) {
          entered.complete();
          return pendingLookup.future;
        },
      );
      addTearDown(client.dispose);
      await addProxy('good', await serve('good', respondOk));
      await client.proxyManager.addProxy(
        const ProxyConfig(
          id: 'dns',
          host: 'local.test',
          port: 1080,
          type: ProxyType.socks5,
        ),
        persist: false,
      );

      final token = CancelToken();
      final cancelled = expectLater(
        request(token: token),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      await entered.future;
      token.cancel('reader closed');
      await cancelled;
      pendingLookup.completeError(const SocketException('late DNS failure'));
      expect(visits, isEmpty);
      expect(client.proxyManager.getAllHealthStatus()['dns']!.failureCount, 0);
    },
  );

  for (final error in [
    const SocketException('lookup failed'),
    TimeoutException('lookup timed out'),
  ]) {
    test(
      'SOCKS host DNS ${error.runtimeType} marks failure and switches nodes',
      () async {
        final lookedUp = <String>[];
        client = network.HttpClient(
          dio: Dio(),
          lookupProxyHost: (host) async {
            lookedUp.add(host);
            throw error;
          },
        );
        addTearDown(client.dispose);
        await addProxy('good', await serve('good', respondOk));
        await client.proxyManager.addProxy(
          const ProxyConfig(
            id: 'dns',
            host: 'local.test',
            port: 1080,
            type: ProxyType.socks5,
          ),
          persist: false,
        );

        expect((await request()).statusCode, 200);
        expect(lookedUp, ['local.test']);
        expect(visits, ['good:GET:/start']);
        expect(
          client.proxyManager.getAllHealthStatus()['dns']!.failureCount,
          1,
        );
      },
    );
  }
}
