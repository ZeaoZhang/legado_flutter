import 'dart:convert';
import 'dart:typed_data';

import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/sync/source_sync_package.dart';
import 'package:legado_ios/models/sync/book_source_sync.dart';
import 'package:legado_ios/models/sync/replace_rule_sync.dart';
import 'package:legado_ios/models/sync/rss_source_sync.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/sync/book_source_sync_service.dart';
import 'package:legado_ios/services/sync/replace_rule_sync_service.dart';
import 'package:legado_ios/services/sync/rss_source_sync_service.dart';

/// Source sync coordinator
/// Coordinates synchronization of all source types
class SourceSyncCoordinator {
  final BookSourceSyncService _bookSourceService;
  final ReplaceRuleSyncService _replaceRuleService;
  final RssSourceSyncService _rssSourceService;
  final WebDavService _webDavService;

  static const String _packagePath = 'sources/source_package.json';
  static const String _packageBackupPath = 'backup/source_packages';

  SourceSyncCoordinator({
    BookSourceSyncService? bookSourceService,
    ReplaceRuleSyncService? replaceRuleService,
    RssSourceSyncService? rssSourceService,
    WebDavService? webDavService,
  }) : this._(
         webDavService ?? WebDavService(),
         bookSourceService,
         replaceRuleService,
         rssSourceService,
       );

  SourceSyncCoordinator._(
    WebDavService webDavService,
    BookSourceSyncService? bookSourceService,
    ReplaceRuleSyncService? replaceRuleService,
    RssSourceSyncService? rssSourceService,
  ) : _bookSourceService =
          bookSourceService ??
          BookSourceSyncService(webDavService: webDavService),
      _replaceRuleService =
          replaceRuleService ??
          ReplaceRuleSyncService(webDavService: webDavService),
      _rssSourceService =
          rssSourceService ??
          RssSourceSyncService(webDavService: webDavService),
      _webDavService = webDavService;

  /// Export complete source package
  Future<Uint8List> exportSourcePackage({
    bool includeBookSources = true,
    bool includeReplaceRules = true,
    bool includeRssSources = true,
    List<BookSource>? bookSources,
    List<ReplaceRule>? replaceRules,
    List<RssSource>? rssSources,
    String? deviceId,
    String? deviceName,
    String? appVersion,
    String? notes,
  }) async {
    try {
      BookSourceSync? bookSourceSync;
      ReplaceRuleSync? replaceRuleSync;
      RssSourceSync? rssSourceSync;

      if (includeBookSources) {
        final data = await _bookSourceService.exportBookSources(
          sources: bookSources,
          deviceId: deviceId,
          deviceName: deviceName,
        );
        final jsonString = utf8.decode(data);
        final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
        bookSourceSync = BookSourceSync.fromJson(jsonData);
      }

      if (includeReplaceRules) {
        final data = await _replaceRuleService.exportReplaceRules(
          rules: replaceRules,
          deviceId: deviceId,
          deviceName: deviceName,
        );
        final jsonString = utf8.decode(data);
        final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
        replaceRuleSync = ReplaceRuleSync.fromJson(jsonData);
      }

      if (includeRssSources) {
        final data = await _rssSourceService.exportRssSources(
          sources: rssSources,
          deviceId: deviceId,
          deviceName: deviceName,
        );
        final jsonString = utf8.decode(data);
        final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
        rssSourceSync = RssSourceSync.fromJson(jsonData);
      }

      final package = SourceSyncPackage.create(
        deviceId: deviceId,
        deviceName: deviceName,
        appVersion: appVersion,
        appName: 'Legado iOS',
        bookSourceSync: bookSourceSync,
        replaceRuleSync: replaceRuleSync,
        rssSourceSync: rssSourceSync,
        notes: notes,
      );

      final jsonString = jsonEncode(package.toJson());
      return Uint8List.fromList(utf8.encode(jsonString));
    } catch (e) {
      AppLogger.instance.error('Failed to export source package: $e');
      rethrow;
    }
  }

  /// Import complete source package
  Future<SourceSyncPackage> importSourcePackage(Uint8List data) async {
    try {
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      return SourceSyncPackage.fromJson(jsonData);
    } catch (e) {
      AppLogger.instance.error('Failed to import source package: $e');
      rethrow;
    }
  }

  /// Upload source package to WebDAV
  Future<void> uploadPackageToWebDav({
    bool includeBookSources = true,
    bool includeReplaceRules = true,
    bool includeRssSources = true,
    List<BookSource>? bookSources,
    List<ReplaceRule>? replaceRules,
    List<RssSource>? rssSources,
    String? deviceId,
    String? deviceName,
    String? appVersion,
    String? notes,
    bool createBackup = true,
  }) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      if (createBackup) {
        await _createPackageBackup();
      }

      final data = await exportSourcePackage(
        includeBookSources: includeBookSources,
        includeReplaceRules: includeReplaceRules,
        includeRssSources: includeRssSources,
        bookSources: bookSources,
        replaceRules: replaceRules,
        rssSources: rssSources,
        deviceId: deviceId,
        deviceName: deviceName,
        appVersion: appVersion,
        notes: notes,
      );

      await _webDavService.upload(_packagePath, data);
      AppLogger.instance.info('Source package uploaded to WebDAV');
    } catch (e) {
      AppLogger.instance.error('Failed to upload source package to WebDAV: $e');
      rethrow;
    }
  }

  /// Download source package from WebDAV
  Future<SourceSyncPackage?> downloadPackageFromWebDav() async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final exists = await _webDavService.exists(_packagePath);
      if (!exists) {
        AppLogger.instance.info('No source package found on WebDAV');
        return null;
      }

      final data = await _webDavService.download(_packagePath);
      return await importSourcePackage(data);
    } catch (e) {
      AppLogger.instance.error(
        'Failed to download source package from WebDAV: $e',
      );
      rethrow;
    }
  }

  /// Synchronize all sources
  Future<SourceSyncStatistics> synchronizeAll({
    String? deviceId,
    String? deviceName,
    SourceConflictResolution bookSourceResolution =
        SourceConflictResolution.useNewer,
    RuleConflictResolution replaceRuleResolution =
        RuleConflictResolution.useRemote,
    RssConflictResolution rssSourceResolution = RssConflictResolution.useNewer,
    Function(String)? onProgress,
  }) async {
    final startTime = DateTime.now().millisecondsSinceEpoch;
    int bookSourcesAdded = 0;
    int bookSourcesUpdated = 0;
    int replaceRulesAdded = 0;
    int replaceRulesUpdated = 0;
    int rssSourcesAdded = 0;
    int rssSourcesUpdated = 0;

    try {
      // Sync book sources
      onProgress?.call('Synchronizing book sources...');
      await _bookSourceService.synchronize(
        defaultResolution: bookSourceResolution,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      // Sync replace rules
      onProgress?.call('Synchronizing replace rules...');
      await _replaceRuleService.synchronize(
        defaultResolution: replaceRuleResolution,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      // Sync RSS sources
      onProgress?.call('Synchronizing RSS sources...');
      await _rssSourceService.synchronize(
        defaultResolution: rssSourceResolution,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      onProgress?.call('Synchronization completed');

      final endTime = DateTime.now().millisecondsSinceEpoch;

      return SourceSyncStatistics(
        bookSourcesAdded: bookSourcesAdded,
        bookSourcesUpdated: bookSourcesUpdated,
        replaceRulesAdded: replaceRulesAdded,
        replaceRulesUpdated: replaceRulesUpdated,
        rssSourcesAdded: rssSourcesAdded,
        rssSourcesUpdated: rssSourcesUpdated,
        startTime: startTime,
        endTime: endTime,
      );
    } catch (e) {
      AppLogger.instance.error('Failed to synchronize all sources: $e');
      final endTime = DateTime.now().millisecondsSinceEpoch;
      return SourceSyncStatistics(
        bookSourcesFailed: 1,
        replaceRulesFailed: 1,
        rssSourcesFailed: 1,
        startTime: startTime,
        endTime: endTime,
      );
    }
  }

  /// Create package backup
  Future<void> _createPackageBackup() async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final backupFileName = 'source_package_$timestamp.json';
      final backupPath = '$_packageBackupPath/$backupFileName';

      final data = await exportSourcePackage();
      await _webDavService.upload(backupPath, data);

      AppLogger.instance.info('Source package backup created: $backupFileName');
    } catch (e) {
      AppLogger.instance.warning('Failed to create source package backup: $e');
    }
  }

  /// List package backups
  Future<List<String>> listPackageBackups() async {
    if (!_webDavService.isConfigured) return [];

    try {
      final files = await _webDavService.listFiles(_packageBackupPath);
      return files
          .where((f) => f.startsWith('source_package_') && f.endsWith('.json'))
          .toList()
        ..sort((a, b) => b.compareTo(a));
    } catch (e) {
      AppLogger.instance.error('Failed to list package backups: $e');
      return [];
    }
  }

  /// Restore from package backup
  Future<void> restoreFromPackageBackup(String backupFileName) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final backupPath = '$_packageBackupPath/$backupFileName';
      final data = await _webDavService.download(backupPath);
      final package = await importSourcePackage(data);

      // Restore each component
      if (package.hasBookSources) {
        final sources = package.bookSourceSync!.bookSources;
        await _bookSourceService.exportBookSources(sources: sources);
      }

      if (package.hasReplaceRules) {
        final rules = package.replaceRuleSync!.replaceRules;
        await _replaceRuleService.exportReplaceRules(rules: rules);
      }

      if (package.hasRssSources) {
        final sources = package.rssSourceSync!.rssSources;
        await _rssSourceService.exportRssSources(sources: sources);
      }

      AppLogger.instance.info('Source package restored from: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to restore source package: $e');
      rethrow;
    }
  }

  /// Delete package backup
  Future<void> deletePackageBackup(String backupFileName) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final backupPath = '$_packageBackupPath/$backupFileName';
      await _webDavService.delete(backupPath);
      AppLogger.instance.info('Source package backup deleted: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to delete package backup: $e');
      rethrow;
    }
  }
}
