import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/models/settings/general_settings.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/models/settings/reading_settings.dart';
import 'package:legado_ios/models/settings/interface_settings.dart';
import 'package:legado_ios/models/settings/backup_settings.dart';
import 'package:legado_ios/models/settings/web_service_settings.dart';
import 'package:legado_ios/models/settings/network_settings.dart';
import 'package:legado_ios/models/settings/cache_settings.dart';
import 'package:legado_ios/models/settings/performance_settings.dart';
import 'package:legado_ios/models/settings/privacy_settings.dart';
import 'package:legado_ios/utils/logger.dart';

/// Result of a settings persist attempt.
enum SettingsSaveResult {
  /// Every section and the canonical `app_config` document were written.
  saved,

  /// The write failed and all previously written keys were verifiably restored.
  failedUnchanged,

  /// The write failed and at least one previously written key could not be
  /// restored; the persisted state is uncertain and must not be reported as
  /// "unchanged".
  failedStateUncertain,
}

/// Main settings management service
/// Handles loading, saving, and persistence of all app settings
class SettingsService {
  static const String _configKey = 'app_config';
  static const String _generalKey = 'general_settings';
  static const String _sourceKey = 'source_settings';
  static const String _readingKey = 'reading_settings';
  static const String _interfaceKey = 'interface_settings';
  static const String _backupKey = 'backup_settings';
  static const String _webServiceKey = 'web_service_settings';
  static const String _networkKey = 'network_settings';
  static const String _cacheKey = 'cache_settings';
  static const String _performanceKey = 'performance_settings';
  static const String _privacyKey = 'privacy_settings';

  final SharedPreferences _prefs;

  SettingsService(this._prefs);

  /// Load complete app configuration
  Future<AppConfig> loadConfig() async {
    try {
      final configJson = _prefs.getString(_configKey);
      if (configJson != null) {
        final decoded = json.decode(configJson);
        if (decoded is Map<String, dynamic>) {
          return AppConfig.fromJson(decoded);
        }
      }
    } catch (e) {
      AppLogger.instance.debug('Error loading config: $e');
    }
    return AppConfig.defaults();
  }

  /// Save complete app configuration and report whether a failed write was
  /// rolled back to the prior persisted state.
  Future<bool> saveConfig(AppConfig config) async =>
      await saveConfigResult(config) == SettingsSaveResult.saved;

  /// Save complete app configuration.
  ///
  /// Section compatibility keys are written before the canonical `app_config`
  /// key. On the first failed write, previously written keys are restored to
  /// their prior values (new keys are removed), reloaded from storage and
  /// verified. If that verification fails the result is
  /// [SettingsSaveResult.failedStateUncertain] so callers never claim the
  /// settings are unchanged.
  Future<SettingsSaveResult> saveConfigResult(AppConfig config) =>
      _saveEntries(_entries(config));

  /// Persist preferences that live outside app_config with the same rollback
  /// and read-back checks as a regular settings change.
  Future<SettingsSaveResult> savePreferences(
    Map<String, Object?> entries, {
    Future<void> Function()? commit,
  }) => _saveEntries(entries, commit: commit);

  /// Keep the exact previous values (including absent compatibility keys)
  /// until the library transaction has committed.
  Future<void> saveTransferWith(
    AppConfig config,
    Map<String, Object> preferences,
    Future<void> Function() commit,
  ) async {
    final entries = _entries(config, portableOnly: true)..addAll(preferences);
    final result = await _saveEntries(entries, commit: commit);
    if (result != SettingsSaveResult.saved) {
      throw StateError(
        result == SettingsSaveResult.failedUnchanged
            ? '迁移设置保存失败'
            : '迁移设置保存失败，无法确认设置已还原',
      );
    }
  }

  Map<String, Object> _entries(AppConfig config, {bool portableOnly = false}) {
    final timestampedConfig = config.withTimestamp();
    return {
      _generalKey: json.encode(timestampedConfig.general.toJson()),
      _sourceKey: json.encode(timestampedConfig.source.toJson()),
      _readingKey: json.encode(timestampedConfig.reading.toJson()),
      _interfaceKey: json.encode(timestampedConfig.interface.toJson()),
      if (!portableOnly)
        _backupKey: json.encode(timestampedConfig.backup.toJson()),
      if (!portableOnly)
        _webServiceKey: json.encode(timestampedConfig.webService.toJson()),
      _networkKey: json.encode(timestampedConfig.network.toJson()),
      _cacheKey: json.encode(timestampedConfig.cache.toJson()),
      _performanceKey: json.encode(timestampedConfig.performance.toJson()),
      if (!portableOnly)
        _privacyKey: json.encode(timestampedConfig.privacy.toJson()),
      _configKey: json.encode(timestampedConfig.toJson()),
    };
  }

  Future<bool> _write(String key, Object? value) => switch (value) {
    null => _prefs.remove(key),
    bool flag => _prefs.setBool(key, flag),
    int number => _prefs.setInt(key, number),
    double number => _prefs.setDouble(key, number),
    String text => _prefs.setString(key, text),
    _ => throw StateError('Unsupported settings value: $key'),
  };

  Future<SettingsSaveResult> _saveEntries(
    Map<String, Object?> entries, {
    Future<void> Function()? commit,
  }) async {
    final previous = <String, Object?>{};
    final written = <String>[];
    try {
      for (final entry in entries.entries) {
        final key = entry.key;
        previous[key] = _prefs.get(key);
        if (!await _write(key, entry.value)) {
          return await _rollback(previous, written);
        }
        written.add(key);
      }
    } catch (e) {
      AppLogger.instance.debug('Error saving config: $e');
      return await _rollback(previous, written);
    }
    if (commit != null) {
      try {
        await commit();
      } catch (_) {
        if (await _rollback(previous, written) ==
            SettingsSaveResult.failedStateUncertain) {
          AppLogger.instance.warning('迁移失败，无法确认设置已还原');
        }
        rethrow;
      }
    }
    return SettingsSaveResult.saved;
  }

  Future<SettingsSaveResult> _rollback(
    Map<String, Object?> previous,
    List<String> written,
  ) async {
    var restoreOk = true;
    for (final key in written.reversed) {
      try {
        final restored = await _write(key, previous[key]);
        if (!restored) restoreOk = false;
      } catch (e) {
        AppLogger.instance.debug('Error restoring settings key $key: $e');
        restoreOk = false;
      }
    }
    final reloadOk = await _reloadBestEffort();
    if (!restoreOk || !reloadOk) {
      return SettingsSaveResult.failedStateUncertain;
    }
    for (final entry in previous.entries) {
      if (_prefs.get(entry.key) != entry.value) {
        return SettingsSaveResult.failedStateUncertain;
      }
    }
    return SettingsSaveResult.failedUnchanged;
  }

  Future<bool> _reloadBestEffort() async {
    try {
      await _prefs.reload();
      return true;
    } catch (e) {
      AppLogger.instance.debug('Error reloading settings after failed save: $e');
      return false;
    }
  }

  T? _canonicalSection<T>(T Function(AppConfig) select) {
    final configJson = _prefs.getString(_configKey);
    if (configJson == null) return null;
    try {
      final decoded = json.decode(configJson);
      if (decoded is! Map<String, dynamic>) return null;
      return select(AppConfig.fromJson(decoded));
    } catch (e) {
      AppLogger.instance.debug('Error loading canonical config section: $e');
      return null;
    }
  }

  Future<T> _loadSection<T>({
    required T? Function(AppConfig) canonical,
    required String key,
    required T Function(Map<String, dynamic>) fromJson,
    required T fallback,
  }) async {
    final canonicalValue = _canonicalSection(canonical);
    if (canonicalValue != null) return canonicalValue;
    try {
      final settingsJson = _prefs.getString(key);
      if (settingsJson != null) {
        final decoded = json.decode(settingsJson);
        if (decoded is Map<String, dynamic>) return fromJson(decoded);
      }
    } catch (e) {
      AppLogger.instance.debug('Error loading $key: $e');
    }
    return fallback;
  }

  /// Load general settings
  Future<GeneralSettings> loadGeneralSettings() => _loadSection(
    canonical: (config) => config.general,
    key: _generalKey,
    fromJson: GeneralSettings.fromJson,
    fallback: const GeneralSettings(),
  );

  /// Load source settings
  Future<SourceSettings> loadSourceSettings() => _loadSection(
    canonical: (config) => config.source,
    key: _sourceKey,
    fromJson: SourceSettings.fromJson,
    fallback: const SourceSettings(),
  );

  /// Load reading settings
  Future<ReadingSettings> loadReadingSettings() => _loadSection(
    canonical: (config) => config.reading,
    key: _readingKey,
    fromJson: ReadingSettings.fromJson,
    fallback: const ReadingSettings(),
  );

  /// Load interface settings
  Future<InterfaceSettings> loadInterfaceSettings() => _loadSection(
    canonical: (config) => config.interface,
    key: _interfaceKey,
    fromJson: InterfaceSettings.fromJson,
    fallback: const InterfaceSettings(),
  );

  /// Load backup settings
  Future<BackupSettings> loadBackupSettings() => _loadSection(
    canonical: (config) => config.backup,
    key: _backupKey,
    fromJson: BackupSettings.fromJson,
    fallback: const BackupSettings(),
  );

  /// Load web service settings. Canonical config wins over the legacy section
  /// key so startup and the settings UI always agree after imports.
  Future<WebServiceSettings> loadWebServiceSettings() => _loadSection(
    canonical: (config) => config.webService,
    key: _webServiceKey,
    fromJson: WebServiceSettings.fromJson,
    fallback: const WebServiceSettings(),
  );

  /// 非界面请求也从同一份偏好读取，避免依赖设置页面的初始化顺序。
  static Future<NetworkSettings> currentNetwork() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService(prefs).loadNetworkSettings();
  }

  /// Load network settings
  Future<NetworkSettings> loadNetworkSettings() => _loadSection(
    canonical: (config) => config.network,
    key: _networkKey,
    fromJson: NetworkSettings.fromJson,
    fallback: const NetworkSettings(),
  );

  /// Load cache settings
  Future<CacheSettings> loadCacheSettings() => _loadSection(
    canonical: (config) => config.cache,
    key: _cacheKey,
    fromJson: CacheSettings.fromJson,
    fallback: const CacheSettings(),
  );

  /// Load performance settings
  Future<PerformanceSettings> loadPerformanceSettings() => _loadSection(
    canonical: (config) => config.performance,
    key: _performanceKey,
    fromJson: PerformanceSettings.fromJson,
    fallback: const PerformanceSettings(),
  );

  /// Load privacy settings
  Future<PrivacySettings> loadPrivacySettings() => _loadSection(
    canonical: (config) => config.privacy,
    key: _privacyKey,
    fromJson: PrivacySettings.fromJson,
    fallback: const PrivacySettings(),
  );

  /// Clear all settings
  Future<bool> clearAll() async {
    try {
      final results = <bool>[
        await _prefs.remove(_configKey),
        await _prefs.remove(_generalKey),
        await _prefs.remove(_sourceKey),
        await _prefs.remove(_readingKey),
        await _prefs.remove(_interfaceKey),
        await _prefs.remove(_backupKey),
        await _prefs.remove(_webServiceKey),
        await _prefs.remove(_networkKey),
        await _prefs.remove(_cacheKey),
        await _prefs.remove(_performanceKey),
        await _prefs.remove(_privacyKey),
      ];
      if (results.contains(false)) {
        await _reloadBestEffort();
        return false;
      }
      return true;
    } catch (e) {
      AppLogger.instance.debug('Error clearing settings: $e');
      await _reloadBestEffort();
      return false;
    }
  }
}
