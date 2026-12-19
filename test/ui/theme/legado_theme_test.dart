import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/settings/theme_settings_screen.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/utils/routes/settings_routes.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('设置开关整行只提供一个可切换的语义节点，大字说明可换行', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingSwitch(
            title: '跟随系统',
            subtitle: '自动跟随系统的明暗主题设置',
            value: true,
            onChanged: (value) {
              expect(value, isFalse);
              changes++;
            },
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('跟随系统')),
      matchesSemantics(
        label: '跟随系统',
        hint: '自动跟随系统的明暗主题设置',
        hasEnabledState: true,
        isEnabled: true,
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.text('跟随系统'));
    expect(changes, 1);
    await tester.tap(find.byType(CupertinoSwitch));
    expect(changes, 2);
  });
  test('OLED keeps the black fill and uses readable ink on surfaces', () {
    final theme = ThemeBuilderService.buildThemeData(ThemePresets.oledBlack);
    final scheme = theme.colorScheme;
    final cupertino = theme.cupertinoOverrideTheme!;
    final textAction = theme.textButtonTheme.style!.foregroundColor!.resolve(
      {},
    )!;

    expect(scheme.primary, Colors.black);
    expect(theme.floatingActionButtonTheme.backgroundColor, scheme.primary);
    expect(
      _contrast(scheme.onPrimary, scheme.primary),
      greaterThanOrEqualTo(4.5),
    );
    for (final ink in [
      textAction,
      cupertino.primaryColor!,
      theme.extension<AppColorTokens>()!.primary,
    ]) {
      expect(
        _contrast(ink, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
      );
      expect(_contrast(ink, scheme.surface), greaterThanOrEqualTo(4.5));
    }
  });

  test(
    'high contrast fields have distinct visible enabled and focused outlines',
    () {
      final theme = ThemeBuilderService.buildThemeData(
        ThemePresets.highContrast,
      );
      final input = theme.inputDecorationTheme;
      final enabled = input.enabledBorder! as OutlineInputBorder;
      final focused = input.focusedBorder! as OutlineInputBorder;
      for (final border in [enabled, focused]) {
        expect(border.borderSide.style, BorderStyle.solid);
        for (final surface in [input.fillColor!, theme.colorScheme.surface]) {
          expect(
            _contrast(border.borderSide.color, surface),
            greaterThanOrEqualTo(3),
          );
        }
      }
      expect(focused.borderSide.width, greaterThan(enabled.borderSide.width));
    },
  );

  for (final fromMap in [false, true]) {
    testWidgets(
      'editor shows the full font scale range from ${fromMap ? 'a map' : 'an object'}',
      (tester) async {
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Scaffold()),
            ...getSettingsRoutes(),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));

        final preset = ThemePresets.defaultLight;
        for (final scale in [0.5, 2.0]) {
          final theme = preset.copyWith(
            typography: preset.typography.copyWith(fontScale: scale),
          );
          router.push<void>(
            AppRouter.themeEditor,
            extra: fromMap ? theme.toJson() : theme,
          );
          await tester.pumpAndSettle();
          final slider = find.descendant(
            of: find.widgetWithText(ListTile, '字体缩放'),
            matching: find.byType(Slider),
          );
          await tester.scrollUntilVisible(
            slider,
            180,
            scrollable: find.byType(Scrollable).first,
          );
          final control = tester.widget<Slider>(slider);
          expect(control.min, 0.5);
          expect(control.max, 2.0);
          expect(control.value, scale);
          router.pop();
          await tester.pumpAndSettle();
        }
      },
    );
  }

  testWidgets('创建自定义主题：关闭预览会恢复原主题，放弃不写入列表', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.applyTheme(ThemePresets.defaultLight);
    final original = provider.currentTheme;
    final router = GoRouter(
      initialLocation: AppRouter.settingsTheme,
      routes: getSettingsRoutes(),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(
            create: (_) =>
                SettingsProvider(settingsService: SettingsService(prefs)),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('创建自定义主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建自定义主题'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '临时预览');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('预览主题').hitTestable(),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.text('预览主题')).label, contains('预览主题'));
    await tester.tap(find.text('预览主题'));
    await tester.pumpAndSettle();
    expect(find.text('示例卡片'), findsOneWidget);
    expect(find.text('应用主题'), findsNothing);
    expect(provider.currentTheme, same(original));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(provider.isPreviewMode, isFalse);
    expect(provider.currentTheme, same(original));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect(find.byType(ThemeSettingsScreen), findsOneWidget);
    expect(provider.customThemes, isEmpty);
  });
  testWidgets('OLED theme selector uses a visible selection marker', (
    tester,
  ) async {
    await _pumpThemeSettings(tester, ThemePresets.oledBlack);
    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    final marker = find.byIcon(CupertinoIcons.checkmark_circle_fill);
    await tester.scrollUntilVisible(
      marker,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      _contrast(tester.widget<Icon>(marker).color!, const Color(0xFF2C2C2E)),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
    'accent swatch and reset save an on-primary pair without changing other settings',
    (tester) async {
      final oled = ThemePresets.oledBlack;
      final original = oled.copyWith(
        typography: oled.typography.copyWith(fontScale: 1.7),
      );
      final provider = await _pumpThemeSettings(tester, original);

      await tester.ensureVisible(find.text('强调色'));
      await tester.pumpAndSettle();
      final accentButton = find.ancestor(
        of: find.text('强调色'),
        matching: find.byType(CupertinoButton),
      );
      await tester.tap(accentButton);
      await tester.pumpAndSettle();
      const yellow = Color(0xFFFFCC00);
      final swatch = find.descendant(
        of: find.byType(GridView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).color == yellow,
        ),
      );
      await tester.scrollUntilVisible(
        swatch,
        80,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(swatch.hitTestable(), findsOneWidget);
      await tester.tap(swatch);
      await tester.pumpAndSettle();
      expect(provider.currentTheme!.colors.primary, yellow);
      expect(provider.currentTheme!.colors.onPrimary, Colors.black);
      final prefs = await SharedPreferences.getInstance();
      final saved = CustomTheme.fromJson(
        jsonDecode(prefs.getString('current_theme_config')!)
            as Map<String, dynamic>,
      );
      expect(saved.colors.primary, yellow);
      expect(saved.colors.onPrimary, Colors.black);

      await tester.tap(accentButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoButton),
          matching: find.text('恢复默认'),
        ),
      );
      await tester.pumpAndSettle();
      final defaults = ThemePresets.defaultDark.colors;
      expect(
        provider.currentTheme!.colors.toJson(),
        original.colors
            .copyWith(primary: defaults.primary, onPrimary: defaults.onPrimary)
            .toJson(),
      );
      expect(provider.currentTheme!.typography.fontScale, 1.7);
      expect(provider.currentTheme!.id, original.id);
    },
  );

  for (final preset in [ThemePresets.defaultLight, ThemePresets.defaultDark]) {
    test('${preset.name} keeps secondary copy, actions and errors legible', () {
      final theme = ThemeBuilderService.buildThemeData(preset);
      final scheme = theme.colorScheme;
      final tokens = theme.extension<AppColorTokens>()!;
      for (final (foreground, background) in [
        (scheme.onSurfaceVariant, scheme.surfaceContainerHighest),
        (tokens.subtitleText, theme.scaffoldBackgroundColor),
        (
          theme.cupertinoOverrideTheme!.primaryContrastingColor!,
          theme.cupertinoOverrideTheme!.primaryColor!,
        ),
        (scheme.onPrimaryContainer, scheme.primaryContainer),
        (scheme.onError, scheme.error),
      ]) {
        expect(_contrast(foreground, background), greaterThanOrEqualTo(4.5));
      }
    });
  }

  test('tooltip and nav labels keep contrast as custom surfaces change', () {
    for (final preset in ThemePresets.all) {
      final theme = ThemeBuilderService.buildThemeData(preset);
      final tooltip = theme.tooltipTheme;
      final fill = (tooltip.decoration as BoxDecoration).color!;
      expect(
        _contrast(tooltip.textStyle!.color!, fill),
        greaterThanOrEqualTo(4.5),
      );
      final tokens = theme.extension<AppColorTokens>()!;
      final navigation = theme.navigationBarTheme.backgroundColor!;
      expect(_contrast(tokens.inactive, navigation), greaterThanOrEqualTo(4.5));
      expect(
        _contrast(tokens.inactive, tokens.secondaryBackground),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('an unedited v2 saved light preset receives the new palette', () async {
    final old = ThemePresets.defaultLight.copyWith(
      version: '2.0.0',
      colors: const ThemeColors(
        primary: Color(0xFF007AFF),
        primaryVariant: Color(0xFF0051A8),
        secondary: Color(0xFF5856D6),
        secondaryVariant: Color(0xFF3634A3),
        background: Color(0xFFF2F2F7),
        surface: Colors.white,
        error: Color(0xFFFF3B30),
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onBackground: Colors.black,
        onSurface: Colors.black,
        onError: Colors.white,
        cardBackground: Colors.white,
        divider: Color(0xFFC6C6C8),
      ),
      typography: const ThemeTypography(letterSpacing: -0.2),
      spacing: const ThemeSpacing(borderRadius: 12, cardElevation: 0),
    );
    SharedPreferences.setMockInitialValues({
      'current_theme_config': jsonEncode(old.toJson()),
    });
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.initialize();

    expect(provider.lightThemeData.scaffoldBackgroundColor, Colors.white);
    expect(
      provider.lightThemeData.colorScheme.primary,
      const Color(0xFF171717),
    );
  });

  test('saved overrides on an older preset are not replaced', () async {
    final customized = ThemePresets.defaultLight.copyWith(
      version: '2.0.0',
      colors: ThemePresets.defaultLight.colors.copyWith(
        primary: const Color(0xFF084C61),
      ),
      typography: ThemePresets.defaultLight.typography.copyWith(fontScale: 1.2),
    );
    SharedPreferences.setMockInitialValues({
      'current_theme_config': jsonEncode(customized.toJson()),
    });
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.initialize();

    final theme = provider.lightThemeData;
    expect(theme.colorScheme.primary, customized.colors.primary);
    expect(theme.textTheme.bodyLarge!.fontSize, closeTo(19.2, 0.01));
  });

  testWidgets('shared action remains tappable on a 320pt screen at 1.6x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultDark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: IOSEmptyState(
            icon: CupertinoIcons.book,
            title: '书架还是空的',
            subtitle: '先添加一本书，或者导入本地文件。',
            buttonText: '添加到书架',
            onButtonPressed: () => taps++,
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(CupertinoButton)).height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(find.text('添加到书架'));
    expect(taps, 1);
  });
}

Future<ThemeProvider> _pumpThemeSettings(
  WidgetTester tester,
  CustomTheme theme,
) async {
  SharedPreferences.setMockInitialValues({});
  final provider = ThemeProvider();
  final prefs = await SharedPreferences.getInstance();
  await provider.applyTheme(theme);
  addTearDown(provider.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(
          create: (_) =>
              SettingsProvider(settingsService: SettingsService(prefs)),
        ),
      ],
      child: Consumer<ThemeProvider>(
        builder: (_, provider, _) => MaterialApp(
          theme: provider.darkThemeData,
          home: const ThemeSettingsScreen(),
        ),
      ),
    ),
  );
  return provider;
}

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
}
