import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/pages/source/import_export/book_source_import_export_page.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  testWidgets('pasting a single clean source imports it directly', (
    tester,
  ) async {
    final source = BookSource(
      bookSourceName: 'Clean source',
      bookSourceUrl: 'https://clean.example',
    );
    final service = _ImportService(source, writeToDatabase: false);
    final importProvider = BookSourceImportExportProvider(service: service);
    final sourceProvider = _StaticSourceProvider([source]);
    addTearDown(importProvider.dispose);
    addTearDown(sourceProvider.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BookSourceProvider>.value(
            value: sourceProvider,
          ),
          ChangeNotifierProvider<BookSourceImportExportProvider>.value(
            value: importProvider,
          ),
        ],
        child: const MaterialApp(home: BookSourceImportExportPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('book-source-import-paste')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), '{}');
    expect(service.savedSources, isEmpty);
    await tester.tap(find.text('导入书源'));
    await tester.pumpAndSettle();
    expect(service.savedSources, [source]);
    expect(find.text('导入预览'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('已导入书源'), findsWidgets);
  });

  testWidgets('导入结果显示最新候选，显式搜原词才交还对应快照', (tester) async {
    final database = DatabaseService.instance;
    final db = (await tester.runAsync(() async {
      final db = await openDatabase(inMemoryDatabasePath);
      await database.recreateSchemaForTest(db);
      await database.setTestDatabase(db);
      await BookSourceRepository().insertOrUpdateBookSources([
        BookSource(
          bookSourceName: 'Existing source',
          bookSourceUrl: 'https://existing.example',
          searchUrl: '/search?q={{key}}',
        ),
        BookSource(
          bookSourceName: 'Disabled source',
          bookSourceUrl: 'https://disabled.example',
          searchUrl: '/search?q={{key}}',
          enabled: false,
        ),
      ]);
      return db;
    }))!;
    addTearDown(() async {
      database.clearTestDatabase();
      await db.close();
    });
    final responses = <SearchCandidates?>[];
    final source = BookSource(
      bookSourceName: 'Imported source',
      bookSourceUrl: 'https://import.example',
      searchUrl: '/search?q={{key}}',
      jsLib: 'function test() {}',
      loginUrl: 'https://import.example/login',
    );
    final sourceProvider = _StaticSourceProvider([source]);
    final service = _ImportService(source);
    final importProvider = BookSourceImportExportProvider(service: service);
    final router = GoRouter(
      initialLocation: AppRouter.search,
      routes: [
        GoRoute(
          path: AppRouter.search,
          builder: (context, _) => Scaffold(
            body: Column(
              children: [
                const TextField(),
                TextButton(
                  onPressed: () async {
                    responses.add(
                      await context.push<SearchCandidates>(
                        AppRouter.sourceImportExport,
                      ),
                    );
                  },
                  child: const Text('添加书源'),
                ),
              ],
            ),
          ),
        ),
        GoRoute(
          path: AppRouter.sourceList,
          builder: (_, _) => const Scaffold(body: Text('书源管理')),
          routes: [
            GoRoute(
              path: 'import-export',
              builder: (_, _) => const BookSourceImportExportPage(
                searchOptions: BookSearchOptions.all(),
                searchKeyword: '原来的书名',
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(sourceProvider.dispose);
    addTearDown(importProvider.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BookSourceProvider>.value(
            value: sourceProvider,
          ),
          ChangeNotifierProvider<BookSourceImportExportProvider>.value(
            value: importProvider,
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '原来的书名');
    await tester.tap(find.text('添加书源'));
    await tester.pumpAndSettle();

    final paste = find.byKey(const ValueKey('book-source-import-paste'));
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), '{}');
    await tester.tap(find.text('导入书源'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('域名: import.example'), findsOneWidget);
    expect(find.text('脚本迹象'), findsOneWidget);
    expect(find.text('有登录配置'), findsOneWidget);
    expect(service.savedSources, isEmpty);
    final importSelected = find.text('导入所选书源');
    await tester.ensureVisible(importSelected);
    await tester.runAsync(() => tester.tap(importSelected));
    final search = find.text('用 2 个源搜「原来的书名」');
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (search.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(responses, isEmpty);
    expect(service.savedSources, [source]);
    expect(find.text('本次写入中符合配置 1'), findsOneWidget);
    expect(find.textContaining('已停用 1'), findsOneWidget);
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => BookSourceRepository().insertOrUpdateBookSources([
        BookSource(
          bookSourceUrl: 'https://third.example',
          bookSourceName: 'New source',
          searchUrl: '/search',
        ),
      ]),
    );
    // Tap before the debounced notification. Do not send the former queue.
    await tester.tap(search);
    await tester.pump();
    expect(responses, isEmpty);
    final refreshed = find.text('用 3 个源搜「原来的书名」');
    for (var i = 0; i < 100 && refreshed.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.ensureVisible(refreshed);
    await tester.pumpAndSettle();
    await tester.tap(refreshed);
    await tester.pumpAndSettle();
    expect(responses.single!.urls, {
      'https://third.example',
      'https://existing.example',
      source.bookSourceUrl,
    });
    expect(find.text('原来的书名'), findsOneWidget);
    expect(find.byType(BookSourceImportExportPage), findsNothing);
    await tester.tap(find.text('添加书源'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.back));
    await tester.pumpAndSettle();
    expect(responses.length, 2);
    expect(responses.last, isNull);
  });

  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  for (final (scenario, nativeResult, feedback) in [
    ('completed', 'com.apple.UIKit.activity.CopyToPasteboard', '分享成功'),
    ('dismissed', '', null),
    ('unavailable', 'dev.fluttercommunity.plus/share/unavailable', '无法确认分享结果'),
    ('platform error', null, '分享失败:'),
    ('generation error', null, '分享失败:'),
  ]) {
    testWidgets('native source share: $scenario', (tester) async {
      final source = BookSource(
        bookSourceName: 'Shareable source',
        bookSourceUrl: 'https://share.example',
      );
      final sourceProvider = _StaticSourceProvider([source]);
      final exportProvider = _RecordingExportProvider()
        ..failGeneration = scenario == 'generation error';
      addTearDown(sourceProvider.dispose);
      addTearDown(exportProvider.dispose);
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(shareChannel, (call) async {
        calls.add(call);
        if (nativeResult == null) throw PlatformException(code: 'share_error');
        return nativeResult;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<BookSourceProvider>.value(
              value: sourceProvider,
            ),
            ChangeNotifierProvider<BookSourceImportExportProvider>.value(
              value: exportProvider,
            ),
          ],
          child: const MaterialApp(
            home: BookSourceImportExportPage(initialTab: 'export'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('选择 Shareable source'), findsOneWidget);
      await tester.tap(find.text('TXT'));
      await tester.ensureVisible(find.text('全选当前'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全选当前'));
      await tester.pumpAndSettle();
      final share = find.widgetWithText(TextButton, '分享');
      await tester.ensureVisible(share);
      await tester.pumpAndSettle();
      final anchor = tester.getRect(share);
      await tester.tap(share);
      await tester.pumpAndSettle();

      if (scenario == 'generation error') {
        expect(calls, isEmpty);
      } else {
        expect(calls.single.method, 'share');
        expect(
          calls.single.arguments,
          containsPair('text', contains('地址: https://share.example')),
        );
        expect(calls.single.arguments, containsPair('originX', anchor.left));
        expect(calls.single.arguments, containsPair('originY', anchor.top));
        expect(
          calls.single.arguments,
          containsPair('originWidth', anchor.width),
        );
        expect(
          calls.single.arguments,
          containsPair('originHeight', anchor.height),
        );
      }
      expect(
        find.text('分享成功'),
        scenario == 'completed' ? findsOneWidget : findsNothing,
      );
      if (feedback == null) {
        expect(find.byType(SnackBar), findsNothing);
      } else {
        expect(find.textContaining(feedback), findsOneWidget);
      }
    });
  }

  testWidgets('short portrait export can filter, select all and save', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final sources = List.generate(
      1000,
      (index) => BookSource(
        bookSourceName: 'Test source #$index',
        bookSourceUrl: 'https://source-$index.example',
        bookSourceGroup: switch (index) {
          999 => 'Excluded group',
          0 => 'Both， EXPORT group',
          _ => 'Export group',
        },
      ),
    );
    final sourceProvider = _StaticSourceProvider(
      sources,
      extraGroupCount: 1000,
    );
    final exportProvider = _RecordingExportProvider();
    addTearDown(sourceProvider.dispose);
    addTearDown(exportProvider.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BookSourceProvider>.value(
            value: sourceProvider,
          ),
          ChangeNotifierProvider<BookSourceImportExportProvider>.value(
            value: exportProvider,
          ),
        ],
        child: const MaterialApp(
          home: BookSourceImportExportPage(initialTab: 'export'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final segments = find.byType(CupertinoSlidingSegmentedControl<int>);
    void expectSegmentContrast(String selectedLabel) {
      final control = tester.widget<CupertinoSlidingSegmentedControl<int>>(
        segments,
      );
      final label = tester.widget<Text>(
        find.descendant(of: segments, matching: find.text(selectedLabel)),
      );
      final foreground = label.style!.color!.computeLuminance();
      final background = control.thumbColor.computeLuminance();
      final contrast = foreground > background
          ? (foreground + 0.05) / (background + 0.05)
          : (background + 0.05) / (foreground + 0.05);
      expect(contrast, greaterThanOrEqualTo(4.5));
    }

    expectSegmentContrast('导出');

    Future<void> scrollTo(Finder target) async {
      for (var i = 0; i < 20 && target.hitTestable().evaluate().isEmpty; i++) {
        await tester.timedDragFrom(
          const Offset(180, 500),
          const Offset(0, -80),
          const Duration(milliseconds: 400),
        );
        await tester.pumpAndSettle();
      }
      expect(target.hitTestable(), findsOneWidget);
    }

    final format = find.widgetWithText(ChoiceChip, 'TXT');
    await scrollTo(format);
    await tester.tap(format);
    await tester.pumpAndSettle();

    final group = find.widgetWithText(FilterChip, 'Export group');
    await scrollTo(group);
    expect(find.text('Extra group #999'), findsNothing);
    final horizontalList = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    await Scrollable.ensureVisible(
      tester.element(horizontalList),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: horizontalList,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(160);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(
      tester.element(find.text('Extra group #0')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    expect(find.text('Extra group #0').hitTestable(), findsOneWidget);
    position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(group);
    await tester.pumpAndSettle();

    final selectAll = find.text('全选当前');
    await scrollTo(selectAll);
    await tester.tap(selectAll);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('已选 999 / 999 个书源'), findsOneWidget);

    final save = find.text('保存到文件');
    await scrollTo(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(exportProvider.savedSources, orderedEquals(sources.take(999)));
    expect(exportProvider.savedFormat, ExportFormat.txt);
    expect(find.text('Saved sources'), findsOneWidget);

    await scrollTo(find.text('Test source #0'));
    expect(find.text('Test source #998'), findsNothing);
    expect(tester.takeException(), isNull);

    final scrollView = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    scrollView.controller!.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expectSegmentContrast('导入');
    final urlAction = find.byKey(const ValueKey('book-source-import-paste'));
    await scrollTo(urlAction);
    await tester.tap(urlAction);
    await tester.pumpAndSettle();
    expect(find.text('导入书源'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _ImportService extends BookSourceImportExportService {
  _ImportService(this.source, {this.writeToDatabase = true})
    : super(databaseService: DatabaseService.instance);

  final BookSource source;
  final bool writeToDatabase;
  final savedSources = <BookSource>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<ImportPreviewResult> parseAndPreview(
    String content, {
    Function(String)? onProgress,
  }) async => ImportPreviewResult(
    items: [
      ImportPreviewItem(source: source, suggestedAction: ImportAction.add),
    ],
  );

  @override
  Future<ImportExportResult> applyImportDecisions(
    List<ImportPreviewItem> items, {
    Function(String)? onProgress,
  }) async {
    savedSources.addAll(items.map((item) => item.source));
    if (!writeToDatabase) {
      return ImportExportResult(success: true, message: '已导入书源');
    }
    await BookSourceRepository().insertOrUpdateBookSources(savedSources);
    return ImportExportResult(
      success: true,
      message: '已导入书源',
      totalCount: 1,
      successCount: 1,
      addedCount: 1,
      writtenSourceUrls: {source.bookSourceUrl},
    );
  }
}

class _StaticSourceProvider extends BookSourceProvider {
  _StaticSourceProvider(this.sources, {this.extraGroupCount = 0})
    : super.forTest(
        DatabaseService.instance,
        BookSourceImportExportService(
          databaseService: DatabaseService.instance,
        ),
      );

  @override
  final List<BookSource> sources;
  final int extraGroupCount;

  @override
  List<BookSource> getEnabledSources() =>
      sources.where((source) => source.enabled).toList();

  @override
  List<String> getAllGroups() => [
    'Export group',
    for (var i = 0; i < extraGroupCount; i++) 'Extra group #$i',
    'Excluded group',
  ];
}

class _RecordingExportProvider extends BookSourceImportExportProvider {
  List<BookSource>? savedSources;
  ExportFormat? savedFormat;
  bool failGeneration = false;

  @override
  Future<String> generateExportContent(
    List<BookSource> sources,
    ExportFormat format,
  ) async {
    if (failGeneration) throw StateError('cannot generate export');
    return super.generateExportContent(sources, format);
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<ImportExportResult> exportToFile(
    List<BookSource> sources,
    ExportFormat format,
  ) async {
    savedSources = sources;
    savedFormat = format;
    return ImportExportResult(success: true, message: 'Saved sources');
  }
}
