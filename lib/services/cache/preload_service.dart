import 'dart:async';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/preload_task.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';

/// 预加载服务
/// 负责智能预加载章节内容和图片
class PreloadService {
  final ChapterRepository _chapterRepository;
  final BookRepository _bookRepository;
  final ChapterCacheService _cacheService;
  final Battery _battery;
  final Connectivity _connectivity;

  // Configuration
  PreloadConfig _config = const PreloadConfig();

  // Task queue (sorted by priority)
  final List<PreloadTask> _taskQueue = <PreloadTask>[];

  // Running tasks
  final Map<String, PreloadTask> _runningTasks = <String, PreloadTask>{};

  // Completed tasks cache (last 100)
  final List<PreloadTask> _completedTasks = <PreloadTask>[];
  static const int maxCompletedTasksCache = 100;

  // Task controller
  final StreamController<PreloadTask> _taskUpdateController =
      StreamController<PreloadTask>.broadcast();

  // Statistics controller
  final StreamController<PreloadStatistics> _statisticsController =
      StreamController<PreloadStatistics>.broadcast();

  // Idle timer
  Timer? _idleTimer;

  // Is running
  bool _isRunning = false;

  // Reading speed statistics (chars/sec)
  double _readingSpeedCPS = 20.0; // Default 20 chars/sec
  final List<double> _speedSamples = <double>[];
  static const int maxSpeedSamples = 10;

  PreloadService({
    required ChapterRepository chapterRepository,
    required BookRepository bookRepository,
    required ChapterCacheService chapterCacheService,
    required Battery battery,
    required Connectivity connectivity,
  }) : _chapterRepository = chapterRepository,
       _bookRepository = bookRepository,
       _cacheService = chapterCacheService,
       _battery = battery,
       _connectivity = connectivity;

  /// 获取任务更新流
  Stream<PreloadTask> get taskUpdates => _taskUpdateController.stream;

  /// 获取统计信息流
  Stream<PreloadStatistics> get statisticsUpdates =>
      _statisticsController.stream;

  /// 获取当前配置
  PreloadConfig get config => _config;

  /// 更新配置
  void updateConfig(PreloadConfig newConfig) {
    _config = newConfig;
    if (!newConfig.enabled) {
      stop();
    }
  }

  /// 预先加载图片资源
  ///
  /// 注意：项目已使用 CachedNetworkImage 库处理图片缓存，该库提供了成熟的缓存方案。
  /// 图片预加载应在 UI 层使用 CachedNetworkImage.precacheImage() 或相关 API 实现。
  ///
  /// 参考：lib/widgets/cover_image_view.dart 中的图片加载实现
  Future<void> preloadImages(List<String> imageUrls) async {
    if (imageUrls.isEmpty) {
      return;
    }

    // 项目使用 CachedNetworkImage，图片缓存由该库自动处理
    // 如需主动预加载，应在 UI 层调用 CachedNetworkImage.precacheImage()
    // 这里仅作为占位，保持接口一致性
  }

  /// 启动预加载服务
  Future<void> start() async {
    if (_isRunning) {
      return;
    }
    _isRunning = true;
    _processQueue();
  }

  /// 停止预加载服务
  void stop() {
    _isRunning = false;
    _taskQueue.clear();
    _runningTasks.clear();
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// 根据当前阅读位置触发预加载
  /// [book] 当前书籍
  /// [currentChapterIndex] 当前章节索引
  Future<void> triggerPreload(Book book, int currentChapterIndex) async {
    if (!_config.enabled) {
      return;
    }

    // 检查网络和电池状态
    if (!await _checkConditions()) {
      return;
    }

    // 取消空闲定时器
    _idleTimer?.cancel();

    // 根据策略计算需要预加载的章节
    final List<int> chapterIndexes = _calculatePreloadChapters(
      book,
      currentChapterIndex,
    );

    // 创建预加载任务
    for (final int index in chapterIndexes) {
      await _createPreloadTask(book, index);
    }

    // 启动处理队列
    if (!_isRunning) {
      start();
    }

    // 设置空闲定时器
    if (_config.enableIdlePreload) {
      _scheduleIdlePreload(book, currentChapterIndex);
    }
  }

  /// 计算需要预加载的章节索引列表
  List<int> _calculatePreloadChapters(Book book, int currentChapterIndex) {
    final List<int> indexes = <int>[];

    switch (_config.strategy) {
      case PreloadStrategy.sequential:
        // 顺序预加载：向后N章
        final int endIndex = (currentChapterIndex + 1 + _config.chapterCount)
            .clamp(0, book.totalChapterNum);
        for (int i = currentChapterIndex + 1; i < endIndex; i++) {
          indexes.add(i);
        }
        break;

      case PreloadStrategy.smart:
        // 智能预加载：基于阅读速度动态调整
        final int smartCount = _calculateSmartPreloadCount();
        final int endIndex = (currentChapterIndex + 1 + smartCount).clamp(
          0,
          book.totalChapterNum,
        );
        for (int i = currentChapterIndex + 1; i < endIndex; i++) {
          indexes.add(i);
        }

        // 同时预加载前一章（如果未缓存）
        if (currentChapterIndex > 0) {
          indexes.add(currentChapterIndex - 1);
        }
        break;

      case PreloadStrategy.aggressive:
        // 激进预加载：更多章节
        final int aggressiveCount = _config.chapterCount * 2;
        final int endIndex = (currentChapterIndex + 1 + aggressiveCount).clamp(
          0,
          book.totalChapterNum,
        );
        for (int i = currentChapterIndex + 1; i < endIndex; i++) {
          indexes.add(i);
        }

        // 预加载前面章节
        final int startIndex = (currentChapterIndex - 2).clamp(
          0,
          currentChapterIndex,
        );
        for (int i = startIndex; i < currentChapterIndex; i++) {
          indexes.add(i);
        }
        break;
    }

    return indexes;
  }

  /// 基于阅读速度计算智能预加载数量
  int _calculateSmartPreloadCount() {
    // 根据阅读速度调整预加载数量
    // 阅读速度越快，预加载越多
    if (_readingSpeedCPS > 50) {
      return _config.chapterCount * 2;
    } else if (_readingSpeedCPS > 30) {
      return (_config.chapterCount * 1.5).round();
    } else {
      return _config.chapterCount;
    }
  }

  /// 更新阅读速度统计
  void updateReadingSpeed(int charsRead, int durationMs) {
    if (durationMs <= 0) {
      return;
    }

    final double speedCPS = (charsRead / durationMs) * 1000;
    _speedSamples.add(speedCPS);

    // 保持最近的样本
    if (_speedSamples.length > maxSpeedSamples) {
      _speedSamples.removeAt(0);
    }

    // 计算平均速度
    _readingSpeedCPS =
        _speedSamples.reduce((double a, double b) => a + b) /
        _speedSamples.length;
  }

  /// 创建预加载任务
  Future<void> _createPreloadTask(Book book, int chapterIndex) async {
    // 检查是否已在队列或正在执行
    final String taskId = '${book.bookUrl}_$chapterIndex';
    if (_taskQueue.any((PreloadTask t) => t.id == taskId) ||
        _runningTasks.containsKey(taskId)) {
      return;
    }

    // 获取章节信息
    final BookChapter? chapter = await _chapterRepository.getChapterByIndex(
      book.bookUrl,
      chapterIndex,
    );
    if (chapter == null || await _cacheService.isOnlineChapterCached(book, chapter)) {
      return;
    }

    // 计算优先级
    final PreloadPriority priority = _calculatePriority(book, chapterIndex);

    // 创建任务
    final PreloadTask task = PreloadTask(
      id: taskId,
      bookUrl: book.bookUrl,
      chapterIndex: chapterIndex,
      chapterTitle: chapter.title,
      priority: priority,
      createdAt: DateTime.now(),
    );

    // 按优先级插入队列
    _insertTaskByPriority(task);
  }

  /// 计算任务优先级
  PreloadPriority _calculatePriority(Book book, int chapterIndex) {
    final int currentIndex = book.durChapterIndex;
    final int distance = (chapterIndex - currentIndex).abs();

    if (distance <= 1) {
      return PreloadPriority.urgent;
    } else if (distance <= 3) {
      return PreloadPriority.high;
    } else if (distance <= 5) {
      return PreloadPriority.normal;
    } else {
      return PreloadPriority.low;
    }
  }

  /// 按优先级插入任务
  void _insertTaskByPriority(PreloadTask task) {
    int insertIndex = 0;
    for (int i = 0; i < _taskQueue.length; i++) {
      if (task.priority.index > _taskQueue[i].priority.index) {
        insertIndex = i;
        break;
      }
      insertIndex = i + 1;
    }
    _taskQueue.insert(insertIndex, task);
  }

  /// 处理任务队列
  Future<void> _processQueue() async {
    while (_isRunning) {
      // 检查并发限制
      if (_runningTasks.length >= _config.maxConcurrentDownloads) {
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }

      // 检查队列
      if (_taskQueue.isEmpty) {
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }

      // 检查条件
      if (!await _checkConditions()) {
        await Future<void>.delayed(const Duration(seconds: 5));
        continue;
      }

      // 取出最高优先级任务
      final PreloadTask task = _taskQueue.removeAt(0);

      // 执行任务（不等待，并发执行）
      _executeTask(task);
    }
  }

  /// 执行单个任务
  Future<void> _executeTask(PreloadTask task) async {
    // 标记为运行中
    _runningTasks[task.id] = task;
    final PreloadTask updatedTask = task.copyWith(
      status: PreloadTaskStatus.inProgress,
      startedAt: DateTime.now(),
    );
    _updateTask(updatedTask);

    try {
      // 获取书籍信息
      final Book? book = await _bookRepository.getBookByUrl(task.bookUrl);
      if (book == null) {
        throw Exception('书籍不存在');
      }

      // 获取章节信息
      final BookChapter? chapter = await _chapterRepository.getChapterByIndex(
        task.bookUrl,
        task.chapterIndex,
      );
      if (chapter == null) {
        throw Exception('章节不存在');
      }

      // 获取下一章节URL（用于多页内容边界检测）
      String? nextChapterUrl;
      if (task.chapterIndex + 1 < book.totalChapterNum) {
        final BookChapter? nextChapter = await _chapterRepository
            .getChapterByIndex(task.bookUrl, task.chapterIndex + 1);
        nextChapterUrl = nextChapter?.url;
      }

      // Fetch once. Only the body accepted by the chapter cache can be used
      // for image preloading or count towards a completed task.
      final content = await _cacheService.getChapterContent(
        book,
        chapter,
        nextChapterUrl: nextChapterUrl,
      );
      if (content == null) throw Exception('章节正文不可用');

      // 预加载图片（如果启用）
      int imageCount = 0;
      int downloadedImages = 0;
      if (_config.preloadImages) {
        final List<String> imageUrls = _extractImageUrls(content);
        imageCount = imageUrls.length.clamp(0, _config.imageCount);
        downloadedImages = await _preloadImages(
          imageUrls.take(_config.imageCount).toList(),
        );
      }

      // 标记为完成
      final PreloadTask completedTask = updatedTask.copyWith(
        status: PreloadTaskStatus.completed,
        progress: 1.0,
        completedAt: DateTime.now(),
        contentSize: content.length,
        imageCount: imageCount,
        downloadedImages: downloadedImages,
      );
      _updateTask(completedTask);
      _addToCompletedTasks(completedTask);
    } catch (e) {
      // 标记为失败
      final PreloadTask failedTask = updatedTask.copyWith(
        status: PreloadTaskStatus.failed,
        errorMessage: e.toString(),
        completedAt: DateTime.now(),
        retryCount: task.retryCount + 1,
      );
      _updateTask(failedTask);

      // 如果可以重试，重新加入队列
      if (failedTask.canRetry) {
        _taskQueue.add(failedTask);
      } else {
        _addToCompletedTasks(failedTask);
      }
    } finally {
      _runningTasks.remove(task.id);
      _updateStatistics();
    }
  }

  /// 检查预加载条件（网络、电池）
  Future<bool> _checkConditions() async {
    // 检查WiFi限制
    if (_config.wifiOnly) {
      final List<ConnectivityResult> results = await _connectivity
          .checkConnectivity();
      if (!results.contains(ConnectivityResult.wifi)) {
        return false;
      }
    }

    // 检查电池状态
    if (_config.pauseOnLowBattery) {
      final int batteryLevel = await _battery.batteryLevel;
      if (batteryLevel < _config.lowBatteryThreshold) {
        return false;
      }
    }

    return true;
  }

  /// 提取内容中的图片URL
  List<String> _extractImageUrls(String content) {
    final List<String> urls = <String>[];
    final RegExp imgRegex = RegExp(
      r'<img[^>]+src="([^"]+)"',
      caseSensitive: false,
    );
    final Iterable<RegExpMatch> matches = imgRegex.allMatches(content);

    for (final RegExpMatch match in matches) {
      final String? url = match.group(1);
      if (url != null && url.isNotEmpty) {
        urls.add(url);
      }
    }

    return urls;
  }

  /// 预加载图片
  ///
  /// 图片缓存由 CachedNetworkImage 库自动处理，无需手动实现下载逻辑。
  /// 返回需要预加载的图片数量（用于统计）。
  Future<int> _preloadImages(List<String> imageUrls) async {
    // 图片缓存由 CachedNetworkImage 库在 UI 层自动处理
    // 这里仅返回计数，用于任务统计
    return imageUrls.length;
  }

  /// 更新任务状态
  void _updateTask(PreloadTask task) {
    _runningTasks[task.id] = task;
    _taskUpdateController.add(task);
  }

  /// 添加到已完成任务缓存
  void _addToCompletedTasks(PreloadTask task) {
    _completedTasks.add(task);
    if (_completedTasks.length > maxCompletedTasksCache) {
      _completedTasks.removeAt(0);
    }
  }

  /// 更新统计信息
  void _updateStatistics() {
    final PreloadStatistics stats = _calculateStatistics();
    _statisticsController.add(stats);
  }

  /// 计算统计信息
  PreloadStatistics _calculateStatistics() {
    final int totalTasks =
        _taskQueue.length + _runningTasks.length + _completedTasks.length;
    final int completedCount = _completedTasks
        .where((PreloadTask t) => t.status == PreloadTaskStatus.completed)
        .length;
    final int failedCount = _completedTasks
        .where((PreloadTask t) => t.status == PreloadTaskStatus.failed)
        .length;
    final int pendingCount = _taskQueue.length;
    final int inProgressCount = _runningTasks.length;

    int totalBytes = 0;
    int downloadedBytes = 0;
    int totalImages = 0;
    int downloadedImages = 0;
    int totalDuration = 0;
    int completedWithDuration = 0;

    for (final PreloadTask task in _completedTasks) {
      totalBytes += task.contentSize;
      if (task.status == PreloadTaskStatus.completed) {
        downloadedBytes += task.contentSize;
      }
      totalImages += task.imageCount;
      downloadedImages += task.downloadedImages;

      final int? duration = task.durationMs;
      if (duration != null) {
        totalDuration += duration;
        completedWithDuration++;
      }
    }

    final int averageDuration = completedWithDuration > 0
        ? totalDuration ~/ completedWithDuration
        : 0;

    return PreloadStatistics(
      totalTasks: totalTasks,
      completedTasks: completedCount,
      failedTasks: failedCount,
      pendingTasks: pendingCount,
      inProgressTasks: inProgressCount,
      totalBytes: totalBytes,
      downloadedBytes: downloadedBytes,
      totalImages: totalImages,
      downloadedImages: downloadedImages,
      averageDurationMs: averageDuration,
    );
  }

  /// 调度空闲预加载
  void _scheduleIdlePreload(Book book, int currentChapterIndex) {
    _idleTimer?.cancel();
    _idleTimer = Timer(Duration(seconds: _config.idleDelaySeconds), () {
      // 空闲时预加载更多章节
      final List<int> extraIndexes = <int>[];
      final int maxIndex = (currentChapterIndex + _config.chapterCount * 2)
          .clamp(0, book.totalChapterNum);
      for (
        int i = currentChapterIndex + _config.chapterCount + 1;
        i < maxIndex;
        i++
      ) {
        extraIndexes.add(i);
      }

      for (final int index in extraIndexes) {
        _createPreloadTask(book, index);
      }
    });
  }

  /// 取消书籍的所有预加载任务
  void cancelBookTasks(String bookUrl) {
    _taskQueue.removeWhere((PreloadTask task) => task.bookUrl == bookUrl);
    final List<String> runningTaskIds = _runningTasks.keys
        .where((String id) => id.startsWith(bookUrl))
        .toList();
    for (final String id in runningTaskIds) {
      _runningTasks.remove(id);
    }
  }

  /// 清理资源
  void dispose() {
    stop();
    _taskUpdateController.close();
    _statisticsController.close();
  }
}
