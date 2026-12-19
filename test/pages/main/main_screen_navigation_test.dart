import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/pages/bookshelf/bookshelf_main_page.dart';
import 'package:legado_ios/pages/main/main_screen.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/widgets/intent_handler.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.recreateSchemaForTest(testDb);
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  testWidgets('MainScreen rebuild keeps the previously selected RSS tab', (
    tester,
  ) async {
    final appProvider = AppProvider();
    final bookshelfProvider = BookshelfProvider(databaseService: dbService);
    final bookGroupProvider = _NoopBookGroupProvider(dbService);
    final rssManagementProvider = _NoopRSSManagementProvider(dbService);

    addTearDown(() {
      rssManagementProvider.dispose();
      bookGroupProvider.dispose();
      bookshelfProvider.dispose();
      appProvider.dispose();
    });

    await tester.pumpWidget(
      _buildHarness(
        appProvider: appProvider,
        bookshelfProvider: bookshelfProvider,
        bookGroupProvider: bookGroupProvider,
        rssManagementProvider: rssManagementProvider,
        shellKey: const ValueKey('first-main-shell'),
      ),
    );
    await tester.pump();

    expect(_tabBar(tester).currentIndex, 0);
    final bar = _tabBar(tester);
    for (final color in [bar.activeColor!, bar.inactiveColor]) {
      expect(
        ReaderChromePalette.contrastRatio(color, bar.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
    }
    final label = find.descendant(
      of: find.byType(CupertinoTabBar),
      matching: find.text('书架'),
    );
    expect(
      DefaultTextStyle.of(tester.element(label)).style.fontSize,
      greaterThanOrEqualTo(11),
    );
    expect(tester.getSemantics(label).label, '书架');

    await tester.tap(find.text('订阅'));
    await tester.pump();

    expect(_tabBar(tester).currentIndex, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    await tester.pumpWidget(
      _buildHarness(
        appProvider: appProvider,
        bookshelfProvider: bookshelfProvider,
        bookGroupProvider: bookGroupProvider,
        rssManagementProvider: rssManagementProvider,
        shellKey: const ValueKey('second-main-shell'),
      ),
    );
    await tester.pump();

    expect(_tabBar(tester).currentIndex, 2);
  });

  testWidgets(
    'back and goHome update the visible tab without remounting the shelf',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(667, 375);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final app = AppProvider();
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const MainScreen())],
      );
      addTearDown(app.dispose);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppProvider>.value(value: app),
            ChangeNotifierProvider(
              create: (_) => BookshelfProvider(databaseService: dbService),
            ),
            ChangeNotifierProvider<BookGroupProvider>(
              create: (_) => _NoopBookGroupProvider(dbService),
            ),
            ChangeNotifierProvider<RSSManagementProvider>(
              create: (_) => _NoopRSSManagementProvider(dbService),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      final shelf = tester.state(find.byType(BookshelfMainPage));

      await tester.tapAt(const Offset(417, 349));
      await tester.pump();
      expect(_tabBar(tester).currentIndex, 2);
      expect(find.byType(BookshelfMainPage), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(app.currentMainTabIndex, 0);
      expect(_tabBar(tester).currentIndex, 0);
      expect(tester.state(find.byType(BookshelfMainPage)), same(shelf));

      tester.element(find.byType(MainScreen)).goHome(mainTabIndex: 2);
      await tester.pump();
      expect(app.currentMainTabIndex, 2);
      expect(_tabBar(tester).currentIndex, 2);
      expect(find.byType(BookshelfMainPage), findsNothing);
    },
  );

  testWidgets('wide sidebar and shortcuts share the compact navigation stack', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppProvider();
    final shelf = BookshelfProvider(databaseService: dbService);
    final groups = _NoopBookGroupProvider(dbService);
    final rss = _NoopRSSManagementProvider(dbService);
    addTearDown(app.dispose);
    addTearDown(shelf.dispose);
    addTearDown(groups.dispose);
    addTearDown(rss.dispose);

    final output = Platform.environment['LEGADO_DESIGN_EVIDENCE'];
    const family = 'LegadoDesignEvidence';
    if (output != null) {
      await tester.runAsync(() async {
        for (final (family, path) in [
          (family, '/System/Library/Fonts/Hiragino Sans GB.ttc'),
          (
            'packages/cupertino_icons/CupertinoIcons',
            Platform.environment['LEGADO_DESIGN_CUPERTINO_FONT'],
          ),
          (
            'MaterialIcons',
            Platform.environment['LEGADO_DESIGN_MATERIAL_FONT'],
          ),
        ]) {
          if (path == null) continue;
          final font = File(path);
          if (await font.exists()) {
            await (FontLoader(family)..addFont(
                  Future.value(ByteData.sublistView(await font.readAsBytes())),
                ))
                .load();
          }
        }
      });
    }
    final evidence = GlobalKey();
    final theme = ThemeBuilderService.buildThemeData(ThemePresets.defaultDark);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppProvider>.value(value: app),
          ChangeNotifierProvider<BookshelfProvider>.value(value: shelf),
          ChangeNotifierProvider<BookGroupProvider>.value(value: groups),
          ChangeNotifierProvider<RSSManagementProvider>.value(value: rss),
        ],
        child: MaterialApp(
          theme: output == null
              ? theme
              : theme.copyWith(
                  textTheme: theme.textTheme.apply(fontFamily: family),
                  cupertinoOverrideTheme: theme.cupertinoOverrideTheme!
                      .copyWith(
                        textTheme: CupertinoThemeData().textTheme.copyWith(
                          tabLabelTextStyle: TextStyle(fontFamily: family),
                        ),
                      ),
                ),
          builder: (context, child) => RepaintBoundary(
            key: evidence,
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
          ),
          home: const MainScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final originalShelf = tester.state(find.byType(BookshelfMainPage));
    final rssDestination = find.widgetWithText(TextButton, '订阅');
    expect(rssDestination, findsOneWidget);
    expect(tester.getTopLeft(rssDestination).dx, lessThan(20));
    expect(find.text('暂无书籍'), findsOneWidget);
    expect(find.text('从文件导入'), findsNothing);
    expect(find.text('试读《把月亮寄到下游》'), findsOneWidget);
    expect(find.text('搜书'), findsNothing);
    expect(tester.takeException(), isNull);

    if (output != null) {
      await _capture(tester, evidence, '$output/legado-desktop-dark.png');
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(app.currentMainTabIndex, 2);
    expect(find.byType(BookshelfMainPage), findsNothing);
    expect(find.text('暂无订阅'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(320, 568));
    await tester.pumpAndSettle();
    expect(_tabBar(tester).currentIndex, 2);
    expect(_tabBar(tester).preferredSize.height, greaterThan(52));
    expect(rssDestination, findsNothing);
    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(BookshelfMainPage)), same(originalShelf));
    expect(find.text('暂无书籍').hitTestable(), findsOneWidget);
    expect(find.text('试读《把月亮寄到下游》'), findsOneWidget);
    expect(find.byTooltip('搜索').hitTestable(), findsOneWidget);
    expect(find.byTooltip('更多操作').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (output != null) {
      await _capture(tester, evidence, '$output/legado-compact-dark.png');
    }
  });

  test(
    'recent book uses saved reader position, not import timestamp',
    () async {
      final repository = BookRepository(databaseService: dbService);
      await repository.insertOrUpdateBook(
        Book(
          bookUrl: 'read',
          name: 'Read',
          author: '',
          origin: 'local',
          durChapterTitle: 'First chapter',
          durChapterTime: 10,
        ),
      );
      await repository.insertOrUpdateBook(
        Book(
          bookUrl: 'imported',
          name: 'Imported',
          author: '',
          origin: 'local',
          durChapterTime: 20,
        ),
      );
      expect(
        (await repository.getRecentBooks(limit: 1)).single.bookUrl,
        'read',
      );
    },
  );

  testWidgets('external shelf and empty recent links restore the actual tab', (
    tester,
  ) async {
    final app = AppProvider();
    final links = StreamController<Uri>();
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const MainScreen())],
    );
    addTearDown(app.dispose);
    addTearDown(links.close);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppProvider>.value(value: app),
          ChangeNotifierProvider(
            create: (_) => BookshelfProvider(databaseService: dbService),
          ),
          ChangeNotifierProvider<BookGroupProvider>(
            create: (_) => _NoopBookGroupProvider(dbService),
          ),
          ChangeNotifierProvider<RSSManagementProvider>(
            create: (_) => _NoopRSSManagementProvider(dbService),
          ),
          Provider<BookRepository>.value(value: _EmptyRecentBooks()),
        ],
        child: IntentHandler(
          router: router,
          links: links.stream,
          child: MaterialApp.router(routerConfig: router),
        ),
      ),
    );
    await tester.pump();
    final shelf = tester.state(find.byType(BookshelfMainPage));
    for (final url in [
      'legado://bookshelf',
      'legado://read/last',
      'legado://read/aloud',
    ]) {
      await tester.tap(find.text('订阅'));
      await tester.pump();
      expect(_tabBar(tester).currentIndex, 2);
      links.add(Uri.parse(url));
      await tester.pumpAndSettle();
      expect(_tabBar(tester).currentIndex, 0);
      expect(tester.state(find.byType(BookshelfMainPage)), same(shelf));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('back button pops standalone bookshelf and is absent in tab', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final shelf = BookshelfProvider(databaseService: dbService);
    final groups = _NoopBookGroupProvider(dbService);
    addTearDown(shelf.dispose);
    addTearDown(groups.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: shelf),
          ChangeNotifierProvider<BookGroupProvider>.value(value: groups),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Text('Previous page')),
        ),
      ),
    );
    final navigator = navigatorKey.currentState!;
    navigator.push<void>(
      MaterialPageRoute(builder: (_) => const BookshelfMainPage()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing);

    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => const BookshelfMainPage(standalone: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(BookshelfMainPage), findsOneWidget);
    expect(
      tester
          .widget<BookshelfMainPage>(find.byType(BookshelfMainPage))
          .standalone,
      isFalse,
    );
    expect(find.byType(BackButton), findsNothing);
  });
}

Widget _buildHarness({
  required AppProvider appProvider,
  required BookshelfProvider bookshelfProvider,
  required BookGroupProvider bookGroupProvider,
  required RSSManagementProvider rssManagementProvider,
  required Key shellKey,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AppProvider>.value(value: appProvider),
      ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelfProvider),
      ChangeNotifierProvider<BookGroupProvider>.value(value: bookGroupProvider),
      ChangeNotifierProvider<RSSManagementProvider>.value(
        value: rssManagementProvider,
      ),
    ],
    child: MaterialApp(home: MainScreen(key: shellKey)),
  );
}

CupertinoTabBar _tabBar(WidgetTester tester) {
  return tester.widget<CupertinoTabBar>(find.byType(CupertinoTabBar));
}

class _EmptyRecentBooks extends Fake implements BookRepository {
  @override
  Future<List<Book>> getRecentBooks({int limit = 10}) async => [];
}

class _NoopBookGroupProvider extends BookGroupProvider {
  _NoopBookGroupProvider(DatabaseService databaseService)
    : super(databaseService: databaseService);

  @override
  Future<void> loadGroups() async {}
}

class _NoopRSSManagementProvider extends RSSManagementProvider {
  _NoopRSSManagementProvider(DatabaseService databaseService)
    : super(databaseService: databaseService);

  @override
  bool get isLoading => false;

  @override
  Future<void> initialize() async {}
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String path) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
