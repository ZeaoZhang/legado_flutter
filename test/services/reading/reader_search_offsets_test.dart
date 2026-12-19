import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/search_result.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart'
    hide SearchResult;
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/search/search_content_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/utils/chapter_text_formatter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate;

import '../../test_utils/test_environment.dart';

class _RulesReplaceService extends Fake implements EffectiveReplaceService {
  final List<ReplaceRule> rules = [
    ReplaceRule(
      id: 1,
      name: '长度变化替换',
      pattern: '旧词',
      replacement: '非常长的替换词',
      isRegex: false,
    ),
    ReplaceRule(
      id: 2,
      name: '清除缩进后由分页兜底',
      pattern: r'^　+',
      replacement: '',
      isRegex: true,
    ),
  ];

  @override
  Future<List<ReplaceRule>> getEffectiveRules({
    String? bookUrl,
    int? chapterIndex,
    required String bookName,
    required String bookAuthor,
  }) async => rules;

  @override
  String applyReplaceRules(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) {
    var result = content;
    for (final rule in rules) {
      result = rule.replace(result, isTitle: isTitle);
    }
    return result;
  }

  @override
  String prepareDisplayContent(String content, List<ReplaceRule> rules) =>
      ChapterTextFormatter.ensureFirstParagraphIndent(
        applyReplaceRules(content, rules),
      );
}

class _CountingFile implements File {
  _CountingFile(this.inner);
  final File inner;
  int fullReads = 0;

  @override
  String get path => inner.path;

  @override
  Future<int> length() => inner.length();

  @override
  Future<FileStat> stat() => inner.stat();

  @override
  Stream<List<int>> openRead([int? start, int? end]) => inner.openRead(start, end);

  @override
  Future<Uint8List> readAsBytes() async {
    fullReads++;
    return inner.readAsBytes();
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) {
    fullReads++;
    return inner.readAsString(encoding: encoding);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBrightness implements BrightnessControlService {
  @override
  Future<void> applyPreset(BrightnessPreset preset) async {}

  @override
  Future<double> getCurrentBrightness() async => 0.5;

  @override
  Future<double> getSystemBrightness() async => 0.5;

  @override
  Future<bool> hasApplicationBrightness() async => false;

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<void> setBrightness(double brightness) async {}

  @override
  Future<void> smoothSetBrightness(
    double targetBrightness, {
    Duration? duration,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment env;
  final databaseService = DatabaseService.instance;

  setUp(() async {
    env = await TestEnvironment.setup(separateApplicationSupport: true);
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
    );
    addTearDown(() async {
      await BookReadingService.waitForProgressWrites();
      databaseService.clearTestDatabase();
      await db.close();
      await env.tearDown();
    });
    await databaseService.recreateSchemaForTest(db);
    await databaseService.setTestDatabase(db);
  });

  test('搜索偏移、分页与跨章跳转使用同一最终文本坐标', () async {
    final file = File('${env.tempDir.path}/search_offsets.txt');
    final filler = List.filled(200, '这是用于分页的普通正文段落内容。').join();
    await file.writeAsString(
      '第一章 开始\n'
      '旧词$filler目标词结尾。\n'
      '第二章 继续\n'
      '旧词开头，目标词出现在第二章。$filler\n'
      '第三章 收尾\n'
      '普通内容。\n',
    );
    final book = Book(
      bookUrl: file.path,
      origin: 'local',
      name: '偏移测试',
      author: '作者',
      charset: 'utf-8',
    );
    await BookRepository(
      databaseService: databaseService,
    ).insertOrUpdateBook(book);
    final rules = _RulesReplaceService();
    final reading = BookReadingService(
      bookRepository: BookRepository(databaseService: databaseService),
      effectiveReplaceService: rules,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final provider = ReadBookProvider(
      readingStatsRepository: ReadingStatsRepository(
        databaseService: databaseService,
      ),
      effectiveReplaceService: rules,
      bookmarkService: BookmarkService(
        bookmarkRepository: BookmarkRepository(
          databaseService: databaseService,
        ),
      ),
      configService: ReadConfigManager(sharedPreferences: prefs),
      brightnessService: _FakeBrightness(),
      ttsService: TTSService(),
      readingService: reading,
    );
    addTearDown(() async {
      provider.dispose();
      await reading.finishPreloading();
    });
    await provider.openBook(book, pageSize: const Size(360, 520));
    expect(provider.errorMessage, isNull);
    expect(provider.currentChapterIndex, 0);
    final initialPage = provider.currentPageIndex;

    // 章节正文原始名称/首段缩进与分页一致，命中偏移指向最终文本。
    final chapter0 = provider.currentChapter!;
    final searchable0 = await reading.readChapterForSearch(chapter0);
    expect(searchable0, isNotNull);
    expect(searchable0, startsWith(ChapterTextFormatter.defaultIndent));
    expect(searchable0, isNot(contains('旧词')));
    expect(searchable0, contains('非常长的替换词'));

    final pages0 = await TextPageFactory(
      provider.readConfig,
      rules,
    ).createPages(
      chapter0,
      provider.currentChapterContent!,
      const Size(360, 520),
    );
    expect(pages0.length, greaterThan(1));
    final inlineHits = await provider.search('目标词');
    expect(inlineHits, hasLength(1));
    final inlineHit = inlineHits.single;
    expect(
      searchable0!.substring(
        inlineHit.charIndexInChapter,
        inlineHit.charIndexInChapter + '目标词'.length,
      ),
      '目标词',
    );
    final pageForHit = pages0.firstWhere(
      (page) =>
          page.textStart <= inlineHit.charIndexInChapter &&
          page.textEnd >= inlineHit.charIndexInChapter,
    );
    expect(pageForHit.pageIndex, greaterThan(0));
    expect(
      pageForHit.lines.any(
        (line) =>
            !line.isTitle &&
            line.lineStart <= inlineHit.charIndexInChapter &&
            line.lineEnd >= inlineHit.charIndexInChapter,
      ),
      isTrue,
    );
    // 只读搜索不改变当前页与进度。
    expect(provider.currentPageIndex, initialPage);
    expect(provider.currentChapterIndex, 0);

    // 搜全书：当前章与非当前章都返回最终显示坐标。
    final hits = await SearchContentService()
        .searchInRange(
          book,
          reading.chapters,
          '目标词',
          readChapter: reading.readChapterForSearch,
        )
        .toList();
    expect(hits.map((hit) => hit.chapterIndex), [0, 1]);
    for (final hit in hits) {
      final content = await reading.readChapterForSearch(
        reading.chapters[hit.chapterIndex],
      );
      expect(
        content!.substring(hit.position, hit.position + '目标词'.length),
        '目标词',
      );
    }
    final crossChapter = hits.last;
    await provider.jumpToSearchResult(
      SearchResult(
        chapterIndex: crossChapter.chapterIndex,
        chapterTitle: crossChapter.chapterTitle,
        charIndexInChapter: crossChapter.position,
        keyword: crossChapter.keyword,
        snippet: crossChapter.context,
      ),
      pageSize: const Size(360, 520),
    );
    expect(provider.currentChapterIndex, 1);
    expect(provider.highlightedSearchResult, isNotNull);
    final current = provider.currentPage!;
    expect(current.chapterIndex, 1);
    expect(
      current.textStart <= crossChapter.position &&
          current.textEnd >= crossChapter.position,
      isTrue,
    );
    await BookReadingService.waitForProgressWrites();
    final saved = await BookRepository(
      databaseService: databaseService,
    ).getBookByUrl(book.bookUrl);
    expect(saved!.durChapterIndex, 1);
    expect(saved.durChapterPos, current.textStart);
    // 重新读取章节内容仍与已有进度坐标一致。
    expect(
      current.lines.any(
        (line) =>
            !line.isTitle &&
            line.lineStart <= crossChapter.position &&
            line.lineEnd >= crossChapter.position,
      ),
      isTrue,
    );
  });

  test('取消发生在路径解析期间时旧偏移缓存不复活', () async {
    final file = File('${env.tempDir.path}/path_cancel.txt');
    const source =
        '第一章：开始\n　　旧版甲。\n第二章：继续\n　　旧版乙。\n第三章：收尾\n　　旧版丙。\n';
    await file.writeAsString(source, encoding: utf8);
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final all = List<BookChapter>.of(chapters);
    all[1] = chapters[1].copyWith(
      start: source.indexOf('第二章：继续'),
      end: source.indexOf('第三章：收尾'),
    );
    final counting = _CountingFile(file);
    final started = Completer<void>();
    final gate = Completer<void>();
    var delay = true;
    Future<File> resolveBookFile(String bookUrl) async {
      if (delay) {
        if (!started.isCompleted) started.complete();
        await gate.future;
      }
      return counting;
    }

    final book = Book(
      bookUrl: file.path,
      origin: 'local',
      name: '路径取消',
      author: '作者',
      charset: 'utf-8',
      durChapterIndex: 0,
    );
    final reading = BookReadingService(
      bookRepository: BookRepository(databaseService: databaseService),
      effectiveReplaceService: _RulesReplaceService(),
      resolveBookFile: resolveBookFile,
      txtParser: parser,
    );
    reading.adoptSource(book, all, '', isCurrentChapterCached: false);
    final firstFuture = reading.readChapterForSearch(all[1]);
    await started.future;
    reading.clearSearchTextCache();
    gate.complete();
    final first = await firstFuture;
    expect(first, contains('旧版乙'));
    expect(counting.fullReads, 1);

    delay = false;
    final second = await reading.readChapterForSearch(all[1]);
    expect(second, contains('旧版乙'));
    expect(counting.fullReads, 2);
    await reading.finishPreloading();
  });

  test('无正文卷标题占位不参与搜索与覆盖计数', () async {
    final file = File('${env.tempDir.path}/volume_title.txt');
    await file.writeAsString(
      '第一卷 起始卷\n第一章 开始\n　　目标词正文。\n第二章 继续\n　　普通内容。\n',
    );
    final chapters = await TxtParser().parseChapters(file);
    expect(chapters, hasLength(3));
    expect(chapters.first.isVolume, isTrue);
    final book = Book(
      bookUrl: file.path,
      origin: 'local',
      name: '卷测试',
      author: '作者',
      charset: 'utf-8',
      durChapterIndex: 0,
    );
    final reading = BookReadingService(
      bookRepository: BookRepository(databaseService: databaseService),
      effectiveReplaceService: _RulesReplaceService(),
    );
    reading.adoptSource(book, chapters, '', isCurrentChapterCached: false);
    await reading.loadChapter(0, cancelToken: CancelToken());
    expect(reading.currentChapterHasBody, isFalse);
    expect(await reading.readChapterForSearch(chapters[0]), isNull);
    expect(await reading.readChapterForSearch(chapters[1]), contains('目标词'));

    final statuses = <SearchChapterReadStatus>[];
    final hits = await SearchContentService()
        .searchInRange(
          book,
          reading.chapters,
          '目标词',
          readChapter: reading.readChapterForSearch,
          onChapterResult: (_, status) => statuses.add(status),
        )
        .toList();
    expect(hits.map((hit) => hit.chapterIndex), [1]);
    expect(statuses, [
      SearchChapterReadStatus.empty,
      SearchChapterReadStatus.content,
      SearchChapterReadStatus.content,
    ]);
    await reading.finishPreloading();
  });

  test('TXT 解析出的本地章节范围与搜索读取一致', () async {
    final file = File('${env.tempDir.path}/search_ranges.txt');
    await file.writeAsString(
      '第一章 开始\n第一段。\n第二章 继续\n第二段目标。\n',
    );
    final chapters = await TxtParser().parseChapters(file);
    expect(chapters, hasLength(2));
    expect(chapters.last.start, isNotNull);
    expect(chapters.last.start! < chapters.last.end!, isTrue);
  });
}
