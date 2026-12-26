// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cache_info.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CacheInfo _$CacheInfoFromJson(Map<String, dynamic> json) => CacheInfo(
  bookUrl: json['bookUrl'] as String,
  chapterIndex: (json['chapterIndex'] as num).toInt(),
  chapterTitle: json['chapterTitle'] as String?,
  size: (json['size'] as num).toInt(),
  path: json['path'] as String,
  createTime: DateTime.parse(json['createTime'] as String),
  lastAccessTime: json['lastAccessTime'] == null
      ? null
      : DateTime.parse(json['lastAccessTime'] as String),
  isCached: json['isCached'] as bool? ?? false,
);

Map<String, dynamic> _$CacheInfoToJson(CacheInfo instance) => <String, dynamic>{
  'bookUrl': instance.bookUrl,
  'chapterIndex': instance.chapterIndex,
  'chapterTitle': instance.chapterTitle,
  'size': instance.size,
  'path': instance.path,
  'createTime': instance.createTime.toIso8601String(),
  'lastAccessTime': instance.lastAccessTime?.toIso8601String(),
  'isCached': instance.isCached,
};

CacheTask _$CacheTaskFromJson(Map<String, dynamic> json) => CacheTask(
  taskId: json['taskId'] as String,
  bookUrl: json['bookUrl'] as String,
  bookName: json['bookName'] as String,
  chapterIndexes: (json['chapterIndexes'] as List<dynamic>)
      .map((e) => (e as num).toInt())
      .toList(),
  chapterUrls: (json['chapterUrls'] as Map<String, dynamic>?)?.map(
        (k, e) => MapEntry(int.parse(k), e as String),
      ) ??
      const {},
  completedIndexes: (json['completedIndexes'] as List<dynamic>?)
      ?.map((e) => (e as num).toInt())
      .toList(),
  failedIndexes: (json['failedIndexes'] as List<dynamic>?)
      ?.map((e) => (e as num).toInt())
      .toList(),
  status:
      $enumDecodeNullable(_$CacheTaskStatusEnumMap, json['status']) ??
      CacheTaskStatus.pending,
  createTime: DateTime.parse(json['createTime'] as String),
  startTime: json['startTime'] == null
      ? null
      : DateTime.parse(json['startTime'] as String),
  completedTime: json['completedTime'] == null
      ? null
      : DateTime.parse(json['completedTime'] as String),
  error: json['error'] as String?,
);

Map<String, dynamic> _$CacheTaskToJson(CacheTask instance) => <String, dynamic>{
  'taskId': instance.taskId,
  'bookUrl': instance.bookUrl,
  'bookName': instance.bookName,
  'chapterIndexes': instance.chapterIndexes,
  'chapterUrls': instance.chapterUrls.map((k, e) => MapEntry(k.toString(), e)),
  'completedIndexes': instance.completedIndexes,
  'failedIndexes': instance.failedIndexes,
  'status': _$CacheTaskStatusEnumMap[instance.status]!,
  'createTime': instance.createTime.toIso8601String(),
  'startTime': instance.startTime?.toIso8601String(),
  'completedTime': instance.completedTime?.toIso8601String(),
  'error': instance.error,
};

const _$CacheTaskStatusEnumMap = {
  CacheTaskStatus.pending: 'pending',
  CacheTaskStatus.running: 'running',
  CacheTaskStatus.paused: 'paused',
  CacheTaskStatus.completed: 'completed',
  CacheTaskStatus.failed: 'failed',
  CacheTaskStatus.cancelled: 'cancelled',
};

CacheStatistics _$CacheStatisticsFromJson(Map<String, dynamic> json) =>
    CacheStatistics(
      totalSize: (json['totalSize'] as num).toInt(),
      fileCount: (json['fileCount'] as num).toInt(),
      bookCount: (json['bookCount'] as num).toInt(),
      bookCaches: (json['bookCaches'] as Map<String, dynamic>).map(
        (k, e) =>
            MapEntry(k, BookCacheInfo.fromJson(e as Map<String, dynamic>)),
      ),
      statisticsTime: DateTime.parse(json['statisticsTime'] as String),
    );

Map<String, dynamic> _$CacheStatisticsToJson(CacheStatistics instance) =>
    <String, dynamic>{
      'totalSize': instance.totalSize,
      'fileCount': instance.fileCount,
      'bookCount': instance.bookCount,
      'bookCaches': instance.bookCaches.map((k, e) => MapEntry(k, e.toJson())),
      'statisticsTime': instance.statisticsTime.toIso8601String(),
    };

BookCacheInfo _$BookCacheInfoFromJson(Map<String, dynamic> json) =>
    BookCacheInfo(
      bookUrl: json['bookUrl'] as String,
      bookName: json['bookName'] as String,
      author: json['author'] as String?,
      coverUrl: json['coverUrl'] as String?,
      cacheSize: (json['cacheSize'] as num).toInt(),
      cachedChapterCount: (json['cachedChapterCount'] as num).toInt(),
      totalChapterCount: (json['totalChapterCount'] as num).toInt(),
      lastCacheTime: json['lastCacheTime'] == null
          ? null
          : DateTime.parse(json['lastCacheTime'] as String),
    );

Map<String, dynamic> _$BookCacheInfoToJson(BookCacheInfo instance) =>
    <String, dynamic>{
      'bookUrl': instance.bookUrl,
      'bookName': instance.bookName,
      'author': instance.author,
      'coverUrl': instance.coverUrl,
      'cacheSize': instance.cacheSize,
      'cachedChapterCount': instance.cachedChapterCount,
      'totalChapterCount': instance.totalChapterCount,
      'lastCacheTime': instance.lastCacheTime?.toIso8601String(),
    };
