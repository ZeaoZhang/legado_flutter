import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/login_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final DatabaseService dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE cookies (
            url TEXT PRIMARY KEY,
            cookie TEXT NOT NULL DEFAULT '',
            updated_at INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('initLogin falls back to loginUrl when loginUi is empty', () async {
    final provider = LoginProvider();
    final source = BookSource(
      bookSourceUrl: 'https://www.linovel.net',
      bookSourceName: '轻之文库（优++）',
      loginUrl: 'https://www.linovel.net/',
      loginUi: '',
    );

    await provider.initLogin(source);

    expect(provider.loginUi, isNotNull);
    expect(provider.loginUi!.isWebView, isTrue);
    expect(provider.loginUi!.webviewUrl, 'https://www.linovel.net/');
    expect(provider.isLoggedIn, isFalse);
  });
}
