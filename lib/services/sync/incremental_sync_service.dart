import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/models/sync/sync_metadata.dart';
import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/services/sync/conflict_resolution_service.dart';
import 'package:legado_ios/services/sync/sync_log_service.dart';

/// Service for incremental synchronization with hash-based change detection
class IncrementalSyncService {
  static const String _metadataCacheKey = 'sync_metadata_cache';
  static const String _lastSyncKey = 'last_sync_timestamp';

  final WebDavService _webDavService;
  final ConflictResolutionService _conflictService;
  final SyncLogService _logService;
  late SharedPreferences _prefs;

  // Cache for file metadata
  final Map<String, SyncMetadata> _metadataCache = {};

  // Track active sync operations
  bool _isSyncing = false;
  bool _shouldCancel = false;

  IncrementalSyncService({
    WebDavService? webDavService,
    ConflictResolutionService? conflictService,
    SyncLogService? logService,
  }) : _webDavService = webDavService ?? WebDavService(),
       _conflictService = conflictService ?? ConflictResolutionService(),
       _logService = logService ?? SyncLogService();

  /// Initialize the service
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    await _loadMetadataCache();
    await _logService.init();
  }

  /// Check if currently syncing
  bool get isSyncing => _isSyncing;

  /// Get last sync timestamp
  DateTime? get lastSyncTime {
    final timestamp = _prefs.getInt(_lastSyncKey);
    return timestamp != null
        ? DateTime.fromMillisecondsSinceEpoch(timestamp)
        : null;
  }

  /// Calculate file hash (MD5)
  Future<String> calculateFileHash(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final digest = md5.convert(bytes);
      return digest.toString();
    } catch (e) {
      AppLogger.instance.error('Failed to calculate file hash: $e');
      rethrow;
    }
  }

  /// Calculate hash for byte data
  String calculateDataHash(Uint8List data) {
    final digest = md5.convert(data);
    return digest.toString();
  }

  /// Perform incremental sync
  Future<SyncResult> performIncrementalSync({
    required String remotePath,
    required File localFile,
    SyncDirection direction = SyncDirection.bidirectional,
    ConflictResolution defaultResolution = ConflictResolution.askUser,
  }) async {
    if (_isSyncing) throw StateError('已有同步正在进行');
    _isSyncing = true;
    _shouldCancel = false;
    try {
      return await _syncFile(
        remotePath: remotePath,
        localFile: localFile,
        direction: direction,
        defaultResolution: defaultResolution,
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<SyncResult> _syncFile({
    required String remotePath,
    required File localFile,
    required SyncDirection direction,
    required ConflictResolution defaultResolution,
  }) async {
    final startTime = DateTime.now();
    final logId = await _logService.logSyncStart(
      remotePath: remotePath,
      direction: direction,
      strategy: SyncStrategy.incremental,
    );

    try {
      // Check if WebDAV is configured
      if (!_webDavService.isConfigured) {
        throw Exception('WebDAV not configured');
      }

      // Calculate local file hash
      final localHash = await calculateFileHash(localFile);
      final localModified = await localFile.lastModified();
      final localSize = await localFile.length();

      // Get or create metadata
      final metadata =
          _metadataCache[remotePath] ??
          SyncMetadata(
            remotePath: remotePath,
            localPath: localFile.path,
            fileHash: '',
            fileSize: 0,
            lastModified: DateTime.now(),
          );

      // Check if file exists on remote
      final remoteExists = await _webDavService.fileExists(remotePath);
      _checkCancelled();

      SyncMetadata? updatedMetadata;
      SyncConflict? conflict;

      if (direction == SyncDirection.upload ||
          direction == SyncDirection.bidirectional) {
        final created =
            !remoteExists &&
            await _webDavService.createFileIfAbsent(
              localFile,
              remotePath,
              checkCancelled: _checkCancelled,
            );
        _checkCancelled();
        if (created) {
          updatedMetadata = metadata.copyWith(
            fileHash: localHash,
            fileSize: localSize,
            lastModified: localModified,
            lastSynced: DateTime.now(),
            status: SyncStatus.synced,
          );
        } else if (!remoteExists || metadata.needsSync(localHash)) {
          // File changed, check for conflicts
          final tempFile = File('${localFile.path}.tmp');
          await _webDavService.downloadFile(remotePath, tempFile);
          final remoteData = await tempFile.readAsBytes();
          await tempFile.delete();
          _checkCancelled();
          final remoteHash = calculateDataHash(remoteData);

          if (localHash != remoteHash &&
              (!remoteExists ||
                  metadata.fileHash.isEmpty ||
                  (metadata.fileHash != remoteHash &&
                      metadata.fileHash != localHash))) {
            // Conflict detected - both versions changed
            conflict = SyncConflict.fromMetadata(
              remotePath: remotePath,
              localPath: localFile.path,
              type: ConflictType.modifiedBoth,
              localHash: localHash,
              remoteHash: remoteHash,
              localModified: localModified,
              remoteModified: DateTime.now(),
              localSize: localSize,
              remoteSize: remoteData.length,
            );

            // Try to resolve conflict
            final resolution = await _conflictService.resolveConflict(
              conflict,
              defaultResolution,
            );
            _checkCancelled();

            if (resolution == ConflictResolution.useLocal) {
              await _uploadFile(remotePath, localFile);
              updatedMetadata = metadata.copyWith(
                fileHash: localHash,
                fileSize: localSize,
                lastModified: localModified,
                lastSynced: DateTime.now(),
                status: SyncStatus.synced,
              );
            } else if (resolution == ConflictResolution.useRemote) {
              await localFile.writeAsBytes(remoteData);
              updatedMetadata = metadata.copyWith(
                fileHash: remoteHash,
                fileSize: remoteData.length,
                lastModified: DateTime.now(),
                lastSynced: DateTime.now(),
                status: SyncStatus.synced,
              );
            } else if (resolution == ConflictResolution.keepBoth) {
              // Upload with different name
              final newPath = _getConflictPath(remotePath);
              await _uploadFile(newPath, localFile);
              updatedMetadata = metadata.copyWith(status: SyncStatus.conflict);
            } else {
              throw StateError('无法合并文件冲突，请选择本地、远程或保留两者');
            }
          } else if (localHash != remoteHash) {
            // Only local changed, safe to upload
            await _uploadFile(remotePath, localFile);
            updatedMetadata = metadata.copyWith(
              fileHash: localHash,
              fileSize: localSize,
              lastModified: localModified,
              lastSynced: DateTime.now(),
              status: SyncStatus.synced,
            );
          } else {
            // Files are the same
            updatedMetadata = metadata.copyWith(
              status: SyncStatus.synced,
              lastSynced: DateTime.now(),
            );
          }
        } else {
          // No changes needed
          updatedMetadata = metadata.copyWith(
            status: SyncStatus.synced,
            lastSynced: DateTime.now(),
          );
        }
      } else if (direction == SyncDirection.download) {
        if (remoteExists) {
          final tempFile = File('${localFile.path}.tmp');
          await _webDavService.downloadFile(remotePath, tempFile);
          final remoteData = await tempFile.readAsBytes();
          await tempFile.delete();
          _checkCancelled();
          final remoteHash = calculateDataHash(remoteData);

          if (metadata.needsSync(remoteHash)) {
            await localFile.writeAsBytes(remoteData);
            updatedMetadata = metadata.copyWith(
              fileHash: remoteHash,
              fileSize: remoteData.length,
              lastModified: DateTime.now(),
              lastSynced: DateTime.now(),
              status: SyncStatus.synced,
            );
          }
        } else {
          throw StateError('远程文件不存在：$remotePath');
        }
      }
      _checkCancelled();

      // Update metadata cache
      if (updatedMetadata != null) {
        _metadataCache[remotePath] = updatedMetadata;
        await _saveMetadataCache();
      }

      // Update last sync time
      await _prefs.setInt(_lastSyncKey, DateTime.now().millisecondsSinceEpoch);

      final duration = DateTime.now().difference(startTime);
      await _logService.logSyncComplete(
        logId: logId,
        success: true,
        durationMs: duration.inMilliseconds,
        fileSize: localSize,
      );

      return SyncResult(
        success: true,
        metadata: updatedMetadata,
        conflict: conflict,
        durationMs: duration.inMilliseconds,
      );
    } catch (e) {
      AppLogger.instance.error('Incremental sync failed: $e');
      final duration = DateTime.now().difference(startTime);
      await _logService.logSyncComplete(
        logId: logId,
        success: false,
        error: e.toString(),
        durationMs: duration.inMilliseconds,
      );
      return SyncResult(
        success: false,
        error: e.toString(),
        durationMs: duration.inMilliseconds,
      );
    }
  }

  /// Perform batch incremental sync for multiple files
  Future<BatchSyncResult> performBatchSync({
    required Map<String, File> files,
    SyncDirection direction = SyncDirection.bidirectional,
    ConflictResolution defaultResolution = ConflictResolution.askUser,
    void Function(int current, int total)? onProgress,
  }) async {
    if (_isSyncing) {
      throw Exception('Sync already in progress');
    }

    _isSyncing = true;
    _shouldCancel = false;

    final startTime = DateTime.now();
    final results = <String, SyncResult>{};
    final conflicts = <SyncConflict>[];
    int successCount = 0;
    int failCount = 0;

    try {
      int current = 0;
      for (final entry in files.entries) {
        if (_shouldCancel) {
          AppLogger.instance.info('Batch sync cancelled');
          break;
        }

        current++;
        onProgress?.call(current, files.length);

        try {
          final result = await _syncFile(
            remotePath: entry.key,
            localFile: entry.value,
            direction: direction,
            defaultResolution: defaultResolution,
          );

          results[entry.key] = result;

          if (result.success) {
            successCount++;
          } else {
            failCount++;
          }

          if (result.conflict != null) {
            conflicts.add(result.conflict!);
          }
        } catch (e) {
          AppLogger.instance.error('Failed to sync ${entry.key}: $e');
          results[entry.key] = SyncResult(
            success: false,
            error: e.toString(),
            durationMs: 0,
          );
          failCount++;
        }
      }

      final duration = DateTime.now().difference(startTime);
      return BatchSyncResult(
        success: !_shouldCancel && failCount == 0,
        results: results,
        conflicts: conflicts,
        totalFiles: files.length,
        successCount: successCount,
        failCount: failCount,
        durationMs: duration.inMilliseconds,
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// Upload file with retry logic
  Future<void> _uploadFile(
    String remotePath,
    File localFile, {
    int maxRetries = 3,
  }) async {
    int retries = 0;
    while (retries < maxRetries) {
      _checkCancelled();
      try {
        // Upload using the correct method signature: uploadFile(File, remotePath)
        await _webDavService.uploadFile(localFile, remotePath);
        return;
      } catch (e) {
        retries++;
        if (retries >= maxRetries) {
          rethrow;
        }
        // Exponential backoff
        await Future.delayed(Duration(seconds: retries * 2));
      }
    }
  }

  /// Get conflict file path (adds suffix)
  String _getConflictPath(String originalPath) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final ext = originalPath.split('.').last;
    final basePath = originalPath.substring(0, originalPath.lastIndexOf('.'));
    return '${basePath}_conflict_$timestamp.$ext';
  }

  /// Load metadata cache from preferences
  Future<void> _loadMetadataCache() async {
    try {
      final cacheJson = _prefs.getString(_metadataCacheKey);
      if (cacheJson != null) {
        final Map<String, dynamic> cache = jsonDecode(cacheJson);
        _metadataCache.clear();
        cache.forEach((key, value) {
          _metadataCache[key] = SyncMetadata.fromJson(value);
        });
      }
    } catch (e) {
      AppLogger.instance.error('Failed to load metadata cache: $e');
    }
  }

  /// Save metadata cache to preferences
  Future<void> _saveMetadataCache() async {
    try {
      final cache = <String, dynamic>{};
      _metadataCache.forEach((key, value) {
        cache[key] = value.toJson();
      });
      await _prefs.setString(_metadataCacheKey, jsonEncode(cache));
    } catch (e) {
      AppLogger.instance.error('Failed to save metadata cache: $e');
    }
  }

  /// Clear metadata cache
  Future<void> clearCache() async {
    _metadataCache.clear();
    await _prefs.remove(_metadataCacheKey);
    await _prefs.remove(_lastSyncKey);
  }

  /// Cancel ongoing sync
  void _checkCancelled() {
    if (_shouldCancel) throw StateError('同步已取消');
  }

  void cancelSync() {
    _shouldCancel = true;
    _conflictService.clearPendingConflicts();
  }

  /// Get metadata for a file
  SyncMetadata? getMetadata(String remotePath) {
    return _metadataCache[remotePath];
  }

  /// Get all metadata
  Map<String, SyncMetadata> getAllMetadata() {
    return Map.unmodifiable(_metadataCache);
  }

  /// Update metadata for a file
  void updateMetadata(String remotePath, SyncMetadata metadata) {
    _metadataCache[remotePath] = metadata;
    _saveMetadataCache();
  }
}

/// Result of a single sync operation
class SyncResult {
  final bool success;
  final SyncMetadata? metadata;
  final SyncConflict? conflict;
  final String? error;
  final int durationMs;

  SyncResult({
    required this.success,
    this.metadata,
    this.conflict,
    this.error,
    required this.durationMs,
  });
}

/// Result of a batch sync operation
class BatchSyncResult {
  final bool success;
  final Map<String, SyncResult> results;
  final List<SyncConflict> conflicts;
  final int totalFiles;
  final int successCount;
  final int failCount;
  final int durationMs;

  BatchSyncResult({
    required this.success,
    required this.results,
    required this.conflicts,
    required this.totalFiles,
    required this.successCount,
    required this.failCount,
    required this.durationMs,
  });

  /// Check if there are any conflicts
  bool get hasConflicts => conflicts.isNotEmpty;

  /// Get success rate
  double get successRate => totalFiles > 0 ? successCount / totalFiles : 0.0;
}
