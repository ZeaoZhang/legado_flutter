@Tags(['network', 'integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';

const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

class _AllowRealHttpOverrides extends HttpOverrides {}

BookSource _buildMinYuanSource() {
  return BookSource(
    bookSourceUrl: 'https://min-yuan.com',
    bookSourceName: '小原文学网',
    bookSourceGroup: 'AI生成',
    bookSourceType: 0,
    enabled: true,
    enabledExplore: false,
    searchUrl: 'https://min-yuan.com/',
    ruleSearch: SearchRule(
      bookList: '@css:div.content ul li',
      name: 'a@text',
      author: 'i@text',
      bookUrl: 'a@href',
    ),
    ruleBookInfo: BookInfoRule(
      name: '@css:#info h1@text',
      author: '@css:[property=og:novel:author]@content',
      kind: '@css:[property=og:novel:category]@content',
      intro: '@css:#intro p@text',
      coverUrl: '@css:#fmimg img@data-original',
      lastChapter: '@css:#info a[rel=chapter]@text',
    ),
    ruleToc: TocRule(
      chapterList: '@css:#newlist dd',
      chapterName: 'a@text',
      chapterUrl: 'a@href',
    ),
    ruleContent: ContentRule(
      content: '@css:#booktxt@text',
      nextContentUrl: '@css:a[rel=next]@href',
    ),
  );
}

void main() {
  if (!_runLiveTests) return;

  HttpOverrides.global = _AllowRealHttpOverrides();
  TestWidgetsFlutterBinding.ensureInitialized();

  final source = _buildMinYuanSource();
  final engine = BookSourceEngine(httpClient: HttpClient());

  test(
    'manual min-yuan source can search and read content',
    () async {
      final searchResults = await engine.searchBooks(
        source,
        '斗破',
        timeout: const Duration(seconds: 20),
      );

      expect(searchResults, isNotEmpty);

      final targetBook = searchResults.firstWhere(
        (book) => book.name.contains('斗破'),
        orElse: () => searchResults.first,
      );

      final bookInfo = await engine.getBookInfo(source, targetBook.bookUrl);
      expect(bookInfo.name, isNotEmpty);

      final chapters = await engine.getBookChapters(source, bookInfo);
      expect(chapters, isNotEmpty);

      final firstChapter = chapters.first;
      expect(firstChapter.url, isNotEmpty);
      expect(
        firstChapter.url.contains('/1.html') ||
            firstChapter.url.contains('.html'),
        isTrue,
      );

      final content = await engine.getChapterContent(
        source,
        firstChapter,
        book: bookInfo,
      );

      expect(content, isNotEmpty);
      expect(content, isNot(contains('正在转码中')));
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
