import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/pages/book/search/widgets/search_book_item.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_session.dart';
import 'package:legado_ios/pages/book/search/book_search_page.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/repositories/search_session_repository.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  for (final pause in [true, false]) {
    test('${pause ? '暂停' : '停止'}搜索后，已显示的结果仍更新书架状态', () async {
      SharedPreferences.setMockInitialValues({});
      final service = _SlowSearch();
      final books = _BookRepository();
      final provider = BookSearchProvider(
        bookSourceService: service,
        bookSourceRepository: _SourceRepository(),
        bookRepository: books,
        searchRepository: _SearchRepository(),
      );
      addTearDown(provider.dispose);
      final visible = Completer<SearchBook>();
      provider.addListener(() {
        if (provider.hasResults && !visible.isCompleted) {
          visible.complete(provider.searchResults.single);
        }
      });
      final search = provider.searchBooks('夜雨');
      final result = await visible.future;
      final added = Book(bookUrl: result.bookUrl, name: result.name);
      final pending = books.nextRead = Completer<List<Book>>();
      final refresh = provider.refreshBookshelfStatus();
      final Future<void>? paused;
      if (pause) {
        paused = provider.pauseSearch();
      } else {
        provider.stopSearch();
        paused = null;
      }
      service.lateBooks.complete([]);
      await paused;
      await search;
      expect(provider.isPaused, pause);
      expect(provider.isSearching, isFalse);
      expect(provider.searchResults, contains(result));
      expect(provider.isInBookshelf(result), isFalse);
      Book? displayed;
      provider.addListener(() => displayed = provider.bookshelfMatch(result));
      pending.complete([added]);
      await refresh;
      expect(displayed, same(added));
    });
  }

  test('保留结果的搜索停止后，较新的书架查询仍通知界面', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _SlowSearch()..lateBooks.complete([]);
    final books = _BookRepository();
    final provider = BookSearchProvider(
      bookSourceService: service,
      bookSourceRepository: _SourceRepository(),
      bookRepository: books,
      searchRepository: _SearchRepository(),
    );
    addTearDown(provider.dispose);
    await provider.searchBooks('夜雨');
    final result = provider.searchResults.single;
    final added = Book(bookUrl: result.bookUrl, name: result.name);
    expect(provider.isInBookshelf(result), isFalse);

    final explicitRead = books.nextRead = Completer<List<Book>>();
    final refresh = provider.refreshBookshelfStatus();
    final newRead = books.nextRead = Completer<List<Book>>();
    final search = provider.searchBooks('夜雨', clearPrevious: false);
    provider.stopSearch();
    expect(provider.searchResults, contains(result));

    // Drain pending search notifications before observing the two shelf reads.
    await Future<void>.delayed(Duration.zero);
    expect(provider.bookshelfMatch(result), isNull);
    final displayed = <Book?>[];
    provider.addListener(() => displayed.add(provider.bookshelfMatch(result)));
    newRead.complete([added]);
    await search;
    expect(displayed, [same(added)]);

    explicitRead.complete([]);
    await refresh;
    expect(displayed, [same(added)]);
    expect(provider.bookshelfMatch(result), same(added));
  });

  test('停止等待旧书源的搜索后，保留的结果仍更新书架状态', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _SlowSearch();
    final books = _BookRepository();
    final provider = BookSearchProvider(
      bookSourceService: service,
      bookSourceRepository: _SourceRepository(),
      bookRepository: books,
      searchRepository: _SearchRepository(),
    );
    addTearDown(provider.dispose);
    final visible = Completer<SearchBook>();
    provider.addListener(() {
      if (provider.hasResults && !visible.isCompleted) {
        visible.complete(provider.searchResults.single);
      }
    });
    final previous = provider.searchBooks('夜雨');
    final result = await visible.future;
    final slowToken = service.token;
    final added = Book(bookUrl: result.bookUrl, name: result.name);
    final pending = books.nextRead = Completer<List<Book>>();
    final refresh = provider.refreshBookshelfStatus();

    final replacement = provider.searchBooks('夜雨', clearPrevious: false);
    provider.stopSearch();
    Book? displayed;
    provider.addListener(() => displayed = provider.bookshelfMatch(result));
    pending.complete([added]);
    await refresh;
    final displayedWhileDraining = displayed;

    service.lateBooks.complete([]);
    await Future.wait([previous, replacement]);
    expect(slowToken?.isCancelled, isTrue);
    expect(provider.isSearching, isFalse);
    expect(provider.searchResults, contains(result));
    expect(displayedWhileDraining, same(added));
    expect(provider.bookshelfMatch(result), same(added));
  });

  test('旧搜索的书架查询不能覆盖重新搜索后的状态', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _SlowSearch()..lateBooks.complete([]);
    final books = _BookRepository();
    final provider = BookSearchProvider(
      bookSourceService: service,
      bookSourceRepository: _SourceRepository(),
      bookRepository: books,
      searchRepository: _SearchRepository(),
    );
    addTearDown(provider.dispose);
    await provider.searchBooks('夜雨');
    final pending = books.nextRead = Completer<List<Book>>();
    final refresh = provider.refreshBookshelfStatus();
    await provider.searchBooks('夜雨');
    final result = provider.searchResults.single;
    pending.complete([Book(bookUrl: result.bookUrl, name: result.name)]);
    await refresh;
    expect(provider.isInBookshelf(result), isFalse);
  });

  test('释放后不再接受迟到的书架查询结果', () async {
    final pending = _PendingBooks();
    final provider = BookSearchProvider(
      bookSourceService: _SourceService(),
      bookSourceRepository: _SourceRepository(),
      bookRepository: pending,
      searchRepository: _SearchRepository(),
    );
    final refresh = provider.refreshBookshelfStatus();
    provider.dispose();
    final book = Book(bookUrl: 'local://sample', name: '夜雨');
    pending.booksReady.complete([book]);
    await refresh;
    expect(
      provider.isInBookshelf(
        SearchBook(bookUrl: book.bookUrl, name: book.name),
      ),
      isFalse,
    );
  });

  test('退出后书架查询和搜索建议返回，不再持有上一次的书籍', () async {
    final pending = _PendingBooks();
    final provider = BookSearchProvider(
      bookSourceService: _SourceService(),
      bookSourceRepository: _SourceRepository(),
      bookRepository: pending,
      searchRepository: _SearchRepository(),
    );
    addTearDown(provider.dispose);
    final shelf = provider.refreshBookshelfStatus();
    final suggestions = provider.onSearchQueryChanged('夜雨');
    provider.resetSearchViewState(preservePausedSession: false);
    final book = Book(bookUrl: 'local://sample', name: '夜雨');
    pending.booksReady.complete([book]);
    await Future.wait([shelf, suggestions]);
    expect(provider.bookshelfSuggestions, isEmpty);
    expect(
      provider.bookshelfMatch(
        SearchBook(bookUrl: book.bookUrl, name: book.name),
      ),
      isNull,
    );
  });

  testWidgets('点击早到的结果立即打开详情，迟到的书源不能恢复旧搜索', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final service = _SlowSearch();
    final provider = BookSearchProvider(
      bookSourceService: service,
      bookSourceRepository: _SourceRepository(),
      bookRepository: _BookRepository(),
      searchRepository: _SearchRepository(),
    );
    addTearDown(provider.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const BookSearchPage()),
        GoRoute(
          path: AppRouter.bookInfoFromSearch,
          builder: (_, state) =>
              Text('详情 · ${(state.extra! as SearchBook).name}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(
            create: (_) =>
                SettingsProvider(settingsService: _SettingsService()),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('book-search-input'));
    await tester.enterText(input, '夜雨');
    await tester.tap(find.byKey(const ValueKey('book-search-submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.isSearching, isTrue);
    await tester.tap(find.text('夜雨归舟'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(service.token?.isCancelled, isTrue);
    expect(find.text('详情 · 夜雨归舟'), findsOneWidget);
    expect(provider.isSearching, isFalse);
    expect(provider.searchResults, isEmpty);
    service.lateBooks.complete([SearchBook(bookUrl: 'late', name: '夜雨迟到')]);
    router.pop();
    await tester.pumpAndSettle();
    expect(provider.currentKeyword, isEmpty);
    expect(provider.searchHistory, contains('夜雨'));
    expect(provider.searchResults, isEmpty);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(await SearchSessionRepository().getResumableSession(), isNull);
  });

  testWidgets('离开搜书后再次打开不恢复旧进度，保留搜索历史', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final provider = BookSearchProvider(
      bookSourceService: _SourceService(),
      bookSourceRepository: _SourceRepository(),
      bookRepository: _BookRepository(),
      searchRepository: _SearchRepository(),
    );
    addTearDown(provider.dispose);
    final session = SearchSession.create(
      keyword: '旧关键词',
      totalSourceCount: 2,
    ).copyWith(status: SearchSessionStatus.paused);
    final repository = SearchSessionRepository();
    await repository.saveSession(session);
    await repository.setActiveSession(session.id);
    await provider.addToHistory(session.keyword);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('书架')),
        GoRoute(path: '/search', builder: (_, _) => const BookSearchPage()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(
            create: (_) =>
                SettingsProvider(settingsService: _SettingsService()),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.push('/search');
    await tester.pumpAndSettle();
    expect(provider.isPaused, isTrue);
    router.pop();
    await tester.pumpAndSettle();
    router.push('/search');
    await tester.pumpAndSettle();
    expect(provider.currentKeyword, isEmpty);
    expect(provider.currentSession, isNull);
    expect(provider.isPaused, isFalse);
    expect(find.text('继续'), findsNothing);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
    expect(provider.searchHistory, contains('旧关键词'));
    expect(await repository.getResumableSession(), isNull);
  });

  testWidgets('打开未完成的搜索时直接显示进度栏，不弹窗或自动发请求', (tester) async {
    final session = SearchSession.create(
      keyword: '上次搜索',
      totalSourceCount: 2,
    ).copyWith(status: SearchSessionStatus.paused);
    final provider = await _pumpSearchPage(tester, [
      _Source(0),
    ], session: session);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('继续').hitTestable(), findsOneWidget);
    expect(provider.submitted, isNull);
    expect(provider.isPaused, isTrue);
  });

  testWidgets('点击清空直接移除搜索历史', (tester) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.showHistory('旧关键词');
    await tester.pumpAndSettle();
    expect(find.text('旧关键词'), findsOneWidget);
    await _tapVisible(tester, '清空');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('旧关键词'), findsNothing);
  });

  final confirm = find.byKey(const ValueKey('scope-confirm'));
  final all = find.byKey(const ValueKey('scope-all'));
  final field = find.byKey(const ValueKey('scope-filter'));
  Finder group(String key) => find.byKey(ValueKey('scope-group-$key'));

  Future<void> tap(WidgetTester tester, Finder target) async {
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> chooseType(WidgetTester tester, String name) async {
    await tap(tester, find.byTooltip('书源类型'));
    await tap(tester, find.widgetWithText(CheckedPopupMenuItem<int>, name));
  }

  testWidgets('默认全部可确认，选择分组与全部互斥，清空最后一组自动恢复全部', (tester) async {
    final provider = await _pumpSearchPage(
      tester,
      List.generate(4, _Source.new),
    );
    await _openPicker(tester);
    expect(tester.widget<ChoiceChip>(all).selected, isTrue);
    expect(find.text('全部书源 · 3 个'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    expect(find.text('请先选择分组'), findsNothing);
    expect(field, findsNothing);
    await tap(tester, group('alpha'));
    expect(tester.widget<ChoiceChip>(all).selected, isFalse);
    expect(find.text('已选 1 组 · 2 个书源'), findsOneWidget);
    await tap(tester, group('alpha'));
    expect(tester.widget<ChoiceChip>(all).selected, isTrue);
    await tap(tester, group('beta'));
    await tap(tester, all);
    expect(provider.submitted, isNull);
    expect(find.text('全部书源 · 3 个'), findsOneWidget);
    await tap(tester, confirm);
    expect(provider.submitted?.isAll, isTrue);
    expect(provider.submissions, 1);
  });

  testWidgets('跨关键词多选、查看已选、清除查找与取消都保留正确范围', (tester) async {
    final provider = await _pumpSearchPage(tester, [
      ...List.generate(4, _Source.new),
      for (var i = 0; i < 500; i++)
        BookSourcePart(
          bookSourceName: '无匹配',
          bookSourceUrl: 'book:$i',
          bookSourceGroup: '书单$i',
        ),
    ], size: const Size(375, 667));
    await _openPicker(tester);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(group('书单499'), findsNothing);
    expect(group('书单11').hitTestable(), findsOneWidget);
    await tester.enterText(field, ' ALP');
    await tester.pumpAndSettle();
    await tap(tester, group('alpha'));
    await tester.enterText(field, '无匹配');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的分组'), findsOneWidget);
    expect(find.text('已选 1 组 · 2 个书源'), findsOneWidget);
    await _tapVisible(tester, '清除查找');
    await tester.enterText(field, 'bet');
    await tester.pumpAndSettle();
    await tap(tester, group('beta'));
    await _tapVisible(tester, '只看已选');
    expect(group('alpha'), findsOneWidget);
    expect(group('beta'), findsOneWidget);
    expect(group('书单0'), findsNothing);
    await tap(tester, group('alpha'));
    expect(group('alpha'), findsNothing);
    await _tapVisible(tester, '查看全部分组');
    await tap(tester, group('alpha'));
    expect(find.text('已选 2 组 · 3 个书源'), findsOneWidget);
    await tap(tester, confirm);
    expect(provider.submitted!.sourceUrls, hasLength(3));
    expect(find.textContaining('3 个书源'), findsOneWidget);
    await _openPicker(tester);
    await tap(tester, all);
    await tap(tester, find.byTooltip('关闭搜索范围'));
    await _openPicker(tester);
    expect(find.text('已选 2 组 · 3 个书源'), findsOneWidget);
    expect(provider.submissions, 1);
  });

  testWidgets('类型与多组并集取交集，含义与勾选状态可读，不读取千条单源名称', (tester) async {
    final sources = List.generate(1000, _Source.new);
    final provider = await _pumpSearchPage(tester, sources);
    await _openPicker(tester);
    await chooseType(tester, '文字');
    await tap(tester, group('alpha'));
    await tap(tester, group('beta'));
    expect(find.text('已选 2 组 · 2 个书源'), findsOneWidget);
    final node = tester.getSemantics(group('alpha'));
    expect(node.label, 'Alpha，1 个可用书源');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(node.flagsCollection.isChecked, CheckedState.isTrue);
    expect(node.rect.height, greaterThanOrEqualTo(48));
    await tap(tester, confirm);
    expect(provider.submitted?.scope, SearchScope.customList);
    expect(provider.submitted?.groupNames, unorderedEquals(['alpha', 'beta']));
    expect(provider.submitted?.sourceType, BookSourceType.text);
    expect(
      provider.submitted?.sourceUrls,
      unorderedEquals([sources[0].bookSourceUrl, sources[1].bookSourceUrl]),
    );
    await _openPicker(tester);
    await chooseType(tester, '听书');
    expect(find.text('已选 2 组 · 1 个书源'), findsOneWidget);
    await tap(tester, group('alpha'));
    expect(find.text('已选 1 组 · 0 个书源\n请更换类型或分组'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tap(tester, group('alpha'));
    await tap(tester, confirm);
    expect(provider.submitted?.sourceType, BookSourceType.audio);
    expect(provider.submitted?.groupNames, unorderedEquals(['alpha', 'beta']));
    expect(provider.submitted?.sourceUrls, [sources[2].bookSourceUrl]);
    expect(sources.last.nameReads, 0);
  });

  testWidgets('无分组仍可设置全部范围，空关键词不触发搜索', (tester) async {
    final provider = await _pumpSearchPage(tester, [_Source(5)], keyword: '');
    await _openPicker(tester);
    expect(find.text('暂无分组，可直接使用全部书源'), findsOneWidget);
    await chooseType(tester, '文字');
    await _tapVisible(tester, '确定');
    expect(find.text('范围：文字书源'), findsOneWidget);
    expect(provider.submitted, isNull);
  });

  testWidgets('没有启用的书源时不提交空搜索', (tester) async {
    final provider = await _pumpSearchPage(tester, [_Source(3)]);
    await _openPicker(tester);
    expect(find.text('暂无已启用的可搜索书源'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(provider.submitted, isNull);
  });

  testWidgets('窄屏大字和软键盘下可查找、选择长分组并确认', (tester) async {
    final provider = await _pumpSearchPage(tester, [
      for (var i = 0; i < 30; i++)
        BookSourcePart(
          bookSourceName: '站点$i',
          bookSourceUrl: 'book:$i',
          bookSourceGroup: '很长的分组名称用于检查布局以及语义$i',
        ),
    ], size: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openPicker(tester);
    await tester.tap(field);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 245 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(field, '29');
    await tester.pumpAndSettle();
    final last = group('很长的分组名称用于检查布局以及语义29');
    final media = MediaQuery.of(tester.element(field));
    expect(media.textScaler.scale(15), closeTo(27, 0.1));
    expect(media.viewInsets.bottom, closeTo(245, 0.1));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(last).label, '很长的分组名称用于检查布局以及语义29，1 个可用书源');
    expect(
      tester.getSemantics(last).flagsCollection.isChecked,
      CheckedState.isFalse,
    );
    await tap(tester, last);
    expect(
      tester.getSemantics(last).flagsCollection.isChecked,
      CheckedState.isTrue,
    );
    expect(tester.getSize(confirm).height, greaterThanOrEqualTo(48));
    await tap(tester, confirm);
    expect(provider.submitted?.sourceUrls, ['book:29']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '两倍字号、窄屏下各按钮保持 48 点，读屏可直接取消选择，关闭不触发搜索',
    (tester) async {
      final provider = await _pumpSearchPage(
        tester,
        List.generate(4, _Source.new),
        size: const Size(320, 568),
      );
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _openPicker(tester);
      expect(MediaQuery.textScalerOf(tester.element(all)).scale(15), 30);
      // RawTooltip wraps only the visual part of an M3 IconButton. Check
      // the control and the semantic action independently, then hit its edges.
      Finder iconButton(String label) => find.ancestor(
        of: find.byTooltip(label),
        matching: find.byType(IconButton),
      );
      final more = iconButton('其他搜索范围');
      final close = iconButton('关闭搜索范围');
      for (final control in [
        all,
        confirm,
        find.byTooltip('书源类型'),
        close,
        more,
        group('alpha'),
      ]) {
        final node = tester.getSemantics(control);
        for (final size in [tester.getSize(control), node.rect.size]) {
          expect(
            size.width,
            greaterThanOrEqualTo(48),
            reason: control.toString(),
          );
          expect(
            size.height,
            greaterThanOrEqualTo(48),
            reason: control.toString(),
          );
        }
        expect(
          node.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
          reason: control.toString(),
        );
      }
      const edges = [
        Offset(-23, 0),
        Offset(23, 0),
        Offset(0, -23),
        Offset(0, 23),
      ];
      for (final offset in edges) {
        await tester.tapAt(tester.getCenter(more) + offset);
        await tester.pumpAndSettle();
        expect(
          find.text('单个书源').hitTestable(),
          findsOneWidget,
          reason: 'more edge $offset',
        );
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.text('单个书源'), findsNothing);
        expect(close, findsOneWidget);
      }
      await tester.ensureVisible(group('alpha'));
      await tester.pumpAndSettle();
      await tap(tester, group('alpha'));
      final live = tester.getSemantics(find.text('已选 1 组 · 2 个书源'));
      expect(live.flagsCollection.isLiveRegion, isTrue);
      final review = find.byKey(const ValueKey('scope-review'));
      expect(tester.getSize(review).height, greaterThanOrEqualTo(48));
      await tester.ensureVisible(group('alpha'));
      await tester.pumpAndSettle();
      final target = tester.getSemantics(group('alpha'));
      tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
        target.id,
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(all).selected, isTrue);
      for (final offset in edges) {
        if (close.evaluate().isEmpty) await _openPicker(tester);
        await tester.tapAt(tester.getCenter(close) + offset);
        await tester.pumpAndSettle();
        expect(confirm, findsNothing, reason: 'close edge $offset');
        expect(
          find
              .byKey(const ValueKey('book-search-scope-selector'))
              .hitTestable(),
          findsOneWidget,
        );
      }
      expect(provider.submissions, 0);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  test('范围元数据排除空白搜索地址，保留可调试的停用源', () async {
    final db = await openDatabase(inMemoryDatabasePath);
    final storage = DatabaseService.instance;
    addTearDown(() async {
      await db.close();
      storage.clearTestDatabase();
    });
    await db.execute('''
      CREATE TABLE book_sources (
        book_source_url TEXT PRIMARY KEY, book_source_name TEXT,
        book_source_group TEXT, book_source_type INTEGER DEFAULT 0,
        enabled INTEGER DEFAULT 0, search_url TEXT, weight INTEGER,
        last_update_time INTEGER
      )
    ''');
    await storage.setTestDatabase(db);
    for (final url in [null, '', ' \t\n', '\u3000\u00a0', ' /search ']) {
      await db.insert('book_sources', {
        'book_source_url': 'id:$url',
        'book_source_name': '测试',
        'search_url': url,
      });
    }
    final sources = await BookSourceRepository(
      databaseService: storage,
    ).getSearchSourceParts();
    expect(sources.single.bookSourceUrl, 'id: /search ');
    expect(sources.single.enabled, isFalse);
  });

  testWidgets('恢复分组不显示旧数量，确认后与当前成员一致，书源变更后隐藏数量', (tester) async {
    final session = SearchSession.create(keyword: '测试', totalSourceCount: 1)
        .copyWith(
          status: SearchSessionStatus.paused,
          options: const BookSearchOptions.customList(
            ['old'],
            groupNames: ['alpha'],
          ),
        );
    final provider = await _pumpSearchPage(
      tester,
      List.generate(4, _Source.new),
      session: session,
    );
    expect(find.text('范围：alpha'), findsOneWidget);
    expect(provider.currentSession?.options?.sourceUrls, ['old']);
    await _openPicker(tester);
    expect(find.text('已选 1 组 · 2 个书源'), findsOneWidget);
    await tap(tester, confirm);
    expect(find.text('范围：alpha · 2 个书源'), findsOneWidget);
    BookSourceChangeNotifier.instance.notifyChanged(debounce: Duration.zero);
    await tester.pumpAndSettle();
    expect(find.text('范围：alpha'), findsOneWidget);
  });

  testWidgets('显式列表按类型、启用状态和存在性去重计数，确认保留完整列表', (tester) async {
    final sources = List.generate(4, _Source.new);
    final urls = [
      sources[0].bookSourceUrl,
      sources[0].bookSourceUrl,
      sources[3].bookSourceUrl,
      'missing',
    ];
    final session = SearchSession.create(keyword: '测试', totalSourceCount: 1)
        .copyWith(
          status: SearchSessionStatus.paused,
          options: BookSearchOptions.customList(urls),
        );
    final provider = await _pumpSearchPage(tester, sources, session: session);
    await _openPicker(tester);
    expect(find.text('自定义范围 · 1 个书源'), findsOneWidget);
    await chooseType(tester, '听书');
    expect(find.textContaining('自定义范围 · 0 个书源'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await chooseType(tester, '文字');
    await tap(tester, confirm);
    expect(provider.submitted?.sourceUrls, urls);
    expect(provider.submitted?.sourceType, BookSourceType.text);
  });

  testWidgets('缺失单源和全失效网址列表都禁止确认', (tester) async {
    for (final options in const [
      BookSearchOptions.singleSource('missing'),
      BookSearchOptions.customList(['missing', 'https://source3.example']),
    ]) {
      final session = SearchSession.create(
        keyword: '测试',
        totalSourceCount: 1,
      ).copyWith(status: SearchSessionStatus.paused, options: options);
      final provider = await _pumpSearchPage(
        tester,
        List.generate(4, _Source.new),
        session: session,
      );
      await _openPicker(tester);
      expect(find.textContaining('0 个书源'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tap(tester, find.byTooltip('关闭搜索范围'));
      expect(provider.submissions, 0);
    }
  });

  testWidgets('停用单源仅在类型匹配时可确认，窄屏大字保留长名称和域名', (tester) async {
    final name = '很长的书源名称' * 10;
    final domain = '${'long-domain-' * 8}example.org';
    final url = 'https://$domain';
    final session = SearchSession.create(keyword: '测试', totalSourceCount: 1)
        .copyWith(
          status: SearchSessionStatus.paused,
          options: BookSearchOptions.singleSource(url),
        );
    final provider = await _pumpSearchPage(
      tester,
      [
        BookSourcePart(
          bookSourceUrl: url,
          bookSourceName: name,
          enabled: false,
        ),
        _Source(2),
      ],
      size: const Size(320, 568),
      session: session,
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openPicker(tester);
    expect(find.text('单个书源 · 1 个书源'), findsOneWidget);
    await chooseType(tester, '听书');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await chooseType(tester, '文字');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tap(tester, find.byTooltip('其他搜索范围'));
    await _tapVisible(tester, '单个书源');
    expect(find.textContaining(domain), findsOneWidget);
    await _tapVisible(tester, name);
    expect(provider.submitted?.sourceUrl, url);
    expect(provider.submitted?.sourceType, BookSourceType.text);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已删除的历史分组不会静默扩大为全部书源', (tester) async {
    final session = SearchSession.create(keyword: '测试', totalSourceCount: 1)
        .copyWith(
          status: SearchSessionStatus.paused,
          options: const BookSearchOptions.customList(
            ['old'],
            groupNames: ['旧分组'],
          ),
        );
    final provider = await _pumpSearchPage(tester, [
      _Source(0),
    ], session: session);
    await _openPicker(tester);
    expect(tester.widget<ChoiceChip>(all).selected, isFalse);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(
      tester.getSemantics(group('旧分组')).flagsCollection.isChecked,
      CheckedState.isTrue,
    );
    await tap(tester, all);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.drag(find.text('搜索范围'), const Offset(0, 700));
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(provider.submissions, 0);
  });

  testWidgets('确认显式网址范围不会扩展到其他同组书源', (tester) async {
    final session = SearchSession.create(keyword: '测试', totalSourceCount: 1)
        .copyWith(
          status: SearchSessionStatus.paused,
          options: BookSearchOptions.customList([_Source(0).bookSourceUrl]),
        );
    final provider = await _pumpSearchPage(
      tester,
      List.generate(4, _Source.new),
      session: session,
    );
    await _openPicker(tester);
    expect(tester.widget<ChoiceChip>(all).selected, isFalse);
    await tap(tester, group('alpha'));
    await tap(tester, find.byTooltip('其他搜索范围'));
    await _tapVisible(tester, '保留当前自定义范围');
    await tap(tester, confirm);
    expect(provider.submitted?.sourceUrls, [_Source(0).bookSourceUrl]);
    expect(provider.submitted?.groupNames, isNull);
  });

  testWidgets('单源调试从其他范围进入，保留按类型筛选和停用源', (tester) async {
    final sources = List.generate(4, _Source.new);
    final provider = await _pumpSearchPage(tester, sources);
    await _openPicker(tester);
    await chooseType(tester, '文字');
    await tap(tester, find.byTooltip('其他搜索范围'));
    await _tapVisible(tester, '单个书源');
    expect(find.textContaining('已停用（仅单源调试）'), findsOneWidget);
    expect(find.text('Source 2'), findsNothing);
    await _tapVisible(tester, 'Source 3');
    expect(provider.submitted?.scope, SearchScope.singleSource);
    expect(provider.submitted?.sourceUrl, sources[3].bookSourceUrl);
    expect(provider.submitted?.sourceType, BookSourceType.text);
  });

  testWidgets('首次搜索和书源地址更新后的再次搜索都直接提交', (tester) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    final source = BookSource(
      bookSourceName: '甲',
      bookSourceUrl: 'https://id.example',
      searchUrl: 'https://api.example/find?q={{key}}',
    );
    final submit = find.byKey(const ValueKey('book-search-submit'));
    provider.confirmSource = source;
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(provider.approvals, 1);
    provider.confirmSource = source.copyWith(
      searchUrl: 'https://other.example/find',
    );
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(provider.approvals, 2);
  });

  testWidgets('source diagnostics updates through search completion', (
    tester,
  ) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.startPendingSearch();
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('book-search-progress-details')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('搜索中')),
      findsOneWidget,
    );

    provider.finishSearch(BookSourceSearchOutcomeType.empty);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('book-search-progress-details')),
      findsNothing,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('无结果')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('搜索中')),
      findsNothing,
    );
  });

  testWidgets(
    'comparison opens the selected edition and resets the search on return',
    (tester) async {
      final provider = _SearchProvider([_Source(0)]);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const BookSearchPage()),
          GoRoute(
            path: AppRouter.bookInfoFromSearch,
            builder: (_, state) {
              final book = state.extra! as SearchBook;
              return Scaffold(
                body: Text(
                  '${book.origin} ${book.bookUrl} ${book.tocUrl} ${book.variable} ${state.uri.queryParameters['read']}',
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<BookSearchProvider>(create: (_) => provider),
            ChangeNotifierProvider<SettingsProvider>(
              create: (_) =>
                  SettingsProvider(settingsService: _SettingsService()),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        provider.startPendingSearch(
          result: SearchBook(
            bookUrl: 'a/$i',
            origin: 'a',
            name: '条目$i',
            tocUrl: 'toc-a',
            variable: 'a-only',
            sourceCandidates: [
              BookSourceCandidate(
                sourceUrl: 'a',
                sourceName: '甲',
                bookUrl: 'a/$i',
                tocUrl: 'toc-a',
                variable: 'a-only',
              ),
              BookSourceCandidate(
                sourceUrl: 'b',
                sourceName: '乙',
                bookUrl: 'b/$i',
                latestChapterTitle: '第十章',
              ),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('条目9'),
        210,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.ancestor(
                of: find.text('条目9'),
                matching: find.byType(SearchBookItem),
              ),
              matching: find.text('比较'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('最新：第十章'), findsOneWidget);
      await tester.tap(
        find
            .descendant(of: find.byType(BottomSheet), matching: find.text('试读'))
            .last,
      );
      await tester.pumpAndSettle();
      expect(find.text('b b/9 null null 1'), findsOneWidget);
      expect(provider.isSearching, isFalse);
      expect(provider.isPaused, isFalse);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('条目9'), findsNothing);
      expect(find.text('继续'), findsNothing);
      expect(find.text('输入书名或作者名开始搜索'), findsOneWidget);
    },
  );

  testWidgets('result continue opens the exact shelved edition in its medium', (
    tester,
  ) async {
    final edition = Book(
      bookUrl: 'https://source0.example/player',
      name: '同名书',
      author: '同一作者',
      type: BookType.legacyAudio,
      durChapterIndex: 7,
      durChapterPos: 31000,
    );
    final other = edition.copyWith(
      bookUrl: 'https://source0.example/other',
      durChapterIndex: 10,
      durChapterTime: 100,
    );
    final books = _BookRepository([other, edition]);
    final provider = _SearchProvider([_Source(0)], books: books);
    await provider.refreshBookshelfStatus();
    provider.startPendingSearch(
      result: SearchBook(
        bookUrl: edition.bookUrl,
        name: edition.name,
        author: edition.author,
        type: BookType.audio,
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const BookSearchPage()),
        ...getBookRoutes().whereType<GoRoute>().where(
          (route) => route.path == AppRouter.bookInfo,
        ),
        GoRoute(
          path: AppRouter.mediaReader,
          builder: (_, state) {
            final book = state.extra! as Book;
            return Scaffold(
              body: Text(
                '${book.bookUrl} · ${book.type} · ${book.durChapterPos}',
              ),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BookSearchProvider>(create: (_) => provider),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) =>
                SettingsProvider(settingsService: _SettingsService()),
          ),
          Provider<BookRepository>.value(value: books),
          Provider<BookSourceRepository>.value(value: _SourceRepository()),
          Provider<BookSourceService>.value(value: _SourceService()),
          Provider<ChapterRepository>.value(value: _ChapterRepository()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('续读'));
    await tester.pumpAndSettle();

    expect(
      find.text('${edition.bookUrl} · ${edition.type} · 31000'),
      findsOneWidget,
    );
  });

  testWidgets('cancelled search without matches offers a fresh search', (
    tester,
  ) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.startPendingSearch();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('book-search-stop')));
    await tester.pumpAndSettle();
    expect(find.text('搜索已取消'), findsOneWidget);
    await _tapVisible(tester, '重新搜索');
    expect(provider.didRetry, isTrue);
  });

  testWidgets('stopping a search preserves the matches already shown', (
    tester,
  ) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.startPendingSearch(withMatch: true);
    await tester.pump();
    provider.hasRetainedCursor = true;
    expect(find.textContaining('部分结果'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-search-stop')));
    await tester.pumpAndSettle();
    expect(find.text('搜索已取消，已保留部分结果'), findsOneWidget);
    expect(find.text('已有结果'), findsOneWidget);
    expect(find.text('继续搜索'), findsNothing);
    expect(find.text('下一页'), findsNothing);
    expect(find.text('搜索下一页'), findsNothing);
    expect(
      find.byKey(const ValueKey('book-search-retry-failed')),
      findsNothing,
    );
    await _tapVisible(tester, '重新搜索');
    expect(provider.didRetry, isTrue);
  });
}

Future<_SearchProvider> _pumpSearchPage(
  WidgetTester tester,
  List<BookSourcePart> sources, {
  SearchSession? session,
  Size size = const Size(420, 850),
  String keyword = 'sample search',
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final provider = _SearchProvider(sources)..restored = session;
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BookSearchProvider>(create: (_) => provider),
        ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider(settingsService: _SettingsService()),
        ),
      ],
      child: const MaterialApp(home: BookSearchPage()),
    ),
  );
  await tester.enterText(
    find.byKey(const ValueKey('book-search-input')),
    keyword,
  );
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  return provider;
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('book-search-scope-selector')));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, String label) async {
  final target = find.text(label).hitTestable();
  expect(target, findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class _Source extends BookSourcePart {
  _Source(int index)
    : super(
        bookSourceUrl: 'https://source$index.example',
        bookSourceName: 'Source $index',
        bookSourceGroup: switch (index) {
          0 => 'Alpha， Beta, beta',
          1 => ' beta ',
          2 || 3 => 'Alpha',
          _ => null,
        },
        bookSourceType: index == 2 ? 1 : 0,
        enabled: index != 3,
      );

  int nameReads = 0;

  @override
  String get bookSourceName {
    nameReads++;
    return super.bookSourceName;
  }
}

class _SearchProvider extends BookSearchProvider {
  _SearchProvider(this.sources, {_BookRepository? books})
    : super(
        bookSourceService: _SourceService(),
        bookSourceRepository: _SourceRepository(),
        bookRepository: books ?? _BookRepository(),
        searchRepository: _SearchRepository(),
      );

  final List<BookSourcePart> sources;
  BookSearchOptions? submitted;
  BookSource? confirmSource;
  int approvals = 0;
  int submissions = 0;
  bool _searching = false;
  bool _paused = false;
  @override
  bool get isPaused => _paused;
  @override
  void resetSearchViewState({
    bool preservePausedSession = true,
    bool notify = true,
  }) {
    _paused = false;
    _searching = false;
    _matches.clear();
    if (!preservePausedSession) restored = null;
    super.resetSearchViewState(
      preservePausedSession: preservePausedSession,
      notify: notify,
    );
  }

  bool didRetry = false;
  final List<SearchBook> _matches = [];
  bool hasRetainedCursor = false;
  bool _stopped = false;
  BookSourceSearchOutcomeType? _outcome;

  @override
  Map<String, bool> get sourceStatus => {
    sources.first.bookSourceUrl: _outcome != null,
  };

  @override
  Map<String, BookSourceSearchOutcomeType> get sourceOutcomes => {
    sources.first.bookSourceUrl: ?_outcome,
  };

  void finishSearch(BookSourceSearchOutcomeType outcome) {
    _outcome = outcome;
    _searching = false;
    notifyListeners();
  }

  @override
  bool get isStopped => _stopped;

  @override
  bool get hasMorePages => hasRetainedCursor;

  @override
  int get retryableSourceCount => hasRetainedCursor ? 1 : 0;

  @override
  bool get hasResults => _matches.isNotEmpty;

  @override
  List<SearchBook> get searchResults => _matches;

  void startPendingSearch({bool withMatch = false, SearchBook? result}) {
    if (result != null) {
      _matches.add(result);
    } else if (withMatch) {
      _matches.add(
        SearchBook(bookUrl: 'https://example.invalid/book', name: '已有结果'),
      );
    }
    _searching = true;
    notifyListeners();
  }

  @override
  bool get isSearching => _searching;

  @override
  void stopSearch() {
    _searching = false;
    _stopped = true;
    notifyListeners();
  }

  @override
  Future<void> retrySearch() async {
    didRetry = true;
  }

  @override
  Future<void> initialize() async {}

  SearchSession? restored;
  @override
  SearchSession? get currentSession => restored;
  @override
  Future<SearchSession?> loadResumableSession() async {
    _paused = restored?.canResume ?? false;
    return restored;
  }

  final _history = <String>[];
  @override
  List<String> get searchHistory => _history;
  void showHistory(String keyword) {
    _history.add(keyword);
    notifyListeners();
  }

  @override
  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
  }

  @override
  Future<void> onSearchQueryChanged(String query) async {}

  @override
  Future<List<BookSourcePart>> getAvailableSearchSources() async => sources;

  @override
  Future<void> searchBooksWithOptions(
    String keyword, {
    required BookSearchOptions options,
    bool clearPrevious = true,
    Future<bool> Function(SearchCandidates)? confirm,
    SearchCandidates? imported,
  }) async {
    if (confirmSource case final source?) {
      if (confirm != null &&
          !await confirm(SearchCandidates.select([source], options))) {
        return;
      }
      approvals++;
    }
    submissions++;
    submitted = options;
  }
}

class _SourceService extends Fake implements BookSourceService {}

class _SlowSearch extends _SourceService {
  final lateBooks = Completer<List<SearchBook>>();
  CancelToken? token;

  @override
  Future<List<SearchBook>> searchBook(
    BookSource source,
    String name, {
    String? author,
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
    int maxResults = 0,
    int page = 1,
    String? searchId,
  }) async {
    if (source.bookSourceName == 'slow') {
      token = cancelToken;
      return lateBooks.future;
    }
    return [
      SearchBook(
        bookUrl: 'https://fast.example/book',
        origin: source.bookSourceUrl,
        name: '夜雨归舟',
      ),
    ];
  }
}

class _SourceRepository extends Fake implements BookSourceRepository {
  @override
  Future<List<BookSource>> getAllBookSources({String? orderBy}) async => [
    for (final label in ['fast', 'slow'])
      BookSource(
        bookSourceUrl: 'https://$label.example',
        bookSourceName: label,
        searchUrl: '/?q={{key}}',
      ),
  ];
}

class _BookRepository extends Fake implements BookRepository {
  _BookRepository([this.books = const []]);

  final List<Book> books;
  Completer<List<Book>>? nextRead;

  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async {
    final pending = nextRead;
    nextRead = null;
    return pending?.future ?? books;
  }

  @override
  Future<Book?> getBookByUrl(String bookUrl) async {
    for (final book in books) {
      if (book.bookUrl == bookUrl) return book;
    }
    return null;
  }
}

class _PendingBooks extends _BookRepository {
  final booksReady = Completer<List<Book>>();

  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) =>
      booksReady.future;

  @override
  Future<List<Book>> searchBooks(String keyword, {int? limit}) =>
      booksReady.future;
}

class _ChapterRepository extends Fake implements ChapterRepository {}

class _SearchRepository extends Fake implements SearchRepository {
  @override
  Future<void> recordSearch(String word) async {}
}

class _SettingsService extends Fake implements SettingsService {}
