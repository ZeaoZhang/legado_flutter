import 'dart:async';
import 'dart:io';

import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_fetch_service.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:test/test.dart';

void main() {
  group('cookie warmup removal', () {
    late HttpServer server;
    final List<String> receivedPaths = [];
    bool useEphemeral = false;
    int port = 0;

    setUp(() async {
      receivedPaths.clear();
      DomainStrategyCache.instance.clearAll();

      // Try binding to port 80 on loopback so warmup hits the same server.
      // Fall back to ephemeral if port 80 is unavailable.
      try {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 80);
        port = 80;
        useEphemeral = false;
      } catch (_) {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        port = server.port;
        useEphemeral = true;
      }

      final host = server.address.address;
      server.listen((request) {
        receivedPaths.add(request.uri.path);
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write('<html><body>test</body></html>')
          ..close();
      });

      // If using ephemeral port, the warmup will attempt port 80 and fail
      // silently. The test will pass spuriously even before the fix.
      // In that case we skip the test.
      if (useEphemeral) {
        // Override Http to redirect all port 80 traffic to our server.
        // This ensures the warmup hits our server.
        HttpOverrides.global = _RedirectToPort(
          host,
          port,
        );
      }
    });

    tearDown(() async {
      HttpOverrides.global = null;
      DomainStrategyCache.instance.clearAll();
      await server.close(force: true);
    });

    test(
      'enabledCookieJar without cookie rules makes exactly one search request',
      () async {
        final baseUrl = useEphemeral
            ? 'http://127.0.0.1' // warmup strips port, goes to 80
            : 'http://127.0.0.1';
        final searchUrl = '$baseUrl/search?q={{key}}';

        final source = BookSource(
          bookSourceUrl: baseUrl,
          bookSourceName: 'WarmupTest',
          searchUrl: searchUrl,
          enabledCookieJar: true,
        );

        await BookSourceFetchService.instance.fetchPageWithAntiBot(
          source: source,
          originalUrl: searchUrl,
          baseUrl: baseUrl,
          variables: {'key': 'test'},
          enableCookieJar: true,
          timeout: const Duration(seconds: 3),
        );

        expect(receivedPaths, hasLength(1),
            reason: 'Should make exactly one HTTP request');
        expect(receivedPaths.single, '/search',
            reason: 'Should not make a separate warmup request to /');
      },
    );
  });
}

class _RedirectToPort extends HttpOverrides {
  final String host;
  final int port;

  _RedirectToPort(this.host, this.port);

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (Uri url) {
      return 'PROXY $host:$port';
    };
    return client;
  }
}