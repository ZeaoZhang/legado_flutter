import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/my/my_main_page.dart';
import 'package:legado_ios/pages/settings/performance_monitor_page.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/providers/replace_rule_provider.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/routes/settings_routes.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/settings_export_import_page.dart';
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
      '导出/导入设置',
      '预下载设置',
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
        tester.widget<ListTile>(find.widgetWithText(ListTile, '打开书架')).enabled,
        isTrue,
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
      final search = find.widgetWithText(ListTile, '搜索书籍');
      expect(tester.widget<ListTile>(search).enabled, isFalse);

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

  testWidgets('settings export import page uses iOS grouped layout', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: SettingsExportImportPage()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoSliverNavigationBar), findsOneWidget);
    expect(find.text('导出/导入设置'), findsWidgets);
    expect(find.text('导出设置'), findsOneWidget);
    expect(find.text('导入设置'), findsOneWidget);
    expect(
      find.textContaining('不包含主题配色与自定义主题、书籍数据、阅读进度、购买记录、书源或 RSS 规则'),
      findsOneWidget,
    );
  });

  testWidgets('performance monitor page uses iOS grouped layout', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PerformanceMonitorPage()));
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoSliverNavigationBar), findsOneWidget);
    expect(find.text('性能监控'), findsWidgets);
    expect(find.text('资源概览'), findsOneWidget);
    expect(find.text('内存使用'), findsOneWidget);
    expect(find.text('帧率'), findsOneWidget);
  });
}
