import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/services/settings/settings_service.dart';

typedef ReaderPapers = ({ReadConfig? day, ReadConfig? night});

/// Service for loading and saving ReadConfig
class ReadConfigManager {
  static const String configKey = 'read_config';

  final SharedPreferences _prefs; // Injected
  ReadConfig? _cachedConfig;
  ReaderPapers _papers = (day: null, night: null);
  ReaderPapers get papers => _papers;

  // 只记住纸张外观，切换时继续使用当前字号、间距和翻页方式。
  Map<String, dynamic> _encodePaper(ReadConfig paper) => {
    'theme': paper.theme,
    'bg_color': paper.bgColorHex,
    'text_color': paper.textColorHex,
    'background_image': paper.backgroundImage,
    'background_image_blur': paper.backgroundImageBlur,
    'background_image_opacity': paper.backgroundImageOpacity,
  };

  ReadConfig? _decodePaper(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    try {
      return ReadConfig.fromJson(value);
    } on TypeError {
      // 局部数据损坏时，正文配置和另一套配色仍可用。
      return null;
    }
  }

  ReadConfigManager({required SharedPreferences sharedPreferences})
    : _prefs = sharedPreferences;

  /// SharedPreferences is already in memory. The first frame needs the saved
  /// paper before the reader starts loading chapters.
  ReadConfig loadReadConfig() {
    if (_cachedConfig != null) {
      return _cachedConfig!;
    }

    try {
      final jsonString = _prefs.getString(configKey);
      if (jsonString != null) {
        final json = jsonDecode(jsonString) as Map<String, dynamic>;
        _cachedConfig = ReadConfig.fromJson(json);
        _papers = (
          day: _decodePaper(json['day_paper']),
          night: _decodePaper(json['night_paper']),
        );
        return _cachedConfig!;
      }
    } catch (e) {
      AppLogger.instance.debug('[ReadConfigManager] Error loading config: $e');
    }

    // Return default config - defaultConfig is a getter, not a method
    _cachedConfig = ReadConfig.defaultConfig;
    return _cachedConfig!;
  }

  String _encode(
    ReadConfig config,
    ReaderPapers remembered, {
    Map<String, dynamic>? overrides,
  }) {
    final fields = config.toJson();
    if (overrides != null) {
      fields.addAll(overrides);
      // The first day/night toggle saves the displayed paper back into its
      // slot. Import typography without replacing either local appearance.
      if (remembered.day != null || remembered.night != null) {
        fields.addAll(_encodePaper(config));
      }
    }
    if (remembered.day case final paper?) {
      fields['day_paper'] = _encodePaper(paper);
    }
    if (remembered.night case final paper?) {
      fields['night_paper'] = _encodePaper(paper);
    }
    return jsonEncode(fields);
  }

  /// Stage a validated import for the same transaction as the library.
  /// The portable settings format does not own either device-local paper.
  Future<String> mergeSettings(Map<String, dynamic> settings) async {
    final current = loadReadConfig();
    return _encode(current, _papers, overrides: settings);
  }

  /// Build the reader part of a theme write without touching independent
  /// papers. Applying a new image targets the currently displayed paper.
  Future<String?> wallpaperChange({
    required String? previous,
    required String? image,
    required double blur,
    required double opacity,
  }) async {
    final current = loadReadConfig();
    bool linked(ReadConfig paper) =>
        paper.backgroundImage != null &&
        (paper.backgroundImage == previous || paper.backgroundImage == image);
    ReadConfig update(ReadConfig paper) => paper.copyWith(
      backgroundImage: image,
      backgroundImageBlur: image == null ? 0 : blur,
      backgroundImageOpacity: image == null ? 1 : opacity,
    );
    ReadConfig? matching(ReadConfig? paper) =>
        paper != null && linked(paper) ? update(paper) : paper;
    final next = image != null ? update(current) : matching(current)!;
    final remembered = (
      day: matching(_papers.day),
      night: matching(_papers.night),
    );
    if (identical(current, next) && _papers == remembered) return null;
    return _encode(next, remembered);
  }

  /// Save read config to storage
  Future<bool> saveReadConfig(ReadConfig config, {ReaderPapers? papers}) async {
    try {
      final remembered = papers ?? _papers;
      final saved = await SettingsService(
        _prefs,
      ).savePreferences({configKey: _encode(config, remembered)});
      if (saved != SettingsSaveResult.saved) return false;
      _cachedConfig = config;
      _papers = remembered;
      AppLogger.instance.debug('[ReadConfigManager] Config saved successfully');
      return true;
    } catch (e) {
      AppLogger.instance.debug('[ReadConfigManager] Error saving config: $e');
      return false;
    }
  }

  /// Update a specific field in the config
  Future<bool> updateField(ReadConfig Function(ReadConfig) updater) async {
    final currentConfig = loadReadConfig();
    final newConfig = updater(currentConfig);
    return await saveReadConfig(newConfig);
  }

  /// Clear cached config
  void clearCache() {
    _cachedConfig = null;
    _papers = (day: null, night: null);
  }

  /// Reset to default config
  Future<bool> resetToDefault() async {
    return saveReadConfig(
      ReadConfig.defaultConfig,
      papers: (day: null, night: null),
    );
  }
}
