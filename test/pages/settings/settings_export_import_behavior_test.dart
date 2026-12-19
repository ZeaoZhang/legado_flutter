import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/settings_export_import_page.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/services/settings/config_export_import_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/subscription/subscription_auto_update_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test_utils/test_environment.dart';

class _FakeFilePicker extends FilePicker {
  FilePickerResult? result;
  Object? error;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (error != null) throw error!;
    return result;
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => null;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async => null;
}

class _RecordingAutoUpdateService extends SubscriptionAutoUpdateService {
  _RecordingAutoUpdateService()
    : super(
        dio: Dio(),
        subscriptionRepository: RuleSubscriptionRepository(),
        bookSourceRepository: BookSourceRepository(),
      );

  int startCalls = 0;
  int stopCalls = 0;
  int? lastInterval;

  @override
  void start({int checkInterval = 60}) {
    startCalls++;
    lastInterval = checkInterval;
  }

  @override
  void stop() {
    stopCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  late TestEnvironment env;
  late SettingsProvider provider;
  late _FakeFilePicker picker;
  late _RecordingAutoUpdateService autoUpdate;

  setUp(() async {
    env = await TestEnvironment.setup(separateApplicationSupport: true);
    final prefs = await SharedPreferences.getInstance();
    provider = SettingsProvider(settingsService: SettingsService(prefs));
    picker = _FakeFilePicker();
    FilePicker.platform = picker;
    autoUpdate = _RecordingAutoUpdateService();
  });

  tearDown(() async {
    provider.dispose();
    autoUpdate.dispose();
    await env.tearDown();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.runAsync(() => provider.initialize());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          Provider<SubscriptionAutoUpdateService>.value(value: autoUpdate),
        ],
        child: const MaterialApp(home: SettingsExportImportPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpTask(
    WidgetTester tester,
    Finder expected, {
    Future<void> Function()? action,
  }) async {
    if (action != null) await tester.runAsync(action);
    final elapsed = Stopwatch()..start();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    while (expected.evaluate().isEmpty &&
        elapsed.elapsed < const Duration(seconds: 3)) {
      // File IO runs on the real clock; widget updates run on the test clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(expected, findsWidgets);
  }

  testWidgets('导出区分取消、分享失败与成功，不误报已发送', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var raw = '';
    var throwShare = false;
    messenger.setMockMethodCallHandler(shareChannel, (_) async {
      if (throwShare) throw PlatformException(code: 'failed');
      return raw;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));
    await pumpPage(tester);

    await pumpTask(
      tester,
      find.text('设置文件已生成，已取消分享'),
      action: () => tester.tap(find.text('导出设置')),
    );
    expect(find.text('设置文件已生成，已取消分享'), findsWidgets);
    expect(find.text('设置已导出并分享'), findsNothing);
    final exported = File('${env.docsDir.path}/legado_config.json');
    await tester.runAsync(() async {
      expect(await exported.exists(), isTrue);
      expect(
        json.decode(await exported.readAsString()),
        containsPair('general', isA<Map>()),
      );
    });

    throwShare = true;
    await pumpTask(
      tester,
      find.text('设置文件已生成，但分享失败或系统未返回结果'),
      action: () => tester.tap(find.text('导出设置')),
    );
    expect(find.text('设置已导出并分享'), findsNothing);
    expect(find.text('导出失败，未生成设置文件'), findsNothing);
    await tester.runAsync(() async {
      expect(
        json.decode(await exported.readAsString()),
        containsPair('general', isA<Map>()),
      );
    });
    throwShare = false;

    raw = 'ok';
    await pumpTask(
      tester,
      find.text('设置已导出并分享'),
      action: () => tester.tap(find.text('导出设置')),
    );
    expect(find.text('设置已导出并分享'), findsWidgets);
  });

  testWidgets('导入区分未选择、无效文件、取消覆盖和成功', (tester) async {
    await pumpPage(tester);

    picker.result = null;
    await pumpTask(
      tester,
      find.text('未选择设置文件，当前设置未变更'),
      action: () => tester.tap(find.text('导入设置')),
    );
    expect(find.text('未选择设置文件，当前设置未变更'), findsWidgets);

    final invalid = File('${env.tempDir.path}/invalid.json');
    await tester.runAsync(() => invalid.writeAsString('{not-json'));
    picker.result = FilePickerResult([
      PlatformFile(name: 'invalid.json', size: 9, path: invalid.path),
    ]);
    await pumpTask(
      tester,
      find.text('设置文件无效或已损坏，当前设置未变更'),
      action: () => tester.tap(find.text('导入设置')),
    );
    expect(find.text('设置文件无效或已损坏，当前设置未变更'), findsWidgets);

    final importedConfig = provider.config.copyWith(
      general: provider.general.copyWith(
        showUnread: false,
        autoUpdateSubscription: true,
        subscriptionUpdateInterval: 30,
      ),
    );
    final valid = File('${env.tempDir.path}/valid.json');
    final validLength = (await tester.runAsync(() async {
      await valid.writeAsString(json.encode(importedConfig.toJson()));
      return valid.length();
    }))!;
    picker.result = FilePickerResult([
      PlatformFile(name: 'valid.json', size: validLength, path: valid.path),
    ]);
    expect(provider.general.showUnread, isTrue);
    await pumpTask(
      tester,
      find.text('确认导入设置'),
      action: () => tester.tap(find.text('导入设置')),
    );
    expect(find.text('确认导入设置'), findsOneWidget);
    await pumpTask(
      tester,
      find.text('已取消导入，当前设置未变更'),
      action: () => tester.tap(find.text('取消')),
    );
    expect(find.text('已取消导入，当前设置未变更'), findsWidgets);
    expect(provider.general.showUnread, isTrue);

    await pumpTask(
      tester,
      find.text('确认导入设置'),
      action: () => tester.tap(find.text('导入设置')),
    );
    await pumpTask(
      tester,
      find.text('设置导入成功'),
      action: () => tester.tap(find.text('导入')),
    );
    expect(find.text('设置导入成功'), findsWidgets);
    expect(provider.general.showUnread, isFalse);
    expect(autoUpdate.startCalls, greaterThan(0));
    expect(autoUpdate.lastInterval, 30);
    final prefs = await SharedPreferences.getInstance();
    final reloaded = await SettingsService(prefs).loadConfig();
    expect(reloaded.general.showUnread, isFalse);
    expect(reloaded.general.subscriptionUpdateInterval, 30);
  });

  testWidgets('部分设置导入保留确认前的修改且不重新读取文件', (tester) async {
    await pumpPage(tester);
    final partial = File('${env.tempDir.path}/partial.json');
    const document = '{"general":{"showUnread":false}}';
    await tester.runAsync(() => partial.writeAsString(document));
    picker.result = FilePickerResult([
      PlatformFile(
        name: 'partial.json',
        size: document.length,
        path: partial.path,
      ),
    ]);
    await pumpTask(
      tester,
      find.text('确认导入设置'),
      action: () => tester.tap(find.text('导入设置')),
    );

    await tester.runAsync(() async {
      expect(
        await provider.updateGeneral(
          (latest) => latest.copyWith(threadCount: 8),
        ),
        isTrue,
      );
      expect(
        await provider.updateReading(
          (latest) => latest.copyWith(textSelectAble: false),
        ),
        isTrue,
      );
      await partial.delete();
    });
    await pumpTask(
      tester,
      find.text('设置导入成功'),
      action: () => tester.tap(find.text('导入')),
    );
    expect(provider.general.showUnread, isFalse);
    expect(provider.general.threadCount, 8);
    expect(provider.reading.textSelectAble, isFalse);
    final prefs = await SharedPreferences.getInstance();
    final reloaded = await SettingsService(prefs).loadConfig();
    expect(reloaded.general.showUnread, isFalse);
    expect(reloaded.general.threadCount, 8);
    expect(reloaded.reading.textSelectAble, isFalse);
  });

  test('设置文件校验拒绝空/无关/越界并保留未包含字段', () async {
    final service = ConfigExportImportService();
    expect(service.validateConfig('{}'), isFalse);
    expect(service.validateConfig('[]'), isFalse);
    expect(service.validateConfig('{"books":[{"name":"book"}]}'), isFalse);
    expect(service.validateConfig('{"backup":{"books":[]}}'), isFalse);
    expect(
      service.validateConfig('{"general":{"threadCount":999}}'),
      isFalse,
    );
    expect(
      service.validateConfig('{"general":{"showUnread":"yes"}}'),
      isFalse,
    );
    expect(
      service.validateConfig('{"webService":{"webPort":70000}}'),
      isFalse,
    );
    expect(service.validateConfig('{"general":{}}'), isFalse);
    expect(
      service.validateConfig('{"general":{"showUnread":false}}'),
      isTrue,
    );

    expect(
      await provider.updateGeneral(
        (latest) => latest.copyWith(threadCount: 8, showUnread: true),
      ),
      isTrue,
    );
    final originalReading = provider.reading.toJson();
    final merged = service.mergeConfigFromString(
      '{"general":{"showUnread":false}}',
      provider.config,
    );
    expect(merged, isNotNull);
    expect(merged!.general.showUnread, isFalse);
    expect(merged.general.threadCount, 8);
    expect(merged.reading.toJson(), originalReading);
    expect(
      service.mergeConfigFromString(
        '{"general":{"threadCount":999}}',
        provider.config,
      ),
      isNull,
    );
  });
}
