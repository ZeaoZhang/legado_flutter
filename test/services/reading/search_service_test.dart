import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/reading/search_result.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/services/reading/search_service.dart';

void main() {
  group('SearchService searchInChapter', () {
    test(
      'finds matches with context, result numbers, and page indexes',
      () async {
        final content = 'One apple page. APPLE second page. pineapple ending.';
        final service = SearchService();

        final results = await service.searchInChapter(
          content: content,
          chapter: _chapter(index: 2, title: 'Fruit'),
          pages: _pagesFor(content, splitAt: 24),
          query: 'apple',
        );

        expect(results, hasLength(3));
        expect(
          results.map((result) => result.matchedText),
          equals(['apple', 'APPLE', 'apple']),
        );
        expect(results.map((result) => result.resultNumber), equals([1, 2, 3]));
        expect(results.map((result) => result.pageIndex), equals([0, 0, 1]));
        expect(results.first.chapterIndex, 2);
        expect(results.first.chapterTitle, 'Fruit');
        expect(results.first.context, contains('One apple page'));
      },
    );

    test('honors caseSensitive and wholeWord options', () async {
      final content = 'One apple page. APPLE second page. pineapple ending.';
      final service = SearchService();
      final chapter = _chapter(index: 0, title: 'Options');
      final pages = _pagesFor(content, splitAt: content.length);

      final caseSensitive = await service.searchInChapter(
        content: content,
        chapter: chapter,
        pages: pages,
        query: 'apple',
        caseSensitive: true,
      );
      expect(
        caseSensitive.map((result) => result.matchedText),
        equals(['apple', 'apple']),
      );

      final wholeWord = await service.searchInChapter(
        content: content,
        chapter: chapter,
        pages: pages,
        query: 'apple',
        wholeWord: true,
      );
      expect(
        wholeWord.map((result) => result.matchedText),
        equals(['apple', 'APPLE']),
      );
    });

    test('returns empty results for empty content or query', () async {
      final service = SearchService();

      expect(
        await service.searchInChapter(
          content: 'chapter text',
          chapter: _chapter(index: 0, title: 'Empty query'),
          pages: const <TextPage>[],
          query: '',
        ),
        isEmpty,
      );
      expect(
        await service.searchInChapter(
          content: '',
          chapter: _chapter(index: 0, title: 'Empty content'),
          pages: const <TextPage>[],
          query: 'text',
        ),
        isEmpty,
      );
    });
  });

  group('SearchService searchInChapters', () {
    test('caps results at maxResults and renumbers across chapters', () async {
      final service = SearchService();
      final first = 'hit hit hit';
      final second = 'hit again';

      final results = await service.searchInChapters(
        contents: [first, second],
        chapters: [
          _chapter(index: 0, title: 'First'),
          _chapter(index: 1, title: 'Second'),
        ],
        pagesList: [
          _pagesFor(first, splitAt: first.length),
          _pagesFor(second, splitAt: second.length),
        ],
        query: 'hit',
        maxResults: 2,
      );

      expect(results, hasLength(2));
      expect(results.map((result) => result.resultNumber), equals([1, 2]));
      expect(
        results.map((result) => result.chapterTitle),
        equals(['First', 'First']),
      );
    });

    test('stops at the shortest input list', () async {
      final service = SearchService();

      final results = await service.searchInChapters(
        contents: ['first hit', 'second hit'],
        chapters: [_chapter(index: 0, title: 'Only chapter')],
        pagesList: [
          _pagesFor('first hit', splitAt: 'first hit'.length),
          _pagesFor('second hit', splitAt: 'second hit'.length),
        ],
        query: 'hit',
        maxResults: 0,
      );

      expect(results, hasLength(1));
      expect(results.single.chapterTitle, 'Only chapter');
    });
  });

  group('SearchSession', () {
    test('navigates current result bounds and preserves flags in copyWith', () {
      final results = [
        _result(number: 1, start: 1, end: 4),
        _result(number: 2, start: 8, end: 11),
      ];
      final session = SearchSession(
        query: 'hit',
        results: results,
        caseSensitive: true,
        wholeWord: true,
      );

      expect(session.currentResult, results.first);
      expect(session.positionDescription, '1/2');
      expect(session.isFirst, isTrue);
      expect(session.moveToPrevious(), isFalse);

      expect(session.moveToNext(), isTrue);
      expect(session.currentResult, results.last);
      expect(session.positionDescription, '2/2');
      expect(session.isLast, isTrue);
      expect(session.moveToNext(), isFalse);

      expect(session.jumpTo(0), isTrue);
      expect(session.jumpTo(9), isFalse);

      final copied = session.copyWith(currentIndex: 1);
      expect(copied.query, 'hit');
      expect(copied.results, same(results));
      expect(copied.currentIndex, 1);
      expect(copied.caseSensitive, isTrue);
      expect(copied.wholeWord, isTrue);
      expect(copied.startTime, session.startTime);
    });
  });
}

BookChapter _chapter({required int index, required String title}) {
  return BookChapter(
    bookUrl: 'book-url',
    url: 'chapter-$index',
    title: title,
    index: index,
  );
}

List<TextPage> _pagesFor(String content, {required int splitAt}) {
  final firstEnd = (splitAt - 1).clamp(0, content.length - 1);
  return [
    _page(index: 0, totalPages: 2, start: 0, end: firstEnd),
    _page(
      index: 1,
      totalPages: 2,
      start: firstEnd + 1,
      end: content.length - 1,
    ),
  ];
}

TextPage _page({
  required int index,
  required int totalPages,
  required int start,
  required int end,
}) {
  return TextPage(
    lines: const [],
    title: 'Page ${index + 1}',
    pageIndex: index,
    totalPages: totalPages,
    chapterIndex: 0,
    chapterTitle: 'Chapter',
    width: 320,
    height: 480,
    textStart: start,
    textEnd: end,
  );
}

SearchResult _result({
  required int number,
  required int start,
  required int end,
}) {
  return SearchResult(
    query: 'hit',
    chapterIndex: 0,
    chapterTitle: 'Chapter',
    pageIndex: 0,
    startIndex: start,
    endIndex: end,
    matchedText: 'hit',
    context: 'context',
    resultNumber: number,
  );
}
