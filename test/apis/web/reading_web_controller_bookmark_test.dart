import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_controllers/reading_controller.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

import '../../test_utils/test_environment.dart';

void main() {
  late TestEnvironment environment;
  late DatabaseService databaseService;
  late ReadingWebController controller;

  const bookUrl = 'http://api.basusan.com/novel/bD0vz6?isSearch=1';

  setUp(() async {
    environment = await TestEnvironment.setup();
    databaseService = DatabaseService.instance;
    controller = ReadingWebController(databaseService: databaseService);

    final db = await databaseService.database;
    await db.delete('bookmarks');
    await db.delete('book_chapters');
    await db.delete('books');

    final bookRepository = BookRepository(databaseService: databaseService);
    final chapterRepository = ChapterRepository(
      databaseService: databaseService,
    );

    await bookRepository.insertOrUpdateBook(
      Book(
        bookUrl: bookUrl,
        tocUrl: 'http://api.basusan.com/novel/bD0vz6/chapters',
        origin: 'http://api.basusan.com#',
        originName: '顶点小说-发现',
        name: '帝皇在上',
        author: '滚不开',
        totalChapterNum: 517,
      ),
    );

    await chapterRepository.insertOrUpdateChapter(
      BookChapter(
        bookUrl: bookUrl,
        url: 'http://api.guxinge.com/743/743261/25919.json',
        title: '第2章 分封',
        index: 1,
      ),
    );
  });

  tearDown(() async {
    final db = await databaseService.database;
    await db.delete('bookmarks');
    await db.delete('book_chapters');
    await db.delete('books');
    await environment.tearDown();
  });

  test('add, query, and delete bookmark via web controller', () async {
    final addResponse = await controller.addBookmark(
      jsonEncode({
        'bookUrl': bookUrl,
        'chapterIndex': 1,
        'chapterPos': 123,
        'content': 'web bookmark',
      }),
    );

    expect(addResponse.isSuccess, isTrue);
    expect(addResponse.data?['chapterIndex'], 1);
    expect(addResponse.data?['chapterPos'], 123);

    final listResponse = await controller.getBookmarks({'bookUrl': bookUrl});
    expect(listResponse.isSuccess, isTrue);
    expect(listResponse.data, hasLength(1));
    expect(listResponse.data!.first['bookUrl'], bookUrl);
    expect(listResponse.data!.first['chapterIndex'], 1);
    expect(listResponse.data!.first['chapterPos'], 123);
    expect(listResponse.data!.first['chapterName'], '第2章 分封');

    final deleteResponse = await controller.deleteBookmark(
      jsonEncode({'bookUrl': bookUrl, 'chapterIndex': 1, 'chapterPos': 123}),
    );
    expect(deleteResponse.isSuccess, isTrue);

    final emptyResponse = await controller.getBookmarks({'bookUrl': bookUrl});
    expect(emptyResponse.isSuccess, isTrue);
    expect(emptyResponse.data, isEmpty);
  });
}
