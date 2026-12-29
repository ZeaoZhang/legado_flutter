import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_health_monitor.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Loopback extends HttpOverrides {}

void main() {
  test('自动禁用只放行一次探测，取消可重试，失败重新冷却，成功恢复发现与搜索', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final source = BookSource(
      bookSourceUrl: base,
      bookSourceName: '临时离线',
      enabledCookieJar: false,
    );
    final pending = Completer<void>();
    final lateSuccess = Completer<HttpResponse>();
    final lateFailure = Completer<HttpResponse>();
    var requests = 0;
    server.listen((request) async {
      requests++;
      if (request.uri.path == '/pending') {
        pending.complete();
        return;
      }
      if (request.uri.path == '/late-success') {
        lateSuccess.complete(request.response);
        return;
      }
      if (request.uri.path == '/late-failure') {
        lateFailure.complete(request.response);
        return;
      }
      if (request.uri.path == '/failed') request.response.statusCode = 404;
      request.response.write('body');
      await request.response.close();
    });
    final service = EnhancedBookSourceFetchService.instance;
    await service.initialize();
    addTearDown(service.resetAll);
    final monitor = service.healthMonitor;
    final blocked = throwsA(
      isA<Exception>().having(
        (error) => error.toString(),
        '原因',
        contains('禁用'),
      ),
    );
    var now = DateTime.utc(2026);
    await withClock(Clock(() => now), () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        Future<int> fetch(String path, {CancelToken? token}) async {
          final result = await service.fetchPageWithFullEnhancement(
            source: source,
            originalUrl: '$base/$path,{"type":"hex"}',
            baseUrl: base,
            isExplore: path != 'search',
            cancelToken: token,
            enableCookieJar: false,
          );
          return result.statusCode;
        }

        final oldSuccess = fetch('late-success');
        final oldFailure = fetch('late-failure');
        final successResponse = await lateSuccess.future.timeout(
          const Duration(seconds: 3),
        );
        final failureResponse = await lateFailure.future.timeout(
          const Duration(seconds: 3),
        );
        for (var i = 0; i < 20; i++) {
          monitor.recordResult(
            sourceId: base,
            sourceName: source.bookSourceName,
            success: false,
          );
        }
        final health = monitor.getHealth(base)!;
        final legacy = BookSourceHealth.fromJson(
          health.toJson()
            ..remove('automaticallyDisabled')
            ..remove('cooldownStartedAt'),
        );
        now = now.add(const Duration(minutes: 4));
        await service.observe(source, '$base/body', () async => '章节内容');
        await service.observe(source, '$base/toc', () async => '');
        expect(health.isDisabled, isTrue);
        expect(health.successCount, 1);
        expect(health.failureCount, 21);
        await expectLater(fetch('discover'), blocked);
        expect(requests, 2);
        expect(monitor.getHealthySources([base]), isEmpty);
        now = now.add(const Duration(minutes: 1));
        expect(legacy.tryBeginRecovery(), isNotNull);
        expect(
          BookSourceHealth.fromJson(health.toJson()).tryBeginRecovery(),
          isNotNull,
        );
        expect(monitor.getHealthySources([base]), [base]);
        final token = CancelToken();
        final cancelled = expectLater(
          fetch('pending', token: token),
          throwsA(isA<DioException>()),
        );
        await pending.future.timeout(const Duration(seconds: 3));
        successResponse.write('body');
        await successResponse.close();
        expect(await oldSuccess, 200);
        failureResponse.statusCode = 404;
        failureResponse.write('body');
        await failureResponse.close();
        expect(await oldFailure, 404);
        expect(health.isDisabled, isTrue);
        expect(health.successCount, 2);
        expect(health.failureCount, 22);
        await expectLater(fetch('search'), blocked);
        expect(requests, 3);
        token.cancel('取消发现');
        await cancelled;
        expect(health.failureCount, 22);
        expect(await fetch('failed'), 404);
        await expectLater(fetch('discover'), blocked);
        expect(requests, 4);
        now = now.add(const Duration(minutes: 4));
        await service.observe(source, '$base/toc', () async => '');
        await expectLater(fetch('discover'), blocked);
        now = now.add(const Duration(minutes: 1));
        expect(await fetch('discover'), 200);
        expect(health.isDisabled, isFalse);
        expect(monitor.getHealthySources([base]), [base]);
        expect(await fetch('search'), 200);
        expect(health.consecutiveFailures, 0);
        monitor.disableSource(base);
        now = now.add(const Duration(days: 1));
        await service.observe(source, '$base/body', () async => '章节内容');
        await expectLater(fetch('search'), blocked);
        expect(requests, 6);
        expect(
          BookSourceHealth.fromJson(health.toJson()).tryBeginRecovery(),
          isNull,
        );
      }, _Loopback());
    });
  });

  test('重置后旧探测不能恢复书源、延迟冷却或释放新探测', () {
    final monitor = BookSourceHealthMonitor();
    const sourceId = 'https://reset-probe.example';
    addTearDown(() => monitor.removeSource(sourceId));
    var now = DateTime.utc(2026);
    withClock(Clock(() => now), () {
      void disableAutomatically() {
        for (var i = 0; i < 20; i++) {
          monitor.recordResult(
            sourceId: sourceId,
            sourceName: '重置测试',
            success: false,
          );
        }
        now = now.add(const Duration(minutes: 5));
      }

      disableAutomatically();
      final health = monitor.getHealth(sourceId)!;
      final staleProbe = health.tryBeginRecovery()!;
      monitor.resetSource(sourceId);
      disableAutomatically();
      final currentProbe = health.tryBeginRecovery()!;
      for (final success in [true, false]) {
        monitor.recordResult(
          sourceId: sourceId,
          sourceName: health.sourceName,
          success: success,
          responseTime: 10,
          recoveryProbe: staleProbe,
        );
      }
      health.endRecovery(staleProbe);
      expect(health.isDisabled, isTrue);
      expect(health.tryBeginRecovery(), isNull);
      health.endRecovery(currentProbe);
      expect(monitor.getHealthySources([sourceId]), [sourceId]);
    });
  });

  test('监控按实际响应统计搜索、目录和正文，清空后回到空状态', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      request.response.headers.contentType = ContentType.html;
      switch (request.uri.path) {
        case '/toc':
          request.response.write(
            '<html><body><a href="/body">Chapter</a></body></html>',
          );
        case '/body':
          request.response.write(
            '<html><body><p>Chapter text.</p></body></html>',
          );
        default:
          request.response.statusCode = 404;
          request.response.write('Not found');
      }
      await request.response.close();
    });
    final source = BookSource(
      bookSourceUrl: base,
      bookSourceName: '本机监控测试',
      enabledCookieJar: false,
      ruleToc: TocRule(
        chapterList: 'a',
        chapterName: 'text',
        chapterUrl: 'href',
      ),
      ruleContent: ContentRule(content: '@css:p@text'),
    );
    final book = Book(
      bookUrl: '$base/book',
      tocUrl: '$base/toc',
      origin: base,
      originName: source.bookSourceName,
      name: '监控测试',
    );
    final service = EnhancedBookSourceFetchService.instance;
    await HttpOverrides.runWithHttpOverrides(() async {
      final result = await service.fetchPageWithFullEnhancement(
        source: source,
        originalUrl: '$base/search?key=private-query,{"type":"hex"}',
        baseUrl: base,
      );
      expect(result.statusCode, 404);
      expect(service.analytics.getFailureEvents().single.statusCode, 404);
      expect(
        service.analytics.exportToJson(),
        isNot(contains('private-query')),
      );
      final engine = BookSourceEngine();
      final rows = await engine.getBookChapters(source, book);
      expect(
        await engine.getChapterContent(source, rows.single, book: book),
        contains('Chapter text.'),
      );
    }, _Loopback());
    final report = service.generateReport();
    expect(report.totalRequests, 3);
    expect(report.successRate, closeTo(2 / 3, .0001));
    expect(report.errorTypeDistribution, {'HTTP 404': 1});
    expect(service.healthMonitor.getHealth(base)!.failureCount, 1);
    expect(service.healthMonitor.getHealth(base)!.successCount, 2);
    await service.resetAll();
    expect(service.generateReport().totalRequests, 0);
    expect(service.getHealthSummary()['total'], 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('legado_book_source_health'), isNull);
    expect(prefs.getString('legado_book_source_analytics'), isNull);
  });
}
