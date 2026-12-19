import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_controllers/book_controller.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

class _TocService extends BookSourceService {
  _TocService(super.bookSourceRepository);
  List<BookChapter> result = const [];

  @override
  Future<List<BookChapter>> getChapterList(
    BookSource source,
    Book book, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) async => result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('刷新返回空目录保留旧记录，成功后按新目录定位，倒序不把最末项当最新', () async {
    final environment = await TestEnvironment.setup();
    addTearDown(environment.tearDown);
    final database = DatabaseService.instance;
    final db = await openDatabase(inMemoryDatabasePath);
    addTearDown(() async {
      database.clearTestDatabase();
      await db.close();
    });
    await database.recreateSchemaForTest(db);
    await database.setTestDatabase(db);
    final books = BookRepository(databaseService: database);
    final chapters = ChapterRepository(databaseService: database);
    final sources = BookSourceRepository(databaseService: database);
    final source = BookSource(
      bookSourceUrl: 'https://example.invalid',
      bookSourceName: '测试',
    );
    await sources.insertOrUpdateBookSource(source);
    final book = Book(
      bookUrl: 'https://example.invalid/book',
      name: '书',
      origin: source.bookSourceUrl,
      durChapterTitle: '第2章',
      durChapterIndex: 1,
      totalChapterNum: 2,
    );
    await books.insertOrUpdateBook(book);
    BookChapter entry(int i, int n) =>
        BookChapter(bookUrl: book.bookUrl, url: '/$n', title: '第$n章', index: i);
    await chapters.insertOrUpdateChapters([entry(0, 1), entry(1, 2)]);
    final service = _TocService(sources);
    final api = BookWebController(
      databaseService: database,
      bookSourceService: service,
    );
    final params = {'bookUrl': book.bookUrl};
    await expectLater(api.refreshToc(params), throwsA(isA<ApiError>()));
    expect(
      (await chapters.getChaptersByBookUrl(book.bookUrl)).map((c) => c.url),
      ['/1', '/2'],
    );
    service.result = [entry(0, 4), entry(1, 3), entry(2, 2), entry(3, 1)];
    final result = await api.refreshToc(params);
    expect(result.data?['totalChapterNum'], 4);
    final saved = await books.getBookByUrl(book.bookUrl);
    expect(saved?.durChapterIndex, 2);
    expect(saved?.durChapterTitle, '第2章');
    expect(saved?.latestChapterTitle, '第4章');
    expect(
      (await chapters.getChaptersByBookUrl(book.bookUrl)).map((c) => c.url),
      ['/4', '/3', '/2', '/1'],
    );
  });
}
