import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/models/sync/rss_source_sync.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS source synchronization service
/// Handles sync of RSS sources with WebDAV
class RssSourceSyncService {
  final RssRepository _repository;
  final WebDavService _webDavService;

  static const String _syncPath = 'sources/rss_sources.json';
  static const String _backupPath = 'backup/rss_sources';

  RssSourceSyncService({
    RssRepository? repository,
    WebDavService? webDavService,
  }) : _repository = repository ?? RssRepository(),
       _webDavService = webDavService ?? WebDavService();

  /// Export RSS sources to JSON bytes
  Future<Uint8List> exportRssSources({
    List<RssSource>? sources,
    String? deviceId,
    String? deviceName,
  }) async {
    try {
      sources ??= await _repository.getAllSources();

      final sync = RssSourceSync.create(
        rssSources: sources,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      final jsonString = jsonEncode(sync.toJson());
      return Uint8List.fromList(utf8.encode(jsonString));
    } catch (e) {
      AppLogger.instance.error('Failed to export RSS sources: $e');
      rethrow;
    }
  }

  /// Import RSS sources from JSON bytes
  ///
  /// 支持同步封包中的 rss_sources 列表使用驼峰或下划线字段命名，
  /// 并处理 bool 字段的类型转换（0/1/"true"/"false" -> bool）
  Future<RssSourceSync> importRssSources(Uint8List data) async {
    try {
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;

      // 如果封包中有 rss_sources 列表,先归一化字段和值类型
      if (jsonData.containsKey('rss_sources')) {
        final rssSources = jsonData['rss_sources'];
        if (rssSources is List) {
          final normalizedSources = rssSources.map((source) {
            if (source is Map<String, dynamic>) {
              return RssSourceCompat.normalizeMapWithValues(source);
            }
            return source;
          }).toList();
          jsonData['rss_sources'] = normalizedSources;
        }
      }

      return RssSourceSync.fromJson(jsonData);
    } catch (e) {
      AppLogger.instance.error('Failed to import RSS sources: $e');
      rethrow;
    }
  }

  /// Upload RSS sources to WebDAV
  Future<void> uploadToWebDav({
    List<RssSource>? sources,
    String? deviceId,
    String? deviceName,
    bool createBackup = true,
  }) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      if (createBackup) {
        await _createBackup();
      }

      final data = await exportRssSources(
        sources: sources,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      await _webDavService.upload(_syncPath, data);
      AppLogger.instance.info('RSS sources uploaded to WebDAV');
    } catch (e) {
      AppLogger.instance.error('Failed to upload RSS sources to WebDAV: $e');
      rethrow;
    }
  }

  /// Download RSS sources from WebDAV
  Future<RssSourceSync?> downloadFromWebDav() async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final exists = await _webDavService.exists(_syncPath);
      if (!exists) {
        AppLogger.instance.info('No RSS sources found on WebDAV');
        return null;
      }

      final data = await _webDavService.download(_syncPath);
      return await importRssSources(data);
    } catch (e) {
      AppLogger.instance.error(
        'Failed to download RSS sources from WebDAV: $e',
      );
      rethrow;
    }
  }

  /// Synchronize RSS sources (bidirectional)
  Future<void> synchronize({
    required RssConflictResolution defaultResolution,
    String? deviceId,
    String? deviceName,
    VoidCallback? onProgress,
  }) async {
    try {
      final localSources = await _repository.getAllSources();
      final localSync = RssSourceSync.create(
        rssSources: localSources,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      final remoteSync = await downloadFromWebDav();

      if (remoteSync == null) {
        await uploadToWebDav(
          sources: localSources,
          deviceId: deviceId,
          deviceName: deviceName,
        );
        return;
      }

      final conflicts = _detectConflicts(localSync, remoteSync);

      if (conflicts.isEmpty) {
        await _mergeSources(localSources, remoteSync.rssSources);
        await uploadToWebDav(deviceId: deviceId, deviceName: deviceName);
        return;
      }

      final resolved = _resolveConflicts(conflicts, defaultResolution);
      await _applyResolvedSources(resolved);
      await uploadToWebDav(deviceId: deviceId, deviceName: deviceName);

      onProgress?.call();
    } catch (e) {
      AppLogger.instance.error('Failed to synchronize RSS sources: $e');
      rethrow;
    }
  }

  /// Detect conflicts
  List<RssSourceSyncConflict> _detectConflicts(
    RssSourceSync localSync,
    RssSourceSync remoteSync,
  ) {
    final conflicts = <RssSourceSyncConflict>[];
    final localMap = localSync.sourcesByUrl;
    final remoteMap = remoteSync.sourcesByUrl;

    final allUrls = {...localMap.keys, ...remoteMap.keys};

    for (final url in allUrls) {
      final local = localMap[url];
      final remote = remoteMap[url];

      if (local == null) {
        conflicts.add(
          RssSourceSyncConflict(
            sourceUrl: url,
            remoteSource: remote,
            conflictType: RssConflictType.remoteOnly,
          ),
        );
      } else if (remote == null) {
        conflicts.add(
          RssSourceSyncConflict(
            sourceUrl: url,
            localSource: local,
            conflictType: RssConflictType.localOnly,
          ),
        );
      } else if (local.lastUpdateTime != remote.lastUpdateTime) {
        conflicts.add(
          RssSourceSyncConflict(
            sourceUrl: url,
            localSource: local,
            remoteSource: remote,
            conflictType: RssConflictType.bothModified,
          ),
        );
      }
    }

    return conflicts;
  }

  /// Resolve conflicts
  List<RssSourceSyncConflict> _resolveConflicts(
    List<RssSourceSyncConflict> conflicts,
    RssConflictResolution defaultResolution,
  ) {
    return conflicts.map((conflict) {
      return conflict.copyWith(resolution: defaultResolution);
    }).toList();
  }

  /// Apply resolved sources
  Future<void> _applyResolvedSources(
    List<RssSourceSyncConflict> resolved,
  ) async {
    final sourcesToSave = <RssSource>[];

    for (final conflict in resolved) {
      final source = conflict.resolvedSource;
      if (source != null) {
        sourcesToSave.add(source);
      }
    }

    if (sourcesToSave.isNotEmpty) {
      await _repository.insertOrUpdateSources(sourcesToSave);
    }
  }

  /// Merge sources
  Future<void> _mergeSources(
    List<RssSource> localSources,
    List<RssSource> remoteSources,
  ) async {
    final localMap = {for (var s in localSources) s.sourceUrl: s};
    final remoteMap = {for (var s in remoteSources) s.sourceUrl: s};

    final sourcesToSave = <RssSource>[];

    for (final remote in remoteSources) {
      final local = localMap[remote.sourceUrl];
      if (local == null || remote.lastUpdateTime > local.lastUpdateTime) {
        sourcesToSave.add(remote);
      }
    }

    for (final local in localSources) {
      if (!remoteMap.containsKey(local.sourceUrl)) {
        sourcesToSave.add(local);
      }
    }

    if (sourcesToSave.isNotEmpty) {
      await _repository.insertOrUpdateSources(sourcesToSave);
    }
  }

  /// Create backup
  Future<void> _createBackup() async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final backupFileName = 'rss_sources_$timestamp.json';
      final backupPath = '$_backupPath/$backupFileName';

      final data = await exportRssSources();
      await _webDavService.upload(backupPath, data);

      AppLogger.instance.info('RSS sources backup created: $backupFileName');
    } catch (e) {
      AppLogger.instance.warning('Failed to create RSS sources backup: $e');
    }
  }

  /// List backups
  Future<List<String>> listBackups() async {
    if (!_webDavService.isConfigured) return [];

    try {
      final files = await _webDavService.listFiles(_backupPath);
      return files
          .where((f) => f.startsWith('rss_sources_') && f.endsWith('.json'))
          .toList()
        ..sort((a, b) => b.compareTo(a));
    } catch (e) {
      AppLogger.instance.error('Failed to list RSS source backups: $e');
      return [];
    }
  }

  /// Restore from backup
  Future<void> restoreFromBackup(String backupFileName) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final backupPath = '$_backupPath/$backupFileName';
      final data = await _webDavService.download(backupPath);
      final sync = await importRssSources(data);

      await _repository.insertOrUpdateSources(sync.rssSources);
      AppLogger.instance.info('RSS sources restored from: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to restore RSS sources: $e');
      rethrow;
    }
  }

  /// Delete backup
  Future<void> deleteBackup(String backupFileName) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final backupPath = '$_backupPath/$backupFileName';
      await _webDavService.delete(backupPath);
      AppLogger.instance.info('RSS source backup deleted: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to delete RSS source backup: $e');
      rethrow;
    }
  }
}
