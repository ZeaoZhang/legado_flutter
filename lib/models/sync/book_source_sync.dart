import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/book_source.dart';

part 'book_source_sync.g.dart';

/// Book source sync wrapper
/// Wraps book sources with metadata for synchronization
@JsonSerializable()
class BookSourceSync {
  // Sync metadata
  @JsonKey(name: 'sync_version')
  final int syncVersion;

  @JsonKey(name: 'sync_time')
  final int syncTime;

  @JsonKey(name: 'device_id')
  final String? deviceId;

  @JsonKey(name: 'device_name')
  final String? deviceName;

  // Book sources
  @JsonKey(name: 'book_sources')
  final List<BookSource> bookSources;

  // Statistics
  @JsonKey(name: 'total_count')
  final int totalCount;

  @JsonKey(name: 'enabled_count')
  final int enabledCount;

  const BookSourceSync({
    this.syncVersion = 1,
    required this.syncTime,
    this.deviceId,
    this.deviceName,
    required this.bookSources,
    required this.totalCount,
    required this.enabledCount,
  });

  factory BookSourceSync.create({
    required List<BookSource> bookSources,
    String? deviceId,
    String? deviceName,
  }) {
    final enabledCount = bookSources.where((s) => s.enabled).length;

    return BookSourceSync(
      syncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      deviceName: deviceName,
      bookSources: bookSources,
      totalCount: bookSources.length,
      enabledCount: enabledCount,
    );
  }

  factory BookSourceSync.fromJson(Map<String, dynamic> json) =>
      _$BookSourceSyncFromJson(json);

  Map<String, dynamic> toJson() => _$BookSourceSyncToJson(this);

  BookSourceSync copyWith({
    int? syncVersion,
    int? syncTime,
    String? deviceId,
    String? deviceName,
    List<BookSource>? bookSources,
    int? totalCount,
    int? enabledCount,
  }) {
    return BookSourceSync(
      syncVersion: syncVersion ?? this.syncVersion,
      syncTime: syncTime ?? this.syncTime,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      bookSources: bookSources ?? this.bookSources,
      totalCount: totalCount ?? this.totalCount,
      enabledCount: enabledCount ?? this.enabledCount,
    );
  }

  /// Get sync time as DateTime
  DateTime get syncDateTime => DateTime.fromMillisecondsSinceEpoch(syncTime);

  /// Get formatted sync time
  String get formattedSyncTime {
    final dt = syncDateTime;
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Get book sources by URL (as a map for quick lookup)
  Map<String, BookSource> get sourcesByUrl {
    return {for (var source in bookSources) source.bookSourceUrl: source};
  }

  /// Get enabled sources
  List<BookSource> get enabledSources =>
      bookSources.where((s) => s.enabled).toList();

  /// Get disabled sources
  List<BookSource> get disabledSources =>
      bookSources.where((s) => !s.enabled).toList();

  /// Get sources by group
  List<BookSource> getSourcesByGroup(String group) {
    return bookSources.where((s) {
      final sourceGroup = s.bookSourceGroup;
      if (sourceGroup == null || sourceGroup.isEmpty) return false;
      return sourceGroup.split(',').map((g) => g.trim()).contains(group);
    }).toList();
  }

  @override
  String toString() {
    return 'BookSourceSync(syncTime: $formattedSyncTime, totalCount: $totalCount, enabledCount: $enabledCount)';
  }
}

/// Book source sync conflict
@JsonSerializable()
class BookSourceSyncConflict {
  // Source URL (identifier)
  @JsonKey(name: 'source_url')
  final String sourceUrl;

  // Local source
  @JsonKey(name: 'local_source')
  final BookSource? localSource;

  // Remote source
  @JsonKey(name: 'remote_source')
  final BookSource? remoteSource;

  // Conflict type
  @JsonKey(name: 'conflict_type')
  final SourceConflictType conflictType;

  // Resolution
  @JsonKey(name: 'resolution')
  final SourceConflictResolution? resolution;

  const BookSourceSyncConflict({
    required this.sourceUrl,
    this.localSource,
    this.remoteSource,
    required this.conflictType,
    this.resolution,
  });

  factory BookSourceSyncConflict.fromJson(Map<String, dynamic> json) =>
      _$BookSourceSyncConflictFromJson(json);

  Map<String, dynamic> toJson() => _$BookSourceSyncConflictToJson(this);

  BookSourceSyncConflict copyWith({
    String? sourceUrl,
    BookSource? localSource,
    BookSource? remoteSource,
    SourceConflictType? conflictType,
    SourceConflictResolution? resolution,
  }) {
    return BookSourceSyncConflict(
      sourceUrl: sourceUrl ?? this.sourceUrl,
      localSource: localSource ?? this.localSource,
      remoteSource: remoteSource ?? this.remoteSource,
      conflictType: conflictType ?? this.conflictType,
      resolution: resolution ?? this.resolution,
    );
  }

  /// Get source name for display
  String get displayName {
    return localSource?.bookSourceName ??
        remoteSource?.bookSourceName ??
        sourceUrl;
  }

  /// Check if conflict is resolved
  bool get isResolved => resolution != null;

  /// Get resolved source based on resolution
  BookSource? get resolvedSource {
    switch (resolution) {
      case SourceConflictResolution.useLocal:
        return localSource;
      case SourceConflictResolution.useRemote:
        return remoteSource;
      case SourceConflictResolution.useNewer:
        if (localSource == null) return remoteSource;
        if (remoteSource == null) return localSource;
        return (localSource?.lastUpdateTime ?? 0) >=
                (remoteSource?.lastUpdateTime ?? 0)
            ? localSource
            : remoteSource;
      case SourceConflictResolution.skip:
      case null:
        return null;
    }
  }

  @override
  String toString() {
    return 'BookSourceSyncConflict(sourceUrl: $sourceUrl, type: $conflictType, resolved: $isResolved)';
  }
}

/// Source conflict type enumeration
enum SourceConflictType {
  @JsonValue('both_modified')
  bothModified,

  @JsonValue('local_only')
  localOnly,

  @JsonValue('remote_only')
  remoteOnly,

  @JsonValue('version_mismatch')
  versionMismatch,
}

/// Source conflict resolution enumeration
enum SourceConflictResolution {
  @JsonValue('use_local')
  useLocal,

  @JsonValue('use_remote')
  useRemote,

  @JsonValue('use_newer')
  useNewer,

  @JsonValue('skip')
  skip,
}
