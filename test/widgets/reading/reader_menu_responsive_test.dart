import 'dart:ui';

import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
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
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mockito/mockito.dart';

import '../../test_utils/source_change_mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Construct the service outside the widget-test fake async zone. Its shared
  // JavaScript engine owns a long-lived housekeeping timer.
  final readingService = BookReadingService();

  final networkReadingService = _NetworkReadingService();
  final downloadService = _DownloadReadingService();

  Future<void> openDownloads(WidgetTester tester) async {
    final download = find.byKey(const ValueKey('reader-more-download'));
    expect(
      find.byKey(const ValueKey('reader-menu-action-download')),
      findsNothing,
    );
    expect(find.text('下载'), findsNothing);
    expect(download, findsNothing);
    await tester.tap(find.byKey(const ValueKey('reader-menu-action-more')));
    await tester.pumpAndSettle();
    expect(find.text('更多操作'), findsOneWidget);
    expect(find.text('下载书籍'), findsOneWidget);
    await tester.ensureVisible(download);
    await tester.pumpAndSettle();
    expect(tester.getSize(download).height, greaterThanOrEqualTo(48));
    expect(download.hitTestable(), findsOneWidget);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(find.text('离线下载'), findsOneWidget);
  }

  testWidgets('从更多下载正文，跳过卷标题，失败只重试未完成的章节', (tester) async {
    final provider = await _createProvider(downloadService);
    addTearDown(provider.dispose);
    final cache = _Downloads();
    addTearDown(cache.dispose);
    await _pumpReaderMenu(
      tester,
      provider: provider,
      cache: cache,
      size: const Size(375, 667),
      textScale: 1,
    );
    await openDownloads(tester);
    await tester.tap(find.text('下载全书'));
    await tester.pumpAndSettle();
    expect(cache.tasks.single.chapterIndexes, [0, 2, 3]);
    expect(find.text('下载全书'), findsNothing);
    await tester.tap(find.byTooltip('关闭下载面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载书籍'));
    await tester.pumpAndSettle();
    expect(find.text('暂停下载'), findsOneWidget);
    cache.failLast();
    cache.directory.insert(0, '/new');
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试未完成章节'));
    await tester.pumpAndSettle();
    expect(cache.tasks.single.chapterIndexes, [4]);
    expect(cache.tasks.single.chapterUrls.values, ['/3']);
    expect(provider.currentChapterIndex, 0);
  });

  testWidgets('下载面板在窄屏大字下限制长书名并提示重新选择失效范围', (tester) async {
    final title = '很长的书名' * 40;
    final reading = _DownloadReadingService()..title = title;
    final provider = await _createProvider(reading);
    addTearDown(provider.dispose);
    final cache = _Downloads();
    addTearDown(cache.dispose);
    await _pumpReaderMenu(
      tester,
      provider: provider,
      cache: cache,
      size: const Size(320, 568),
      textScale: 2,
    );
    await openDownloads(tester);
    final heading = find.text('《$title》 · 3 章');
    expect(tester.getSize(heading).height, lessThan(110));
    final all = find.text('下载全书');
    await tester.ensureVisible(all);
    await tester.tap(all);
    await tester.pumpAndSettle();
    cache.failLast();
    cache.directory.remove('/3');
    await tester.pumpAndSettle();
    final retry = find.text('重试未完成章节');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.textContaining('重新选择范围'), findsOneWidget);
    expect(find.text('下载全书'), findsOneWidget);
    expect(cache.tasks.single.failedIndexes, [3]);
    expect(tester.takeException(), isNull);
  });

  final reversedService = _ReversedReadingService();
  testWidgets('倒序目录从当前章下载时使用书源原始索引，跳过分卷', (tester) async {
    final provider = await _createProvider(reversedService);
    addTearDown(provider.dispose);
    final cache = _Downloads();
    addTearDown(cache.dispose);
    await _pumpReaderMenu(
      tester,
      provider: provider,
      cache: cache,
      size: const Size(320, 568),
      textScale: 1.6,
    );
    await openDownloads(tester);
    final remaining = find.text('从本章到结尾 · 2 章');
    await tester.ensureVisible(remaining);
    await tester.tap(remaining);
    await tester.pumpAndSettle();
    expect(cache.tasks.single.chapterIndexes, [1, 0]);
    expect(cache.tasks.single.chapterUrls.values, ['/1', '/0']);
    expect(provider.currentChapterIndex, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('网络书在窄屏大字下仍可直接点击换源入口', (tester) async {
    final provider = await _createProvider(networkReadingService);
    addTearDown(provider.dispose);
    const size = Size(320, 568);
    await _pumpReaderMenu(tester, provider: provider, size: size, textScale: 2);
    _expectQuickActionsReachable(tester, size);
    _expectFloatingShortcuts(tester, size);
    _expectReachableTarget(
      tester,
      find.byKey(const ValueKey('reader-menu-action-change-source')),
      size,
    );
  });

  testWidgets('目录保留单击入口，点击正文可退出阅读菜单', (tester) async {
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    var tocOpens = 0;
    var dismissals = 0;
    await _pumpReaderMenu(
      tester,
      provider: provider,
      size: const Size(390, 844),
      textScale: 1,
      onShowChapterList: () => tocOpens++,
      onClose: () => dismissals++,
    );

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-toc')));
    await tester.pumpAndSettle();
    expect(tocOpens, 1);
    expect(dismissals, 0);

    final shortcut = find.byKey(const ValueKey('reader-menu-action-day-night'));
    await tester.tapAt(Offset(195, tester.getCenter(shortcut).dy));
    await tester.pumpAndSettle();
    expect(dismissals, 1);
  });

  testWidgets('减少动态效果时阅读菜单不滑入，轻点正文立即关闭', (tester) async {
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    var closes = 0;
    await _pumpReaderMenu(
      tester,
      provider: provider,
      size: const Size(390, 844),
      textScale: 1,
      disableAnimations: true,
      onClose: () => closes++,
    );
    final menu = find.byType(ReaderMenuWidget);
    final transitions = tester.widgetList<SlideTransition>(
      find.descendant(of: menu, matching: find.byType(SlideTransition)),
    );
    expect(transitions, isNotEmpty);
    for (final transition in transitions) {
      expect(transition.position, isA<AlwaysStoppedAnimation<Offset>>());
      expect(transition.position.value, Offset.zero);
    }
    await tester.tapAt(const Offset(195, 385));
    expect(closes, 1);
  });

  testWidgets('矮横屏缩小快捷键间距并保持居中', (tester) async {
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    const landscape = Size(667, 375);
    await _pumpReaderMenu(
      tester,
      provider: provider,
      size: landscape,
      textScale: 2,
    );
    final top = find.byKey(const ValueKey('reader-top-chrome'));
    final tray = find.byKey(const ValueKey('reader-quick-actions-bar-surface'));
    final band = tester.getTopLeft(tray).dy - tester.getBottomRight(top).dy;
    final shorter = Size(landscape.width, landscape.height - band + 112);
    await tester.binding.setSurfaceSize(shorter);
    await tester.pumpAndSettle();

    _expectFloatingShortcuts(tester, shorter);
    final day = find.byKey(const ValueKey('reader-menu-action-day-night'));
    final mark = find.byKey(const ValueKey('reader-menu-action-bookmark'));
    expect(
      tester.getCenter(mark).dy - tester.getCenter(day).dy,
      closeTo(56, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('换源阅读器面板搜索结束后可点击更多继续搜索', (tester) async {
    final reader = await _createProvider(networkReadingService);
    addTearDown(reader.dispose);

    final bookRepository = MockBookRepository();
    final sourceRepository = MockBookSourceRepository();
    final chapterRepository = MockChapterRepository();
    final chapterCacheRepository = MockChapterCacheRepository();
    final sourceService = MockBookSourceService();
    final sources = [
      for (var index = 0; index < 100; index++)
        BookSource(
          bookSourceUrl: 'https://source$index.example',
          bookSourceName: '书源$index',
        ),
    ];
    when(bookRepository.getBookByUrl(any)).thenAnswer((_) async => null);
    when(chapterRepository.getChapterCount(any)).thenAnswer((_) async => 0);
    when(
      sourceRepository.getBookSourceByUrl(any),
    ).thenAnswer((_) async => null);
    when(sourceService.getEnabledSources()).thenAnswer((_) async => sources);
    when(
      sourceService.searchBook(
        any,
        any,
        author: anyNamed('author'),
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
        maxResults: anyNamed('maxResults'),
        page: anyNamed('page'),
        searchId: anyNamed('searchId'),
      ),
    ).thenAnswer((invocation) async {
      final source = invocation.positionalArguments.first as BookSource;
      final query = invocation.positionalArguments[1] as String;
      final author = invocation.namedArguments[#author] as String? ?? '';
      return [
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book',
          name: query,
          author: author,
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
    });
    final changeSource = ChangeSourceProvider(
      bookRepository: bookRepository,
      bookSourceRepository: sourceRepository,
      chapterRepository: chapterRepository,
      chapterCacheRepository: chapterCacheRepository,
      bookSourceService: sourceService,
      getSourceSettings: () => const SourceSettings(
        changeSourceTimeout: 15,
        searchBatchSize: 16,
        maxSearchConcurrent: 9,
        searchResultBatchSize: 20,
      ),
    );
    addTearDown(changeSource.dispose);

    await _pumpReaderMenu(
      tester,
      provider: reader,
      size: const Size(390, 844),
      textScale: 1,
      changeSourceProvider: changeSource,
    );
    await tester.tap(
      find.byKey(const ValueKey('reader-menu-action-change-source')),
    );
    await tester.pumpAndSettle();

    expect(changeSource.isSearching, isFalse);
    expect(changeSource.searchProgress, lessThan(changeSource.totalSources));
    expect(changeSource.hasMoreSources, isTrue);
    final more = find.descendant(
      of: find.byKey(const ValueKey('reader-bottom-panel-chrome')),
      matching: find.byKey(const ValueKey('change-source-load-more')),
    );
    expect(more.hitTestable(), findsOneWidget);

    final progressBeforeLoadMore = changeSource.searchProgress;
    await tester.tap(more.hitTestable());
    await tester.pumpAndSettle();

    expect(changeSource.searchProgress, greaterThan(progressBeforeLoadMore));
    expect(changeSource.hasMoreSources, isTrue);

    final query = find.byKey(const ValueKey('change-source-filter-query'));
    await tester.enterText(query, '书源99');
    tester.view.viewInsets = FakeViewPadding(
      bottom: 320 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);
    expect(field.controller.text, '书源99');
    expect(find.text('书源99'), findsNWidgets(2));
    expect(changeSource.searchProgress, lessThan(100));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.enterText(query, '');
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('change-source-list'));
    for (var i = 0; i < 5 && changeSource.hasMoreSources; i++) {
      final before = changeSource.searchProgress;
      await tester.drag(list, const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(changeSource.searchProgress, greaterThan(before));
      expect(changeSource.searchProgress - before, lessThanOrEqualTo(28));
    }
    expect(changeSource.searchProgress, 100);
    expect(changeSource.searchResults, hasLength(100));
    expect(changeSource.hasMoreSources, isFalse);
  });

  const sizes = <Size>[
    Size(320, 568),
    Size(390, 844),
    Size(844, 390),
    Size(568, 320),
    Size(667, 375),
    Size(1024, 768),
  ];
  const textScales = <double>[1.0, 1.3, 2.0];

  for (final size in sizes) {
    for (final textScale in textScales) {
      testWidgets(
        'reader panels remain reachable at ${size.width.toInt()}x${size.height.toInt()} '
        'and ${textScale}x text',
        (tester) async {
          final provider = await _createProvider(readingService);
          addTearDown(provider.dispose);
          await _pumpReaderMenu(
            tester,
            provider: provider,
            size: size,
            textScale: textScale,
          );

          expect(
            tester.takeException(),
            isNull,
            reason: 'The closed reader menu must lay out without exceptions.',
          );

          final settingsAction = find.byKey(
            const ValueKey('reader-menu-action-settings'),
          );
          _expectReachableTarget(tester, settingsAction, size);
          _expectFloatingShortcuts(tester, size);
          _expectMaxChromeWidth(
            tester,
            find.byKey(const ValueKey('reader-top-chrome')),
          );
          _expectMaxChromeWidth(
            tester,
            find.byKey(const ValueKey('reader-progress-chrome')),
          );
          _expectMaxChromeWidth(
            tester,
            find.byKey(const ValueKey('reader-quick-actions-chrome')),
          );
          await tester.tap(settingsAction);
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Opening settings must not overflow at this size/scale.',
          );

          _expectReachableTarget(
            tester,
            find.byKey(const ValueKey('reader-settings-close-button')),
            size,
          );
          _expectMaxChromeWidth(
            tester,
            find.byKey(const ValueKey('reader-bottom-panel-chrome')),
          );
          _expectQuickActionsReachable(tester, size);

          Future<void> tapControl(String key) async {
            final control = find.byKey(ValueKey(key));
            await tester.ensureVisible(control);
            await tester.pumpAndSettle();
            _expectReachableTarget(tester, control, size);
            await tester.tap(control);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: key);
          }

          Future<void> back() => tapControl('reader-panel-back-button');

          await tapControl('reader-font-size-increase');
          await tapControl('reader-settings-open-paper');
          await tapControl('reader-paper-parchment');
          await back();
          await tapControl('reader-settings-open-presets');
          await tapControl('reader-typography-preset-compact');
          await back();
          await tapControl('reader-settings-open-brightness');
          await tapControl('reader-brightness-reset');
          await back();
          final compactPanel = size.height < 620;
          if (compactPanel) {
            expect(
              find.byKey(const ValueKey('reader-menu-direct-actions')),
              findsNothing,
            );
            await tapControl('reader-settings-close-button');
          }
          await tapControl('reader-menu-action-day-night');
          await tapControl('reader-menu-action-day-night');
          if (compactPanel) await tapControl('reader-menu-action-settings');
          await tapControl('reader-settings-open-spacing');
          await tapControl('reader-letter-spacing-increase');
          await tapControl('reader-font-picker-button');
          await tester.ensureVisible(find.text('下一组'));
          await tester.tap(find.text('下一组'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('黑体'));
          await tester.tap(find.text('黑体'));
          await tester.pumpAndSettle();
          expect(provider.readConfig.textFont, 'Heiti SC');
          await back(); // 字体 → 字体与间距
          await back(); // 字体与间距 → 排版
          await tapControl('reader-settings-open-layout');
          await tapControl('reader-align-center');
          await tapControl('reader-top-margin-increase');
          await tapControl('reader-settings-row-display-battery');
          await tapControl('reader-animation-none');
          await tapControl('reader-settings-undo');

          await tester.tap(
            find.byKey(const ValueKey('reader-settings-close-button')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('reader-menu-action-change-source')),
            findsNothing,
          );
          await _exercisePanel(
            tester,
            viewportSize: size,
            actionKey: 'reader-menu-action-read-aloud',
            actionSemanticsLabel: '朗读',
            panelContent: find.byKey(
              const ValueKey('reader-read-aloud-play-button'),
            ),
            panelName: '朗读',
          );
          await _exercisePanel(
            tester,
            viewportSize: size,
            actionKey: 'reader-menu-action-more',
            actionSemanticsLabel: '更多 书源缓存',
            panelContent: find.text('开始自动翻页'),
            panelName: '更多',
          );
        },
      );
    }
  }

  testWidgets('quick action bar keeps four flat 48pt items and selection', (
    tester,
  ) async {
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    await _pumpReaderMenu(
      tester,
      provider: provider,
      size: const Size(390, 844),
      textScale: 1,
    );

    const actionKeys = <String>[
      'reader-menu-action-toc',
      'reader-menu-action-settings',
      'reader-menu-action-read-aloud',
      'reader-menu-action-more',
    ];
    expect(
      find.byKey(const ValueKey('reader-quick-actions-bar-surface')),
      findsOneWidget,
    );
    for (final key in actionKeys) {
      final action = find.byKey(ValueKey(key));
      expect(action, findsOneWidget);
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      expect(
        find.descendant(of: action, matching: find.byType(AnimatedContainer)),
        findsNothing,
        reason: '$key must not render an independent card.',
      );
    }

    final settings = find.byKey(const ValueKey('reader-menu-action-settings'));
    _expectFloatingShortcuts(tester, const Size(390, 844));
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(settings).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(tester.getSemantics(settings).label, '排版');
    expect(find.bySemanticsLabel('色纸'), findsOneWidget);
    final floating = find.byKey(const ValueKey('reader-menu-direct-actions'));
    final dayNight = find.byKey(const ValueKey('reader-menu-action-day-night'));
    final bookmark = find.byKey(const ValueKey('reader-menu-action-bookmark'));
    expect(
      find.byKey(const ValueKey('reader-settings-day-night')),
      findsNothing,
    );
    expect(find.descendant(of: floating, matching: dayNight), findsOneWidget);
    expect(find.descendant(of: floating, matching: bookmark), findsOneWidget);
    _expectReachableTarget(tester, dayNight, const Size(390, 844));
    expect(
      tester.getCenter(dayNight).dx,
      greaterThan(tester.getCenter(settings).dx),
    );
    expect(tester.getCenter(bookmark).dx, tester.getCenter(dayNight).dx);
    final panelTop = tester
        .getTopLeft(find.byKey(const ValueKey('reader-bottom-panel-chrome')))
        .dy;
    final topBottom = tester
        .getBottomRight(find.byKey(const ValueKey('reader-top-chrome')))
        .dy;
    expect(
      (tester.getTopLeft(dayNight).dy + tester.getBottomRight(bookmark).dy) / 2,
      closeTo((topBottom + panelTop) / 2, 1),
    );
    expect(tester.getSemantics(dayNight).label, '切换夜间模式');
    final buttons = [
      for (final page in ['paper', 'presets', 'brightness'])
        tester.getRect(find.byKey(ValueKey('reader-settings-open-$page'))),
    ];
    expect(buttons.map((rect) => rect.top).toSet(), hasLength(1));
    expect(find.byType(Scrollable), findsOneWidget);
  });
}

class _EmptyBookmarks extends BookmarkRepository {
  @override
  Future<List<Bookmark>> getAllBookmarks() async => const [];
}

Future<ReadBookProvider> _createProvider(
  BookReadingService readingService,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final databaseService = DatabaseService.instance;
  final provider = ReadBookProvider(
    readingStatsRepository: ReadingStatsRepository(
      databaseService: databaseService,
    ),
    effectiveReplaceService: EffectiveReplaceService.instance,
    bookmarkService: BookmarkService(bookmarkRepository: _EmptyBookmarks()),
    configService: ReadConfigManager(sharedPreferences: prefs),
    brightnessService: _StubBrightnessControlService(),
    ttsService: TTSService(),
    readingService: readingService,
  );
  provider.toggleMenu();
  return provider;
}

Future<void> _pumpReaderMenu(
  WidgetTester tester, {
  required ReadBookProvider provider,
  required Size size,
  required double textScale,
  bool disableAnimations = false,
  ChangeSourceProvider? changeSourceProvider,
  CacheProvider? cache,
  VoidCallback? onShowChapterList,
  VoidCallback? onClose,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ReadBookProvider>.value(value: provider),
        if (cache != null)
          ChangeNotifierProvider<CacheProvider>.value(value: cache),
        if (changeSourceProvider != null)
          ChangeNotifierProvider<ChangeSourceProvider>.value(
            value: changeSourceProvider,
          ),
        Provider<FontLoaderService>(create: (_) => FontLoaderService()),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: ReaderMenuWidget(
            onClose: onClose ?? () {},
            onShowChapterList: onShowChapterList ?? () {},
            onConfigChanged: (ReadConfig config) =>
                provider.updateReadConfig(config),
            onAddBookmark: () {},
            onSourceLogin: () async {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectReachableTarget(
  WidgetTester tester,
  Finder target,
  Size viewportSize,
) {
  expect(target, findsOneWidget);
  expect(target.hitTestable(), findsOneWidget);

  final rect = tester.getRect(target);
  final viewport = Offset.zero & viewportSize;
  expect(
    rect.left >= viewport.left &&
        rect.top >= viewport.top &&
        rect.right <= viewport.right &&
        rect.bottom <= viewport.bottom,
    isTrue,
    reason: '$target must stay fully inside the viewport, but was $rect.',
  );
  expect(rect.width, greaterThanOrEqualTo(44));
  expect(rect.height, greaterThanOrEqualTo(44));
}

void _expectMaxChromeWidth(WidgetTester tester, Finder chrome) {
  expect(chrome, findsOneWidget);
  expect(tester.getSize(chrome).width, lessThanOrEqualTo(720));
}

Future<void> _exercisePanel(
  WidgetTester tester, {
  required Size viewportSize,
  required String actionKey,
  required String actionSemanticsLabel,
  required Finder panelContent,
  required String panelName,
}) async {
  final action = find.byKey(ValueKey(actionKey));
  _expectReachableTarget(tester, action, viewportSize);
  expect(tester.getSemantics(action).label, startsWith(actionSemanticsLabel));

  await tester.tap(action);
  await tester.pumpAndSettle();

  expect(tester.takeException(), isNull, reason: '打开$panelName面板时不应出现布局异常。');
  expect(
    tester.getSemantics(action).flagsCollection.isSelected,
    Tristate.isTrue,
  );
  expect(panelContent.hitTestable(), findsOneWidget);
  // A single bounded scroll surface keeps the same pane usable in compact
  // landscape and large type without moving the toolbar or header.
  final paneScroll = find.descendant(
    of: find.byKey(const ValueKey('reader-bottom-panel-chrome')),
    matching: find.byType(Scrollable),
  );
  expect(paneScroll, findsOneWidget);
  _expectMaxChromeWidth(
    tester,
    find.byKey(const ValueKey('reader-bottom-panel-chrome')),
  );
  _expectQuickActionsReachable(tester, viewportSize);

  final close = find.byKey(const ValueKey('reader-settings-close-button'));
  _expectReachableTarget(tester, close, viewportSize);
  expect(tester.getSemantics(close).label, startsWith('关闭'));
  await tester.tap(close);
  await tester.pumpAndSettle();

  expect(tester.takeException(), isNull, reason: '关闭$panelName面板时不应出现布局异常。');
  expect(
    find.byKey(const ValueKey('reader-bottom-panel-chrome')),
    findsNothing,
  );
}

void _expectQuickActionsReachable(WidgetTester tester, Size viewportSize) {
  const actions = <String, String>{
    'reader-menu-action-toc': '目录 当前章节',
    'reader-menu-action-settings': '排版',
    'reader-menu-action-read-aloud': '朗读',
    'reader-menu-action-more': '更多 书源缓存',
  };
  for (final action in actions.entries) {
    final finder = find.byKey(ValueKey(action.key));
    _expectReachableTarget(tester, finder, viewportSize);
    expect(tester.getSemantics(finder).label, startsWith(action.value));
  }
}

void _expectFloatingShortcuts(WidgetTester tester, Size viewportSize) {
  final dayNight = find.byKey(const ValueKey('reader-menu-action-day-night'));
  final bookmark = find.byKey(const ValueKey('reader-menu-action-bookmark'));
  final tray = find.byKey(const ValueKey('reader-quick-actions-bar-surface'));
  final top = find.byKey(const ValueKey('reader-top-chrome'));

  _expectReachableTarget(tester, dayNight, viewportSize);
  final trayRect = tester.getRect(tray);
  final dayRect = tester.getRect(dayNight);
  final bookmarkRect = tester.getRect(bookmark);
  expect(dayRect.left, bookmarkRect.left);
  expect(dayRect.right, bookmarkRect.right);
  final topBottom = tester.getBottomRight(top).dy;
  final band = trayRect.top - topBottom;
  expect(dayRect.top, greaterThanOrEqualTo(topBottom + 5.99));
  expect(bookmarkRect.bottom, lessThanOrEqualTo(trayRect.top - 5.99));
  expect(
    (dayRect.top + bookmarkRect.bottom) / 2,
    closeTo((topBottom + trayRect.top) / 2, 1),
  );
  final gap = (band - 88 - 12).clamp(4.0, 18.0);
  expect(bookmarkRect.top - dayRect.bottom, closeTo(gap, 1));
  expect(bookmarkRect.right, closeTo(trayRect.right - 12, 1));
  expect(bookmarkRect.width, greaterThanOrEqualTo(44));
  expect(bookmarkRect.height, greaterThanOrEqualTo(44));
  for (final action in [dayNight, bookmark]) {
    expect(find.descendant(of: tray, matching: action), findsNothing);
    final button = tester.widget<CupertinoButton>(
      find.descendant(of: action, matching: find.byType(CupertinoButton)),
    );
    expect(button.color, isNull, reason: 'no persistent button fill');
    expect(
      find.descendant(of: action, matching: find.byType(Text)),
      findsNothing,
    );
  }
}

class _NetworkReadingService extends BookReadingService {
  @override
  final Book currentBook = Book(
    bookUrl: 'https://example.test/book',
    tocUrl: 'https://example.test/book/chapters',
    origin: 'https://example.test',
    originName: '测试书源',
    name: '网络书',
    author: '测试作者',
  );
}

class _StubBrightnessControlService implements BrightnessControlService {
  @override
  Future<void> applyPreset(BrightnessPreset preset) async {}

  @override
  Future<double> getCurrentBrightness() async => 0.5;

  @override
  Future<double> getSystemBrightness() async => 0.5;

  @override
  Future<bool> hasApplicationBrightness() async => false;

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<void> setBrightness(double brightness) async {}

  @override
  Future<void> smoothSetBrightness(double target, {Duration? duration}) async {}
}

class _DownloadReadingService extends _NetworkReadingService {
  String? title;
  @override
  Book get currentBook => title == null
      ? super.currentBook
      : super.currentBook.copyWith(name: title);

  @override
  List<BookChapter> get chapters => List.generate(
    4,
    (i) => BookChapter(
      bookUrl: currentBook.bookUrl,
      url: '/$i',
      title: '第$i章',
      index: i,
      isVolume: i == 1,
    ),
  );
}

class _Downloads extends CacheProvider {
  _Downloads() : super(databaseService: DatabaseService.instance);
  @override
  final List<CacheTask> tasks = [];
  final directory = ['/0', '/1', '/2', '/3'];
  @override
  String? error;

  @override
  Future<CacheTask?> retryTask(CacheTask task) => cacheChapterUrls(
    Book(bookUrl: task.bookUrl, name: task.bookName),
    task.unfinishedIndexes.map((i) => task.chapterUrls[i]!).toList(),
  );

  @override
  Future<CacheTask?> cacheChapterUrls(Book book, List<String> urls) async {
    final selected = {for (final url in urls) directory.indexOf(url): url};
    if (selected.containsKey(-1)) {
      error = '目录已变化，请重新选择范围。';
      return null;
    }
    tasks
      ..clear()
      ..add(
        CacheTask(
          taskId: '1',
          bookUrl: book.bookUrl,
          bookName: book.name,
          chapterIndexes: selected.keys.toList(),
          chapterUrls: selected,
          status: CacheTaskStatus.running,
          createTime: DateTime.now(),
        ),
      );
    notifyListeners();
    return tasks.single;
  }

  void failLast() {
    tasks[0] = tasks.single.copyWith(
      status: CacheTaskStatus.completed,
      completedIndexes: [0, 2],
      failedIndexes: [3],
    );
    notifyListeners();
  }
}

class _ReversedReadingService extends _DownloadReadingService {
  @override
  List<BookChapter> get chapters => [
    for (final chapter in super.chapters.reversed)
      chapter.copyWith(index: 3 - chapter.index, isVolume: chapter.index == 2),
  ];

  @override
  ReadConfig get readConfig =>
      ReadConfig.defaultConfig.copyWith(reverseToc: true);
  @override
  int get currentChapterIndex => 2;
}
