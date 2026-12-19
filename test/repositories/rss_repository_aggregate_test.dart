import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/rss_read_record_key.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/rss_test_db.dart';
import '../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  final dbService = DatabaseService.instance;
  late RssRepository repository;

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) => createRssTestTables(db),
    );
    await dbService.setTestDatabase(db);
    repository = RssRepository(databaseService: dbService);
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
  });

  test('validated feed seeding is ordered and repeated subscribe keeps settings and read state', () async {
    final source = rssTestSource(url: 'https://fixture.invalid/canonical', name: 'Validated');
    final first = rssTestArticle(origin: source.sourceUrl, link: 'https://fixture.invalid/new', title: 'Latest');
    final second = rssTestArticle(origin: source.sourceUrl, link: 'https://fixture.invalid/older', title: 'Older');
    await repository.insertStandardFeed(source, [first, second], requestedUrl: 'https://fixture.invalid/feed');
    await repository.updateSource(source.copyWith(sourceName: 'My source', enabled: false));
    await repository.markArticleAsRead(origin: source.sourceUrl, link: first.link);
    final existing = await repository.insertStandardFeed(
      source, [first.copyWith(title: 'Should not replace')], requestedUrl: source.sourceUrl,
    );
    expect(existing.sourceName, 'My source');
    expect(existing.enabled, isFalse);
    final articles = await repository.getLatestArticlesWithRead(source.sourceUrl);
    expect(articles.map((article) => article.title), ['Latest', 'Older']);
    expect(articles.first.read, isTrue);
  });

  test('read key includes origin so same-link articles remain independent', () async {
    final alpha = rssTestSource(url: 'https://alpha.example/feed.xml', name: 'Alpha');
    final beta = rssTestSource(url: 'https://beta.example/feed.xml', name: 'Beta');
    await seedRssSource(db, alpha);
    await seedRssSource(db, beta);
    await seedRssArticle(db, rssTestArticle(origin: alpha.sourceUrl, link: 'https://shared.example/post', title: 'Alpha shared', order: 2));
    await seedRssArticle(db, rssTestArticle(origin: beta.sourceUrl, link: 'https://shared.example/post', title: 'Beta shared', order: 1));

    await repository.markArticleAsRead(origin: alpha.sourceUrl, link: 'https://shared.example/post');

    final alphaItems = await repository.getLatestArticlesWithRead(alpha.sourceUrl);
    final betaItems = await repository.getLatestArticlesWithRead(beta.sourceUrl);

    expect(alphaItems.single.read, isTrue);
    expect(betaItems.single.read, isFalse);
    expect(await repository.isRead(RssReadRecordKey.forArticle(alpha.sourceUrl, 'https://shared.example/post')), isTrue);
    expect(await repository.isRead(RssReadRecordKey.forArticle(beta.sourceUrl, 'https://shared.example/post')), isFalse);
  });

  test('legacy link-only read record migrates when one cached article matches', () async {
    final alpha = rssTestSource(url: 'https://alpha.example/feed.xml', name: 'Alpha');
    await seedRssSource(db, alpha);
    await seedRssArticle(db, rssTestArticle(origin: alpha.sourceUrl, link: 'https://alpha.example/post', title: 'Alpha article'));
    await seedRssReadRecord(db, record: 'https://alpha.example/post', readTime: 1234);

    // Re-apply runtime schema to trigger migration
    await dbService.setTestDatabase(db);

    final rows = await db.query('rss_read_records', orderBy: 'record ASC');
    expect(rows.single['record'], RssReadRecordKey.forArticle(alpha.sourceUrl, 'https://alpha.example/post'));
    expect(rows.single['read_time'], 1234);
  });

  test('ambiguous legacy link-only record is discarded instead of marking multiple sources read', () async {
    final alpha = rssTestSource(url: 'https://alpha.example/feed.xml', name: 'Alpha');
    final beta = rssTestSource(url: 'https://beta.example/feed.xml', name: 'Beta');
    await seedRssSource(db, alpha);
    await seedRssSource(db, beta);
    await seedRssArticle(db, rssTestArticle(origin: alpha.sourceUrl, link: 'https://shared.example/post', title: 'Alpha shared'));
    await seedRssArticle(db, rssTestArticle(origin: beta.sourceUrl, link: 'https://shared.example/post', title: 'Beta shared'));
    await seedRssReadRecord(db, record: 'https://shared.example/post', readTime: 1234);

    // Re-apply runtime schema to trigger migration
    await dbService.setTestDatabase(db);

    expect(await db.query('rss_read_records'), isEmpty);
    expect((await repository.getLatestArticlesWithRead(alpha.sourceUrl)).single.read, isFalse);
    expect((await repository.getLatestArticlesWithRead(beta.sourceUrl)).single.read, isFalse);
  });

  test('getAllLatestArticlesWithRead returns enabled source articles in order', () async {
    for (final source in mixedRssSources()) {
      await seedRssSource(db, source);
    }
    for (final article in mixedRssArticles()) {
      await seedRssArticle(db, article);
    }

    final result = await repository.getAllLatestArticlesWithRead(limit: 10, offset: 0);

    expect(result.map((article) => article.title), [
      'Alpha 共享链接',
      'Beta 共享链接',
      'Beta 未读 A',
      'Alpha 未读 B',
    ]);
    expect(result.any((article) => article.title == '禁用源文章'), isFalse);
  });

  test('getAllUnreadArticlesWithRead excludes origin-aware read records', () async {
    for (final source in mixedRssSources()) {
      await seedRssSource(db, source);
    }
    for (final article in mixedRssArticles()) {
      await seedRssArticle(db, article);
    }
    await repository.markArticleAsRead(origin: 'https://alpha.example/feed.xml', link: 'https://shared.example/post');

    final result = await repository.getAllUnreadArticlesWithRead(limit: 10, offset: 0);

    expect(result.map((article) => article.title), [
      'Beta 共享链接',
      'Beta 未读 A',
      'Alpha 未读 B',
    ]);
  });

  test('getAllStarredArticlesWithRead returns starred rows with read state', () async {
    final source = rssTestSource(url: 'https://alpha.example/feed.xml', name: 'Alpha');
    final article = rssTestArticle(origin: source.sourceUrl, link: 'https://alpha.example/a', title: 'Starred Alpha', order: 1);
    await seedRssSource(db, source);
    await seedRssArticle(db, article);
    await seedRssStar(db, article.toStar());
    await repository.markArticleAsRead(origin: article.origin, link: article.link);

    final result = await repository.getAllStarredArticlesWithRead(limit: 10, offset: 0);

    expect(result.single.title, 'Starred Alpha');
    expect(result.single.read, isTrue);
  });

  test('aggregate counts match all unread and starred scopes', () async {
    for (final source in mixedRssSources()) {
      await seedRssSource(db, source);
    }
    for (final article in mixedRssArticles()) {
      await seedRssArticle(db, article);
    }
    await seedRssStar(db, rssTestStar(origin: 'https://alpha.example/feed.xml', link: 'https://shared.example/post', title: 'Alpha 共享链接'));
    await repository.markArticleAsRead(origin: 'https://alpha.example/feed.xml', link: 'https://shared.example/post');

    expect(await repository.getAllArticleCount(), 4);
    expect(await repository.getAllUnreadArticleCount(), 3);
    expect(await repository.getAllStarredArticleCount(), 1);
  });

  test('aggregate latest supports limit and offset', () async {
    for (final source in mixedRssSources()) {
      await seedRssSource(db, source);
    }
    for (final article in mixedRssArticles()) {
      await seedRssArticle(db, article);
    }

    final result = await repository.getAllLatestArticlesWithRead(limit: 2, offset: 1);

    expect(result.map((article) => article.title), ['Beta 共享链接', 'Beta 未读 A']);
  });
}
