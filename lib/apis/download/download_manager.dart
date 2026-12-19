import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';

import 'package:legado_ios/apis/download/cache_book_service.dart';
import 'package:legado_ios/apis/download/cache_manager.dart';
import 'package:legado_ios/apis/download/download_service.dart';
import 'package:legado_ios/services/cache/preload_manager.dart';
import 'package:legado_ios/services/device/battery_service.dart';
import 'package:legado_ios/services/device/connectivity_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Download manager coordinates all download and cache operations
class DownloadManager {
  static DownloadManager? _instance;
  static PreloadManager Function()? _globalPreloadManagerProvider;

  late DownloadService _downloadService;
  late CacheBookService _cacheBookService;
  late ConnectivityService _connectivityService;
  late BatteryService _batteryService;
  bool _initialized = false;
  final PreloadManager Function() _preloadManagerProvider;
  final Future<void> Function() _clearCacheCallback;

  static DownloadManager get instance {
    _instance ??= DownloadManager._();
    return _instance!;
  }

  DownloadManager._({
    PreloadManager Function()? preloadManagerProvider,
    Future<void> Function()? clearCacheCallback,
  }) : _preloadManagerProvider =
           preloadManagerProvider ??
           (() {
             final provider = _globalPreloadManagerProvider;
             if (provider == null) {
               throw StateError(
                 'PreloadManager provider not configured for DownloadManager',
               );
             }
             return provider();
           }),
       _clearCacheCallback = clearCacheCallback ?? CacheManager.clearAll {
    _connectivityService = ConnectivityService();
    _batteryService = BatteryService();
  }

  @visibleForTesting
  DownloadManager.test({
    required DownloadService downloadService,
    required CacheBookService cacheBookService,
    required ConnectivityService connectivityService,
    required BatteryService batteryService,
    required PreloadManager Function() preloadManagerProvider,
    Future<void> Function()? clearCacheCallback,
    bool initialized = true,
  }) : _downloadService = downloadService,
       _cacheBookService = cacheBookService,
       _connectivityService = connectivityService,
       _batteryService = batteryService,
       _preloadManagerProvider = preloadManagerProvider,
       _clearCacheCallback = clearCacheCallback ?? CacheManager.clearAll,
       _initialized = initialized;

  static void configurePreloadManagerProvider(
    PreloadManager Function() provider,
  ) {
    _globalPreloadManagerProvider = provider;
  }

  /// Initialize all download and cache services
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      // Initialize cache manager first
      await CacheManager.initialize();

      // Initialize download service
      _downloadService = DownloadService.instance;
      await _downloadService.initialize();

      // Initialize cache book service
      _cacheBookService = CacheBookService.instance;
      await _cacheBookService.initialize();

      // Initialize connectivity and battery services
      await _connectivityService.initialize();
      await _batteryService.initialize();

      _initialized = true;
      AppLogger.instance.debug('[DownloadManager] Initialized successfully');
    } catch (e) {
      AppLogger.instance.error('[DownloadManager] Initialization failed: $e');
      rethrow;
    }
  }

  /// Download service getter
  DownloadService get downloadService {
    if (!_initialized) {
      throw StateError(
        'DownloadManager not initialized. Call initialize() first.',
      );
    }
    return _downloadService;
  }

  /// Cache book service getter
  CacheBookService get cacheBookService {
    if (!_initialized) {
      throw StateError(
        'DownloadManager not initialized. Call initialize() first.',
      );
    }
    return _cacheBookService;
  }

  /// Cache manager getter
  static CacheManager get cacheManager => CacheManager.instance;

  /// Add listener to download service
  void addDownloadListener(Function(DownloadEvent) listener) {
    _downloadService.addListener(listener);
  }

  /// Remove listener from download service
  void removeDownloadListener(Function(DownloadEvent) listener) {
    _downloadService.removeListener(listener);
  }

  /// Add listener to cache book service
  void addCacheListener(Function(BookCacheEvent) listener) {
    _cacheBookService.addListener(listener);
  }

  /// Remove listener from cache book service
  void removeCacheListener(Function(BookCacheEvent) listener) {
    _cacheBookService.removeListener(listener);
  }

  /// Quick methods for common operations

  /// Start downloading/caching a book's chapters
  Future<void> cacheBook({
    required String bookUrl,
    required String bookName,
    required List<Map<String, dynamic>> chapters,
    int? startIndex,
    int? endIndex,
  }) async {
    final preloadConfig = _preloadManagerProvider().getConfig();

    // Check Wi-Fi status if syncOnlyOnWifi is enabled
    if (preloadConfig.wifiOnly && !_connectivityService.isWifiConnected) {
      AppLogger.instance.debug(
        '[DownloadManager] Caching deferred: Not on Wi-Fi',
      );
      return;
    }

    // Check battery status if pauseOnLowBattery is enabled
    if (preloadConfig.pauseOnLowBattery &&
        _batteryService.isBatteryLow(preloadConfig.lowBatteryThreshold)) {
      AppLogger.instance.debug(
        '[DownloadManager] Caching deferred: Low battery',
      );
      return;
    }

    await _cacheBookService.addChaptersToCache(
      bookUrl: bookUrl,
      bookName: bookName,
      chapters: chapters,
      startIndex: startIndex,
      endIndex: endIndex,
    );
  }

  /// Download a file
  Future<String> downloadFile({
    required String url,
    required String fileName,
    Map<String, String> headers = const {},
  }) async {
    final preloadConfig = _preloadManagerProvider().getConfig();

    // Check Wi-Fi status if syncOnlyOnWifi is enabled
    if (preloadConfig.wifiOnly && !_connectivityService.isWifiConnected) {
      AppLogger.instance.debug(
        '[DownloadManager] Download deferred: Not on Wi-Fi',
      );
      throw Exception(
        'Download deferred: Not on Wi-Fi',
      ); // Or return a specific status
    }

    // Check battery status if pauseOnLowBattery is enabled
    if (preloadConfig.pauseOnLowBattery &&
        _batteryService.isBatteryLow(preloadConfig.lowBatteryThreshold)) {
      AppLogger.instance.debug(
        '[DownloadManager] Download deferred: Low battery',
      );
      throw Exception(
        'Download deferred: Low battery',
      ); // Or return a specific status
    }

    return await _downloadService.addTask(
      url: url,
      fileName: fileName,
      headers: headers,
    );
  }

  /// Get cached chapter content
  Future<String?> getCachedChapter(String bookUrl, int chapterIndex) async {
    return await _cacheBookService.getCachedChapter(bookUrl, chapterIndex);
  }

  /// Check if chapter is cached
  Future<bool> isChapterCached(String bookUrl, int chapterIndex) async {
    return await _cacheBookService.isChapterCached(bookUrl, chapterIndex);
  }

  /// Get book cache status
  Future<Map<String, dynamic>> getBookCacheStatus(String bookUrl) async {
    return await _cacheBookService.getBookCacheStatus(bookUrl);
  }

  /// Clear all caches
  Future<void> clearAllCaches() async {
    // Clear book caches
    final cachedBooks = _cacheBookService.getCachedBooks();
    for (final bookUrl in cachedBooks) {
      await _cacheBookService.clearBookCache(bookUrl);
    }

    // Clear download service caches
    await _downloadService.clearCompletedTasks();

    // Clear general cache manager
    await _clearCacheCallback();

    AppLogger.instance.debug('[DownloadManager] Cleared all caches');
  }

  /// Get storage usage statistics
  Future<Map<String, dynamic>> getStorageStats() async {
    try {
      final downloadDir = _downloadService.downloadDirectory;
      int downloadDirSize = 0;

      if (await downloadDir.exists()) {
        await for (final file in downloadDir.list(recursive: true)) {
          if (file is File) {
            try {
              final stat = await file.stat();
              downloadDirSize += stat.size;
            } catch (e) {
              AppLogger.instance.error(
                '[DownloadManager] Error getting file size: $e',
              );
            }
          }
        }
      }

      // Get cache statistics
      final allTasks = _downloadService.getAllTasks();
      final completedTasks = allTasks
          .where((task) => task.status == DownloadStatus.completed)
          .length;
      final failedTasks = allTasks
          .where((task) => task.status == DownloadStatus.failed)
          .length;
      final downloadingTasks = allTasks
          .where((task) => task.status == DownloadStatus.downloading)
          .length;

      final cachedBooks = _cacheBookService.getCachedBooks();
      int totalChaptersCached = 0;

      for (final bookUrl in cachedBooks) {
        final status = await _cacheBookService.getBookCacheStatus(bookUrl);
        totalChaptersCached += status['cached'] as int;
      }

      return {
        'downloadDirSize': downloadDirSize,
        'downloadDirSizeMB': (downloadDirSize / (1024 * 1024)).toStringAsFixed(
          2,
        ),
        'totalTasks': allTasks.length,
        'completedTasks': completedTasks,
        'failedTasks': failedTasks,
        'downloadingTasks': downloadingTasks,
        'cachedBooks': cachedBooks.length,
        'totalChaptersCached': totalChaptersCached,
      };
    } catch (e) {
      AppLogger.instance.error(
        '[DownloadManager] Error getting storage stats: $e',
      );
      return {'error': e.toString()};
    }
  }

  /// Cleanup old files and expired caches
  Future<void> cleanup() async {
    try {
      // Clear completed download tasks older than 7 days
      final allTasks = _downloadService.getAllTasks();
      final oldTasks = allTasks.where((task) {
        if (task.status != DownloadStatus.completed) return false;
        if (task.completedAt == null) return false;

        final daysSinceCompleted = DateTime.now()
            .difference(task.completedAt!)
            .inDays;
        return daysSinceCompleted > 7;
      }).toList();

      for (final task in oldTasks) {
        await _downloadService.removeTask(task.id);
      }

      AppLogger.instance.debug(
        '[DownloadManager] Cleaned up ${oldTasks.length} old download tasks',
      );

      // Note: Cache manager automatically handles expired cache entries
      // so we don't need to manually clean them up here
    } catch (e) {
      AppLogger.instance.error('[DownloadManager] Cleanup error: $e');
    }
  }

  /// Dispose all services
  Future<void> dispose() async {
    if (!_initialized) return;

    try {
      await _downloadService.dispose();
      await _cacheBookService.dispose();
      _connectivityService.dispose(); // Dispose connectivity service
      _batteryService.dispose(); // Dispose battery service

      _initialized = false;
      AppLogger.instance.debug('[DownloadManager] Disposed successfully');
    } catch (e) {
      AppLogger.instance.error('[DownloadManager] Dispose error: $e');
    }
  }

  /// Check if manager is initialized
  bool get isInitialized => _initialized;

  /// Retry all failed downloads
  Future<void> retryAllFailed() async {
    await _downloadService.retryFailedTasks();
  }

  /// Pause all active downloads
  Future<void> pauseAllDownloads() async {
    final downloadingTasks = _downloadService.getTasksByStatus(
      DownloadStatus.downloading,
    );
    for (final task in downloadingTasks) {
      await _downloadService.pauseTask(task.id);
    }
  }

  /// Resume all paused downloads
  Future<void> resumeAllDownloads() async {
    final pausedTasks = _downloadService.getTasksByStatus(
      DownloadStatus.paused,
    );
    for (final task in pausedTasks) {
      await _downloadService.startTask(task.id);
    }
  }

  /// Get overall system status
  Map<String, dynamic> getSystemStatus() {
    if (!_initialized) {
      return {'initialized': false, 'error': 'DownloadManager not initialized'};
    }

    final allTasks = _downloadService.getAllTasks();
    final cachedBooks = _cacheBookService.getCachedBooks();

    return {
      'initialized': true,
      'totalDownloadTasks': allTasks.length,
      'activeDownloads': allTasks
          .where((t) => t.status == DownloadStatus.downloading)
          .length,
      'cachedBooks': cachedBooks.length,
      'services': {
        'downloadService': 'running',
        'cacheBookService': 'running',
        'cacheManager': 'running',
      },
    };
  }
}
