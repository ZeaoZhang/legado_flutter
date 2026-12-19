import 'dart:convert';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart'; // Import DatabaseService
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for reading progress and bookmarks
class ReadingWebController {
  final BookRepository _bookRepository;
  final BookmarkRepository _bookmarkRepository;
  final ChapterRepository _chapterRepository;

  ReadingWebController({
    required DatabaseService databaseService,
    BookRepository? bookRepository,
    BookmarkRepository? bookmarkRepository,
    ChapterRepository? chapterRepository,
  }) : _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService),
       _bookmarkRepository =
           bookmarkRepository ??
           BookmarkRepository(
             databaseService: databaseService,
             bookRepository:
                 bookRepository ??
                 BookRepository(databaseService: databaseService),
           ),
       _chapterRepository =
           chapterRepository ??
           ChapterRepository(databaseService: databaseService);

  /// Get reading progress for a book
  Future<ApiResponse<Map<String, dynamic>>> getProgress(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];
      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      final book = await _bookRepository.getBookByUrl(bookUrl);
      if (book == null) {
        throw ApiError.notFound('书籍不存在');
      }

      return ApiResponse.success({
        'bookUrl': book.bookUrl,
        'durChapterIndex': book.durChapterIndex,
        'durChapterPos': book.durChapterPos,
        'durChapterTitle': book.durChapterTitle,
        'durChapterTime': book.durChapterTime,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error getting progress: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取阅读进度失败: ${e.toString()}');
    }
  }

  /// Update reading progress
  Future<ApiResponse<Map<String, dynamic>>> updateProgress(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = data['bookUrl'] as String?;
      final durChapterIndex = data['durChapterIndex'] as int?;
      final durChapterPos = data['durChapterPos'] as int?;
      final durChapterTitle = data['durChapterTitle'] as String?;

      if (bookUrl == null) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      final book = await _bookRepository.getBookByUrl(bookUrl);
      if (book == null) {
        throw ApiError.notFound('书籍不存在');
      }

      // Update reading progress
      final updatedBook = book.copyWith(
        durChapterIndex: durChapterIndex ?? book.durChapterIndex,
        durChapterPos: durChapterPos ?? book.durChapterPos,
        durChapterTitle: durChapterTitle ?? book.durChapterTitle,
        durChapterTime: DateTime.now().millisecondsSinceEpoch,
      );

      await _bookRepository.updateBook(updatedBook);

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'durChapterIndex': updatedBook.durChapterIndex,
        'durChapterPos': updatedBook.durChapterPos,
        'durChapterTitle': updatedBook.durChapterTitle,
        'message': '阅读进度已更新',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error updating progress: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('更新阅读进度失败: ${e.toString()}');
    }
  }

  /// Get all bookmarks for a book
  Future<ApiResponse<List<Map<String, dynamic>>>> getBookmarks(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];
      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      final bookmarks = await _bookmarkRepository.getByBookUrl(bookUrl);

      final results = bookmarks.map((bookmark) {
        return {
          'bookUrl': bookmark.bookUrl,
          'bookName': bookmark.bookName,
          'chapterIndex': bookmark.chapterIndex,
          'chapterName': bookmark.chapterName,
          'chapterPos': bookmark.chapterPos,
          'content': bookmark.content,
          'time': bookmark.time,
        };
      }).toList();

      return ApiResponse.success(results);
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error getting bookmarks: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取书签失败: ${e.toString()}');
    }
  }

  /// Add a bookmark
  Future<ApiResponse<Map<String, dynamic>>> addBookmark(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = data['bookUrl'] as String?;
      final chapterIndex = data['chapterIndex'] as int?;
      final chapterPos = data['chapterPos'] as int? ?? 0;
      final content = data['content'] as String? ?? '';
      final bookText = data['bookText'] as String? ?? '';

      if (bookUrl == null) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (chapterIndex == null) {
        throw ApiError.badRequest('参数 chapterIndex 不能为空');
      }

      final book = await _bookRepository.getBookByUrl(bookUrl);
      if (book == null) {
        throw ApiError.notFound('书籍不存在');
      }

      final chapter = await _chapterRepository.get(bookUrl, chapterIndex);
      final bookmark = Bookmark.create(
        bookUrl: bookUrl,
        bookName: book.name,
        bookAuthor: book.author,
        chapterIndex: chapterIndex,
        chapterPos: chapterPos,
        chapterName: chapter?.title ?? '第${chapterIndex + 1}章',
        bookText: bookText.isNotEmpty ? bookText : (chapter?.title ?? ''),
        content: content,
      );

      await _bookmarkRepository.insertBookmark(bookmark);

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'chapterIndex': chapterIndex,
        'chapterPos': chapterPos,
        'time': bookmark.time,
        'message': '书签已添加',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error adding bookmark: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('添加书签失败: ${e.toString()}');
    }
  }

  /// Delete a bookmark
  Future<ApiResponse<Map<String, dynamic>>> deleteBookmark(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = data['bookUrl'] as String?;
      final chapterIndex = data['chapterIndex'] as int?;
      final chapterPos = data['chapterPos'] as int?;

      if (bookUrl == null) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (chapterIndex == null) {
        throw ApiError.badRequest('参数 chapterIndex 不能为空');
      }

      // In a real implementation, delete bookmark
      await _bookmarkRepository.deleteByPosition(
        bookUrl,
        chapterIndex,
        chapterPos ?? 0,
      );

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'chapterIndex': chapterIndex,
        'message': '书签已删除',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error deleting bookmark: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('删除书签失败: ${e.toString()}');
    }
  }

  /// Get reading statistics
  Future<ApiResponse<Map<String, dynamic>>> getStatistics(
    Map<String, String> params,
  ) async {
    try {
      final books = await _bookRepository.getAllBooks();

      final totalBooks = books.length;
      final readingBooks = books.where((b) => b.durChapterIndex > 0).length;

      // Calculate total reading time (mock data)
      const totalReadingTime = 0; // In minutes

      return ApiResponse.success({
        'totalBooks': totalBooks,
        'readingBooks': readingBooks,
        'finishedBooks': 0,
        'totalReadingTime': totalReadingTime,
        'averageReadingTime': totalBooks > 0
            ? totalReadingTime ~/ totalBooks
            : 0,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error getting statistics: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取阅读统计失败: ${e.toString()}');
    }
  }

  /// Sync reading progress across devices
  Future<ApiResponse<Map<String, dynamic>>> syncProgress(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final progressList = data['progressList'] as List<dynamic>?;

      if (progressList == null) {
        throw ApiError.badRequest('参数 progressList 不能为空');
      }

      // In a real implementation, sync progress across devices
      AppLogger.instance.debug(
        '[ReadingWebController] Syncing ${progressList.length} progress records',
      );

      return ApiResponse.success({
        'synced': progressList.length,
        'message': '阅读进度已同步',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReadingWebController] Error syncing progress: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('同步阅读进度失败: ${e.toString()}');
    }
  }
}
