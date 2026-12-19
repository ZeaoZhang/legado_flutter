import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/services/sync/incremental_sync_service.dart';
import 'package:legado_ios/services/sync/conflict_resolution_service.dart';
import 'package:legado_ios/services/sync/sync_log_service.dart';
import 'package:legado_ios/services/sync/sync_queue_service.dart';

import 'package:legado_ios/services/sync/sync_manager_interface.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';

/// Main manager for WebDAV synchronization with enhanced features
class WebDavSyncManager implements SyncManager {
  static const String _autoSyncEnabledKey = 'auto_sync_enabled';
  static const String _autoSyncIntervalKey = 'auto_sync_interval_minutes';
  static const String _defaultConflictResolutionKey =
      'default_conflict_resolution';
  static const String _syncOnlyOnWifiKey = 'sync_only_on_wifi';

  /// Return stored legacy preferences, without injecting legacy defaults.
  static Future<Map<String, Object>> loadLegacyPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final resolution = prefs.getString(_defaultConflictResolutionKey);
    return {
      if (prefs.getBool(_autoSyncEnabledKey) case final bool enabled)
        'autoSyncEnabled': enabled,
      if (prefs.getInt(_autoSyncIntervalKey) case final int interval)
        'autoSyncInterval': interval.clamp(5, 1440).toInt(),
      if (prefs.getBool(_syncOnlyOnWifiKey) case final bool wifiOnly)
        'syncOnlyOnWifi': wifiOnly,
      for (final value in ConflictResolution.values)
        if (value.name == resolution) 'defaultConflictResolution': value.index,
    };
  }

  /// Recover a saved session before callers take the sync lease.
  static Future<String?> recoverConnection(WebDavService service) async {
    if (!service.isConfigured) await service.init();
    if (service.isConfigured) return null;
    return service.hasSavedAccount
        ? 'WebDAV 服务器暂不可用，请检查网络后重试'
        : 'WebDAV 服务器未配置，请先完成配置';
  }

  final WebDavService _webDavService;
  late final IncrementalSyncService _incrementalSync;
  final ConflictResolutionService _conflictService;
  final SyncLogService _logService;
  final SyncQueueService _queueService;

  late SharedPreferences _prefs;

  Future<void> Function()? autoSyncRunner;
  StreamSubscription<SyncConflict>? _conflicts;
  bool _disposed = false;
  bool _cancelled = false;
  int _requestGeneration = 0;

  // Sync state
  bool _isSyncing = false;

  // Stream controllers
  final _syncStateController = StreamController<SyncState>.broadcast();

  Future<void>? _initFuture;

  WebDavSyncManager({
    WebDavService? webDavService,
    IncrementalSyncService? incrementalSync,
    ConflictResolutionService? conflictService,
    SyncLogService? logService,
    SyncQueueService? queueService,
  }) : _webDavService = webDavService ?? WebDavService(),
       _conflictService = conflictService ?? ConflictResolutionService(),
       _logService = logService ?? SyncLogService(),
       _queueService = queueService ?? SyncQueueService() {
    _incrementalSync =
        incrementalSync ??
        IncrementalSyncService(
          webDavService: _webDavService,
          conflictService: _conflictService,
          logService: _logService,
        );
  }

  /// Stream of sync state changes
  @override
  Stream<SyncState> get syncStateStream => _syncStateController.stream;

  /// Check if currently syncing
  bool get isSyncing => _isSyncing;

  /// Initialize the manager
  @override
  Future<void> init() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();

    await _webDavService.init();
    await _incrementalSync.init();
    await _logService.init();

    if (_disposed) return;
    _conflicts = _conflictService.conflictStream.listen((conflict) {
      _emit(SyncState.conflict(conflict));
    });
  }

  @override
  Future<void> uploadFile(File file, String remotePath) async {
    await _webDavService.uploadFile(file, remotePath);
  }

  @override
  Future<File?> downloadFile(String remotePath, String localPath) async {
    final file = File(localPath);
    await _webDavService.downloadFile(remotePath, file);
    return file;
  }

  @override
  Future<List<String>> listFiles(String remotePath) async {
    final files = await _webDavService.listDirectory(remotePath);
    return files.map((e) => e.path).toList();
  }

  /// Get auto sync enabled status
  bool get isAutoSyncEnabled => _prefs.getBool(_autoSyncEnabledKey) ?? false;

  /// Set auto sync enabled
  Future<void> setAutoSyncEnabled(bool enabled) async {
    await _prefs.setBool(_autoSyncEnabledKey, enabled);
  }

  /// Get auto sync interval (minutes)
  int get autoSyncInterval => _prefs.getInt(_autoSyncIntervalKey) ?? 30;

  /// Set auto sync interval
  Future<void> setAutoSyncInterval(int minutes) async {
    await _prefs.setInt(_autoSyncIntervalKey, minutes);
  }

  /// Get default conflict resolution strategy
  ConflictResolution get defaultConflictResolution {
    final value = _prefs.getString(_defaultConflictResolutionKey);
    return ConflictResolution.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ConflictResolution.askUser,
    );
  }

  /// Set default conflict resolution strategy
  Future<void> setDefaultConflictResolution(
    ConflictResolution resolution,
  ) async {
    await _prefs.setString(_defaultConflictResolutionKey, resolution.name);
  }

  /// Get sync only on WiFi setting
  bool get syncOnlyOnWifi => _prefs.getBool(_syncOnlyOnWifiKey) ?? true;

  /// Get auto backup enabled status
  bool get isAutoBackupEnabled =>
      _prefs.getBool('auto_backup_enabled') ?? false;

  /// Set auto backup enabled
  Future<void> setAutoBackupEnabled(bool enabled) async {
    await _prefs.setBool('auto_backup_enabled', enabled);
  }

  /// Set sync only on WiFi
  Future<void> setSyncOnlyOnWifi(bool enabled) async {
    await _prefs.setBool(_syncOnlyOnWifiKey, enabled);
  }

  @override
  Future<void> performAutoSync() async {
    final run = autoSyncRunner;
    if (run != null) await run();
  }

  void _emit(SyncState state) {
    if (!_disposed) _syncStateController.add(state);
  }

  void _begin(String message) {
    if (_disposed || !SyncRunGate.tryAcquire()) {
      throw StateError('已有同步正在进行');
    }
    _isSyncing = true;
    _cancelled = false;
    _emit(SyncState.syncing(message));
  }

  void _finish() {
    _isSyncing = false;
    SyncRunGate.release();
    if (_cancelled) _emit(SyncState.error('同步已取消'));
  }

  /// Perform manual sync
  Future<SyncResult> performManualSync({
    required File localFile,
    required String remotePath,
    SyncDirection direction = SyncDirection.bidirectional,
  }) async {
    if (!_disposed && !_webDavService.isConfigured) {
      final generation = _requestGeneration;
      final error = await recoverConnection(_webDavService);
      if (_disposed || generation != _requestGeneration) {
        return SyncResult(success: false, error: '同步已取消', durationMs: 0);
      }
      if (!_webDavService.isConfigured) {
        return SyncResult(success: false, error: error, durationMs: 0);
      }
    }
    _begin('手动同步中…');

    try {
      final result = await _incrementalSync.performIncrementalSync(
        remotePath: remotePath,
        localFile: localFile,
        direction: direction,
        defaultResolution: defaultConflictResolution,
      );

      if (!_cancelled) {
        _emit(
          result.success
              ? SyncState.success('同步成功')
              : SyncState.error(result.error ?? '同步失败'),
        );
      }

      return result;
    } catch (e) {
      if (!_cancelled) _emit(SyncState.error(e.toString()));
      rethrow;
    } finally {
      _finish();
    }
  }

  /// Perform batch sync
  Future<BatchSyncResult> performBatchSync({
    required Map<String, File> files,
    SyncDirection direction = SyncDirection.bidirectional,
    void Function(int current, int total)? onProgress,
  }) async {
    if (!_disposed && !_webDavService.isConfigured) {
      final generation = _requestGeneration;
      final error = await recoverConnection(_webDavService);
      if (_disposed || generation != _requestGeneration) {
        throw StateError('同步已取消');
      }
      if (!_webDavService.isConfigured) {
        throw StateError(error ?? 'WebDAV 服务器暂不可用，请重试');
      }
    }
    _begin('批量同步中…');

    try {
      final result = await _incrementalSync.performBatchSync(
        files: files,
        direction: direction,
        defaultResolution: defaultConflictResolution,
        onProgress: (current, total) {
          if (_cancelled || _disposed) return;
          _emit(SyncState.syncing('同步中 $current/$total'));
          onProgress?.call(current, total);
        },
      );
      if (_cancelled) return result;

      if (result.success) {
        _emit(
          SyncState.success(
            '同步完成: ${result.successCount}/${result.totalFiles}',
          ),
        );
      } else {
        _emit(
          SyncState.error(
            '同步部分失败: ${result.successCount}成功, ${result.failCount}失败',
          ),
        );
      }

      return result;
    } catch (e) {
      if (!_cancelled) _emit(SyncState.error(e.toString()));
      rethrow;
    } finally {
      _finish();
    }
  }

  /// Add sync task to queue
  Future<String> addSyncTask({
    required String remotePath,
    required File localFile,
    SyncDirection direction = SyncDirection.bidirectional,
    SyncPriority priority = SyncPriority.normal,
  }) async {
    return await _queueService.addTask(
      remotePath: remotePath,
      localFile: localFile,
      direction: direction,
      defaultResolution: defaultConflictResolution,
      priority: priority,
    );
  }

  /// Resolve conflict
  Future<void> resolveConflict(
    String conflictId,
    ConflictResolution resolution,
  ) async {
    _conflictService.provideResolution(conflictId, resolution);
  }

  /// Get sync statistics
  SyncStatistics getStatistics({DateTime? since}) {
    return _logService.getStatistics(since: since);
  }

  /// Get recent sync logs
  List<SyncLogEntry> getRecentLogs({int limit = 50}) {
    return _logService.getRecentLogs(limit: limit);
  }

  /// Get pending conflicts
  List<SyncConflict> getPendingConflicts() {
    return _conflictService.pendingConflicts;
  }

  /// Clear sync cache
  Future<void> clearCache() async {
    await _incrementalSync.clearCache();
  }

  /// Clear sync logs
  Future<void> clearLogs({int? daysToKeep}) async {
    if (daysToKeep != null) {
      await _logService.clearOldLogs(daysToKeep: daysToKeep);
    } else {
      await _logService.clearAllLogs();
    }
  }

  /// Test WebDAV connection
  Future<bool> testConnection() async {
    return await _webDavService.testConnection();
  }

  /// Dispose resources

  /// Cancel ongoing sync operation
  @override
  void cancelSync() {
    _requestGeneration++;
    if (_isSyncing) {
      _cancelled = true;
      _incrementalSync.cancelSync();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    autoSyncRunner = null;
    cancelSync();
    _conflicts?.cancel();
    _syncStateController.close();
    _conflictService.dispose();
    _queueService.dispose();
  }

  /// Access to services
  WebDavService get webDavService => _webDavService;
  IncrementalSyncService get incrementalSync => _incrementalSync;
  ConflictResolutionService get conflictService => _conflictService;
  SyncLogService get logService => _logService;
  SyncQueueService get queueService => _queueService;
}
