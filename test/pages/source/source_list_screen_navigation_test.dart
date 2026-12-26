import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/source_list_screen.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late BookSourceProvider provider;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE book_sources (
            book_source_url TEXT PRIMARY KEY,
            book_source_name TEXT NOT NULL,
            book_source_group TEXT,
            book_source_type INTEGER NOT NULL DEFAULT 0,
            book_url_pattern TEXT,
            enabled INTEGER NOT NULL DEFAULT 1,
            enabled_explore INTEGER NOT NULL DEFAULT 1,
            js_lib TEXT,
            enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
            concurrent_rate TEXT,
            weight INTEGER NOT NULL DEFAULT 0,
            respond_time INTEGER NOT NULL DEFAULT 5000,
            book_source_comment TEXT,
            custom_order INTEGER NOT NULL DEFAULT 0,
            last_update_time INTEGER NOT NULL DEFAULT 0,
            variable_comment TEXT,
            variable TEXT,
            header TEXT,
            login_url TEXT,
            login_ui TEXT,
            login_check_js TEXT,
            cover_decode_js TEXT,
            search_url TEXT,
            explore_url TEXT,
            explore_screen TEXT,
            rule_search TEXT,
            rule_explore TEXT,
            rule_book_info TEXT,
            rule_toc TEXT,
            rule_content TEXT
          )
        ''');
      },
    );
    await dbService.setTestDatabase(testDb);
    provider = BookSourceProvider.forTest(
      dbService,
      BookSourceImportExportService(databaseService: dbService),
    );
  });

  tearDown(() async {
    await provider.loadSources();
    provider.dispose();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  testWidgets('书源管理页返回按钮在 GoRouter 恢复当前路径时回到首页', (tester) async {
    late GoRouter router;
    router = GoRouter(
      initialLocation: AppRouter.sourceList,
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (context, state) => const Scaffold(body: Text('首页')),
        ),
        GoRoute(
          path: AppRouter.sourceList,
          builder: (context, state) => ChangeNotifierProvider.value(
            value: provider,
            child: const SourceListScreen(),
          ),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, '/sources');
    expect(find.text('书源管理'), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.back).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, '/');
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('书源空态通过工具栏导入，并可返回手写规则', (tester) async {
    final uiProvider = _FakeBookSourceProvider([]);
    addTearDown(uiProvider.dispose);
    await _pumpSourceList(tester, uiProvider);

    expect(find.text('暂无书源'), findsOneWidget);
    expect(find.text('导入书源'), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入/导出'));
    await tester.pumpAndSettle();
    expect(find.text('书源导入入口'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('手写书源'));
    await tester.pumpAndSettle();
    expect(find.text('书源编辑入口'), findsOneWidget);
  });

  testWidgets('千组窄屏按需构建，键盘下可查找、恢复、取消和选全部', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final data = _FakeBookSourceProvider([
      for (var i = 0; i < 1000; i++)
        BookSource(
          bookSourceUrl: 'https://example.invalid/$i',
          bookSourceName: '站点$i',
          bookSourceGroup: 'Group$i',
        ),
    ]);
    addTearDown(data.dispose);
    await _pumpSourceList(tester, data);
    final open = find.text('分组').hitTestable();
    expect(open, findsOneWidget);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('Group999', skipOffstage: false), findsNothing);
    expect(find.widgetWithText(ListTile, 'Group1'), findsOneWidget);
    final field = find.byKey(const ValueKey('group-picker-search'));
    await tester.enterText(field, '不存在');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的分组').hitTestable(), findsOneWidget);
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(find.text('Group0').hitTestable(), findsOneWidget);
    await tester.enterText(field, ' grOUP999 ');
    await tester.pumpAndSettle();
    final row = find.widgetWithText(ListTile, 'Group999');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
    expect(tester.getBottomRight(row).dy, lessThanOrEqualTo(308));
    await tester.tap(row);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(_sourceNameInList('站点999'), findsOneWidget);
    expect(_sourceNameInList('站点0'), findsNothing);
    final activeGroup = find.text('分组：Group999').hitTestable();
    await tester.tap(activeGroup);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Group1');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭分组筛选'));
    await tester.pumpAndSettle();
    expect(activeGroup, findsOneWidget);
    await tester.tap(activeGroup);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '全部书源').hitTestable());
    await tester.pumpAndSettle();
    expect(_sourceNameInList('站点0'), findsOneWidget);
    expect(find.text('分组：Group999'), findsNothing);
  });

  testWidgets('书源分组按独立名称筛选，兼容中英文逗号和大小写', (tester) async {
    final uiProvider = _FakeBookSourceProvider([
      for (final (name, groups) in [
        ('甲站', '推荐, SciFi'),
        ('乙站', ' scifi，收藏，'),
        ('丙站', 'SciFiPlus'),
      ])
        BookSource(
          bookSourceName: name,
          bookSourceUrl: 'https://example.invalid/$name',
          bookSourceGroup: groups,
        ),
    ]);
    addTearDown(uiProvider.dispose);
    await _pumpSourceList(tester, uiProvider);
    await tester.tap(find.text('分组'));
    await tester.pumpAndSettle();
    expect(
      uiProvider.getAllGroups(),
      unorderedEquals(['推荐', 'SciFi', '收藏', 'SciFiPlus']),
    );
    await tester.tap(find.widgetWithText(ListTile, 'SciFi'));
    await tester.pumpAndSettle();
    expect(_sourceNameInList('甲站'), findsOneWidget);
    expect(_sourceNameInList('乙站'), findsOneWidget);
    expect(_sourceNameInList('丙站'), findsNothing);
  });

  testWidgets('按名称、URL、备注搜索，批量全选只禁用组合筛选命中项', (tester) async {
    final byUrl = BookSource(
      bookSourceName: '地址命中',
      bookSourceUrl: 'https://needle.example',
      bookSourceGroup: '其他组， 目标组, 目标组',
    );
    final byComment = BookSource(
      bookSourceName: '备注命中',
      bookSourceUrl: 'https://comment.example',
      bookSourceComment: 'Needle',
      bookSourceGroup: '其他组',
    );
    final byName = BookSource(
      bookSourceName: 'Needle 名称命中',
      bookSourceUrl: 'https://name.example',
      bookSourceGroup: '目标组',
      enabled: false,
    );
    final nonMatch = BookSource(
      bookSourceName: '关键词未命中',
      bookSourceUrl: 'https://unmatched.example',
      bookSourceGroup: '目标组',
    );
    final uiProvider = _FakeBookSourceProvider([
      byUrl,
      byComment,
      byName,
      nonMatch,
    ]);
    addTearDown(uiProvider.dispose);
    await _pumpSourceList(tester, uiProvider);

    expect(uiProvider.getAllGroups(), unorderedEquals(['其他组', '目标组']));
    expect(uiProvider.getSourcesByGroup('目标组'), hasLength(3));
    expect(uiProvider.getSourcesByGroup('目标'), isEmpty);
    await tester.enterText(find.byType(EditableText), '  nEeDlE  ');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    for (final source in [byUrl, byComment, byName]) {
      expect(_sourceNameInList(source.bookSourceName), findsOneWidget);
    }
    expect(_sourceNameInList(nonMatch.bookSourceName), findsNothing);

    await tester.tap(find.text('分组'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoSearchTextField).last, '目标');
    await tester.pumpAndSettle();
    expect(find.text('3 个书源'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '其他组'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '目标组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已启用 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('批量'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用'));
    await tester.pumpAndSettle();

    expect(uiProvider.toggledUrls, [byUrl.bookSourceUrl]);
    expect(find.text('未找到匹配的书源'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('测试缺少搜索规则的单条书源报告失败', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://missing-rule.example',
      bookSourceName: '缺少搜索规则',
      loginUrl: 'https://missing-rule.example/login',
    );
    final uiProvider = _FakeBookSourceProvider([source]);
    addTearDown(uiProvider.dispose);
    await _pumpSourceList(tester, uiProvider);

    await _openSourceOptions(tester, source.bookSourceUrl);
    await _tapSourceSheetAction(tester, source.bookSourceUrl, 'test');
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始测试'));
    await tester.pumpAndSettle();
    expect(find.text('验证失败：未配置搜索或发现地址'), findsOneWidget);
    expect(find.textContaining('验证通过'), findsNothing);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '关闭'));
    await tester.pumpAndSettle();
  });

  testWidgets('证据筛选保留无命中为未验证，并区分搜索命中和读通', (tester) async {
    final noMatch = BookSource(
      bookSourceUrl: 'https://no-match.example',
      bookSourceName: '搜索无命中源',
      searchUrl: '/search',
    );
    final hit = BookSource(
      bookSourceUrl: 'https://hit.example',
      bookSourceName: '搜索有命中源',
      searchUrl: '/search',
    );
    final evidence = SourceEvidence.instance;
    await evidence.load();
    evidence.recordSearch(noMatch, []);
    evidence.recordSearch(hit, ['https://hit.example/book']);
    await evidence.flush();
    final provider = _FakeBookSourceProvider([noMatch, hit]);
    addTearDown(provider.dispose);
    await _pumpSourceList(tester, provider);
    expect(find.text('配置可搜 · 未验证', findRichText: true), findsOneWidget);
    expect(find.text('配置可搜 · 搜到', findRichText: true), findsOneWidget);
    await tester.tap(find.text('证据状态：全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '未验证'));
    await tester.pumpAndSettle();
    expect(_sourceNameInList(hit.bookSourceName), findsNothing);
    expect(_sourceNameInList(noMatch.bookSourceName), findsOneWidget);
    await tester.tap(find.text('配置可搜 · 未验证', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('搜索无命中 '), findsOneWidget);
  });

  testWidgets('小批测试直接派发所选书源，取消中断当前请求与余下队列', (tester) async {
    final sources = [
      for (final name in ['未选甲', '已选乙', '已选丙'])
        BookSource(
          bookSourceName: name,
          bookSourceUrl: 'https://example.org/$name',
        ),
    ];
    final requested = <String>[];
    CancelToken? activeToken;
    final provider = _FakeBookSourceProvider(sources)
      ..onTest = (url, config, token) async {
        requested.add(url);
        activeToken = token;
        expect(config?.testKeyword, '测试');
        expect(config?.testTypes, [ValidationType.search]);
        throw await token!.whenCancel;
      };
    addTearDown(provider.dispose);
    await _pumpSourceList(tester, provider);

    await tester.tap(find.text('批量'));
    await tester.pumpAndSettle();
    for (final source in sources.skip(1)) {
      await tester.tap(_sourceNameInList(source.bookSourceName));
      await tester.pump();
    }
    expect(requested, isEmpty);
    await tester.tap(find.text('测试（最多 5 个）'));
    await tester.pumpAndSettle();
    expect(find.text('开始测试'), findsNothing);
    expect(find.text('正在测试'), findsOneWidget);
    expect(find.text('已完成 0 / 2'), findsOneWidget);
    expect(requested, [sources[1].bookSourceUrl]);
    await tester.tap(find.text('取消测试'));
    await tester.pumpAndSettle();
    expect(activeToken?.isCancelled, isTrue);
    expect(find.text('测试已取消'), findsOneWidget);
    expect(requested, [sources[1].bookSourceUrl]);
  });

  testWidgets('书源删除先显示确认弹窗，取消保留书源，确认后删除', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://release-delete.example',
      bookSourceName: '发布删除确认源',
      loginUrl: 'https://release-delete.example/login',
      searchUrl: 'https://release-delete.example/search,{\$key}',
      ruleSearch: SearchRule(
        bookList: 'body',
        name: 'h1',
        author: '.author',
        bookUrl: 'a@href',
      ),
    );
    final uiProvider = _FakeBookSourceProvider([source]);
    addTearDown(uiProvider.dispose);

    await _pumpSourceList(tester, uiProvider);

    expect(_sourceNameInList('发布删除确认源'), findsOneWidget);

    await _openSourceOptions(tester, source.bookSourceUrl);
    await _tapSourceSheetAction(tester, source.bookSourceUrl, 'delete');
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('删除书源'), findsOneWidget);
    expect(find.text('确定要删除这个书源吗？此操作不可撤销。'), findsOneWidget);

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '取消'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(_sourceNameInList('发布删除确认源'), findsOneWidget);
    expect(uiProvider.sources.single.bookSourceUrl, source.bookSourceUrl);
    expect(uiProvider.removedUrls, isEmpty);

    await _openSourceOptions(tester, source.bookSourceUrl);
    await _tapSourceSheetAction(tester, source.bookSourceUrl, 'delete');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '删除'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 1600));

    expect(uiProvider.removedUrls, [source.bookSourceUrl]);
    expect(uiProvider.sources, isEmpty);
    expect(_sourceNameInList('发布删除确认源'), findsNothing);
  });
}

Future<void> _pumpSourceList(
  WidgetTester tester,
  BookSourceProvider provider,
) async {
  final router = GoRouter(
    initialLocation: AppRouter.sourceList,
    routes: [
      GoRoute(
        path: AppRouter.home,
        builder: (context, state) => const Scaffold(body: Text('首页')),
      ),
      GoRoute(
        path: AppRouter.sourceList,
        builder: (context, state) => ChangeNotifierProvider.value(
          value: provider,
          child: const SourceListScreen(),
        ),
        routes: [
          GoRoute(
            path: 'import-export',
            builder: (_, _) =>
                Scaffold(appBar: AppBar(), body: const Text('书源导入入口')),
          ),
          GoRoute(
            path: 'edit',
            builder: (_, _) => const Scaffold(body: Text('书源编辑入口')),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _openSourceOptions(WidgetTester tester, String sourceUrl) async {
  await tester.tap(find.byKey(ValueKey('source-options-$sourceUrl')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(
    find.byKey(ValueKey('source-option-login-$sourceUrl')),
    findsOneWidget,
  );
  expect(
    find.byKey(ValueKey('source-option-debug-$sourceUrl')),
    findsOneWidget,
  );
  expect(
    find.byKey(ValueKey('source-option-validate-$sourceUrl')),
    findsOneWidget,
  );
  expect(find.byKey(ValueKey('source-option-test-$sourceUrl')), findsOneWidget);
  expect(
    find.byKey(ValueKey('source-option-share-$sourceUrl')),
    findsOneWidget,
  );
  expect(
    find.byKey(ValueKey('source-option-delete-$sourceUrl')),
    findsOneWidget,
  );
}

Finder _sourceNameInList(String name) {
  return find.descendant(of: find.byType(IOSCard), matching: find.text(name));
}

Future<void> _tapSourceSheetAction(
  WidgetTester tester,
  String sourceUrl,
  String actionId,
) async {
  final action = find.byKey(ValueKey('source-option-$actionId-$sourceUrl'));
  await tester.dragUntilVisible(
    action,
    find.byKey(ValueKey('source-options-list-$sourceUrl')),
    const Offset(0, -120),
    maxIteration: 8,
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await tester.tap(action);
}

class _FakeBookSourceProvider extends BookSourceProvider {
  _FakeBookSourceProvider(List<BookSource> initialSources)
    : _sources = List<BookSource>.from(initialSources),
      super.forTest(
        DatabaseService.instance,
        BookSourceImportExportService(
          databaseService: DatabaseService.instance,
        ),
      );

  final List<BookSource> _sources;
  Future<ValidationResult> Function(String, ValidationConfig?, CancelToken?)?
  onTest;
  final List<String> removedUrls = <String>[];
  final List<String> toggledUrls = <String>[];

  @override
  List<BookSource> get sources => List<BookSource>.unmodifiable(_sources);

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  Future<void> loadSources() async {}

  @override
  Future<ValidationResult> testSource(
    String sourceUrl, {
    ValidationConfig? config,
    CancelToken? cancelToken,
  }) =>
      onTest?.call(sourceUrl, config, cancelToken) ??
      super.testSource(sourceUrl, config: config, cancelToken: cancelToken);

  @override
  Future<void> removeSource(String sourceUrl) async {
    removedUrls.add(sourceUrl);
    _sources.removeWhere((source) => source.bookSourceUrl == sourceUrl);
    notifyListeners();
  }

  @override
  Future<void> toggleSourceEnabled(String sourceUrl) async {
    final index = _sources.indexWhere(
      (source) => source.bookSourceUrl == sourceUrl,
    );
    if (index == -1) return;
    toggledUrls.add(sourceUrl);
    final source = _sources[index];
    _sources[index] = source.copyWith(enabled: !source.enabled);
    notifyListeners();
  }
}
