import 'package:dio/dio.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:mockito/mockito.dart';

class _SourceChangeMock extends Mock {
  Future<T> call<T>(Invocation invocation, T sample) =>
      super.noSuchMethod(invocation, returnValue: Future<T>.value(sample)) as Future<T>;

  Future<void> callVoid(Invocation invocation) => super.noSuchMethod(
    invocation,
    returnValue: Future<void>.value(),
    returnValueForMissingStub: Future<void>.value(),
  ) as Future<void>;
}

class MockBookRepository extends _SourceChangeMock implements BookRepository {
  @override
  Future<Book?> getBookByUrl(String? bookUrl) =>
      call<Book?>(Invocation.method(#getBookByUrl, [bookUrl]), null);

  @override
  Future<bool> commitSourceChange(Book? oldBook, Book? newBook,
      List<BookChapter>? chapters, ChapterRepository? repository, bool? inBookshelf, {
      bool Function()? canCommit,
  }) => call(Invocation.method(#commitSourceChange,
          [oldBook, newBook, chapters, repository, inBookshelf],
          {#canCommit: canCommit}), true);

  @override
  Future<void> insertOrUpdateBook(Book? book) =>
      callVoid(Invocation.method(#insertOrUpdateBook, [book]));

  @override
  Future<int> deleteBook(String? bookUrl) =>
      call(Invocation.method(#deleteBook, [bookUrl]), 0);
}

class MockBookSourceRepository extends _SourceChangeMock implements BookSourceRepository {
  @override
  Future<BookSource?> getBookSourceByUrl(String? url) =>
      call<BookSource?>(Invocation.method(#getBookSourceByUrl, [url]), null);
}

class MockChapterRepository extends _SourceChangeMock implements ChapterRepository {
  @override
  Future<List<BookChapter>> getChaptersByBookUrl(String? bookUrl, {String? orderBy}) =>
      call(Invocation.method(#getChaptersByBookUrl, [bookUrl], {#orderBy: orderBy}), const <BookChapter>[]);

  @override
  Future<int> getChapterCount(String? bookUrl) =>
      call(Invocation.method(#getChapterCount, [bookUrl]), 0);

  @override
  Future<int> deleteChaptersByBookUrl(String? bookUrl) =>
      call(Invocation.method(#deleteChaptersByBookUrl, [bookUrl]), 0);

  @override
  Future<void> insertOrUpdateChapters(List<BookChapter>? chapters) =>
      callVoid(Invocation.method(#insertOrUpdateChapters, [chapters]));
}

class MockChapterCacheRepository extends _SourceChangeMock implements ChapterCacheRepository {
  @override
  Future<int> deleteAllBookCacheFiles(String? bookUrl) =>
      call(Invocation.method(#deleteAllBookCacheFiles, [bookUrl]), 0);

  @override
  Future<String?> readOnlineChapter(Book? book, BookChapter? chapter) =>
      call<String?>(Invocation.method(#readOnlineChapter, [book, chapter]), null);

  @override
  Future<void> writeOnlineChapter(Book? book, BookChapter? chapter, String? body) =>
      callVoid(Invocation.method(#writeOnlineChapter, [book, chapter, body]));
}

class MockBookSourceService extends _SourceChangeMock implements BookSourceService {
  @override
  Future<List<BookSource>> getEnabledSources() =>
      call(Invocation.method(#getEnabledSources, []), const <BookSource>[]);

  @override
  Future<List<SearchBook>> searchBook(BookSource? source, String? name, {
    String? author, Duration? timeout = const Duration(seconds: 30),
    CancelToken? cancelToken, int? maxResults = 0, int? page = 1, String? searchId,
  }) => call(Invocation.method(#searchBook, [source, name], {
    #author: author, #timeout: timeout, #cancelToken: cancelToken,
    #maxResults: maxResults, #page: page, #searchId: searchId,
  }), const <SearchBook>[]);

  @override
  Future<Book?> getBookInfo(BookSource? source, String? bookUrl, {
    Duration? timeout = const Duration(seconds: 5), CancelToken? cancelToken,
  }) => call<Book?>(Invocation.method(#getBookInfo, [source, bookUrl], {
    #timeout: timeout, #cancelToken: cancelToken,
  }), null);

  @override
  Future<List<BookChapter>> getChapterList(BookSource? source, Book? book, {
    Duration? timeout = const Duration(seconds: 30), CancelToken? cancelToken,
  }) => call(Invocation.method(#getChapterList, [source, book], {
    #timeout: timeout, #cancelToken: cancelToken,
  }), const <BookChapter>[]);

  @override
  Future<({String? content, void Function()? saveVariables})> probeChapterContent(
    BookSource? source, Book? book, BookChapter? chapter, {
    String? nextChapterUrl, required Duration? timeout,
  }) => call<({String? content, void Function()? saveVariables})>(
    Invocation.method(#probeChapterContent, [source, book, chapter], {
      #nextChapterUrl: nextChapterUrl, #timeout: timeout,
    }),
    (content: null, saveVariables: null),
  );
}
