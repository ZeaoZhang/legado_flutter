import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/settings/theme/theme_gallery_page.dart';
import 'package:legado_ios/pages/settings/theme_settings_screen.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/theme/theme_scheduler_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/utils/routes/settings_routes.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _RejectSchedule extends InMemorySharedPreferencesStore {
  _RejectSchedule() : super.empty();

  Completer<bool>? pendingScheduleWrite;

  Future<void> seed(ThemeScheduleConfig schedule) async {
    await super.setValue(
      'String',
      'flutter.${ThemeSchedulerService.storageKey}',
      jsonEncode(schedule.toJson()),
    );
    await super.setValue('Bool', 'flutter.follow_system_brightness', true);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      key.endsWith('theme_schedule_config')
      ? await pendingScheduleWrite?.future ?? false
      : super.setValue(valueType, key, value);
}

class _PauseThemeWrite extends InMemorySharedPreferencesStore {
  _PauseThemeWrite() : super.empty();

  final started = Completer<void>();
  final result = Completer<bool>();
  bool pauseNextTheme = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (pauseNextTheme && key == 'flutter.current_theme_config') {
      pauseNextTheme = false;
      started.complete();
      if (!await result.future) return false;
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('启动应用定时外观，不改动保存的主题，手动选择外观后停止定时', (tester) async {
    final now = DateTime.now();
    final rule = ThemeScheduleConfig(
      mode: ThemeScheduleMode.timeSchedule,
      enableAutoSwitch: true,
      darkModeStartTime: TimeOfDay.fromDateTime(
        now.subtract(const Duration(hours: 2)),
      ),
      lightModeStartTime: TimeOfDay.fromDateTime(
        now.add(const Duration(hours: 2)),
      ),
    );
    SharedPreferences.setMockInitialValues({
      'theme_schedule_config': jsonEncode(rule.toJson()),
      'follow_system_brightness': true,
    });
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    await theme.initialize();
    expect(theme.themeMode, ThemeMode.dark);
    expect(theme.currentTheme?.id, ThemePresets.defaultLight.id);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('current_theme_config'), isNull);
    await theme.setThemeMode(ThemeMode.light);
    expect(theme.schedulerService.config.enableAutoSwitch, false);
    final reopened = ThemeProvider();
    addTearDown(reopened.dispose);
    await reopened.initialize();
    expect(reopened.themeMode, ThemeMode.light);
    expect(reopened.schedulerService.config.enableAutoSwitch, false);
  });

  Future<ThemeProvider> open(WidgetTester tester) async {
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    await theme.initialize();
    final settings = SettingsProvider(
      settingsService: SettingsService(await SharedPreferences.getInstance()),
    );
    addTearDown(settings.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ThemeSettingsScreen()),
        ...getSettingsRoutes().whereType<GoRoute>().where(
          (route) => route.path == AppRouter.themeSchedule,
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: theme),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('定时切换'));
    await tester.pumpAndSettle();
    return theme;
  }

  testWidgets('主题设置可进入定时切换，修改后立即生效且重启保留', (tester) async {
    final theme = await open(tester);
    await tester.tap(find.text('浅色开始时间'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('启用自动切换'));
    await tester.pumpAndSettle();
    expect(theme.schedulerService.config.enableAutoSwitch, true);
    expect(find.text('浅色开始时间'), findsOneWidget);
    expect(find.text('深色开始时间'), findsOneWidget);
    final reopened = ThemeProvider();
    await reopened.initialize();
    expect(reopened.schedulerService.config.enableAutoSwitch, true);
    expect(reopened.themeMode, theme.themeMode);
    reopened.dispose();
    await tester.tap(find.text('启用自动切换'));
    await tester.pumpAndSettle();
    expect(theme.schedulerService.config.enableAutoSwitch, false);
  });

  testWidgets('在切换时刻和恢复前台时重算外观，不改壁纸或历史', (tester) async {
    var now = DateTime(2026, 12, 24, 18, 59, 59);
    final scheduler = ThemeSchedulerService(now: () => now);
    final theme = ThemeProvider(scheduler: scheduler);
    try {
      await theme.initialize();
      final rule = ThemeScheduleConfig.defaultConfig.copyWith(
        enableAutoSwitch: true,
      );
      expect(await theme.updateSchedule(rule), isTrue);
      expect(theme.themeMode, ThemeMode.light);
      expect(scheduler.nextChange, DateTime(2026, 12, 24, 19));
      var updates = 0;
      theme.addListener(() => updates++);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(theme.themeMode, ThemeMode.dark);
      expect(updates, 1);
      expect(scheduler.nextChange, DateTime(2026, 12, 25, 7));
      scheduler.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = DateTime(2026, 12, 25, 8);
      scheduler.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(theme.themeMode, ThemeMode.light);
      expect(updates, 2);
      expect(theme.canUndo, false);
      expect((await SharedPreferences.getInstance()).getKeys(), {
        ThemeSchedulerService.storageKey,
      });
      expect(
        await theme.updateSchedule(
          rule.copyWith(darkModeStartTime: rule.lightModeStartTime),
        ),
        isFalse,
      );
      expect(scheduler.config.darkModeStartTime, rule.darkModeStartTime);
      expect(
        await theme.updateSchedule(
          rule.copyWith(
            darkModeStartTime: const TimeOfDay(hour: 6, minute: 0),
            lightModeStartTime: const TimeOfDay(hour: 18, minute: 0),
          ),
        ),
        isTrue,
      );
      expect(theme.themeMode, ThemeMode.dark);
      expect(scheduler.nextChange, DateTime(2026, 12, 25, 18));
    } finally {
      theme.dispose();
    }
  });

  testWidgets('日出日落只使用实际填写的合法坐标，换用指定时间清除位置', (tester) async {
    final theme = await open(tester);
    await tester.tap(find.text('切换方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日出日落'));
    await tester.pumpAndSettle();
    expect(find.text('参考位置'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '91, NaN');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('纬度须在'), findsOneWidget);
    expect(theme.schedulerService.config.hasLocation, false);
    await tester.enterText(find.byType(TextFormField), '30.5，-115.1');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(theme.schedulerService.config.latitude, 30.5);
    expect(theme.schedulerService.config.longitude, -115.1);
    await tester.tap(find.text('切换方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('指定时间'));
    await tester.pumpAndSettle();
    expect(theme.schedulerService.config.latitude, isNull);
    expect(theme.schedulerService.config.longitude, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(ThemeSchedulerService.storageKey),
      isNot(contains('115.1')),
    );
  });

  testWidgets('极昼和极夜不生成虚构的日出日落时间', (tester) async {
    var now = DateTime(2026, 6, 20, 12);
    final service = ThemeSchedulerService(now: () => now);
    final theme = ThemeProvider(scheduler: service);
    try {
      await theme.initialize();
      final rule = ThemeScheduleConfig.defaultConfig.copyWith(
        enableAutoSwitch: true,
        mode: ThemeScheduleMode.sunset,
      );
      expect(await theme.updateSchedule(rule), false);
      await theme.updateSchedule(rule.copyWith(latitude: 89, longitude: 12));
      expect(theme.themeMode, ThemeMode.light);
      expect(service.nextChange, isNull);
      now = DateTime(2026, 12, 22, 12);
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(theme.themeMode, ThemeMode.dark);
      expect(service.nextChange, isNull);
      await theme.updateSchedule(rule.copyWith(mode: ThemeScheduleMode.system));
      expect(theme.themeMode, ThemeMode.system);
    } finally {
      theme.dispose();
    }
  });

  testWidgets('定时规则写入失败时保留原有外观并提示', (tester) async {
    SharedPreferencesStorePlatform.instance = _RejectSchedule();
    final theme = await open(tester);
    await tester.tap(find.text('启用自动切换'));
    await tester.pumpAndSettle();
    expect(theme.schedulerService.config.enableAutoSwitch, false);
    expect(find.textContaining('定时切换保存失败'), findsOneWidget);
  });

  testWidgets('主题写入失败不影响排队保存的定时规则及已提交的自定义主题', (tester) async {
    final store = _PauseThemeWrite();
    SharedPreferencesStorePlatform.instance = store;
    final provider = ThemeProvider(
      scheduler: ThemeSchedulerService(now: () => DateTime(2026, 12, 24, 23)),
    );
    final reopened = ThemeProvider(
      scheduler: ThemeSchedulerService(now: () => DateTime(2026, 12, 24, 23)),
    );
    try {
      await provider.initialize();
      const committedColor = Color(0xFF00695C);
      final committed = ThemePresets.defaultLight.copyWith(
        id: 'committed-paper',
        name: '已保存',
        isPreset: false,
        colors: ThemePresets.defaultLight.colors.copyWith(
          primary: committedColor,
        ),
      );
      await provider.addCustomTheme(committed);
      expect(await provider.applyTheme(committed), isTrue);
      await provider.setFollowSystemBrightness(true);
      provider.clearHistory();

      final rejected = committed.copyWith(
        colors: committed.colors.copyWith(primary: const Color(0xFFB3261E)),
      );
      store.pauseNextTheme = true;
      final applying = provider.applyTheme(rejected, stopSchedule: true);
      await store.started.future;
      final schedule = ThemeScheduleConfig.defaultConfig.copyWith(
        enableAutoSwitch: true,
      );
      final scheduling = provider.updateSchedule(schedule);
      store.result.complete(false);
      expect(await applying, isFalse);
      expect(await scheduling, isTrue);
      expect(provider.canUndo, isFalse);

      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await reopened.initialize();
      for (final theme in [provider, reopened]) {
        expect(theme.currentTheme?.id, committed.id);
        expect(theme.currentTheme?.colors.primary, committedColor);
        expect(theme.customThemes.single.colors.primary, committedColor);
        expect(theme.followSystemBrightness, isTrue);
        expect(theme.schedulerService.config.enableAutoSwitch, isTrue);
        expect(theme.themeMode, ThemeMode.dark);
      }
    } finally {
      provider.dispose();
      reopened.dispose();
    }
  });

  testWidgets('排队的主题保存成功后，撤销回到已提交的主题而不是失败的主题', (tester) async {
    final store = _PauseThemeWrite();
    SharedPreferencesStorePlatform.instance = store;
    final provider = ThemeProvider();
    try {
      await provider.initialize();
      final committed = ThemePresets.defaultLight;
      final rejected = committed.copyWith(id: 'rejected', name: '失败');
      final accepted = committed.copyWith(id: 'accepted', name: '成功');
      store.pauseNextTheme = true;
      final applyingA = provider.applyTheme(rejected);
      await store.started.future;
      final applyingB = provider.applyTheme(accepted);
      final preview = committed.copyWith(id: 'preview', name: '预览');
      provider.previewTheme(preview);
      expect(provider.currentTheme, same(preview));

      store.result.complete(false);
      expect(await applyingA, isFalse);
      expect(await applyingB, isTrue);
      expect(provider.currentTheme, same(preview));
      provider.cancelPreview();
      expect(provider.currentTheme?.id, accepted.id);

      await provider.undo();
      expect(provider.currentTheme?.id, committed.id);
      expect(provider.canUndo, isFalse);
      expect(provider.canRedo, isTrue);
      await provider.reloadSettings();
      expect(provider.currentTheme?.id, committed.id);
    } finally {
      provider.dispose();
    }
  });

  testWidgets('撤销写入失败后仍可再次撤销到已提交的主题', (tester) async {
    final store = _PauseThemeWrite();
    SharedPreferencesStorePlatform.instance = store;
    final provider = ThemeProvider();
    try {
      await provider.initialize();
      final initial = ThemePresets.defaultLight;
      final applied = initial.copyWith(id: 'applied', name: '已应用');
      expect(await provider.applyTheme(applied), isTrue);

      store.pauseNextTheme = true;
      final undo = expectLater(provider.undo(), throwsStateError);
      await store.started.future;
      store.result.complete(false);
      await undo;
      expect(provider.currentTheme?.id, applied.id);
      expect(provider.canUndo, isTrue);
      expect(provider.canRedo, isFalse);

      await provider.undo();
      expect(provider.currentTheme?.id, initial.id);
      await provider.redo();
      expect(provider.currentTheme?.id, applied.id);
    } finally {
      provider.dispose();
    }
  });

  for (final fromPreview in [true, false]) {
    testWidgets('图库${fromPreview ? '预览确认' : '长按应用'}在相反时段保留手选主题', (
      tester,
    ) async {
      final provider = ThemeProvider(
        scheduler: ThemeSchedulerService(now: () => DateTime(2026, 12, 24, 23)),
      );
      try {
        await provider.initialize();
        await provider.setFollowSystemBrightness(true);
        await provider.updateSchedule(
          ThemeScheduleConfig.defaultConfig.copyWith(enableAutoSwitch: true),
        );
        final selected = ThemePresets.defaultLight.copyWith(
          id: 'gallery-paper',
          name: '图库纸张主题',
          isPreset: false,
        );
        await provider.addCustomTheme(selected);
        expect(provider.themeMode, ThemeMode.dark);

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: provider,
            child: const MaterialApp(
              home: ThemeGalleryPage(showCustomOnly: true),
            ),
          ),
        );
        final tile = find.text(selected.name);
        if (fromPreview) {
          await tester.tap(tile);
        } else {
          await tester.longPress(tile);
        }
        await tester.pumpAndSettle();
        final apply = find.text('应用主题');
        if (fromPreview) {
          final preview = find.byType(Dialog);
          final scroll = find.descendant(
            of: preview,
            matching: find.byType(Scrollable),
          );
          await tester.scrollUntilVisible(
            apply.hitTestable(),
            150,
            scrollable: scroll,
          );
          await tester.pumpAndSettle();
        }
        await tester.tap(apply);
        await tester.pumpAndSettle();

        expect(find.text('已应用主题: ${selected.name}'), findsOneWidget);
        expect(provider.themeMode, ThemeMode.light);
        await provider.reloadSettings();
        expect(provider.currentTheme?.id, selected.id);
        expect(provider.themeMode, ThemeMode.light);
        expect(provider.followSystemBrightness, isFalse);
        expect(provider.schedulerService.config.enableAutoSwitch, isFalse);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        provider.dispose();
      }
    });
  }

  testWidgets('图库保存失败不报告成功且保留原主题及自动切换', (tester) async {
    final store = _RejectSchedule();
    SharedPreferencesStorePlatform.instance = store;
    final schedule = ThemeScheduleConfig.defaultConfig.copyWith(
      enableAutoSwitch: true,
    );
    await store.seed(schedule);
    final save = store.pendingScheduleWrite = Completer<bool>();
    final provider = ThemeProvider(
      scheduler: ThemeSchedulerService(now: () => DateTime(2026, 12, 24, 23)),
    );
    try {
      await provider.initialize();
      final selected = ThemePresets.defaultLight.copyWith(
        id: 'gallery-paper',
        name: '图库纸张主题',
        isPreset: false,
      );
      await provider.addCustomTheme(selected);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(
            home: ThemeGalleryPage(showCustomOnly: true),
          ),
        ),
      );
      await tester.longPress(find.text(selected.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用主题'));
      await tester.pumpAndSettle();
      expect(find.text('已应用主题: ${selected.name}'), findsNothing);
      expect(find.textContaining('主题保存失败'), findsNothing);

      save.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('已应用主题: ${selected.name}'), findsNothing);
      expect(find.textContaining('主题保存失败'), findsOneWidget);
      expect(provider.canUndo, isFalse);
      expect(provider.currentTheme?.id, ThemePresets.defaultLight.id);
      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.followSystemBrightness, isTrue);
      expect(provider.schedulerService.config.enableAutoSwitch, isTrue);
      await provider.reloadSettings();
      expect(provider.currentTheme?.id, ThemePresets.defaultLight.id);
      expect(provider.themeMode, ThemeMode.dark);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      provider.dispose();
    }
  });

  testWidgets('深色时编辑卡片色只修改当前外观的真实卡片，重启仍有效', (tester) async {
    final theme = ThemeProvider(
      scheduler: ThemeSchedulerService(now: () => DateTime(2026, 12, 24, 23)),
    );
    final settings = SettingsProvider(
      settingsService: SettingsService(await SharedPreferences.getInstance()),
    );
    addTearDown(settings.dispose);
    try {
      await theme.initialize();
      final scaled = ThemePresets.defaultLight.copyWith(
        typography: ThemePresets.defaultLight.typography.copyWith(
          fontScale: 1.2,
        ),
      );
      await theme.applyTheme(scaled);
      await theme.updateSchedule(
        ThemeScheduleConfig.defaultConfig.copyWith(enableAutoSwitch: true),
      );
      final original = theme.lightThemeData.cardTheme.color;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: theme),
            ChangeNotifierProvider.value(value: settings),
          ],
          child: MaterialApp(
            theme: theme.darkThemeData,
            home: const ThemeSettingsScreen(),
          ),
        ),
      );
      expect(find.text(ThemePresets.defaultDark.name), findsOneWidget);
      expect(
        theme.darkThemeData.textTheme.bodyMedium!.fontSize,
        theme.lightThemeData.textTheme.bodyMedium!.fontSize,
      );
      await tester.tap(find.text('卡片色'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('颜色 #2C2C2E'));
      await tester.pumpAndSettle();
      await theme.reloadSettings();
      await tester.pumpAndSettle();
      expect(theme.darkThemeData.cardTheme.color, const Color(0xff2c2c2e));
      expect(theme.lightThemeData.cardTheme.color, original);
      expect(theme.schedulerService.config.enableAutoSwitch, true);
      expect(theme.currentTheme?.id, scaled.id);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      theme.dispose();
    }
  });
}
