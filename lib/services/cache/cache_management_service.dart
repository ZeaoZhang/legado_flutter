import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:archive/archive_io.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/database/database_service.dart'; // Import DatabaseService
import 'package:legado_ios/services/cache/chapter_cache_service.dart';

/// 缓存管理服务
/// 提供完整的缓存管理功能，包括批量缓存、任务管理、导入导出等
class CacheManagementService {
  final BookRepository _bookRepository;
  final ChapterRepository _chapterRepository;
  final ChapterCacheRepository _cacheRepository;
  final ChapterCacheService _cacheService;

  CacheManagementService({
    required DatabaseService databaseService,
    BookRepository? bookRepository,
    ChapterRepository? chapterRepository,
    ChapterCacheRepository? chapterCacheRepository,
    ChapterCacheService? chapterCacheService,
  }) : _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService),
       _chapterRepository =
           chapterRepository ??
           ChapterRepository(databaseService: databaseService),
       _cacheRepository =
           chapterCacheRepository ??
           ChapterCacheRepository(databaseService: databaseService),
       _cacheService =
           chapterCacheService ??
           ChapterCacheService(databaseService: databaseService);

  // 任务管理
  final Map<String, CacheTask> _tasks = {};
  final Map<String, StreamController<CacheTask>> _taskControllers = {};
  final Map<String, CancelToken> _cancelTokens = {};
  int _taskSequence = 0;

  /// 创建缓存任务
  Future<CacheTask> createCacheTask({
    required Book book,
    required List<int> chapterIndexes,
  }) async {
    if (chapterIndexes.isEmpty) {
      throw ArgumentError('没有可缓存的章节，请先加载目录');
    }
    final chapters = await _chapterRepository.getChaptersByBookUrl(
      book.bookUrl,
    );
    final byIndex = {for (final chapter in chapters) chapter.index: chapter};
    final selection = chapterIndexes.toSet().map(
      (index) => byIndex[index] ?? (throw _rangeChanged()),
    );
    return _createTask(book, chapters, _bodyUrls(selection));
  }

  StateError _rangeChanged() => StateError('目录已变化或章节无法唯一识别，请重新选择范围。');

  List<BookChapter> _resolve(
    List<BookChapter> chapters,
    Iterable<String?> urls,
  ) {
    final byUrl = <String, BookChapter?>{};
    for (final chapter in chapters) {
      if (chapter.isVolume || chapter.url.trim().isEmpty) continue;
      byUrl[chapter.url] = byUrl.containsKey(chapter.url) ? null : chapter;
    }
    // Validate the entire selection before starting any worker. Removing a
    // match also rejects duplicate targets in the original selection.
    return [
      for (final url in urls) byUrl.remove(url) ?? (throw _rangeChanged()),
    ];
  }

  Iterable<String> _bodyUrls(Iterable<BookChapter> chapters) => chapters
      .where((chapter) => !chapter.isVolume)
      .map((chapter) => chapter.url);

  CacheTask _createTask(
    Book book,
    List<BookChapter> chapters,
    Iterable<String?> selection,
  ) {
    final urls = {
      for (final chapter in _resolve(chapters, selection))
        chapter.index: chapter.url,
    };
    if (urls.isEmpty) throw ArgumentError('没有可缓存的章节，请先加载目录');
    final taskId =
        '${DateTime.now().microsecondsSinceEpoch}-${_taskSequence++}';

    final task = CacheTask(
      taskId: taskId,
      bookUrl: book.bookUrl,
      bookName: book.name,
      chapterIndexes: List.unmodifiable(urls.keys),
      chapterUrls: Map.unmodifiable(urls),
      createTime: DateTime.now(),
    );

    _tasks[taskId] = task;
    _taskControllers[taskId] = StreamController<CacheTask>.broadcast();

    return task;
  }

  /// 开始缓存任务
  Future<void> startCacheTask(String taskId) => _runCacheTask(taskId);

  Future<void> _runCacheTask(String taskId, {bool forceRefresh = false}) async {
    final task = _tasks[taskId];
    if (task == null) {
      throw Exception('任务不存在: $taskId');
    }

    if (task.status != CacheTaskStatus.pending &&
        task.status != CacheTaskStatus.paused) {
      throw Exception('任务状态不正确，无法开始');
    }

    final token = CancelToken();
    _cancelTokens[taskId] = token;
    bool isCurrent() =>
        !token.isCancelled && identical(_cancelTokens[taskId], token);
    _updateTask(
      taskId,
      task.copyWith(
        status: CacheTaskStatus.running,
        startTime: DateTime.now(),
        failedIndexes: const [],
      ),
    );

    try {
      final book = await _bookRepository.getBookByUrl(task.bookUrl);
      if (!isCurrent()) return;
      if (book == null) throw StateError('书籍不存在');

      final pending = task.unfinishedIndexes.toList();
      if (pending.isNotEmpty) {
        final chapters = await _chapterRepository.getChaptersByBookUrl(
          task.bookUrl,
        );
        if (!isCurrent()) return;
        final byIndex = {
          for (final chapter in chapters) chapter.index: chapter,
        };
        final targets = _resolve(
          chapters,
          pending.map((i) => task.chapterUrls[i]),
        );
        var cursor = 0;
        Future<void> download() async {
          while (isCurrent() && cursor < pending.length) {
            final chapter = targets[cursor];
            final index = pending[cursor++];
            var success = false;
            try {
              success = await _cacheService.cacheChapter(
                book,
                chapter,
                forceRefresh: forceRefresh,
                nextChapterUrl: byIndex[chapter.index + 1]?.url,
                cancelToken: token,
              );
            } catch (_) {
              if (!isCurrent()) return;
              // A single chapter failure must not prevent the remaining downloads.
              success = false;
            }
            if (!isCurrent()) return;
            final current = _tasks[taskId]!;
            _updateTask(
              taskId,
              success
                  ? current.copyWith(
                      completedIndexes: [...current.completedIndexes, index],
                    )
                  : current.copyWith(
                      failedIndexes: [...current.failedIndexes, index],
                    ),
            );
          }
        }

        // Bound per-task workers without freezing the configured limit at task
        // start. The shared chapter download pool enforces the live limit.
        await Future.wait(
          List.generate(
            math.min(
              pending.length,
              ChapterCacheService.maxConcurrentDownloads,
            ),
            (_) => download(),
          ),
        );
      }
      if (!isCurrent()) return;
      final current = _tasks[taskId]!;
      _updateTask(
        taskId,
        current.copyWith(
          status: current.completedCount == 0 && current.failedCount > 0
              ? CacheTaskStatus.failed
              : CacheTaskStatus.completed,
          completedTime: DateTime.now(),
        ),
      );
    } catch (e) {
      if (!isCurrent()) return;
      _updateTask(
        taskId,
        _tasks[taskId]!.copyWith(
          status: CacheTaskStatus.failed,
          error: e is StateError ? e.message : e.toString(),
          completedTime: DateTime.now(),
        ),
      );
    } finally {
      if (identical(_cancelTokens[taskId], token)) _cancelTokens.remove(taskId);
    }
  }

  /// 暂停任务
  void pauseTask(String taskId) {
    final task = _tasks[taskId];
    if (task != null && task.status == CacheTaskStatus.running) {
      _cancelTokens.remove(taskId)?.cancel('缓存任务已暂停');

      _updateTask(taskId, task.copyWith(status: CacheTaskStatus.paused));
    }
  }

  /// 取消任务
  void cancelTask(String taskId) {
    final task = _tasks[taskId];
    if (task != null && !task.isCompleted) {
      _cancelTokens.remove(taskId)?.cancel('缓存任务已取消');

      _updateTask(
        taskId,
        task.copyWith(
          status: CacheTaskStatus.cancelled,
          completedTime: DateTime.now(),
        ),
      );
    }
  }

  /// 删除任务
  void deleteTask(String taskId) {
    final controller = _taskControllers.remove(taskId);
    controller?.close();
    _tasks.remove(taskId);
    _cancelTokens.remove(taskId)?.cancel('缓存任务已删除');
  }

  /// 获取任务流
  Stream<CacheTask>? getTaskStream(String taskId) {
    return _taskControllers[taskId]?.stream;
  }

  /// 获取任务
  CacheTask? getTask(String taskId) {
    return _tasks[taskId];
  }

  /// 获取所有任务
  List<CacheTask> getAllTasks() {
    return _tasks.values.toList()
      ..sort((a, b) => b.createTime.compareTo(a.createTime));
  }

  /// 更新任务
  void _updateTask(String taskId, CacheTask task) {
    _tasks[taskId] = task;
    _taskControllers[taskId]?.add(task);
  }

  // ===== 批量缓存功能 =====

  /// 缓存全部章节
  Future<CacheTask> cacheAllChapters(Book book) async {
    final chapters = await _chapterRepository.getChaptersByBookUrl(
      book.bookUrl,
    );
    final task = _createTask(book, chapters, _bodyUrls(chapters));

    unawaited(startCacheTask(task.taskId));
    return task;
  }

  /// 缓存未读章节
  Future<CacheTask> cacheUnreadChapters(Book book) async {
    final chapters = await _chapterRepository.getChaptersByBookUrl(
      book.bookUrl,
    );
    final task = _createTask(
      book,
      chapters,
      _bodyUrls(chapters.where((c) => c.index >= book.durChapterIndex)),
    );

    unawaited(startCacheTask(task.taskId));
    return task;
  }

  /// 缓存指定章节范围
  Future<CacheTask> cacheChapterRange(
    Book book,
    int startIndex,
    int endIndex,
  ) async {
    final chapterIndexes = List.generate(
      endIndex - startIndex + 1,
      (i) => startIndex + i,
    );

    final task = await createCacheTask(
      book: book,
      chapterIndexes: chapterIndexes,
    );

    unawaited(startCacheTask(task.taskId));
    return task;
  }

  /// 按阅读器展示顺序选择正文，使用最新目录中的真实索引。
  Future<CacheTask> cacheChapterUrls(Book book, Iterable<String?> urls) async {
    final chapters = await _chapterRepository.getChaptersByBookUrl(
      book.bookUrl,
    );
    final task = _createTask(book, chapters, urls);
    unawaited(startCacheTask(task.taskId));
    return task;
  }

  /// 只重试原任务中未完成的章节，不把旧索引当作新目录的位置。
  Future<CacheTask> retryTask(CacheTask task) async {
    final book = await _bookRepository.getBookByUrl(task.bookUrl);
    if (book == null) throw StateError('书籍已不存在，无法重试缓存');
    return cacheChapterUrls(
      book,
      task.unfinishedIndexes.map((i) => task.chapterUrls[i]),
    );
  }

  /// 缓存选定的章节
  Future<CacheTask> cacheSelectedChapters(
    Book book,
    List<int> selectedIndexes,
  ) async {
    final task = await createCacheTask(
      book: book,
      chapterIndexes: selectedIndexes,
    );

    unawaited(startCacheTask(task.taskId));
    return task;
  }

  // ===== 缓存清理功能 =====

  static const autoClearDaysKey = 'cache.auto_clear_days';
  static const autoCleanEnabledKey = 'cache.auto_clean_enabled';
  static const retentionDays = [7, 14, 30, 60, 90];
  static const defaultRetentionDays = 30;

  static int? readRetentionDays(SharedPreferences prefs) {
    final days = prefs.get(autoClearDaysKey) ?? defaultRetentionDays;
    return days is int && retentionDays.contains(days) ? days : null;
  }

  /// Run independently of the lazy cache list. A damaged policy must not
  /// authorize a deletion, even if its enable flag survived.
  static Future<void> cleanOnStartup(
    SharedPreferences prefs,
    DatabaseService database,
  ) async {
    if (prefs.get(autoCleanEnabledKey) != true) return;
    final days = readRetentionDays(prefs);
    if (days == null) return;
    final repository = ChapterCacheRepository(databaseService: database);
    await repository.autoCleanOldCache(Duration(days: days));
  }

  /// 清理书籍缓存
  Future<int> clearBookCache(String bookUrl) async {
    return await _cacheRepository.deleteAllBookCacheFiles(bookUrl);
  }

  /// 清理所有缓存
  Future<int> clearAllCache() async {
    return await _cacheRepository.clearAllCache();
  }

  /// 清理旧缓存（超过指定天数未访问）
  Future<int> clearOldCache(int days) async {
    if (!retentionDays.contains(days)) {
      throw ArgumentError.value(days, 'days', '不支持的缓存保留天数');
    }
    return await _cacheRepository.autoCleanOldCache(Duration(days: days));
  }

  /// 清理损坏的缓存
  Future<int> clearCorruptedCache(String bookUrl) async {
    return await _cacheRepository.cleanCorruptedCache(bookUrl);
  }

  // ===== 导出导入功能 =====

  /// 导出书籍缓存到ZIP文件
  Future<File?> exportBookCache(Book book, String outputPath) async {
    try {
      final cacheDir = await _cacheRepository.getBookCacheDirectory(
        book.bookUrl,
      );

      if (!await cacheDir.exists() || await _isDirectoryEmpty(cacheDir)) {
        throw Exception('没有可导出的缓存');
      }

      // 创建归档
      final encoder = ZipFileEncoder();
      encoder.create(outputPath);
      int cacheEntriesAdded = 0;

      // 添加所有缓存文件
      await for (final entity in cacheDir.list()) {
        if (entity is File && entity.path.endsWith('.txt')) {
          encoder.addFile(entity);
          cacheEntriesAdded++;
        }
      }

      // Only add metadata if at least one chapter cache entry was packed.
      if (cacheEntriesAdded > 0) {
        final metadataFile = await _createMetadataFile(book);
        encoder.addFile(metadataFile);
        await metadataFile.delete();
      }

      encoder.close();

      if (cacheEntriesAdded == 0) {
        try {
          await File(outputPath).delete();
        } catch (_) {}
        return null;
      }

      return File(outputPath);
    } catch (e) {
      AppLogger.instance.debug('导出缓存失败: $e');
      return null;
    }
  }

  /// 导入书籍缓存从ZIP文件
  Future<bool> importBookCache(String zipPath, String bookUrl) async {
    try {
      final zipFile = File(zipPath);
      if (!await zipFile.exists()) {
        throw Exception('ZIP文件不存在');
      }

      // 解压到缓存目录
      final cacheDir = await _cacheRepository.getBookCacheDirectory(bookUrl);
      final bytes = await zipFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      int importedCount = 0;
      for (final file in archive) {
        if (file.isFile && file.name.endsWith('.txt')) {
          final outputFile = File('${cacheDir.path}/${file.name}');
          await outputFile.create(recursive: true);
          await outputFile.writeAsBytes(file.content as List<int>);
          importedCount++;
        }
      }

      // 更新数据库缓存状态
      await _updateCacheStatusAfterImport(bookUrl);

      return importedCount > 0;
    } catch (e) {
      AppLogger.instance.debug('导入缓存失败: $e');
      return false;
    }
  }

  /// 批量导出多本书的缓存
  Future<File?> exportMultipleBooksCaches(
    List<Book> books,
    String outputPath,
  ) async {
    try {
      final encoder = ZipFileEncoder();
      encoder.create(outputPath);
      int filesAdded = 0;

      for (final book in books) {
        final cacheDir = await _cacheRepository.getBookCacheDirectory(
          book.bookUrl,
        );

        if (await cacheDir.exists() && !await _isDirectoryEmpty(cacheDir)) {
          // 为每本书创建子目录
          final bookDirName = '${book.name}_${book.bookUrl.hashCode.abs()}';
          int bookCacheEntries = 0;

          await for (final entity in cacheDir.list()) {
            if (entity is File && entity.path.endsWith('.txt')) {
              final fileName = entity.path.split('/').last;
              encoder.addFile(entity, '$bookDirName/$fileName');
              bookCacheEntries++;
              filesAdded++;
            }
          }

          // Only add metadata if this book contributed at least one cache entry.
          if (bookCacheEntries > 0) {
            final metadataFile = await _createMetadataFile(book);
            encoder.addFile(metadataFile, '$bookDirName/metadata.json');
            await metadataFile.delete();
          }
        }
      }

      encoder.close();

      if (filesAdded == 0) {
        // No files were packed — clean up and signal failure.
        try {
          await File(outputPath).delete();
        } catch (_) {}
        return null;
      }

      return File(outputPath);
    } catch (e) {
      AppLogger.instance.debug('批量导出缓存失败: $e');
      return null;
    }
  }

  // ===== 统计功能 =====

  /// 获取缓存统计信息
  Future<CacheStatistics> getCacheStatistics() async {
    final books = await _bookRepository.getAllBooks();
    return await _cacheRepository.getAllCacheStatistics(books);
  }

  /// 获取书籍缓存信息
  Future<BookCacheInfo> getBookCacheInfo(Book book) async {
    return await _cacheRepository.getBookCacheInfo(book);
  }

  /// 获取缓存总大小
  Future<int> getCacheTotalSize() async {
    return await _cacheRepository.getCacheTotalSize();
  }

  // ===== 验证功能 =====

  /// 验证缓存完整性
  Future<List<int>> verifyCache(String bookUrl) async {
    return await _cacheRepository.verifyBookCache(bookUrl);
  }

  /// 修复损坏的缓存
  Future<int> repairCache(String bookUrl) async {
    final corruptedIndexes = await verifyCache(bookUrl);
    if (corruptedIndexes.isEmpty) {
      return 0;
    }

    // 重新缓存损坏的章节
    final book = await _bookRepository.getBookByUrl(bookUrl);
    if (book == null) {
      return 0;
    }

    final task = await createCacheTask(
      book: book,
      chapterIndexes: corruptedIndexes,
    );

    await _runCacheTask(task.taskId, forceRefresh: true);

    final completedTask = _tasks[task.taskId];
    return completedTask?.completedCount ?? 0;
  }

  // ===== 辅助方法 =====

  /// 检查目录是否为空
  Future<bool> _isDirectoryEmpty(Directory dir) async {
    return await dir.list().isEmpty;
  }

  /// 创建元数据文件
  Future<File> _createMetadataFile(Book book) async {
    final tempDir = await getTemporaryDirectory();
    final metadataFile = File(
      '${tempDir.path}/metadata_${book.bookUrl.hashCode.abs()}.json',
    );

    final metadata = {
      'bookUrl': book.bookUrl,
      'bookName': book.name,
      'author': book.author,
      'totalChapterNum': book.totalChapterNum,
      'exportTime': DateTime.now().toIso8601String(),
    };

    await metadataFile.writeAsString(json.encode(metadata));

    return metadataFile;
  }

  /// 导入后更新缓存状态
  Future<void> _updateCacheStatusAfterImport(String bookUrl) async {
    final cacheInfoList = await _cacheRepository.getBookCacheInfoList(bookUrl);
    final statusMap = <int, bool>{};

    for (final cacheInfo in cacheInfoList) {
      statusMap[cacheInfo.chapterIndex] = true;
    }

    await _chapterRepository.batchUpdateCacheStatus(bookUrl, statusMap);
  }

  /// 清理所有已完成的任务
  void clearCompletedTasks() {
    final completedTaskIds = _tasks.entries
        .where((entry) => entry.value.isCompleted)
        .map((entry) => entry.key)
        .toList();

    for (final taskId in completedTaskIds) {
      deleteTask(taskId);
    }
  }

  /// 释放资源
  void dispose() {
    for (final token in _cancelTokens.values) {
      token.cancel('缓存服务已关闭');
    }
    for (final controller in _taskControllers.values) {
      controller.close();
    }
    _taskControllers.clear();
    _tasks.clear();
    _cancelTokens.clear();
  }
}
