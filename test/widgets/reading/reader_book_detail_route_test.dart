import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const url = 'https://example.com/book?id=1&chapter=2';
  const origin = 'https://example.com/source';
  final trial = Book(
    bookUrl: TrialBookUrl.scoped(url, origin),
    name: '当前试读书',
    origin: origin,
  );
  final local = Book(bookUrl: 'file:///Books/本地书.txt', name: '当前本地书');
  final shelved = Book(bookUrl: url, name: '书架最新书名', origin: origin);

  testWidgets('在线书更多 → 书源与缓存的登录及付费入口只交给指定回调', (t) async {
    SharedPreferences.setMockInitialValues({});
    final sources = _Sources(
      BookSource(
        bookSourceUrl: origin,
        bookSourceName: '合成书源',
        loginUrl: 'https://source.invalid/never-request',
      ),
    );
    final reader = _Reader(
      shelved,
      BookmarkService(bookmarkRepository: BookmarkRepository()),
      ReadConfigManager(
        sharedPreferences: await SharedPreferences.getInstance(),
      ),
    );
    addTearDown(reader.dispose);
    int logged = 0, paid = 0;
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ReadBookProvider>.value(value: reader),
          Provider<BookSourceRepository>.value(value: sources),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReaderMenuWidget(
              onClose: () {},
              onShowChapterList: () {},
              onConfigChanged: (_) {},
              onAddBookmark: () {},
              onSourceLogin: () async {
                logged++;
              },
              showPayAction: true,
              onPayAction: () {
                paid++;
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('reader-menu-action-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('reader-more-maintenance')));
    await t.pumpAndSettle();
    await t.tap(find.text('书源登录设置'));
    await t.pumpAndSettle();
    expect((logged, paid), (1, 0));
    await t.tap(find.text('获取付费章节'));
    await t.pumpAndSettle();
    expect((logged, paid), (1, 1));
    await t.pumpWidget(const SizedBox.shrink());
    RuleJsExecutor.instance.dispose();
  });

  for (final (label, reading, stored, title, action) in [
    ('试读', trial, null, trial.name, '加入书架'),
    ('同链接不同书源', trial, shelved.copyWith(origin: 'other'), trial.name, '加入书架'),
    ('试读书已加入同源书架', trial, shelved, shelved.name, '已在书架'),
    ('本地', local, local, local.name, '已在书架'),
    ('书架', shelved.copyWith(name: '过期书名'), shelved, shelved.name, '已在书架'),
  ]) {
    testWidgets('$label 从阅读器更多打开书籍详情', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final bookmarks = BookmarkService(
        bookmarkRepository: BookmarkRepository(),
      );
      final reader = _Reader(
        reading,
        bookmarks,
        ReadConfigManager(
          sharedPreferences: await SharedPreferences.getInstance(),
        ),
      );
      final sources = _Sources();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: ReaderMenuWidget(
                onClose: () {},
                onShowChapterList: () {},
                onConfigChanged: (_) {},
                onAddBookmark: () async {},
                onSourceLogin: () async {},
              ),
            ),
          ),
          ...getBookRoutes(),
        ],
      );
      addTearDown(bookmarks.dispose);
      addTearDown(reader.dispose);
      addTearDown(router.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ReadBookProvider>.value(value: reader),
            Provider<BookRepository>.value(value: _Books(stored)),
            Provider<BookSourceRepository>.value(value: sources),
            Provider<BookSourceService>.value(
              value: BookSourceService(sources),
            ),
            Provider<ChapterRepository>.value(value: ChapterRepository()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reader-menu-action-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('书籍详情'));
      await tester.pumpAndSettle();

      expect(find.text('书籍详情'), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text(action), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ReaderMenuWidget), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      RuleJsExecutor.instance.dispose();
    });
  }
}

class _Books extends BookRepository {
  _Books(this.stored);

  final Book? stored;

  @override
  Future<Book?> getBookByUrl(String bookUrl) async =>
      stored?.bookUrl == bookUrl ? stored : null;
}

class _Sources extends BookSourceRepository {
  _Sources([this.source]);
  final BookSource? source;

  @override
  Future<BookSource?> getBookSourceByUrl(String sourceUrl) async =>
      sourceUrl == source?.bookSourceUrl ? source : null;
}

class _Reader extends ReadBookProvider {
  _Reader(this.currentBook, BookmarkService bookmarks, ReadConfigManager config)
    : super(
        readingStatsRepository: ReadingStatsRepository(),
        effectiveReplaceService: EffectiveReplaceService.instance,
        bookmarkService: bookmarks,
        configService: config,
        brightnessService: ScreenBrightnessControlService(),
        ttsService: TTSService(),
        readingService: BookReadingService(),
      );

  @override
  final Book currentBook;
}
