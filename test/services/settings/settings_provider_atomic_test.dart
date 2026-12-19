import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/models/settings/general_settings.dart';
import 'package:legado_ios/models/settings/network_settings.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/settings/config_export_import_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _ControlledStore extends InMemorySharedPreferencesStore {
  _ControlledStore() : super.empty();

  final Set<String> failingSetKeys = {};
  final Set<String> failingSetOnce = {};
  final Set<String> failingRemoveKeys = {};
  bool failReload = false;

  @override
  Future<Map<String, Object>> getAll() async {
    if (failReload) throw StateError('Cannot reload preferences');
    return super.getAll();
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failingSetKeys.contains(key) || failingSetOnce.remove(key)) {
      return false;
    }
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) async {
    if (failingRemoveKeys.contains(key)) return false;
    return super.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('未等待的跨段与同段快速修改串行合并，不丢字段', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _ControlledStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final provider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );
    addTearDown(provider.dispose);
    await provider.initialize();

    final futures = await Future.wait<bool>([
      provider.updateGeneral((latest) => latest.copyWith(showUnread: false)),
      provider.updateSource((latest) => latest.copyWith(precisionSearch: true)),
      provider.updateGeneral((latest) => latest.copyWith(threadCount: 8)),
    ]);
    expect(futures, everyElement(isTrue));
    expect(provider.general.showUnread, isFalse);
    expect(provider.general.threadCount, 8);
    expect(provider.source.precisionSearch, isTrue);

    final reloaded = await SettingsService(prefs).loadConfig();
    expect(reloaded.general.showUnread, isFalse);
    expect(reloaded.general.threadCount, 8);
    expect(reloaded.source.precisionSearch, isTrue);
  });

  test('快速恢复同一字段原值及连续切换精确搜索以最终意图为准', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final provider = SettingsProvider(settingsService: SettingsService(prefs));
    addTearDown(provider.dispose);
    await provider.initialize();

    final originalThreadCount = provider.general.threadCount;
    final originalPrecisionSearch = provider.source.precisionSearch;
    final results = await Future.wait<bool>([
      provider.updateGeneral((latest) => latest.copyWith(threadCount: 8)),
      provider.updateGeneral((latest) => latest.copyWith(showUnread: false)),
      provider.updateGeneral(
        (latest) => latest.copyWith(threadCount: originalThreadCount),
      ),
      provider.togglePrecisionSearch(),
      provider.togglePrecisionSearch(),
    ]);
    expect(results, everyElement(isTrue));
    expect(provider.general.threadCount, originalThreadCount);
    expect(provider.general.showUnread, isFalse);
    expect(provider.source.precisionSearch, originalPrecisionSearch);

    final reloaded = await SettingsService(prefs).loadConfig();
    expect(reloaded.general.threadCount, originalThreadCount);
    expect(reloaded.general.showUnread, isFalse);
    expect(reloaded.source.precisionSearch, originalPrecisionSearch);
  });

  test('失败写入不撤销先前成功修改，后续修改仍应用到最新配置', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _ControlledStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final provider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );
    addTearDown(provider.dispose);
    await provider.initialize();

    expect(
      await provider.updateGeneral(
        (latest) => latest.copyWith(showUnread: false),
      ),
      isTrue,
    );
    store.failingSetOnce.add('flutter.web_service_settings');
    final failed = provider.updateGeneral(
      (latest) => latest.copyWith(threadCount: 8),
    );
    final succeeded = provider.updateNetwork(
      (latest) => latest.copyWith(userAgent: 'Atomic/1.0'),
    );
    expect(await failed, isFalse);
    expect(await succeeded, isTrue);
    expect(provider.general.showUnread, isFalse);
    expect(provider.general.threadCount, 16);
    expect(provider.network.userAgent, 'Atomic/1.0');

    final reloaded = await SettingsService(prefs).loadConfig();
    expect(reloaded.general.showUnread, isFalse);
    expect(reloaded.general.threadCount, 16);
    expect(reloaded.network.userAgent, 'Atomic/1.0');
  });

  test('回滚失败标记状态未确认，不声称当前设置未变更', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _ControlledStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final provider = SettingsProvider(
      settingsService: SettingsService(prefs),
    );
    addTearDown(provider.dispose);
    await provider.initialize();

    // general_settings is written first, then source_settings fails, and the
    // rollback cannot remove the already-written general key.
    store.failingSetKeys.add('flutter.source_settings');
    store.failingRemoveKeys.add('flutter.general_settings');
    expect(
      await provider.updateGeneral(
        (latest) => latest.copyWith(showUnread: false),
      ),
      isFalse,
    );
    expect(provider.lastSaveResult, SettingsSaveResult.failedStateUncertain);
    expect(provider.lastSaveMayHaveChanged, isTrue);
    expect(provider.error, contains('部分设置可能已变更'));

    SharedPreferences.resetStatic();
    final coldPrefs = await SharedPreferences.getInstance();
    final coldGeneral = await SettingsService(
      coldPrefs,
    ).loadGeneralSettings();
    expect(coldGeneral.showUnread, isFalse);
  });

  test('回滚后缓存相同但重新读取失败时仍标记状态未确认', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _ControlledStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);
    expect(await service.saveConfig(AppConfig.defaults()), isTrue);
    final provider = SettingsProvider(settingsService: service);
    addTearDown(provider.dispose);
    await provider.initialize();
    final oldGeneral = prefs.getString('general_settings');
    final oldSource = prefs.getString('source_settings');
    expect(oldGeneral, isNotNull);
    expect(oldSource, isNotNull);

    // The failed source write uses the same value as before; the successful
    // general write is restored. The optimistic cache is therefore identical
    // even though persisted values could not be reloaded for verification.
    store.failingSetOnce.add('flutter.source_settings');
    store.failReload = true;
    expect(
      await provider.updateGeneral(
        (latest) => latest.copyWith(showUnread: false),
      ),
      isFalse,
    );
    expect(prefs.getString('general_settings'), oldGeneral);
    expect(prefs.getString('source_settings'), oldSource);
    expect(provider.lastSaveResult, SettingsSaveResult.failedStateUncertain);
    expect(provider.lastSaveMayHaveChanged, isTrue);
    expect(provider.error, contains('部分设置可能已变更'));
  });

  test('无 canonical 写入中途失败回滚兼容键，冷启动不读半写入', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _ControlledStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);

    // Simulate a legacy install with section keys and no canonical app_config.
    final oldGeneral = const GeneralSettings(threadCount: 6);
    await prefs.setString('general_settings', jsonEncode(oldGeneral.toJson()));
    store.failingSetKeys.add('flutter.web_service_settings');

    final config = AppConfig.defaults().copyWith(
      general: const GeneralSettings(showUnread: false, threadCount: 12),
      network: const NetworkSettings(userAgent: ''),
    );
    expect(
      await service.saveConfigResult(config),
      SettingsSaveResult.failedUnchanged,
    );
    expect(prefs.getString('app_config'), isNull);
    expect(prefs.getString('source_settings'), isNull);
    expect(
      (await service.loadGeneralSettings()).threadCount,
      6,
      reason: 'old general section must be restored, not left at 12',
    );

    SharedPreferences.resetStatic();
    final coldPrefs = await SharedPreferences.getInstance();
    final coldService = SettingsService(coldPrefs);
    expect((await coldService.loadGeneralSettings()).threadCount, 6);
    expect((await coldService.loadConfig()).general.threadCount, 16);
  });

  test('最后写入 canonical 失败回滚所有分节键，冷启动保持旧值', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _ControlledStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);
    store.failingSetKeys.add('flutter.app_config');

    expect(
      await service.saveConfigResult(
        AppConfig.defaults().copyWith(
          general: const GeneralSettings(showUnread: false, threadCount: 12),
        ),
      ),
      SettingsSaveResult.failedUnchanged,
    );
    expect(prefs.getString('app_config'), isNull);
    expect(prefs.getString('general_settings'), isNull);
    expect(prefs.getString('network_settings'), isNull);

    SharedPreferences.resetStatic();
    final coldPrefs = await SharedPreferences.getInstance();
    final coldService = SettingsService(coldPrefs);
    expect((await coldService.loadGeneralSettings()).threadCount, 16);
    expect((await coldService.loadWebServiceSettings()).webPort, 1122);
  });

  test('完整导出配置可往返导入，空 User-Agent 合法', () {
    final config = AppConfig.defaults().copyWith(
      general: const GeneralSettings(
        showUnread: false,
        threadCount: 8,
        subscriptionUpdateInterval: 45,
      ),
      network: const NetworkSettings(userAgent: '', forceWebView: true),
    );
    final exported = json.encode(config.toJson());
    final service = ConfigExportImportService();
    expect(service.validateConfig(exported), isTrue);
    final merged = service.mergeConfigFromString(exported, AppConfig.defaults());
    expect(merged, isNotNull);
    expect(merged!.network.userAgent, '');
    expect(merged.network.forceWebView, isTrue);
    expect(merged.general.showUnread, isFalse);
    expect(merged.general.threadCount, 8);
    expect(merged.general.subscriptionUpdateInterval, 45);
    expect(
      json.decode(json.encode(merged.toJson())),
      json.decode(exported),
    );
  });
}
