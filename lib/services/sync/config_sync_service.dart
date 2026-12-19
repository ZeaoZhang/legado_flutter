import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/models/sync/config_sync.dart';
import 'package:legado_ios/models/sync/sync_package.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/device_info.dart';

/// Service for synchronizing app configuration
class ConfigSyncService {
  final WebDavService _webDavService;
  late SharedPreferences _prefs;

  static const String _configFileName = 'app_config.json';
  static const String _configPath = 'config/$_configFileName';

  ConfigSyncService({WebDavService? webDavService})
    : _webDavService = webDavService ?? WebDavService();

  /// Initialize the service
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  /// Upload current configuration to WebDAV
  Future<SyncResult> uploadConfig({bool Function()? isCancelled}) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      // Build config from current settings
      final config = await _buildConfigSync();

      // Upload to WebDAV
      final jsonData = jsonEncode(config.toJson());
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      await _webDavService.upload(
        _configPath,
        Uint8List.fromList(utf8.encode(jsonData)),
      );
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

      return _uploaded(startTime);
    } catch (e) {
      AppLogger.instance.error('Failed to upload config: $e');
      return SyncResult.failure(e.toString());
    }
  }

  SyncResult _uploaded(DateTime start) => SyncResult.success(
    stats: SyncStats(
      progressSynced: 0,
      progressConflicts: 0,
      bookmarksSynced: 0,
      bookmarksConflicts: 0,
      configSynced: 1,
      syncDuration: DateTime.now().difference(start),
    ),
  );

  /// Download configuration from WebDAV
  Future<SyncResult> downloadConfig() async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      // Download from WebDAV
      final data = await _webDavService.download(_configPath);
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final remoteConfig = ConfigSync.fromJson(jsonData);

      // Apply remote configuration
      await _applyConfigSync(remoteConfig);

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info('Configuration downloaded successfully');

      return SyncResult.success(
        stats: SyncStats(
          progressSynced: 0,
          progressConflicts: 0,
          bookmarksSynced: 0,
          bookmarksConflicts: 0,
          configSynced: 1,
          syncDuration: duration,
        ),
      );
    } catch (e) {
      AppLogger.instance.error('Failed to download config: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Sync configuration bidirectionally
  Future<SyncResult> syncConfig({
    ConflictAction conflictResolution = ConflictAction.useRemote,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      // Build local config
      final localConfig = await _buildConfigSync();

      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final exists = await _webDavService.exists(_configPath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      if (!exists) {
        final created = await _webDavService.createIfAbsent(
          _configPath,
          utf8.encode(jsonEncode(localConfig.toJson())),
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
        if (created) return _uploaded(startTime);
      }
      final data = await _webDavService.download(_configPath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final remoteConfig = ConfigSync.fromJson(jsonData);

      // Conflict resolution
      ConfigSync? configToApply;
      ConfigSync? configToUpload;

      final differs =
          jsonEncode(localConfig.readingSettings?.toJson()) !=
              jsonEncode(remoteConfig.readingSettings?.toJson()) ||
          jsonEncode(localConfig.themePreferences?.toJson()) !=
              jsonEncode(remoteConfig.themePreferences?.toJson());
      if (differs) {
        switch (conflictResolution) {
          case ConflictAction.useLocal:
            configToUpload = localConfig;
            break;
          case ConflictAction.useRemote:
            configToApply = remoteConfig;
            break;
          case ConflictAction.merge:
            // Preferences have no per-field modification timestamps. Keep
            // the existing remote version instead of treating export time as edit time.
            configToApply = remoteConfig;
            break;
          case ConflictAction.skip:
            return SyncResult.failure('存在冲突，请选择处理策略后重试');
        }
      }

      // Apply configuration if needed
      if (configToApply != null) {
        await _applyConfigSync(configToApply);
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      }

      // Upload configuration if needed
      if (configToUpload != null) {
        final jsonData = jsonEncode(configToUpload.toJson());
        await _webDavService.upload(
          _configPath,
          Uint8List.fromList(utf8.encode(jsonData)),
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      }

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info('Configuration synced successfully');

      return SyncResult.success(
        stats: SyncStats(
          progressSynced: 0,
          progressConflicts: 0,
          bookmarksSynced: 0,
          // SyncStats groups conflicts in its existing conflict counters.
          bookmarksConflicts: differs ? 1 : 0,
          configSynced: differs ? 1 : 0,
          syncDuration: duration,
        ),
      );
    } catch (e) {
      AppLogger.instance.error('Failed to sync config: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Build ConfigSync from current settings
  Future<ConfigSync> _buildConfigSync() async {
    final deviceId = await DeviceInfo.getDeviceId();

    // Keep the existing wire format; old installs used individual preferences.
    final reader = _prefs.containsKey('read_config')
        ? await ReadConfigManager(sharedPreferences: _prefs).loadReadConfig()
        : null;
    final readingSettings = ReadingSettings(
      textSize: reader?.textSize ?? _prefs.getInt('text_size') ?? 20,
      lineSpacing:
          reader?.lineSpacing ?? _prefs.getDouble('line_spacing') ?? 1.5,
      paragraphSpacing:
          reader?.paragraphSpacing.round() ??
          _prefs.getInt('paragraph_spacing') ??
          12,
      letterSpacing:
          reader?.letterSpacing ?? _prefs.getDouble('letter_spacing') ?? 0.1,
      pageAnim: reader?.pageAnim ?? _prefs.getInt('page_anim') ?? 0,
      textBold: reader?.textBold ?? _prefs.getBool('text_bold') ?? false,
      textFont: reader?.textFont ?? _prefs.getString('text_font'),
      bgColor: reader?.bgColorHex ?? _prefs.getString('bg_color'),
      textColor: reader?.textColorHex ?? _prefs.getString('text_color'),
      paddingLeft:
          reader?.paddingLeft.round() ?? _prefs.getInt('padding_left') ?? 16,
      paddingRight:
          reader?.paddingRight.round() ?? _prefs.getInt('padding_right') ?? 16,
      paddingTop:
          reader?.paddingTop.round() ?? _prefs.getInt('padding_top') ?? 16,
      paddingBottom:
          reader?.paddingBottom.round() ??
          _prefs.getInt('padding_bottom') ??
          16,
      autoReadSpeed: _prefs.getInt('auto_read_speed') ?? 10,
    );

    // Read theme preferences
    final themePreferences = ThemePreferences(
      themeMode: _prefs.getString('theme_mode') ?? 'auto',
      primaryColor: _prefs.getString('primary_color'),
      accentColor: _prefs.getString('accent_color'),
      customTheme: _prefs.getString('custom_theme'),
      useSystemTheme: _prefs.getBool('use_system_theme') ?? true,
    );

    return ConfigSync(
      readingSettings: readingSettings,
      themePreferences: themePreferences,
      lastSyncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      version: 1,
    );
  }

  /// Apply ConfigSync to local settings
  Future<void> _applyConfigSync(ConfigSync config) async {
    // Apply reading settings
    if (config.readingSettings != null) {
      final settings = config.readingSettings!;
      final manager = ReadConfigManager(sharedPreferences: _prefs);
      final stored = await manager.updateField(
        (current) => current.copyWith(
          textSize: settings.textSize,
          lineSpacing: settings.lineSpacing,
          paragraphSpacing: settings.paragraphSpacing.toDouble(),
          letterSpacing: settings.letterSpacing,
          pageAnim: settings.pageAnim,
          textBold: settings.textBold,
          textFont: settings.textFont,
          bgColorHex: settings.bgColor,
          textColorHex: settings.textColor,
          paddingLeft: settings.paddingLeft.toDouble(),
          paddingRight: settings.paddingRight.toDouble(),
          paddingTop: settings.paddingTop.toDouble(),
          paddingBottom: settings.paddingBottom.toDouble(),
        ),
      );
      if (!stored) throw StateError('无法保存阅读排版');
      await _prefs.setInt('text_size', settings.textSize);
      await _prefs.setDouble('line_spacing', settings.lineSpacing);
      await _prefs.setInt('paragraph_spacing', settings.paragraphSpacing);
      await _prefs.setDouble('letter_spacing', settings.letterSpacing);
      await _prefs.setInt('page_anim', settings.pageAnim);
      await _prefs.setBool('text_bold', settings.textBold);

      if (settings.textFont != null) {
        await _prefs.setString('text_font', settings.textFont!);
      }
      if (settings.bgColor != null) {
        await _prefs.setString('bg_color', settings.bgColor!);
      }
      if (settings.textColor != null) {
        await _prefs.setString('text_color', settings.textColor!);
      }

      await _prefs.setInt('padding_left', settings.paddingLeft);
      await _prefs.setInt('padding_right', settings.paddingRight);
      await _prefs.setInt('padding_top', settings.paddingTop);
      await _prefs.setInt('padding_bottom', settings.paddingBottom);
      await _prefs.setInt('auto_read_speed', settings.autoReadSpeed);
    }

    // Apply theme preferences
    if (config.themePreferences != null) {
      final theme = config.themePreferences!;
      await _prefs.setString('theme_mode', theme.themeMode);

      if (theme.primaryColor != null) {
        await _prefs.setString('primary_color', theme.primaryColor!);
      }
      if (theme.accentColor != null) {
        await _prefs.setString('accent_color', theme.accentColor!);
      }
      if (theme.customTheme != null) {
        await _prefs.setString('custom_theme', theme.customTheme!);
      }

      await _prefs.setBool('use_system_theme', theme.useSystemTheme);
    }

    AppLogger.instance.info('Configuration applied successfully');
  }

  /// Delete configuration from WebDAV
  Future<bool> deleteConfig() async {
    try {
      if (!_webDavService.isConfigured) {
        return false;
      }

      await _webDavService.delete(_configPath);
      AppLogger.instance.info('Configuration deleted from WebDAV');
      return true;
    } catch (e) {
      AppLogger.instance.error('Failed to delete config: $e');
      return false;
    }
  }
}
