import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';

void main() {
  test('chapter content uses the cache download timeout budget', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '多页正文测试源',
    );
    final repository = _FakeBookSourceRepository(source);
    final service = _CapturingBookSourceService(repository);
    final api = BookContentApi(
      bookSourceRepository: repository,
      bookSourceService: service,
    );
    final book = Book(
      bookUrl: 'https://source.example/book/1',
      origin: source.bookSourceUrl,
      name: '多页正文测试',
    );
    final chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: 'https://source.example/book/1/chapter/1',
      title: '第一章',
      index: 0,
    );

    final content = await api.getChapterContent(book, chapter);

    expect(content, '正文');
    expect(service.receivedTimeout, BookContentApi.chapterContentTimeout);
    expect(service.receivedTimeout, const Duration(seconds: 30));
  });
}

class _FakeBookSourceRepository extends BookSourceRepository {
  _FakeBookSourceRepository(this.source);

  final BookSource source;

  @override
  Future<BookSource?> getBookSourceByUrl(String bookSourceUrl) async => source;
}

class _CapturingBookSourceService extends BookSourceService {
  _CapturingBookSourceService(super.repository);

  Duration? receivedTimeout;

  @override
  Future<String?> getChapterContent(
    BookSource source,
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    Duration timeout = const Duration(seconds: 60),
    CancelToken? cancelToken,
  }) async {
    receivedTimeout = timeout;
    return '正文';
  }
}
