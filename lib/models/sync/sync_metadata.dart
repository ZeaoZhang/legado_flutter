import 'package:json_annotation/json_annotation.dart';

part 'sync_metadata.g.dart';

/// Metadata for tracking file synchronization state
@JsonSerializable()
class SyncMetadata {
  /// Remote file path
  final String remotePath;

  /// Local file path (if applicable)
  final String? localPath;

  /// File hash (MD5 or SHA256)
  final String fileHash;

  /// File size in bytes
  final int fileSize;

  /// Last modification time (local)
  final DateTime lastModified;

  /// Last sync time
  final DateTime? lastSynced;

  /// Remote modification time
  final DateTime? remoteModified;

  /// Sync status
  final SyncStatus status;

  /// Error message if sync failed
  final String? error;

  /// Number of retry attempts
  final int retryCount;

  /// Additional metadata
  final Map<String, dynamic>? metadata;

  SyncMetadata({
    required this.remotePath,
    this.localPath,
    required this.fileHash,
    required this.fileSize,
    required this.lastModified,
    this.lastSynced,
    this.remoteModified,
    this.status = SyncStatus.pending,
    this.error,
    this.retryCount = 0,
    this.metadata,
  });

  factory SyncMetadata.fromJson(Map<String, dynamic> json) =>
      _$SyncMetadataFromJson(json);

  Map<String, dynamic> toJson() => _$SyncMetadataToJson(this);

  /// Check if file needs sync based on hash comparison
  bool needsSync(String remoteHash) {
    return fileHash != remoteHash;
  }

  /// Check if file was modified since last sync
  bool modifiedSinceLastSync() {
    if (lastSynced == null) return true;
    return lastModified.isAfter(lastSynced!);
  }

  /// Create copy with updated fields
  SyncMetadata copyWith({
    String? remotePath,
    String? localPath,
    String? fileHash,
    int? fileSize,
    DateTime? lastModified,
    DateTime? lastSynced,
    DateTime? remoteModified,
    SyncStatus? status,
    String? error,
    int? retryCount,
    Map<String, dynamic>? metadata,
  }) {
    return SyncMetadata(
      remotePath: remotePath ?? this.remotePath,
      localPath: localPath ?? this.localPath,
      fileHash: fileHash ?? this.fileHash,
      fileSize: fileSize ?? this.fileSize,
      lastModified: lastModified ?? this.lastModified,
      lastSynced: lastSynced ?? this.lastSynced,
      remoteModified: remoteModified ?? this.remoteModified,
      status: status ?? this.status,
      error: error ?? this.error,
      retryCount: retryCount ?? this.retryCount,
      metadata: metadata ?? this.metadata,
    );
  }
}

/// Synchronization status
enum SyncStatus {
  /// Pending sync
  pending,

  /// Currently syncing
  syncing,

  /// Sync completed successfully
  synced,

  /// Sync failed
  failed,

  /// Conflict detected
  conflict,

  /// Skipped
  skipped,
}

extension SyncStatusExtension on SyncStatus {
  String get displayName {
    switch (this) {
      case SyncStatus.pending:
        return '等待同步';
      case SyncStatus.syncing:
        return '同步中';
      case SyncStatus.synced:
        return '已同步';
      case SyncStatus.failed:
        return '同步失败';
      case SyncStatus.conflict:
        return '冲突';
      case SyncStatus.skipped:
        return '已跳过';
    }
  }

  bool get isCompleted => this == SyncStatus.synced;
  bool get isFailed => this == SyncStatus.failed;
  bool get hasConflict => this == SyncStatus.conflict;
  bool get canRetry => this == SyncStatus.failed || this == SyncStatus.conflict;
}
