import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/purchase/reading_presets_page.dart';
import 'package:legado_ios/services/purchase/reading_presets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reading_presets_test.dart' show MemoryConfig;

const _channel = MethodChannel('legado/store');

class _FailingConfig extends MemoryConfig {
  bool failWrites = false;

  @override
  Future<void> setValue(String key, String value) async {
    if (failWrites) throw StateError('Disk write failed');
    await super.setValue(key, value);
  }
}

void main() {
  testWidgets(
    'reader previews the live config and returns a preset only on apply',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repository = MemoryConfig();
      final config = ReadConfig.defaultConfig.copyWith(textSize: 28);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(_channel, (_) async {
        calls++;
        return {'state': 'owned'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final results = <ReadingPreset?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  results.add(
                    await Navigator.of(context).push<ReadingPreset>(
                      MaterialPageRoute(
                        builder: (_) => ReadingPresetsPage(
                          current: config,
                          repository: repository,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('打开预设'),
              ),
            ),
          ),
        ),
      );
      expect(calls, 0);
      await tester.tap(find.text('打开预设'));
      await tester.pumpAndSettle();

      final preview = find.text('预览当前排版');
      await tester.scrollUntilVisible(preview, 120);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      final sample = tester.widget<Text>(find.textContaining('清晨的光'));
      expect(sample.style?.fontSize, 28);
      expect(find.text('应用此方案'), findsNothing);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      final save = find.text('保存为我的方案');
      await tester.scrollUntilVisible(save, 150);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), ' 纸书感 ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(results, isEmpty);
      final saved = (await ReadingPresets(repository).load()).single;
      expect(saved.name, '纸书感');
      expect(saved.applyTo(ReadConfig.defaultConfig).textSize, 28);

      final choice = find.text('纸书感');
      await tester.scrollUntilVisible(choice, 150);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(results, isEmpty);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用此方案'));
      await tester.pumpAndSettle();
      expect(results.single?.name, '纸书感');
      expect(prefs.containsKey('read_config'), isFalse);

      await tester.tap(find.text('打开预设'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(results.last, isNull);
    },
  );

  testWidgets(
    'reader can preview with no product, purchase pending or offline',
    (tester) async {
      final repository = MemoryConfig();
      final config = ReadConfig.defaultConfig;
      await ReadingPresets(repository).save('通勤方案', config);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var state = <String, String>{'state': 'unavailable'};
      var purchaseState = 'cancelled';
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'purchase') {
          return {'state': purchaseState, 'price': '€3,99'};
        }
        if (call.method == 'restore') {
          return state = {'state': 'owned'};
        }
        if (state['state'] == 'offline') {
          throw PlatformException(code: 'offline');
        }
        return state;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: ReadingPresetsPage(current: config, repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('暂时无法核验权益'), findsOneWidget);
      expect(find.textContaining('买断 Pro ·'), findsNothing);
      expect(find.textContaining('仅恢复 Pro 权益'), findsOneWidget);

      state = {'state': 'available', 'price': '€3,99'};
      await tester.tap(find.text('刷新权益'));
      await tester.pumpAndSettle();
      final buy = find.text('买断 Pro · €3,99');
      await tester.tap(buy);
      await tester.pumpAndSettle();
      expect(find.text('操作已取消，未解锁 Pro。'), findsOneWidget);
      purchaseState = 'pending';
      await tester.tap(buy);
      await tester.pumpAndSettle();
      expect(find.textContaining('交易待确认'), findsOneWidget);
      expect(buy, findsNothing);

      state = {'state': 'offline'};
      await tester.tap(find.text('刷新权益'));
      await tester.pumpAndSettle();
      expect(find.textContaining('请检查网络'), findsOneWidget);
      final choice = find.text('通勤方案');
      await tester.scrollUntilVisible(choice, 150);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(find.text('通勤方案 · 排版预览'), findsOneWidget);
      expect(find.text('应用此方案'), findsNothing);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      final restore = find.text('恢复购买');
      await tester.scrollUntilVisible(restore, -150);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(choice, 150);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(find.text('应用此方案'), findsOneWidget);

      state = {'state': 'revoked'};
      await tester.tap(find.text('应用此方案'));
      await tester.pumpAndSettle();
      expect(find.byType(ReadingPresetsPage), findsOneWidget);
      expect(find.text('暂时无法验证 Pro 权益，请刷新后重试。'), findsOneWidget);
      expect((await ReadingPresets(repository).load()).single.name, '通勤方案');
    },
  );

  testWidgets('naming on a small screen with large text keeps failed drafts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final repository = _FailingConfig();
    final config = ReadConfig.defaultConfig;
    await ReadingPresets(repository).save('夜读', config);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      _channel,
      (_) async => {'state': 'owned'},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: ReadingPresetsPage(current: config, repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    final save = find.text('保存为我的方案');
    await tester.scrollUntilVisible(save, 160);
    await tester.tap(save);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 255);
    await tester.pumpAndSettle();
    final field = find.byType(TextFormField);
    await tester.enterText(field, ' 夜读 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('此名称已存在'), findsOneWidget);

    repository.failWrites = true;
    await tester.enterText(field, '新方案');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('未能保存更改，请重试。'), findsOneWidget);
    expect(tester.widget<TextFormField>(field).controller?.text, '新方案');
    expect((await ReadingPresets(repository).load()).single.name, '夜读');
    expect(tester.takeException(), isNull);

    final cancel = find.text('取消');
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect((await ReadingPresets(repository).load()).single.name, '夜读');
  });

  testWidgets('a timed out product lookup is not a pending transaction', (
    tester,
  ) async {
    const channel = MethodChannel('legado/store');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final slow = Completer<Object?>();
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      if (calls == 1) return slow.future;
      if (!slow.isCompleted) return {'state': 'busy'};
      return {'state': 'available', 'price': '¥18'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(home: ReadingPresetsPage(repository: MemoryConfig())),
    );
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    for (final label in ['刷新权益', '恢复购买']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining('仍在处理'), findsOneWidget);
      expect(find.textContaining('交易待确认'), findsNothing);
    }
    slow.complete({'state': 'owned'});
    await tester.pump();
    expect(find.text('已验证 Pro 权益'), findsNothing);
    await tester.tap(find.text('刷新权益'));
    await tester.pumpAndSettle();
    expect(find.text('买断 Pro · ¥18'), findsOneWidget);
  });

  testWidgets('older iOS keeps previews without unsupported purchase actions', (
    tester,
  ) async {
    const channel = MethodChannel('legado/store');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'state': 'unsupported'},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(home: ReadingPresetsPage(repository: MemoryConfig())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('iOS 15'), findsOneWidget);
    expect(find.text('恢复购买'), findsNothing);
    expect(find.text('刷新权益'), findsNothing);
    await tester.tap(find.text('标准'));
    await tester.pumpAndSettle();
    expect(find.text('标准 · 排版预览'), findsOneWidget);
  });

  testWidgets(
    'preview is read-only; refund disables switching without deleting data',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repository = MemoryConfig();
      await ReadingPresets(repository).save('夜间大字', ReadConfig.defaultConfig);
      const channel = MethodChannel('legado/store');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var state = 'available';
      var purchases = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'purchase') {
          purchases++;
          return {'state': 'cancelled', 'price': '¥18'};
        }
        if (call.method == 'restore') state = 'owned';
        return {'state': state, 'price': '¥18'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        MaterialApp(home: ReadingPresetsPage(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('紧凑'));
      await tester.pumpAndSettle();
      expect(find.text('紧凑 · 排版预览'), findsOneWidget);
      expect(find.text('切换至此预设'), findsNothing);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(prefs.containsKey('read_config'), isFalse);

      await tester.tap(find.text('买断 Pro · ¥18'));
      await tester.pumpAndSettle();
      expect(find.text('操作已取消，未解锁 Pro。'), findsOneWidget);
      await tester.tap(find.text('买断 Pro · ¥18'));
      await tester.pumpAndSettle();
      expect(purchases, 2);
      expect(find.text('已验证 Pro 权益'), findsNothing);
      await tester.tap(find.text('恢复购买'));
      await tester.pumpAndSettle();
      expect(find.text('已验证 Pro 权益'), findsOneWidget);

      final saved = find.text('夜间大字');
      await tester.scrollUntilVisible(saved, 150);
      await tester.tap(saved);
      await tester.pumpAndSettle();
      await tester.tap(find.text('切换至此预设'));
      await tester.pumpAndSettle();
      expect(prefs.getString('read_config'), isNotNull);

      state = 'revoked';
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('entitlementsChanged'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      final buyAgain = find.text('买断 Pro · ¥18');
      await tester.scrollUntilVisible(buyAgain, -150);
      expect(buyAgain, findsOneWidget);
      await tester.scrollUntilVisible(saved, 150);
      await tester.tap(saved);
      await tester.pumpAndSettle();
      expect(find.text('夜间大字 · 排版预览'), findsOneWidget);
      expect(find.text('切换至此预设'), findsNothing);
      expect((await ReadingPresets(repository).load()).single.name, '夜间大字');
    },
  );

  testWidgets('verified owner can name and delete a preset', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = MemoryConfig();
    const channel = MethodChannel('legado/store');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'state': 'owned'},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(home: ReadingPresetsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, '保存当前排版');
    await tester.scrollUntilVisible(save, 150);
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请输入预设名称'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' 通勤 ');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final delete = find.byTooltip('删除 通勤');
    await tester.scrollUntilVisible(delete, 150);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(await ReadingPresets(repository).load(), isEmpty);
  });
}
