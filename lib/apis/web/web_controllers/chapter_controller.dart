import 'dart:convert';
import 'dart:io';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart'; // Import DatabaseService
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for chapter operations
class ChapterWebController {
  final ChapterRepository _chapterRepository;
  final ChapterCacheRepository _cacheRepository;
  final BookRepository _bookRepository;

  ChapterWebController({
    required DatabaseService databaseService,
    ChapterRepository? chapterRepository,
    ChapterCacheRepository? cacheRepository,
    BookRepository? bookRepository,
  }) : _chapterRepository =
           chapterRepository ??
           ChapterRepository(databaseService: databaseService),
       _cacheRepository =
           cacheRepository ??
           ChapterCacheRepository(databaseService: databaseService),
       _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService);

  /// Get chapter list for a book
  Future<ApiResponse<List<Map<String, dynamic>>>> getChapterList(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['url'];
      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 url 不能为空');
      }

      final book = await _bookRepository.getBookByUrl(bookUrl);
      if (book == null) {
        throw ApiError.notFound('书籍不存在: $bookUrl');
      }

      final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);

      final chapterList = chapters.map((chapter) {
        return {
          'index': chapter.index,
          'title': chapter.title,
          'url': chapter.url,
          'bookUrl': chapter.bookUrl,
          'isVolume': chapter.isVolume,
          'isVip': chapter.isVip,
          'isPay': chapter.isPay,
          'updateTime': chapter.updateTime ?? 0,
        };
      }).toList();

      return ApiResponse.success(chapterList);
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error getting chapter list: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取章节列表失败: ${e.toString()}');
    }
  }

  /// Get chapter content
  Future<ApiResponse<String>> getChapterContent(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];
      final indexStr = params['index'];

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (indexStr == null || indexStr.isEmpty) {
        throw ApiError.badRequest('参数 index 不能为空');
      }

      final index = int.tryParse(indexStr);
      if (index == null) {
        throw ApiError.badRequest('无效的章节索引');
      }

      final chapter = await _chapterRepository.get(bookUrl, index);
      if (chapter == null) {
        throw ApiError.notFound('章节不存在');
      }

      // Try to get from cache first
      final cachedIndexes = await _cacheRepository.getCachedChapterIndexes(
        bookUrl,
      );
      if (cachedIndexes.contains(index)) {
        final filePath = await _cacheRepository.getChapterCacheFilePath(
          bookUrl,
          index,
        );
        final file = File(filePath);
        if (await file.exists()) {
          final content = await file.readAsString();
          return ApiResponse.success(content);
        }
      }

      // If not in cache, need to fetch from source
      // In a real implementation, this would fetch from the book source
      throw ApiError.notFound('章节内容未缓存');
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error getting chapter content: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取章节内容失败: ${e.toString()}');
    }
  }

  /// Cache chapters
  Future<ApiResponse<Map<String, dynamic>>> cacheChapters(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = data['bookUrl'] as String?;
      final start = data['start'] as int?;
      final end = data['end'] as int?;

      if (bookUrl == null) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (start == null || end == null) {
        throw ApiError.badRequest('参数 start 和 end 不能为空');
      }

      // In a real implementation, this would queue chapters for caching
      AppLogger.instance.debug(
        '[ChapterWebController] Caching chapters $start-$end for $bookUrl',
      );

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'start': start,
        'end': end,
        'status': 'queued',
        'message': '章节已加入缓存队列',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error caching chapters: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('缓存章节失败: ${e.toString()}');
    }
  }

  /// Clear chapter cache
  Future<ApiResponse<Map<String, dynamic>>> clearCache(String? postData) async {
    try {
      if (postData == null || postData.isEmpty) {
        // Clear all cache
        final deletedCount = await _cacheRepository.clearAllCache();
        return ApiResponse.success({
          'message': '已清除所有章节缓存',
          'deletedCount': deletedCount,
        });
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = data['bookUrl'] as String?;

      if (bookUrl != null) {
        // Clear cache for specific book
        final deletedCount = await _cacheRepository.deleteAllBookCacheFiles(
          bookUrl,
        );
        return ApiResponse.success({
          'bookUrl': bookUrl,
          'message': '已清除该书籍的章节缓存',
          'deletedCount': deletedCount,
        });
      }

      throw ApiError.badRequest('无效的请求数据');
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error clearing cache: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('清除缓存失败: ${e.toString()}');
    }
  }

  /// Get cache status
  Future<ApiResponse<Map<String, dynamic>>> getCacheStatus(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
      final cachedIndexes = await _cacheRepository.getCachedChapterIndexes(
        bookUrl,
      );

      final total = chapters.length;
      final cached = cachedIndexes.length;
      final percentage = total > 0
          ? (cached / total * 100).toStringAsFixed(1)
          : '0';

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'total': total,
        'cached': cached,
        'percentage': percentage,
        'uncached': total - cached,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error getting cache status: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取缓存状态失败: ${e.toString()}');
    }
  }

  /// Get next chapter
  Future<ApiResponse<Map<String, dynamic>>> getNextChapter(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];
      final indexStr = params['index'];

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (indexStr == null) {
        throw ApiError.badRequest('参数 index 不能为空');
      }

      final currentIndex = int.tryParse(indexStr);
      if (currentIndex == null) {
        throw ApiError.badRequest('无效的章节索引');
      }

      final nextIndex = currentIndex + 1;
      final nextChapter = await _chapterRepository.get(bookUrl, nextIndex);

      if (nextChapter == null) {
        return ApiResponse.notFound('没有下一章节');
      }

      return ApiResponse.success({
        'index': nextChapter.index,
        'title': nextChapter.title,
        'url': nextChapter.url,
        'bookUrl': nextChapter.bookUrl,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error getting next chapter: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取下一章节失败: ${e.toString()}');
    }
  }

  /// Get previous chapter
  Future<ApiResponse<Map<String, dynamic>>> getPreviousChapter(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];
      final indexStr = params['index'];

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (indexStr == null) {
        throw ApiError.badRequest('参数 index 不能为空');
      }

      final currentIndex = int.tryParse(indexStr);
      if (currentIndex == null || currentIndex <= 0) {
        throw ApiError.badRequest('无效的章节索引');
      }

      final prevIndex = currentIndex - 1;
      final prevChapter = await _chapterRepository.get(bookUrl, prevIndex);

      if (prevChapter == null) {
        return ApiResponse.notFound('没有上一章节');
      }

      return ApiResponse.success({
        'index': prevChapter.index,
        'title': prevChapter.title,
        'url': prevChapter.url,
        'bookUrl': prevChapter.bookUrl,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ChapterWebController] Error getting previous chapter: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取上一章节失败: ${e.toString()}');
    }
  }
}
