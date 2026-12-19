import 'package:json_annotation/json_annotation.dart';

part 'preload_task.g.dart';

/// 预加载任务状态
enum PreloadTaskStatus {
  /// 等待中
  pending,

  /// 进行中
  inProgress,

  /// 已完成
  completed,

  /// 失败
  failed,

  /// 已取消
  canceled,
}

/// 预加载任务优先级
enum PreloadPriority {
  /// 低优先级
  low,

  /// 普通优先级
  normal,

  /// 高优先级
  high,

  /// 紧急优先级（当前章节的前后章节）
  urgent,
}

/// 预加载任务
/// 表示单个章节的预加载任务
@JsonSerializable()
class PreloadTask {
  /// 构造函数
  const PreloadTask({
    required this.id,
    required this.bookUrl,
    required this.chapterIndex,
    required this.chapterTitle,
    this.status = PreloadTaskStatus.pending,
    this.priority = PreloadPriority.normal,
    this.progress = 0.0,
    this.errorMessage,
    this.createdAt,
    this.startedAt,
    this.completedAt,
    this.retryCount = 0,
    this.contentSize = 0,
    this.imageCount = 0,
    this.downloadedImages = 0,
  });

  /// 任务ID
  final String id;

  /// 书籍URL
  final String bookUrl;

  /// 章节索引
  final int chapterIndex;

  /// 章节标题
  final String chapterTitle;

  /// 任务状态
  final PreloadTaskStatus status;

  /// 任务优先级
  final PreloadPriority priority;

  /// 进度 (0.0 - 1.0)
  final double progress;

  /// 错误信息
  final String? errorMessage;

  /// 创建时间
  final DateTime? createdAt;

  /// 开始时间
  final DateTime? startedAt;

  /// 完成时间
  final DateTime? completedAt;

  /// 重试次数
  final int retryCount;

  /// 内容大小（字节）
  final int contentSize;

  /// 图片数量
  final int imageCount;

  /// 已下载图片数
  final int downloadedImages;

  /// 从 JSON 创建
  factory PreloadTask.fromJson(Map<String, dynamic> json) =>
      _$PreloadTaskFromJson(json);

  /// 转换为 JSON
  Map<String, dynamic> toJson() => _$PreloadTaskToJson(this);

  /// 复制并修改
  PreloadTask copyWith({
    String? id,
    String? bookUrl,
    int? chapterIndex,
    String? chapterTitle,
    PreloadTaskStatus? status,
    PreloadPriority? priority,
    double? progress,
    String? errorMessage,
    DateTime? createdAt,
    DateTime? startedAt,
    DateTime? completedAt,
    int? retryCount,
    int? contentSize,
    int? imageCount,
    int? downloadedImages,
  }) {
    return PreloadTask(
      id: id ?? this.id,
      bookUrl: bookUrl ?? this.bookUrl,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      progress: progress ?? this.progress,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt ?? this.createdAt,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      retryCount: retryCount ?? this.retryCount,
      contentSize: contentSize ?? this.contentSize,
      imageCount: imageCount ?? this.imageCount,
      downloadedImages: downloadedImages ?? this.downloadedImages,
    );
  }

  /// 是否可以重试
  bool get canRetry => retryCount < 3 && status == PreloadTaskStatus.failed;

  /// 是否完成（成功或失败）
  bool get isFinished =>
      status == PreloadTaskStatus.completed ||
      status == PreloadTaskStatus.failed ||
      status == PreloadTaskStatus.canceled;

  /// 耗时（毫秒）
  int? get durationMs {
    if (startedAt == null || completedAt == null) {
      return null;
    }
    return completedAt!.difference(startedAt!).inMilliseconds;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is PreloadTask && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'PreloadTask('
        'id: $id, '
        'bookUrl: $bookUrl, '
        'chapterIndex: $chapterIndex, '
        'chapterTitle: $chapterTitle, '
        'status: $status, '
        'priority: $priority, '
        'progress: $progress, '
        'errorMessage: $errorMessage, '
        'retryCount: $retryCount'
        ')';
  }
}

/// 预加载统计信息
class PreloadStatistics {
  /// 构造函数
  const PreloadStatistics({
    this.totalTasks = 0,
    this.completedTasks = 0,
    this.failedTasks = 0,
    this.pendingTasks = 0,
    this.inProgressTasks = 0,
    this.totalBytes = 0,
    this.downloadedBytes = 0,
    this.totalImages = 0,
    this.downloadedImages = 0,
    this.averageDurationMs = 0,
  });

  /// 总任务数
  final int totalTasks;

  /// 完成任务数
  final int completedTasks;

  /// 失败任务数
  final int failedTasks;

  /// 等待任务数
  final int pendingTasks;

  /// 进行中任务数
  final int inProgressTasks;

  /// 总字节数
  final int totalBytes;

  /// 已下载字节数
  final int downloadedBytes;

  /// 总图片数
  final int totalImages;

  /// 已下载图片数
  final int downloadedImages;

  /// 平均耗时（毫秒）
  final int averageDurationMs;

  /// 成功率
  double get successRate {
    if (totalTasks == 0) {
      return 0.0;
    }
    return completedTasks / totalTasks;
  }

  /// 总进度
  double get overallProgress {
    if (totalBytes == 0) {
      return 0.0;
    }
    return downloadedBytes / totalBytes;
  }

  /// 复制并修改
  PreloadStatistics copyWith({
    int? totalTasks,
    int? completedTasks,
    int? failedTasks,
    int? pendingTasks,
    int? inProgressTasks,
    int? totalBytes,
    int? downloadedBytes,
    int? totalImages,
    int? downloadedImages,
    int? averageDurationMs,
  }) {
    return PreloadStatistics(
      totalTasks: totalTasks ?? this.totalTasks,
      completedTasks: completedTasks ?? this.completedTasks,
      failedTasks: failedTasks ?? this.failedTasks,
      pendingTasks: pendingTasks ?? this.pendingTasks,
      inProgressTasks: inProgressTasks ?? this.inProgressTasks,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalImages: totalImages ?? this.totalImages,
      downloadedImages: downloadedImages ?? this.downloadedImages,
      averageDurationMs: averageDurationMs ?? this.averageDurationMs,
    );
  }

  @override
  String toString() {
    return 'PreloadStatistics('
        'totalTasks: $totalTasks, '
        'completedTasks: $completedTasks, '
        'failedTasks: $failedTasks, '
        'successRate: ${(successRate * 100).toStringAsFixed(1)}%, '
        'overallProgress: ${(overallProgress * 100).toStringAsFixed(1)}%'
        ')';
  }
}
