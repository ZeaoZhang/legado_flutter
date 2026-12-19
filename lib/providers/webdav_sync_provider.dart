import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';

import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/sync/database_snapshot_sync.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';
import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/services/sync/webdav_sync_manager.dart';
import 'package:legado_ios/services/sync/sync_log_service.dart';

/// Provider for WebDAV synchronization state management
class WebDavSyncProvider with ChangeNotifier {
  final WebDavSyncManager _syncManager;
  final BackupService _backup;
  final SyncProvider _dataSync;
  late final Future<void> _ready;
  bool _disposed = false;
  bool _snapshotActive = false;
  bool _snapshotCancelled = false;
  int _snapshotRequestGeneration = 0;
  bool _backupEnabled = false;
  Completer<ConflictResolution>? _snapshotChoice;
  String? _snapshotConflictId;

  // Sync state
  bool _isSyncing = false;
  String? _syncMessage;
  double? _syncProgress;
  String? _currentFile;
  int? _filesProcessed;
  int? _totalFiles;
  bool _lastSyncSuccess = false;
  DateTime? _lastSyncTime;

  // Cached data
  SyncStatistics? _statistics;
  List<SyncLogEntry> _allLogs = [];
  List<SyncLogEntry> _recentLogs = [];
  List<SyncConflict> _pendingConflicts = [];

  // Stream subscriptions
  StreamSubscription? _syncStateSubscription;
  StreamSubscription? _conflictSubscription;

  WebDavSyncProvider({
    required SyncProvider dataSync,
    WebDavSyncManager? syncManager,
    BackupService? backupService,
  }) : _dataSync = dataSync,
       _syncManager =
           syncManager ??
           WebDavSyncManager(
             webDavService: dataSync.webDavService,
             logService: dataSync.logService,
           ),
       _backup = backupService ?? BackupService() {
    _dataSync.addListener(_onDataSyncChanged);
    _ready = _init();
  }

  void _onDataSyncChanged() {
    if (_statistics != null) {
      _statistics = _syncManager.getStatistics();
      _allLogs = _syncManager.logService.getAllLogs();
      _recentLogs = _syncManager.getRecentLogs(limit: 50);
    }
    notifyListeners();
  }

  static const String _remoteDatabasePath =
      '${AppConstants.backupPath}/${AppConstants.databaseName}';

  // Getters
  bool get isSyncing => _isSyncing || _dataSync.syncBusy;
  String? get syncMessage =>
      _dataSync.syncBusy ? _dataSync.syncMessage : _syncMessage;
  double? get syncProgress =>
      _dataSync.syncBusy ? _dataSync.syncProgress : _syncProgress;
  String? get currentFile => _currentFile;
  int? get filesProcessed => _filesProcessed;
  int? get totalFiles => _totalFiles;
  bool get lastSyncSuccess => _lastSyncSuccess;
  DateTime? get lastSyncTime => _lastSyncTime;
  SyncStatistics? get statistics => _statistics;
  List<SyncLogEntry> get allLogs => _allLogs;
  List<SyncLogEntry> get recentLogs => _recentLogs;
  List<SyncConflict> get pendingConflicts => _pendingConflicts;
  bool get hasPendingConflicts => _pendingConflicts.isNotEmpty;

  // Settings
  bool get isAutoSyncEnabled => _dataSync.autoSyncEnabled;
  int get autoSyncInterval => _dataSync.autoSyncInterval;
  ConflictResolution get defaultConflictResolution =>
      _dataSync.defaultConflictResolution;
  bool get syncOnlyOnWifi => _dataSync.syncOnlyOnWifi;
  DateTime? get lastAutoSync => _dataSync.lastAutoSync;

  // Auto Backup
  bool get isAutoBackupEnabled => _backupEnabled;

  Future<void> setAutoBackupEnabled(bool enabled) async {
    await _ready;
    await _syncManager.setAutoBackupEnabled(enabled);
    _backupEnabled = enabled;
    notifyListeners();
  }

  Future<void> _init() async {
    await _syncManager.init();
    if (_disposed) return;
    _backupEnabled = _syncManager.isAutoBackupEnabled;

    // Listen to sync state changes
    _syncStateSubscription = _syncManager.syncStateStream.listen((state) {
      if (_snapshotActive) return;
      // Use if-else instead of switch to avoid enum constant issues
      if (state.type == SyncStateType.idle) {
        _isSyncing = false;
        _syncMessage = null;
        _syncProgress = null;
      } else if (state.type == SyncStateType.syncing) {
        _isSyncing = true;
        _syncMessage = state.message;
      } else if (state.type == SyncStateType.success ||
          state.type == SyncStateType.completed) {
        _isSyncing = false;
        _lastSyncSuccess = true;
        _lastSyncTime = DateTime.now();
        _syncMessage = state.message;
        _pendingConflicts.clear();
      } else if (state.type == SyncStateType.error ||
          state.type == SyncStateType.failed) {
        _isSyncing = false;
        _lastSyncSuccess = false;
        _syncMessage = state.message;
        _pendingConflicts.clear();
      } else if (state.type == SyncStateType.conflict) {
        if (state.conflict != null) {
          _addConflict(state.conflict!);
        }
      }
      notifyListeners();
    });

    // Listen to conflicts
    _conflictSubscription = _syncManager.conflictService.conflictStream.listen((
      conflict,
    ) {
      _addConflict(conflict);
      notifyListeners();
    });

    // Load initial data
    _statistics = _syncManager.getStatistics();
    _allLogs = _syncManager.logService.getAllLogs();
    _recentLogs = _syncManager.getRecentLogs(limit: 50);
    _loadConflicts();
  }

  void _addConflict(SyncConflict conflict) {
    if (!_pendingConflicts.any((c) => c.id == conflict.id)) {
      _pendingConflicts.add(conflict);
    }
  }

  /// Load sync statistics
  Future<void> loadStatistics() async {
    await _ready;
    _statistics = _syncManager.getStatistics();
    notifyListeners();
  }

  /// Load sync logs
  Future<void> loadLogs() async {
    await _ready;
    _allLogs = _syncManager.logService.getAllLogs();
    _recentLogs = _syncManager.getRecentLogs(limit: 50);
    notifyListeners();
  }

  /// Load pending conflicts
  void _loadConflicts() {
    _pendingConflicts = _syncManager.getPendingConflicts().toList();
    notifyListeners();
  }

  /// Set auto sync enabled
  Future<void> setAutoSyncEnabled(bool enabled) async {
    await _dataSync.setAutoSyncEnabled(enabled);
  }

  /// Set auto sync interval
  Future<void> setAutoSyncInterval(int minutes) async {
    await _dataSync.setAutoSyncInterval(minutes);
  }

  /// Set default conflict resolution
  Future<void> setDefaultConflictResolution(
    ConflictResolution resolution,
  ) async {
    await _dataSync.setDefaultConflictResolution(resolution);
  }

  /// Set sync only on WiFi
  Future<void> setSyncOnlyOnWifi(bool enabled) async {
    await _dataSync.setSyncOnlyOnWifi(enabled);
  }

  /// Perform manual sync
  Future<void> performManualSync({
    required File localFile,
    required String remotePath,
    SyncDirection direction = SyncDirection.bidirectional,
  }) async {
    await _ready;
    try {
      final result = await _syncManager.performManualSync(
        localFile: localFile,
        remotePath: remotePath,
        direction: direction,
      );
      await loadStatistics();
      await loadLogs();
      if (!result.success) throw StateError(result.error ?? '同步失败');
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _syncDatabase(SyncDirection direction) async {
    final generation = _snapshotRequestGeneration;
    void checkRequest() {
      if (_disposed || generation != _snapshotRequestGeneration) {
        throw StateError('同步已取消');
      }
    }

    await _ready;
    checkRequest();
    final service = _syncManager.webDavService;
    if (!service.isConfigured) {
      final unavailable = await WebDavSyncManager.recoverConnection(service);
      checkRequest();
      if (!service.isConfigured) {
        _lastSyncSuccess = false;
        _syncMessage = unavailable ?? 'WebDAV 服务器暂不可用，请重试';
        notifyListeners();
        throw StateError(_syncMessage!);
      }
    }
    if (!SyncRunGate.tryAcquire()) throw StateError('已有同步正在进行');
    _snapshotActive = _isSyncing = true;
    _snapshotCancelled = false;
    _syncMessage = '正在同步数据库快照…';
    _syncProgress = null;
    _currentFile = _remoteDatabasePath;
    _filesProcessed = 0;
    _totalFiles = 1;
    notifyListeners();
    String? logId;
    String? failure;
    final elapsed = Stopwatch()..start();
    try {
      logId = await _syncManager.logService.logSyncStart(
        remotePath: _remoteDatabasePath,
        direction: direction,
        strategy: SyncStrategy.full,
      );
      _checkSnapshotCancelled();
      final changed =
          await DatabaseSnapshotSync(
            _syncManager.webDavService,
            _backup,
          ).transfer(
            remotePath: _remoteDatabasePath,
            direction: direction,
            checkCancelled: _checkSnapshotCancelled,
            resolve: _resolveSnapshot,
          );
      // A completed restore cannot be cancelled retroactively; consumers must
      // still refresh their data from the newly activated database.
      if (direction != SyncDirection.download) _checkSnapshotCancelled();
      _lastSyncSuccess = true;
      _lastSyncTime = DateTime.now();
      _syncMessage = changed ? '数据库快照同步完成' : '本地和远程快照一致';
      _syncProgress = 1;
      _filesProcessed = changed ? 1 : 0;
    } catch (e) {
      failure = _snapshotCancelled ? '同步已取消' : e.toString();
      _syncMessage = failure;
      _lastSyncSuccess = false;
      if (!_snapshotCancelled) rethrow;
    } finally {
      try {
        if (logId != null) {
          await _syncManager.logService.logSyncComplete(
            logId: logId,
            success: failure == null,
            error: failure,
            durationMs: elapsed.elapsedMilliseconds,
            filesCount: _filesProcessed,
          );
        }
        await loadStatistics();
        await loadLogs();
      } finally {
        _snapshotActive = _isSyncing = false;
        SyncRunGate.release();
        notifyListeners();
      }
    }
  }

  void _checkSnapshotCancelled() {
    if (_snapshotCancelled || _disposed) throw StateError('同步已取消');
  }

  Future<ConflictResolution> _resolveSnapshot(SyncConflict conflict) async {
    // Record-level sync preferences must never select a database replacement.
    _checkSnapshotCancelled();
    final choice = _snapshotChoice = Completer<ConflictResolution>();
    _snapshotConflictId = conflict.id;
    _addConflict(conflict);
    notifyListeners();
    try {
      return await choice.future.timeout(const Duration(minutes: 5));
    } on TimeoutException {
      throw StateError('等待冲突处理超时，未替换任何快照');
    } finally {
      _snapshotChoice = null;
      _snapshotConflictId = null;
      _pendingConflicts.removeWhere((item) => item.id == conflict.id);
      notifyListeners();
    }
  }

  Future<void> uploadAllData() async {
    await _syncDatabase(SyncDirection.upload);
  }

  Future<void> downloadAllData() async {
    await _syncDatabase(SyncDirection.download);
  }

  Future<void> performBidirectionalSync() async {
    await _syncDatabase(SyncDirection.bidirectional);
  }

  /// Perform batch sync
  Future<void> performBatchSync({
    required Map<String, File> files,
    SyncDirection direction = SyncDirection.bidirectional,
  }) async {
    await _ready;
    try {
      final result = await _syncManager.performBatchSync(
        files: files,
        direction: direction,
        onProgress: (current, total) {
          _filesProcessed = current;
          _totalFiles = total;
          _syncProgress = current / total;
          notifyListeners();
        },
      );
      await loadStatistics();
      await loadLogs();
      if (!result.success) {
        throw StateError('批量同步未完成：${result.successCount}/${result.totalFiles}');
      }
    } catch (e) {
      rethrow;
    }
  }

  /// Resolve conflict
  Future<void> resolveConflict(
    String conflictId,
    ConflictResolution resolution,
  ) async {
    if (conflictId == _snapshotConflictId) {
      final choice = _snapshotChoice;
      if (choice != null && !choice.isCompleted) choice.complete(resolution);
    } else {
      await _syncManager.resolveConflict(conflictId, resolution);
    }
    _pendingConflicts.removeWhere((c) => c.id == conflictId);
    notifyListeners();
  }

  /// Cancel sync
  void cancelSync() {
    _snapshotRequestGeneration++;
    if (_snapshotActive) {
      _snapshotCancelled = true;
      final choice = _snapshotChoice;
      if (choice != null && !choice.isCompleted) {
        choice.complete(ConflictResolution.askUser);
      }
      _syncMessage = '正在取消同步…';
    } else if (_isSyncing) {
      _syncManager.cancelSync();
    } else {
      _dataSync.cancelSync();
    }
    notifyListeners();
  }

  /// 取消所有进行中的操作
  void cancelAllOperations() {
    if (_isSyncing) {
      cancelSync();
    } else {
      _snapshotRequestGeneration++;
    }
  }

  /// Clear cache
  Future<void> clearCache() async {
    await _ready;
    await _syncManager.clearCache();
    notifyListeners();
  }

  /// Clear logs
  Future<void> clearLogs({int? daysToKeep}) async {
    await _ready;
    await _syncManager.clearLogs(daysToKeep: daysToKeep);
    await loadLogs();
  }

  /// Test connection
  Future<bool> testConnection() async {
    await _ready;
    return await _syncManager.testConnection();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _dataSync.removeListener(_onDataSyncChanged);
    if (_isSyncing) cancelSync();
    _syncStateSubscription?.cancel();
    _conflictSubscription?.cancel();
    _syncManager.dispose();
    super.dispose();
  }
}
