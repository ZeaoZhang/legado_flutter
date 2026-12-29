import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/theme/stored_themes.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _RejectReading extends InMemorySharedPreferencesStore {
  _RejectReading() : super.empty();
  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      key.endsWith('read_config')
      ? false
      : super.setValue(valueType, key, value);
}

void main() {
  final plain = ThemePresets.defaultLight;
  final illustrated = plain.copyWith(
    effects: plain.effects.copyWith(
      backgroundImage: '/app/backgrounds/a.jpg',
      backgroundBlur: 6,
      backgroundOpacity: .75,
    ),
  );
  late ThemeProvider provider;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    provider = ThemeProvider();
    addTearDown(provider.dispose);
  });

  test('应用、调整和重置主题同步阅读壁纸，保留独立的夜间纸张和当前字号', () async {
    final prefs = await SharedPreferences.getInstance();
    ReadConfigManager reader() => ReadConfigManager(sharedPreferences: prefs);
    final day = ReadConfig.defaultConfig.copyWith(textSize: 26);
    final night = ReadConfig.darkConfig.copyWith(
      backgroundImage: '/separate-night.jpg',
    );
    await reader().saveReadConfig(day, papers: (day: day, night: night));
    await provider.applyTheme(illustrated);
    final active = reader().loadReadConfig();
    expect(active.backgroundImage, illustrated.effects.backgroundImage);
    expect(active.backgroundImageBlur, 6);
    expect(active.backgroundImageOpacity, .75);
    expect(active.textSize, 26);

    await reader().saveReadConfig(active, papers: (day: active, night: night));
    await Future.wait([
      provider.applyTheme(
        illustrated.copyWith(
          effects: illustrated.effects.copyWith(backgroundBlur: 7),
        ),
      ),
      provider.applyTheme(
        illustrated.copyWith(
          effects: illustrated.effects.copyWith(backgroundBlur: 10),
        ),
      ),
    ]);
    final updated = reader();
    expect(updated.loadReadConfig().backgroundImageBlur, 10);
    expect(updated.papers.day?.backgroundImageBlur, 10);
    expect(updated.papers.night?.backgroundImage, '/separate-night.jpg');
    await provider.resetToDefault();
    final restored = reader();
    final fresh = restored.loadReadConfig();
    expect(fresh.backgroundImage, isNull);
    expect(fresh.textSize, 26);
    expect(restored.papers.day?.backgroundImage, isNull);
    expect(restored.papers.night?.backgroundImage, '/separate-night.jpg');
  });

  test('阅读偏好未写入时，主题和壁纸都保留原值', () async {
    SharedPreferencesStorePlatform.instance = _RejectReading();
    final prefs = await SharedPreferences.getInstance();
    await provider.applyTheme(plain);
    await provider.applyTheme(illustrated);
    expect(provider.currentTheme!.effects.backgroundImage, isNull);
    expect(StoredThemes.load(prefs).current!.effects.backgroundImage, isNull);
    expect(prefs.getString('read_config'), isNull);
  });
}
