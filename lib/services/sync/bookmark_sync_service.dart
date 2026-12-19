import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/models/sync/bookmark_sync.dart';
import 'package:legado_ios/models/sync/sync_package.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/device_info.dart';

/// Service for synchronizing bookmarks
class BookmarkSyncService {
  final WebDavService _webDavService;
  final BookRepository _bookRepository;
  final BookmarkRepository _bookmarkRepository;

  BookmarkSyncService({
    WebDavService? webDavService,
    BookmarkRepository? bookmarkRepository,
    BookRepository? bookRepository,
  }) : _bookRepository = bookRepository ?? BookRepository(),
       _webDavService = webDavService ?? WebDavService(),
       _bookmarkRepository = bookmarkRepository ?? BookmarkRepository();

  /// Upload bookmarks for a specific book, preferring local records.
  Future<SyncResult> uploadBookmarks(
    String bookName,
    String bookAuthor, {
    bool Function()? isCancelled,
  }) => _syncBookmarks(
    bookName,
    bookAuthor,
    conflictResolution: ConflictAction.useLocal,
    uploadOnly: true,
    isCancelled: isCancelled,
  );

  /// Download bookmarks for a specific book
  Future<SyncResult> downloadBookmarks(
    String bookName,
    String bookAuthor,
  ) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      final fileName = _getBookmarkFileName(bookName, bookAuthor);
      final remotePath = 'bookmarks/$fileName';

      // Download from WebDAV
      final data = await _webDavService.download(remotePath);
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final remoteBookmarks = BookmarkSync.fromJson(jsonData);

      if (remoteBookmarks.bookName != bookName ||
          remoteBookmarks.bookAuthor != bookAuthor) {
        return SyncResult.failure('远端书签不属于当前书籍，已中止同步');
      }
      final applied = await _applyBookmarkSync(
        remoteBookmarks,
        bookName,
        bookAuthor,
      );
      return _synced(applied, 0, startTime);
    } catch (e) {
      AppLogger.instance.error('Failed to download bookmarks: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Sync bookmarks bidirectionally
  Future<SyncResult> syncBookmarks(
    String bookName,
    String bookAuthor, {
    ConflictAction conflictResolution = ConflictAction.merge,
    bool Function()? isCancelled,
  }) => _syncBookmarks(
    bookName,
    bookAuthor,
    conflictResolution: conflictResolution,
    isCancelled: isCancelled,
  );

  Future<SyncResult> _syncBookmarks(
    String bookName,
    String bookAuthor, {
    required ConflictAction conflictResolution,
    bool uploadOnly = false,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      final fileName = _getBookmarkFileName(bookName, bookAuthor);
      final remotePath = 'bookmarks/$fileName';

      // Get local bookmarks
      final localBookmarks = await _bookmarkRepository.getBookmarksByBook(
        bookName,
        bookAuthor,
      );

      final deviceId = await DeviceInfo.getDeviceId();
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      if (uploadOnly && localBookmarks.isEmpty) return SyncResult.success();

      final localSync = BookmarkSync.fromBookmarks(
        bookName,
        bookAuthor,
        localBookmarks,
        deviceId: deviceId,
      );

      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final exists = await _webDavService.exists(remotePath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      if (!exists) {
        if (localSync.bookmarks.isEmpty) return SyncResult.success();
        final created = await _webDavService.createIfAbsent(
          remotePath,
          utf8.encode(jsonEncode(localSync.toJson())),
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
        if (created) return _synced(localSync.bookmarks.length, 0, startTime);
        // A concurrent writer created the file. Resolve against its records.
      }

      final data = await _webDavService.download(remotePath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final jsonData = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      final remoteSync = BookmarkSync.fromJson(jsonData);
      if (remoteSync.bookName != bookName ||
          remoteSync.bookAuthor != bookAuthor) {
        return SyncResult.failure('远端书签不属于当前书籍，已中止同步');
      }
      final conflicts = _countDifferences(localSync, remoteSync);
      if (conflicts == 0) return _synced(0, 0, startTime);

      // No local records cannot override a populated remote snapshot.
      final action =
          conflictResolution == ConflictAction.useLocal &&
              localSync.bookmarks.isEmpty
          ? ConflictAction.useRemote
          : conflictResolution;
      final mergedSync = switch (action) {
        ConflictAction.useLocal => localSync,
        ConflictAction.useRemote => remoteSync,
        ConflictAction.merge => localSync.mergeWith(remoteSync),
        ConflictAction.skip => null,
      };
      if (mergedSync == null) {
        return SyncResult.failure('存在冲突，请选择处理策略后重试');
      }

      if (action != ConflictAction.useLocal &&
          _countDifferences(localSync, mergedSync) != 0) {
        await _applyBookmarkSync(
          mergedSync,
          bookName,
          bookAuthor,
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      }

      if (action != ConflictAction.useRemote &&
          mergedSync.bookmarks.isNotEmpty &&
          _countDifferences(remoteSync, mergedSync) != 0) {
        await _webDavService.upload(
          remotePath,
          utf8.encode(jsonEncode(mergedSync.toJson())),
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      }

      return _synced(mergedSync.bookmarks.length, conflicts, startTime);
    } catch (e) {
      AppLogger.instance.error('Failed to sync bookmarks: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Sync all bookmarks
  Future<SyncResult> syncAllBookmarks({
    ConflictAction conflictResolution = ConflictAction.merge,
    void Function(int current, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      final books = await _bookRepository.getAllBooks();
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final allBookmarks = await _bookmarkRepository.getAllBookmarks();
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final bookPairs = {
        for (final book in books) (book.name, book.author),
        for (final bookmark in allBookmarks)
          (bookmark.bookName, bookmark.bookAuthor),
      };

      final totalBooks = bookPairs.length;
      int synced = 0;
      final failures = <String>[];
      int conflicts = 0;
      int index = 0;

      for (final (name, author) in bookPairs) {
        index++;
        onProgress?.call(index, totalBooks);
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

        final result = await syncBookmarks(
          name,
          author,
          conflictResolution: conflictResolution,
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

        if (!result.success) {
          failures.add('$name：${result.error ?? '同步失败'}');
        } else if (result.stats != null) {
          synced += result.stats!.bookmarksSynced;
          conflicts += result.stats!.bookmarksConflicts;
        }
      }

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info('All bookmarks synced: $synced bookmarks');

      return SyncResult(
        success: failures.isEmpty,
        error: failures.isEmpty ? null : failures.join('\n'),
        stats: SyncStats(
          progressSynced: 0,
          progressConflicts: 0,
          bookmarksSynced: synced,
          bookmarksConflicts: conflicts,
          configSynced: 0,
          syncDuration: duration,
        ),
      );
    } catch (e) {
      AppLogger.instance.error('Failed to sync all bookmarks: $e');
      return SyncResult.failure(e.toString());
    }
  }

  SyncResult _synced(int records, int conflicts, DateTime startTime) =>
      SyncResult.success(
        stats: SyncStats(
          progressSynced: 0,
          progressConflicts: 0,
          bookmarksSynced: records,
          bookmarksConflicts: conflicts,
          configSynced: 0,
          syncDuration: DateTime.now().difference(startTime),
        ),
      );

  // Compare records by ID, without comparing snapshot metadata or list order.
  int _countDifferences(BookmarkSync local, BookmarkSync remote) {
    if (identical(local, remote)) return 0;
    final remoteById = {for (final item in remote.bookmarks) item.time: item};
    var differences = 0;
    for (final item in local.bookmarks) {
      final other = remoteById.remove(item.time);
      if (other == null || !_sameRecord(item, other)) differences++;
    }
    return differences + remoteById.length;
  }

  bool _sameRecord(BookmarkItem a, BookmarkItem b) =>
      mapEquals(a.toJson(), b.toJson());

  /// Apply bookmark sync to local database
  Future<int> _applyBookmarkSync(
    BookmarkSync bookmarkSync,
    String bookName,
    String bookAuthor, {
    bool Function()? isCancelled,
  }) async {
    // Get existing bookmarks
    final existing = await _bookmarkRepository.getBookmarksByBook(
      bookName,
      bookAuthor,
    );

    final existingMap = {for (var b in existing) b.time: b};

    // Batch methods do not move the reader to the imported bookmark.
    final changes = <Bookmark>[];
    final deletions = <int>[];
    for (final item in bookmarkSync.bookmarks) {
      if (isCancelled?.call() ?? false) return 0;
      final bookmark = Bookmark(
        time: item.time,
        bookName: bookName,
        bookAuthor: bookAuthor,
        bookUrl: existingMap[item.time]?.bookUrl,
        chapterIndex: item.chapterIndex,
        chapterPos: item.chapterPos,
        chapterName: item.chapterName,
        bookText: item.bookText,
        content: item.content,
      );

      final current = existingMap[item.time];
      if (item.deleted) {
        if (current != null) deletions.add(item.time);
      } else if (current == null ||
          !_sameRecord(item, BookmarkItem.fromBookmark(current))) {
        changes.add(bookmark);
      }
    }
    if (changes.isNotEmpty) await _bookmarkRepository.insertBookmarks(changes);
    if (deletions.isNotEmpty && !(isCancelled?.call() ?? false)) {
      return changes.length +
          await _bookmarkRepository.deleteBookmarks(deletions);
    }
    return changes.length;
  }

  /// Delete bookmarks from WebDAV
  Future<bool> deleteBookmarks(String bookName, String bookAuthor) async {
    try {
      if (!_webDavService.isConfigured) {
        return false;
      }

      final fileName = _getBookmarkFileName(bookName, bookAuthor);
      final remotePath = 'bookmarks/$fileName';

      await _webDavService.delete(remotePath);
      AppLogger.instance.info('Bookmarks deleted: $bookName by $bookAuthor');
      return true;
    } catch (e) {
      AppLogger.instance.error('Failed to delete bookmarks: $e');
      return false;
    }
  }

  /// Get bookmark file name
  String _getBookmarkFileName(String bookName, String author) {
    final safeName = _replaceReservedChars('${bookName}_${author}_bookmarks');
    return '$safeName.json';
  }

  /// Replace reserved characters for filename
  String _replaceReservedChars(String text) {
    return text.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  }
}
