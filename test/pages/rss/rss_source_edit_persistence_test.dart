import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/utils/routes/rss_routes.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_source_edit_screen.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_category_detector.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:legado_ios/utils/rss_read_record_key.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate;

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

class _Categories extends Fake implements RssCategoryDetector {
  @override
  Future<CategoryDetectionResult> detect(String siteUrl) async =>
      CategoryDetectionResult(
        siteUrl: siteUrl,
        siteType: RssCategoryDetector.typeGenericCms,
        categories: const [
          DetectedCategory(name: '改名', url: 'https://example.invalid/a'),
          DetectedCategory(name: '新分类', url: 'https://example.invalid/b'),
          DetectedCategory(name: '重复', url: 'https://example.invalid/b'),
        ],
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = DatabaseService.instance;
  const a = 'https://example.invalid/a_%25';
  const b = 'https://example.invalid/new';
  const link = 'https://example.invalid/article';
  const manual = '分组\n手写::https://example.invalid/a&&分页::/page/{{page}}';
  late Database db;
  late RSSManagementProvider provider;
  late RssRepository repo;
  late RssSource original;
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await RssTemplateEngine.instance.clearAllVariables();
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await createRssTestTables(db);
    await service.setTestDatabase(db);
    provider = RSSManagementProvider(databaseService: service);
    repo = RssRepository(databaseService: service);
    final imported = await provider.importFromJson(
      jsonEncode({
        'sourceUrl': a,
        'sourceName': '原源',
        'coverDecodeJs': '  decode(result);\n',
        'articleStyle': 2,
        'contentRenderMode': 2,
        'ruleTitle': '  .title@text  ',
        'jsLib': '\nfunction f() {}\n',
        'sortUrl': manual,
        'sourceComment': '可清空',
        'loginUi': '',
        'customOrder': 7,
        'enableJs': false,
      }),
    );
    expect(imported.success, isTrue);
    original = provider.rssSources.single;
    await seedRssArticle(
      db,
      rssTestArticle(origin: a, link: link, title: '正文'),
    );
    await seedRssStar(db, rssTestStar(origin: a, link: link, title: '收藏'));
    await seedRssReadRecord(
      db,
      record: RssReadRecordKey.forArticle(a, link),
      readTime: 1234,
    );
  });
  tearDown(() async {
    provider.dispose();
    service.clearTestDatabase();
    await db.close();
  });
  Future<void> open(WidgetTester tester, {RssSource? source}) async {
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<RssSource>(
                    builder: (_) => RssSourceEditScreen(
                      rssSource: source ?? original,
                      categoryDetector: _Categories(),
                    ),
                  ),
                ),
                child: const Text('编辑'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tap(tester, find.text('保存'));
    expect(find.text('编辑'), findsOneWidget);
  }

  final fields = find.byType(TextFormField);
  testWidgets('只改名保留导入脚本、样式、空串与规则，再主动清空备注', (tester) async {
    await open(tester);
    await tester.enterText(fields.first, '新名称');
    await save(tester);
    final saved = (await repo.getSourceByUrl(a))!;
    expect(saved.coverDecodeJs, '  decode(result);\n');
    expect(saved.articleStyle, 2);
    expect(saved.toJson(), {
      ...original.toJson(),
      'source_name': '新名称',
      'last_update_time': saved.lastUpdateTime,
    });
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(4), '');
    await save(tester);
    expect((await repo.getSourceByUrl(a))!.sourceComment, isNull);
    expect((await repo.getSourceByUrl(a))!.sourceName, '新名称');
  });
  testWidgets('修改地址迁移非空文章、收藏与已读记录，不影响同链接的其他源', (tester) async {
    const other = 'https://example.invalid/aX%25';
    await seedRssReadRecord(
      db,
      record: RssReadRecordKey.forArticle(other, link),
      readTime: 222,
    );
    provider.toggleSourceSelection(a);
    await open(tester);
    await tester.enterText(fields.at(1), b);
    await save(tester);
    expect(await repo.getSourceByUrl(a), isNull);
    expect(
      (await repo.getSourceByUrl(b))!.coverDecodeJs,
      original.coverDecodeJs,
    );
    expect(provider.selectedSources, {b});
    expect(provider.rssSources.single.sourceUrl, b);
    final article = (await repo.getLatestArticlesWithRead(b)).single;
    expect(article.read, isTrue);
    expect(article.content, rssLongContent('正文'));
    expect((await repo.getStar(b, link))!.title, '收藏');
    expect(await repo.getStar(a, link), isNull);
    expect(await repo.getArticle(a, link), isNull);
    expect(
      await repo.getReadRecord(RssReadRecordKey.forArticle(a, link)),
      isNull,
    );
    expect(
      (await repo.getReadRecord(
        RssReadRecordKey.forArticle(b, link),
      ))!.readTime,
      1234,
    );
    expect(await repo.isRead(RssReadRecordKey.forArticle(other, link)), isTrue);
  });
  for (final scenario in ['地址冲突', '目标已删除', '目标有遗留收藏']) {
    testWidgets('$scenario：不覆盖、不转移、保留草稿', (tester) async {
      if (scenario == '地址冲突')
        await seedRssSource(db, rssTestSource(url: b, name: '其他源'));
      if (scenario == '目标有遗留收藏')
        await seedRssStar(db, rssTestStar(origin: b, link: link, title: '遗留'));
      await open(tester);
      if (scenario == '目标已删除') await service.deleteRssSource(a);
      final before = await service.getAllRssSources();
      await tester.enterText(fields.first, '未保存');
      await tester.enterText(fields.at(1), b);
      await tap(tester, find.text('保存'));
      expect(find.textContaining('保存失败'), findsOneWidget);
      expect(find.text('未保存'), findsOneWidget);
      expect(find.text(b), findsOneWidget);
      expect(await service.getAllRssSources(), before);
      expect((await repo.getLatestArticlesWithRead(a)).single.read, isTrue);
      expect((await repo.getStar(a, link))!.title, '收藏');
    });
  }
  testWidgets('取消地址修改不写入', (tester) async {
    await open(tester);
    await tester.enterText(fields.at(1), b);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('放弃修改'));
    expect(find.text('编辑'), findsOneWidget);
    expect((await repo.getSourceByUrl(a))!.toJson(), original.toJson());
    expect(await repo.getSourceByUrl(b), isNull);
  });
  testWidgets('添加全部两次、关闭、保存后保留原规则，按地址去重', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('智能检测分类'));
    await tap(tester, find.text('添加全部'));
    await tap(tester, find.text('添加全部'));
    await tap(tester, find.byTooltip('关闭分类检测结果'));
    await save(tester);
    expect(
      (await repo.getSourceByUrl(a))!.sortUrl,
      '$manual&&新分类::https://example.invalid/b',
    );
    expect((await repo.getLatestArticlesWithRead(a)).single.title, '正文');
  });
  testWidgets('脚本分类不追加静态条目', (tester) async {
    await open(tester);
    for (final script in ['@js:result', '<js>result</js>']) {
      await tester.enterText(fields.at(5), script);
      await tap(tester, find.byTooltip('智能检测分类'));
      await tap(tester, find.text('添加全部'));
      expect(
        tester.widget<TextFormField>(fields.at(5)).controller!.text,
        script,
      );
      await tap(tester, find.byTooltip('关闭分类检测结果'));
    }
  });
  testWidgets('实际路由返回保存后的订阅源，旧地址迟到的刷新不复活旧文章', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('文章列表')),
        ...getRssRoutes(),
      ],
    );
    addTearDown(router.dispose);
    final stars = RssStarProvider();
    addTearDown(stars.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider.value(value: stars),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(stars.isStarredSync(a, link), isTrue);
    final saved = tester
        .element(find.text('文章列表'))
        .pushToRssSourceEdit(original);
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(1), b);
    await tap(tester, find.text('保存'));
    expect(find.text('文章列表'), findsOneWidget);
    expect((await saved)!.sourceUrl, b);
    expect(stars.isStarredSync(b, link), isTrue);
    expect(stars.isStarredSync(a, link), isFalse);
    await expectLater(
      repo.commitRefresh(a, [
        rssTestArticle(origin: a, link: link, title: '旧响应'),
      ]),
      throwsStateError,
    );
    expect(await repo.getArticle(a, link), isNull);
    expect((await repo.getArticle(b, link))!.title, '正文');
  });

  test('迁移中途失败时回滚源、文章、收藏和已读状态', () async {
    await RssTemplateEngine.instance.setVariable(a, '旧规则变量');
    await db.execute(
      '''CREATE TRIGGER block_move BEFORE UPDATE ON rss_read_records
      BEGIN SELECT RAISE(ABORT, 'blocked'); END''',
    );
    await expectLater(
      provider.updateRssSource(original, original.copyWith(sourceUrl: b)),
      throwsA(isA<DatabaseException>()),
    );
    expect(await repo.getSourceByUrl(b), isNull);
    expect((await repo.getSourceByUrl(a))!.toJson(), original.toJson());
    expect((await repo.getLatestArticlesWithRead(a)).single.read, isTrue);
    expect((await repo.getStar(a, link))!.title, '收藏');
    // 数据库回滚后模板变量仍在原地址，不能提前删除或写入新地址。
    expect(RssTemplateEngine.instance.getVariable(a), '旧规则变量');
    expect(RssTemplateEngine.instance.getVariable(b), isNull);
  });

  test('新地址已有模板变量时中止改址并保留双方', () async {
    await RssTemplateEngine.instance.setVariable(a, '旧规则值');
    await RssTemplateEngine.instance.setVariable(b, '新地址值');
    await expectLater(
      provider.updateRssSource(original, original.copyWith(sourceUrl: b)),
      throwsA(isA<RssVariableMigrationException>()),
    );
    expect((await repo.getSourceByUrl(a))!.sourceUrl, a);
    expect(await repo.getSourceByUrl(b), isNull);
    expect(RssTemplateEngine.instance.getVariable(a), '旧规则值');
    expect(RssTemplateEngine.instance.getVariable(b), '新地址值');
  });

  testWidgets('改址模板变量冲突时编辑页提示失败且不退出', (tester) async {
    await RssTemplateEngine.instance.setVariable(a, '旧规则值');
    await RssTemplateEngine.instance.setVariable(b, '新地址值');
    await open(tester);
    await tester.enterText(fields.at(1), b);
    await tap(tester, find.text('保存'));
    expect(find.textContaining('新地址已设置不同的模板变量'), findsWidgets);
    expect(find.text('保存'), findsOneWidget);
    expect((await repo.getSourceByUrl(a))!.sourceUrl, a);
    expect(await repo.getSourceByUrl(b), isNull);
    expect(RssTemplateEngine.instance.getVariable(a), '旧规则值');
    expect(RssTemplateEngine.instance.getVariable(b), '新地址值');
  });

  test('改址成功后迁移模板变量且模板解析结果不变', () async {
    final engine = RssTemplateEngine.instance;
    await engine.setVariable(a, '规则值');
    final before = engine.resolveTemplate(
      'https://example.invalid/search?q={{source.getVariable()}}',
      a,
      a,
    );
    await provider.updateRssSource(original, original.copyWith(sourceUrl: b));
    final after = engine.resolveTemplate(
      'https://example.invalid/search?q={{source.getVariable()}}',
      b,
      b,
    );
    expect(before, 'https://example.invalid/search?q=规则值');
    expect(after, before);
    expect(engine.getVariable(a), isNull);
    expect(engine.getVariable(b), '规则值');
    expect((await repo.getSourceByUrl(b))!.sourceUrl, b);
  });

  test('仅提交修改字段，不覆盖编辑期间外部更新的脚本', () async {
    await db.update(
      'rss_sources',
      {'cover_decode_js': 'newScript'},
      where: 'source_url = ?',
      whereArgs: [a],
    );
    await provider.updateRssSource(
      original,
      original.copyWith(sourceName: '改名'),
    );
    await repo.commitRefresh(a, []);
    final after = (await repo.getSourceByUrl(a))!;
    expect(after.coverDecodeJs, 'newScript');
    expect(after.sourceName, '改名');
  });
  testWidgets('兼容非 HTTP 原地址与未知渲染设置，改名不改原规则', (tester) async {
    const legacy = RssSource(
      sourceName: '原规则',
      sourceUrl: 'legacy-feed',
      contentRenderMode: 99,
      articleStyle: 99,
      sortUrl: '@js:result',
    );
    await seedRssSource(db, legacy);
    await open(tester, source: legacy);
    await tester.enterText(fields.first, '改名');
    await save(tester);
    final saved = (await repo.getSourceByUrl(legacy.sourceUrl))!;
    expect(saved.sourceName, '改名');
    expect(saved.articleStyle, 99);
    expect(saved.contentRenderMode, 99);
    expect(saved.sortUrl, legacy.sortUrl);
  });

  testWidgets('切到其他标签也不能保存非法的新地址', (tester) async {
    await open(tester);
    await tester.enterText(fields.at(1), 'not a URL');
    await tap(tester, find.text('内容过滤'));
    await tap(tester, find.text('保存'));
    expect(find.text('not a URL'), findsOneWidget);
    expect((await repo.getSourceByUrl(a))!.toJson(), original.toJson());
  });

  test('同一地址已删除时即使时间戳未变也拒绝写入', () async {
    await service.deleteRssSource(a);
    await expectLater(
      provider.updateRssSource(original, original.copyWith(sourceName: '改名')),
      throwsA(isA<RssSourceSaveException>()),
    );
    expect(await repo.getSourceByUrl(a), isNull);
  });
  test('新建同地址不隐式替换原订阅', () async {
    await expectLater(
      provider.addRssSource(rssTestSource(url: a, name: '重复')),
      throwsA(isA<RssSourceSaveException>()),
    );
    expect((await repo.getSourceByUrl(a))!.toJson(), original.toJson());
  });
}
