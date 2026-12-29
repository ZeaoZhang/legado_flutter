import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/backup/transfer_preferences.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore() : super.empty();

  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (key == 'flutter.follow_system_brightness') return false;
    return super.setValue(type, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('整机迁移保留应用、阅读、主题设置，仅使用本机路径和设备配置', () async {
    final source = await SharedPreferences.getInstance();
    final defaults = AppConfig.defaults();
    final app = defaults.copyWith(
      general: defaults.general.copyWith(threadCount: 8),
      reading: defaults.reading.copyWith(volumeKeyPage: false),
      backup: defaults.backup.copyWith(
        backupPath: '/source/backup',
        webDavDeviceName: 'source-device',
      ),
      webService: defaults.webService.copyWith(remoteServerId: 37),
    );
    expect(await SettingsService(source).saveConfig(app), isTrue);
    final reader = ReadConfig.defaultConfig.copyWith(
      textSize: 28,
      bgColorHex: '#FFCCDDFF',
      textFont: 'Songti SC',
      backgroundImage: '/source/wallpaper',
      ttsEngine: 'source-voice',
    );
    await ReadConfigManager(sharedPreferences: source).saveReadConfig(reader);
    await source.setString('token', 'source-token');
    final theme = ThemePresets.defaultDark.copyWith(
      id: 'custom_dark',
      name: '自定义深色',
      isPreset: false,
      colors: ThemePresets.defaultDark.colors.copyWith(
        background: const Color(0xFF202020),
      ),
      effects: ThemePresets.defaultDark.effects.copyWith(
        backgroundImage: '/source/theme',
      ),
    );
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.addCustomTheme(theme);
    await provider.applyTheme(theme);
    await provider.setFollowSystemBrightness(true);
    final raw = await TransferPreferences.capture();
    expect(raw, isNot(contains('source-')));
    expect(raw, isNot(contains('/source/')));
    expect(raw, isNot(contains('remoteServerId')));

    SharedPreferences.setMockInitialValues({
      'token': 'local-token',
      'backup_settings': jsonEncode(
        defaults.backup.copyWith(backupPath: '/local/backup').toJson(),
      ),
      'read_config': jsonEncode(
        ReadConfig(backgroundImage: '/local/wallpaper', ttsEngine: 'local-voice'),
      ),
    });
    final restored = TransferPreferences.parse(raw);
    final target = await SharedPreferences.getInstance();
    var commits = 0;
    await restored.restoreWith(() async {
      commits++;
      expect((await SettingsService(target).loadConfig()).general.threadCount, 8);
      expect(target.getBool('follow_system_brightness'), isTrue);
    });
    expect(commits, 1);
    SharedPreferences.resetStatic();
    final cold = await SharedPreferences.getInstance();
    expect(cold.getString('token'), 'local-token');
    final settings = await SettingsService(cold).loadConfig();
    expect(settings.reading.volumeKeyPage, isFalse);
    expect(settings.backup.backupPath, '/local/backup');
    expect(settings.webService.remoteServerId, defaults.webService.remoteServerId);
    final loaded = ReadConfigManager(sharedPreferences: cold).loadReadConfig();
    expect(loaded.textSize, 28);
    expect(loaded.textFont, 'Songti SC');
    expect(loaded.bgColorHex, '#FFCCDDFF');
    expect(loaded.backgroundImage, '/local/wallpaper');
    expect(loaded.ttsEngine, 'local-voice');
    final reloaded = ThemeProvider();
    addTearDown(reloaded.dispose);
    await reloaded.reloadSettings();
    expect(reloaded.currentTheme!.id, 'custom_dark');
    expect(reloaded.currentTheme!.colors.background, const Color(0xFF202020));
    expect(reloaded.currentTheme!.effects.backgroundImage, isNull);
    expect(reloaded.customThemes.single.name, '自定义深色');
    expect(reloaded.followSystemBrightness, isTrue);
  });

  test('迁移更新正文设置，冷启动后仍保留本机日夜纸色和各自壁纸', () async {
    final source = ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    );
    await source.saveReadConfig(
      ReadConfig(textSize: 26),
      papers: (day: ReadConfig(backgroundImage: '/source/day'), night: null),
    );
    final raw = await TransferPreferences.capture();
    expect(raw, isNot(contains('/source/')));
    SharedPreferences.setMockInitialValues({});
    final target = ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    );
    final day = ReadConfig(
      bgColorHex: '#FFF1DC',
      textColorHex: '#2C241B',
      backgroundImage: '/local/day',
      backgroundImageBlur: 3,
    );
    final night = ReadConfig(
      theme: 'dark',
      bgColorHex: '#131313',
      textColorHex: '#DEDFE0',
      backgroundImage: '/local/night',
      backgroundImageOpacity: .7,
    );
    await target.saveReadConfig(day, papers: (day: day, night: night));
    await TransferPreferences.parse(raw).restoreWith(() async {});
    SharedPreferences.resetStatic();
    final cold = ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    );
    expect(cold.loadReadConfig().toJson(), day.copyWith(textSize: 26).toJson());
    expect(cold.papers.day!.toJson(), day.toJson());
    expect(cold.papers.night!.toJson(), night.toJson());
  });

  test('拒绝未知字段、缺失字段、非法范围、类型错误和路径注入', () async {
    final raw = await TransferPreferences.capture();
    Map<String, dynamic> document() => jsonDecode(raw) as Map<String, dynamic>;
    for (final invalid in [
      document()..['login'] = 'x',
      document()..['app']['backup'] = {},
      document()..['app']['general']['threadCount'] = -1,
      document()..['reader'].remove('text_color'),
      document()..['reader']['text_size'] = 20.5,
      document()..['reader']['page_anim'] = 88,
      document()..['reader']['background_image'] = '/unauthorized',
      document()..['theme']['current']['effects']['backgroundImage'] = '/path',
      document()..['theme']['current']['colors']['primary'] = 'red',
      document()..['theme']['followSystem'] = 1,
    ]) {
      expect(
        () => TransferPreferences.parse(jsonEncode(invalid)),
        throwsFormatException,
      );
    }
  });

  test('数据库提交失败后精确还原已有值和缺失键，并重抛原异常', () async {
    final transfer = TransferPreferences.parse(await TransferPreferences.capture());
    const original = <String, Object>{
      'general_settings': '{"threadCount": 3}',
      'read_config': '{"text_size": 32}',
      'follow_system_brightness': true,
    };
    SharedPreferences.setMockInitialValues(original);
    final prefs = await SharedPreferences.getInstance();
    final failure = StateError('数据库提交失败');
    await expectLater(
      transfer.restoreWith(() async {
        expect(prefs.getString('app_config'), isNotNull);
        expect(prefs.getBool('follow_system_brightness'), isFalse);
        throw failure;
      }),
      throwsA(same(failure)),
    );
    SharedPreferences.resetStatic();
    final cold = await SharedPreferences.getInstance();
    expect({for (final key in cold.getKeys()) key: cold.get(key)}, original);
  });

  test('最后一项偏好保存失败不提交，已保存的设置全部回滚', () async {
    final transfer = TransferPreferences.parse(await TransferPreferences.capture());
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = _FailingStore();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('read_config', '{"text_size": 32}');
    var committed = false;
    await expectLater(
      transfer.restoreWith(() async => committed = true),
      throwsStateError,
    );
    expect(committed, isFalse);
    expect(prefs.getKeys(), {'read_config'});
    expect(prefs.getString('read_config'), '{"text_size": 32}');
  });
}
