import 'dart:async';
import 'dart:convert';
import 'package:legado_ios/apis/download/cache_manager.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Book chapter cache status
enum ChapterCacheStatus { notCached, downloading, cached, failed }

/// Chapter cache info
class ChapterCacheInfo {
  final String bookUrl;
  final int chapterIndex;
  final String chapterUrl;
  final String chapterTitle;

  ChapterCacheStatus status;
  String? content;
  String? error;
  DateTime? cachedAt;
  int retryCount;

  ChapterCacheInfo({
    required this.bookUrl,
    required this.chapterIndex,
    required this.chapterUrl,
    required this.chapterTitle,
    this.status = ChapterCacheStatus.notCached,
    this.content,
    this.error,
    this.cachedAt,
    this.retryCount = 0,
  });

  String get cacheKey => 'chapter_${bookUrl}_$chapterIndex';

  Map<String, dynamic> toJson() => {
    'bookUrl': bookUrl,
    'chapterIndex': chapterIndex,
    'chapterUrl': chapterUrl,
    'chapterTitle': chapterTitle,
    'status': status.name,
    'content': content,
    'error': error,
    'cachedAt': cachedAt?.millisecondsSinceEpoch,
    'retryCount': retryCount,
  };

  factory ChapterCacheInfo.fromJson(Map<String, dynamic> json) =>
      ChapterCacheInfo(
        bookUrl: json['bookUrl'],
        chapterIndex: json['chapterIndex'],
        chapterUrl: json['chapterUrl'],
        chapterTitle: json['chapterTitle'],
        status: ChapterCacheStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => ChapterCacheStatus.notCached,
        ),
        content: json['content'],
        error: json['error'],
        cachedAt: json['cachedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(json['cachedAt'])
            : null,
        retryCount: json['retryCount'] ?? 0,
      );
}

/// Book cache configuration
class BookCacheConfig {
  final int maxRetryCount;
  final Duration retryDelay;
  final int maxConcurrentDownloads;
  final Duration cacheExpiration;

  const BookCacheConfig({
    this.maxRetryCount = 3,
    this.retryDelay = const Duration(seconds: 5),
    this.maxConcurrentDownloads = 3,
    this.cacheExpiration = const Duration(days: 30),
  });
}

/// Book cache event
class BookCacheEvent {
  final String bookUrl;
  final int? chapterIndex;
  final String type; // 'progress', 'completed', 'error'
  final String? message;
  final double? progress;

  BookCacheEvent({
    required this.bookUrl,
    this.chapterIndex,
    required this.type,
    this.message,
    this.progress,
  });
}

/// Cache book service - equivalent to Android's CacheBookService
class CacheBookService {
  static CacheBookService? _instance;

  final BookCacheConfig _config = const BookCacheConfig();
  final Map<String, ChapterCacheInfo> _chapterCache = {};
  final Map<String, List<ChapterCacheInfo>> _bookQueues = {};
  final Set<String> _activeDownloads = {};

  // Event stream for cache progress
  final List<Function(BookCacheEvent)> _listeners = [];

  Timer? _processingTimer;
  bool _initialized = false;

  // 依赖服务（懒加载）
  BookRepository? _bookRepository;
  ChapterRepository? _chapterRepository;
  BookContentApi? _bookContentApi;

  static CacheBookService get instance {
    _instance ??= CacheBookService._();
    return _instance!;
  }

  CacheBookService._();

  Future<void> initialize() async {
    if (_initialized) return;

    await CacheManager.initialize();
    await _loadCacheInfo();
    _initializeDependencies();

    // Start processing queue
    _processingTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _processQueue(),
    );

    _initialized = true;
    AppLogger.instance.debug('[CacheBookService] Initialized');
  }

  /// 初始化依赖服务（懒加载）
  void _initializeDependencies() {
    if (_bookRepository == null) {
      final databaseService = DatabaseService();
      _bookRepository = BookRepository(databaseService: databaseService);
      _chapterRepository = ChapterRepository(databaseService: databaseService);

      final bookSourceRepository = BookSourceRepository(
        databaseService: databaseService,
      );
      // 修复：使用位置参数调用 BookSourceService 构造函数
      final bookSourceService = BookSourceService(bookSourceRepository);
      _bookContentApi = BookContentApi(
        bookSourceRepository: bookSourceRepository,
        bookSourceService: bookSourceService,
      );
    }
  }

  void addListener(Function(BookCacheEvent) listener) {
    _listeners.add(listener);
  }

  void removeListener(Function(BookCacheEvent) listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners(BookCacheEvent event) {
    for (final listener in _listeners) {
      try {
        listener(event);
      } catch (e) {
        AppLogger.instance.error('[CacheBookService] Listener error: $e');
      }
    }
  }

  /// Add chapters to download queue
  Future<void> addChaptersToCache({
    required String bookUrl,
    required String bookName,
    required List<Map<String, dynamic>> chapters,
    int? startIndex,
    int? endIndex,
  }) async {
    if (!_initialized) await initialize();

    final start = startIndex ?? 0;
    final end = endIndex ?? chapters.length - 1;

    final chaptersToCache = <ChapterCacheInfo>[];

    for (int i = start; i <= end && i < chapters.length; i++) {
      final chapter = chapters[i];
      final chapterInfo = ChapterCacheInfo(
        bookUrl: bookUrl,
        chapterIndex: i,
        chapterUrl: chapter['url'] ?? '',
        chapterTitle: chapter['title'] ?? '第${i + 1}章',
      );

      // Check if already cached
      if (await isChapterCached(bookUrl, i)) {
        chapterInfo.status = ChapterCacheStatus.cached;
        continue;
      }

      chaptersToCache.add(chapterInfo);
      _chapterCache[chapterInfo.cacheKey] = chapterInfo;
    }

    if (chaptersToCache.isNotEmpty) {
      _bookQueues[bookUrl] = (_bookQueues[bookUrl] ?? [])
        ..addAll(chaptersToCache);
      await _saveCacheInfo();

      _notifyListeners(
        BookCacheEvent(
          bookUrl: bookUrl,
          type: 'queue_updated',
          message: '已添加 ${chaptersToCache.length} 章节到下载队列',
        ),
      );

      AppLogger.instance.debug(
        '[CacheBookService] Added ${chaptersToCache.length} chapters to cache queue for $bookName',
      );
    }
  }

  /// Process download queue
  Future<void> _processQueue() async {
    if (_activeDownloads.length >= _config.maxConcurrentDownloads) {
      return;
    }

    // Find next chapter to download
    ChapterCacheInfo? nextChapter;
    String? bookUrl;

    for (final entry in _bookQueues.entries) {
      final queue = entry.value;
      ChapterCacheInfo? pendingChapter;
      try {
        pendingChapter = queue.firstWhere(
          (chapter) => chapter.status == ChapterCacheStatus.notCached,
        );
      } catch (e) {
        // No pending chapter found
        pendingChapter = null;
      }

      if (pendingChapter != null) {
        nextChapter = pendingChapter;
        bookUrl = entry.key;
        break;
      }
    }

    if (nextChapter == null || bookUrl == null) return;

    await _downloadChapter(bookUrl, nextChapter);
  }

  /// Download a single chapter
  Future<void> _downloadChapter(
    String bookUrl,
    ChapterCacheInfo chapter,
  ) async {
    if (_activeDownloads.contains(chapter.cacheKey)) return;

    _activeDownloads.add(chapter.cacheKey);
    chapter.status = ChapterCacheStatus.downloading;

    _notifyListeners(
      BookCacheEvent(
        bookUrl: bookUrl,
        chapterIndex: chapter.chapterIndex,
        type: 'progress',
        message: '正在下载：${chapter.chapterTitle}',
      ),
    );

    try {
      // 获取章节内容（使用真实的书源解析）
      final content = await _fetchChapterContent(chapter);

      if (content != null) {
        // Cache the content
        await CacheManager.put(
          chapter.cacheKey,
          content,
          _config.cacheExpiration.inSeconds,
        );

        chapter.content = content;
        chapter.status = ChapterCacheStatus.cached;
        chapter.cachedAt = DateTime.now();
        chapter.error = null;

        _notifyListeners(
          BookCacheEvent(
            bookUrl: bookUrl,
            chapterIndex: chapter.chapterIndex,
            type: 'completed',
            message: '下载完成：${chapter.chapterTitle}',
          ),
        );

        AppLogger.instance.debug(
          '[CacheBookService] Cached chapter: ${chapter.chapterTitle}',
        );
      } else {
        throw Exception('Failed to fetch chapter content');
      }
    } catch (e) {
      chapter.status = ChapterCacheStatus.failed;
      chapter.error = e.toString();
      chapter.retryCount++;

      _notifyListeners(
        BookCacheEvent(
          bookUrl: bookUrl,
          chapterIndex: chapter.chapterIndex,
          type: 'error',
          message: '下载失败：${chapter.chapterTitle} - $e',
        ),
      );

      // Schedule retry if under max retry count
      if (chapter.retryCount < _config.maxRetryCount) {
        Future.delayed(_config.retryDelay, () {
          chapter.status = ChapterCacheStatus.notCached;
        });
      }

      AppLogger.instance.error(
        '[CacheBookService] Chapter download failed: ${chapter.chapterTitle} - $e',
      );
    } finally {
      _activeDownloads.remove(chapter.cacheKey);
      await _saveCacheInfo();
    }
  }

  /// 获取章节内容（真实实现）
  ///
  /// 通过 BookContentApi 获取真实的章节内容
  /// [FIXED] 现在使用 BookContentApi 获取真实章节内容，而非返回 mock 数据
  /// [FIXED] 补齐 nextChapterUrl 参数，用于多页内容边界检测
  Future<String?> _fetchChapterContent(ChapterCacheInfo chapter) async {
    try {
      // 确保依赖已初始化
      _initializeDependencies();

      // 1. 通过 bookUrl 查询 Book 对象
      final book = await _bookRepository!.getBookByUrl(chapter.bookUrl);
      if (book == null) {
        AppLogger.instance.debug(
          '[CacheBookService] 书籍不存在: ${chapter.bookUrl}',
        );
        return null;
      }

      // 2. 通过 chapterIndex 查询 BookChapter 对象
      final bookChapter = await _chapterRepository!.getChapterByIndex(
        chapter.bookUrl,
        chapter.chapterIndex,
      );
      if (bookChapter == null) {
        AppLogger.instance.debug(
          '[CacheBookService] 章节不存在: ${chapter.bookUrl}, '
          'index: ${chapter.chapterIndex}',
        );
        return null;
      }

      // 3. 获取下一章 URL（用于多页内容边界检测）
      String? nextChapterUrl;
      final nextChapter = await _chapterRepository!.getChapterByIndex(
        chapter.bookUrl,
        chapter.chapterIndex + 1,
      );
      if (nextChapter != null) {
        nextChapterUrl = nextChapter.url;
      }

      AppLogger.instance.debug(
        '[CacheBookService] 开始获取章节内容: ${book.name} - ${chapter.chapterTitle}',
      );

      // 4. 调用 BookContentApi 获取真实内容
      final content = await _bookContentApi!.getChapterContent(
        book,
        bookChapter,
        nextChapterUrl: nextChapterUrl,
      );

      if (content == null ||
          ChapterCacheRepository.onlineBodyIssue(
                book.type,
                bookChapter,
                content,
              ) !=
              null) {
        AppLogger.instance.debug(
          '[CacheBookService] 章节正文不可用: ${chapter.chapterTitle}',
        );
        return null;
      }

      AppLogger.instance.debug(
        '[CacheBookService] 成功获取章节内容: ${chapter.chapterTitle}, '
        '长度: ${content.length} 字符',
      );

      return content;
    } catch (e) {
      AppLogger.instance.error(
        '[CacheBookService] 获取章节内容失败: ${chapter.chapterTitle}, '
        '错误: $e',
      );
      return null;
    }
  }

  /// Get cached chapter content
  Future<String?> getCachedChapter(String bookUrl, int chapterIndex) async {
    final cacheKey = 'chapter_${bookUrl}_$chapterIndex';

    final body =
        _chapterCache[cacheKey]?.content ?? await CacheManager.get(cacheKey);
    if (body == null) return null;
    _initializeDependencies();
    final book = await _bookRepository!.getBookByUrl(bookUrl);
    if (book == null) return null;
    if (book.origin == 'local') return body;
    final chapter = await _chapterRepository!.getChapterByIndex(
      bookUrl,
      chapterIndex,
    );
    if (chapter == null ||
        ChapterCacheRepository.onlineBodyIssue(book.type, chapter, body) !=
            null) {
      return null;
    }
    return body;
  }

  Future<bool> isChapterCached(String bookUrl, int chapterIndex) async =>
      await getCachedChapter(bookUrl, chapterIndex) != null;

  /// Get cache status for a book
  Future<Map<String, dynamic>> getBookCacheStatus(String bookUrl) async {
    final queue = _bookQueues[bookUrl] ?? [];

    int cached = 0;
    int downloading = 0;
    int failed = 0;
    int total = queue.length;

    for (final chapter in queue) {
      switch (chapter.status) {
        case ChapterCacheStatus.cached:
          if (await isChapterCached(bookUrl, chapter.chapterIndex)) cached++;
          break;
        case ChapterCacheStatus.downloading:
          downloading++;
          break;
        case ChapterCacheStatus.failed:
          failed++;
          break;
        case ChapterCacheStatus.notCached:
          break;
      }
    }

    return {
      'total': total,
      'cached': cached,
      'downloading': downloading,
      'failed': failed,
      'pending': total - cached - downloading - failed,
      'progress': total > 0 ? cached / total : 0.0,
    };
  }

  /// Stop caching for a book
  Future<void> stopBookCache(String bookUrl) async {
    final queue = _bookQueues[bookUrl];
    if (queue != null) {
      // Stop any active downloads
      for (final chapter in queue) {
        if (chapter.status == ChapterCacheStatus.downloading) {
          _activeDownloads.remove(chapter.cacheKey);
          chapter.status = ChapterCacheStatus.notCached;
        }
      }

      _bookQueues.remove(bookUrl);
      await _saveCacheInfo();

      _notifyListeners(
        BookCacheEvent(bookUrl: bookUrl, type: 'stopped', message: '已停止缓存'),
      );

      AppLogger.instance.debug(
        '[CacheBookService] Stopped caching for book: $bookUrl',
      );
    }
  }

  /// Clear cache for a book
  Future<void> clearBookCache(String bookUrl) async {
    await stopBookCache(bookUrl);

    // Remove cached chapters
    final keysToRemove = _chapterCache.keys
        .where((key) => key.startsWith('chapter_${bookUrl}_'))
        .toList();

    for (final key in keysToRemove) {
      await CacheManager.delete(key);
      _chapterCache.remove(key);
    }

    await _saveCacheInfo();

    _notifyListeners(
      BookCacheEvent(bookUrl: bookUrl, type: 'cleared', message: '已清除缓存'),
    );

    AppLogger.instance.debug(
      '[CacheBookService] Cleared cache for book: $bookUrl',
    );
  }

  /// Get all cached books
  List<String> getCachedBooks() {
    return _bookQueues.keys.toList();
  }

  /// Save cache information
  Future<void> _saveCacheInfo() async {
    try {
      final cacheData = {
        'chapterCache': _chapterCache.map(
          (key, value) => MapEntry(key, value.toJson()),
        ),
        'bookQueues': _bookQueues.map(
          (key, value) =>
              MapEntry(key, value.map((chapter) => chapter.toJson()).toList()),
        ),
      };

      await CacheManager.put('book_cache_info', jsonEncode(cacheData));
    } catch (e) {
      AppLogger.instance.error(
        '[CacheBookService] Failed to save cache info: $e',
      );
    }
  }

  /// Load cache information
  Future<void> _loadCacheInfo() async {
    try {
      final cacheDataStr = await CacheManager.get('book_cache_info');
      if (cacheDataStr != null) {
        final cacheData = jsonDecode(cacheDataStr) as Map<String, dynamic>;

        // Load chapter cache
        final chapterCacheData =
            cacheData['chapterCache'] as Map<String, dynamic>?;
        if (chapterCacheData != null) {
          _chapterCache.clear();
          for (final entry in chapterCacheData.entries) {
            try {
              _chapterCache[entry.key] = ChapterCacheInfo.fromJson(entry.value);
            } catch (e) {
              AppLogger.instance.error(
                '[CacheBookService] Failed to parse chapter cache: $e',
              );
            }
          }
        }

        // Load book queues
        final bookQueuesData = cacheData['bookQueues'] as Map<String, dynamic>?;
        if (bookQueuesData != null) {
          _bookQueues.clear();
          for (final entry in bookQueuesData.entries) {
            try {
              final chaptersList = entry.value as List;
              _bookQueues[entry.key] = chaptersList
                  .map((chapterData) => ChapterCacheInfo.fromJson(chapterData))
                  .toList();
            } catch (e) {
              AppLogger.instance.error(
                '[CacheBookService] Failed to parse book queue: $e',
              );
            }
          }
        }

        AppLogger.instance.debug(
          '[CacheBookService] Loaded cache info: ${_chapterCache.length} chapters, ${_bookQueues.length} books',
        );
      }
    } catch (e) {
      AppLogger.instance.error(
        '[CacheBookService] Failed to load cache info: $e',
      );
    }
  }

  /// Dispose service
  Future<void> dispose() async {
    _processingTimer?.cancel();

    // Save current state
    await _saveCacheInfo();

    _listeners.clear();
    _activeDownloads.clear();

    AppLogger.instance.debug('[CacheBookService] Disposed');
  }
}
