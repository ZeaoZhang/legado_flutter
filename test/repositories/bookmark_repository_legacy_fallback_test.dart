import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

import '../test_utils/test_environment.dart';

void main() {
  late TestEnvironment environment;
  late DatabaseService databaseService;
  late BookRepository bookRepository;
  late BookmarkRepository bookmarkRepository;

  const bookUrl = 'http://api.basusan.com/novel/bD0vz6?isSearch=1';

  setUp(() async {
    environment = await TestEnvironment.setup();
    databaseService = DatabaseService.instance;
    bookRepository = BookRepository(databaseService: databaseService);
    bookmarkRepository = BookmarkRepository(databaseService: databaseService);

    final db = await databaseService.database;
    await db.delete('bookmarks');
    await db.delete('books');

    await bookRepository.insertOrUpdateBook(
      Book(
        bookUrl: bookUrl,
        origin: 'http://api.basusan.com#',
        originName: '顶点小说-发现',
        name: '帝皇在上',
        author: '滚不开',
      ),
    );
  });

  tearDown(() async {
    final db = await databaseService.database;
    await db.delete('bookmarks');
    await db.delete('books');
    await environment.tearDown();
  });

  test(
    'legacy bookmark without book_url can be queried and deleted by book url',
    () async {
      final legacyBookmark = Bookmark.create(
        bookUrl: null,
        bookName: '帝皇在上',
        bookAuthor: '滚不开',
        chapterIndex: 2,
        chapterPos: 7654,
        chapterName: '第3章 烂地好起家',
        bookText: 'legacy row',
        content: 'legacy-null-bookurl-proof',
      );

      await bookmarkRepository.insertBookmark(legacyBookmark);

      final queried = await bookmarkRepository.getByBookUrl(bookUrl);
      expect(queried, hasLength(1));
      expect(queried.first.bookUrl, isNull);
      expect(queried.first.chapterPos, 7654);
      expect(queried.first.content, 'legacy-null-bookurl-proof');

      final deletedCount = await bookmarkRepository.deleteByPosition(
        bookUrl,
        2,
        7654,
      );
      expect(deletedCount, 1);

      final remaining = await bookmarkRepository.getByBookUrl(bookUrl);
      expect(remaining, isEmpty);
    },
  );
}
