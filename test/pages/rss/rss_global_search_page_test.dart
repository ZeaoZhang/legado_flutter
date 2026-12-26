import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_global_search_page.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/providers/rss_search_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';

class _PendingSearch extends Fake implements RssRepository {
  final requests = <Completer<List<RssArticle>>>[];

  @override
  Future<List<RssSource>> getEnabledSources({String? orderBy}) async => [];

  @override
  Future<List<RssArticle>> searchAllArticles({
    required String keyword,
    int limit = 100,
  }) {
    final result = Completer<List<RssArticle>>();
    requests.add(result);
    return result.future;
  }
}

RssArticle _article(int index) => RssArticle(
  origin: 'https://example.invalid/feed',
  link: 'https://example.invalid/$index',
  title: '样本文章$index',
  order: index,
);

void main() {
  late _PendingSearch repository;
  late RssSearchProvider provider;
  setUp(() {
    repository = _PendingSearch();
    provider = RssSearchProvider(repository: repository);
  });
  tearDown(() => provider.dispose());

  test('RSS 新搜索完成后，迟到的结果不能覆盖当前列表和历史', () async {
    final a = provider.searchArticles('上一次');
    final b = provider.searchArticles('新关键词');
    repository.requests[1].complete([_article(2)]);
    await b;
    repository.requests[0].complete([_article(1)]);
    await a;
    expect(provider.searchResults.single.title, '样本文章2');
    expect(provider.searchHistory, ['新关键词']);
  });

  test('RSS 旧错误不打断加载，清空后在途结果不回填', () async {
    final a = provider.searchArticles('第一轮');
    final b = provider.searchArticles('第二轮');
    repository.requests.first.completeError(StateError('过期'));
    await a;
    expect(provider.isSearching, isTrue);
    expect(provider.error, isNull);
    provider.clearSearchResults();
    expect(provider.isSearching, isFalse);
    repository.requests.last.complete([_article(3)]);
    await b;
    expect(provider.searchResults, isEmpty);
    expect(provider.searchHistory, isEmpty);
  });

  testWidgets('RSS 提交取消防抖，长列表按需构建，改词和清空立即隐藏旧结果', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(
            create: (_) => RSSManagementProvider(
              databaseService: DatabaseService.instance,
              rssRepository: repository,
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: const RssGlobalSearchPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(CupertinoTextField);
    await tester.enterText(field, '样本');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 600));
    expect(repository.requests, hasLength(1));
    repository.requests.single.complete(List.generate(100, _article));
    await tester.pumpAndSettle();
    expect(find.text('样本文章0'), findsOneWidget);
    expect(find.text('样本文章99'), findsNothing);
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.drag(find.text('样本文章0'), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.enterText(field, '新输入');
    await tester.pump();
    expect(find.text('样本文章0'), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.clear_circled_solid));
    await tester.pump(const Duration(milliseconds: 600));
    expect(repository.requests, hasLength(1));
    expect(provider.searchResults, isEmpty);
  });
}
