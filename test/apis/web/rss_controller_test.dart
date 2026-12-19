import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_controllers/rss_controller.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  final dbService = DatabaseService.instance;

  setUp(() async {
    db = await openDatabase(inMemoryDatabasePath, version: 1, onCreate: (db, version) => createRssTestTables(db));
    await dbService.setTestDatabase(db);
    final source = rssTestSource(url: 'https://alpha.example/feed.xml', name: 'Alpha');
    await seedRssSource(db, source);
    await seedRssArticle(db, rssTestArticle(origin: source.sourceUrl, link: 'https://alpha.example/a', title: 'Alpha A'));
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
  });

  test('markAsRead requires origin and writes composite read key', () async {
    final repository = RssRepository(databaseService: dbService);
    final controller = RssWebController(databaseService: dbService, rssRepository: repository);

    final response = await controller.markAsRead(jsonEncode({
      'origin': 'https://alpha.example/feed.xml',
      'link': 'https://alpha.example/a',
    }));

    expect(response.data?['origin'], 'https://alpha.example/feed.xml');
    expect(response.data?['link'], 'https://alpha.example/a');
    expect((await repository.getLatestArticlesWithRead('https://alpha.example/feed.xml')).single.read, isTrue);
  });

  test('markAsRead resolves link-only to a unique article and writes composite read key', () async {
    final repository = RssRepository(databaseService: dbService);
    final controller = RssWebController(databaseService: dbService, rssRepository: repository);

    final response = await controller.markAsRead(jsonEncode({
      'link': 'https://alpha.example/a',
    }));

    expect(response.data?['origin'], 'https://alpha.example/feed.xml');
    expect(response.data?['link'], 'https://alpha.example/a');
    expect((await repository.getLatestArticlesWithRead('https://alpha.example/feed.xml')).single.read, isTrue);
  });

  test('markAsRead rejects link-only when multiple articles share the same link', () async {
    final otherSource = rssTestSource(url: 'https://beta.example/feed.xml', name: 'Beta');
    await seedRssSource(db, otherSource);
    await seedRssArticle(db, rssTestArticle(
      origin: otherSource.sourceUrl,
      link: 'https://alpha.example/a',
      title: 'Beta copy of Alpha A',
    ));
    final controller = RssWebController(databaseService: dbService, rssRepository: RssRepository(databaseService: dbService));

    await expectLater(
      controller.markAsRead(jsonEncode({'link': 'https://alpha.example/a'})),
      throwsA(isA<ApiError>().having((error) => error.message, 'message', contains('消歧'))),
    );
  });

  test('markAsRead returns not-found for link-only when no article matches', () async {
    final controller = RssWebController(databaseService: dbService, rssRepository: RssRepository(databaseService: dbService));

    await expectLater(
      controller.markAsRead(jsonEncode({'link': 'https://nonexistent.example/x'})),
      throwsA(isA<ApiError>().having((error) => error.errorCode, 'code', ApiErrorCode.notFound)),
    );
  });

  test('markAsRead rejects malformed and non-object payloads as bad requests', () async {
    final controller = RssWebController(databaseService: dbService, rssRepository: RssRepository(databaseService: dbService));

    await expectLater(
      controller.markAsRead('{not-json'),
      throwsA(isA<ApiError>().having((error) => error.errorCode, 'code', ApiErrorCode.badRequest)),
    );
    await expectLater(
      controller.markAsRead(jsonEncode(['https://alpha.example/a'])),
      throwsA(isA<ApiError>().having((error) => error.errorCode, 'code', ApiErrorCode.badRequest)),
    );
  });
}
