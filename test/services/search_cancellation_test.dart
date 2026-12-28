import 'dart:async';
import 'dart:io' as io;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:logging/logging.dart';

class _Loopback extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('leaving search aborts HTTP without penalizing a slow source', () async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    final entered = Completer<void>();
    server.listen((request) {
      if (!entered.isCompleted) entered.complete();
      // Keep this request in flight until the reader opens a search result.
    });
    final base = 'http://127.0.0.1:${server.port}';
    final source = BookSource(
      bookSourceName: '延迟测试源',
      bookSourceUrl: base,
      enabledCookieJar: false,
    );
    final url = '$base/slow';
    final token = CancelToken();
    final cache = DomainStrategyCache.instance;
    final log = <String>[];
    final previousLevel = Logger.root.level;
    Logger.root.level = Level.SEVERE;
    addTearDown(() => Logger.root.level = previousLevel);
    final sink = Logger.root.onRecord.listen((record) {
      if (record.level >= Level.SEVERE) log.add(record.message);
    });
    addTearDown(sink.cancel);
    cache.clearAll();
    addTearDown(cache.clearAll);
    final service = EnhancedBookSourceFetchService.instance;
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final request = service.fetchPageWithFullEnhancement(
        source: source,
        originalUrl: url,
        baseUrl: base,
        enableCookieJar: false,
        cancelToken: token,
      );
      final check = expectLater(
        request,
        throwsA(
          isA<DioException>().having(
            (error) => error.error,
            'original cancellation reason',
            'reset search view state',
          ),
        ),
      );
      await entered.future.timeout(const Duration(seconds: 3));
      token.cancel('reset search view state');
      await check.timeout(const Duration(seconds: 2));
    }, _Loopback());
    expect(service.healthMonitor.getHealth(base), isNull);
    expect(service.analytics.getEventsForSource(base), isEmpty);
    expect(cache.getRecord(url)?.consecutiveFailures ?? 0, 0);
    expect(
      log.where((m) => m.startsWith('[HTTP') || m.contains('抓取失败')),
      isEmpty,
    );
  });
}
