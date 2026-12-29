import 'dart:async';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/services/cache/cache_management_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:synchronized/synchronized.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/utils/logger.dart';

/// 缓存管理Provider
/// 管理缓存相关的状态和业务逻辑
class CacheProvider with ChangeNotifier {
  static const String _cacheSizeLimitKey = 'cache.size_limit_mb';

  final CacheManagementService _cacheService;
  final BookRepository _bookRepository;

  CacheProvider({required DatabaseService databaseService})
    : _cacheService = CacheManagementService(databaseService: databaseService),
      _bookRepository = BookRepository(databaseService: databaseService);

  // 状态
  CacheStatistics? _statistics;
  List<Book> _booksWithCache = [];
  Map<String, BookCacheInfo> _bookCacheInfoMap = {};
  List<CacheTask> _tasks = [];
  bool _isLoading = false;
  String? _error;
  String? _preferenceError;

  // 缓存设置
  int _maxConcurrent = ChapterCacheService.defaultConcurrentDownloads;
  int _autoClearDays = CacheManagementService.defaultRetentionDays;
  bool _autoCleanEnabled = false;
  int _cacheSizeLimit = 500; // MB

  // Getters
  CacheStatistics? get statistics => _statistics;
  List<Book> get booksWithCache => _booksWithCache;
  Map<String, BookCacheInfo> get bookCacheInfoMap => _bookCacheInfoMap;
  List<CacheTask> get tasks => _tasks;
  bool get isLoading => _isLoading;
  String? get error => _preferenceError ?? _error;
  int get maxConcurrent => _maxConcurrent;
  int get autoClearDays => _autoClearDays;
  bool get autoCleanEnabled => _autoCleanEnabled;
  int get cacheSizeLimit => _cacheSizeLimit;

  /// 初始化
  Future<void> initialize() async {
    await _loadSettings();
    await loadCacheStatistics();
    await loadTasks();
  }

  /// 加载缓存统计信息
  Future<void> loadCacheStatistics() async {
    _setLoading(true);
    _setError(null);

    try {
      final stats = await _cacheService.getCacheStatistics();
      _statistics = stats;
      _bookCacheInfoMap = stats.bookCaches;

      // 获取有缓存的书籍列表
      final allBooks = await _bookRepository.getAllBooks();
      _booksWithCache = allBooks
          .where((book) => _bookCacheInfoMap.containsKey(book.bookUrl))
          .toList();

      notifyListeners();
    } catch (e) {
      _setError('加载缓存统计失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// 加载任务列表
  Future<void> loadTasks() async {
    _tasks = _cacheService.getAllTasks();
    notifyListeners();
  }

  /// 刷新缓存信息
  Future<void> refresh() async {
    await loadCacheStatistics();
    await loadTasks();
  }

  // ===== 任务管理 =====
  Future<List<Book>> cacheCandidates() async {
    final active = _tasks
        .where((t) => !t.isCompleted)
        .map((t) => t.bookUrl)
        .toSet();
    final books = await _bookRepository.getAllBooks();
    return books
        .where(
          (book) =>
              book.origin.isNotEmpty &&
              book.origin != BookType.localTag &&
              BookType.isText(book.type) &&
              !active.contains(book.bookUrl),
        )
        .toList();
  }

  /// 创建并开始缓存任务（缓存全部章节）
  Future<CacheTask?> cacheAllChapters(Book book) =>
      _submitDownload(_cacheService.cacheAllChapters(book));

  /// 缓存未读章节
  Future<CacheTask?> cacheUnreadChapters(Book book) =>
      _submitDownload(_cacheService.cacheUnreadChapters(book));

  /// 缓存指定章节范围
  Future<CacheTask?> cacheChapterRange(
    Book book,
    int startIndex,
    int endIndex,
  ) => _submitDownload(
    _cacheService.cacheChapterRange(book, startIndex, endIndex),
  );

  /// 缓存选定的章节
  Future<CacheTask?> cacheSelectedChapters(
    Book book,
    List<int> selectedIndexes,
  ) => _submitDownload(
    _cacheService.cacheSelectedChapters(book, selectedIndexes),
  );

  Future<CacheTask?> cacheChapterUrls(Book book, List<String> urls) =>
      _submitDownload(_cacheService.cacheChapterUrls(book, urls));

  Future<CacheTask?> retryTask(CacheTask task) =>
      _submitDownload(_cacheService.retryTask(task));

  Future<CacheTask?> _submitDownload(Future<CacheTask> submission) async {
    try {
      final task = await submission;
      _listenToTask(task.taskId);
      await loadTasks();
      return task;
    } catch (e) {
      _setError(e is StateError ? e.message : '创建缓存任务失败: $e');
      return null;
    }
  }

  /// 监听任务状态变化
  void _listenToTask(String taskId) {
    final stream = _cacheService.getTaskStream(taskId);
    stream?.listen(
      (task) {
        final index = _tasks.indexWhere((t) => t.taskId == taskId);
        if (index >= 0) {
          _tasks[index] = task;
          notifyListeners();
        }

        // 任务完成后刷新统计信息
        if (task.isCompleted) {
          loadCacheStatistics();
        }
      },
      onError: (error) {
        _setError('任务执行失败: $error');
      },
    );
  }

  /// 暂停任务
  void pauseTask(String taskId) {
    _cacheService.pauseTask(taskId);
    loadTasks();
  }

  /// 恢复任务
  Future<void> resumeTask(String taskId) async {
    try {
      // Pausing leaves the original broadcast subscription active.
      await _cacheService.startCacheTask(taskId);
      await loadTasks();
    } catch (e) {
      _setError('恢复任务失败: $e');
    }
  }

  /// 取消任务
  void cancelTask(String taskId) {
    _cacheService.cancelTask(taskId);
    loadTasks();
  }

  /// 删除任务
  void deleteTask(String taskId) {
    _cacheService.deleteTask(taskId);
    loadTasks();
  }

  /// 清理所有已完成的任务
  void clearCompletedTasks() {
    _cacheService.clearCompletedTasks();
    loadTasks();
  }

  // ===== 缓存清理 =====

  /// 清理书籍缓存
  Future<int> clearBookCache(String bookUrl) async {
    try {
      final count = await _cacheService.clearBookCache(bookUrl);
      await loadCacheStatistics();
      return count;
    } catch (e) {
      _setError('清理缓存失败: $e');
      return 0;
    }
  }

  /// 清理所有缓存
  Future<int> clearAllCache() async {
    try {
      final count = await _cacheService.clearAllCache();
      await loadCacheStatistics();
      return count;
    } catch (e) {
      _setError('清理所有缓存失败: $e');
      return 0;
    }
  }

  /// 清理旧缓存
  Future<int> clearOldCache(int days) async {
    try {
      final count = await _cacheService.clearOldCache(days);
      await loadCacheStatistics();
      return count;
    } catch (e) {
      _setError('清理旧缓存失败: $e');
      return 0;
    }
  }

  /// 清理损坏的缓存
  Future<int> clearCorruptedCache(String bookUrl) async {
    try {
      final count = await _cacheService.clearCorruptedCache(bookUrl);
      await loadCacheStatistics();
      return count;
    } catch (e) {
      _setError('清理损坏缓存失败: $e');
      return 0;
    }
  }

  // ===== 导出导入 =====

  /// Reserved Windows device basenames (case-insensitive).
  static const _reservedDeviceNames = {
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };

  /// Generates a safe export name: strips Windows-illegal characters
  /// (`< > : " / \\ | ? *` and C0/DEL controls), trims terminal dots/spaces,
  /// and neutralizes reserved device basenames.
  ///
  /// Returns `'cache'` when the sanitized result is empty.
  static String _safeExportName(String raw) {
    var sanitized = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f]'), '_')
        .trim();
    // Strip terminal dots and spaces (Windows cannot handle these).
    sanitized = sanitized.replaceFirst(RegExp(r'^[. ]+'), '');
    sanitized = sanitized.replaceFirst(RegExp(r'[. ]+$'), '');
    if (sanitized.isEmpty) return 'cache';
    // Check the stem (before first dot) for reserved device names.
    final dotIndex = sanitized.indexOf('.');
    final stem = dotIndex > 0 ? sanitized.substring(0, dotIndex) : sanitized;
    if (_reservedDeviceNames.contains(stem.toUpperCase())) {
      sanitized = '_$sanitized';
    }
    return sanitized;
  }

  /// Visible for testing: exposes [_safeExportName].
  @visibleForTesting
  static String safeExportNameForTest(String raw) => _safeExportName(raw);

  /// 导出书籍缓存到ZIP文件
  Future<File?> exportBookCache(Book book) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final safeName = _safeExportName(book.name);
      final outputPath =
          '${directory.path}/cache_exports/${safeName}_$timestamp.zip';

      final dir = Directory('${directory.path}/cache_exports');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final file = await _cacheService.exportBookCache(book, outputPath);
      if (file == null) {
        _error = '导出缓存失败';
        notifyListeners();
        return null;
      }
      _error = null;
      notifyListeners();
      return file;
    } catch (e) {
      AppLogger.instance.error('导出缓存失败: $e');
      _error = '导出缓存失败';
      notifyListeners();
      return null;
    }
  }

  /// 批量导出所有已缓存书籍
  Future<File?> exportAllBookCaches() async {
    try {
      if (_booksWithCache.isEmpty) {
        _error = '没有可导出的缓存';
        notifyListeners();
        return null;
      }

      final directory = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final outputPath =
          '${directory.path}/cache_exports/all_caches_$timestamp.zip';

      final dir = Directory('${directory.path}/cache_exports');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final file = await _cacheService.exportMultipleBooksCaches(
        _booksWithCache,
        outputPath,
      );
      if (file == null) {
        _error = '导出缓存失败';
        notifyListeners();
        return null;
      }
      _error = null;
      notifyListeners();
      return file;
    } catch (e) {
      AppLogger.instance.error('批量导出缓存失败: $e');
      _error = '导出缓存失败';
      notifyListeners();
      return null;
    }
  }

  /// 导入书籍缓存
  Future<bool> importBookCache(String zipPath, String bookUrl) async {
    _setLoading(true);
    try {
      final success = await _cacheService.importBookCache(zipPath, bookUrl);
      if (success) {
        await loadCacheStatistics();
      }
      return success;
    } catch (e) {
      _setError('导入缓存失败: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // ===== 验证和修复 =====

  /// 验证缓存完整性
  Future<List<int>> verifyCache(String bookUrl) async {
    try {
      return await _cacheService.verifyCache(bookUrl);
    } catch (e) {
      _setError('验证缓存失败: $e');
      return [];
    }
  }

  /// 修复损坏的缓存
  Future<int> repairCache(String bookUrl) async {
    _setLoading(true);
    try {
      final count = await _cacheService.repairCache(bookUrl);
      await loadCacheStatistics();
      return count;
    } catch (e) {
      _setError('修复缓存失败: $e');
      return 0;
    } finally {
      _setLoading(false);
    }
  }

  // ===== 设置管理 =====

  final _preferenceWrites = Lock();
  bool _disposed = false;

  Future<bool> _savePreference(
    Map<String, Object> Function(SharedPreferences prefs) entries,
    VoidCallback publish,
  ) => _preferenceWrites.synchronized(() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final result = await SettingsService(
        prefs,
      ).savePreferences(entries(prefs));
      if (result != SettingsSaveResult.saved) throw StateError('缓存偏好未保存');
      publish();
      _preferenceError = null;
      if (!_disposed) notifyListeners();
      return true;
    } catch (_) {
      _preferenceError = '缓存设置保存失败，请重试';
      if (!_disposed) notifyListeners();
      return false;
    }
  });

  Future<bool> setMaxConcurrent(int value) =>
      _preferenceWrites.synchronized(() async {
        final limit = value.clamp(
          ChapterCacheService.minConcurrentDownloads,
          ChapterCacheService.maxConcurrentDownloads,
        );
        try {
          await ChapterCacheService.saveConcurrentDownloads(limit);
          _maxConcurrent = limit;
          _preferenceError = null;
          if (!_disposed) notifyListeners();
          return true;
        } catch (_) {
          _preferenceError = '缓存并发设置保存失败，请重试';
          if (!_disposed) notifyListeners();
          return false;
        }
      });

  Future<bool> setAutoClearDays(int value) {
    if (!CacheManagementService.retentionDays.contains(value)) {
      return Future.value(false);
    }
    return _savePreference(
      (prefs) => {
        CacheManagementService.autoClearDaysKey: value,
        if (CacheManagementService.readRetentionDays(prefs) == null)
          CacheManagementService.autoCleanEnabledKey: false,
      },
      () => _autoClearDays = value,
    );
  }

  Future<bool> setAutoCleanEnabled(bool value) => _savePreference(
    (prefs) => {
      if (value && CacheManagementService.readRetentionDays(prefs) == null)
        CacheManagementService.autoClearDaysKey: _autoClearDays,
      CacheManagementService.autoCleanEnabledKey: value,
    },
    () => _autoCleanEnabled = value,
  );

  Future<bool> setCacheSizeLimit(int value) => _savePreference(
    (_) => {_cacheSizeLimitKey: value},
    () => _cacheSizeLimit = value,
  );

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _maxConcurrent = ChapterCacheService.readConcurrentDownloads(prefs);
    final days = CacheManagementService.readRetentionDays(prefs);
    _autoClearDays = days ?? CacheManagementService.defaultRetentionDays;
    _autoCleanEnabled =
        days != null &&
        prefs.get(CacheManagementService.autoCleanEnabledKey) == true;
    _cacheSizeLimit = prefs.getInt(_cacheSizeLimitKey) ?? _cacheSizeLimit;
  }

  // ===== 辅助方法 =====

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void _setError(String? value) {
    _preferenceError = null;
    _error = value;
    if (value != null) {
      notifyListeners();
    }
  }

  /// 获取书籍缓存信息
  BookCacheInfo? getBookCacheInfo(String bookUrl) {
    return _bookCacheInfoMap[bookUrl];
  }

  /// 检查缓存是否超过限制
  bool get isCacheOverLimit {
    if (_statistics == null) return false;
    final sizeMB = _statistics!.totalSize / 1024 / 1024;
    return sizeMB > _cacheSizeLimit;
  }

  /// 获取缓存使用百分比
  double get cacheUsagePercentage {
    if (_statistics == null || _cacheSizeLimit == 0) return 0;
    final sizeMB = _statistics!.totalSize / 1024 / 1024;
    return (sizeMB / _cacheSizeLimit * 100).clamp(0, 100);
  }

  @override
  void dispose() {
    _disposed = true;
    _cacheService.dispose();
    super.dispose();
  }
}
