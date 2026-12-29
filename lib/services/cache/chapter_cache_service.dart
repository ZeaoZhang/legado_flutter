import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cache_key_utils.dart';
import 'package:legado_ios/utils/chapter_body_issue.dart';
import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_policy.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 章节缓存状态
enum ChapterCacheStatus {
  notCached, // 未缓存
  caching, // 缓存中
  cached, // 已缓存
  failed, // 缓存失败
}

/// 缓存进度回调
typedef CacheProgressCallback =
    void Function(int current, int total, String chapterTitle);

class _ChapterCacheResult {
  const _ChapterCacheResult(
    this.body, [
    this.authException,
    this.connectionFailed = false,
  ]);
  final bool connectionFailed;

  final String? body;
  bool get isSuccess => body != null;
  final NeedsLoginException? authException;
}

class _ChapterCacheRequest {
  _ChapterCacheRequest(this.owner);

  final CancelToken? owner;
  final result = Completer<_ChapterCacheResult>();
  bool startedDownload = false;
}

/// 章节缓存服务
/// 负责管理章节内容的缓存，包括单章缓存、批量缓存、清除缓存等功能
class ChapterCacheService {
  final ChapterRepository _chapterRepository;
  final BookContentApi _bookContentApi;
  final ChapterCacheRepository _onlineCache;

  // Cache configuration
  static const int defaultConcurrentDownloads = 3;
  static const int minConcurrentDownloads = 1;
  static const int maxConcurrentDownloads = 10;
  static const _maxConcurrentKey = 'cache.max_concurrent';
  static const int maxRetries = 3; // Max retries
  static const Duration downloadTimeout = Duration(
    seconds: 30,
  ); // Download timeout
  // One limit for actual downloads, regardless of book, task, or service instance.
  static final _downloadSlots = _Semaphore(defaultConcurrentDownloads);

  static int readConcurrentDownloads(SharedPreferences prefs) =>
      (prefs.getInt(_maxConcurrentKey) ?? defaultConcurrentDownloads).clamp(
        minConcurrentDownloads,
        maxConcurrentDownloads,
      );

  static Future<void> saveConcurrentDownloads(int value) async {
    final prefs = await SharedPreferences.getInstance();
    final limit = value.clamp(minConcurrentDownloads, maxConcurrentDownloads);
    final result = await SettingsService(
      prefs,
    ).savePreferences({_maxConcurrentKey: limit});
    if (result != SettingsSaveResult.saved) throw StateError('无法保存缓存并发设置');
    _downloadSlots.resize(limit);
  }

  final _cacheRequests = <String, _ChapterCacheRequest>{};

  // Cancellation token set
  final Map<String, CancelToken> _cancelTokens = {};
  int _cancelSequence = 0;

  void _throwIfCancelled(CancelToken? cancelToken) {
    if (cancelToken?.isCancelled == true) {
      throw cancelToken!.cancelError ?? StateError('Chapter cache cancelled');
    }
  }

  Future<_ChapterCacheResult> _awaitCacheOrCancellation(
    Completer<_ChapterCacheResult> completer,
    CancelToken? cancelToken,
  ) {
    if (cancelToken == null) return completer.future;
    _throwIfCancelled(cancelToken);
    final callbacks = _CancellationRelay.of(cancelToken).callbacks;
    final cancelled = Completer<_ChapterCacheResult>();
    void cancel(DioException error) => cancelled.completeError(error);
    callbacks.add(cancel);
    return Future.any([
      completer.future,
      cancelled.future,
    ]).whenComplete(() => callbacks.remove(cancel));
  }

  // Join the same first load in request order. Calling getInstance separately
  // lets later workers overtake the worker that started loading preferences.
  Future<SharedPreferences>? _loadingPreferences;

  Future<String?> _downloadContent(
    Book book,
    BookChapter chapter,
    String? nextChapterUrl,
    CancelToken? parent,
  ) async {
    _throwIfCancelled(parent);
    final prefs = await (_loadingPreferences ??= SharedPreferences.getInstance()
        .whenComplete(() => _loadingPreferences = null));
    _downloadSlots.resize(readConcurrentDownloads(prefs));
    await _downloadSlots.acquire(parent);
    // Cancellation can arrive after the queue granted a slot but before this
    // continuation runs. There is no underlying download to release it then.
    if (parent?.isCancelled == true) {
      _downloadSlots.release();
      _throwIfCancelled(parent);
    }

    final attempt = CancelToken();
    final callbacks = parent == null
        ? null
        : _CancellationRelay.of(parent).callbacks;
    final interrupted = Completer<String?>();
    void interrupt(Object error) {
      if (interrupted.isCompleted) return;
      interrupted.completeError(error);
      attempt.cancel(error);
    }

    void cancel(DioException error) => interrupt(error);
    callbacks?.add(cancel);
    final timer = Timer(downloadTimeout, () {
      interrupt(TimeoutException('Chapter cache download timeout'));
    });
    try {
      final download = Future<String?>.sync(
        () => _bookContentApi.getChapterContent(
          book,
          chapter,
          nextChapterUrl: nextChapterUrl,
          cancelToken: attempt,
        ),
      );
      // The caller can stop waiting, but only the actual download owns the
      // slot. Observe both forms of late completion without caching the result.
      return await Future.any([
        download.whenComplete(_downloadSlots.release),
        interrupted.future,
      ]);
    } finally {
      timer.cancel();
      callbacks?.remove(cancel);
      _throwIfCancelled(parent);
    }
  }

  Future<void> _waitBeforeRetry(int seconds, CancelToken? token) async {
    _throwIfCancelled(token);
    final elapsed = Completer<void>();
    final timer = Timer(Duration(seconds: seconds), elapsed.complete);
    final callbacks = token == null
        ? null
        : _CancellationRelay.of(token).callbacks;
    void cancel(DioException error) {
      if (!elapsed.isCompleted) elapsed.complete();
      timer.cancel();
    }

    callbacks?.add(cancel);
    try {
      await elapsed.future;
      _throwIfCancelled(token);
    } finally {
      timer.cancel();
      callbacks?.remove(cancel);
    }
  }

  ChapterCacheService({
    DatabaseService? databaseService,
    ChapterRepository? chapterRepository,
    BookSourceRepository? bookSourceRepository,
    BookContentApi? bookContentApi,
    ChapterCacheRepository? chapterCacheRepository,
  }) : _onlineCache =
           chapterCacheRepository ??
           ChapterCacheRepository(databaseService: databaseService),
       _chapterRepository =
           chapterRepository ??
           ChapterRepository(
             databaseService: databaseService ?? DatabaseService(),
           ),
       _bookContentApi =
           bookContentApi ??
           (() {
             // 修复：添加 bookSourceService 参数
             final repo =
                 bookSourceRepository ??
                 BookSourceRepository(
                   databaseService: databaseService ?? DatabaseService(),
                 );
             final service = BookSourceService(
               repo,
               awaitChapterContentTermination: true,
             );
             return BookContentApi(
               bookSourceRepository: repo,
               bookSourceService: service,
             );
           })();

  /// 获取缓存目录
  ///
  /// 使用 MD5 哈希作为目录名，确保：
  /// 1. 目录名安全（无特殊字符）
  /// 2. 与 ChapterCacheRepository 等模块一致
  Future<Directory> getCacheDirectory(String bookUrl) async {
    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(bookUrl);
    final cacheDir = Directory('${appDir.path}/cache/chapters/$safeBookId');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  /// 获取章节缓存文件路径
  Future<String> getChapterCacheFilePath(
    String bookUrl,
    int chapterIndex,
  ) async {
    return _onlineCache.getChapterCacheFilePath(bookUrl, chapterIndex);
  }

  /// A local TOC can have thousands of chapters but only a few cached
  /// files. Enumerate those files once instead of looking up the book and
  /// resolving a cache path for every chapter.
  Future<Set<int>> localCachedIndices(
    String bookUrl, {
    required void Function() checkActive,
  }) async {
    final cached = <int>{};
    final pattern = RegExp(r'^chapter_(0|[1-9]\d*)\.txt$');
    try {
      final directory = await getCacheDirectory(bookUrl);
      await for (final entry in directory.list(followLinks: false)) {
        checkActive();
        if (entry is! File) continue;
        final match = pattern.firstMatch(entry.uri.pathSegments.last);
        final index = match == null ? null : int.tryParse(match[1]!);
        if (index == null) continue;
        final stat = await entry.stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          cached.add(index);
        }
      }
    } on FileSystemException {
      // A missing cache must not prevent opening the original book.
    }
    return cached;
  }

  /// 检查章节是否已缓存
  Future<bool> isCached(String bookUrl, int chapterIndex) async {
    final filePath = await getChapterCacheFilePath(bookUrl, chapterIndex);
    final file = File(filePath);
    try {
      return await file.exists() && await file.length() > 0;
    } on FileSystemException {
      return false;
    }
  }

  /// 检查章节是否正在缓存中
  bool isChapterCaching(String bookUrl, int chapterIndex) {
    final cacheKey = '${bookUrl}_$chapterIndex';
    return _cacheRequests.keys.any(
      (key) => key == cacheKey || key.startsWith('$cacheKey:'),
    );
  }

  /// 等待章节缓存完成
  /// 如果章节正在缓存中，等待完成；否则直接返回
  Future<bool> waitForCachingComplete(
    String bookUrl,
    int chapterIndex, {
    CancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    final cacheKey = '${bookUrl}_$chapterIndex';
    final completer = _cacheRequests.entries
        .where((entry) => entry.key.startsWith('$cacheKey:'))
        .firstOrNull
        ?.value
        .result;
    if (completer != null) {
      final result = await _awaitCacheOrCancellation(completer, cancelToken);
      _throwIfCancelled(cancelToken);
      return result.isSuccess;
    }
    _throwIfCancelled(cancelToken);
    // 如果没有正在进行的缓存任务，检查是否已缓存
    return await isCached(bookUrl, chapterIndex);
  }

  /// Local TXT, EPUB and PDF caches are subject to the same startup expiry
  /// as source chapters. Never publish a partial body to a concurrent reader.
  Future<File?> writeLocalChapter(
    String bookUrl,
    int index,
    String content, {
    bool Function()? isCurrent,
  }) => _onlineCache.withIndexedChapter<File?>(bookUrl, index, (file) async {
    if (isCurrent?.call() == false) return null;
    if (content.trim().isEmpty) {
      if (!await file.exists() || (await file.readAsString()).trim().isEmpty) {
        return null;
      }
      return file;
    }
    return file.writeAsString(content);
  });

  /// 获取章节缓存内容
  Future<String?> getCachedChapterContent(
    String bookUrl,
    int chapterIndex,
  ) async {
    try {
      return await _onlineCache.withIndexedChapter<String?>(
        bookUrl,
        chapterIndex,
        (file) async {
          if (!await file.exists()) return null;
          final content = await file.readAsString();
          if (content.trim().isNotEmpty &&
              !ChapterCacheRepository.isLikelyBrokenJsonCache(content)) {
            return content;
          }
          AppLogger.instance.warning('章节缓存为空或损坏，已清理: $bookUrl#$chapterIndex');
          await file.delete();
          await _chapterRepository.updateChapterCacheStatus(
            bookUrl,
            chapterIndex,
            false,
          );
          return null;
        },
      );
    } catch (e) {
      AppLogger.instance.debug('读取缓存章节失败: $e');
      return null;
    }
  }

  Future<String?> getCachedOnlineChapter(Book book, BookChapter chapter) async {
    try {
      return await _onlineCache.readOnlineChapter(book, chapter);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<bool> isOnlineChapterCached(Book book, BookChapter chapter) async {
    try {
      return await _onlineCache.hasReadableOnlineChapter(book, chapter);
    } on FileSystemException {
      return false;
    }
  }

  /// 缓存单个章节
  ///
  /// [book] 书籍信息
  /// [chapter] 章节信息
  /// [forceRefresh] 是否强制刷新缓存
  /// [nextChapterUrl] 下一章节URL（用于多页内容边界检测）
  /// 返回是否缓存成功
  Future<bool> cacheChapter(
    Book book,
    BookChapter chapter, {
    bool forceRefresh = false,
    String? nextChapterUrl,
    bool propagateAuthException = false,
    bool reportConnectionFailure = false,
    CancelToken? cancelToken,
  }) async {
    final body = await getChapterContent(
      book,
      chapter,
      useCache: !forceRefresh,
      nextChapterUrl: nextChapterUrl,
      propagateAuthException: propagateAuthException,
      reportConnectionFailure: reportConnectionFailure,
      cancelToken: cancelToken,
    );
    return body != null;
  }

  /// Readers and preloaders share the body only for the lifetime of a request.
  /// Publish new text only after validation and a successful cache write.
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    bool useCache = true,
    String? nextChapterUrl,
    bool propagateAuthException = false,
    bool reportConnectionFailure = false,
    CancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    final cacheKey =
        '${book.bookUrl}_${chapter.index}:${ChapterCacheRepository.onlineChapterKey(book, chapter)}';

    // Register before the first await. A resumed task may join an old run
    // while it is draining cancellation; let it take over when that run exits.
    while (true) {
      final existing = _cacheRequests[cacheKey];
      if (existing == null) break;
      final result = await _awaitCacheOrCancellation(
        existing.result,
        cancelToken,
      );
      _throwIfCancelled(cancelToken);
      if (!result.isSuccess && existing.owner?.isCancelled == true) continue;
      // A forced refresh can reuse a download, but not a disk-only result.
      if (!useCache && !existing.startedDownload) continue;
      if (reportConnectionFailure && result.connectionFailed) {
        throw const BookSourceNetworkException(message: '暂时无法连接书源');
      }
      if (propagateAuthException && result.authException != null) {
        throw result.authException!;
      }
      return result.body;
    }

    final request = _ChapterCacheRequest(cancelToken);
    _cacheRequests[cacheKey] = request;
    final completer = request.result;

    try {
      if (useCache) {
        final body = await getCachedOnlineChapter(book, chapter);
        _throwIfCancelled(cancelToken);
        if (!book.isLocalBook) {
          final analytics = BookSourceAnalytics();
          await analytics.initialize();
          _throwIfCancelled(cancelToken);
          analytics.logRequest(
            sourceId: book.origin,
            sourceName: book.originName,
            url: book.origin,
            success: true,
            isCacheLookup: true,
            usedCache: body != null,
          );
        }
        if (body != null) {
          completer.complete(_ChapterCacheResult(body));
          return body;
        }
      }

      // 下载章节内容（带重试机制）
      request.startedDownload = true;
      String? content;
      int retryCount = 0;

      while (retryCount < maxRetries) {
        _throwIfCancelled(cancelToken);
        try {
          content = await _downloadContent(
            book,
            chapter,
            nextChapterUrl,
            cancelToken,
          );
          _throwIfCancelled(cancelToken);
          if (content != null && content.isNotEmpty) {
            break;
          }
          // [FIX] 内容为空也算一次重试，避免无限循环
          retryCount++;
          if (retryCount >= maxRetries) {
            AppLogger.instance.warning(
              '章节内容获取失败（内容为空），已达最大重试次数: ${chapter.title}',
            );
            break;
          }
          // 等待一段时间后重试
          await _waitBeforeRetry(retryCount, cancelToken);
        } catch (e) {
          if (cancelToken?.isCancelled == true) rethrow;
          if (e is NeedsLoginException || e is TimeoutException) {
            rethrow;
          }
          retryCount++;
          if (retryCount >= maxRetries) {
            rethrow;
          }
          // 等待一段时间后重试
          await _waitBeforeRetry(retryCount, cancelToken);
        }
      }

      _throwIfCancelled(cancelToken);
      // 对齐 Android：卷标题允许无正文，避免缓存流程将其视为失败。
      if ((content == null || content.isEmpty) && chapter.isVolume) {
        content = '　　${chapter.title}';
      }

      if (content == null || content.isEmpty) {
        completer.complete(const _ChapterCacheResult(null));
        return null;
      }

      _throwIfCancelled(cancelToken);
      // The repository checks the complete parsed body before staging a file.
      // Route rejected HTTP 200 responses through the same shared outcome as
      // transport/auth failures, including readers joining an active preload.
      try {
        await _onlineCache.writeOnlineChapter(book, chapter, content);
      } on ChapterBodyIssue catch (issue) {
        switch (issue) {
          case ChapterBodyIssue.login:
            throw NeedsLoginException.loginPage(
              bookSourceName: book.originName,
              bookSourceUrl: book.origin,
            );
          case ChapterBodyIssue.server:
            throw const BookSourceNetworkException(message: '书源暂时不可用');
          case ChapterBodyIssue.invalid:
            completer.complete(const _ChapterCacheResult(null));
            return null;
        }
      }

      completer.complete(_ChapterCacheResult(content));
      return content;
    } catch (e) {
      if (cancelToken?.isCancelled == true) {
        if (!completer.isCompleted) {
          completer.complete(const _ChapterCacheResult(null));
        }
        rethrow;
      }
      if (e is NeedsLoginException) {
        if (!completer.isCompleted) {
          completer.complete(_ChapterCacheResult(null, e));
        }
        if (propagateAuthException) {
          rethrow;
        }
        return null;
      }
      AppLogger.instance.debug('缓存章节失败: ${chapter.title}, 错误: $e');
      final connectionFailed = isConnectionFailure(e);
      if (!completer.isCompleted) {
        completer.complete(_ChapterCacheResult(null, null, connectionFailed));
      }
      if (reportConnectionFailure && connectionFailed) rethrow;
      return null;
    } finally {
      _cacheRequests.remove(cacheKey);
    }
  }

  static bool isConnectionFailure(Object error) => switch (error) {
    SocketException() ||
    TimeoutException() ||
    BookSourceTimeoutException() => true,
    BookSourceNetworkException(statusCode: null) => true,
    DioException(:final type) => const {
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.sendTimeout,
    }.contains(type),
    _ => false,
  };

  /// 批量缓存章节
  ///
  /// [book] 书籍信息
  /// [startIndex] 起始章节索引
  /// [endIndex] 结束章节索引
  /// [onProgress] 进度回调
  /// [cancelToken] 取消令牌（用于取消缓存）
  /// 返回成功缓存的章节数量
  Future<int> cacheChaptersRange(
    Book book,
    int startIndex,
    int endIndex, {
    CacheProgressCallback? onProgress,
    String? cancelToken,
  }) async {
    final token = _cancelTokens[cancelToken];

    try {
      if (startIndex > endIndex || token?.isCancelled == true) return 0;

      // Include the chapter after the range for pagination boundary detection.
      final chapters = await _chapterRepository.getChaptersRange(
        book.bookUrl,
        startIndex: startIndex,
        endIndex: endIndex + 1,
      );
      final chapterUrlMap = {for (final c in chapters) c.index: c.url};
      final selected = chapters
          .where((c) => c.index >= startIndex && c.index <= endIndex)
          .toList();
      var successCount = 0;
      var currentIndex = 0;
      final workers = _Semaphore(maxConcurrentDownloads);
      await Future.wait(
        selected.map((chapter) async {
          try {
            await workers.acquire(token);
            try {
              final success = await cacheChapter(
                book,
                chapter,
                nextChapterUrl: chapterUrlMap[chapter.index + 1],
                cancelToken: token,
              );
              if (token?.isCancelled == true) return;
              if (success) successCount++;
              onProgress?.call(++currentIndex, selected.length, chapter.title);
            } finally {
              workers.release();
            }
          } on DioException catch (error) {
            if (token?.isCancelled != true || !CancelToken.isCancel(error)) {
              rethrow;
            }
          }
        }),
      );
      return successCount;
    } finally {
      _cancelTokens.remove(cancelToken);
    }
  }

  /// 创建取消令牌
  String createCancelToken() {
    final token = '${_cancelSequence++}';
    _cancelTokens[token] = CancelToken();
    return token;
  }

  /// 取消缓存任务
  void cancelCache(String cancelToken) {
    _cancelTokens[cancelToken]?.cancel('缓存任务已取消');
  }

  /// 清除单个章节缓存
  Future<bool> clearChapterCache(String bookUrl, int chapterIndex) =>
      _onlineCache.deleteChapterCacheFile(bookUrl, chapterIndex);

  /// 清除书籍的所有章节缓存
  Future<int> clearAllCache(
    String bookUrl, {
    bool throwOnFailure = false,
  }) async {
    try {
      final cacheDir = await getCacheDirectory(bookUrl);

      if (await cacheDir.exists()) {
        await cacheDir.delete(recursive: true);
        _onlineCache.notifyDirectoryCleared(bookUrl);
      }

      // 获取章节数量
      final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);

      // 批量更新数据库缓存状态
      final statusMap = <int, bool>{};
      for (final chapter in chapters) {
        statusMap[chapter.index] = false;
      }

      await _chapterRepository.batchUpdateCacheStatus(bookUrl, statusMap);

      return chapters.length;
    } catch (e) {
      AppLogger.instance.debug('清除所有缓存失败: $e');
      if (throwOnFailure) rethrow;
      return 0;
    }
  }

  /// 清除指定范围的章节缓存
  Future<int> clearCacheRange(
    String bookUrl,
    int startIndex,
    int endIndex,
  ) async {
    try {
      final chapters = await _chapterRepository.getChaptersRange(
        bookUrl,
        startIndex: startIndex,
        endIndex: endIndex,
      );

      int clearCount = 0;
      for (final chapter in chapters) {
        final success = await clearChapterCache(bookUrl, chapter.index);
        if (success) {
          clearCount++;
        }
      }

      return clearCount;
    } catch (e) {
      AppLogger.instance.debug('清除缓存范围失败: $e');
      return 0;
    }
  }

  /// 获取缓存大小（字节）
  Future<int> getCacheSize(String bookUrl) async {
    try {
      final cacheDir = await getCacheDirectory(bookUrl);

      if (!await cacheDir.exists()) {
        return 0;
      }

      int totalSize = 0;
      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File) {
          totalSize += await entity.length();
        }
      }

      return totalSize;
    } catch (e) {
      AppLogger.instance.debug('获取缓存大小失败: $e');
      return 0;
    }
  }

  /// 预加载下一章节（用于阅读时的预缓存）
  Future<void> preloadNextChapter(Book book, int currentIndex) async {
    final nextIndex = currentIndex + 1;
    if (nextIndex >= book.totalChapterNum) {
      return;
    }

    final chapter = await _chapterRepository.getChapterByIndex(
      book.bookUrl,
      nextIndex,
    );

    if (chapter != null && !await isOnlineChapterCached(book, chapter)) {
      // 获取下下章URL（用于多页内容边界检测）
      String? nextNextChapterUrl;
      final nextNextIndex = nextIndex + 1;
      if (nextNextIndex < book.totalChapterNum) {
        final nextNextChapter = await _chapterRepository.getChapterByIndex(
          book.bookUrl,
          nextNextIndex,
        );
        nextNextChapterUrl = nextNextChapter?.url;
      }
      // 后台缓存，不等待结果
      cacheChapter(book, chapter, nextChapterUrl: nextNextChapterUrl);
    }
  }

  /// 基于策略预加载章节窗口
  ///
  /// [book] 书籍信息
  /// [currentIndex] 当前阅读章节索引
  /// [policy] 缓存策略配置
  /// [readingSpeed] 阅读速度（字/分钟），用于智能预加载
  /// [onProgress] 进度回调
  Future<int> preloadWithPolicy(
    Book book,
    int currentIndex, {
    CachePolicy policy = const CachePolicy(),
    double? readingSpeed,
    CacheProgressCallback? onProgress,
  }) async {
    if (!policy.enablePreload) {
      return 0;
    }

    final totalChapters = book.totalChapterNum;
    if (totalChapters == 0) {
      return 0;
    }

    // 获取预加载范围
    final preloadRange = policy.getPreloadRange(
      currentIndex,
      totalChapters,
      readingSpeed: readingSpeed,
    );

    if (preloadRange.isEmpty) {
      return 0;
    }

    // 过滤出需要缓存的章节（未缓存的）
    final chaptersToCache = <int>[];
    for (final index in preloadRange) {
      final chapter = await _chapterRepository.getChapterByIndex(
        book.bookUrl,
        index,
      );
      if (chapter != null && !await isOnlineChapterCached(book, chapter)) {
        chaptersToCache.add(index);
      }
    }

    if (chaptersToCache.isEmpty) {
      return 0;
    }

    int successCount = 0;
    int currentCount = 0;
    final total = chaptersToCache.length;

    // 按优先级��序：优先缓存当前章节之后的内容
    chaptersToCache.sort((a, b) {
      final aAfter = a > currentIndex;
      final bAfter = b > currentIndex;
      if (aAfter && !bAfter) return -1;
      if (!aAfter && bAfter) return 1;
      // 同方向时，越接近当前章节优先级越高
      return (a - currentIndex).abs().compareTo((b - currentIndex).abs());
    });

    // 使用信号量控制并发
    final semaphore = _Semaphore(maxConcurrentDownloads);

    final futures = chaptersToCache.map((index) async {
      await semaphore.acquire();
      try {
        final chapter = await _chapterRepository.getChapterByIndex(
          book.bookUrl,
          index,
        );

        if (chapter != null) {
          // 获取下一章URL（用于多页内容边界检测）
          String? nextChapterUrl;
          if (index + 1 < totalChapters) {
            final nextChapter = await _chapterRepository.getChapterByIndex(
              book.bookUrl,
              index + 1,
            );
            nextChapterUrl = nextChapter?.url;
          }
          final success = await cacheChapter(
            book,
            chapter,
            nextChapterUrl: nextChapterUrl,
          );
          if (success) {
            successCount++;
          }

          currentCount++;
          if (onProgress != null) {
            onProgress(currentCount, total, chapter.title);
          }
        }
      } finally {
        semaphore.release();
      }
    }).toList();

    await Future.wait(futures);
    return successCount;
  }

  /// 清理过期缓存
  ///
  /// 根据缓存策略清理过期的章节缓存
  Future<int> cleanExpiredCache(
    String bookUrl, {
    CachePolicy policy = const CachePolicy(),
  }) async {
    final cacheDir = await getCacheDirectory(bookUrl);
    if (!await cacheDir.exists()) {
      return 0;
    }

    final expirationDate = DateTime.now().subtract(
      Duration(days: policy.cacheExpirationDays),
    );

    int cleanedCount = 0;
    final files = await cacheDir.list().toList();

    for (final file in files) {
      if (file is File) {
        final stat = await file.stat();
        if (stat.modified.isBefore(expirationDate)) {
          await file.delete();
          cleanedCount++;
        }
      }
    }

    return cleanedCount;
  }

  /// 获取书籍缓存统计
  Future<CacheStats> getCacheStats(String bookUrl) async {
    final cacheDir = await getCacheDirectory(bookUrl);
    if (!await cacheDir.exists()) {
      return const CacheStats();
    }

    int chapterCount = 0;
    int totalSize = 0;
    DateTime? oldest;
    DateTime? newest;

    final files = await cacheDir.list().toList();

    for (final file in files) {
      if (file is File) {
        final stat = await file.stat();
        chapterCount++;
        totalSize += stat.size;

        if (oldest == null || stat.modified.isBefore(oldest)) {
          oldest = stat.modified;
        }
        if (newest == null || stat.modified.isAfter(newest)) {
          newest = stat.modified;
        }
      }
    }

    return CacheStats(
      chapterCount: chapterCount,
      totalSizeBytes: totalSize,
      oldestCacheTime: oldest,
      newestCacheTime: newest,
    );
  }

  /// 执行 LRU 清理
  ///
  /// 当缓存章节数超过最大限制时，删除最旧的缓存
  Future<int> performLRUCleanup(
    String bookUrl, {
    CachePolicy policy = const CachePolicy(),
  }) async {
    final cacheDir = await getCacheDirectory(bookUrl);
    if (!await cacheDir.exists()) {
      return 0;
    }

    final files = await cacheDir.list().toList();
    if (files.length <= policy.maxCachedChapters) {
      return 0;
    }

    // 按修改时间排序
    final fileStats = <File, DateTime>{};
    for (final file in files) {
      if (file is File) {
        final stat = await file.stat();
        fileStats[file] = stat.modified;
      }
    }

    final sortedFiles = fileStats.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    // 计算需要删除的数量
    final toRemove = sortedFiles.length - policy.maxCachedChapters;
    int removedCount = 0;

    for (int i = 0; i < toRemove; i++) {
      await sortedFiles[i].key.delete();
      removedCount++;
    }

    return removedCount;
  }
}

// Dio's cancellation future cannot unregister listeners. Reuse one relay per
// parent and remove each callback as soon as its operation settles.
class _CancellationRelay {
  _CancellationRelay(CancelToken parent) {
    unawaited(
      parent.whenCancel.then((error) {
        for (final callback in callbacks) {
          callback(error);
        }
        callbacks.clear();
      }),
    );
  }

  static final _relays = Expando<_CancellationRelay>();
  static _CancellationRelay of(CancelToken token) =>
      _relays[token] ??= _CancellationRelay(token);

  final callbacks = <void Function(DioException)>{};
}

class _Semaphore {
  int _maxCount;
  int _currentCount = 0;
  final _waitQueue = <Completer<void>>{};

  _Semaphore(this._maxCount);

  Future<void> acquire([CancelToken? token]) async {
    final cancellation = token?.cancelError;
    if (cancellation != null) throw cancellation;
    if (_currentCount < _maxCount) {
      _currentCount++;
      return;
    }

    final completer = Completer<void>();
    _waitQueue.add(completer);
    final callbacks = token == null
        ? null
        : _CancellationRelay.of(token).callbacks;
    void cancel(DioException error) {
      if (_waitQueue.remove(completer)) completer.completeError(error);
    }

    callbacks?.add(cancel);
    try {
      await completer.future;
    } finally {
      callbacks?.remove(cancel);
    }
  }

  void resize(int maxCount) {
    if (_maxCount == maxCount) return;
    _maxCount = maxCount;
    _drain();
  }

  void release() {
    _currentCount--;
    _drain();
  }

  void _drain() {
    while (_currentCount < _maxCount && _waitQueue.isNotEmpty) {
      final completer = _waitQueue.first;
      _waitQueue.remove(completer);
      _currentCount++;
      completer.complete();
    }
  }
}
