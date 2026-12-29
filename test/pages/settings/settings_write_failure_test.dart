import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/book/cache/cache_settings_page.dart';
import 'package:legado_ios/pages/settings/general_settings_page.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _ReadOnly extends InMemorySharedPreferencesStore {
  _ReadOnly() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

class _FailedRollback extends InMemorySharedPreferencesStore {
  _FailedRollback() : super.empty();

  final sourceWriteStarted = Completer<void>();
  final failSourceWrite = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.source_settings' && !sourceWriteStarted.isCompleted) {
      sourceWriteStarted.complete();
      await failSourceWrite.future;
      return false;
    }
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) async {
    if (key == 'flutter.general_settings') return false;
    return super.remove(key);
  }
}

const _uncertainWarning = '设置保存失败，部分设置可能已变更，请重启应用后检查';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesStorePlatform.instance = _ReadOnly();
  });

  testWidgets('书架和通用设置未写入时保留原选项并提示', (tester) async {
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
    await tester.tap(find.text('书架布局'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表').last);
    await tester.pumpAndSettle();
    expect(shelf.viewMode, 'grid');
    expect(prefs.getString('bookshelf_view_mode'), isNull);
    expect(find.textContaining('书架布局保存失败'), findsOneWidget);
    final previous = settings.general.showUnread;
    await tester.tap(find.text('显示未读标记'));
    await tester.pumpAndSettle();
    expect(settings.general.showUnread, previous);
    expect(find.text('设置保存失败，请重试'), findsOneWidget);
  });

  testWidgets('未读标记已部分写入时提示重启检查而不是重试', (tester) async {
    final store = _FailedRollback()..failSourceWrite.complete();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);
    final settings = SettingsProvider(settingsService: service);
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

    final previous = settings.general.showUnread;
    await tester.tap(find.text('显示未读标记'));
    await tester.pumpAndSettle();

    expect(prefs.getString('app_config'), isNull);
    SharedPreferences.resetStatic();
    final coldPrefs = await SharedPreferences.getInstance();
    final persisted = await SettingsService(coldPrefs).loadGeneralSettings();
    expect(persisted.showUnread, !previous);
    expect(find.text(_uncertainWarning), findsOneWidget);
    expect(find.text('设置保存失败，请重试'), findsNothing);
  });

  testWidgets('重叠修改成功后，延迟显示的失败提示仍反映原写入', (tester) async {
    final store = _FailedRollback();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsProvider(settingsService: SettingsService(prefs));
    addTearDown(settings.dispose);
    final first = settings.updateGeneralResult(
      (latest) => latest.copyWith(showUnread: !latest.showUnread),
    );
    await store.sourceWriteStarted.future;
    final second = settings.updateGeneral(
      (latest) => latest.copyWith(threadCount: 8),
    );
    store.failSourceWrite.complete();
    expect(await second, isTrue);

    // Consume the earlier operation from the widget only after the second
    // write succeeded, when a lookup of the latest status would be wrong.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => saveSettingResult(context, first),
              child: const Text('显示保存结果'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('显示保存结果'));
    await tester.pumpAndSettle();

    expect(settings.general.threadCount, 8);
    expect(find.text(_uncertainWarning), findsOneWidget);
    expect(find.text('设置保存失败，请重试'), findsNothing);
  });

  testWidgets('无法保存自动清理时提示失败，开关和下次启动的偏好保持关闭', (tester) async {
    final provider = CacheProvider(databaseService: DatabaseService.instance);
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: CacheSettingsPage()),
      ),
    );
    await tester.ensureVisible(find.text('自动清理旧缓存'));
    await tester.tap(find.text('自动清理旧缓存'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(provider.autoCleanEnabled, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('cache.auto_clean_enabled'), isNull);
    expect(find.widgetWithText(SnackBar, '缓存设置保存失败，请重试'), findsOneWidget);
    RuleJsExecutor.instance.dispose();
  });

  test('缓存设置未写入时不改变限额，也不遗留内存中的假值', () async {
    final provider = CacheProvider(databaseService: DatabaseService.instance);
    addTearDown(provider.dispose);
    final prefs = await SharedPreferences.getInstance();
    await provider.setMaxConcurrent(9);
    expect(provider.maxConcurrent, 3);
    expect(prefs.getInt('cache.max_concurrent'), isNull);
    await provider.setAutoClearDays(14);
    await provider.setCacheSizeLimit(1000);
    expect(provider.autoClearDays, 30);
    expect(provider.cacheSizeLimit, 500);
    expect(prefs.getInt('cache.auto_clear_days'), isNull);
    expect(prefs.getInt('cache.size_limit_mb'), isNull);
    expect(provider.error, contains('保存'));
    SharedPreferences.setMockInitialValues({});
    expect(await provider.setCacheSizeLimit(800), isTrue);
    expect(provider.cacheSizeLimit, 800);
    expect(provider.error, isNull);
  });
  test('朗读偏好保存失败不会改变试听效果和下次阅读', () async {
    final voice = TTSService();
    final settings = TTSConfigProvider(ttsService: voice);
    addTearDown(settings.dispose);
    await settings.loadPlaybackSettings();
    await settings.setSpeechRate(.55);
    await settings.setPitch(.8);
    await settings.setVolume(.2);
    await settings.setWakeLock(true);
    await settings.setAutoPlayNext(false);
    expect(settings.speechRate, 1);
    expect(settings.pitch, 1);
    expect(settings.volume, 1);
    expect(voice.speechRate, 1);
    expect(settings.wakeLock, false);
    expect(settings.autoPlayNext, true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((key) => key.startsWith('tts_')), isEmpty);
  });
}
