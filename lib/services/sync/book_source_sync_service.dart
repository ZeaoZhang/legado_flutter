import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/sync/book_source_sync.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Book source synchronization service
/// Handles sync of book sources with WebDAV
class BookSourceSyncService {
  final BookSourceRepository _repository;
  final WebDavService _webDavService;

  static const String _syncPath = 'sources/book_sources.json';
  static const String _backupPath = 'backup/book_sources';

  BookSourceSyncService({
    BookSourceRepository? repository,
    WebDavService? webDavService,
  }) : _repository = repository ?? BookSourceRepository(),
       _webDavService = webDavService ?? WebDavService();

  /// Export book sources to JSON bytes
  Future<Uint8List> exportBookSources({
    List<BookSource>? sources,
    String? deviceId,
    String? deviceName,
  }) async {
    try {
      sources ??= await _repository.getAllBookSources();

      final sync = BookSourceSync.create(
        bookSources: sources,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      final jsonString = jsonEncode(sync.toJson());
      return Uint8List.fromList(utf8.encode(jsonString));
    } catch (e) {
      AppLogger.instance.error('Failed to export book sources: $e');
      rethrow;
    }
  }

  /// Import book sources from JSON bytes
  Future<BookSourceSync> importBookSources(Uint8List data) async {
    try {
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      return BookSourceSync.fromJson(jsonData);
    } catch (e) {
      AppLogger.instance.error('Failed to import book sources: $e');
      rethrow;
    }
  }

  /// Upload book sources to WebDAV
  Future<void> uploadToWebDav({
    List<BookSource>? sources,
    String? deviceId,
    String? deviceName,
    bool createBackup = true,
  }) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      // Create backup if requested
      if (createBackup) {
        await _createBackup();
      }

      // Export sources
      final data = await exportBookSources(
        sources: sources,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      // Upload to WebDAV
      await _webDavService.upload(_syncPath, data);
      AppLogger.instance.info('Book sources uploaded to WebDAV');
    } catch (e) {
      AppLogger.instance.error('Failed to upload book sources to WebDAV: $e');
      rethrow;
    }
  }

  /// Download book sources from WebDAV
  Future<BookSourceSync?> downloadFromWebDav() async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final exists = await _webDavService.exists(_syncPath);
      if (!exists) {
        AppLogger.instance.info('No book sources found on WebDAV');
        return null;
      }

      final data = await _webDavService.download(_syncPath);
      return await importBookSources(data);
    } catch (e) {
      AppLogger.instance.error(
        'Failed to download book sources from WebDAV: $e',
      );
      rethrow;
    }
  }

  /// Synchronize book sources (bidirectional)
  Future<void> synchronize({
    required SourceConflictResolution defaultResolution,
    String? deviceId,
    String? deviceName,
    VoidCallback? onProgress,
  }) async {
    try {
      // Get local sources
      final localSources = await _repository.getAllBookSources();
      final localSync = BookSourceSync.create(
        bookSources: localSources,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      // Get remote sources
      final remoteSync = await downloadFromWebDav();

      if (remoteSync == null) {
        // No remote sources, upload local
        await uploadToWebDav(
          sources: localSources,
          deviceId: deviceId,
          deviceName: deviceName,
        );
        return;
      }

      // Detect conflicts
      final conflicts = _detectConflicts(localSync, remoteSync);

      if (conflicts.isEmpty) {
        // No conflicts, merge sources
        await _mergeSources(localSources, remoteSync.bookSources);
        await uploadToWebDav(deviceId: deviceId, deviceName: deviceName);
        return;
      }

      // Resolve conflicts
      final resolved = _resolveConflicts(conflicts, defaultResolution);

      // Apply resolved sources
      await _applyResolvedSources(resolved);

      // Upload merged result
      await uploadToWebDav(deviceId: deviceId, deviceName: deviceName);

      onProgress?.call();
    } catch (e) {
      AppLogger.instance.error('Failed to synchronize book sources: $e');
      rethrow;
    }
  }

  /// Detect conflicts between local and remote sources
  List<BookSourceSyncConflict> _detectConflicts(
    BookSourceSync localSync,
    BookSourceSync remoteSync,
  ) {
    final conflicts = <BookSourceSyncConflict>[];
    final localMap = localSync.sourcesByUrl;
    final remoteMap = remoteSync.sourcesByUrl;

    final allUrls = {...localMap.keys, ...remoteMap.keys};

    for (final url in allUrls) {
      final local = localMap[url];
      final remote = remoteMap[url];

      if (local == null) {
        // Remote only
        conflicts.add(
          BookSourceSyncConflict(
            sourceUrl: url,
            remoteSource: remote,
            conflictType: SourceConflictType.remoteOnly,
          ),
        );
      } else if (remote == null) {
        // Local only
        conflicts.add(
          BookSourceSyncConflict(
            sourceUrl: url,
            localSource: local,
            conflictType: SourceConflictType.localOnly,
          ),
        );
      } else if (local.lastUpdateTime != remote.lastUpdateTime) {
        // Both modified
        conflicts.add(
          BookSourceSyncConflict(
            sourceUrl: url,
            localSource: local,
            remoteSource: remote,
            conflictType: SourceConflictType.bothModified,
          ),
        );
      }
    }

    return conflicts;
  }

  /// Resolve conflicts using the given resolution strategy
  List<BookSourceSyncConflict> _resolveConflicts(
    List<BookSourceSyncConflict> conflicts,
    SourceConflictResolution defaultResolution,
  ) {
    return conflicts.map((conflict) {
      return conflict.copyWith(resolution: defaultResolution);
    }).toList();
  }

  /// Apply resolved sources to local database
  Future<void> _applyResolvedSources(
    List<BookSourceSyncConflict> resolved,
  ) async {
    final sourcesToSave = <BookSource>[];

    for (final conflict in resolved) {
      final source = conflict.resolvedSource;
      if (source != null) {
        sourcesToSave.add(source);
      }
    }

    if (sourcesToSave.isNotEmpty) {
      await _repository.insertOrUpdateBookSources(sourcesToSave);
    }
  }

  /// Merge sources without conflicts
  Future<void> _mergeSources(
    List<BookSource> localSources,
    List<BookSource> remoteSources,
  ) async {
    final localMap = {for (var s in localSources) s.bookSourceUrl: s};
    final remoteMap = {for (var s in remoteSources) s.bookSourceUrl: s};

    final sourcesToSave = <BookSource>[];

    // Add or update from remote
    for (final remote in remoteSources) {
      final local = localMap[remote.bookSourceUrl];
      if (local == null || remote.lastUpdateTime > local.lastUpdateTime) {
        sourcesToSave.add(remote);
      }
    }

    // Add local-only sources
    for (final local in localSources) {
      if (!remoteMap.containsKey(local.bookSourceUrl)) {
        sourcesToSave.add(local);
      }
    }

    if (sourcesToSave.isNotEmpty) {
      await _repository.insertOrUpdateBookSources(sourcesToSave);
    }
  }

  /// Create backup of current sources
  Future<void> _createBackup() async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final backupFileName = 'book_sources_$timestamp.json';
      final backupPath = '$_backupPath/$backupFileName';

      final data = await exportBookSources();
      await _webDavService.upload(backupPath, data);

      AppLogger.instance.info('Book sources backup created: $backupFileName');
    } catch (e) {
      AppLogger.instance.warning('Failed to create book sources backup: $e');
      // Don't throw, backup is optional
    }
  }

  /// List available backups
  Future<List<String>> listBackups() async {
    if (!_webDavService.isConfigured) {
      return [];
    }

    try {
      final files = await _webDavService.listFiles(_backupPath);
      return files
          .where((f) => f.startsWith('book_sources_') && f.endsWith('.json'))
          .toList()
        ..sort((a, b) => b.compareTo(a)); // Newest first
    } catch (e) {
      AppLogger.instance.error('Failed to list book source backups: $e');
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
      final sync = await importBookSources(data);

      await _repository.insertOrUpdateBookSources(sync.bookSources);
      AppLogger.instance.info('Book sources restored from: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to restore book sources: $e');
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
      AppLogger.instance.info('Book source backup deleted: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to delete book source backup: $e');
      rethrow;
    }
  }
}
