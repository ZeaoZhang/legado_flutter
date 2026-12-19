import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';

part 'sync_conflict.g.dart';

/// Represents a synchronization conflict between local and remote versions
@JsonSerializable()
class SyncConflict {
  /// Unique identifier for the conflict
  final String id;

  /// Remote file path
  final String remotePath;

  /// Local file path
  final String? localPath;

  /// Conflict type
  final ConflictType type;

  /// Local version hash
  final String? localHash;

  /// Remote version hash
  final String? remoteHash;

  /// Local modification time
  final DateTime? localModified;

  /// Remote modification time
  final DateTime? remoteModified;

  /// Local file size
  final int? localSize;

  /// Remote file size
  final int? remoteSize;

  /// When the conflict was detected
  final DateTime detectedAt;

  /// Resolution strategy
  final ConflictResolution? resolution;

  /// When the conflict was resolved
  final DateTime? resolvedAt;

  /// Additional metadata
  final Map<String, dynamic>? metadata;

  SyncConflict({
    required this.id,
    required this.remotePath,
    this.localPath,
    required this.type,
    this.localHash,
    this.remoteHash,
    this.localModified,
    this.remoteModified,
    this.localSize,
    this.remoteSize,
    required this.detectedAt,
    this.resolution,
    this.resolvedAt,
    this.metadata,
  });

  factory SyncConflict.fromJson(Map<String, dynamic> json) =>
      _$SyncConflictFromJson(json);

  Map<String, dynamic> toJson() => _$SyncConflictToJson(this);

  /// Check if conflict is resolved
  bool get isResolved => resolvedAt != null && resolution != null;

  /// Check if both versions exist
  bool get hasBothVersions => localHash != null && remoteHash != null;

  /// Get conflict description
  String get description {
    switch (type) {
      case ConflictType.modifiedBoth:
        return '本地和远程都已修改';
      case ConflictType.deletedLocal:
        return '本地已删除，远程已修改';
      case ConflictType.deletedRemote:
        return '远程已删除，本地已修改';
      case ConflictType.typeChanged:
        return '文件类型已改变';
      case ConflictType.hashMismatch:
        return '文件内容不匹配';
    }
  }

  /// Create copy with updated fields
  SyncConflict copyWith({
    String? id,
    String? remotePath,
    String? localPath,
    ConflictType? type,
    String? localHash,
    String? remoteHash,
    DateTime? localModified,
    DateTime? remoteModified,
    int? localSize,
    int? remoteSize,
    DateTime? detectedAt,
    ConflictResolution? resolution,
    DateTime? resolvedAt,
    Map<String, dynamic>? metadata,
  }) {
    return SyncConflict(
      id: id ?? this.id,
      remotePath: remotePath ?? this.remotePath,
      localPath: localPath ?? this.localPath,
      type: type ?? this.type,
      localHash: localHash ?? this.localHash,
      remoteHash: remoteHash ?? this.remoteHash,
      localModified: localModified ?? this.localModified,
      remoteModified: remoteModified ?? this.remoteModified,
      localSize: localSize ?? this.localSize,
      remoteSize: remoteSize ?? this.remoteSize,
      detectedAt: detectedAt ?? this.detectedAt,
      resolution: resolution ?? this.resolution,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      metadata: metadata ?? this.metadata,
    );
  }

  /// Create from local and remote metadata
  static SyncConflict fromMetadata({
    required String remotePath,
    String? localPath,
    required ConflictType type,
    String? localHash,
    String? remoteHash,
    DateTime? localModified,
    DateTime? remoteModified,
    int? localSize,
    int? remoteSize,
  }) {
    return SyncConflict(
      id: '${remotePath}_${DateTime.now().millisecondsSinceEpoch}',
      remotePath: remotePath,
      localPath: localPath,
      type: type,
      localHash: localHash,
      remoteHash: remoteHash,
      localModified: localModified,
      remoteModified: remoteModified,
      localSize: localSize,
      remoteSize: remoteSize,
      detectedAt: DateTime.now(),
    );
  }
}

/// Types of synchronization conflicts
enum ConflictType {
  /// Both local and remote versions were modified
  modifiedBoth,

  /// File deleted locally but modified remotely
  deletedLocal,

  /// File deleted remotely but modified locally
  deletedRemote,

  /// File type changed (file vs directory)
  typeChanged,

  /// Hash mismatch with same modification time
  hashMismatch,
}

extension ConflictTypeExtension on ConflictType {
  String get displayName {
    switch (this) {
      case ConflictType.modifiedBoth:
        return '双向修改';
      case ConflictType.deletedLocal:
        return '本地删除';
      case ConflictType.deletedRemote:
        return '远程删除';
      case ConflictType.typeChanged:
        return '类型变更';
      case ConflictType.hashMismatch:
        return '内容不匹配';
    }
  }
}
