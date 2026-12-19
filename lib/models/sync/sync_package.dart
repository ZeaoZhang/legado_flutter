import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/sync/reading_progress_sync.dart';
import 'package:legado_ios/models/sync/bookmark_sync.dart';
import 'package:legado_ios/models/sync/config_sync.dart';

part 'sync_package.g.dart';

/// Complete sync package containing all sync data
@JsonSerializable()
class SyncPackage {
  /// Package version
  final String version;

  /// Package creation timestamp
  @JsonKey(name: 'created_at')
  final int createdAt;

  /// Device ID that created the package
  @JsonKey(name: 'device_id')
  final String deviceId;

  /// Reading progress data
  @JsonKey(name: 'reading_progress')
  final List<ReadingProgressSync>? readingProgress;

  /// Bookmarks data
  final List<BookmarkSync>? bookmarks;

  /// Configuration data
  final ConfigSync? config;

  /// Package metadata
  final Map<String, dynamic>? metadata;

  const SyncPackage({
    required this.version,
    required this.createdAt,
    required this.deviceId,
    this.readingProgress,
    this.bookmarks,
    this.config,
    this.metadata,
  });

  /// Create a new sync package
  factory SyncPackage.create({
    required String deviceId,
    List<ReadingProgressSync>? readingProgress,
    List<BookmarkSync>? bookmarks,
    ConfigSync? config,
    Map<String, dynamic>? metadata,
  }) {
    return SyncPackage(
      version: '1.0.0',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      readingProgress: readingProgress,
      bookmarks: bookmarks,
      config: config,
      metadata: metadata,
    );
  }

  factory SyncPackage.fromJson(Map<String, dynamic> json) =>
      _$SyncPackageFromJson(json);

  Map<String, dynamic> toJson() => _$SyncPackageToJson(this);

  SyncPackage copyWith({
    String? version,
    int? createdAt,
    String? deviceId,
    List<ReadingProgressSync>? readingProgress,
    List<BookmarkSync>? bookmarks,
    ConfigSync? config,
    Map<String, dynamic>? metadata,
  }) {
    return SyncPackage(
      version: version ?? this.version,
      createdAt: createdAt ?? this.createdAt,
      deviceId: deviceId ?? this.deviceId,
      readingProgress: readingProgress ?? this.readingProgress,
      bookmarks: bookmarks ?? this.bookmarks,
      config: config ?? this.config,
      metadata: metadata ?? this.metadata,
    );
  }

  /// Get sync summary
  SyncSummary get summary {
    return SyncSummary(
      progressCount: readingProgress?.length ?? 0,
      bookmarkCount:
          bookmarks?.fold<int>(0, (sum, b) => sum + (b.bookmarks.length)) ?? 0,
      hasConfig: config != null,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
      deviceId: deviceId,
    );
  }

  @override
  String toString() {
    return 'SyncPackage(version: $version, progress: ${readingProgress?.length}, bookmarks: ${bookmarks?.length}, config: ${config != null})';
  }
}

/// Sync package summary
class SyncSummary {
  final int progressCount;
  final int bookmarkCount;
  final bool hasConfig;
  final DateTime createdAt;
  final String deviceId;

  const SyncSummary({
    required this.progressCount,
    required this.bookmarkCount,
    required this.hasConfig,
    required this.createdAt,
    required this.deviceId,
  });

  @override
  String toString() {
    return 'SyncSummary(progress: $progressCount, bookmarks: $bookmarkCount, config: $hasConfig, device: $deviceId)';
  }
}

/// Sync operation result
class SyncResult {
  final bool success;
  final String? error;
  final SyncStats? stats;

  const SyncResult({required this.success, this.error, this.stats});

  factory SyncResult.success({SyncStats? stats}) {
    return SyncResult(success: true, stats: stats);
  }

  factory SyncResult.failure(String error) {
    return SyncResult(success: false, error: error);
  }

  @override
  String toString() {
    if (success) {
      return 'SyncResult(success, stats: $stats)';
    } else {
      return 'SyncResult(failure: $error)';
    }
  }
}

/// Sync statistics
class SyncStats {
  final int progressSynced;
  final int progressConflicts;
  final int bookmarksSynced;
  final int bookmarksConflicts;
  final int configSynced;
  final Duration syncDuration;

  const SyncStats({
    required this.progressSynced,
    required this.progressConflicts,
    required this.bookmarksSynced,
    required this.bookmarksConflicts,
    required this.configSynced,
    required this.syncDuration,
  });

  int get totalSynced => progressSynced + bookmarksSynced + configSynced;
  int get totalConflicts => progressConflicts + bookmarksConflicts;

  @override
  String toString() {
    return 'SyncStats(synced: $totalSynced, conflicts: $totalConflicts, duration: ${syncDuration.inSeconds}s)';
  }
}

/// Sync conflict type
enum SyncConflictType { progress, bookmark, config }

/// Sync conflict resolution
class SyncConflictResolution {
  final SyncConflictType type;
  final String identifier;
  final ConflictAction action;
  final dynamic localData;
  final dynamic remoteData;

  const SyncConflictResolution({
    required this.type,
    required this.identifier,
    required this.action,
    this.localData,
    this.remoteData,
  });

  @override
  String toString() {
    return 'SyncConflictResolution(type: $type, id: $identifier, action: $action)';
  }
}

/// Conflict resolution action
enum ConflictAction { useLocal, useRemote, merge, skip }
