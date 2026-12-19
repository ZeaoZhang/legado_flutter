import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/rss_source.dart';

part 'rss_source_sync.g.dart';

/// RSS source sync wrapper
/// Wraps RSS sources with metadata for synchronization
@JsonSerializable()
class RssSourceSync {
  // Sync metadata
  @JsonKey(name: 'sync_version')
  final int syncVersion;

  @JsonKey(name: 'sync_time')
  final int syncTime;

  @JsonKey(name: 'device_id')
  final String? deviceId;

  @JsonKey(name: 'device_name')
  final String? deviceName;

  // RSS sources
  @JsonKey(name: 'rss_sources')
  final List<RssSource> rssSources;

  // Statistics
  @JsonKey(name: 'total_count')
  final int totalCount;

  @JsonKey(name: 'enabled_count')
  final int enabledCount;

  const RssSourceSync({
    this.syncVersion = 1,
    required this.syncTime,
    this.deviceId,
    this.deviceName,
    required this.rssSources,
    required this.totalCount,
    required this.enabledCount,
  });

  factory RssSourceSync.create({
    required List<RssSource> rssSources,
    String? deviceId,
    String? deviceName,
  }) {
    final enabledCount = rssSources.where((s) => s.enabled).length;

    return RssSourceSync(
      syncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      deviceName: deviceName,
      rssSources: rssSources,
      totalCount: rssSources.length,
      enabledCount: enabledCount,
    );
  }

  factory RssSourceSync.fromJson(Map<String, dynamic> json) =>
      _$RssSourceSyncFromJson(json);

  Map<String, dynamic> toJson() => _$RssSourceSyncToJson(this);

  RssSourceSync copyWith({
    int? syncVersion,
    int? syncTime,
    String? deviceId,
    String? deviceName,
    List<RssSource>? rssSources,
    int? totalCount,
    int? enabledCount,
  }) {
    return RssSourceSync(
      syncVersion: syncVersion ?? this.syncVersion,
      syncTime: syncTime ?? this.syncTime,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      rssSources: rssSources ?? this.rssSources,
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

  /// Get RSS sources by URL (as a map for quick lookup)
  Map<String, RssSource> get sourcesByUrl {
    return {for (var source in rssSources) source.sourceUrl: source};
  }

  /// Get enabled sources
  List<RssSource> get enabledSources =>
      rssSources.where((s) => s.enabled).toList();

  /// Get disabled sources
  List<RssSource> get disabledSources =>
      rssSources.where((s) => !s.enabled).toList();

  /// Get sources by group
  List<RssSource> getSourcesByGroup(String group) {
    return rssSources.where((s) {
      final sourceGroup = s.sourceGroup;
      if (sourceGroup == null || sourceGroup.isEmpty) return false;
      return sourceGroup.split(',').map((g) => g.trim()).contains(group);
    }).toList();
  }

  @override
  String toString() {
    return 'RssSourceSync(syncTime: $formattedSyncTime, totalCount: $totalCount, enabledCount: $enabledCount)';
  }
}

/// RSS source sync conflict
@JsonSerializable()
class RssSourceSyncConflict {
  // Source URL (identifier)
  @JsonKey(name: 'source_url')
  final String sourceUrl;

  // Local source
  @JsonKey(name: 'local_source')
  final RssSource? localSource;

  // Remote source
  @JsonKey(name: 'remote_source')
  final RssSource? remoteSource;

  // Conflict type
  @JsonKey(name: 'conflict_type')
  final RssConflictType conflictType;

  // Resolution
  @JsonKey(name: 'resolution')
  final RssConflictResolution? resolution;

  const RssSourceSyncConflict({
    required this.sourceUrl,
    this.localSource,
    this.remoteSource,
    required this.conflictType,
    this.resolution,
  });

  factory RssSourceSyncConflict.fromJson(Map<String, dynamic> json) =>
      _$RssSourceSyncConflictFromJson(json);

  Map<String, dynamic> toJson() => _$RssSourceSyncConflictToJson(this);

  RssSourceSyncConflict copyWith({
    String? sourceUrl,
    RssSource? localSource,
    RssSource? remoteSource,
    RssConflictType? conflictType,
    RssConflictResolution? resolution,
  }) {
    return RssSourceSyncConflict(
      sourceUrl: sourceUrl ?? this.sourceUrl,
      localSource: localSource ?? this.localSource,
      remoteSource: remoteSource ?? this.remoteSource,
      conflictType: conflictType ?? this.conflictType,
      resolution: resolution ?? this.resolution,
    );
  }

  /// Get source name for display
  String get displayName {
    return localSource?.sourceName ?? remoteSource?.sourceName ?? sourceUrl;
  }

  /// Check if conflict is resolved
  bool get isResolved => resolution != null;

  /// Get resolved source based on resolution
  RssSource? get resolvedSource {
    switch (resolution) {
      case RssConflictResolution.useLocal:
        return localSource;
      case RssConflictResolution.useRemote:
        return remoteSource;
      case RssConflictResolution.useNewer:
        if (localSource == null) return remoteSource;
        if (remoteSource == null) return localSource;
        return (localSource?.lastUpdateTime ?? 0) >=
                (remoteSource?.lastUpdateTime ?? 0)
            ? localSource
            : remoteSource;
      case RssConflictResolution.skip:
      case null:
        return null;
    }
  }

  @override
  String toString() {
    return 'RssSourceSyncConflict(sourceUrl: $sourceUrl, type: $conflictType, resolved: $isResolved)';
  }
}

/// RSS conflict type enumeration
enum RssConflictType {
  @JsonValue('both_modified')
  bothModified,

  @JsonValue('local_only')
  localOnly,

  @JsonValue('remote_only')
  remoteOnly,

  @JsonValue('version_mismatch')
  versionMismatch,
}

/// RSS conflict resolution enumeration
enum RssConflictResolution {
  @JsonValue('use_local')
  useLocal,

  @JsonValue('use_remote')
  useRemote,

  @JsonValue('use_newer')
  useNewer,

  @JsonValue('skip')
  skip,
}
