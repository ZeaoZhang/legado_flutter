import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/models/sync/reading_progress_sync.dart';
import 'package:legado_ios/models/sync/sync_package.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_progress.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_repository_ext.dart'; // For sync time tracking
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/device_info.dart';

/// Service for synchronizing reading progress
class ReadingProgressSyncService {
  final WebDavService _webDavService;
  final BookRepository _bookRepository;

  ReadingProgressSyncService({
    WebDavService? webDavService,
    BookRepository? bookRepository,
  }) : _webDavService = webDavService ?? WebDavService(),
       _bookRepository = bookRepository ?? BookRepository();

  /// Upload reading progress for a specific book
  Future<SyncResult> uploadProgress(
    Book book, {
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      // Validate book has required fields for sync
      if (book.name.isEmpty) {
        return SyncResult.failure('Book name is required for progress sync');
      }
      if (book.author.isEmpty) {
        return SyncResult.failure('Book author is required for progress sync');
      }

      final deviceId = await DeviceInfo.getDeviceId();
      final progress = BookProgress.fromBook(book);
      final progressSync = ReadingProgressSync.fromBookProgress(
        progress,
        deviceId: deviceId,
      );

      // Upload to WebDAV
      final fileName = _getProgressFileName(book.name, book.author);
      final remotePath = 'bookProgress/$fileName';
      final jsonData = jsonEncode(progressSync.toJson());

      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      await _webDavService.upload(
        remotePath,
        Uint8List.fromList(utf8.encode(jsonData)),
      );
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

      return await _uploaded(book, startTime);
    } catch (e) {
      AppLogger.instance.error('Failed to upload progress: $e');
      return SyncResult.failure(e.toString());
    }
  }

  Future<SyncResult> _uploaded(Book book, DateTime start) async {
    await _bookRepository.updateSyncTime(book.bookUrl);
    return SyncResult.success(
      stats: SyncStats(
        progressSynced: 1,
        progressConflicts: 0,
        bookmarksSynced: 0,
        bookmarksConflicts: 0,
        configSynced: 0,
        syncDuration: DateTime.now().difference(start),
      ),
    );
  }

  /// Download reading progress for a specific book
  Future<SyncResult> downloadProgress(Book book) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      // Validate book has required fields for sync
      if (book.name.isEmpty) {
        return SyncResult.failure('Book name is required for progress sync');
      }
      if (book.author.isEmpty) {
        return SyncResult.failure('Book author is required for progress sync');
      }

      final fileName = _getProgressFileName(book.name, book.author);
      final remotePath = 'bookProgress/$fileName';

      // Download from WebDAV
      final data = await _webDavService.download(remotePath);
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final remoteProgress = ReadingProgressSync.fromJson(jsonData);
      if (remoteProgress.name != book.name ||
          remoteProgress.author != book.author) {
        return SyncResult.failure('远端进度不属于当前书籍，已中止同步');
      }

      // Check if remote is more advanced
      final localProgress = ReadingProgressSync.fromBookProgress(
        BookProgress.fromBook(book),
      );

      if (remoteProgress.isMoreAdvancedThan(localProgress) ||
          remoteProgress.isNewerThan(localProgress)) {
        // Update local book progress
        await _bookRepository.updateBookProgress(
          bookUrl: book.bookUrl,
          chapterIndex: remoteProgress.durChapterIndex,
          chapterPos: remoteProgress.durChapterPos,
          chapterTitle: remoteProgress.durChapterTitle,
        );

        // Update sync time
        await _bookRepository.updateSyncTime(book.bookUrl);

        final duration = DateTime.now().difference(startTime);
        AppLogger.instance.info(
          'Progress downloaded: ${book.name} by ${book.author}',
        );

        return SyncResult.success(
          stats: SyncStats(
            progressSynced: 1,
            progressConflicts: 0,
            bookmarksSynced: 0,
            bookmarksConflicts: 0,
            configSynced: 0,
            syncDuration: duration,
          ),
        );
      } else {
        AppLogger.instance.info(
          'Local progress is more recent, skipping: ${book.name}',
        );
        return SyncResult.success();
      }
    } catch (e) {
      AppLogger.instance.error('Failed to download progress: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Sync progress bidirectionally (upload and download)
  Future<SyncResult> syncProgress(
    Book book, {
    ConflictAction conflictResolution = ConflictAction.useRemote,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      // Validate book has required fields for sync
      if (book.name.isEmpty) {
        return SyncResult.failure('Book name is required for progress sync');
      }
      if (book.author.isEmpty) {
        return SyncResult.failure('Book author is required for progress sync');
      }

      final fileName = _getProgressFileName(book.name, book.author);
      final remotePath = 'bookProgress/$fileName';

      // Create local progress sync
      final localProgress = ReadingProgressSync.fromBookProgress(
        BookProgress.fromBook(book),
        deviceId: await DeviceInfo.getDeviceId(),
      );

      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final exists = await _webDavService.exists(remotePath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      if (!exists) {
        final created = await _webDavService.createIfAbsent(
          remotePath,
          utf8.encode(jsonEncode(localProgress.toJson())),
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
        if (created) return await _uploaded(book, startTime);
      }
      final data = await _webDavService.download(remotePath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final remoteProgress = ReadingProgressSync.fromJson(jsonData);
      if (remoteProgress.name != book.name ||
          remoteProgress.author != book.author) {
        return SyncResult.failure('远端进度不属于当前书籍，已中止同步');
      }

      // Conflict resolution
      int conflicts = 0;
      ReadingProgressSync? progressToUpload;

      if (localProgress.durChapterIndex != remoteProgress.durChapterIndex ||
          localProgress.durChapterPos != remoteProgress.durChapterPos) {
        conflicts = 1;

        switch (conflictResolution) {
          case ConflictAction.useLocal:
            progressToUpload = localProgress;
            break;
          case ConflictAction.useRemote:
            // Update local with remote
            await _bookRepository.updateBookProgress(
              bookUrl: book.bookUrl,
              chapterIndex: remoteProgress.durChapterIndex,
              chapterPos: remoteProgress.durChapterPos,
              chapterTitle: remoteProgress.durChapterTitle,
            );
            break;
          case ConflictAction.merge:
            // Use more advanced progress
            if (localProgress.isMoreAdvancedThan(remoteProgress)) {
              progressToUpload = localProgress;
            } else {
              await _bookRepository.updateBookProgress(
                bookUrl: book.bookUrl,
                chapterIndex: remoteProgress.durChapterIndex,
                chapterPos: remoteProgress.durChapterPos,
                chapterTitle: remoteProgress.durChapterTitle,
              );
            }
            break;
          case ConflictAction.skip:
            return SyncResult.failure('存在冲突，请选择处理策略后重试');
        }
      }

      // Upload if needed
      if (progressToUpload != null) {
        final jsonData = jsonEncode(progressToUpload.toJson());
        await _webDavService.upload(
          remotePath,
          Uint8List.fromList(utf8.encode(jsonData)),
        );
      }
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

      // Update sync time
      await _bookRepository.updateSyncTime(book.bookUrl);

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info(
        'Progress synced: ${book.name} by ${book.author}',
      );

      return SyncResult.success(
        stats: SyncStats(
          progressSynced: conflicts == 0 ? 0 : 1,
          progressConflicts: conflicts,
          bookmarksSynced: 0,
          bookmarksConflicts: 0,
          configSynced: 0,
          syncDuration: duration,
        ),
      );
    } catch (e) {
      AppLogger.instance.error('Failed to sync progress: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Sync all books progress
  Future<SyncResult> syncAllProgress({
    ConflictAction conflictResolution = ConflictAction.merge,
    void Function(int current, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      final books = await _bookRepository.getAllBooks();
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final totalBooks = books.length;

      int synced = 0;
      final failures = <String>[];
      int conflicts = 0;

      for (int i = 0; i < books.length; i++) {
        onProgress?.call(i + 1, totalBooks);
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

        final result = await syncProgress(
          books[i],
          conflictResolution: conflictResolution,
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

        if (!result.success) {
          failures.add('${books[i].name}：${result.error ?? '同步失败'}');
        } else if (result.stats != null) {
          synced += result.stats!.progressSynced;
          conflicts += result.stats!.progressConflicts;
        }
      }

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info('All progress synced: $synced books');

      return SyncResult(
        success: failures.isEmpty,
        error: failures.isEmpty ? null : failures.join('\n'),
        stats: SyncStats(
          progressSynced: synced,
          progressConflicts: conflicts,
          bookmarksSynced: 0,
          bookmarksConflicts: 0,
          configSynced: 0,
          syncDuration: duration,
        ),
      );
    } catch (e) {
      AppLogger.instance.error('Failed to sync all progress: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Download all progress from WebDAV
  Future<List<ReadingProgressSync>> downloadAllProgress() async {
    try {
      if (!_webDavService.isConfigured) {
        return [];
      }

      final files = await _webDavService.listFiles('bookProgress/');
      final progressList = <ReadingProgressSync>[];

      for (final fileName in files) {
        if (fileName.endsWith('.json')) {
          try {
            final remotePath = 'bookProgress/$fileName';
            final data = await _webDavService.download(remotePath);
            final jsonString = utf8.decode(data);
            final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
            progressList.add(ReadingProgressSync.fromJson(jsonData));
          } catch (e) {
            AppLogger.instance.warning(
              'Failed to parse progress file $fileName: $e',
            );
          }
        }
      }

      return progressList;
    } catch (e) {
      AppLogger.instance.error('Failed to download all progress: $e');
      return [];
    }
  }

  /// Delete progress from WebDAV
  Future<bool> deleteProgress(String bookName, String author) async {
    try {
      if (!_webDavService.isConfigured) {
        return false;
      }

      final fileName = _getProgressFileName(bookName, author);
      final remotePath = 'bookProgress/$fileName';

      await _webDavService.delete(remotePath);
      AppLogger.instance.info('Progress deleted: $bookName by $author');
      return true;
    } catch (e) {
      AppLogger.instance.error('Failed to delete progress: $e');
      return false;
    }
  }

  /// Get progress file name
  String _getProgressFileName(String bookName, String author) {
    final safeName = _replaceReservedChars('${bookName}_$author');
    return '$safeName.json';
  }

  /// Replace reserved characters for filename
  String _replaceReservedChars(String text) {
    return text.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  }
}
