import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/providers/rss_search_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';
import '../test_utils/rss_test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late RssRepository repository;
  late RssSearchProvider provider;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await createRssTestTables(db);
      },
    );
    await dbService.setTestDatabase(testDb);
    repository = RssRepository(databaseService: dbService);
    provider = RssSearchProvider(repository: repository);

    await repository.insertOrUpdateSources([
      const RssSource(
        sourceUrl: 'https://release-rss.example/a.xml',
        sourceName: '发布源 A',
        sourceGroup: '新闻,发布',
        enabled: true,
      ),
      const RssSource(
        sourceUrl: 'https://release-rss.example/b.xml',
        sourceName: '发布源 B',
        sourceGroup: '播客',
        enabled: true,
      ),
    ]);

    await repository.insertOrUpdateArticles([
      const RssArticle(
        origin: 'https://release-rss.example/a.xml',
        link: 'https://release-rss.example/a/1',
        title: '发布测试关键字 甲',
        description: '只应在 A 源中出现',
        order: 10,
        group: '新闻',
      ),
      const RssArticle(
        origin: 'https://release-rss.example/b.xml',
        link: 'https://release-rss.example/b/1',
        title: '发布测试关键字 乙',
        description: '全局搜索应包含',
        order: 20,
        group: '播客',
      ),
      const RssArticle(
        origin: 'https://release-rss.example/b.xml',
        link: 'https://release-rss.example/b/2',
        title: '不相关文章',
        description: '不应该被关键字匹配',
        order: 30,
        group: '播客',
      ),
    ]);
  });

  tearDown(() async {
    provider.dispose();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('RSS 全局搜索和源内搜索返回正确文章并记录历史', () async {
    await provider.searchArticles('发布测试');

    expect(provider.error, isNull);
    expect(provider.isSearching, isFalse);
    expect(provider.searchResults.map((article) => article.link), [
      'https://release-rss.example/b/1',
      'https://release-rss.example/a/1',
    ]);
    expect(provider.searchHistory, ['发布测试']);

    await provider.searchBySource('发布测试', 'https://release-rss.example/a.xml');

    expect(provider.error, isNull);
    expect(provider.searchResults, hasLength(1));
    expect(
      provider.searchResults.single.origin,
      'https://release-rss.example/a.xml',
    );
    expect(provider.searchResults.single.title, '发布测试关键字 甲');
  });

  test('RSS 搜索关键词过短时清空结果且不报错', () async {
    await provider.searchArticles('发布测试');
    expect(provider.searchResults, isNotEmpty);

    await provider.searchArticles('发');

    expect(provider.error, isNull);
    expect(provider.searchResults, isEmpty);
    expect(provider.currentKeyword, isEmpty);
  });
}
