import 'dart:convert';

import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/utils/logger.dart';

class RssWebController {
  late final RssRepository _repository;
  late final RssRefreshManager _refreshManager;

  RssWebController({
    RssRepository? rssRepository,
    required DatabaseService databaseService,
    RssRefreshManager? refreshManager,
    RssRefreshService? refreshService,
  }) {
    _repository =
        rssRepository ?? RssRepository(databaseService: databaseService);
    _refreshManager =
        refreshManager ??
        RssRefreshManager(
          service: refreshService ?? RssRefreshService(repository: _repository),
        );
  }

  /// Get all RSS sources
  Future<ApiResponse<List<Map<String, dynamic>>>> getSources() async {
    try {
      final sources = await _repository.getAllSources();
      final data = sources.map((source) => source.toJson()).toList();
      return ApiResponse.success(data);
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error getting sources: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取 RSS 源失败: ${e.toString()}');
    }
  }

  /// Get specific RSS source
  Future<ApiResponse<Map<String, dynamic>>> getSource(
    Map<String, String> params,
  ) async {
    final sourceUrl = params['url'] ?? params['sourceUrl'];
    if (sourceUrl == null || sourceUrl.isEmpty) {
      throw ApiError.badRequest('参数 sourceUrl 不能为空');
    }

    try {
      final source = await _repository.getSourceByUrl(sourceUrl);
      if (source == null) {
        throw ApiError.notFound('RSS 源不存在');
      }
      return ApiResponse.success(source.toJson());
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error getting source: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取 RSS 源失败: ${e.toString()}');
    }
  }

  /// Get RSS articles
  Future<ApiResponse<List<Map<String, dynamic>>>> getArticles(
    Map<String, String> params,
  ) async {
    final sourceUrl = params['sourceUrl'];
    if (sourceUrl == null || sourceUrl.isEmpty) {
      throw ApiError.badRequest('参数 sourceUrl 不能为空');
    }

    try {
      final articles = await _repository.getArticlesByOrigin(sourceUrl);
      final data = articles.map((article) => article.toJson()).toList();
      return ApiResponse.success(data);
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error getting articles: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取 RSS 文章失败: ${e.toString()}');
    }
  }

  /// Save RSS source(s)
  ///
  /// 支持以下三种格式:
  /// 1. 单个订阅源对象: {sourceUrl: "...", sourceName: "...", ...}
  /// 2. 订阅源数组: [{...}, {...}]
  /// 3. 同步封包: {rss_sources: [{...}, {...}], ...}
  ///
  /// 字段命名支持驼峰(Android/标准)和下划线(iOS内部)两种风格
  Future<ApiResponse<Map<String, dynamic>>> saveSource(String? postData) async {
    if (postData == null || postData.isEmpty) {
      throw ApiError.badRequest('请求数据为空');
    }

    try {
      final payload = jsonDecode(postData);
      final sourceMaps = <Map<String, dynamic>>[];

      // 识别三种文件结构
      if (payload is Map<String, dynamic>) {
        if (payload.containsKey('rss_sources')) {
          // 同步封包格式: {rss_sources: [...]}
          final sources = payload['rss_sources'];
          if (sources is List) {
            sourceMaps.addAll(sources.cast<Map<String, dynamic>>());
          } else {
            throw ApiError.badRequest('rss_sources 必须是数组');
          }
        } else {
          // 单个订阅源对象
          sourceMaps.add(payload);
        }
      } else if (payload is List) {
        // 订阅源数组
        sourceMaps.addAll(payload.cast<Map<String, dynamic>>());
      } else {
        throw ApiError.badRequest('不支持的数据格式');
      }

      if (sourceMaps.isEmpty) {
        throw ApiError.badRequest('没有要保存的 RSS 源');
      }

      // 解析并保存所有订阅源
      final savedUrls = <String>[];
      for (final map in sourceMaps) {
        final source = _parseRssSource(map);
        await _repository.insertOrUpdateSource(source);
        savedUrls.add(source.sourceUrl);
      }

      return ApiResponse.success({
        'count': savedUrls.length,
        'sourceUrls': savedUrls,
        'message': savedUrls.length == 1
            ? 'RSS 源已保存'
            : '已保存 ${savedUrls.length} 个 RSS 源',
      });
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error saving source: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('保存 RSS 源失败: ${e.toString()}');
    }
  }

  /// Delete RSS sources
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
            final url = item['sourceUrl'] ?? item['url'];
            if (url is String) {
              urls.add(url);
            }
          }
        }
      } else if (payload is Map<String, dynamic>) {
        final url = payload['sourceUrl'] ?? payload['url'];
        if (url is String) {
          urls.add(url);
        }
      }

      if (urls.isEmpty) {
        throw ApiError.badRequest('缺少 RSS 源 URL 列表');
      }

      final deleted = await _repository.deleteSources(urls);
      return ApiResponse.success({
        'deleted': deleted,
        'message': '已删除 $deleted 个 RSS 源',
      });
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error deleting sources: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('删除 RSS 源失败: ${e.toString()}');
    }
  }

  /// Mark article as read (origin-aware with link-only fallback).
  ///
  /// Accepts two forward-compatible payload shapes:
  /// - {origin, link} — preferred; pinpoints one article directly.
  /// - {link} — resolved to a single article across all sources;
  ///   rejected with 400 if multiple match or 404 if none match.
  Future<ApiResponse<Map<String, dynamic>>> markAsRead(String? postData) async {
    if (postData == null || postData.isEmpty) {
      throw ApiError.badRequest('请求数据为空');
    }

    try {
      final dynamic decoded;
      try {
        decoded = jsonDecode(postData);
      } on FormatException {
        throw ApiError.badRequest('请求数据格式错误');
      }

      if (decoded is! Map<String, dynamic>) {
        throw ApiError.badRequest('请求数据必须为 JSON 对象');
      }

      final link = (decoded['link'] as String?)?.trim();
      if (link == null || link.isEmpty) {
        throw ApiError.badRequest('参数 link 不能为空');
      }

      final origin = (decoded['origin'] as String?)?.trim();
      String resolvedOrigin;
      if (origin != null && origin.isNotEmpty) {
        resolvedOrigin = origin;
      } else {
        final candidates = await _repository.getArticlesByLink(link);
        if (candidates.isEmpty) {
          throw ApiError.notFound('未找到匹配的文章');
        }
        if (candidates.length > 1) {
          throw ApiError.badRequest('link 匹配到 ${candidates.length} 篇文章，请同时提供 origin 参数消歧');
        }
        resolvedOrigin = candidates.single.origin;
      }

      await _repository.markArticleAsRead(origin: resolvedOrigin, link: link);
      return ApiResponse.success({
        'message': '已标记为已读',
        'origin': resolvedOrigin,
        'link': link,
      });
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error marking as read: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('标记已读失败: ${e.toString()}');
    }
  }

  /// Refresh RSS feed (placeholder for actual sync job trigger)
  Future<ApiResponse<Map<String, dynamic>>> refreshFeed(
    Map<String, String> params,
  ) async {
    final sourceUrl = params['sourceUrl'];
    if (sourceUrl == null || sourceUrl.isEmpty) {
      throw ApiError.badRequest('参数 sourceUrl 不能为空');
    }

    try {
      final exists = await _repository.sourceExists(sourceUrl);
      if (!exists) {
        throw ApiError.notFound('RSS 源不存在');
      }
      final force = params['force'] == 'true';
      final task = await _refreshManager.enqueue(sourceUrl, force: force);
      AppLogger.instance.debug(
        '[RssWebController] Refresh queued for $sourceUrl',
      );

      return ApiResponse.success({
        'sourceUrl': sourceUrl,
        'taskId': task.id,
        'status': task.status.name,
        'queuedAt': task.queuedAt.toIso8601String(),
        if (task.startedAt != null)
          'startedAt': task.startedAt!.toIso8601String(),
        if (task.finishedAt != null)
          'finishedAt': task.finishedAt!.toIso8601String(),
        if (task.result != null) 'result': task.result!.toJson(),
        if (task.error != null) 'error': task.error,
      });
    } catch (e) {
      AppLogger.instance.error('[RssWebController] Error refreshing feed: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('刷新 RSS 源失败: ${e.toString()}');
    }
  }

  /// 解析单个 RSS 订阅源,支持驼峰和下划线两种字段命名
  ///
  /// 同时处理 bool 字段的类型转换（0/1/"true"/"false" -> bool）
  RssSource _parseRssSource(Map<String, dynamic> map) {
    // 检查必填字段 sourceUrl (两种命名都检查)
    if (!RssSourceCompat.hasSourceUrl(map)) {
      throw ApiError.badRequest('缺少必要字段 sourceUrl');
    }

    // 验证 sourceUrl 不为空
    final sourceUrl = RssSourceCompat.getSourceUrl(map);
    if (sourceUrl == null || sourceUrl.isEmpty) {
      throw ApiError.badRequest('sourceUrl 不能为空');
    }

    try {
      // 字段归一化:将驼峰命名转为下划线命名，并转换值类型
      final normalized = RssSourceCompat.normalizeMapWithValues(map);
      return RssSource.fromJson(normalized);
    } catch (e) {
      throw ApiError.badRequest('RSS 源数据格式错误: ${e.toString()}');
    }
  }
}
