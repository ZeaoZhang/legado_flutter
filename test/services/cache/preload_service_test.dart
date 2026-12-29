import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:battery_plus/battery_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/cache/preload_service.dart';

import '../../test_utils/test_environment.dart';

class _Battery extends Fake implements Battery {
  var level = 60;
  @override
  Future<int> get batteryLevel async => level;
}

class _Network extends Fake implements Connectivity {
  var status = ConnectivityResult.wifi;
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [status];
}

class _Sources extends Fake implements BookSourceRepository {
  @override
  Future<BookSource?> getBookSourceByUrl(String sourceUrl) async => null;
}

class _Cache extends Fake implements ChapterCacheService {
  final requests = <(String, String?)>[];
  final tokens = <CancelToken>[];
  final cached = <String>{};
  String? body = '已缓存';
  Future<void> Function()? pause;

  @override
  Future<bool> isOnlineChapterCached(Book book, BookChapter chapter) async =>
      cached.contains(chapter.url);

  @override
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    bool useCache = true,
    String? nextChapterUrl,
    bool propagateAuthException = false,
    bool reportConnectionFailure = false,
    CancelToken? cancelToken,
  }) async {
    requests.add((chapter.url, nextChapterUrl));
    tokens.add(cancelToken!);
    await pause?.call();
    return body;
  }
}

class _LoopbackClient extends HttpOverrides {}

void main() {
  final book = Book(
    bookUrl: 'https://source.example/book',
    origin: 'https://source.example',
    name: '预加载测试',
  );
  // Reverse order, interleaved with a synthetic volume header.
  final rows = [
    for (final (index, url) in [
      'c6',
      'c5',
      '分卷2',
      'c4',
      'c3',
      'c2',
      'c1',
    ].indexed)
      BookChapter(
        bookUrl: book.bookUrl,
        index: index,
        url: url,
        title: index == 2 ? '分卷' : url,
        isVolume: index == 2,
      ),
  ];
  late _Battery battery;
  late _Network network;
  late _Cache cache;
  const base = PreloadConfig(
    chapterCount: 1,
    maxConcurrentDownloads: 1,
    enableIdlePreload: false,
    wifiOnly: true,
  );

  PreloadService create([PreloadConfig config = base]) {
    final service = PreloadService(
      chapterRepository: ChapterRepository(),
      bookSourceRepository: _Sources(),
      chapterCacheService: cache,
      battery: battery,
      connectivity: network,
      loadConfig: () async => config,
    );
    addTearDown(service.dispose);
    return service;
  }

  setUp(() {
    battery = _Battery();
    network = _Network();
    cache = _Cache();
  });

  test(
    'Wi-Fi and low battery checks apply to real requests, including the configured threshold',
    () async {
      final service = create(base.copyWith(lowBatteryThreshold: 30));
      network.status = ConnectivityResult.mobile;
      await service.triggerPreload(book, 0, chapters: rows);
      network.status = ConnectivityResult.wifi;
      battery.level = 29;
      await service.triggerPreload(book, 0, chapters: rows);
      expect(cache.requests, isEmpty);
      battery.level = 30;
      await service.triggerPreload(book, 0, chapters: rows);
      expect(cache.requests, [('c5', 'c4')]);
      expect(
        service.statistics.downloadedBytes,
        utf8.encode(cache.body!).length,
      );
    },
  );

  test(
    'speed and double modes skip headings and already saved chapters',
    () async {
      final service = create(base.copyWith(strategy: PreloadStrategy.smart));
      cache.cached.add('c6');
      service.updateReadingSpeed(500, 5000);
      await service.triggerPreload(book, 1, chapters: rows);
      expect(cache.requests, [('c4', 'c3'), ('c3', 'c2')]);
      expect(service.statistics.completedTasks, 2);
      cache.requests.clear();
      service.updateConfig(base.copyWith(strategy: PreloadStrategy.aggressive));
      await service.triggerPreload(book, 0, chapters: rows);
      expect(cache.requests, [('c5', 'c4'), ('c4', 'c3')]);
    },
  );

  test(
    'disable cancels active and waiting requests without reporting success',
    () async {
      final service = create(
        base.copyWith(chapterCount: 4, maxConcurrentDownloads: 2),
      );
      final started = Completer<void>();
      final release = Completer<void>();
      cache.pause = () async {
        if (cache.requests.length == 2) started.complete();
        await release.future;
      };
      final reading = service.triggerPreload(book, 0, chapters: rows);
      await started.future;
      expect(service.statistics.inProgressTasks, 2);
      expect(service.statistics.pendingTasks, 2);
      service.updateConfig(base.copyWith(enabled: false));
      expect(cache.tokens.every((token) => token.isCancelled), isTrue);
      release.complete();
      await reading;
      expect(cache.requests.length, 2);
      expect(service.statistics.totalTasks, 0);
    },
  );

  testWidgets(
    'idle delay restarts on reading, and leaving cancels the next batch',
    (tester) async {
      final service = create(
        base.copyWith(enableIdlePreload: true, idleDelaySeconds: 2),
      );
      await service.triggerPreload(book, 0, chapters: rows);
      await tester.pump(const Duration(seconds: 1));
      service.recordActivity(book.bookUrl);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(cache.requests.length, 1);
      await tester.pump(const Duration(milliseconds: 500));
      expect(cache.requests, [('c5', 'c4'), ('c4', 'c3')]);
      await service.triggerPreload(book, 3, chapters: rows);
      service.cancelBookTasks(book.bookUrl);
      await tester.pump(const Duration(seconds: 3));
      expect(cache.requests.length, 3);
    },
  );

  for (final wifi in [true, false]) {
    testWidgets(
      'queued chapters wait for ${wifi ? 'Wi-Fi' : 'battery recovery'}',
      (tester) async {
        final service = create(base.copyWith(chapterCount: 2));
        final started = Completer<void>();
        final release = Completer<void>();
        cache.pause = () async {
          if (cache.requests.length == 1) {
            started.complete();
            await release.future;
          }
        };
        final reading = service.triggerPreload(book, 0, chapters: rows);
        await started.future;
        if (wifi) {
          network.status = ConnectivityResult.mobile;
        } else {
          battery.level = 0;
        }
        release.complete();
        await tester.pump(const Duration(seconds: 2));
        expect(cache.requests, [('c5', 'c4')]);
        expect(service.statistics.completedTasks, 1);
        expect(service.statistics.pendingTasks, 1);
        network.status = ConnectivityResult.wifi;
        battery.level = 60;
        await tester.pump(const Duration(seconds: 2));
        await reading;
        expect(cache.requests, [('c5', 'c4'), ('c4', 'c3')]);
        expect(service.statistics.completedTasks, 2);
      },
    );
  }

  testWidgets('dispose discards a paused backlog and an idle batch', (
    tester,
  ) async {
    final service = create(
      base.copyWith(
        chapterCount: 2,
        enableIdlePreload: true,
        idleDelaySeconds: 4,
      ),
    );
    final started = Completer<void>();
    final release = Completer<void>();
    cache.pause = () async {
      if (cache.requests.length == 1) started.complete();
      await release.future;
    };
    final reading = service.triggerPreload(book, 0, chapters: rows);
    await started.future;
    network.status = ConnectivityResult.mobile;
    release.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(service.statistics.pendingTasks, 1);
    service.dispose();
    network.status = ConnectivityResult.wifi;
    await tester.pump(const Duration(seconds: 6));
    await reading;
    expect(cache.requests, [('c5', 'c4')]);
    expect(service.statistics.pendingTasks, 0);
  });

  group('reader image cache', () {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==',
    );
    // The reader's shared cache manager holds its directory for its lifetime.
    late TestEnvironment environment;
    setUpAll(() async => environment = await TestEnvironment.setup());
    tearDownAll(() async {
      await CachedNetworkImageProvider.defaultCacheManager.dispose();
      await environment.tearDown();
    });

    for (final cancel in ['switch', 'close', 'disable', 'dispose']) {
      test('a slow image disconnects on reader $cancel', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final started = Completer<void>();
        final disconnected = Completer<void>();
        final foregroundStarted = Completer<void>();
        final foregroundRelease = Completer<void>();
        final paths = <String>[];
        server.listen((request) async {
          paths.add(request.uri.path);
          if (request.uri.path == '/slow.png' && paths.length == 1) {
            final socket = await request.response.detachSocket(
              writeHeaders: false,
            );
            addTearDown(socket.destroy);
            socket.listen(
              (_) {},
              onError: (Object error) {
                // A force-closed client may send RST rather than FIN.
                expect(error, isA<SocketException>());
                expect(
                  (error as SocketException).osError?.errorCode,
                  isIn([54, 104, 10054]),
                );
              },
              onDone: disconnected.complete,
            );
            socket.write('HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nx');
            await socket.flush();
            started.complete();
          } else {
            if (request.uri.path == '/slow.png') {
              foregroundStarted.complete();
              await foregroundRelease.future;
            }
            request.response.add(
              request.uri.path == '/new.png' ? png : [1, 2, 3],
            );
            await request.response.close();
          }
        });
        final root = 'http://127.0.0.1:${server.port}';
        final service = create();
        final owner = Object();
        await HttpOverrides.runWithHttpOverrides(() async {
          final manager = CachedNetworkImageProvider.defaultCacheManager;
          addTearDown(() async {
            await manager.removeFile('$root/slow.png');
            await manager.removeFile('$root/new.png');
          });
          cache.body = '<img src="$root/slow.png">';
          final old = service.triggerPreload(
            book,
            0,
            owner: owner,
            chapters: rows,
          );
          await started.future.timeout(const Duration(seconds: 2));
          final foreground = cancel == 'close'
              ? manager.getSingleFile('$root/slow.png')
              : null;
          if (foreground != null) {
            await foregroundStarted.future.timeout(const Duration(seconds: 2));
          }
          switch (cancel) {
            case 'close':
              service.cancelReader(owner);
            case 'disable':
              service.updateConfig(base.copyWith(enabled: false));
              service.updateConfig(base);
            case 'dispose':
              service.dispose();
          }
          if (cancel != 'dispose') {
            cache.body = '<img src="$root/new.png">';
            await service
                .triggerPreload(book, 1, owner: owner, chapters: rows)
                .timeout(const Duration(seconds: 2));
            expect(paths, [
              '/slow.png',
              if (foreground != null) '/slow.png',
              '/new.png',
            ]);
            expect(service.statistics.completedTasks, 1);
            expect(service.statistics.downloadedImages, 1);
          }
          await disconnected.future.timeout(const Duration(seconds: 2));
          await old.timeout(const Duration(seconds: 2));
          expect(await manager.getFileFromCache('$root/slow.png'), isNull);
          if (foreground != null) {
            foregroundRelease.complete();
            final file = await foreground.timeout(const Duration(seconds: 2));
            expect(await file.readAsBytes(), [1, 2, 3]);
          }
        }, _LoopbackClient());
      });
    }

    test('validates image frames and honors HTTP cache policy', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final malformed = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACElEQVRub3QgemxpYlVpEfcAAAAASUVORK5CYII=',
      );
      final login = utf8.encode('<html><body>Sign in</body></html>');
      server.listen((request) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/login':
            response.headers.contentType = ContentType.html;
            response.add(login);
          case '/spoof':
            response.statusCode = HttpStatus.accepted;
            response.headers.contentType = ContentType('image', 'png');
            response.add(login);
          case '/malformed':
            response.headers.contentType = ContentType('image', 'png');
            response.add(malformed);
          case '/no-store':
            response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
            response.add(png);
          case '/no-cache':
            response.headers.set(
              HttpHeaders.cacheControlHeader,
              'no-cache, max-age=3600',
            );
            response.headers.set(HttpHeaders.etagHeader, '"validate-me"');
            response.add(png);
          case '/generic':
            response.statusCode = HttpStatus.accepted;
            response.headers.contentType = ContentType.binary;
            response.headers.set(
              HttpHeaders.cacheControlHeader,
              'max-age=3600',
            );
            response.add(png);
        }
        await response.close();
      });

      final root = 'http://127.0.0.1:${server.port}';
      const rejected = ['login', 'spoof', 'malformed', 'no-store'];
      cache.body = [
        for (final path in [...rejected, 'no-cache', 'generic'])
          '<img src="$root/$path">',
      ].join();
      final service = create(base.copyWith(imageCount: 6));
      await HttpOverrides.runWithHttpOverrides(() async {
        final manager = CachedNetworkImageProvider.defaultCacheManager;
        addTearDown(() async {
          for (final path in [...rejected, 'no-cache', 'generic']) {
            await manager.removeFile('$root/$path');
          }
        });
        await service.triggerPreload(book, 0, chapters: rows);
        expect(service.statistics.totalImages, 6);
        expect(service.statistics.downloadedImages, 2);
        for (final path in rejected) {
          expect(
            await manager.getFileFromCache('$root/$path'),
            isNull,
            reason: path,
          );
        }
        final revalidate = (await manager.getFileFromCache('$root/no-cache'))!;
        expect(revalidate.validTill.isAfter(DateTime.now()), isFalse);
        // The reader can consume the generic-MIME result without refetching.
        final cached = (await manager.getFileFromCache('$root/generic'))!;
        expect(cached.validTill.isAfter(DateTime.now()), isTrue);
        expect(await cached.file.readAsBytes(), png);
      }, _LoopbackClient());
    });

    for (final problem in ['headers', 'body', 'error', 'oversized']) {
      test('aborts an image blocked by $problem and advances', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final started = Completer<void>();
        final disconnected = Completer<void>();
        server.listen((request) async {
          if (request.uri.path == '/next') {
            request.response.add(png);
            await request.response.close();
            return;
          }
          final socket = await request.response.detachSocket(
            writeHeaders: false,
          );
          addTearDown(socket.destroy);
          socket.listen(
            (_) {},
            onError: (Object error) {
              expect(error, isA<SocketException>());
            },
            onDone: disconnected.complete,
          );
          try {
            switch (problem) {
              case 'body':
                socket.write(
                  'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'
                  '1\r\na\r\n1\r\nb\r\n',
                );
              case 'error':
                socket.write(
                  'HTTP/1.1 503 Service Unavailable\r\n'
                  'Content-Length: 1000\r\n\r\nx',
                );
              case 'oversized':
                socket.write(
                  'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n',
                );
                final chunk = Uint8List(1024 * 1024);
                for (var i = 0; i < 17; i++) {
                  socket.write('100000\r\n');
                  socket.add(chunk);
                  socket.write('\r\n');
                  await socket.flush();
                }
            }
            await socket.flush();
          } on SocketException {
            // The client may close before the last oversized chunk is sent.
          } finally {
            started.complete();
          }
        });

        final root = 'http://127.0.0.1:${server.port}';
        final service = create();
        final expire = Completer<void Function()>();
        const guard = Duration(seconds: 5);
        await HttpOverrides.runWithHttpOverrides(() async {
          final manager = CachedNetworkImageProvider.defaultCacheManager;
          addTearDown(() async {
            await manager.removeFile('$root/blocked');
            await manager.removeFile('$root/next');
          });
          final preload = runZoned(
            () => service.preloadImages(['$root/blocked', '$root/next']),
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, callback) {
                if ((problem == 'headers' || problem == 'body') &&
                    duration == const Duration(seconds: 15) &&
                    !expire.isCompleted) {
                  // Fire the transfer deadline only after the server has
                  // accepted the request, without waiting 15 real seconds.
                  final timer = parent.createTimer(zone, duration, callback);
                  expire.complete(() {
                    timer.cancel();
                    zone.run(callback);
                  });
                  return timer;
                }
                return parent.createTimer(zone, duration, callback);
              },
            ),
          );
          await started.future.timeout(guard);
          if (problem == 'headers' || problem == 'body') {
            (await expire.future.timeout(guard))();
          }
          await disconnected.future.timeout(guard);
          await preload.timeout(guard);
          expect(await manager.getFileFromCache('$root/blocked'), isNull);
          final next = (await manager.getFileFromCache('$root/next'))!;
          expect(await next.file.readAsBytes(), png);
        }, _LoopbackClient());
      });
    }

    test('does not replace an image published by the foreground', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final started = Completer<void>();
      final release = Completer<void>();
      final foregroundPng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGP4DwABAQEAsTj2FAAAAABJRU5ErkJggg==',
      );
      server.listen((request) async {
        final speculative = !started.isCompleted;
        if (speculative) {
          started.complete();
          await release.future;
        }
        request.response.headers.contentType = ContentType('image', 'png');
        request.response.add(speculative ? png : foregroundPng);
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/raced.png';
      cache.body = '<img src="$url">';
      final service = create();
      const guard = Duration(seconds: 5);
      await HttpOverrides.runWithHttpOverrides(() async {
        final manager = CachedNetworkImageProvider.defaultCacheManager;
        addTearDown(() => manager.removeFile(url));
        final preload = service.triggerPreload(book, 0, chapters: rows);
        await started.future.timeout(guard);
        try {
          await manager.getSingleFile(url).timeout(guard);
        } finally {
          release.complete();
        }
        await preload.timeout(guard);
        expect(service.statistics.downloadedImages, 1);
        final cached = (await manager.getFileFromCache(url))!;
        expect(await cached.file.readAsBytes(), foregroundPng);
      }, _LoopbackClient());
    });

    test(
      'only successfully stored images count, and the reader can reuse the file',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final urls = <String>[];
        server.listen((request) async {
          urls.add(request.uri.path);
          if (request.uri.path == '/ok.png' &&
              request.headers.value('x-reader') == '1') {
            request.response.headers.contentType = ContentType('image', 'png');
            request.response.add(png);
          } else {
            request.response.statusCode = 404;
          }
          await request.response.close();
        });
        final root = 'http://127.0.0.1:${server.port}';
        cache.body =
            '''
      <img src="file:///not-a-request" />
      <img src='$root/ok.png,{"headers":{"x-reader":"1"}}'>
      <img src="$root/ok.png">
      <img src="$root/missing.png">
      <img src="$root/over-limit.png">''';
        final service = create(base.copyWith(imageCount: 2));
        await HttpOverrides.runWithHttpOverrides(() async {
          await service.triggerPreload(book, 0, chapters: rows);
          expect(urls, ['/ok.png', '/missing.png']);
          expect(service.statistics.totalImages, 2);
          expect(service.statistics.downloadedImages, 1);
          expect(service.statistics.completedTasks, 1);
          final manager = CachedNetworkImageProvider.defaultCacheManager;
          final info = await manager.getFileFromCache('$root/ok.png');
          expect(await info!.file.readAsBytes(), png);
          cache.body = '<img src="$root/ok.png">';
          await service.triggerPreload(book, 1, chapters: rows);
          expect(urls, ['/ok.png', '/missing.png']);
          expect(service.statistics.downloadedImages, 2);
          await manager.removeFile('$root/ok.png');
          service.updateConfig(base.copyWith(preloadImages: false));
          await service.triggerPreload(book, 1, chapters: rows);
          expect(urls.length, 2);
        }, _LoopbackClient());
      },
    );
  });
}
