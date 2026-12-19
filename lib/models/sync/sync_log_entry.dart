import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';

part 'sync_log_entry.g.dart';

/// Log entry for synchronization operations
@JsonSerializable()
class SyncLogEntry {
  /// Unique identifier
  final String id;

  /// Timestamp
  final DateTime timestamp;

  /// Sync operation type
  final SyncOperation operation;

  /// Sync direction
  final SyncDirection direction;

  /// Sync strategy used
  final SyncStrategy strategy;

  /// File path (remote)
  final String? filePath;

  /// Operation status
  final SyncLogStatus status;

  /// Success message
  final String? message;

  /// Error message if failed
  final String? error;

  /// File size (bytes)
  final int? fileSize;

  /// Duration in milliseconds
  final int? durationMs;

  /// Number of files processed
  final int? filesCount;

  /// Number of conflicts
  final int? conflictsCount;

  /// Additional metadata
  final Map<String, dynamic>? metadata;

  SyncLogEntry({
    required this.id,
    required this.timestamp,
    required this.operation,
    required this.direction,
    required this.strategy,
    this.filePath,
    required this.status,
    this.message,
    this.error,
    this.fileSize,
    this.durationMs,
    this.filesCount,
    this.conflictsCount,
    this.metadata,
  });

  factory SyncLogEntry.fromJson(Map<String, dynamic> json) =>
      _$SyncLogEntryFromJson(json);

  Map<String, dynamic> toJson() => _$SyncLogEntryToJson(this);

  /// Create a new log entry
  static SyncLogEntry create({
    required SyncOperation operation,
    required SyncDirection direction,
    required SyncStrategy strategy,
    String? filePath,
    SyncLogStatus status = SyncLogStatus.started,
    String? message,
    String? error,
    int? fileSize,
    int? filesCount,
    int? conflictsCount,
    Map<String, dynamic>? metadata,
  }) {
    return SyncLogEntry(
      id: '${operation.name}_${DateTime.now().millisecondsSinceEpoch}',
      timestamp: DateTime.now(),
      operation: operation,
      direction: direction,
      strategy: strategy,
      filePath: filePath,
      status: status,
      message: message,
      error: error,
      fileSize: fileSize,
      filesCount: filesCount,
      conflictsCount: conflictsCount,
      metadata: metadata,
    );
  }

  /// Create copy with updated fields
  SyncLogEntry copyWith({
    String? id,
    DateTime? timestamp,
    SyncOperation? operation,
    SyncDirection? direction,
    SyncStrategy? strategy,
    String? filePath,
    SyncLogStatus? status,
    String? message,
    String? error,
    int? fileSize,
    int? durationMs,
    int? filesCount,
    int? conflictsCount,
    Map<String, dynamic>? metadata,
  }) {
    return SyncLogEntry(
      id: id ?? this.id,
      timestamp: timestamp ?? this.timestamp,
      operation: operation ?? this.operation,
      direction: direction ?? this.direction,
      strategy: strategy ?? this.strategy,
      filePath: filePath ?? this.filePath,
      status: status ?? this.status,
      message: message ?? this.message,
      error: error ?? this.error,
      fileSize: fileSize ?? this.fileSize,
      durationMs: durationMs ?? this.durationMs,
      filesCount: filesCount ?? this.filesCount,
      conflictsCount: conflictsCount ?? this.conflictsCount,
      metadata: metadata ?? this.metadata,
    );
  }

  /// Get formatted duration string
  String get durationFormatted {
    if (durationMs == null) return '-';
    final seconds = durationMs! / 1000;
    if (seconds < 60) {
      return '${seconds.toStringAsFixed(1)}秒';
    }
    final minutes = seconds / 60;
    return '${minutes.toStringAsFixed(1)}分钟';
  }

  /// Get formatted file size
  String get fileSizeFormatted {
    if (fileSize == null) return '-';
    if (fileSize! < 1024) return '$fileSize B';
    if (fileSize! < 1024 * 1024) {
      return '${(fileSize! / 1024).toStringAsFixed(1)} KB';
    }
    return '${(fileSize! / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Synchronization operation types
enum SyncOperation {
  /// Full backup
  backup,

  /// Restore from backup
  restore,

  /// Upload file
  upload,

  /// Download file
  download,

  /// Sync (bidirectional)
  sync,

  /// Delete file
  delete,

  /// Test connection
  test,
}

/// Sync log status
enum SyncLogStatus {
  /// Operation started
  started,

  /// In progress
  inProgress,

  /// Completed successfully
  success,

  /// Failed
  failed,

  /// Cancelled
  cancelled,

  /// Partially completed (with warnings)
  partial,
}

extension SyncOperationExtension on SyncOperation {
  String get displayName {
    switch (this) {
      case SyncOperation.backup:
        return '备份';
      case SyncOperation.restore:
        return '恢复';
      case SyncOperation.upload:
        return '上传';
      case SyncOperation.download:
        return '下载';
      case SyncOperation.sync:
        return '同步';
      case SyncOperation.delete:
        return '删除';
      case SyncOperation.test:
        return '测试连接';
    }
  }
}

extension SyncLogStatusExtension on SyncLogStatus {
  String get displayName {
    switch (this) {
      case SyncLogStatus.started:
        return '开始';
      case SyncLogStatus.inProgress:
        return '进行中';
      case SyncLogStatus.success:
        return '成功';
      case SyncLogStatus.failed:
        return '失败';
      case SyncLogStatus.cancelled:
        return '已取消';
      case SyncLogStatus.partial:
        return '部分完成';
    }
  }

  bool get isCompleted =>
      this == SyncLogStatus.success ||
      this == SyncLogStatus.failed ||
      this == SyncLogStatus.cancelled ||
      this == SyncLogStatus.partial;
}
