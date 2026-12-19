import 'package:json_annotation/json_annotation.dart';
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

part 'app_config.g.dart';

/// Master application configuration
/// Aggregates all settings categories
@JsonSerializable(explicitToJson: true)
class AppConfig {
  /// General application settings
  final GeneralSettings general;

  /// Book source settings
  final SourceSettings source;

  /// Reading interface settings
  final ReadingSettings reading;

  /// Interface and theme settings
  final InterfaceSettings interface;

  /// Backup and sync settings
  final BackupSettings backup;

  /// Web service settings
  final WebServiceSettings webService;

  /// Network settings
  final NetworkSettings network;

  /// Cache settings
  final CacheSettings cache;

  /// Performance settings
  final PerformanceSettings performance;

  /// Privacy settings
  final PrivacySettings privacy;

  /// App version when config was saved
  final String? configVersion;

  /// Last modified timestamp
  final DateTime? lastModified;

  AppConfig({
    GeneralSettings? general,
    SourceSettings? source,
    ReadingSettings? reading,
    InterfaceSettings? interface,
    BackupSettings? backup,
    WebServiceSettings? webService,
    NetworkSettings? network,
    CacheSettings? cache,
    PerformanceSettings? performance,
    PrivacySettings? privacy,
    this.configVersion,
    this.lastModified,
  }) : general = general ?? const GeneralSettings(),
       source = source ?? const SourceSettings(),
       reading = reading ?? const ReadingSettings(),
       interface = interface ?? const InterfaceSettings(),
       backup = backup ?? const BackupSettings(),
       webService = webService ?? const WebServiceSettings(),
       network = network ?? const NetworkSettings(),
       cache = cache ?? const CacheSettings(),
       performance = performance ?? const PerformanceSettings(),
       privacy = privacy ?? const PrivacySettings();

  /// Create default configuration
  factory AppConfig.defaults() {
    return AppConfig(
      general: const GeneralSettings(),
      source: const SourceSettings(),
      reading: const ReadingSettings(),
      interface: const InterfaceSettings(),
      backup: const BackupSettings(),
      webService: const WebServiceSettings(),
      network: const NetworkSettings(),
      cache: const CacheSettings(),
      performance: const PerformanceSettings(),
      privacy: const PrivacySettings(),
      configVersion: '1.0.0',
      lastModified: null,
    );
  }

  factory AppConfig.fromJson(Map<String, dynamic> json) =>
      _$AppConfigFromJson(json);

  Map<String, dynamic> toJson() => _$AppConfigToJson(this);

  AppConfig copyWith({
    GeneralSettings? general,
    SourceSettings? source,
    ReadingSettings? reading,
    InterfaceSettings? interface,
    BackupSettings? backup,
    WebServiceSettings? webService,
    NetworkSettings? network,
    CacheSettings? cache,
    PerformanceSettings? performance,
    PrivacySettings? privacy,
    String? configVersion,
    DateTime? lastModified,
  }) {
    return AppConfig(
      general: general ?? this.general,
      source: source ?? this.source,
      reading: reading ?? this.reading,
      interface: interface ?? this.interface,
      backup: backup ?? this.backup,
      webService: webService ?? this.webService,
      network: network ?? this.network,
      cache: cache ?? this.cache,
      performance: performance ?? this.performance,
      privacy: privacy ?? this.privacy,
      configVersion: configVersion ?? this.configVersion,
      lastModified: lastModified ?? this.lastModified,
    );
  }

  /// Create a timestamped copy
  AppConfig withTimestamp() {
    return copyWith(lastModified: DateTime.now());
  }
}
