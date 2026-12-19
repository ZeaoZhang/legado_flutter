import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/source_change_mocks.dart';
import '../../test_utils/test_environment.dart';

void main() {
  testWidgets('书架已收藏图书：阅读器保存进度后可换源且定位至同一章', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const oldUrl = 'https://original.example/book';
    const targetUrl = 'https://replacement.example/book';
    const chapterTitle = '第1章 出发';
    const targetBody = '替换书源正文，阅读器应在同一章节继续阅读。';
    final oldSource = BookSource(
      bookSourceUrl: 'https://original.example',
      bookSourceName: '原书源',
    );
    final targetSource = BookSource(
      bookSourceUrl: 'https://replacement.example',
      bookSourceName: '新书源',
    );
    final oldBook = Book(
      bookUrl: oldUrl,
      origin: oldSource.bookSourceUrl,
      originName: oldSource.bookSourceName,
      name: '测试图书',
      author: '测试作者',
      durChapterTitle: chapterTitle,
      durChapterTime: 1,
      totalChapterNum: 1,
    );
    final oldChapter = BookChapter(
      bookUrl: oldUrl,
      url: '$oldUrl/1',
      title: chapterTitle,
      index: 0,
    );

    final database = DatabaseService.instance;
    final books = BookRepository(databaseService: database);
    final chapters = ChapterRepository(databaseService: database);
    final cache = ChapterCacheRepository(databaseService: database);
    late ReadBookProvider reader;

    final sources = MockBookSourceRepository();
    when(
      sources.getBookSourceByUrl(oldSource.bookSourceUrl),
    ).thenAnswer((_) async => oldSource);
    when(
      sources.getBookSourceByUrl(targetSource.bookSourceUrl),
    ).thenAnswer((_) async => targetSource);
    final service = MockBookSourceService();
    when(service.getEnabledSources()).thenAnswer((_) async => [targetSource]);
    when(
      service.searchBook(
        targetSource,
        oldBook.name,
        author: anyNamed('author'),
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
        maxResults: anyNamed('maxResults'),
        page: anyNamed('page'),
        searchId: anyNamed('searchId'),
      ),
    ).thenAnswer(
      (_) async => [
        SearchBook(
          bookUrl: targetUrl,
          name: oldBook.name,
          author: oldBook.author,
          origin: targetSource.bookSourceUrl,
          originName: targetSource.bookSourceName,
        ),
      ],
    );
    when(
      service.getBookInfo(
        targetSource,
        targetUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer(
      (_) async => Book(
        bookUrl: targetUrl,
        tocUrl: '$targetUrl/toc',
        origin: targetSource.bookSourceUrl,
        originName: targetSource.bookSourceName,
        name: oldBook.name,
        author: oldBook.author,
      ),
    );
    when(
      service.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer(
      (_) async => [
        BookChapter(
          bookUrl: targetUrl,
          url: '$targetUrl/preface',
          title: '序章',
          index: 0,
        ),
        BookChapter(
          bookUrl: targetUrl,
          url: '$targetUrl/1',
          title: chapterTitle,
          index: 1,
        ),
      ],
    );
    when(
      service.probeChapterContent(
        targetSource,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer((_) async => (content: targetBody, saveVariables: null));

    final sourceChange = ChangeSourceProvider(
      bookRepository: books,
      bookSourceRepository: sources,
      chapterRepository: chapters,
      chapterCacheRepository: cache,
      bookSourceService: service,
    );
    addTearDown(sourceChange.dispose);

    await tester.runAsync(() async {
      final environment = await TestEnvironment.setup();
      final db = await openDatabase(
        inMemoryDatabasePath,
        singleInstance: false,
      );
      await database.recreateSchemaForTest(db);
      await database.setTestDatabase(db);
      addTearDown(() async {
        database.clearTestDatabase();
        await db.close();
        await environment.tearDown();
      });
      await books.insertOrUpdateBook(oldBook);
      await chapters.insertOrUpdateChapters([oldChapter]);
      await cache.writeOnlineChapter(
        oldBook,
        oldChapter,
        '原书正文字数足够，先正常进入阅读器后打开换源面板。',
      );
      final prefs = await SharedPreferences.getInstance();
      reader = ReadBookProvider(
        readingStatsRepository: ReadingStatsRepository(
          databaseService: database,
        ),
        effectiveReplaceService: EffectiveReplaceService.instance,
        bookmarkService: BookmarkService(
          bookmarkRepository: BookmarkRepository(databaseService: database),
        ),
        configService: ReadConfigManager(sharedPreferences: prefs),
        brightnessService: ScreenBrightnessControlService(),
        ttsService: TTSService(),
        readingService: BookReadingService(
          bookRepository: books,
          bookSourceRepository: sources,
          bookSourceService: service,
        ),
      );
      addTearDown(() async {
        reader.dispose();
        await BookReadingService.waitForProgressWrites();
      });
      await reader.openBook(oldBook, pageSize: const Size(390, 720));
    });
    expect(reader.errorMessage, isNull);
    expect(reader.currentChapter?.title, chapterTitle);

    Book? activated;
    reader.toggleMenu();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: reader),
          ChangeNotifierProvider.value(value: sourceChange),
          Provider<FontLoaderService>(create: (_) => FontLoaderService()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                ReaderMenuWidget(
                  onClose: () {},
                  onShowChapterList: () {},
                  onConfigChanged: (_) {},
                  onAddBookmark: () {},
                  onSourceLogin: () async {},
                  onReaderSourceChanged: (book) => activated = book,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Future<void> pumpUntil(bool Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!condition() && DateTime.now().isBefore(deadline)) {
        // FFI SQLite/file I/O completes on the real clock, not widget time.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('reader-menu-action-change-source')),
    );
    await pumpUntil(() => find.text('新书源').hitTestable().evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('新书源'), findsOneWidget);
    final before = await tester.runAsync(() => books.getBookByUrl(oldUrl));

    await tester.tap(find.text('新书源'));
    await pumpUntil(
      () => find.text('确认切换').hitTestable().evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('目录第 2 项 · 第1章 出发'), findsOneWidget);
    final flushed = await tester.runAsync(() => books.getBookByUrl(oldUrl));
    expect(flushed!.durChapterTime, greaterThan(before!.durChapterTime));

    await tester.tap(find.text('确认切换'));
    await pumpUntil(
      () => activated != null || sourceChange.errorMessage != null,
    );
    expect(sourceChange.errorMessage, isNull);
    expect(activated?.bookUrl, targetUrl);
    expect(reader.currentChapter?.title, chapterTitle);
    expect(reader.currentChapterIndex, 1);
    expect(reader.currentChapterContent, contains(targetBody));
    await tester.runAsync(() async {
      expect(await books.getBookByUrl(oldUrl), isNull);
      expect((await books.getBookByUrl(targetUrl))?.durChapterIndex, 1);
      expect(await chapters.getChaptersByBookUrl(oldUrl), isEmpty);
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
