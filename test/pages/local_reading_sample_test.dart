import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/welcome/local_reading_sample.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  test('原创示例可从持久文件离线阅读，重复打开保留原书进度', () async {
    final originalPaths = PathProviderPlatform.instance;
    final environment = await TestEnvironment.setup(
      separateApplicationSupport: true,
    );
    addTearDown(() async {
      PathProviderPlatform.instance = originalPaths;
      await environment.tearDown();
    });
    final db = await openDatabase(inMemoryDatabasePath, version: 1);
    final service = DatabaseService.instance;
    addTearDown(() async {
      service.clearTestDatabase();
      await db.close();
    });
    await service.recreateSchemaForTest(db);
    await service.setTestDatabase(db);
    final books = BookRepository(databaseService: service);
    final chapters = ChapterRepository(databaseService: service);
    final parser = TxtParser();

    final sample = LocalReadingSample(books, chapters, parser);
    final opened = await Future.wait([sample.open(), sample.open()]);
    final book = opened.first;
    expect(LocalReadingSample.isSample(book), isTrue);
    expect(
      LocalReadingSample.isSample(book.copyWith(origin: 'other')),
      isFalse,
    );
    expect(opened.last.bookUrl, book.bookUrl);
    final file = await FileService().resolveBookFile(book.bookUrl);
    expect(file.path, startsWith(environment.supportDir.path));
    final toc = await chapters.getChaptersByBookUrl(book.bookUrl);
    expect(toc.length, 2);
    expect(
      await parser.getChapterContent(file, toc.first, charset: book.charset),
      contains('纸船贴着石阶转了个弯'),
    );
    await books.insertOrUpdateBook(book.copyWith(durChapterIndex: 1));
    final reopened = await LocalReadingSample(books, chapters, parser).open();
    expect(reopened.bookUrl, book.bookUrl);
    expect(reopened.durChapterIndex, 1);
    expect(await books.getBookCount(), 1);
  });
}
