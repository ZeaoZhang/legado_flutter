import 'dart:io' as io;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/book/video/video_play_state.dart';
import 'package:legado_ios/pages/book/video/video_player_service.dart';

class _Loopback extends io.HttpOverrides {}

void main() {
  test('video chapter page sends captured option text literally', () async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final labels = <String?>[];
    server.listen((request) async {
      labels.add(request.headers.value('x-title'));
      request.response.write('<p>No video available</p>');
      await request.response.close();
    });
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final service = VideoPlayerService(httpClient: HttpClient(dio: Dio()));
      addTearDown(service.dispose);
      final book = Book(bookUrl: '$base/book', origin: base, name: 'Video');
      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: 'Fixture',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList: '-+:links',
          chapterUrl: r'$1,{"headers":{"X-Title":"$2"}}',
        ),
      );
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        index: 0,
        title: 'Video',
        url: '$base/chapter,{"headers":{"X-Title":"@js:0"}}',
      );
      await expectLater(
        service.loadAndPlay(book, chapter, source),
        throwsA(predicate((e) => e.toString().contains('未解析到可播放视频链接'))),
      );
    }, _Loopback());
    expect(labels, ['@js:0']);
  }, tags: ['js']);

  group('VideoPlayerService state management', () {
    late VideoPlayerService service;

    setUp(() {
      service = VideoPlayerService(httpClient: HttpClient(dio: Dio()));
    });

    tearDown(() {
      service.dispose();
    });

    test('setPlayMode does not throw and updates the getter', () {
      expect(
        () => service.setPlayMode(VideoPlayMode.singleLoop),
        returnsNormally,
      );
      expect(service.playMode, VideoPlayMode.singleLoop);

      service.setPlayMode(VideoPlayMode.listLoop);
      expect(service.playMode, VideoPlayMode.listLoop);
    });

    test('togglePlayMode cycles through modes without throwing', () {
      expect(service.playMode, VideoPlayMode.listEndStop);

      expect(() => service.togglePlayMode(), returnsNormally);
      expect(service.playMode, VideoPlayMode.singleLoop);

      expect(() => service.togglePlayMode(), returnsNormally);
      expect(service.playMode, VideoPlayMode.listLoop);

      expect(() => service.togglePlayMode(), returnsNormally);
      expect(service.playMode, VideoPlayMode.listEndStop);
    });

    test('setTimer with zero logs and does not throw', () {
      expect(() => service.setTimer(0), returnsNormally);
      expect(service.timerMinutes, 0);
    });

    test('setTimer with positive value updates getter and does not throw', () {
      expect(() => service.setTimer(5), returnsNormally);
      expect(service.timerMinutes, 5);
    });

    test('setTimer with negative value clamps to zero', () {
      expect(() => service.setTimer(-3), returnsNormally);
      expect(service.timerMinutes, 0);
    });

    test('setTimer cancels previous timer when called again', () {
      expect(() => service.setTimer(10), returnsNormally);
      expect(service.timerMinutes, 10);

      expect(() => service.setTimer(3), returnsNormally);
      expect(service.timerMinutes, 3);
    });

    test('dispose does not throw even without active playback', () {
      // dispose already called in tearDown — calling again should be safe
      service.dispose();
      // If we reach here without exception, the test passes
    });

    test('Async methods complete without error after dispose', () async {
      service.dispose();
      // All public async API calls should complete safely after disposal
      await expectLater(service.play(), completes);
      await expectLater(service.pause(), completes);
      await expectLater(service.stop(), completes);
      await expectLater(service.seekTo(const Duration(seconds: 10)), completes);
      await expectLater(service.togglePlayPause(), completes);
      await expectLater(service.setSpeed(1.5), completes);
      await expectLater(service.fastForward(), completes);
      await expectLater(service.rewind(), completes);
    });

    test('setPlayMode and togglePlayMode do not throw after dispose', () {
      service.dispose();
      expect(
        () => service.setPlayMode(VideoPlayMode.singleLoop),
        returnsNormally,
      );
      expect(() => service.togglePlayMode(), returnsNormally);
    });

    test('setTimer is a no-op after dispose', () {
      service.setTimer(10);
      expect(service.timerMinutes, 10);
      service.dispose();
      service.setTimer(5);
      // setTimer returns early when disposed; timerMinutes should be unchanged
      expect(service.timerMinutes, 10);
    });

    test('zero duration emits zero completion events', () async {
      final events = <void>[];
      service.completedStream.listen(events.add);

      service.emulateControllerUpdate(
        const Duration(seconds: 5),
        Duration.zero,
      );
      await Future.delayed(Duration.zero);
      expect(events.length, 0, reason: 'Zero duration must produce no events');
    });

    test('duplicate terminal updates produce exactly one event', () async {
      final events = <void>[];
      service.completedStream.listen(events.add);

      service.emulateControllerUpdate(
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      );
      await Future.delayed(Duration.zero);
      expect(events.length, 1, reason: 'First completion emits one event');

      service.emulateControllerUpdate(
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      );
      await Future.delayed(Duration.zero);
      expect(events.length, 1, reason: 'Guard prevents duplicate emission');

      service.emulateControllerUpdate(
        const Duration(seconds: 5),
        const Duration(seconds: 3),
      );
      await Future.delayed(Duration.zero);
      expect(events.length, 1, reason: 'Position > duration still guarded');
    });

    test(
      're-arm via shared seekTo helper enables second completion event',
      () async {
        final events = <void>[];
        service.completedStream.listen(events.add);

        service.emulateControllerUpdate(
          const Duration(seconds: 3),
          const Duration(seconds: 3),
        );
        await Future.delayed(Duration.zero);
        expect(events.length, 1, reason: 'First video completed');

        // Re-arm via the same production helper used by seekTo
        service.resetCompletionForSeekToTest(
          const Duration(seconds: 1),
          const Duration(seconds: 3),
        );

        service.emulateControllerUpdate(
          const Duration(seconds: 3),
          const Duration(seconds: 3),
        );
        await Future.delayed(Duration.zero);
        expect(events.length, 2, reason: 'Second completion after re-arm');
      },
    );

    test('disposed service produces zero completion events', () async {
      service.dispose();
      final events = <void>[];
      service.completedStream.listen(events.add);
      service.emulateControllerUpdate(
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      );
      await Future.delayed(Duration.zero);
      expect(events.length, 0, reason: 'No events after disposal');
    });

    test('playMode getter reflects initial and updated state', () {
      expect(service.playMode, VideoPlayMode.listEndStop);
      service.setPlayMode(VideoPlayMode.singleLoop);
      expect(service.playMode, VideoPlayMode.singleLoop);
      service.togglePlayMode();
      expect(service.playMode, VideoPlayMode.listLoop);
      service.togglePlayMode();
      expect(service.playMode, VideoPlayMode.listEndStop);
    });

    test('setPlayMode and togglePlayMode are no-ops after dispose', () {
      service.setPlayMode(VideoPlayMode.listLoop);
      expect(service.playMode, VideoPlayMode.listLoop);
      service.dispose();
      service.setPlayMode(VideoPlayMode.singleLoop);
      expect(service.playMode, VideoPlayMode.listLoop);
      service.togglePlayMode();
      expect(service.playMode, VideoPlayMode.listLoop);
    });
  });
}
