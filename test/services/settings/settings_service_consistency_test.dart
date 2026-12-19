import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/settings/config_export_import_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../test_utils/test_environment.dart';

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore() : super.empty();

  final Set<String> failingKeys = {};

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failingKeys.contains(key)) return false;
    return super.setValue(valueType, key, value);
  }
}

class _NoFileExportService extends ConfigExportImportService {
  @override
  Future<File?> exportConfig(AppConfig config) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('分节写入失败不报成功，启动读取以完整配置为准', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _FailingStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);
    final provider = SettingsProvider(settingsService: service);
    addTearDown(provider.dispose);
    await provider.initialize();

    expect(
      await provider.updateGeneral(
        (latest) => latest.copyWith(showUnread: false, threadCount: 12),
      ),
      isTrue,
    );
    expect(
      await provider.updateWebService(
        (latest) => latest.copyWith(autoStart: false, webPort: 1200),
      ),
      isTrue,
    );

    // The compatibility section key fails while the general section succeeds.
    store.failingKeys.add('flutter.web_service_settings');
    expect(
      await provider.updateGeneral((latest) => latest.copyWith(threadCount: 8)),
      isFalse,
    );
    expect(provider.general.threadCount, 12);
    expect(provider.general.showUnread, isFalse);
    final reloaded = await service.loadConfig();
    expect(reloaded.general.threadCount, 12);
    expect(reloaded.general.showUnread, isFalse);
    expect(await service.loadGeneralSettings().then((s) => s.threadCount), 12);
    expect(
      await service.loadWebServiceSettings().then((s) => s.autoStart),
      isFalse,
    );

    // A stale compatibility key must not override canonical config at startup.
    store.failingKeys.clear();
    await prefs.setString(
      'web_service_settings',
      jsonEncode({
        'webPort': 14567,
        'remoteServerId': 0,
        'keepScreenOn': false,
        'autoStart': true,
      }),
    );
    final ws = await service.loadWebServiceSettings();
    expect(ws.autoStart, isFalse);
    expect(ws.webPort, 1200);
  });

  test('导出区分文件未生成与文件生成后分享失败', () async {
    final env = await TestEnvironment.setup(separateApplicationSupport: true);
    addTearDown(env.tearDown);

    expect(
      await _NoFileExportService().exportAndShareDetailed(
        AppConfig.defaults(),
      ),
      SettingsExportOutcome.failed,
    );

    final outcome = await ConfigExportImportService().exportAndShareDetailed(
      AppConfig.defaults(),
    );
    expect(outcome, SettingsExportOutcome.shareFailed);
    final file = File('${env.docsDir.path}/legado_config.json');
    expect(await file.exists(), isTrue);
    expect(json.decode(await file.readAsString()), containsPair('general', isA<Map>()));
  });
}
