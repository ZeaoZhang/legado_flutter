import 'package:json_annotation/json_annotation.dart';

part 'cache_info.g.dart';

/// 缓存信息模型
/// 用于存储单个章节或书籍的缓存信息
@JsonSerializable()
class CacheInfo {
  /// 书籍URL
  final String bookUrl;

  /// 章节索引（-1表示整本书）
  final int chapterIndex;

  /// 章节标题
  final String? chapterTitle;

  /// 缓存文件大小（字节）
  final int size;

  /// 缓存文件路径
  final String path;

  /// 创建时间
  final DateTime createTime;

  /// 最后访问时间
  final DateTime? lastAccessTime;

  /// 是否已缓存
  final bool isCached;

  CacheInfo({
    required this.bookUrl,
    required this.chapterIndex,
    this.chapterTitle,
    required this.size,
    required this.path,
    required this.createTime,
    this.lastAccessTime,
    this.isCached = false,
  });

  factory CacheInfo.fromJson(Map<String, dynamic> json) =>
      _$CacheInfoFromJson(json);

  Map<String, dynamic> toJson() => _$CacheInfoToJson(this);

  CacheInfo copyWith({
    String? bookUrl,
    int? chapterIndex,
    String? chapterTitle,
    int? size,
    String? path,
    DateTime? createTime,
    DateTime? lastAccessTime,
    bool? isCached,
  }) {
    return CacheInfo(
      bookUrl: bookUrl ?? this.bookUrl,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      size: size ?? this.size,
      path: path ?? this.path,
      createTime: createTime ?? this.createTime,
      lastAccessTime: lastAccessTime ?? this.lastAccessTime,
      isCached: isCached ?? this.isCached,
    );
  }

  /// 格式化文件大小
  String get formattedSize {
    if (size < 1024) {
      return '$size B';
    } else if (size < 1024 * 1024) {
      return '${(size / 1024).toStringAsFixed(2)} KB';
    } else {
      return '${(size / 1024 / 1024).toStringAsFixed(2)} MB';
    }
  }

  /// 是否为整本书缓存
  bool get isBookCache => chapterIndex == -1;
}

/// 缓存任务模型
/// 用于管理批量缓存任务的状态
@JsonSerializable()
class CacheTask {
  /// 任务ID
  final String taskId;

  /// 书籍URL
  final String bookUrl;

  /// 书籍名称
  final String bookName;

  /// 任务创建时的章节索引；目录变化后仍用它们记录本任务的进度。
  final List<int> chapterIndexes;

  /// 原始索引对应的章节 URL。旧任务没有此信息时不能安全重试。
  final Map<int, String> chapterUrls;

  /// 已完成的章节索引列表
  final List<int> completedIndexes;

  /// 失败的章节索引列表
  final List<int> failedIndexes;

  /// 任务状态
  final CacheTaskStatus status;

  /// 创建时间
  final DateTime createTime;

  /// 开始时间
  final DateTime? startTime;

  /// 完成时间
  final DateTime? completedTime;

  /// 错误信息
  final String? error;

  CacheTask({
    required this.taskId,
    required this.bookUrl,
    required this.bookName,
    required this.chapterIndexes,
    this.chapterUrls = const {},
    List<int>? completedIndexes,
    List<int>? failedIndexes,
    this.status = CacheTaskStatus.pending,
    required this.createTime,
    this.startTime,
    this.completedTime,
    this.error,
  }) : completedIndexes = completedIndexes ?? [],
       failedIndexes = failedIndexes ?? [];

  factory CacheTask.fromJson(Map<String, dynamic> json) =>
      _$CacheTaskFromJson(json);

  Map<String, dynamic> toJson() => _$CacheTaskToJson(this);

  CacheTask copyWith({
    String? taskId,
    String? bookUrl,
    String? bookName,
    List<int>? chapterIndexes,
    List<int>? completedIndexes,
    List<int>? failedIndexes,
    CacheTaskStatus? status,
    DateTime? createTime,
    DateTime? startTime,
    DateTime? completedTime,
    String? error,
  }) {
    return CacheTask(
      taskId: taskId ?? this.taskId,
      bookUrl: bookUrl ?? this.bookUrl,
      bookName: bookName ?? this.bookName,
      chapterIndexes: chapterIndexes ?? this.chapterIndexes,
      chapterUrls: chapterUrls,
      completedIndexes: completedIndexes ?? this.completedIndexes,
      failedIndexes: failedIndexes ?? this.failedIndexes,
      status: status ?? this.status,
      createTime: createTime ?? this.createTime,
      startTime: startTime ?? this.startTime,
      completedTime: completedTime ?? this.completedTime,
      error: error ?? this.error,
    );
  }

  Iterable<int> get unfinishedIndexes {
    final completed = completedIndexes.toSet();
    return chapterIndexes.where((index) => !completed.contains(index));
  }

  /// 总章节数
  int get totalChapters => chapterIndexes.length;

  /// 已完成数量
  int get completedCount => completedIndexes.length;

  /// 失败数量
  int get failedCount => failedIndexes.length;

  /// 待处理数量
  int get pendingCount => totalChapters - completedCount - failedCount;

  /// 进度百分比（0-100）
  double get progress {
    if (totalChapters == 0) return 0;
    return (completedCount / totalChapters * 100);
  }

  /// 是否完成
  bool get isCompleted =>
      status == CacheTaskStatus.completed ||
      status == CacheTaskStatus.failed ||
      status == CacheTaskStatus.cancelled;

  /// 是否成功
  bool get isSuccess => status == CacheTaskStatus.completed && failedCount == 0;
}

/// 缓存任务状态
enum CacheTaskStatus {
  /// 等待中
  pending,

  /// 运行中
  running,

  /// 已暂停
  paused,

  /// 已完成
  completed,

  /// 已失败
  failed,

  /// 已取消
  cancelled,
}

/// 缓存统计信息模型
@JsonSerializable()
class CacheStatistics {
  /// 总缓存大小（字节）
  final int totalSize;

  /// 缓存文件数量
  final int fileCount;

  /// 缓存书籍数量
  final int bookCount;

  /// 各书籍的缓存信息
  final Map<String, BookCacheInfo> bookCaches;

  /// 统计时间
  final DateTime statisticsTime;

  CacheStatistics({
    required this.totalSize,
    required this.fileCount,
    required this.bookCount,
    required this.bookCaches,
    required this.statisticsTime,
  });

  factory CacheStatistics.fromJson(Map<String, dynamic> json) =>
      _$CacheStatisticsFromJson(json);

  Map<String, dynamic> toJson() => _$CacheStatisticsToJson(this);

  /// 格式化总大小
  String get formattedTotalSize {
    if (totalSize < 1024) {
      return '$totalSize B';
    } else if (totalSize < 1024 * 1024) {
      return '${(totalSize / 1024).toStringAsFixed(2)} KB';
    } else if (totalSize < 1024 * 1024 * 1024) {
      return '${(totalSize / 1024 / 1024).toStringAsFixed(2)} MB';
    } else {
      return '${(totalSize / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
  }

  /// 平均每本书缓存大小
  double get averageSizePerBook {
    if (bookCount == 0) return 0;
    return totalSize / bookCount;
  }

  /// 平均每个文件大小
  double get averageSizePerFile {
    if (fileCount == 0) return 0;
    return totalSize / fileCount;
  }
}

/// 书籍缓存信息
@JsonSerializable()
class BookCacheInfo {
  /// 书籍URL
  final String bookUrl;

  /// 书籍名称
  final String bookName;

  /// 作者
  final String? author;

  /// 封面URL
  final String? coverUrl;

  /// 缓存大小（字节）
  final int cacheSize;

  /// 缓存章节数量
  final int cachedChapterCount;

  /// 总章节数量
  final int totalChapterCount;

  /// 最后缓存时间
  final DateTime? lastCacheTime;

  BookCacheInfo({
    required this.bookUrl,
    required this.bookName,
    this.author,
    this.coverUrl,
    required this.cacheSize,
    required this.cachedChapterCount,
    required this.totalChapterCount,
    this.lastCacheTime,
  });

  factory BookCacheInfo.fromJson(Map<String, dynamic> json) =>
      _$BookCacheInfoFromJson(json);

  Map<String, dynamic> toJson() => _$BookCacheInfoToJson(this);

  /// 缓存进度百分比（0-100）
  double get cacheProgress {
    if (totalChapterCount == 0) return 0;
    return (cachedChapterCount / totalChapterCount * 100);
  }

  /// 格式化缓存大小
  String get formattedCacheSize {
    if (cacheSize < 1024) {
      return '$cacheSize B';
    } else if (cacheSize < 1024 * 1024) {
      return '${(cacheSize / 1024).toStringAsFixed(2)} KB';
    } else {
      return '${(cacheSize / 1024 / 1024).toStringAsFixed(2)} MB';
    }
  }

  /// 是否已全部缓存
  bool get isFullyCached => cachedChapterCount == totalChapterCount;

  /// 是否部分缓存
  bool get isPartiallyCached =>
      cachedChapterCount > 0 && cachedChapterCount < totalChapterCount;
}
