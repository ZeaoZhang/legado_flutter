import 'dart:convert';

import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for book source operations
class BookSourceWebController {
  final BookSourceRepository _repository;

  BookSourceWebController({
    BookSourceRepository? repository,
    DatabaseService? databaseService,
  }) : _repository =
           repository ?? BookSourceRepository(databaseService: databaseService);

  /// Get all book sources
  Future<ApiResponse<List<Map<String, dynamic>>>> getSources() async {
    try {
      final sources = await _repository.getAllBookSources();
      final data = sources.map((source) => source.toJson()).toList();
      return ApiResponse.success(data);
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceWebController] Error getting sources: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取书源失败: ${e.toString()}');
    }
  }

  /// Get a specific book source
  Future<ApiResponse<Map<String, dynamic>>> getSource(
    Map<String, String> params,
  ) async {
    final url = params['url'] ?? params['bookSourceUrl'];
    if (url == null || url.isEmpty) {
      throw ApiError.badRequest('参数 url 不能为空');
    }

    try {
      final source = await _repository.getBookSourceByUrl(url);
      if (source == null) {
        throw ApiError.notFound('书源不存在: $url');
      }
      return ApiResponse.success(source.toJson());
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceWebController] Error getting source: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取书源失败: ${e.toString()}');
    }
  }

  /// Save a single book source (create or update)
  Future<ApiResponse<Map<String, dynamic>>> saveSource(String? postData) async {
    if (postData == null || postData.isEmpty) {
      throw ApiError.badRequest('请求数据为空');
    }

    try {
      final data = jsonDecode(postData) as Map<String, dynamic>;
      final source = _parseBookSource(data);
      await _repository.insertOrUpdateBookSource(source);
      return ApiResponse.success({
        'bookSourceUrl': source.bookSourceUrl,
        'message': '书源已保存',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceWebController] Error saving source: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('保存书源失败: ${e.toString()}');
    }
  }

  /// Save multiple book sources
  Future<ApiResponse<Map<String, dynamic>>> saveSources(
    String? postData,
  ) async {
    if (postData == null || postData.isEmpty) {
      throw ApiError.badRequest('请求数据为空');
    }

    try {
      final payload = jsonDecode(postData);
      if (payload is! List) {
        throw ApiError.badRequest('请求体必须是书源数组');
      }

      int success = 0;
      final errors = <String>[];
      final sources = <BookSource>[];

      for (final item in payload) {
        try {
          if (item is! Map<String, dynamic>) {
            throw ApiError.badRequest('书源数据格式错误');
          }
          sources.add(_parseBookSource(item));
          success++;
        } catch (e) {
          errors.add(e.toString());
        }
      }

      if (sources.isNotEmpty) {
        await _repository.insertOrUpdateBookSources(sources);
      }

      return ApiResponse.success({
        'imported': success,
        'failed': errors.length,
        'errors': errors,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceWebController] Error saving sources: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('批量保存书源失败: ${e.toString()}');
    }
  }

  /// Delete book sources by URLs
  Future<ApiResponse<Map<String, dynamic>>> deleteSources(
    String? postData,
  ) async {
    if (postData == null || postData.isEmpty) {
      throw ApiError.badRequest('请求数据为空');
    }

    try {
      final payload = jsonDecode(postData);
      final urls = <String>[];

      if (payload is List) {
        for (final item in payload) {
          if (item is String) {
            urls.add(item);
          } else if (item is Map<String, dynamic>) {
            final url = item['bookSourceUrl'] ?? item['url'];
            if (url is String) {
              urls.add(url);
            }
          }
        }
      } else if (payload is Map<String, dynamic>) {
        final url = payload['bookSourceUrl'] ?? payload['url'];
        if (url is String) {
          urls.add(url);
        }
      }

      if (urls.isEmpty) {
        throw ApiError.badRequest('缺少书源 URL 列表');
      }

      final deleted = await _repository.deleteBookSources(urls);
      return ApiResponse.success({
        'deleted': deleted,
        'message': '已删除 $deleted 条书源',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceWebController] Error deleting sources: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('删除书源失败: ${e.toString()}');
    }
  }

  BookSource _parseBookSource(Map<String, dynamic> data) {
    if (!data.containsKey('bookSourceUrl')) {
      throw ApiError.badRequest('缺少必要字段 bookSourceUrl');
    }
    if (!data.containsKey('bookSourceName')) {
      throw ApiError.badRequest('缺少必要字段 bookSourceName');
    }

    try {
      return BookSource.fromJson(data);
    } catch (e) {
      throw ApiError.badRequest('书源数据格式错误: ${e.toString()}');
    }
  }
}
