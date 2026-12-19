import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/sync/book_source_sync.dart';
import 'package:legado_ios/models/sync/replace_rule_sync.dart';
import 'package:legado_ios/models/sync/rss_source_sync.dart';

part 'source_sync_package.g.dart';

/// Complete source sync package
/// Contains all sources, rules, and sync metadata
@JsonSerializable()
class SourceSyncPackage {
  // Package metadata
  @JsonKey(name: 'package_version')
  final int packageVersion;

  @JsonKey(name: 'package_time')
  final int packageTime;

  @JsonKey(name: 'device_id')
  final String? deviceId;

  @JsonKey(name: 'device_name')
  final String? deviceName;

  // App info
  @JsonKey(name: 'app_version')
  final String? appVersion;

  @JsonKey(name: 'app_name')
  final String? appName;

  // Sync components (optional - can sync selectively)
  @JsonKey(name: 'book_source_sync')
  final BookSourceSync? bookSourceSync;

  @JsonKey(name: 'replace_rule_sync')
  final ReplaceRuleSync? replaceRuleSync;

  @JsonKey(name: 'rss_source_sync')
  final RssSourceSync? rssSourceSync;

  // Package notes
  final String? notes;

  const SourceSyncPackage({
    this.packageVersion = 1,
    required this.packageTime,
    this.deviceId,
    this.deviceName,
    this.appVersion,
    this.appName,
    this.bookSourceSync,
    this.replaceRuleSync,
    this.rssSourceSync,
    this.notes,
  });

  factory SourceSyncPackage.create({
    String? deviceId,
    String? deviceName,
    String? appVersion,
    String? appName,
    BookSourceSync? bookSourceSync,
    ReplaceRuleSync? replaceRuleSync,
    RssSourceSync? rssSourceSync,
    String? notes,
  }) {
    return SourceSyncPackage(
      packageTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      deviceName: deviceName,
      appVersion: appVersion,
      appName: appName,
      bookSourceSync: bookSourceSync,
      replaceRuleSync: replaceRuleSync,
      rssSourceSync: rssSourceSync,
      notes: notes,
    );
  }

  factory SourceSyncPackage.fromJson(Map<String, dynamic> json) =>
      _$SourceSyncPackageFromJson(json);

  Map<String, dynamic> toJson() => _$SourceSyncPackageToJson(this);

  SourceSyncPackage copyWith({
    int? packageVersion,
    int? packageTime,
    String? deviceId,
    String? deviceName,
    String? appVersion,
    String? appName,
    BookSourceSync? bookSourceSync,
    ReplaceRuleSync? replaceRuleSync,
    RssSourceSync? rssSourceSync,
    String? notes,
  }) {
    return SourceSyncPackage(
      packageVersion: packageVersion ?? this.packageVersion,
      packageTime: packageTime ?? this.packageTime,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      appVersion: appVersion ?? this.appVersion,
      appName: appName ?? this.appName,
      bookSourceSync: bookSourceSync ?? this.bookSourceSync,
      replaceRuleSync: replaceRuleSync ?? this.replaceRuleSync,
      rssSourceSync: rssSourceSync ?? this.rssSourceSync,
      notes: notes ?? this.notes,
    );
  }

  /// Get package time as DateTime
  DateTime get packageDateTime =>
      DateTime.fromMillisecondsSinceEpoch(packageTime);

  /// Get formatted package time
  String get formattedPackageTime {
    final dt = packageDateTime;
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Check if package contains book sources
  bool get hasBookSources =>
      bookSourceSync != null && bookSourceSync!.bookSources.isNotEmpty;

  /// Check if package contains replace rules
  bool get hasReplaceRules =>
      replaceRuleSync != null && replaceRuleSync!.replaceRules.isNotEmpty;

  /// Check if package contains RSS sources
  bool get hasRssSources =>
      rssSourceSync != null && rssSourceSync!.rssSources.isNotEmpty;

  /// Check if package is empty
  bool get isEmpty => !hasBookSources && !hasReplaceRules && !hasRssSources;

  /// Get total item count
  int get totalItemCount {
    int count = 0;
    if (bookSourceSync != null) count += bookSourceSync!.totalCount;
    if (replaceRuleSync != null) count += replaceRuleSync!.totalCount;
    if (rssSourceSync != null) count += rssSourceSync!.totalCount;
    return count;
  }

  /// Get package summary
  String get summary {
    final parts = <String>[];
    if (hasBookSources) {
      parts.add('${bookSourceSync!.totalCount} book sources');
    }
    if (hasReplaceRules) {
      parts.add('${replaceRuleSync!.totalCount} replace rules');
    }
    if (hasRssSources) {
      parts.add('${rssSourceSync!.totalCount} RSS sources');
    }
    return parts.isEmpty ? 'Empty package' : parts.join(', ');
  }

  @override
  String toString() {
    return 'SourceSyncPackage(time: $formattedPackageTime, summary: $summary)';
  }
}

/// Source sync statistics
@JsonSerializable()
class SourceSyncStatistics {
  // Book sources
  @JsonKey(name: 'book_sources_added')
  final int bookSourcesAdded;

  @JsonKey(name: 'book_sources_updated')
  final int bookSourcesUpdated;

  @JsonKey(name: 'book_sources_skipped')
  final int bookSourcesSkipped;

  @JsonKey(name: 'book_sources_failed')
  final int bookSourcesFailed;

  // Replace rules
  @JsonKey(name: 'replace_rules_added')
  final int replaceRulesAdded;

  @JsonKey(name: 'replace_rules_updated')
  final int replaceRulesUpdated;

  @JsonKey(name: 'replace_rules_skipped')
  final int replaceRulesSkipped;

  @JsonKey(name: 'replace_rules_failed')
  final int replaceRulesFailed;

  // RSS sources
  @JsonKey(name: 'rss_sources_added')
  final int rssSourcesAdded;

  @JsonKey(name: 'rss_sources_updated')
  final int rssSourcesUpdated;

  @JsonKey(name: 'rss_sources_skipped')
  final int rssSourcesSkipped;

  @JsonKey(name: 'rss_sources_failed')
  final int rssSourcesFailed;

  // Timing
  @JsonKey(name: 'start_time')
  final int startTime;

  @JsonKey(name: 'end_time')
  final int endTime;

  const SourceSyncStatistics({
    this.bookSourcesAdded = 0,
    this.bookSourcesUpdated = 0,
    this.bookSourcesSkipped = 0,
    this.bookSourcesFailed = 0,
    this.replaceRulesAdded = 0,
    this.replaceRulesUpdated = 0,
    this.replaceRulesSkipped = 0,
    this.replaceRulesFailed = 0,
    this.rssSourcesAdded = 0,
    this.rssSourcesUpdated = 0,
    this.rssSourcesSkipped = 0,
    this.rssSourcesFailed = 0,
    required this.startTime,
    required this.endTime,
  });

  factory SourceSyncStatistics.empty() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return SourceSyncStatistics(startTime: now, endTime: now);
  }

  factory SourceSyncStatistics.fromJson(Map<String, dynamic> json) =>
      _$SourceSyncStatisticsFromJson(json);

  Map<String, dynamic> toJson() => _$SourceSyncStatisticsToJson(this);

  /// Get total items processed
  int get totalProcessed {
    return bookSourcesAdded +
        bookSourcesUpdated +
        bookSourcesSkipped +
        replaceRulesAdded +
        replaceRulesUpdated +
        replaceRulesSkipped +
        rssSourcesAdded +
        rssSourcesUpdated +
        rssSourcesSkipped;
  }

  /// Get total items failed
  int get totalFailed {
    return bookSourcesFailed + replaceRulesFailed + rssSourcesFailed;
  }

  /// Get total items successful
  int get totalSuccessful {
    return bookSourcesAdded +
        bookSourcesUpdated +
        replaceRulesAdded +
        replaceRulesUpdated +
        rssSourcesAdded +
        rssSourcesUpdated;
  }

  /// Get duration in milliseconds
  int get durationMillis => endTime - startTime;

  /// Get duration as Duration object
  Duration get duration => Duration(milliseconds: durationMillis);

  /// Check if sync was successful
  bool get isSuccessful => totalFailed == 0 && totalSuccessful > 0;

  /// Get summary string
  String get summary {
    if (totalProcessed == 0) return 'No items processed';
    return 'Processed $totalProcessed items: '
        '$totalSuccessful successful, '
        '$totalFailed failed';
  }

  @override
  String toString() {
    return 'SourceSyncStatistics($summary, duration: ${duration.inSeconds}s)';
  }
}
