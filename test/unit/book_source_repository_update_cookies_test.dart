import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  late Database testDb;
  late DatabaseService dbService;
  late BookSourceRepository repository;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        // 注意：故意不创建 book_sources.cookies 列，用于回归验证
        await db.execute('''
          CREATE TABLE book_sources (
            book_source_url TEXT PRIMARY KEY,
            book_source_name TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE cookies (
            url TEXT PRIMARY KEY,
            cookie TEXT NOT NULL DEFAULT '',
            updated_at INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );

    dbService = DatabaseService.instance;
    await dbService.setTestDatabase(testDb);
    repository = BookSourceRepository(databaseService: dbService);

    await testDb.insert('book_sources', <String, Object?>{
      'book_source_url': 'https://www.kuimh.com',
      'book_source_name': '测试书源',
    });
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('updateCookies 应写入 cookies 表并兼容无 cookies 列的 book_sources', () async {
    final savedCount = await repository.updateCookies(
      'https://www.kuimh.com',
      'PHPSESSID=test123; nav_switch=b',
    );

    expect(savedCount, greaterThan(0));

    final rows = await testDb.query('cookies', orderBy: 'url ASC');
    final savedUrls = rows.map((row) => row['url'] as String).toSet();

    expect(savedUrls.contains('https://www.kuimh.com'), isTrue);
    expect(savedUrls.contains('https://kuimh.com/'), isFalse);
    expect(savedUrls.contains('https://www.kuimh.com/'), isFalse);
    expect(savedUrls.contains('https://m.kuimh.com/'), isFalse);
  });
}
