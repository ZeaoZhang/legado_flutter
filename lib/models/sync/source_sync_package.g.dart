// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'source_sync_package.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SourceSyncPackage _$SourceSyncPackageFromJson(Map<String, dynamic> json) =>
    SourceSyncPackage(
      packageVersion: (json['package_version'] as num?)?.toInt() ?? 1,
      packageTime: (json['package_time'] as num).toInt(),
      deviceId: json['device_id'] as String?,
      deviceName: json['device_name'] as String?,
      appVersion: json['app_version'] as String?,
      appName: json['app_name'] as String?,
      bookSourceSync: json['book_source_sync'] == null
          ? null
          : BookSourceSync.fromJson(
              json['book_source_sync'] as Map<String, dynamic>,
            ),
      replaceRuleSync: json['replace_rule_sync'] == null
          ? null
          : ReplaceRuleSync.fromJson(
              json['replace_rule_sync'] as Map<String, dynamic>,
            ),
      rssSourceSync: json['rss_source_sync'] == null
          ? null
          : RssSourceSync.fromJson(
              json['rss_source_sync'] as Map<String, dynamic>,
            ),
      notes: json['notes'] as String?,
    );

Map<String, dynamic> _$SourceSyncPackageToJson(SourceSyncPackage instance) =>
    <String, dynamic>{
      'package_version': instance.packageVersion,
      'package_time': instance.packageTime,
      'device_id': instance.deviceId,
      'device_name': instance.deviceName,
      'app_version': instance.appVersion,
      'app_name': instance.appName,
      'book_source_sync': instance.bookSourceSync?.toJson(),
      'replace_rule_sync': instance.replaceRuleSync?.toJson(),
      'rss_source_sync': instance.rssSourceSync?.toJson(),
      'notes': instance.notes,
    };

SourceSyncStatistics _$SourceSyncStatisticsFromJson(
  Map<String, dynamic> json,
) => SourceSyncStatistics(
  bookSourcesAdded: (json['book_sources_added'] as num?)?.toInt() ?? 0,
  bookSourcesUpdated: (json['book_sources_updated'] as num?)?.toInt() ?? 0,
  bookSourcesSkipped: (json['book_sources_skipped'] as num?)?.toInt() ?? 0,
  bookSourcesFailed: (json['book_sources_failed'] as num?)?.toInt() ?? 0,
  replaceRulesAdded: (json['replace_rules_added'] as num?)?.toInt() ?? 0,
  replaceRulesUpdated: (json['replace_rules_updated'] as num?)?.toInt() ?? 0,
  replaceRulesSkipped: (json['replace_rules_skipped'] as num?)?.toInt() ?? 0,
  replaceRulesFailed: (json['replace_rules_failed'] as num?)?.toInt() ?? 0,
  rssSourcesAdded: (json['rss_sources_added'] as num?)?.toInt() ?? 0,
  rssSourcesUpdated: (json['rss_sources_updated'] as num?)?.toInt() ?? 0,
  rssSourcesSkipped: (json['rss_sources_skipped'] as num?)?.toInt() ?? 0,
  rssSourcesFailed: (json['rss_sources_failed'] as num?)?.toInt() ?? 0,
  startTime: (json['start_time'] as num).toInt(),
  endTime: (json['end_time'] as num).toInt(),
);

Map<String, dynamic> _$SourceSyncStatisticsToJson(
  SourceSyncStatistics instance,
) => <String, dynamic>{
  'book_sources_added': instance.bookSourcesAdded,
  'book_sources_updated': instance.bookSourcesUpdated,
  'book_sources_skipped': instance.bookSourcesSkipped,
  'book_sources_failed': instance.bookSourcesFailed,
  'replace_rules_added': instance.replaceRulesAdded,
  'replace_rules_updated': instance.replaceRulesUpdated,
  'replace_rules_skipped': instance.replaceRulesSkipped,
  'replace_rules_failed': instance.replaceRulesFailed,
  'rss_sources_added': instance.rssSourcesAdded,
  'rss_sources_updated': instance.rssSourcesUpdated,
  'rss_sources_skipped': instance.rssSourcesSkipped,
  'rss_sources_failed': instance.rssSourcesFailed,
  'start_time': instance.startTime,
  'end_time': instance.endTime,
};
