import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/preload_task.dart';
import 'package:legado_ios/services/cache/preload_manager.dart';

/// 预加载Provider
/// 管理预加载的状态和配置
class PreloadProvider with ChangeNotifier {
  final PreloadManager _preloadManager;

  // 配置
  PreloadConfig _config = const PreloadConfig();

  // 任务列表
  final List<PreloadTask> _tasks = <PreloadTask>[];

  // 统计信息
  PreloadStatistics _statistics = const PreloadStatistics();

  // 订阅
  StreamSubscription<PreloadTask>? _taskSubscription;
  StreamSubscription<PreloadStatistics>? _statisticsSubscription;

  // 是否正在加载
  bool _isLoading = false;
  bool _disposed = false;

  /// 构造函数
  PreloadProvider({required PreloadManager preloadManager})
    : _preloadManager = preloadManager {
    _initialize();
  }

  /// 获取配置
  PreloadConfig get config => _config;

  /// 获取任务列表
  List<PreloadTask> get tasks => List<PreloadTask>.unmodifiable(_tasks);

  /// 获取统计信息
  PreloadStatistics get statistics => _statistics;

  /// 是否正在加载
  bool get isLoading => _isLoading;

  /// 是否启用
  bool get isEnabled => _config.enabled;

  /// 初始化
  Future<void> _initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      // 初始化管理器
      await _preloadManager.initialize();

      if (_disposed) return;
      _config = _preloadManager.getConfig();
      _statistics = _preloadManager.preloadService.statistics;
      _tasks.addAll(_preloadManager.preloadService.tasks);

      // 订阅任务更新
      _taskSubscription = _preloadManager.taskUpdates.listen((
        PreloadTask task,
      ) {
        _updateTask(task);
      });

      // 订阅统计信息更新
      _statisticsSubscription = _preloadManager.statisticsUpdates.listen((
        PreloadStatistics stats,
      ) {
        _statistics = stats;
        notifyListeners();
      });
    } catch (e) {
      AppLogger.instance.debug('初始化预加载Provider失败: $e');
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// 更新任务
  void _updateTask(PreloadTask task) {
    if (task.status == PreloadTaskStatus.canceled) {
      _tasks.removeWhere((other) => other.id == task.id);
      notifyListeners();
      return;
    }
    final int index = _tasks.indexWhere((PreloadTask t) => t.id == task.id);
    if (index >= 0) {
      _tasks[index] = task;
    } else {
      _tasks.add(task);
    }

    while (_tasks.length > 100) {
      final oldest = _tasks.indexWhere((item) => item.isFinished);
      if (oldest == -1) break;
      _tasks.removeAt(oldest);
    }

    notifyListeners();
  }

  /// 更新配置
  Future<bool> updateConfig(PreloadConfig newConfig) async {
    _isLoading = true;
    notifyListeners();

    try {
      final bool success = await _preloadManager.updateConfig(newConfig);
      if (success) _config = newConfig;
      return success;
    } catch (e) {
      AppLogger.instance.debug('更新预加载配置失败: $e');
      return false;
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// 启用预加载
  Future<bool> enable() async {
    return await updateConfig(_config.copyWith(enabled: true));
  }

  /// 禁用预加载
  Future<bool> disable() async {
    return await updateConfig(_config.copyWith(enabled: false));
  }

  /// 设置预加载章节数
  Future<bool> setChapterCount(int count) async {
    return await updateConfig(_config.copyWith(chapterCount: count));
  }

  /// 设置预加载策略
  Future<bool> setStrategy(PreloadStrategy strategy) async {
    return await updateConfig(_config.copyWith(strategy: strategy));
  }

  /// 设置WiFi限制
  Future<bool> setWifiOnly(bool wifiOnly) async {
    return await updateConfig(_config.copyWith(wifiOnly: wifiOnly));
  }

  /// 设置低电量暂停
  Future<bool> setPauseOnLowBattery(bool pause) async {
    return await updateConfig(_config.copyWith(pauseOnLowBattery: pause));
  }

  /// 设置低电量阈值
  Future<bool> setLowBatteryThreshold(int threshold) async {
    return await updateConfig(_config.copyWith(lowBatteryThreshold: threshold));
  }

  /// 设置内存限制
  Future<bool> setMemoryLimit(int limitMB) async {
    return await updateConfig(_config.copyWith(memoryLimitMB: limitMB));
  }

  /// 设置是否预加载图片
  Future<bool> setPreloadImages(bool enabled) async {
    return await updateConfig(_config.copyWith(preloadImages: enabled));
  }

  /// 设置图片预加载数量
  Future<bool> setImageCount(int count) async {
    return await updateConfig(_config.copyWith(imageCount: count));
  }

  /// 设置最大并发下载数
  Future<bool> setMaxConcurrentDownloads(int count) async {
    return await updateConfig(_config.copyWith(maxConcurrentDownloads: count));
  }

  /// 设置空闲预加载
  Future<bool> setEnableIdlePreload(bool enabled) async {
    return await updateConfig(_config.copyWith(enableIdlePreload: enabled));
  }

  /// 设置空闲延迟
  Future<bool> setIdleDelay(int seconds) async {
    return await updateConfig(_config.copyWith(idleDelaySeconds: seconds));
  }

  /// 触发预加载
  Future<void> triggerPreload(Book book, int currentChapterIndex) async {
    await _preloadManager.triggerPreload(book, currentChapterIndex);
  }

  /// 更新阅读速度
  void updateReadingSpeed(int charsRead, int durationMs) {
    _preloadManager.updateReadingSpeed(charsRead, durationMs);
  }

  /// 取消书籍的所有预加载任务
  void cancelBookTasks(String bookUrl) {
    _preloadManager.cancelBookTasks(bookUrl);
    _tasks.removeWhere((PreloadTask t) => t.bookUrl == bookUrl);
    notifyListeners();
  }

  /// 获取书籍的任务列表
  List<PreloadTask> getBookTasks(String bookUrl) {
    return _tasks.where((PreloadTask t) => t.bookUrl == bookUrl).toList();
  }

  /// 获取进行中的任务
  List<PreloadTask> get runningTasks {
    return _tasks
        .where((PreloadTask t) => t.status == PreloadTaskStatus.inProgress)
        .toList();
  }

  /// 获取等待中的任务
  List<PreloadTask> get pendingTasks {
    return _tasks
        .where((PreloadTask t) => t.status == PreloadTaskStatus.pending)
        .toList();
  }

  /// 获取已完成的任务
  List<PreloadTask> get completedTasks {
    return _tasks
        .where((PreloadTask t) => t.status == PreloadTaskStatus.completed)
        .toList();
  }

  /// 获取失败的任务
  List<PreloadTask> get failedTasks {
    return _tasks
        .where((PreloadTask t) => t.status == PreloadTaskStatus.failed)
        .toList();
  }

  /// 清除已完成的任务
  void clearCompletedTasks() {
    _tasks.removeWhere((PreloadTask t) => t.isFinished);
    notifyListeners();
  }

  /// 获取预加载状态摘要
  String getStatusSummary() {
    final int total = _tasks.length;
    final int running = runningTasks.length;
    final int pending = pendingTasks.length;
    final int completed = completedTasks.length;
    final int failed = failedTasks.length;

    if (total == 0) {
      return '无预加载任务';
    }

    final StringBuffer buffer = StringBuffer();
    if (running > 0) {
      buffer.write('进行中: $running');
    }
    if (pending > 0) {
      if (buffer.isNotEmpty) {
        buffer.write(', ');
      }
      buffer.write('等待: $pending');
    }
    if (completed > 0) {
      if (buffer.isNotEmpty) {
        buffer.write(', ');
      }
      buffer.write('完成: $completed');
    }
    if (failed > 0) {
      if (buffer.isNotEmpty) {
        buffer.write(', ');
      }
      buffer.write('失败: $failed');
    }

    return buffer.toString();
  }

  /// 获取格式化的内存使用
  String getFormattedMemoryUsage() {
    final int bytes = _statistics.totalBytes;
    if (bytes < 1024) {
      return '$bytes B';
    } else if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
  }

  @override
  void dispose() {
    _taskSubscription?.cancel();
    _statisticsSubscription?.cancel();
    _disposed = true;
    super.dispose();
  }
}
