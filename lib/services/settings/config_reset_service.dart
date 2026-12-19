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

/// Service for resetting configuration to defaults
class ConfigResetService {
  /// Reset entire configuration to defaults
  AppConfig resetAll() {
    return AppConfig.defaults();
  }

  /// Reset general settings to defaults
  GeneralSettings resetGeneral() {
    return const GeneralSettings();
  }

  /// Reset source settings to defaults
  SourceSettings resetSource() {
    return const SourceSettings();
  }

  /// Reset reading settings to defaults
  ReadingSettings resetReading() {
    return const ReadingSettings();
  }

  /// Reset interface settings to defaults
  InterfaceSettings resetInterface() {
    return const InterfaceSettings();
  }

  /// Reset backup settings to defaults
  BackupSettings resetBackup() {
    return const BackupSettings();
  }

  /// Reset web service settings to defaults
  WebServiceSettings resetWebService() {
    return const WebServiceSettings();
  }

  /// Reset network settings to defaults
  NetworkSettings resetNetwork() {
    return const NetworkSettings();
  }

  /// Reset cache settings to defaults
  CacheSettings resetCache() {
    return const CacheSettings();
  }

  /// Reset performance settings to defaults
  PerformanceSettings resetPerformance() {
    return const PerformanceSettings();
  }

  /// Reset privacy settings to defaults
  PrivacySettings resetPrivacy() {
    return const PrivacySettings();
  }

  /// Reset specific section of configuration
  AppConfig resetSection(AppConfig currentConfig, String section) {
    switch (section) {
      case 'general':
        return currentConfig.copyWith(general: resetGeneral());
      case 'source':
        return currentConfig.copyWith(source: resetSource());
      case 'reading':
        return currentConfig.copyWith(reading: resetReading());
      case 'interface':
        return currentConfig.copyWith(interface: resetInterface());
      case 'backup':
        return currentConfig.copyWith(backup: resetBackup());
      case 'webService':
        return currentConfig.copyWith(webService: resetWebService());
      case 'network':
        return currentConfig.copyWith(network: resetNetwork());
      case 'cache':
        return currentConfig.copyWith(cache: resetCache());
      case 'performance':
        return currentConfig.copyWith(performance: resetPerformance());
      case 'privacy':
        return currentConfig.copyWith(privacy: resetPrivacy());
      default:
        return currentConfig;
    }
  }
}
