import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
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
import 'package:legado_ios/services/error_logger_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/settings/config_export_import_service.dart';
import 'package:legado_ios/services/settings/config_reset_service.dart';

/// Centralized settings state management provider
class SettingsProvider extends ChangeNotifier {
  final SettingsService _settingsService;
  final ConfigExportImportService _exportImportService;
  final ConfigResetService _resetService;

  AppConfig _config = AppConfig.defaults();
  bool _isLoading = false;
  String? _error;
  Future<void> _commitQueue = Future<void>.value();
  SettingsSaveResult _lastSaveResult = SettingsSaveResult.saved;

  SettingsSaveResult get lastSaveResult => _lastSaveResult;

  /// True when a failed write could not be verified as rolled back, so the
  /// persisted settings may differ from the last committed state.
  bool get lastSaveMayHaveChanged =>
      _lastSaveResult == SettingsSaveResult.failedStateUncertain;

  SettingsProvider({
    required SettingsService settingsService,
    ConfigExportImportService? exportImportService,
    ConfigResetService? resetService,
  }) : _settingsService = settingsService,
       _exportImportService =
           exportImportService ?? ConfigExportImportService(),
       _resetService = resetService ?? ConfigResetService();

  // Getters
  AppConfig get config => _config;
  GeneralSettings get general => _config.general;
  SourceSettings get source => _config.source;
  ReadingSettings get reading => _config.reading;
  InterfaceSettings get interface => _config.interface;
  BackupSettings get backup => _config.backup;
  WebServiceSettings get webService => _config.webService;
  NetworkSettings get network => _config.network;
  CacheSettings get cache => _config.cache;
  PerformanceSettings get performance => _config.performance;
  PrivacySettings get privacy => _config.privacy;

  bool get isLoading => _isLoading;
  String? get error => _error;

  /// Initialize and load settings
  Future<void> initialize() async {
    _setLoading(true);
    _clearError();

    try {
      _config = await _settingsService.loadConfig();
      // 同步日志记录开关到运行时日志服务
      await ErrorLoggerService().setLoggingEnabled(
        _config.privacy.recordLog,
        context: '设置初始化',
      );

      notifyListeners();
    } catch (e) {
      _setError('Failed to load settings: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// Serialize commits so each change is applied to the latest committed
  /// configuration and a failed write never reverts another successful one.
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _commitQueue = _commitQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, stackTrace) {
        completer.completeError(e, stackTrace);
      }
    });
    return completer.future;
  }

  Future<SettingsSaveResult> _commitNow(
    AppConfig next, {
    Future<void> Function(AppConfig config)? onPublished,
  }) async {
    final SettingsSaveResult result;
    try {
      result = await _settingsService.saveConfigResult(next);
    } catch (e) {
      _lastSaveResult = SettingsSaveResult.failedStateUncertain;
      _setError('保存设置失败，设置状态未确认，请重启应用后检查');
      return SettingsSaveResult.failedStateUncertain;
    }
    _lastSaveResult = result;
    if (result != SettingsSaveResult.saved) {
      if (result == SettingsSaveResult.failedStateUncertain) {
        _config = await _settingsService.loadConfig();
        _setError('保存设置失败，部分设置可能已变更，请重启应用后检查');
      } else {
        _setError('保存设置失败，当前设置未变更');
      }
      return result;
    }
    _config = next;
    _clearError();
    notifyListeners();
    if (onPublished != null) {
      try {
        await onPublished(next);
      } catch (e) {
        AppLogger.instance.warning('应用运行时设置失败: $e');
      }
    }
    return result;
  }

  /// Save a change built from the latest committed configuration.
  Future<bool> _commitConfig(
    AppConfig Function(AppConfig latest) build, {
    Future<void> Function(AppConfig config)? onPublished,
  }) async =>
      await _enqueue(() => _commitNow(build(_config), onPublished: onPublished)) ==
      SettingsSaveResult.saved;

  Future<SettingsSaveResult> _updateResult(
    String section,
    AppConfig Function(AppConfig latest) build, {
    Future<void> Function(AppConfig config)? onPublished,
  }) => _enqueue(() async {
    final AppConfig next;
    try {
      next = build(_config);
    } catch (e) {
      _setError('Failed to update $section settings: $e');
      return SettingsSaveResult.failedUnchanged;
    }
    return _commitNow(next, onPublished: onPublished);
  });

  /// Update general settings
  Future<bool> updateGeneral(
    GeneralSettings Function(GeneralSettings latest) update,
  ) async => await updateGeneralResult(update) == SettingsSaveResult.saved;

  Future<SettingsSaveResult> updateGeneralResult(
    GeneralSettings Function(GeneralSettings latest) update,
  ) => _updateResult(
    'general',
    (latest) => latest.copyWith(general: update(latest.general)),
  );

  /// Update source settings
  Future<bool> updateSource(
    SourceSettings Function(SourceSettings latest) update,
  ) async => await updateSourceResult(update) == SettingsSaveResult.saved;

  Future<SettingsSaveResult> updateSourceResult(
    SourceSettings Function(SourceSettings latest) update,
  ) => _updateResult(
    'source',
    (latest) => latest.copyWith(source: update(latest.source)),
  );

  /// 切换精确搜索模式（便捷方法）
  Future<bool> togglePrecisionSearch() async {
    return updateSource(
      (latest) => latest.copyWith(precisionSearch: !latest.precisionSearch),
    );
  }

  /// Update reading settings
  Future<bool> updateReading(
    ReadingSettings Function(ReadingSettings latest) update,
  ) async {
    try {
      return await _commitConfig(
        (latest) => latest.copyWith(reading: update(latest.reading)),
      );
    } catch (e) {
      _setError('Failed to update reading settings: $e');
      return false;
    }
  }

  /// Update interface settings
  Future<bool> updateInterface(
    InterfaceSettings Function(InterfaceSettings latest) update,
  ) async {
    try {
      return await _commitConfig(
        (latest) => latest.copyWith(interface: update(latest.interface)),
      );
    } catch (e) {
      _setError('Failed to update interface settings: $e');
      return false;
    }
  }

  /// Update backup settings
  Future<bool> updateBackup(
    BackupSettings Function(BackupSettings latest) update,
  ) async {
    try {
      return await _commitConfig(
        (latest) => latest.copyWith(backup: update(latest.backup)),
      );
    } catch (e) {
      _setError('Failed to update backup settings: $e');
      return false;
    }
  }

  /// Update web service settings
  Future<bool> updateWebService(
    WebServiceSettings Function(WebServiceSettings latest) update,
  ) async => await updateWebServiceResult(update) == SettingsSaveResult.saved;

  Future<SettingsSaveResult> updateWebServiceResult(
    WebServiceSettings Function(WebServiceSettings latest) update,
  ) => _updateResult(
    'web service',
    (latest) => latest.copyWith(webService: update(latest.webService)),
  );

  /// Update network settings
  Future<bool> updateNetwork(
    NetworkSettings Function(NetworkSettings latest) update,
  ) async {
    try {
      return await _commitConfig(
        (latest) => latest.copyWith(network: update(latest.network)),
      );
    } catch (e) {
      _setError('Failed to update network settings: $e');
      return false;
    }
  }

  /// Update cache settings
  Future<bool> updateCache(
    CacheSettings Function(CacheSettings latest) update,
  ) async {
    try {
      return await _commitConfig(
        (latest) => latest.copyWith(cache: update(latest.cache)),
      );
    } catch (e) {
      _setError('Failed to update cache settings: $e');
      return false;
    }
  }

  /// Update performance settings
  Future<bool> updatePerformance(
    PerformanceSettings Function(PerformanceSettings latest) update,
  ) async {
    try {
      return await _commitConfig(
        (latest) => latest.copyWith(performance: update(latest.performance)),
      );
    } catch (e) {
      _setError('Failed to update performance settings: $e');
      return false;
    }
  }

  /// Update privacy settings
  Future<bool> updatePrivacy(
    PrivacySettings Function(PrivacySettings latest) update,
  ) async => await updatePrivacyResult(update) == SettingsSaveResult.saved;

  Future<SettingsSaveResult> updatePrivacyResult(
    PrivacySettings Function(PrivacySettings latest) update,
  ) => _updateResult(
    'privacy',
    (latest) => latest.copyWith(privacy: update(latest.privacy)),
    onPublished: (config) async {
      try {
        await ErrorLoggerService().setLoggingEnabled(
          config.privacy.recordLog,
          context: '隐私设置',
        );
      } catch (e) {
        AppLogger.instance.warning('应用日志开关失败: $e');
      }
    },
  );

  Future<void> _applyRuntimeConfig(AppConfig config) async {
    try {
      await ErrorLoggerService().setLoggingEnabled(
        config.privacy.recordLog,
        context: '设置导入',
      );
    } catch (e) {
      AppLogger.instance.warning('应用隐私日志设置失败: $e');
    }
  }

  /// Import configuration from JSON string, merging only fields present.
  Future<bool> importConfig(String configJson) {
    return _enqueue(() async {
      try {
        _clearError();
        final merged = _exportImportService.mergeConfigFromString(
          configJson,
          _config,
        );
        if (merged == null) {
          _setError('Invalid configuration format');
          return false;
        }
        return await _commitNow(merged, onPublished: _applyRuntimeConfig) ==
            SettingsSaveResult.saved;
      } catch (e) {
        _setError('Import failed: $e');
        return false;
      }
    });
  }

  /// Reset all settings to defaults
  Future<bool> resetAll() {
    return _enqueue(() async {
      try {
        final next = _resetService.resetAll();
        final cleared = await _settingsService.clearAll();
        if (!cleared) {
          _setError('Reset failed: could not clear saved settings');
          return false;
        }
        return await _commitNow(next, onPublished: _applyRuntimeConfig) ==
            SettingsSaveResult.saved;
      } catch (e) {
        _setError('Reset failed: $e');
        return false;
      }
    });
  }

  /// Reset specific section
  Future<bool> resetSection(String section) async {
    try {
      return await _commitConfig(
        (latest) => _resetService.resetSection(latest, section),
        onPublished: _applyRuntimeConfig,
      );
    } catch (e) {
      _setError('Reset section failed: $e');
      return false;
    }
  }

  /// Generate QR code data for sharing
  String generateQRData() {
    return _exportImportService.generateQRData(_config);
  }

  /// Import from QR code
  Future<bool> importFromQR(String qrData) async {
    return importConfig(qrData);
  }

  /// Export settings to file and share, returning the concrete outcome.
  Future<SettingsExportOutcome> exportSettings({
    String? subject,
    BuildContext? context,
  }) async {
    try {
      _setLoading(true);
      _clearError();

      final outcome = await _exportImportService.exportAndShareDetailed(
        _config,
        subject: subject ?? 'Legado Settings Export',
        context: context,
      );

      if (outcome == SettingsExportOutcome.failed) {
        _setError('Failed to export settings');
      } else if (outcome == SettingsExportOutcome.shareFailed) {
        _setError('Failed to share exported settings');
      }
      return outcome;
    } catch (e) {
      _setError('Export failed: $e');
      return SettingsExportOutcome.failed;
    } finally {
      _setLoading(false);
    }
  }

  /// Read and validate a settings document without changing current settings.
  /// Keep the original fields for merging when the user confirms.
  Future<String?> readSettingsFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final document = await file.readAsString();
      return _exportImportService.validateConfig(document) ? document : null;
    } catch (e) {
      AppLogger.instance.debug('Error reading settings file: $e');
      return null;
    }
  }

  // Private helpers
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void _setError(String error) {
    _error = error;
    notifyListeners();
  }

  void _clearError() {
    _error = null;
  }
}
