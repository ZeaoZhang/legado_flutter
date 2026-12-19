import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/text_annotation_repository.dart';

/// Service to export and import synchronization data for a book.
class SyncDataExportService {
  final BookRepository _bookRepository;
  final BookmarkRepository _bookmarkRepository;
  final TextAnnotationRepository _annotationRepository;

  SyncDataExportService({
    required BookRepository bookRepository,
    required BookmarkRepository bookmarkRepository,
    required TextAnnotationRepository annotationRepository,
  }) : _bookRepository = bookRepository,
       _bookmarkRepository = bookmarkRepository,
       _annotationRepository = annotationRepository;

  /// Exports all syncable data for a given book to a JSON file.
  Future<File> exportBookData(String bookUrl) async {
    final book = await _bookRepository.getBookByUrl(bookUrl);
    if (book == null) {
      throw Exception('Book not found: $bookUrl');
    }

    final bookmarks = await _bookmarkRepository.getBookmarksByBook(
      book.name,
      book.author,
    );
    final annotations = await _annotationRepository.getBookAnnotations(bookUrl);

    final readingProgress = {
      'chapterIndex': book.durChapterIndex,
      'chapterPos': book.durChapterPos,
      'time': book.durChapterTime,
    };

    final data = {
      'bookUrl': bookUrl,
      'readingProgress': readingProgress,
      'bookmarks': bookmarks.map((b) => b.toJson()).toList(),
      'annotations': annotations.map((a) => a.toJson()).toList(),
    };

    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/$bookUrl.json');
    await file.writeAsString(jsonEncode(data));

    return file;
  }

  /// Imports syncable data from a JSON file into the database.
  Future<void> importBookData(File file) async {
    final content = await file.readAsString();
    final data = jsonDecode(content) as Map<String, dynamic>;

    final bookUrl = data['bookUrl'] as String?;
    if (bookUrl == null) {
      throw Exception('Invalid sync file: missing bookUrl');
    }

    final book = await _bookRepository.getBookByUrl(bookUrl);
    if (book == null) {
      // Book doesn't exist locally, so we can't import its data.
      // In a full implementation, we might want to handle this differently,
      // e.g., by creating a placeholder book.
      return;
    }

    // Import reading progress
    final progressData = data['readingProgress'] as Map<String, dynamic>?;
    if (progressData != null) {
      final remoteChapterIndex = progressData['chapterIndex'] as int? ?? 0;
      final remoteChapterPos = progressData['chapterPos'] as int? ?? 0;
      final remoteTime = progressData['time'] as int? ?? 0;

      // Only update if remote progress is newer
      if (remoteTime > book.durChapterTime) {
        await _bookRepository.updateBookProgress(
          bookUrl: bookUrl,
          chapterIndex: remoteChapterIndex,
          chapterPos: remoteChapterPos,
        );
      }
    }

    // Import bookmarks
    final remoteBookmarksData = data['bookmarks'] as List<dynamic>?;
    if (remoteBookmarksData != null) {
      final remoteBookmarks = remoteBookmarksData
          .map((b) => Bookmark.fromJson(b))
          .toList();
      final localBookmarks = await _bookmarkRepository.getBookmarksByBook(
        book.name,
        book.author,
      );

      final bookmarksToInsert = <Bookmark>[];
      final bookmarksToUpdate = <Bookmark>[];
      final localBookmarksToDelete = <int>[];

      for (final remoteBookmark in remoteBookmarks) {
        final existingLocalBookmark = localBookmarks.firstWhere(
          (b) => b.time == remoteBookmark.time,
          orElse: () => const Bookmark(
            time: 0,
            bookName: '',
            bookAuthor: '',
            chapterIndex: 0,
            chapterPos: 0,
            chapterName: '',
            bookText: '',
            content: '',
            bookUrl: '',
          ), // Placeholder for not found
        );

        if (existingLocalBookmark.time == 0) {
          // Remote bookmark doesn't exist locally, insert it
          bookmarksToInsert.add(remoteBookmark);
        } else if (remoteBookmark.time > existingLocalBookmark.time) {
          // Remote bookmark is newer, update local
          bookmarksToUpdate.add(remoteBookmark);
        } else {
          // Local bookmark is newer or same, keep local (no action needed)
        }
      }

      // Identify local bookmarks that were deleted remotely
      for (final localBookmark in localBookmarks) {
        if (!remoteBookmarks.any((b) => b.time == localBookmark.time)) {
          localBookmarksToDelete.add(localBookmark.time);
        }
      }

      if (bookmarksToInsert.isNotEmpty) {
        await _bookmarkRepository.insertBookmarks(bookmarksToInsert);
      }
      for (final bookmark in bookmarksToUpdate) {
        await _bookmarkRepository.updateBookmark(bookmark);
      }
      if (localBookmarksToDelete.isNotEmpty) {
        await _bookmarkRepository.deleteBookmarks(localBookmarksToDelete);
      }
    }

    // Import annotations
    final remoteAnnotationsData = data['annotations'] as List<dynamic>?;
    if (remoteAnnotationsData != null) {
      final remoteAnnotations = remoteAnnotationsData
          .map((a) => TextAnnotation.fromJson(a))
          .toList();
      final localAnnotations = await _annotationRepository.getBookAnnotations(
        bookUrl,
      );

      final annotationsToInsert = <TextAnnotation>[];
      final annotationsToUpdate = <TextAnnotation>[];
      final localAnnotationsToDelete = <int>[];

      for (final remoteAnnotation in remoteAnnotations) {
        final existingLocalAnnotation = localAnnotations.firstWhere(
          (a) => a.id == remoteAnnotation.id,
          orElse: () => const TextAnnotation(
            id: 0,
            bookUrl: '',
            bookName: '',
            bookAuthor: '',
            chapterIndex: 0,
            chapterName: '',
            startOffset: 0,
            endOffset: 0,
            selectedText: '',
            note: '',
            annotationType: AnnotationType.highlight,
            color: '',
            createTime: 0,
            updateTime: 0,
          ), // Placeholder for not found
        );

        if (existingLocalAnnotation.id == 0) {
          // Remote annotation doesn't exist locally, insert it
          annotationsToInsert.add(remoteAnnotation);
        } else if (remoteAnnotation.updateTime >
            existingLocalAnnotation.updateTime) {
          // Remote annotation is newer, update local
          annotationsToUpdate.add(remoteAnnotation);
        } else {
          // Local annotation is newer or same, keep local (no action needed)
        }
      }

      // Identify local annotations that were deleted remotely
      for (final localAnnotation in localAnnotations) {
        if (!remoteAnnotations.any((a) => a.id == localAnnotation.id)) {
          localAnnotationsToDelete.add(localAnnotation.id);
        }
      }

      if (annotationsToInsert.isNotEmpty) {
        await _annotationRepository.insertAnnotations(annotationsToInsert);
      }
      for (final annotation in annotationsToUpdate) {
        await _annotationRepository.updateAnnotation(annotation);
      }
      if (localAnnotationsToDelete.isNotEmpty) {
        await _annotationRepository.deleteAnnotations(localAnnotationsToDelete);
      }
    }
  }
}
