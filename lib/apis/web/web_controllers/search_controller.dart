import 'dart:convert';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/apis/web/utils/search_book_web_serializer.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart'; // Import DatabaseService
import 'package:legado_ios/services/search/full_source_search_runner.dart';
import 'package:legado_ios/services/search/full_source_search_session_store.dart';
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for search operations
class SearchWebController {
  final BookRepository _bookRepository;
  final SearchRepository _searchRepository;
  final BookSourceRepository _sourceRepository;
  final FullSourceSearchSessionStore _searchSessionStore;

  SearchWebController({
    required DatabaseService databaseService,
    BookRepository? bookRepository,
    SearchRepository? searchRepository,
    BookSourceRepository? sourceRepository,
    BookSourceService? bookSourceService,
    FullSourceSearchSessionStore? searchSessionStore,
  }) : _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService),
       _searchRepository =
           searchRepository ??
           SearchRepository(databaseService: databaseService),
       _sourceRepository =
           sourceRepository ??
           BookSourceRepository(databaseService: databaseService),
       _searchSessionStore =
           searchSessionStore ??
           FullSourceSearchSessionStore(
             runner: FullSourceSearchRunner(
               bookSourceService:
                   bookSourceService ??
                   BookSourceService(
                     sourceRepository ??
                         BookSourceRepository(databaseService: databaseService),
                   ),
             ),
           );

  /// Search books in local library
  Future<ApiResponse<List<Map<String, dynamic>>>> searchLocal(
    Map<String, String> params,
  ) async {
    try {
      final keyword = params['keyword'] ?? params['q'];
      if (keyword == null || keyword.isEmpty) {
        throw ApiError.badRequest('搜索关键词不能为空');
      }

      final books = await _bookRepository.searchBooks(keyword);

      final results = books.map((book) {
        return {
          'name': book.name,
          'author': book.author,
          'bookUrl': book.bookUrl,
          'coverUrl': book.coverUrl,
          'intro': book.intro,
          'kind': book.kind,
          'latestChapterTitle': book.latestChapterTitle,
          'origin': book.origin,
          'originName': book.originName,
        };
      }).toList();

      return ApiResponse.success(
        results,
        meta: {'keyword': keyword, 'total': results.length, 'source': 'local'},
      );
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error searching local: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('本地搜索失败: ${e.toString()}');
    }
  }

  /// Search books online (from book sources)
  Future<ApiResponse<Map<String, dynamic>>> searchOnline(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final keyword = (data['keyword'] as String?)?.trim();
      final sourceUrl = (data['sourceUrl'] as String?)?.trim();
      final groupName = (data['groupName'] as String?)?.trim();
      final sourceType = _parseSourceType(data['sourceType']);
      final maxConcurrent = _parseBoundedInt(
        data['maxConcurrent'],
        defaultValue: 1,
        min: 1,
        max: 1,
      );
      final timeoutSeconds = _parseBoundedInt(
        data['timeoutSeconds'],
        defaultValue: 30,
        min: 1,
        max: 120,
      );
      final maxResultsPerSource = _parseBoundedInt(
        data['maxResultsPerSource'],
        defaultValue: 0,
        min: 0,
        max: 200,
      );

      if (keyword == null || keyword.isEmpty) {
        throw ApiError.badRequest('搜索关键词不能为空');
      }

      // Save search keyword
      await _searchRepository.recordSearch(keyword);

      final sources = await _getSearchableSources(
        sourceUrl: sourceUrl,
        groupName: groupName,
        sourceType: sourceType,
      );

      final snapshot = _searchSessionStore.start(
        keyword: keyword,
        sources: sources,
        maxConcurrent: maxConcurrent,
        timeout: Duration(seconds: timeoutSeconds),
        maxResultsPerSource: maxResultsPerSource,
      );

      AppLogger.instance.debug(
        '[SearchWebController] Started search session ${snapshot.sessionId} for "$keyword" in ${sources.length} sources',
      );

      return ApiResponse.success(
        snapshot.toJson(includeResults: false),
        meta: {
          'source': sourceUrl == null || sourceUrl.isEmpty ? 'all' : 'single',
        },
      );
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error searching online: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('在线搜索失败: ${e.toString()}');
    }
  }

  Future<List<BookSource>> _getSearchableSources({
    String? sourceUrl,
    String? groupName,
    int? sourceType,
  }) async {
    List<BookSource> sources;
    if (sourceUrl != null && sourceUrl.isNotEmpty) {
      final source = await _sourceRepository.getBookSourceByUrl(sourceUrl);
      if (source == null) {
        throw ApiError.notFound('书源不存在');
      }
      sources = [source];
    } else if (groupName != null && groupName.isNotEmpty) {
      sources = await _sourceRepository.getSourcesByGroup(groupName);
    } else {
      sources = await _sourceRepository.getEnabledSources();
    }

    sources = sources.where((BookSource source) {
      final hasSearchUrl =
          source.searchUrl != null && source.searchUrl!.isNotEmpty;
      final typeMatches =
          sourceType == null || source.bookSourceType == sourceType;
      return source.enabled && hasSearchUrl && typeMatches;
    }).toList();

    if (sources.isEmpty) {
      throw ApiError.badRequest('没有可用的搜索书源');
    }
    return sources;
  }

  /// Get search results
  Future<ApiResponse<Map<String, dynamic>>> getSearchResults(
    Map<String, String> params,
  ) async {
    try {
      final sessionId = params['sessionId'];
      final keyword = params['keyword'];
      final snapshot = sessionId != null && sessionId.isNotEmpty
          ? _searchSessionStore.get(sessionId)
          : keyword != null && keyword.isNotEmpty
          ? _searchSessionStore.getLatestByKeyword(keyword)
          : null;

      if (snapshot == null) {
        if (sessionId != null && sessionId.isNotEmpty) {
          throw ApiError.notFound('搜索会话不存在');
        }
        if (keyword != null && keyword.isNotEmpty) {
          throw ApiError.notFound('没有找到该关键词的搜索会话，请先调用 /api/search/online');
        }
        throw ApiError.badRequest('参数 sessionId 或 keyword 不能为空');
      }

      return ApiResponse.success(
        _searchSnapshotToWebJson(snapshot),
        meta: {
          'keyword': snapshot.keyword,
          'total': snapshot.resultCount,
          'cached': false,
        },
      );
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error getting search results: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取搜索结果失败: ${e.toString()}');
    }
  }

  Map<String, dynamic> _searchSnapshotToWebJson(
    FullSourceSearchSnapshot snapshot,
  ) {
    return {
      ...snapshot.toJson(includeResults: false),
      'results': snapshot.results.map(_searchBookToWebJson).toList(),
    };
  }

  Map<String, dynamic> _searchBookToWebJson(SearchBook book) {
    return SearchBookWebSerializer.toJson(book);
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  static int? _parseSourceType(dynamic value) {
    final parsed = _parseInt(value);
    if (parsed != null) return parsed;
    if (value is! String) return null;

    switch (value.trim().toLowerCase()) {
      case 'book':
      case 'text':
      case 'novel':
        return 0;
      case 'audio':
        return 1;
      case 'image':
      case 'comic':
      case 'manga':
        return 2;
      case 'file':
        return 3;
      default:
        return null;
    }
  }

  static int _parseBoundedInt(
    dynamic value, {
    required int defaultValue,
    required int min,
    required int max,
  }) {
    final parsed = _parseInt(value);
    if (parsed == null) return defaultValue;
    if (parsed < min) return min;
    if (parsed > max) return max;
    return parsed;
  }

  /// Get search history
  Future<ApiResponse<List<String>>> getSearchHistory() async {
    try {
      final history = await _searchRepository.getAllKeywords();
      final keywords = history.map((h) => h.word).toList();

      return ApiResponse.success(keywords);
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error getting search history: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取搜索历史失败: ${e.toString()}');
    }
  }

  /// Clear search history
  Future<ApiResponse<Map<String, dynamic>>> clearSearchHistory() async {
    try {
      await _searchRepository.deleteAll();

      return ApiResponse.success({'message': '搜索历史已清除'});
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error clearing search history: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('清除搜索历史失败: ${e.toString()}');
    }
  }

  /// Get discover/explore content
  Future<ApiResponse<List<Map<String, dynamic>>>> getExplore(
    Map<String, String> params,
  ) async {
    try {
      final sourceUrl = params['sourceUrl'];

      if (sourceUrl != null) {
        final source = await _sourceRepository.getBookSourceByUrl(sourceUrl);
        if (source == null) {
          throw ApiError.notFound('书源不存在');
        }

        // In a real implementation, this would fetch explore content from source
        return ApiResponse.success([]);
      }

      // Get all sources with explore enabled
      final sources = await _sourceRepository.getEnabledSources();
      final exploreData = sources.map((source) {
        return {
          'sourceUrl': source.bookSourceUrl,
          'sourceName': source.bookSourceName,
          'hasExplore':
              source.exploreUrl != null && source.exploreUrl!.isNotEmpty,
        };
      }).toList();

      return ApiResponse.success(exploreData);
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error getting explore: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取发现内容失败: ${e.toString()}');
    }
  }

  /// Search in chapter content
  Future<ApiResponse<List<Map<String, dynamic>>>> searchInContent(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['bookUrl'];
      final keyword = params['keyword'];

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 bookUrl 不能为空');
      }

      if (keyword == null || keyword.isEmpty) {
        throw ApiError.badRequest('搜索关键词不能为空');
      }

      // In a real implementation, this would search through chapter content
      AppLogger.instance.debug(
        '[SearchWebController] Searching for "$keyword" in book $bookUrl',
      );

      return ApiResponse.success([]);
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error searching in content: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('内容搜索失败: ${e.toString()}');
    }
  }

  /// Get hot search keywords
  Future<ApiResponse<List<Map<String, dynamic>>>> getHotKeywords() async {
    try {
      // In a real implementation, this would return popular search keywords
      final hotKeywords = [
        {'keyword': '玄幻小说', 'count': 1234},
        {'keyword': '都市修仙', 'count': 987},
        {'keyword': '历史架空', 'count': 765},
      ];

      return ApiResponse.success(hotKeywords);
    } catch (e) {
      AppLogger.instance.error(
        '[SearchWebController] Error getting hot keywords: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取热门关键词失败: ${e.toString()}');
    }
  }
}
