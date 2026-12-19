import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/source_edit_screen.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('书源编辑页保存完整规则字段而不是沿用旧值', (tester) async {
    final provider = _FakeBookSourceProvider([
      BookSource(
        bookSourceUrl: 'https://old.example',
        bookSourceName: '旧书源',
        bookSourceType: 2,
        bookUrlPattern: r'https://detail\.example/book/\d+',
        customOrder: 7,
        enabledCookieJar: false,
        concurrentRate: '1/1000',
        webViewDelayTime: 1200,
        weight: 3,
        variableComment: 'token::登录 token',
        header: '{"User-Agent":"Test"}',
        loginUrl: 'https://old.example/login',
        loginUi: '[{"name":"account"}]',
        loginCheckJs: 'return true',
        coverDecodeJs: 'return result',
        exploreUrl: '热门::https://old.example/hot',
        exploreScreen: '筛选规则',
        ruleSearch: SearchRule(bookList: '.old'),
        ruleExplore: ExploreRule(bookList: '.explore-old', name: '.name'),
      ),
    ]);
    addTearDown(provider.dispose);

    final router = GoRouter(
      initialLocation:
          '/sources/edit?sourceUrl=${Uri.encodeComponent('https://old.example')}',
      routes: [
        GoRoute(
          path: '/sources',
          builder: (context, state) => const Scaffold(body: Text('书源列表')),
          routes: [
            GoRoute(
              path: 'edit',
              builder: (context, state) =>
                  ChangeNotifierProvider<BookSourceProvider>.value(
                    value: provider,
                    child: SourceEditScreen(
                      sourceUrl: state.uri.queryParameters['sourceUrl'],
                    ),
                  ),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('source-edit-field-搜索地址')),
      'https://new.example/search,{{key}}',
    );
    await _openRuleSheet(tester, '编辑搜索列表规则');
    expect(find.text('checkKeyWord'), findsOneWidget);
    expect(find.textContaining('Legado 解析规则'), findsWidgets);
    await _enterRuleText(tester, '列表规则', '@css:');
    await tester.pump();
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('source-rule-field-列表规则')))
          .label,
      contains('列表规则'),
    );
    expect(find.text('@css: 后缺少 CSS 选择器'), findsOneWidget);
    await _enterRuleText(tester, '校验文字', '鲁滨逊');
    await _enterRuleText(tester, '列表规则', '.book-item');
    await tester.pump();
    expect(find.text('@css: 后缺少 CSS 选择器'), findsNothing);
    expect(find.text('调试搜索'), findsOneWidget);
    await tester.tap(find.widgetWithText(CupertinoButton, '完成'));
    await tester.pumpAndSettle();

    await _openRuleSheet(tester, '编辑字段规则');
    for (final (label, rule) in [
      ('书名规则', '.title@text'),
      ('作者规则', '.author@text'),
    ]) {
      final input = find.byKey(ValueKey('source-rule-field-$label'));
      await tester.ensureVisible(input);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(input).label, label);
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(input).label, label);
      await tester.enterText(input, '.item@text');
      await tester.pump();
      expect(tester.getSemantics(input).label, label);
      expect(tester.getSemantics(input).value, '.item@text');
      await tester.enterText(input, '');
      await tester.pump();
      expect(tester.getSemantics(input).label, label);
      expect(tester.getSemantics(input).value, isEmpty);
      await tester.enterText(input, rule);
      await tester.pump();
    }
    await _enterRuleText(tester, '详情地址', 'a@href');
    await tester.tap(find.widgetWithText(CupertinoButton, '完成'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('高级'));
    await tester.pumpAndSettle();
    await _openRuleSheet(tester, '书籍详情规则');
    await _enterRuleText(tester, '目录地址', '.toc@href');
    await tester.tap(find.widgetWithText(CupertinoButton, '完成'));
    await tester.pumpAndSettle();

    await _openRuleSheet(tester, '目录规则');
    await _enterRuleText(tester, '列表规则', '.chapter');
    await _enterRuleText(tester, '章节名称', 'a@text');
    await _enterRuleText(tester, '章节地址', 'a@href');
    await tester.tap(find.widgetWithText(CupertinoButton, '完成'));
    await tester.pumpAndSettle();

    await _openRuleSheet(tester, '正文规则');
    await _enterRuleText(tester, '正文规则', '#content@html');
    await tester.tap(find.widgetWithText(CupertinoButton, '完成'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(CupertinoButton, '保存'));
    await tester.pump();

    final updated = provider.updatedSource!;
    expect(updated.searchUrl, 'https://new.example/search,{{key}}');
    expect(updated.bookSourceType, 2);
    expect(updated.bookUrlPattern, r'https://detail\.example/book/\d+');
    expect(updated.customOrder, 7);
    expect(updated.enabledCookieJar, isFalse);
    expect(updated.concurrentRate, '1/1000');
    expect(updated.webViewDelayTime, 1200);
    expect(updated.weight, 3);
    expect(updated.variableComment, 'token::登录 token');
    expect(updated.header, '{"User-Agent":"Test"}');
    expect(updated.loginUrl, 'https://old.example/login');
    expect(updated.loginUi, '[{"name":"account"}]');
    expect(updated.loginCheckJs, 'return true');
    expect(updated.coverDecodeJs, 'return result');
    expect(updated.exploreUrl, '热门::https://old.example/hot');
    expect(updated.exploreScreen, '筛选规则');
    expect(updated.ruleSearch?.checkKeyWord, '鲁滨逊');
    expect(updated.ruleSearch?.bookList, '.book-item');
    expect(updated.ruleSearch?.name, '.title@text');
    expect(updated.ruleSearch?.author, '.author@text');
    expect(updated.ruleSearch?.bookUrl, 'a@href');
    expect(updated.ruleExplore?.bookList, '.explore-old');
    expect(updated.ruleExplore?.name, '.name');
    expect(updated.ruleBookInfo?.tocUrl, '.toc@href');
    expect(updated.ruleToc?.chapterList, '.chapter');
    expect(updated.ruleToc?.chapterName, 'a@text');
    expect(updated.ruleToc?.chapterUrl, 'a@href');
    expect(updated.ruleContent?.content, '#content@html');
  });
}

Future<void> _openRuleSheet(WidgetTester tester, String tileText) async {
  final tile = find.text(tileText);
  if (tile.evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(
      tile,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<void> _enterRuleText(
  WidgetTester tester,
  String label,
  String value,
) async {
  final field = find.byKey(ValueKey('source-rule-field-$label'));
  if (field.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      field,
      find.byType(ListView).last,
      const Offset(0, -180),
      maxIteration: 10,
    );
    await tester.pumpAndSettle();
  }
  await tester.enterText(field, value);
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
  BookSource? updatedSource;

  @override
  List<BookSource> get sources => List<BookSource>.unmodifiable(_sources);

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  Future<void> loadSources() async {}

  @override
  Future<void> updateSource(BookSource source) async {
    updatedSource = source;
    final index = _sources.indexWhere(
      (item) => item.bookSourceUrl == source.bookSourceUrl,
    );
    if (index >= 0) {
      _sources[index] = source;
    }
    notifyListeners();
  }
}
