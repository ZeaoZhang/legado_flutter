import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/utils/logger.dart';

/// Service for logging synchronization operations
class SyncLogService {
  static const String _logCacheKey = 'sync_log_cache';
  static const int _maxLogEntries = 1000;

  late SharedPreferences _prefs;
  final List<SyncLogEntry> _logs = [];
  int _nextLogId = 0;

  /// Initialize the service
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    await _loadLogs();
  }

  /// Log sync start
  Future<String> logSyncStart({
    required String remotePath,
    required SyncDirection direction,
    required SyncStrategy strategy,
    SyncOperation operation = SyncOperation.sync,
    int? fileSize,
    Map<String, dynamic>? metadata,
  }) async {
    final entry =
        SyncLogEntry.create(
          operation: operation,
          direction: direction,
          strategy: strategy,
          filePath: remotePath,
          status: SyncLogStatus.started,
          fileSize: fileSize,
          metadata: metadata,
        ).copyWith(
          id: '${operation.name}_${DateTime.now().microsecondsSinceEpoch}_${_nextLogId++}',
        );

    _logs.insert(0, entry);
    await _trimAndSave();

    AppLogger.instance.info(
      'Sync started: ${operation.displayName} - $remotePath',
    );

    return entry.id;
  }

  /// Log sync progress
  Future<void> logSyncProgress({
    required String logId,
    required String message,
    int? filesCount,
    int? conflictsCount,
  }) async {
    final index = _logs.indexWhere((log) => log.id == logId);
    if (index != -1) {
      final updatedLog = _logs[index].copyWith(
        status: SyncLogStatus.inProgress,
        message: message,
        filesCount: filesCount,
        conflictsCount: conflictsCount,
      );
      _logs[index] = updatedLog;
      await _saveLogs();
    }
  }

  /// Log sync completion
  Future<void> logSyncComplete({
    required String logId,
    required bool success,
    String? error,
    int? durationMs,
    int? fileSize,
    int? filesCount,
    int? conflictsCount,
  }) async {
    final index = _logs.indexWhere((log) => log.id == logId);
    if (index != -1) {
      final updatedLog = _logs[index].copyWith(
        status: success ? SyncLogStatus.success : SyncLogStatus.failed,
        error: error,
        durationMs: durationMs,
        fileSize: fileSize,
        filesCount: filesCount,
        conflictsCount: conflictsCount,
      );
      _logs[index] = updatedLog;
      await _saveLogs();

      AppLogger.instance.info(
        'Sync ${success ? 'completed' : 'failed'}: ${updatedLog.operation.displayName} - ${updatedLog.filePath ?? 'batch'}',
      );
    }
  }

  /// Log sync cancellation
  Future<void> logSyncCancelled({
    required String logId,
    int? durationMs,
  }) async {
    final index = _logs.indexWhere((log) => log.id == logId);
    if (index != -1) {
      final updatedLog = _logs[index].copyWith(
        status: SyncLogStatus.cancelled,
        message: '用户取消',
        durationMs: durationMs,
      );
      _logs[index] = updatedLog;
      await _saveLogs();
    }
  }

  /// Get all logs
  List<SyncLogEntry> getAllLogs() {
    return List.unmodifiable(_logs);
  }

  /// Get logs by operation type
  List<SyncLogEntry> getLogsByOperation(SyncOperation operation) {
    return _logs.where((log) => log.operation == operation).toList();
  }

  /// Get logs by status
  List<SyncLogEntry> getLogsByStatus(SyncLogStatus status) {
    return _logs.where((log) => log.status == status).toList();
  }

  /// Get logs within date range
  List<SyncLogEntry> getLogsByDateRange(DateTime start, DateTime end) {
    return _logs.where((log) {
      return log.timestamp.isAfter(start) && log.timestamp.isBefore(end);
    }).toList();
  }

  /// Get recent logs
  List<SyncLogEntry> getRecentLogs({int limit = 50}) {
    return _logs.take(limit).toList();
  }

  /// Get failed logs
  List<SyncLogEntry> getFailedLogs() {
    return _logs.where((log) => log.status == SyncLogStatus.failed).toList();
  }

  /// Get success logs
  List<SyncLogEntry> getSuccessLogs() {
    return _logs.where((log) => log.status == SyncLogStatus.success).toList();
  }

  /// Get log by ID
  SyncLogEntry? getLogById(String logId) {
    try {
      return _logs.firstWhere((log) => log.id == logId);
    } catch (e) {
      return null;
    }
  }

  /// Get sync statistics
  SyncStatistics getStatistics({DateTime? since}) {
    final relevantLogs = since != null
        ? _logs.where((log) => log.timestamp.isAfter(since)).toList()
        : _logs;

    final totalSyncs = relevantLogs.length;
    final successfulSyncs = relevantLogs
        .where((log) => log.status == SyncLogStatus.success)
        .length;
    final failedSyncs = relevantLogs
        .where((log) => log.status == SyncLogStatus.failed)
        .length;
    final totalConflicts = relevantLogs.fold<int>(
      0,
      (sum, log) => sum + (log.conflictsCount ?? 0),
    );
    final totalSize = relevantLogs.fold<int>(
      0,
      (sum, log) => sum + (log.fileSize ?? 0),
    );
    final totalDuration = relevantLogs.fold<int>(
      0,
      (sum, log) => sum + (log.durationMs ?? 0),
    );

    return SyncStatistics(
      totalSyncs: totalSyncs,
      successfulSyncs: successfulSyncs,
      failedSyncs: failedSyncs,
      totalConflicts: totalConflicts,
      totalSize: totalSize,
      totalDuration: totalDuration,
      averageDuration: totalSyncs > 0 ? totalDuration / totalSyncs : 0,
      successRate: totalSyncs > 0 ? successfulSyncs / totalSyncs : 0,
    );
  }

  /// Clear all logs
  Future<void> clearAllLogs() async {
    _logs.clear();
    await _saveLogs();
  }

  /// Clear old logs (older than specified days)
  Future<void> clearOldLogs({int daysToKeep = 30}) async {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysToKeep));
    _logs.removeWhere((log) => log.timestamp.isBefore(cutoffDate));
    await _saveLogs();
  }

  /// Load logs from storage
  Future<void> _loadLogs() async {
    try {
      final logsJson = _prefs.getString(_logCacheKey);
      if (logsJson != null) {
        final List<dynamic> logsList = jsonDecode(logsJson);
        _logs.clear();
        _logs.addAll(
          logsList.map((json) => SyncLogEntry.fromJson(json)).toList(),
        );
      }
    } catch (e) {
      AppLogger.instance.error('Failed to load sync logs: $e');
    }
  }

  /// Save logs to storage
  Future<void> _saveLogs() async {
    try {
      final logsJson = jsonEncode(_logs.map((log) => log.toJson()).toList());
      await _prefs.setString(_logCacheKey, logsJson);
    } catch (e) {
      AppLogger.instance.error('Failed to save sync logs: $e');
    }
  }

  /// Trim logs to maximum size and save
  Future<void> _trimAndSave() async {
    if (_logs.length > _maxLogEntries) {
      _logs.removeRange(_maxLogEntries, _logs.length);
    }
    await _saveLogs();
  }
}

/// Sync statistics
class SyncStatistics {
  final int totalSyncs;
  final int successfulSyncs;
  final int failedSyncs;
  final int totalConflicts;
  final int totalSize;
  final int totalDuration;
  final double averageDuration;
  final double successRate;

  SyncStatistics({
    required this.totalSyncs,
    required this.successfulSyncs,
    required this.failedSyncs,
    required this.totalConflicts,
    required this.totalSize,
    required this.totalDuration,
    required this.averageDuration,
    required this.successRate,
  });

  /// Get formatted total size
  String get totalSizeFormatted {
    if (totalSize < 1024) return '$totalSize B';
    if (totalSize < 1024 * 1024) {
      return '${(totalSize / 1024).toStringAsFixed(1)} KB';
    }
    return '${(totalSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Get formatted average duration
  String get averageDurationFormatted {
    final seconds = averageDuration / 1000;
    if (seconds < 60) {
      return '${seconds.toStringAsFixed(1)}秒';
    }
    final minutes = seconds / 60;
    return '${minutes.toStringAsFixed(1)}分钟';
  }

  /// Get formatted success rate
  String get successRateFormatted {
    return '${(successRate * 100).toStringAsFixed(1)}%';
  }
}
