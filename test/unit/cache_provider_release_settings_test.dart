import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('缓存并发数限制在 1 到 10', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('cache.max_concurrent', -1);
    final provider = CacheProvider(databaseService: dbService);
    addTearDown(provider.dispose);
    await provider.initialize();
    expect(provider.maxConcurrent, 1);

    await provider.setMaxConcurrent(11);
    expect(provider.maxConcurrent, 10);
    expect(prefs.getInt('cache.max_concurrent'), 10);
  });

  test('缓存设置保存后新 Provider 可恢复', () async {
    final provider = CacheProvider(databaseService: dbService);
    addTearDown(provider.dispose);
    await provider.initialize();
    expect(provider.maxConcurrent, 3);

    await provider.setMaxConcurrent(6);
    provider.setAutoCleanEnabled(true);
    provider.setAutoClearDays(14);
    provider.setCacheSizeLimit(1000);

    // Settings are saved asynchronously through SharedPreferences.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final reloaded = CacheProvider(databaseService: dbService);
    addTearDown(reloaded.dispose);
    await reloaded.initialize();

    expect(reloaded.maxConcurrent, 6);
    expect(reloaded.autoCleanEnabled, isTrue);
    expect(reloaded.autoClearDays, 14);
    expect(reloaded.cacheSizeLimit, 1000);
  });
}
