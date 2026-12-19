import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/models/sync/annotation_sync.dart';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/models/sync/sync_package.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/text_annotation_repository.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/device_info.dart';

/// Service for synchronizing text annotations
class AnnotationSyncService {
  final WebDavService _webDavService;
  final BookRepository _bookRepository;
  final TextAnnotationRepository _annotationRepository;

  AnnotationSyncService({
    WebDavService? webDavService,
    TextAnnotationRepository? annotationRepository,
    BookRepository? bookRepository,
  }) : _bookRepository = bookRepository ?? BookRepository(),
       _webDavService = webDavService ?? WebDavService(),
       _annotationRepository =
           annotationRepository ?? TextAnnotationRepository();

  /// Upload annotations for a specific book, preferring local records.
  Future<SyncResult> uploadAnnotations(
    String bookUrl, {
    bool Function()? isCancelled,
  }) => _syncAnnotations(
    bookUrl,
    conflictResolution: ConflictAction.useLocal,
    uploadOnly: true,
    isCancelled: isCancelled,
  );

  /// Download annotations for a specific book
  Future<SyncResult> downloadAnnotations(String bookUrl) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      final fileName = _getAnnotationFileName(bookUrl);
      final remotePath = 'annotations/$fileName';

      // Download from WebDAV
      final data = await _webDavService.download(remotePath);
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final remoteAnnotationSync = AnnotationSync.fromJson(jsonData);
      if (remoteAnnotationSync.bookUrl != bookUrl) {
        return SyncResult.failure('远端批注不属于当前书籍，已中止同步');
      }

      final applied = await _applyAnnotationSync(remoteAnnotationSync, bookUrl);
      return _synced(applied, 0, startTime);
    } catch (e) {
      AppLogger.instance.error(
        'Failed to download annotations for $bookUrl: $e',
      );
      return SyncResult.failure(e.toString());
    }
  }

  /// Sync annotations bidirectionally for a specific book
  Future<SyncResult> syncAnnotations(
    String bookUrl, {
    ConflictAction conflictResolution = ConflictAction.merge,
    bool Function()? isCancelled,
  }) => _syncAnnotations(
    bookUrl,
    conflictResolution: conflictResolution,
    isCancelled: isCancelled,
  );

  Future<SyncResult> _syncAnnotations(
    String bookUrl, {
    required ConflictAction conflictResolution,
    bool uploadOnly = false,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      if (!_webDavService.isConfigured) {
        return SyncResult.failure('WebDAV not configured');
      }

      final fileName = _getAnnotationFileName(bookUrl);
      final remotePath = 'annotations/$fileName';

      // Get local annotations
      final localAnnotations = await _annotationRepository.getBookAnnotations(
        bookUrl,
      );
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      if (uploadOnly && localAnnotations.isEmpty) return SyncResult.success();

      final localAnnotationSync = AnnotationSync.fromAnnotations(
        bookUrl,
        localAnnotations,
        deviceId: await DeviceInfo.getDeviceId(),
      );

      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final exists = await _webDavService.exists(remotePath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      if (!exists) {
        if (localAnnotationSync.annotations.isEmpty) {
          return SyncResult.success();
        }
        final created = await _webDavService.createIfAbsent(
          remotePath,
          utf8.encode(jsonEncode(localAnnotationSync.toJson())),
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
        if (created) {
          return _synced(localAnnotationSync.annotations.length, 0, startTime);
        }
        // A concurrent writer created the file. Resolve against its records.
      }

      final data = await _webDavService.download(remotePath);
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final jsonData = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      final remoteAnnotationSync = AnnotationSync.fromJson(jsonData);
      if (remoteAnnotationSync.bookUrl != bookUrl) {
        return SyncResult.failure('远端批注不属于当前书籍，已中止同步');
      }
      final conflicts = _countDifferences(
        localAnnotationSync,
        remoteAnnotationSync,
      );
      if (conflicts == 0) return _synced(0, 0, startTime);

      // No local records cannot override a populated remote snapshot.
      final action =
          conflictResolution == ConflictAction.useLocal &&
              localAnnotationSync.annotations.isEmpty
          ? ConflictAction.useRemote
          : conflictResolution;
      final mergedSync = switch (action) {
        ConflictAction.useLocal => localAnnotationSync,
        ConflictAction.useRemote => remoteAnnotationSync,
        ConflictAction.merge => localAnnotationSync.mergeWith(
          remoteAnnotationSync,
        ),
        ConflictAction.skip => null,
      };
      if (mergedSync == null) {
        return SyncResult.failure('存在冲突，请选择处理策略后重试');
      }

      if (action != ConflictAction.useLocal &&
          _countDifferences(localAnnotationSync, mergedSync) != 0) {
        await _applyAnnotationSync(
          mergedSync,
          bookUrl,
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      }

      if (action != ConflictAction.useRemote &&
          mergedSync.annotations.isNotEmpty &&
          _countDifferences(remoteAnnotationSync, mergedSync) != 0) {
        await _webDavService.upload(
          remotePath,
          utf8.encode(jsonEncode(mergedSync.toJson())),
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      }

      return _synced(mergedSync.annotations.length, conflicts, startTime);
    } catch (e) {
      AppLogger.instance.error('Failed to sync annotations for $bookUrl: $e');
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
  int _countDifferences(AnnotationSync local, AnnotationSync remote) {
    if (identical(local, remote)) return 0;
    final remoteById = {for (final item in remote.annotations) item.id: item};
    var differences = 0;
    for (final item in local.annotations) {
      final other = remoteById.remove(item.id);
      if (other == null || !_sameRecord(item, other)) differences++;
    }
    return differences + remoteById.length;
  }

  bool _sameRecord(AnnotationSyncItem a, AnnotationSyncItem b) =>
      mapEquals(_recordFields(a), _recordFields(b));

  Map<String, dynamic> _recordFields(AnnotationSyncItem item) => item.toJson()
    ..['createTime'] = item.createTime.millisecondsSinceEpoch
    ..['updateTime'] = item.updateTime.millisecondsSinceEpoch;

  /// Apply annotation sync to local database
  Future<int> _applyAnnotationSync(
    AnnotationSync annotationSync,
    String bookUrl, {
    bool Function()? isCancelled,
  }) async {
    final existingAnnotations = await _annotationRepository.getBookAnnotations(
      bookUrl,
    );
    if (isCancelled?.call() ?? false) return 0;
    final book = await _bookRepository.getBookByUrl(bookUrl);
    final existingAnnotationMap = {for (var a in existingAnnotations) a.id: a};

    final changes = <Map<String, dynamic>>[];
    var deleted = 0;
    for (final item in annotationSync.annotations) {
      if (isCancelled?.call() ?? false) return deleted;
      final existing = existingAnnotationMap[item.id];
      if (item.deleted) {
        if (existing != null) {
          deleted += await _annotationRepository.deleteAnnotations([item.id]);
        }
      } else if (existing == null ||
          !_sameRecord(item, AnnotationSyncItem.fromTextAnnotation(existing))) {
        changes.add(
          _forBook(
            item,
            bookUrl,
            book?.name ?? existing?.bookName,
            book?.author ?? existing?.bookAuthor,
          ).toJson(),
        );
      }
    }
    if ((isCancelled?.call() ?? false) || changes.isEmpty) return deleted;
    // Import preserves the synced timestamp and does not change reading progress.
    final imported = await _annotationRepository.importAnnotations(
      changes,
      replaceExisting: true,
    );
    return deleted + imported;
  }

  TextAnnotation _forBook(
    AnnotationSyncItem item,
    String bookUrl,
    String? name,
    String? author,
  ) => item.toTextAnnotation().copyWith(
    bookUrl: bookUrl,
    bookName: name,
    bookAuthor: author,
  );

  /// Sync all annotations across all books
  Future<SyncResult> syncAllAnnotations({
    ConflictAction conflictResolution = ConflictAction.merge,
    void Function(int current, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    try {
      final startTime = DateTime.now();

      final books = await _bookRepository.getAllBooks();
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final annotatedUrls = await _annotationRepository
          .getAllBookUrlsWithAnnotations();
      if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');
      final allBookUrls = {
        for (final book in books) book.bookUrl,
        ...annotatedUrls,
      };
      final totalBooks = allBookUrls.length;

      int synced = 0;
      final failures = <String>[];
      int conflicts = 0;
      int index = 0;

      for (final bookUrl in allBookUrls) {
        index++;
        onProgress?.call(index, totalBooks);
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

        final result = await syncAnnotations(
          bookUrl,
          conflictResolution: conflictResolution,
          isCancelled: isCancelled,
        );
        if (isCancelled?.call() ?? false) return SyncResult.failure('同步已取消');

        if (!result.success) {
          failures.add('$bookUrl：${result.error ?? '同步失败'}');
        } else if (result.stats != null) {
          synced += result.stats!.bookmarksSynced;
          conflicts += result.stats!.bookmarksConflicts;
        }
      }

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info('All annotations synced: $synced annotations');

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
      AppLogger.instance.error('Failed to sync all annotations: $e');
      return SyncResult.failure(e.toString());
    }
  }

  /// Delete annotations from WebDAV for a specific book
  Future<bool> deleteAnnotations(String bookUrl) async {
    try {
      if (!_webDavService.isConfigured) {
        return false;
      }

      final fileName = _getAnnotationFileName(bookUrl);
      final remotePath = 'annotations/$fileName';

      await _webDavService.delete(remotePath);
      AppLogger.instance.info('Annotations deleted for $bookUrl');
      return true;
    } catch (e) {
      AppLogger.instance.error('Failed to delete annotations for $bookUrl: $e');
      return false;
    }
  }

  /// Get annotation file name
  String _getAnnotationFileName(String bookUrl) {
    final safeName = _replaceReservedChars(bookUrl);
    return '$safeName.json';
  }

  /// Replace reserved characters for filename
  String _replaceReservedChars(String text) {
    return text.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  }
}
