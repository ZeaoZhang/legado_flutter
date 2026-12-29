import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/widgets/reading/chapter_list_widget.dart';

void main() {
  testWidgets('窄宽度长章节标题下目录面板不应出现溢出异常', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 800));
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );

    final chapters = List<BookChapter>.generate(
      30,
      (index) => BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: 'https://example.com/book/1/chapter/$index',
        title: '这是一个非常非常非常长的章节标题用于验证目录面板在窄宽度情况下不会发生溢出异常 第${index + 1}章',
        index: index,
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(360, 800)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: chapters,
                currentChapterIndex: 12,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(ChapterListWidget), findsOneWidget);
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });

  testWidgets('缓存操作回调返回true时显示成功snackbar且回调索引正确', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );

    int? calledIndex;
    final chapters = List<BookChapter>.generate(
      10,
      (index) => BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: 'https://example.com/book/1/chapter/$index',
        title: '第${index + 1}章',
        index: index,
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(360, 800)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: chapters,
                currentChapterIndex: 0,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () {},
                onCacheChapter: (index) async {
                  calledIndex = index;
                  return true;
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final cacheAction = find.byKey(
      const ValueKey<String>('chapter-cache-action-0'),
    );
    expect(cacheAction, findsOneWidget);
    await tester.tap(cacheAction);
    await tester.pumpAndSettle();

    // Assert callback was called with correct index and snackbar is shown
    expect(calledIndex, equals(0));
    expect(find.text('已缓存《第1章》'), findsOneWidget);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });

  testWidgets('已缓存章节再次点击缓存时显示已在缓存中且不回调', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );

    int? calledIndex;
    final chapters = List<BookChapter>.generate(
      10,
      (index) => BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: 'https://example.com/book/1/chapter/$index',
        title: '第${index + 1}章',
        index: index,
        isCached: index == 0,
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(360, 800)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: chapters,
                currentChapterIndex: 0,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () {},
                onCacheChapter: (index) async {
                  calledIndex = index;
                  return true;
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final cacheAction = find.byKey(
      const ValueKey<String>('chapter-cache-action-0'),
    );
    expect(cacheAction, findsOneWidget);
    await tester.tap(cacheAction);
    await tester.pumpAndSettle();

    // Assert callback NOT called and snackbar says 已在缓存中
    expect(calledIndex, isNull);
    expect(find.text('《第1章》已在缓存中'), findsOneWidget);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });

  testWidgets('缓存回调延迟期间widget被释放时不抛异常', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );

    // Use a Completer to control when the callback resolves
    final completer = Completer<bool>();
    int? calledIndex;
    final chapters = List<BookChapter>.generate(
      10,
      (index) => BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: 'https://example.com/book/1/chapter/$index',
        title: '第${index + 1}章',
        index: index,
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(360, 800)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: chapters,
                currentChapterIndex: 0,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () {},
                onCacheChapter: (index) async {
                  calledIndex = index;
                  return completer.future;
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final cacheAction = find.byKey(
      const ValueKey<String>('chapter-cache-action-0'),
    );
    await tester.tap(cacheAction);
    await tester
        .pump(); // Let the onPressed start, callback will await completer

    // Verify callback was called
    expect(calledIndex, equals(0));

    // Replace the widget with an empty container (simulating disposal)
    // The ChapterListWidget is now gone, so context.mounted should be false
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: Size(360, 800)),
            child: Scaffold(body: SizedBox()),
          ),
        ),
      ),
    );
    await tester.pump();

    // Now complete the completer — should not throw because of mounted guard
    completer.complete(true);
    await tester.pump();

    // No exception should be thrown
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });

  testWidgets('目录面板使用自适应宽度并提供48pt反转与关闭控件', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );
    var didClose = false;

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: <BookChapter>[
                  BookChapter(
                    bookUrl: 'https://example.com/book/1',
                    url: 'https://example.com/book/1/chapter/0',
                    title: '第1章',
                    index: 0,
                  ),
                ],
                currentChapterIndex: 0,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () => didClose = true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final panelSize = tester.getSize(
      find.byKey(const ValueKey<String>('chapter-list-panel')),
    );
    expect(panelSize.width, greaterThanOrEqualTo(320));
    expect(panelSize.width, lessThanOrEqualTo(440));

    for (final key in <String>[
      'chapter-list-reverse-button',
      'chapter-list-close-button',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey<String>(key)));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }

    await tester.tap(
      find.byKey(const ValueKey<String>('chapter-list-close-button')),
    );
    expect(didClose, isTrue);
  });

  testWidgets('缓存进行时显示忙碌态并阻止重复提交', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );
    final completer = Completer<bool>();
    var callCount = 0;

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: <BookChapter>[
                  BookChapter(
                    bookUrl: 'https://example.com/book/1',
                    url: 'https://example.com/book/1/chapter/0',
                    title: '第1章',
                    index: 0,
                  ),
                ],
                currentChapterIndex: 0,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () {},
                onCacheChapter: (_) {
                  callCount += 1;
                  return completer.future;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('chapter-cache-action-0')),
    );
    await tester.pump();

    expect(callCount, 1);
    expect(
      find.byKey(const ValueKey<String>('chapter-cache-progress-0')),
      findsOneWidget,
    );
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('chapter-cache-action-0')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(callCount, 1);

    completer.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('已缓存《第1章》'), findsOneWidget);
  });

  testWidgets('当前与已缓存章节对辅助技术暴露明确状态', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final settingsProvider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settingsProvider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: Scaffold(
              body: ChapterListWidget(
                chapters: <BookChapter>[
                  BookChapter(
                    bookUrl: 'https://example.com/book/1',
                    url: 'https://example.com/book/1/chapter/0',
                    title: '序章',
                    index: 0,
                    isCached: true,
                  ),
                ],
                currentChapterIndex: 0,
                readConfig: ReadConfig(),
                onChapterSelected: (_) {},
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final semantics = tester.getSemantics(
      find.byKey(const ValueKey<String>('chapter-row-0')),
    );
    expect(semantics.label, contains('序章'));
    expect(semantics.label, contains('当前章节'));
    expect(semantics.label, contains('已缓存'));
    expect(semantics.flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('长目录从当前章连续滑动，倒序后点选对应章节', (tester) async {
    int? selected;
    final ranges = <(int, int)>[];
    await _pumpDrawer(
      tester,
      onSelected: (index) => selected = index,
      onVisibleRange: (a, b) => ranges.add((a, b)),
    );
    final (start, end) = ranges.single;
    expect(start, lessThanOrEqualTo(1700));
    expect(end, greaterThan(1700));
    expect(end - start, lessThan(30));
    final header = find.text('目录');
    final origin = tester.getTopLeft(header);
    final current = find.text('标题 1701');
    expect(current.hitTestable(), findsOneWidget);
    expect(find.text('标题 2000'), findsNothing);
    expect(find.text('跳章'), findsNothing);
    expect(find.byTooltip('目录下一页'), findsNothing);
    expect(find.byTooltip('目录上一页'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -720));
    await tester.pumpAndSettle();
    expect(current.hitTestable(), findsNothing);
    expect(ranges.last.$1, greaterThan(start));
    expect(tester.getTopLeft(header), origin);
    expect(selected, isNull);
    await tester.tap(find.byKey(const ValueKey('chapter-list-reverse-button')));
    await tester.pumpAndSettle();
    expect(current.hitTestable(), findsOneWidget);
    expect(ranges.last.$1, lessThanOrEqualTo(1700));
    expect(ranges.last.$2, greaterThan(1700));
    final previous = find.text('标题 1700');
    expect(
      tester.getTopLeft(previous).dy,
      greaterThan(tester.getTopLeft(current).dy),
    );
    await tester.tap(previous);
    expect(selected, 1699);
  });

  testWidgets('分卷不占章号，搜索和点击仍用实际目录行', (t) async {
    int? selected;
    await _pumpDrawer(
      t,
      sections: const {0, 1699},
      title: (i) => switch (i) {
        1699 => '卷首',
        1700 => '启程',
        _ => '未编号章节 $i',
      },
      onSelected: (i) => selected = i,
    );
    expect(find.text('正在读 1699 / 1998'), findsOneWidget);
    expect(find.text('卷首'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chapter-cache-action-1699')),
      findsNothing,
    );
    final current = t.widget<Semantics>(
      find.byKey(const ValueKey('chapter-row-1700')),
    );
    expect(current.properties.label, startsWith('第1699章，启程'));
    await t.tap(find.byKey(const ValueKey('chapter-list-search-button')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('chapter-list-search-field')),
      '1699',
    );
    await t.pumpAndSettle();
    await t.tap(find.text('启程'));
    expect(selected, 1700);
  });

  testWidgets('章号搜索优先匹配真实章号，旧占位标题按原索引编号', (t) async {
    int? selected;
    await _pumpDrawer(
      t,
      title: (i) => switch (i) {
        1698 => '序章',
        1699 => '第十二章 雾港',
        1700 => '第 章 雨夜',
        1701 => '第 章 雨夜',
        1702 => 'VIP 第八十二章 风声',
        1703 => '第二卷 第８２章 大雨',
        _ => '条目 $i',
      },
      onSelected: (index) => selected = index,
    );
    expect(find.text('第1701章 雨夜'), findsOneWidget);
    expect(find.text('第1702章 雨夜'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('chapter-list-reverse-button')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chapter-list-search-button')));
    await t.pumpAndSettle();
    final field = find.byKey(const ValueKey('chapter-list-search-field'));
    await t.enterText(field, '1702章 雨');
    await t.pumpAndSettle();
    expect(find.text('第1702章 雨夜'), findsOneWidget);
    expect(find.text('第1701章 雨夜'), findsNothing);
    await t.enterText(field, '82');
    await t.pumpAndSettle();
    expect(find.text('VIP 第八十二章 风声'), findsOneWidget);
    expect(find.text('第二卷 第８２章 大雨'), findsOneWidget);
    expect(find.text('条目 81'), findsNothing);
    await t.enterText(field, '12');
    await t.pumpAndSettle();
    final row = t.widget<Semantics>(
      find.byKey(const ValueKey('chapter-row-1699')),
    );
    expect(row.properties.label, startsWith('第十二章 雾港'));
    await t.tap(find.text('第十二章 雾港'));
    expect(selected, 1699);
  });

  testWidgets('系统返回先结束目录搜索，再关闭目录', (tester) async {
    var closed = false;
    await _pumpDrawer(tester, onClose: () => closed = true);
    await tester.tap(find.byKey(const ValueKey('chapter-list-search-button')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('chapter-list-search-field'));
    expect(field, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(closed, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets('目录搜索按标题或编号定位，清空与返回保持原列表位置', (t) async {
    final binding = t.binding;
    await binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => binding.setSurfaceSize(null));
    var selected = -1;
    await _pumpDrawer(
      t,
      textScaler: const TextScaler.linear(2),
      onSelected: (i) => selected = i,
    );
    Finder key(String name) => find.byKey(ValueKey(name));
    await t.drag(find.byType(ListView), const Offset(0, -320));
    await t.pumpAndSettle();
    final oldOffset = t
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .pixels;
    expect(key('chapter-row-1700').hitTestable(), findsNothing);
    await t.tap(key('chapter-list-search-button'));
    await t.pumpAndSettle();
    final field = key('chapter-list-search-field');
    await t.enterText(field, '标题 2000');
    await t.pumpAndSettle();
    expect(key('chapter-row-1999').hitTestable(), findsOneWidget);
    expect(key('chapter-row-1700'), findsNothing);
    await t.tap(key('chapter-list-search-clear'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    await t.enterText(field, '找不到的标题');
    await t.pumpAndSettle();
    expect(find.textContaining('没有匹配'), findsOneWidget);
    await t.tap(key('chapter-list-search-back'));
    await t.pumpAndSettle();
    expect(field, findsNothing);
    expect(
      t.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      closeTo(oldOffset, 1),
    );
    await t.tap(key('chapter-list-current-button'));
    await t.pumpAndSettle();
    expect(key('chapter-row-1700').hitTestable(), findsOneWidget);
    await t.tap(key('chapter-list-search-button'));
    await t.pumpAndSettle();
    await t.enterText(field, '第 2000 章');
    await t.pumpAndSettle();
    await t.tap(key('chapter-row-1999'));
    await t.pumpAndSettle();
    expect(selected, 1999);
    expect(t.takeException(), isNull);
  });

  testWidgets('横屏键盘弹出后目录搜索保持输入焦点', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(667, 375);
    t.view.viewPadding = const FakeViewPadding(left: 44, right: 44, bottom: 21);
    t.view.padding = const FakeViewPadding(left: 44, right: 44, bottom: 21);
    addTearDown(t.view.reset);
    await _pumpDrawer(t, textScaler: const TextScaler.linear(2));
    await t.tap(find.byKey(const ValueKey('chapter-list-search-button')));
    await t.pumpAndSettle();
    final field = find.byKey(const ValueKey('chapter-list-search-field'));
    await t.enterText(field, '标题');
    t.view.viewInsets = const FakeViewPadding(bottom: 216);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(field.hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chapter-list-search-back')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chapter-list-search-clear')).hitTestable(),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('大字模式下旋转屏幕保留滚动位置', (tester) async {
    final binding = tester.binding;
    addTearDown(() => binding.setSurfaceSize(null));
    await binding.setSurfaceSize(const Size(360, 720));
    await _pumpDrawer(tester, textScaler: const TextScaler.linear(2));
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    final firstVisible = tester.widget(
      find
          .byWidgetPredicate((w) => w.key.toString().contains('chapter-row-'))
          .hitTestable()
          .first,
    );
    final chapter = find.byKey(firstVisible.key!);
    expect(chapter.hitTestable(), findsOneWidget);
    await binding.setSurfaceSize(const Size(720, 320));
    await tester.pumpAndSettle();
    expect(chapter.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpDrawer(
  WidgetTester tester, {
  TextScaler textScaler = TextScaler.noScaling,
  Set<int> sections = const {},
  String Function(int)? title,
  ValueChanged<int>? onSelected,
  VoidCallback? onClose,
  void Function(int start, int end)? onVisibleRange,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final settings = SettingsProvider(settingsService: SettingsService(prefs));
  addTearDown(settings.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<SettingsProvider>.value(
      value: settings,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(
          body: ChapterListWidget(
            chapters: List.generate(
              2000,
              (index) => BookChapter(
                bookUrl: 'book',
                isVolume: sections.contains(index),
                url: sections.contains(index)
                    ? '${title!(index)}$index'
                    : 'chapter/$index',
                title: title?.call(index) ?? '标题 ${index + 1}',
                index: index,
              ),
            ),
            currentChapterIndex: 1700,
            onVisibleRange: onVisibleRange,
            readConfig: ReadConfig(),
            onChapterSelected: onSelected ?? (_) {},
            onClose: onClose ?? () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
