import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/read_config.dart';

/// Service for loading and saving ReadConfig
class ReadConfigManager {
  static const String _configKey = 'read_config';

  final SharedPreferences _prefs; // Injected
  ReadConfig? _cachedConfig;

  ReadConfigManager({required SharedPreferences sharedPreferences})
    : _prefs = sharedPreferences;

  /// Load read config from storage
  Future<ReadConfig> loadReadConfig() async {
    if (_cachedConfig != null) {
      return _cachedConfig!;
    }

    try {
      final jsonString = _prefs.getString(_configKey);
      if (jsonString != null) {
        final json = jsonDecode(jsonString) as Map<String, dynamic>;
        _cachedConfig = ReadConfig.fromJson(json);
        return _cachedConfig!;
      }
    } catch (e) {
      AppLogger.instance.debug('[ReadConfigManager] Error loading config: $e');
    }

    // Return default config - defaultConfig is a getter, not a method
    _cachedConfig = ReadConfig.defaultConfig;
    return _cachedConfig!;
  }

  /// Save read config to storage
  Future<bool> saveReadConfig(ReadConfig config) async {
    try {
      final jsonString = jsonEncode(config.toJson());
      if (!await _prefs.setString(_configKey, jsonString)) return false;
      _cachedConfig = config;
      AppLogger.instance.debug('[ReadConfigManager] Config saved successfully');
      return true;
    } catch (e) {
      AppLogger.instance.debug('[ReadConfigManager] Error saving config: $e');
      return false;
    }
  }

  /// Update a specific field in the config
  Future<bool> updateField(ReadConfig Function(ReadConfig) updater) async {
    final currentConfig = await loadReadConfig();
    final newConfig = updater(currentConfig);
    return await saveReadConfig(newConfig);
  }

  /// Clear cached config
  void clearCache() {
    _cachedConfig = null;
  }

  /// Reset to default config
  Future<bool> resetToDefault() async {
    return await saveReadConfig(ReadConfig.defaultConfig);
  }
}
