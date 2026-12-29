import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/reading/reader_typography_preset.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReadBookProvider provider;
  late BookReadingService readingService;
  final dbService = DatabaseService.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    readingService = BookReadingService();
    provider = ReadBookProvider(
      readingStatsRepository: ReadingStatsRepository(
        databaseService: dbService,
      ),
      effectiveReplaceService: EffectiveReplaceService.instance,
      bookmarkService: BookmarkService(
        bookmarkRepository: BookmarkRepository(databaseService: dbService),
      ),
      configService: ReadConfigManager(sharedPreferences: prefs),
      brightnessService: _StubBS(),
      ttsService: TTSService(),
      readingService: readingService,
    );
    provider.toggleMenu();
  });
  tearDown(() => provider.dispose());
  Future<void> pump(WidgetTester t, {Size s = const Size(390, 720)}) async {
    await t.binding.setSurfaceSize(s);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ReadBookProvider>.value(value: provider),
          Provider<FontLoaderService>(create: (_) => FontLoaderService()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReaderMenuWidget(
              onClose: () {},
              onShowChapterList: () {},
              onConfigChanged: (c) => provider.updateReadConfig(c),
              onAddBookmark: () {},
              onSourceLogin: () async {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final target = find.byKey(ValueKey(key));
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> settings(WidgetTester t, {String? page}) async {
    await tapKey(t, 'reader-menu-action-settings');
    if (['page', 'display', 'animation'].contains(page)) {
      await tapKey(t, 'reader-settings-open-layout');
    } else if (page == 'spacing') {
      await tapKey(t, 'reader-settings-open-spacing');
    }
    final control = switch (page) {
      'presets' => 'reader-settings-open-presets',
      'page' => 'reader-settings-row-alignment',
      'display' => 'reader-settings-row-display-title',
      'animation' => 'reader-animation-none',
      _ => null,
    };
    if (control == 'reader-settings-open-presets') {
      await tapKey(t, 'reader-settings-open-presets');
    } else if (control != null) {
      await t.ensureVisible(find.byKey(ValueKey(control)));
      await t.pumpAndSettle();
    }
  }

  bool sel(WidgetTester t, Key k) =>
      t.getSemantics(find.byKey(k)).flagsCollection.isSelected ==
      Tristate.isTrue;

  testWidgets('settings can replay the active gesture guide', (t) async {
    await pump(t);
    await settings(t);
    final guide = find.text('回看手势');
    await t.ensureVisible(guide);
    await t.tap(guide);
    await t.pumpAndSettle();
    expect(find.textContaining('轻点屏幕正中央'), findsOneWidget);
    expect(find.text('开始阅读'), findsNothing);
    expect(find.text('跳过'), findsNothing);
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(guide, findsOneWidget);
  });

  group('alignment center', () {
    testWidgets('center exists', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      expect(find.byKey(const ValueKey('reader-align-center')), findsOneWidget);
    });
    testWidgets('no-op removed', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      final la = find.byKey(const ValueKey('reader-align-left'));
      final i = provider.readConfig.textAlignValue;
      await t.tap(la);
      await t.pumpAndSettle();
      expect(provider.readConfig.textAlignValue, isNot(i));
    });
  });
  group('active preset', () {
    testWidgets('default config selects standard', (t) async {
      await pump(t);
      await settings(t, page: 'presets');

      expect(
        sel(t, const ValueKey('reader-typography-preset-standard')),
        isTrue,
      );
    });

    testWidgets('tap updates', (t) async {
      await pump(t);
      await settings(t, page: 'presets');
      await t.tap(
        find.byKey(const ValueKey('reader-typography-preset-compact')),
      );
      await t.pumpAndSettle();
      expect(provider.readConfig.textSize, 18);
    });
    testWidgets('visual', (t) async {
      await pump(t);
      await settings(t, page: 'presets');
      await t.tap(
        find.byKey(const ValueKey('reader-typography-preset-compact')),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<CupertinoButton>(
              find.descendant(
                of: find.byKey(
                  const ValueKey('reader-typography-preset-compact'),
                ),
                matching: find.byType(CupertinoButton),
              ),
            )
            .color,
        isNotNull,
      );
    });
  });
  group('selected typography contrast', () {
    for (final config in _readerContrastConfigs()) {
      testWidgets(
        '${config.theme} marks the chosen animation with a readable fill',
        (t) async {
          readingService.updateReadConfig(config);
          await pump(t);
          await settings(t, page: 'animation');
          await tapKey(t, 'reader-animation-none');

          Finder option(String name) =>
              find.byKey(ValueKey('reader-animation-$name'));
          Finder descendant(String name, Type type) =>
              find.descendant(of: option(name), matching: find.byType(type));
          final selectedFill = t
              .widget<CupertinoButton>(descendant('none', CupertinoButton))
              .color!;
          final unselectedFill = t
              .widget<CupertinoButton>(descendant('slide', CupertinoButton))
              .color!;
          final label = t.widget<Text>(descendant('none', Text));
          expect(
            ReaderChromePalette.contrastRatio(selectedFill, unselectedFill),
            greaterThanOrEqualTo(ReaderChromePalette.minimumControlContrast),
          );
          expect(
            ReaderChromePalette.contrastRatio(
              label.style!.color!,
              selectedFill,
            ),
            greaterThanOrEqualTo(ReaderChromePalette.minimumTextContrast),
          );
        },
      );
    }
  });
  group('48pt', () {
    testWidgets('quick', (t) async {
      await pump(t);
      expect(
        t.getSize(find.byKey(const ValueKey('reader-menu-action-toc'))).height,
        greaterThanOrEqualTo(48),
      );
    });
    testWidgets('edge', (t) async {
      await pump(t);
      expect(
        t
            .getSize(
              find.byKey(const ValueKey('reader-progress-previous-chapter')),
            )
            .height,
        greaterThanOrEqualTo(48),
      );
    });
  });
  group('sem labels', () {
    testWidgets('left', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      expect(
        t
            .getSemantics(find.byKey(const ValueKey('reader-align-left')))
            .label
            .isNotEmpty,
        isTrue,
      );
    });
    testWidgets('center', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      expect(
        t
            .getSemantics(find.byKey(const ValueKey('reader-align-center')))
            .label
            .isNotEmpty,
        isTrue,
      );
    });
  });
  group('max-width', () {
    testWidgets('720', (t) async {
      await pump(t, s: const Size(800, 900));
      await tapKey(t, 'reader-menu-action-settings');
      await t.pumpAndSettle();
      expect(
        t
            .getSize(find.byKey(const ValueKey('reader-bottom-panel-chrome')))
            .width,
        lessThanOrEqualTo(720),
      );
    });
  });
  group('tight quick', () {
    testWidgets('48pt', (t) async {
      await pump(t, s: const Size(300, 600));
      expect(
        t.getSize(find.byKey(const ValueKey('reader-menu-action-toc'))).height,
        greaterThanOrEqualTo(48),
      );
    });
    testWidgets('label', (t) async {
      await pump(t);
      expect(
        t
            .getSemantics(find.byKey(const ValueKey('reader-menu-action-toc')))
            .label
            .isNotEmpty,
        isTrue,
      );
    });
  });
  group('control sem', () {
    testWidgets('close', (t) async {
      await pump(t);
      await settings(t);
      expect(
        t
            .getSemantics(
              find.byKey(const ValueKey('reader-settings-close-button')),
            )
            .label
            .isNotEmpty,
        isTrue,
      );
    });
    testWidgets('toggle', (t) async {
      await pump(t);
      await settings(t, page: 'display');
      expect(
        find.ancestor(of: find.text('章标题'), matching: find.byType(Semantics)),
        findsWidgets,
      );
    });
    testWidgets('anim', (t) async {
      await pump(t);
      await settings(t, page: 'animation');
      expect(
        find.byKey(const ValueKey('reader-animation-none')),
        findsOneWidget,
      );
    });
    testWidgets('preset', (t) async {
      await pump(t);
      await settings(t, page: 'presets');
      await t.tap(
        find.byKey(const ValueKey('reader-typography-preset-standard')),
      );
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader-typography-preset-standard')),
        findsOneWidget,
      );
    });
  });
  testWidgets('双倍字号下字间距保留两位小数，调整后无障碍标签包含新值', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(t, s: const Size(320, 568));
    await settings(t, page: 'spacing');
    const plus = ValueKey('reader-letter-spacing-increase');
    await t.ensureVisible(find.byKey(plus));
    await t.pumpAndSettle();
    for (final key in [
      plus,
      const ValueKey('reader-letter-spacing-decrease'),
    ]) {
      final size = t.getSize(find.byKey(key));
      expect(size.shortestSide, greaterThanOrEqualTo(48));
    }
    final old = provider.readConfig.letterSpacing;
    await tapKey(t, plus.value);
    final value = (old + 0.05).toStringAsFixed(2);
    final number = t.renderObject<RenderParagraph>(find.text(value));
    expect(number.didExceedMaxLines, isFalse);
    expect(find.bySemanticsLabel('字间距 $value'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  group('stepper labels', () {
    testWidgets('minus', (t) async {
      await pump(t);
      await settings(t);
      expect(
        t
            .getSemantics(
              find.byKey(const ValueKey('reader-font-size-decrease')),
            )
            .label
            .isNotEmpty,
        isTrue,
      );
    });
    testWidgets('plus', (t) async {
      await pump(t);
      await settings(t);
      expect(
        t
            .getSemantics(
              find.byKey(const ValueKey('reader-font-size-increase')),
            )
            .label
            .isNotEmpty,
        isTrue,
      );
    });
  });
  group('horizontal margin control', () {
    testWidgets('uses the future-facing 左右边距 label', (t) async {
      await pump(t);
      await settings(t, page: 'page');

      expect(find.text('左右边距'), findsOneWidget);
      expect(find.text('页面宽度'), findsNothing);
    });

    testWidgets('plus and minus symmetrically adjust only horizontal margins', (
      t,
    ) async {
      await pump(t);
      await settings(t, page: 'page');

      final increase = find.byKey(const ValueKey('reader-page-width-increase'));
      final decrease = find.byKey(const ValueKey('reader-page-width-decrease'));

      final original = provider.readConfig;
      await t.ensureVisible(increase);
      await t.tap(increase);
      await t.pumpAndSettle();

      expect(provider.readConfig.paddingLeft, original.paddingLeft + 2);
      expect(provider.readConfig.paddingRight, original.paddingRight + 2);
      expect(provider.readConfig.paddingTop, original.paddingTop);
      expect(provider.readConfig.paddingBottom, original.paddingBottom);

      await t.tap(decrease);
      await t.pumpAndSettle();

      expect(provider.readConfig.paddingLeft, original.paddingLeft);
      expect(provider.readConfig.paddingRight, original.paddingRight);
      expect(provider.readConfig.paddingTop, original.paddingTop);
      expect(provider.readConfig.paddingBottom, original.paddingBottom);
    });

    testWidgets('announces 增大左右边距 and 减小左右边距', (t) async {
      final semantics = t.ensureSemantics();
      try {
        await pump(t);
        await settings(t, page: 'page');

        final increase = find.byKey(
          const ValueKey('reader-page-width-increase'),
        );

        expect(t.getSemantics(increase).label, '增大左右边距');
        expect(
          t
              .getSemantics(
                find.byKey(const ValueKey('reader-page-width-decrease')),
              )
              .label,
          '减小左右边距',
        );
      } finally {
        semantics.dispose();
      }
    });
  });
  group('quick selected', () {
    testWidgets('settings', (t) async {
      await pump(t);
      await t.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
      await t.pumpAndSettle();
      expect(sel(t, const ValueKey('reader-menu-action-settings')), isTrue);
    });
  });
  group('toggle sem', () {
    testWidgets('title', (t) async {
      await pump(t);
      await settings(t, page: 'display');
      expect(
        find.ancestor(of: find.text('章标题'), matching: find.byType(Semantics)),
        findsWidgets,
      );
    });
  });
  group('display toggle semantics', () {
    testWidgets('章标题 exposes one actionable toggle node', (t) async {
      final semantics = t.ensureSemantics();
      try {
        await pump(t);
        await settings(t, page: 'display');

        final cardNode = find.semantics.byLabel('章标题');
        expect(cardNode, findsOne);

        final actionableToggleNodes = find.semantics.descendant(
          of: cardNode,
          matching: find.semantics.byPredicate(
            (node) =>
                node.flagsCollection.isToggled != Tristate.none &&
                node.getSemanticsData().hasAction(SemanticsAction.tap),
            describeMatch: (_) => 'actionable toggle semantics nodes',
          ),
          matchRoot: true,
        );
        expect(actionableToggleNodes, findsOne);
      } finally {
        semantics.dispose();
      }
    });
  });
  group('display toggle palette', () {
    final configs = _readerContrastConfigs();

    for (final config in configs) {
      testWidgets('${config.theme} uses explicit contrast-safe switch roles', (
        t,
      ) async {
        readingService.updateReadConfig(config.copyWith(showTitle: true));
        await pump(t);
        await settings(t, page: 'display');

        final titleRow = find.byKey(
          const ValueKey('reader-settings-row-display-title'),
        );
        final switchFinder = find.descendant(
          of: titleRow,
          matching: find.byType(CupertinoSwitch),
        );
        final palette = ReaderChromePalette.fromConfig(config);
        var toggle = t.widget<CupertinoSwitch>(switchFinder);

        expect(toggle.value, isTrue);
        expect(toggle.activeTrackColor, palette.accentColor);
        expect(toggle.thumbColor, palette.onAccentColor);
        expect(toggle.inactiveTrackColor, palette.borderColor);
        expect(toggle.inactiveThumbColor, palette.elevatedSurfaceColor);
        _expectControlContrast(
          toggle.thumbColor!,
          toggle.activeTrackColor!,
          reason: '${config.theme} active thumb against track',
        );
        _expectControlContrast(
          toggle.activeTrackColor!,
          palette.elevatedSurfaceColor,
          reason: '${config.theme} active track against settings surface',
        );
        _expectControlContrast(
          toggle.inactiveThumbColor!,
          toggle.inactiveTrackColor!,
          reason: '${config.theme} inactive thumb against track',
        );
        _expectControlContrast(
          toggle.inactiveTrackColor!,
          palette.elevatedSurfaceColor,
          reason: '${config.theme} inactive track against settings surface',
        );

        readingService.updateReadConfig(config.copyWith(showTitle: false));
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        await pump(t);
        await settings(t, page: 'display');
        toggle = t.widget<CupertinoSwitch>(switchFinder);
        expect(toggle.value, isFalse);
      });
    }
  });
  group('destructive option palette', () {
    for (final config in _readerContrastConfigs()) {
      testWidgets('${config.theme} renders destructive content accessibly', (
        t,
      ) async {
        readingService.updateReadConfig(config);
        await pump(t);
        await t.tap(find.byKey(const ValueKey('reader-menu-action-more')));
        await t.pumpAndSettle();

        await t.tap(find.text('书源与缓存'));
        await t.pumpAndSettle();
        final labelFinder = find.text('清除缓存');
        final palette = ReaderChromePalette.fromConfig(config);
        final label = t.widget<Text>(labelFinder);
        final iconFinder = find.byIcon(CupertinoIcons.trash);
        final icon = t.widget<Icon>(iconFinder);
        final iconFillFinder = find.ancestor(
          of: iconFinder,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.constraints?.maxWidth == 34 &&
                widget.constraints?.maxHeight == 34,
            description: '34pt destructive icon fill',
          ),
        );
        expect(iconFillFinder, findsOneWidget);
        final iconFill = t.widget<Container>(iconFillFinder);
        final iconFillColor = (iconFill.decoration! as BoxDecoration).color!;

        expect(label.style!.color, palette.destructiveColor);
        expect(icon.color, palette.onDestructiveSoftColor);
        expect(iconFillColor, palette.destructiveSoftColor);
        _expectTextContrast(
          label.style!.color!,
          palette.surfaceColor,
          reason: '${config.theme} destructive label against sheet surface',
        );
        _expectControlContrast(
          icon.color!,
          iconFillColor,
          reason: '${config.theme} destructive icon against its fill',
        );
      });
    }
  });
  group('stepper sel', () {
    testWidgets('justify', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      expect(sel(t, const ValueKey('reader-align-justify')), isTrue);
    });
  });
  group('anim 48pt', () {
    testWidgets('chip', (t) async {
      await pump(t);
      await settings(t, page: 'animation');
      expect(
        t.getSize(find.byKey(const ValueKey('reader-animation-none'))).height,
        greaterThanOrEqualTo(48),
      );
    });
  });
  group('exact insets', () {
    test('narrow', () {
      final m = ReaderTextLayoutMetrics.resolve(
        ReadConfig(paddingLeft: 50, paddingRight: 10),
        const Size(400, 600),
      );
      expect(m.leftInset, 50.0);
      expect(m.rightInset, 10.0);
    });
    test('wide', () {
      final m = ReaderTextLayoutMetrics.resolve(
        ReadConfig(paddingLeft: 60, paddingRight: 20),
        const Size(1024, 768),
      );
      expect(m.leftInset, 172.0);
      expect(m.rightInset, 132.0);
    });
    test('sym', () {
      final m = ReaderTextLayoutMetrics.resolve(
        ReadConfig(paddingLeft: 30, paddingRight: 30),
        const Size(1200, 800),
      );
      expect(m.leftInset, 240.0);
      expect(m.rightInset, 240.0);
    });
  });
  group('stepper not sel', () {
    testWidgets('font+', (t) async {
      await pump(t);
      await settings(t);
      expect(sel(t, const ValueKey('reader-font-size-increase')), isFalse);
    });
    testWidgets('justify', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      expect(sel(t, const ValueKey('reader-align-justify')), isTrue);
    });
  });
  group('asym', () {
    test('gt', () {
      final m = ReaderTextLayoutMetrics.resolve(
        ReadConfig(paddingLeft: 60, paddingRight: 20),
        const Size(1024, 768),
      );
      expect(m.leftInset, greaterThan(m.horizontalInset));
    });
  });
  group('adv margins', () {
    testWidgets('exists', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      expect(find.text('上下边距'), findsOneWidget);
    });
    testWidgets('页面与显示二级面板可调整上边距', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      final before = provider.readConfig;
      expect(
        find.byKey(const ValueKey('reader-panel-back-button')),
        findsOneWidget,
      );
      await tapKey(t, 'reader-top-margin-increase');
      expect(provider.readConfig.paddingTop, before.paddingTop + 2);
      expect(provider.readConfig.paddingBottom, before.paddingBottom);
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('reader-bottom-panel-chrome')),
              matching: find.text('页面与显示'),
            )
            .hitTestable(),
        findsOneWidget,
      );
    });
    testWidgets('上边距增大按钮至少 48pt', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      final increase = find.byKey(const ValueKey('reader-top-margin-increase'));
      expect(t.getSize(increase).height, greaterThanOrEqualTo(48));
    });
  });
  group('align selected transitions', () {
    Future<void> selectAlignment(
      WidgetTester t,
      ValueKey<String> key,
      int expectedValue,
    ) async {
      await t.runAsync(() => t.tap(find.byKey(key)));
      await t.pumpAndSettle();
      await t.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await t.pumpAndSettle();
      expect(provider.readConfig.textAlignValue, expectedValue);
    }

    testWidgets('only the chosen alignment is selected', (t) async {
      await pump(t);
      await settings(t, page: 'page');
      const left = ValueKey('reader-align-left');
      const center = ValueKey('reader-align-center');
      const justify = ValueKey('reader-align-justify');

      expect(sel(t, justify), isTrue);
      expect(sel(t, left), isFalse);
      expect(sel(t, center), isFalse);

      await selectAlignment(t, left, 0);
      expect(sel(t, left), isTrue);
      expect(sel(t, center), isFalse);
      expect(sel(t, justify), isFalse);

      await selectAlignment(t, center, 1);
      expect(sel(t, left), isFalse);
      expect(sel(t, center), isTrue);
      expect(sel(t, justify), isFalse);

      await selectAlignment(t, justify, 2);
      expect(sel(t, left), isFalse);
      expect(sel(t, center), isFalse);
      expect(sel(t, justify), isTrue);
    });
  });

  group('display toggle labels', () {
    testWidgets('showTitle renamed and showTopTitle present', (t) async {
      await pump(t);
      await settings(t, page: 'display');
      expect(find.text('章标题'), findsOneWidget);
      expect(find.text('顶部章节名'), findsOneWidget);
      expect(find.text('标题'), findsNothing);
    });

    testWidgets('showTopTitle toggles config', (t) async {
      await pump(t);
      await settings(t, page: 'display');
      final topTitleFinder = find.text('顶部章节名');
      expect(provider.readConfig.showTopTitle, isTrue);
      await t.ensureVisible(topTitleFinder);
      await t.tap(topTitleFinder);
      await t.pumpAndSettle();
      expect(provider.readConfig.showTopTitle, isFalse);
    });
  });

  group('defaultConfig matches standard preset', () {
    test('typography values', () {
      final standard = ReaderTypographyPreset.standard.presetValues;

      expect(ReadConfig.defaultConfig.textSize, standard.textSize);
      expect(ReadConfig.defaultConfig.lineSpacing, standard.lineSpacing);
      expect(
        ReadConfig.defaultConfig.paragraphSpacing,
        standard.paragraphSpacing,
      );
      expect(ReadConfig.defaultConfig.letterSpacing, standard.letterSpacing);
      expect(ReadConfig.defaultConfig.paddingLeft, standard.paddingHorizontal);
      expect(ReadConfig.defaultConfig.paddingRight, standard.paddingHorizontal);
      expect(ReadConfig.defaultConfig.paddingTop, standard.paddingTop);
      expect(ReadConfig.defaultConfig.paddingBottom, standard.paddingBottom);
      expect(ReadConfig.defaultConfig.showTitle, isTrue);
      expect(ReadConfig.defaultConfig.showTopTitle, isTrue);
      expect(ReadConfig.defaultConfig.showProgress, isTrue);
      expect(ReadConfig.defaultConfig.showTime, isTrue);
      expect(ReadConfig.defaultConfig.showBattery, isTrue);
      expect(ReadConfig.defaultConfig.textAlignValue, 2);
    });
  });

  group('settings scrolling', () {
    testWidgets('returns to typography first and preserves advanced scroll', (
      t,
    ) async {
      await pump(t);
      await settings(t, page: 'animation');

      // Close the panel
      await t.tap(find.byKey(const ValueKey('reader-settings-close-button')));
      await t.pumpAndSettle();

      // Reopen settings
      await t.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
      await t.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('reader-font-size-increase')).hitTestable(),
        findsOneWidget,
      );
      await tapKey(t, 'reader-settings-open-layout');
      expect(
        find.byKey(const ValueKey('reader-animation-none')).hitTestable(),
        findsOneWidget,
      );
    });
  });
}

void _expectControlContrast(
  Color foreground,
  Color background, {
  required String reason,
}) {
  expect(
    ReaderChromePalette.contrastRatio(foreground, background),
    greaterThanOrEqualTo(ReaderChromePalette.minimumControlContrast),
    reason: reason,
  );
}

void _expectTextContrast(
  Color foreground,
  Color background, {
  required String reason,
}) {
  expect(
    ReaderChromePalette.contrastRatio(foreground, background),
    greaterThanOrEqualTo(ReaderChromePalette.minimumTextContrast),
    reason: reason,
  );
}

List<ReadConfig> _readerContrastConfigs() => <ReadConfig>[
  ...availableReaderThemes().map((theme) => theme.config),
  ReadConfig.defaultConfig.copyWith(
    theme: 'custom_mid_luminance',
    bgColorHex: '#FF777777',
    textColorHex: '#FF7A7A7A',
  ),
  ReadConfig.defaultConfig.copyWith(
    theme: 'custom_mid_warm',
    bgColorHex: '#FF8A7768',
    textColorHex: '#FF89796D',
  ),
  ReadConfig.defaultConfig.copyWith(
    theme: 'custom_mid_cool',
    bgColorHex: '#FF657C89',
    textColorHex: '#FF687D88',
  ),
];

class _StubBS implements BrightnessControlService {
  @override
  Future<void> applyPreset(BrightnessPreset p) async {}
  @override
  Future<double> getCurrentBrightness() async => 0.5;
  @override
  Future<double> getSystemBrightness() async => 0.5;
  @override
  Future<bool> hasApplicationBrightness() async => false;
  @override
  Future<void> resetBrightness() async {}
  @override
  Future<void> setBrightness(double b) async {}
  @override
  Future<void> smoothSetBrightness(double t, {Duration? duration}) async {}
}
