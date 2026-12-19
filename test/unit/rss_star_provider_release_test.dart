import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late RssStarProvider provider;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE rss_stars (
            origin TEXT NOT NULL,
            link TEXT NOT NULL,
            sort TEXT NOT NULL DEFAULT '',
            title TEXT NOT NULL DEFAULT '',
            star_time INTEGER NOT NULL,
            pub_date TEXT,
            description TEXT,
            content TEXT,
            image TEXT,
            group_name TEXT NOT NULL DEFAULT '默认分组',
            variable TEXT,
            PRIMARY KEY (origin, link)
          )
        ''');
      },
    );
    await dbService.setTestDatabase(testDb);
    provider = RssStarProvider(
      repository: RssStarRepository(databaseService: dbService),
    );
  });

  tearDown(() async {
    provider.dispose();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('RSS 文章收藏和取消收藏会更新 Provider 与数据库状态', () async {
    const article = RssArticle(
      origin: 'https://release-rss.example/feed.xml',
      link: 'https://release-rss.example/articles/1',
      title: '发布测试 RSS 文章',
      description: '发布测试摘要',
      content: '<p>发布测试正文</p>',
      group: '发布测试',
    );

    final starred = await provider.toggleStar(article);

    expect(starred, isTrue);
    expect(await provider.isStarred(article.origin, article.link), isTrue);
    expect(provider.stars, hasLength(1));
    expect(provider.stars.single.title, article.title);
    expect(
      Sqflite.firstIntValue(
        await testDb.rawQuery('SELECT COUNT(*) FROM rss_stars'),
      ),
      1,
    );

    final unstarred = await provider.toggleStar(article);

    expect(unstarred, isFalse);
    expect(await provider.isStarred(article.origin, article.link), isFalse);
    expect(provider.stars, isEmpty);
    expect(
      Sqflite.firstIntValue(
        await testDb.rawQuery('SELECT COUNT(*) FROM rss_stars'),
      ),
      0,
    );
  });

  test('fresh provider hydrates persisted stars without explicit loadStars call', () async {
    await testDb.insert('rss_stars', {
      'origin': 'https://example.com/feed',
      'link': 'https://example.com/post/1',
      'sort': '',
      'title': 'Hydration Test Article',
      'star_time': 2000,
      'pub_date': '2026-07-13T10:00:00+08:00',
      'description': '<p>Hydration test</p>',
      'content': '<p>Hydration content</p>',
      'image': '',
      'group_name': '默认分组',
      'variable': '',
    });
    final freshProvider = RssStarProvider(
      repository: RssStarRepository(databaseService: dbService),
    );
    try {
      // Provider must hydrate from database without explicit loadStars call
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(freshProvider.stars, hasLength(1));
      expect(freshProvider.stars.single.title, 'Hydration Test Article');
      expect(freshProvider.starredKeys, contains('https://example.com/feed@https://example.com/post/1'));
    } finally {
      freshProvider.dispose();
    }
  });
}
