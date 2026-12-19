import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final autoNext in [true, false]) {
    test(
      'reads from the visible page through chapter end (auto: $autoNext)',
      () async {
        final (reader, engine) = await _open(autoNext);
        addTearDown(reader.dispose);
        expect(reader.currentPages.length, greaterThan(2));
        reader.jumpToPage(1);
        final expected = reader.currentPages
            .skip(1)
            .expand((page) => page.lines)
            .where((line) => !line.isTitle && !line.isEmptyLine)
            .map((line) => line.text)
            .toList();
        await reader.playAloud();
        for (var i = 0; i < expected.length; i++) {
          await _flush();
          expect(reader.currentChapterIndex, 0);
          expect(engine.spoken[i], expected[i]);
          engine.pending[i].complete(1);
        }
        expect(reader.currentPage, same(reader.currentPages.last));
        await _flush();
        expect(reader.currentChapterIndex, autoNext ? 1 : 0);
        expect(
          reader.readAloudState,
          autoNext ? ReadAloudState.playing : ReadAloudState.stopped,
        );
        expect(engine.spoken.length, expected.length + (autoNext ? 1 : 0));
        expect(engine.rate, 0.75);
      },
    );
  }

  test(
    'pause replays the interrupted line and stop discards late completion',
    () async {
      final (reader, engine) = await _open(true);
      addTearDown(reader.dispose);
      await reader.playAloud();
      await _flush();
      await reader.pauseAloud();
      engine.pending.first.complete(1);
      await _flush();
      expect(reader.readAloudState, ReadAloudState.paused);
      await reader.playAloud();
      await _flush();
      expect(engine.spoken, [engine.spoken.first, engine.spoken.first]);
      await reader.stopAloud();
      engine.pending.last.complete(1);
      await _flush();
      expect(reader.readAloudState, ReadAloudState.stopped);
      expect(reader.currentChapterIndex, 0);
      expect(engine.spoken, hasLength(2));
    },
  );

  test(
    'repagination preserves playback and a manual chapter jump cancels it',
    () async {
      final (reader, engine) = await _open(true);
      addTearDown(reader.dispose);
      await reader.playAloud();
      await _flush();
      await reader.onPageSizeChanged(const Size(270, 180));
      engine.pending.first.complete(1);
      await _flush();
      expect(reader.readAloudState, ReadAloudState.playing);
      expect(engine.spoken, hasLength(2));
      await reader.jumpToChapter(1);
      engine.pending.last.complete(1);
      await _flush();
      expect(reader.readAloudState, ReadAloudState.stopped);
      expect(reader.currentChapterIndex, 1);
      expect(engine.spoken, hasLength(2));
    },
  );
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

Future<(ReadBookProvider, _Speech)> _open(bool autoNext) async {
  SharedPreferences.setMockInitialValues({
    'tts_auto_play_next': autoNext,
    'tts_speech_rate': 0.75,
  });
  final engine = _Speech();
  final reader = ReadBookProvider(
    readingStatsRepository: _Stats(),
    effectiveReplaceService: EffectiveReplaceService.instance,
    bookmarkService: _Bookmarks(),
    configService: ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    ),
    brightnessService: _Brightness(),
    ttsService: TTSService(flutterTts: engine),
    readingService: _Book(),
  );
  await reader.openBook(
    Book(bookUrl: 'book://tts'),
    pageSize: const Size(220, 160),
  );
  return (reader, engine);
}

class _Book extends BookReadingService {
  Book? book;
  int index = 0;
  @override
  Book? get currentBook => book;
  @override
  int get currentChapterIndex => index;
  @override
  List<BookChapter> get chapters => List.generate(
    2,
    (i) => BookChapter(
      bookUrl: 'book://tts',
      index: i,
      url: 'book://tts/$i',
      title: 'Chapter $i',
    ),
  );
  @override
  BookChapter get currentChapter => chapters[index];
  @override
  String get currentChapterContent =>
      List.generate(18, (i) => 'Chapter $index, passage $i.').join('\n');
  @override
  bool get currentChapterHasBody => true;
  @override
  Future<void> openBook(
    Book next, {
    ReadConfig? config,
    bool sourceChanged = false,
  }) async {
    book = next;
  }

  @override
  Future<bool> nextChapter() async {
    index++;
    return true;
  }

  @override
  Future<void> jumpToChapter(int chapterIndex) async {
    index = chapterIndex;
  }

  @override
  int reserveNavigationRevision() => ++_revision;
  int _revision = 0;
  @override
  Future<void> saveProgress({
    required int chapterIndex,
    required int chapterPos,
    String? chapterTitle,
    bool isLifecycleSave = false,
    int? navigationRevision,
  }) async {}
}

class _Stats extends Fake implements ReadingStatsRepository {
  @override
  Future<ReadingStats?> getReadingStats(String bookUrl) async => null;
  @override
  Future<void> saveReadingStats(ReadingStats stats) async {}
}

class _Bookmarks extends Fake implements BookmarkService {}

class _Brightness extends Fake implements BrightnessControlService {
  @override
  Future<double> getCurrentBrightness() async => 0.5;
  @override
  Future<bool> hasApplicationBrightness() async => false;
  @override
  Future<void> resetBrightness() async {}
}

class _Speech extends Fake implements FlutterTts {
  final spoken = <String>[];
  final pending = <Completer<int>>[];
  double? rate;
  @override
  Future<dynamic> awaitSpeakCompletion(bool awaitCompletion) async => 1;
  @override
  Future<dynamic> setSpeechRate(double value) async {
    rate = value;
    return 1;
  }

  @override
  Future<dynamic> setPitch(double pitch) async => 1;
  @override
  Future<dynamic> setVolume(double volume) async => 1;
  @override
  Future<dynamic> clearVoice() async => 1;
  @override
  Future<dynamic> setLanguage(String language) async => 1;
  @override
  void setProgressHandler(ProgressHandler callback) {}
  @override
  Future<dynamic> stop() async => 1;
  @override
  Future<dynamic> speak(String text, {bool focus = false}) {
    spoken.add(text);
    final result = Completer<int>();
    pending.add(result);
    return result.future;
  }
}
