import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/reading_progress.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 阅读进度管理器
class ReadingProgressManager extends ChangeNotifier {
  final DatabaseService _databaseService = DatabaseService();

  ReadingProgress? _currentProgress;
  DateTime? _sessionStartTime;
  int _sessionReadTime = 0;

  ReadingProgress? get currentProgress => _currentProgress;
  int get sessionReadTime => _sessionReadTime;
  bool get hasProgress => _currentProgress != null;

  /// 初始化进度管理器
  Future<void> initialize(String bookUrl) async {
    try {
      _currentProgress = await _databaseService.getReadingProgress(bookUrl);
      _sessionStartTime = DateTime.now();
      _sessionReadTime = 0;
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('初始化阅读进度失败: $e');
    }
  }

  /// 保存阅读进度
  Future<void> saveProgress({
    required String bookUrl,
    required int chapterIndex,
    required int pageIndex,
    required int characterIndex,
    required double progress,
  }) async {
    try {
      final now = DateTime.now();

      // 计算本次阅读时间
      int additionalReadTime = 0;
      if (_sessionStartTime != null) {
        additionalReadTime = now.difference(_sessionStartTime!).inSeconds;
        _sessionReadTime += additionalReadTime;
      }

      final newProgress = ReadingProgress(
        bookUrl: bookUrl,
        chapterIndex: chapterIndex,
        pageIndex: pageIndex,
        characterIndex: characterIndex,
        progress: progress,
        lastReadTime: now,
        totalReadTime:
            (_currentProgress?.totalReadTime ?? 0) + additionalReadTime,
      );

      await _databaseService.saveReadingProgress(newProgress);
      _currentProgress = newProgress;
      _sessionStartTime = now;

      AppLogger.instance.debug('保存阅读进度: $newProgress');
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('保存阅读进度失败: $e');
    }
  }

  /// 更新阅读进度（通用方法）
  Future<void> updateProgress({
    required int chapterIndex,
    required int pageIndex,
    required int chapterPos,
  }) async {
    if (_currentProgress == null) return;

    await saveProgress(
      bookUrl: _currentProgress!.bookUrl,
      chapterIndex: chapterIndex,
      pageIndex: pageIndex,
      characterIndex: chapterPos,
      progress: _currentProgress!.progress,
    );
  }

  /// 更新章节进度
  Future<void> updateChapterProgress({
    required String bookUrl,
    required int chapterIndex,
    required List<BookChapter> allChapters,
  }) async {
    if (allChapters.isEmpty) return;

    final totalChapters = allChapters.length;
    final progress = (chapterIndex + 1) / totalChapters;

    await saveProgress(
      bookUrl: bookUrl,
      chapterIndex: chapterIndex,
      pageIndex: 0,
      characterIndex: 0,
      progress: progress,
    );
  }

  /// 更新页面进度
  Future<void> updatePageProgress({
    required String bookUrl,
    required int chapterIndex,
    required int pageIndex,
    required int totalPages,
    required List<BookChapter> allChapters,
  }) async {
    if (allChapters.isEmpty || totalPages <= 0) return;

    // 计算章节内进度
    final pageProgress = (pageIndex + 1) / totalPages;

    // 计算整本书进度
    final totalChapters = allChapters.length;
    final chapterProgress = chapterIndex / totalChapters;
    final chapterWeight = 1.0 / totalChapters;
    final overallProgress = chapterProgress + (pageProgress * chapterWeight);

    await saveProgress(
      bookUrl: bookUrl,
      chapterIndex: chapterIndex,
      pageIndex: pageIndex,
      characterIndex: 0,
      progress: overallProgress.clamp(0.0, 1.0),
    );
  }

  /// 更新字符进度
  Future<void> updateCharacterProgress({
    required String bookUrl,
    required int chapterIndex,
    required int pageIndex,
    required int characterIndex,
    required int totalCharacters,
    required List<BookChapter> allChapters,
  }) async {
    if (allChapters.isEmpty || totalCharacters <= 0) return;

    // 这里可以实现更精确的字符级别进度计算
    // 暂时使用页面进度
    await updatePageProgress(
      bookUrl: bookUrl,
      chapterIndex: chapterIndex,
      pageIndex: pageIndex,
      totalPages: 1, // 假设当前是单页
      allChapters: allChapters,
    );
  }

  /// 获取阅读统计信息
  Future<ReadingStats> getReadingStats(String bookUrl) async {
    try {
      final progress = await _databaseService.getReadingProgress(bookUrl);
      if (progress == null) {
        return ReadingStats.empty();
      }

      return ReadingStats(
        totalReadTime: progress.totalReadTime,
        sessionReadTime: _sessionReadTime,
        lastReadTime: progress.lastReadTime,
        progress: progress.progress,
        chapterIndex: progress.chapterIndex,
        pageIndex: progress.pageIndex,
      );
    } catch (e) {
      AppLogger.instance.debug('获取阅读统计失败: $e');
      return ReadingStats.empty();
    }
  }

  /// 重置进度
  Future<void> resetProgress(String bookUrl) async {
    try {
      await _databaseService.deleteReadingProgress(bookUrl);
      _currentProgress = null;
      _sessionStartTime = null;
      _sessionReadTime = 0;
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('重置阅读进度失败: $e');
    }
  }

  /// 暂停阅读会话
  void pauseSession() {
    if (_sessionStartTime != null) {
      final sessionTime = DateTime.now()
          .difference(_sessionStartTime!)
          .inSeconds;
      _sessionReadTime += sessionTime;
      _sessionStartTime = null;
    }
  }

  /// 恢复阅读会话
  void resumeSession() {
    _sessionStartTime = DateTime.now();
  }

  /// 结束阅读会话
  Future<void> endSession(String bookUrl) async {
    pauseSession();

    if (_currentProgress != null) {
      final updatedProgress = _currentProgress!.copyWith(
        totalReadTime: _currentProgress!.totalReadTime + _sessionReadTime,
        lastReadTime: DateTime.now(),
      );

      await _databaseService.saveReadingProgress(updatedProgress);
      _currentProgress = updatedProgress;
    }

    _sessionReadTime = 0;
    notifyListeners();
  }

  /// 计算预计剩余阅读时间
  Duration? estimateRemainingTime(int averageReadingSpeed) {
    if (_currentProgress == null || averageReadingSpeed <= 0) return null;

    final remainingProgress = 1.0 - _currentProgress!.progress;
    final totalEstimatedTime =
        _currentProgress!.totalReadTime / _currentProgress!.progress;
    final remainingTime = totalEstimatedTime * remainingProgress;

    return Duration(seconds: remainingTime.round());
  }

  /// 获取阅读速度（字符/分钟）
  double getReadingSpeed() {
    if (_currentProgress == null || _currentProgress!.totalReadTime <= 0) {
      return 0.0;
    }

    // 假设平均每页500字符
    const averageCharsPerPage = 500;
    final totalCharsRead =
        (_currentProgress!.chapterIndex + 1) *
        (_currentProgress!.pageIndex + 1) *
        averageCharsPerPage;

    final readTimeMinutes = _currentProgress!.totalReadTime / 60.0;
    return readTimeMinutes > 0 ? totalCharsRead / readTimeMinutes : 0.0;
  }
}

/// 阅读统计信息
class ReadingStats {
  final int totalReadTime;
  final int sessionReadTime;
  final DateTime lastReadTime;
  final double progress;
  final int chapterIndex;
  final int pageIndex;

  const ReadingStats({
    required this.totalReadTime,
    required this.sessionReadTime,
    required this.lastReadTime,
    required this.progress,
    required this.chapterIndex,
    required this.pageIndex,
  });

  factory ReadingStats.empty() {
    return ReadingStats(
      totalReadTime: 0,
      sessionReadTime: 0,
      lastReadTime: DateTime.now(),
      progress: 0.0,
      chapterIndex: 0,
      pageIndex: 0,
    );
  }

  String get formattedTotalTime {
    final hours = totalReadTime ~/ 3600;
    final minutes = (totalReadTime % 3600) ~/ 60;

    if (hours > 0) {
      return '$hours小时$minutes分钟';
    } else {
      return '$minutes分钟';
    }
  }

  String get formattedSessionTime {
    final minutes = sessionReadTime ~/ 60;
    final seconds = sessionReadTime % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedProgress {
    return '${(progress * 100).toStringAsFixed(1)}%';
  }

  @override
  String toString() {
    return 'ReadingStats(progress: $formattedProgress, totalTime: $formattedTotalTime)';
  }
}
