import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/providers/search_content_provider.dart';
import 'package:legado_ios/services/search/search_content_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PartialReader extends Fake implements ReadBookProvider {
  @override
  final chapters = List.generate(
    4,
    (i) => BookChapter(bookUrl: 'https://source.example/book', url: '$i', title: '章$i', index: i),
  );

  @override
  Future<String?> readChapterForSearch(BookChapter chapter) async =>
      chapter.index.isEven ? '前文关键词后文' : null;

  @override
  void clearSearchTextCache() {}
}

class _InFlightReader extends Fake implements ReadBookProvider {
  @override
  final chapters = List.generate(
    2,
    (i) => BookChapter(
      bookUrl: 'https://source.example/book',
      url: '$i',
      title: '章$i',
      index: i,
    ),
  );

  final started = Completer<void>();
  final gate = Completer<String?>();

  @override
  Future<String?> readChapterForSearch(BookChapter chapter) async {
    if (!started.isCompleted) started.complete();
    return gate.future;
  }

  @override
  void clearSearchTextCache() {}
}

class _MixedStatusReader extends Fake implements ReadBookProvider {
  @override
  final chapters = List.generate(
    3,
    (i) => BookChapter(
      bookUrl: 'local',
      url: '$i',
      title: '章$i',
      index: i,
    ),
  );

  @override
  Future<String?> readChapterForSearch(BookChapter chapter) async {
    return switch (chapter.index) {
      0 => '前文关键词后文',
      1 => throw StateError('无法读取'),
      _ => null,
    };
  }

  @override
  void clearSearchTextCache() {}
}

class _DenseLastReader extends Fake implements ReadBookProvider {
  @override
  final chapters = [
    BookChapter(bookUrl: 'local', url: '0', title: '密集章', index: 0),
  ];

  @override
  Future<String?> readChapterForSearch(BookChapter chapter) async =>
      '关键词，' * 200;

  @override
  void clearSearchTextCache() {}
}

class _Reader extends Fake implements ReadBookProvider {
  @override
  final chapters = List.generate(
    40,
    (i) => BookChapter(bookUrl: 'local', url: '$i', title: '章$i', index: i),
  );
  final text = '甲。乙。' * 250;
  @override
  Future<String?> readChapterForSearch(BookChapter chapter) async => text;

  @override
  void clearSearchTextCache() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final book = Book(bookUrl: 'local');
  test('最后一个密集章节中途取消不报告已搜索全部', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = SearchContentProvider();
    addTearDown(provider.dispose);
    final cancelled = Completer<void>();
    provider.addListener(() {
      if (provider.isSearching &&
          provider.results.length >= 2 &&
          !cancelled.isCompleted) {
        provider.cancelSearch();
        cancelled.complete();
      }
    });
    await provider.startSearch(book, '关键词', reader: _DenseLastReader());
    await cancelled.future;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(provider.results, isNotEmpty);
    expect(provider.results.length, lessThan(200));
    expect(provider.scannedChapters, 0);
    expect(provider.searchedChapters, 0);
    expect(provider.cancelledChapters, 1);
    expect(provider.searchCoverageSummary, '已搜索 0/1 章，已取消，1 章未搜索');
    expect(provider.searchCoverageSummary, isNot(contains('已搜索 1/1')));
  });

  test('高频词遍历所有章节，保留最后一批结果与跳转位置', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = SearchContentProvider();
    addTearDown(provider.dispose);
    final done = Completer<void>();
    var updates = 0;
    provider.addListener(() {
      updates++;
      if (!provider.isSearching && !done.isCompleted) done.complete();
    });
    await provider.startSearch(book, '。', reader: _Reader());
    await done.future;
    expect(
      provider.searchStatistics,
      '在 40 章找到 20000 处匹配（已搜索 40/40 章）',
    );
    expect(provider.results.last.chapterIndex, 39);
    expect(provider.results.last.position, 999);
    expect(provider.results.last.resultIndex, 499);
    expect(updates, lessThan(500));
  });
  test('在线书籍只统计有缓存正文的章节，并显示搜索范围', () async {
    SharedPreferences.setMockInitialValues({});
    final online = Book(
      bookUrl: 'https://source.example/book',
      origin: 'https://source.example',
    );
    final provider = SearchContentProvider();
    addTearDown(provider.dispose);
    final done = Completer<void>();
    provider.addListener(() {
      if (!provider.isSearching && done.isCompleted == false) done.complete();
    });
    await provider.startSearch(online, '关键词', reader: _PartialReader());
    await done.future;
    expect(provider.searchScopeDescription, contains('在线书籍仅搜索已缓存章节'));
    expect(provider.searchedChapters, 2);
    expect(provider.unavailableChapters, 2);
    expect(provider.totalChapters, 4);
    expect(
      provider.searchStatistics,
      '在 2 章找到 2 处匹配（已搜索 2/4 章，2 章未缓存未参与搜索）',
    );

    final empty = SearchContentProvider();
    addTearDown(empty.dispose);
    final emptyDone = Completer<void>();
    empty.addListener(() {
      if (!empty.isSearching && !emptyDone.isCompleted) emptyDone.complete();
    });
    await empty.startSearch(online, '没有命中', reader: _PartialReader());
    await emptyDone.future;
    expect(
      empty.searchStatistics,
      '已搜索 2/4 章，2 章未缓存未参与搜索，未找到匹配结果',
    );
  });

  test('读取中取消不计入扫描或未缓存', () async {
    SharedPreferences.setMockInitialValues({});
    final online = Book(
      bookUrl: 'https://source.example/book',
      origin: 'https://source.example',
    );
    final reader = _InFlightReader();
    final provider = SearchContentProvider();
    addTearDown(provider.dispose);
    await provider.startSearch(online, '关键词', reader: reader);
    await reader.started.future;
    expect(provider.isSearching, isTrue);
    provider.cancelSearch();
    expect(provider.isSearching, isFalse);

    reader.gate.complete('关键词正文');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(provider.results, isEmpty);
    expect(provider.scannedChapters, 0);
    expect(provider.searchedChapters, 0);
    expect(provider.uncachedChapters, 0);
    expect(provider.unreadableChapters, 0);
    expect(provider.cancelledChapters, 2);
    expect(provider.searchCoverageSummary, '已搜索 0/2 章，已取消，2 章未搜索');
    expect(provider.searchCoverageSummary, isNot(contains('未缓存')));
  });

  test('覆盖统计区分有正文、无正文和读取失败', () async {
    SharedPreferences.setMockInitialValues({});
    final local = Book(bookUrl: 'local', origin: 'local');
    final provider = SearchContentProvider();
    addTearDown(provider.dispose);
    final done = Completer<void>();
    provider.addListener(() {
      if (!provider.isSearching && !done.isCompleted) done.complete();
    });
    await provider.startSearch(local, '关键词', reader: _MixedStatusReader());
    await done.future;
    expect(provider.totalChapters, 3);
    expect(provider.scannedChapters, 3);
    expect(provider.searchedChapters, 1);
    expect(provider.uncachedChapters, 1);
    expect(provider.unreadableChapters, 1);
    expect(provider.unavailableChapters, 2);
    expect(
      provider.searchStatistics,
      '在 1 章找到 1 处匹配（已搜索 1/3 章，1 章无正文未参与搜索，1 章读取失败未参与搜索）',
    );
  });

  for (final regex in [true, false]) {
    test('同章中途取消后不再发出匹配，正则 $regex', () async {
      final reader = _Reader();
      final hits = <int>[];
      await for (final hit in SearchContentService().searchInRange(
        book,
        reader.chapters,
        regex ? '[。]' : '。',
        useRegex: regex,
        readChapter: reader.readChapterForSearch,
        cancelled: () => hits.length >= 3,
      )) {
        hits.add(hit.position);
      }
      expect(hits, [1, 3, 5]);
    });
  }
}
