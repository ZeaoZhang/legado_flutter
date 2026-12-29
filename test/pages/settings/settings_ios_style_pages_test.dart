import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/my/my_main_page.dart';
import 'package:legado_ios/pages/settings/advanced_settings_screen.dart';
import 'package:legado_ios/pages/settings/general_settings_page.dart';
import 'package:legado_ios/pages/settings/network_settings_screen.dart';
import 'package:legado_ios/pages/settings/theme_settings_screen.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/pages/settings/reading_settings_page.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/providers/replace_rule_provider.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/routes/settings_routes.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/settings_screen.dart';
import 'package:legado_ios/pages/settings/siri_shortcuts_settings_page.dart';
import 'package:siri_shortcuts/siri_shortcuts.dart';
// Use the plugin's Pigeon codec to test the real Dart channel boundary.
// ignore: implementation_imports
import 'package:siri_shortcuts/src/siri_shortcuts_api.g.dart'
    show SiriShortcutsApi;

class _EmptyRulesDatabase extends Fake implements DatabaseService {
  @override
  Future<List<Map<String, dynamic>>> getAllReplaceRules() async => [];
}

const _siriChannel = BasicMessageChannel<Object?>(
  'dev.flutter.pigeon.SiriShortcutsApi.createShortcut',
  SiriShortcutsApi.codec,
);

void _mockSiri(Future<Object?> Function(Object?) handler) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(_siriChannel, handler);
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<Object?>(_siriChannel, null),
  );
}

Future<void> _openSiriSettings(WidgetTester tester) async {
  final entry = find.text('Siri 快捷指令');
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
  await tester.tap(entry, warnIfMissed: true);
  await tester.pumpAndSettle();
  expect(find.byType(SiriShortcutsSettingsPage), findsOneWidget);
}

void main() {
  testWidgets('应用设置只保留一级入口之外的设置，所有按钮等高', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    for (final title in [
      '通用设置',
      '网络设置',
      '代理设置',
      '存储与缓存',
      '预加载设置',
      '书源监控',
      '高级设置',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    for (final title in [
      '阅读设置',
      '主题与外观',
      'Web 服务',
      '云同步',
      '备份与恢复',
      '导出/导入设置',
      '替换规则',
      '隐私与安全',
    ]) {
      expect(find.text(title), findsNothing);
    }
    final rows = find.byType(IOSListTile);
    final rowHeight = tester.getSize(rows.first).height;
    for (final row in rows.evaluate()) {
      expect(tester.getSize(find.byWidget(row.widget)).height, rowHeight);
    }
  });

  testWidgets(
    'Siri settings entry is hidden on Android',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      expect(find.text('Siri 快捷指令'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'opening Siri settings is passive; a tap submits one shortcut',
    (tester) async {
      final calls = <ShortcutOptions>[];
      final pending = Completer<Object?>();
      _mockSiri((message) {
        calls.add((message as List<Object?>).single as ShortcutOptions);
        return pending.future;
      });

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      expect(calls, isEmpty);
      await _openSiriSettings(tester);
      expect(calls, isEmpty);
      expect(find.byType(SwitchListTile), findsNothing);

      for (final title in ['继续阅读', '朗读书籍', '打开书架', '搜索书籍']) {
        expect(find.text(title), findsOneWidget);
      }
      await tester.tap(find.text('打开书架'));
      await tester.tap(find.text('搜索书籍'));
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(calls.single.activityType, 'com.legado.openBookshelf');
      expect(calls.single.title, '打开书架');
      expect(calls.single.suggestedInvocationPhrase, '打开我的书架');
      expect(calls.single.userInfo, {'action': 'openBookshelf'});

      pending.complete({
        'result': CreateShortcutResult(status: CreateShortcutStatus.cancelled),
      });
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(
        tester
            .widget<IOSListTile>(find.widgetWithText(IOSListTile, '打开书架'))
            .onTap,
        isNotNull,
      );
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets(
    'editor guard survives leaving and reopening the Siri page',
    (tester) async {
      final pending = Completer<Object?>();
      var calls = 0;
      _mockSiri((_) async {
        if (++calls == 1) return pending.future;
        return {
          'result': CreateShortcutResult(status: CreateShortcutStatus.updated),
        };
      });

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await _openSiriSettings(tester);
      await tester.tap(find.text('搜索书籍'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      Navigator.of(
        tester.element(find.byType(SiriShortcutsSettingsPage)),
      ).pop();
      await tester.pumpAndSettle();
      await _openSiriSettings(tester);
      final search = find.widgetWithText(IOSListTile, '搜索书籍');
      expect(tester.widget<IOSListTile>(search).onTap, isNull);

      pending.complete({
        'result': CreateShortcutResult(status: CreateShortcutStatus.added),
      });
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('已更新 Siri 快捷指令'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets(
    'Siri result is removed when returning to app settings',
    (tester) async {
      _mockSiri(
        (_) async => {
          'result': CreateShortcutResult(status: CreateShortcutStatus.added),
        },
      );
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await _openSiriSettings(tester);
      await tester.tap(find.text('继续阅读'));
      await tester.pumpAndSettle();
      expect(find.text('已添加 Siri 快捷指令'), findsOneWidget);

      Navigator.of(
        tester.element(find.byType(SiriShortcutsSettingsPage)),
      ).pop();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('已添加 Siri 快捷指令'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  final siriReplies = <String, Object>{
    '已添加 Siri 快捷指令': {
      'result': CreateShortcutResult(status: CreateShortcutStatus.added),
    },
    '已删除 Siri 快捷指令': {
      'result': CreateShortcutResult(status: CreateShortcutStatus.deleted),
    },
    '无法编辑 Siri 快捷指令：原生编辑失败': {
      'result': CreateShortcutResult(
        status: CreateShortcutStatus.cancelled,
        errorMessage: '原生编辑失败',
      ),
    },
    '无法编辑 Siri 快捷指令：通道错误': {
      'error': {'code': 'error', 'message': '通道错误'},
    },
  };
  for (final reply in siriReplies.entries) {
    testWidgets(
      'Siri editor reports ${reply.key}',
      (tester) async {
        _mockSiri((_) async => reply.value);
        await tester.pumpWidget(
          const MaterialApp(home: SiriShortcutsSettingsPage()),
        );
        await tester.tap(find.text('继续阅读'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(reply.key),
          ),
          findsOneWidget,
        );
      },
      variant: const TargetPlatformVariant({TargetPlatform.iOS}),
    );
  }

  testWidgets('我的能进入真实规则管理，取消放弃后仍能继续编辑', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const MyMainPage()),
        ...getSettingsRoutes(),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => WebServiceProvider()),
          ChangeNotifierProvider(
            create: (_) =>
                ReplaceRuleProvider(databaseService: _EmptyRulesDatabase()),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('替换规则'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换规则'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加替换规则'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '规则草稿');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('规则草稿'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('添加替换规则'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(MyMainPage), findsOneWidget);
  });

  testWidgets('旧性能监控链接回到高级设置，不再展示静态指标或重复的搜索开关', (tester) async {
    final router = GoRouter(
      initialLocation: '/performance',
      routes: getSettingsRoutes(),
    );
    addTearDown(router.dispose);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(prefs)),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AdvancedSettingsScreen), findsOneWidget);
    expect(find.text('启用日志记录'), findsOneWidget);
    expect(find.text('修复书籍编码'), findsOneWidget);
    for (final label in [
      '每批加载结果数量',
      '性能监控',
      '调试模式',
      '日志级别',
      '156 MB / 512 MB',
      '隐私与安全',
    ]) {
      expect(find.text(label), findsNothing);
    }
    await tester.tap(find.text('修复书籍编码'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AdvancedSettingsScreen), findsOneWidget);
  });

  testWidgets('通用设置使用书架布局和排序，搜索的最小批次可以保存为 1', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsProvider(settingsService: SettingsService(prefs));
    final shelf = BookshelfProvider(databaseService: DatabaseService.instance);
    addTearDown(settings.dispose);
    addTearDown(shelf.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: shelf),
        ],
        child: const MaterialApp(home: GeneralSettingsPage()),
      ),
    );
    Future<void> select(String title, String value) async {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    final firstRow = tester.getSize(find.byType(IOSListTile).first);
    expect(firstRow.height, greaterThanOrEqualTo(48));
    for (final title in ['显示未读标记', '常显书架滚动条', '目录简繁转换']) {
      final tile = find.ancestor(
        of: find.text(title),
        matching: find.byType(IOSListTile),
      );
      expect(tester.getSize(tile), firstRow, reason: title);
    }
    await select('书架布局', '列表');
    expect(shelf.viewMode, 'list');
    await select('书籍排序', '按作者');
    expect(shelf.sortType, 'author');
    expect(find.text('线程数'), findsNothing);
    final batch = find.text('每批命中书源数');
    await tester.ensureVisible(batch);
    await tester.pumpAndSettle();
    await tester.tap(batch);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1');
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(settings.source.searchResultBatchSize, 1);
    expect(find.text('1 个'), findsOneWidget);
  });

  testWidgets('网络标识取消不保存，拒绝换行，确认后持久化', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);
    final settings = SettingsProvider(settingsService: service);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: const MaterialApp(home: NetworkSettingsScreen()),
      ),
    );
    final original = settings.network.userAgent;
    Future<void> open() async {
      await tester.tap(find.text('User-Agent'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(find.byType(TextFormField), 'test');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(settings.network.userAgent, original);
    await open();
    await tester.enterText(find.byType(TextFormField), 'line 1\nline 2');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入一行'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' Reader UI ');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(settings.network.userAgent, 'Reader UI');
    expect(find.text('自定义浏览器标识'), findsOneWidget);
    expect((await service.loadNetworkSettings()).userAgent, 'Reader UI');
  });

  testWidgets('外观从跟随系统切换到深色只应用一次并可恢复', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsProvider(settingsService: SettingsService(prefs));
    final theme = ThemeProvider();
    addTearDown(settings.dispose);
    addTearDown(theme.dispose);
    await theme.reloadSettings();
    await theme.setThemeMode(ThemeMode.system);
    final modes = <ThemeMode>[];
    theme.addListener(() => modes.add(theme.themeMode));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: theme),
        ],
        child: const MaterialApp(home: ThemeSettingsScreen()),
      ),
    );
    expect(find.text('跟随系统'), findsOneWidget);
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(modes, [ThemeMode.dark]);
    await theme.reloadSettings();
    expect(theme.themeMode, ThemeMode.dark);
    expect(theme.currentTheme!.isDark, isTrue);
  });

  testWidgets('阅读偏好和阅读器共用配置，窄屏大字下开关仍靠右对齐', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final manager = ReadConfigManager(sharedPreferences: prefs);
    await manager.saveReadConfig(
      ReadConfig(
        textSize: 24,
        showTitle: false,
        pageAnim: PageFlipAnimation.scroll.index,
      ),
    );
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const ReadingSettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('滚动'), findsOneWidget);
    expect(find.text('朗读设置'), findsOneWidget);
    expect(find.text('播放时音量键翻页'), findsNothing);
    final toggles = find.byType(CupertinoSwitch);
    for (final node in toggles.evaluate()) {
      expect(tester.getRect(find.byWidget(node.widget)).right, closeTo(300, 1));
    }
    Future<void> tap(String title) async {
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    await tap('阅读手势');
    expect(find.text('滚动阅读手势'), findsOneWidget);
    await tap('知道了');
    await tap('章标题');
    await tap('时间');
    await tap('翻页动画');
    await tap('滑动');
    final saved = ReadConfigManager(sharedPreferences: prefs).loadReadConfig();
    expect(saved.pageAnim, PageFlipAnimation.slide.index);
    expect(saved.showTitle, isTrue);
    expect(saved.showTime, isFalse);
    expect(saved.textSize, 24);
    expect(tester.takeException(), isNull);
  });
}
