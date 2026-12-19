import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/web/utils/debug_session_manager.dart';
import 'package:legado_ios/models/api/api_request.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/apis/web/middleware/api_middleware.dart';
import 'package:legado_ios/apis/web/middleware/rate_limiter.dart';
import 'package:legado_ios/apis/web/web_controllers/book_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/book_source_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/chapter_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/search_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/reading_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/config_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/rss_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/replace_rule_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/ai_source_controller.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// API 路由处理器签名
typedef RouteHandler =
    Future<ApiResponse<dynamic>> Function(ApiRequest request);

/// API 路由定义
class ApiRoute {
  final String path;
  final String method;
  final RouteHandler handler;

  ApiRoute({required this.path, required this.method, required this.handler});
}

/// 中央 API 路由器（简化版 - 已移除认证功能）
///
/// 本地调试工具不需要认证，所有端点都是公开的
class ApiRouter {
  final ApiMiddleware _middleware = ApiMiddleware();
  final List<ApiRoute> _routes = [];

  // Services
  late final DatabaseService _databaseService;

  // Controllers
  late BookWebController _bookController;
  late BookSourceWebController _bookSourceController;
  late ChapterWebController _chapterController;
  late SearchWebController _searchController;
  late ReadingWebController _readingController;
  late ConfigWebController _configController;
  late RssWebController _rssController;
  late ReplaceRuleWebController _replaceRuleController;
  late AiSourceWebController _aiSourceController;

  bool _initialized = false;

  /// 初始化路由器
  Future<void> initialize({
    bool enableRateLimit = true,
    bool verbose = false,
  }) async {
    if (_initialized) return;

    // 初始化核心服务
    _databaseService = DatabaseService();
    await _databaseService.database; // 确保数据库已初始化

    // 初始化控制器
    _bookController = BookWebController(databaseService: _databaseService);
    _bookSourceController = BookSourceWebController(
      databaseService: _databaseService,
    );
    _chapterController = ChapterWebController(
      databaseService: _databaseService,
    );
    _searchController = SearchWebController(databaseService: _databaseService);
    _readingController = ReadingWebController(
      databaseService: _databaseService,
    );
    _configController = ConfigWebController(databaseService: _databaseService);
    _rssController = RssWebController(databaseService: _databaseService);
    _replaceRuleController = ReplaceRuleWebController(
      databaseService: _databaseService,
    );
    _aiSourceController = AiSourceWebController();

    // 添加全局中间件
    _middleware.use(loggingMiddleware(verbose: verbose));
    _middleware.use(corsMiddleware());
    _middleware.use(errorHandlerMiddleware(includeStackTrace: kDebugMode));
    _middleware.use(timeoutMiddleware());
    _middleware.use(securityHeadersMiddleware());

    if (enableRateLimit) {
      _middleware.use(tieredRateLimitMiddleware());
    }

    // 注册路由
    _registerRoutes();

    _initialized = true;
    AppLogger.instance.debug('[ApiRouter] 已初始化，共 ${_routes.length} 个路由');
  }

  /// 注册所有 API 路由
  void _registerRoutes() {
    // 书籍路由
    _addRoute('GET', '/api/books', _bookController.getBookshelf);
    _addRoute('GET', '/api/books/:id', _getBookDetails);
    _addRoute('POST', '/api/books', _bookController.saveBook);
    _addRoute('PUT', '/api/books/:id', _updateBook);
    _addRoute('DELETE', '/api/books/:id', _bookController.deleteBook);
    _addRoute('GET', '/api/books/:id/cover', _bookController.getCover);

    // 章节路由
    _addRoute(
      'GET',
      '/api/books/:bookId/chapters',
      _chapterController.getChapterList,
    );
    _addRoute('GET', '/api/chapters/:id', _chapterController.getChapterContent);
    _addRoute('POST', '/api/chapters/cache', _chapterController.cacheChapters);
    _addRoute('DELETE', '/api/chapters/cache', _chapterController.clearCache);
    _addRoute(
      'GET',
      '/api/chapters/cache/status',
      _chapterController.getCacheStatus,
    );

    // 搜索路由
    _addRoute('GET', '/api/search', _searchController.searchLocal);
    _addRoute('POST', '/api/search/online', _searchController.searchOnline);
    _addRoute('GET', '/api/search/results', _searchController.getSearchResults);
    _addRoute('GET', '/api/search/history', _searchController.getSearchHistory);
    _addRoute(
      'DELETE',
      '/api/search/history',
      _searchController.clearSearchHistory,
    );
    _addRoute('GET', '/api/search/hot', _searchController.getHotKeywords);
    _addRoute('GET', '/api/explore', _searchController.getExplore);

    // 阅读进度路由
    _addRoute('GET', '/api/reading/progress', _readingController.getProgress);
    _addRoute(
      'POST',
      '/api/reading/progress',
      _readingController.updateProgress,
    );
    _addRoute(
      'GET',
      '/api/reading/statistics',
      _readingController.getStatistics,
    );
    _addRoute('POST', '/api/reading/sync', _readingController.syncProgress);

    // 书签路由
    _addRoute('GET', '/api/bookmarks', _readingController.getBookmarks);
    _addRoute('POST', '/api/bookmarks', _readingController.addBookmark);
    _addRoute('DELETE', '/api/bookmarks', _readingController.deleteBookmark);

    // 书源路由
    _addRoute('GET', '/api/sources', _bookSourceController.getSources);
    _addRoute('GET', '/api/sources/:id', _bookSourceController.getSource);
    _addRoute('POST', '/api/sources', _bookSourceController.saveSource);
    _addRoute('PUT', '/api/sources/:id', _bookSourceController.saveSource);
    _addRoute(
      'DELETE',
      '/api/sources/:id',
      _bookSourceController.deleteSources,
    );
    _addRoute('POST', '/api/sources/import', _importSources);
    _addRoute('GET', '/api/sources/export', _exportSources);

    // 配置路由
    _addRoute('GET', '/api/config', _configController.getConfig);
    _addRoute('PUT', '/api/config', _configController.updateConfig);
    _addRoute('GET', '/api/config/:key', _configController.getConfigValue);
    _addRoute('POST', '/api/config/export', _configController.exportConfig);
    _addRoute('POST', '/api/config/import', _configController.importConfig);
    _addRoute('POST', '/api/config/reset', _configController.resetConfig);

    // RSS 路由
    _addRoute('GET', '/api/rss/sources', _rssController.getSources);
    _addRoute('GET', '/api/rss/sources/:id', _rssController.getSource);
    _addRoute('POST', '/api/rss/sources', _rssController.saveSource);
    _addRoute('DELETE', '/api/rss/sources', _rssController.deleteSources);
    _addRoute('GET', '/api/rss/articles', _rssController.getArticles);
    _addRoute('POST', '/api/rss/articles/read', _rssController.markAsRead);
    _addRoute('POST', '/api/rss/refresh', _rssController.refreshFeed);

    // 替换规则路由
    _addRoute('GET', '/api/replaceRules', _getReplaceRules);
    _addRoute('POST', '/api/replaceRules', _saveReplaceRule);
    _addRoute('DELETE', '/api/replaceRules', _deleteReplaceRule);
    _addRoute('POST', '/api/replaceRules/test', _testReplaceRule);
    _addRoute('GET', '/api/replaceRules/groups', _getReplaceRuleGroups);
    _addRoute('POST', '/api/replaceRules/enable', _setReplaceRuleEnabled);

    // 阅读配置路由
    _addRoute('GET', '/api/readConfig', _getReadConfig);
    _addRoute('POST', '/api/readConfig', _saveReadConfig);

    // 目录刷新路由
    _addRoute('GET', '/api/refreshToc', _refreshToc);

    // 本地书籍上传路由
    _addRoute('POST', '/api/addLocalBook', _addLocalBook);

    // 图片代理路由
    _addRoute('GET', '/api/image', _proxyImage);

    // 系统路由
    _addRoute('GET', '/api/system/info', _getSystemInfo);
    _addRoute('GET', '/api/system/health', _getHealthCheck);
    _addRoute('GET', '/api/system/sessions', _getDebugSessions);

    // AI 书源生成器路由
    _addRoute('GET', '/api/ai/config', _getAiConfig);
    _addRoute('POST', '/api/ai/config', _configureAi);
    _addRoute('POST', '/api/ai/test', _testAiConnection);
    _addRoute('POST', '/api/ai/generate', _generateAiSource);
    _addRoute('POST', '/api/ai/fix', _fixAiSource);
    _addRoute('POST', '/api/ai/import', _importAiSource);
    _addRoute('POST', '/api/ai/import-rss', _importAiRssSource);
    _addRoute('POST', '/api/ai/test-source', _testAiSource);
    // AI 多 Agent 路由
    _addRoute('POST', '/api/ai/multi-agent/config', _configureMultiAgent);
    _addRoute('POST', '/api/ai/multi-agent/generate', _generateMultiAgent);
    _addRoute(
      'POST',
      '/api/ai/multi-agent/generate-rss',
      _generateMultiAgentRss,
    );
    _addRoute('POST', '/api/ai/multi-agent/fix', _fixMultiAgent);
    _addRoute('GET', '/api/ai/multi-agent/progress', _getMultiAgentProgress);
    _addRoute('POST', '/api/ai/multi-agent/cancel', _cancelMultiAgent);

    // ========== 原版 Legado 兼容路由 ==========
    // 书架
    _addRoute('GET', '/getBookshelf', _bookController.getBookshelf);
    _addRoute('POST', '/saveBook', _bookController.saveBook);
    _addRoute('POST', '/deleteBook', _bookController.deleteBook);
    _addRoute('GET', '/getChapterList', _bookController.getChapterList);
    _addRoute('POST', '/saveBookProgress', _bookController.saveBookProgress);

    // 书源
    _addRoute('GET', '/getBookSources', _bookSourceController.getSources);
    _addRoute('POST', '/saveBookSource', _bookSourceController.saveSource);
    _addRoute('POST', '/saveBookSources', _bookSourceController.saveSources);
    _addRoute(
      'POST',
      '/deleteBookSources',
      _bookSourceController.deleteSources,
    );

    // 替换规则
    _addRoute('GET', '/getReplaceRules', _getReplaceRules);
    _addRoute('POST', '/saveReplaceRule', _saveReplaceRule);
    _addRoute('POST', '/deleteReplaceRule', _deleteReplaceRule);
    _addRoute('POST', '/testReplaceRule', _testReplaceRule);

    // 阅读配置
    _addRoute('GET', '/getReadConfig', _getReadConfig);
    _addRoute('POST', '/saveReadConfig', _saveReadConfig);

    // 目录刷新
    _addRoute('GET', '/refreshToc', _refreshToc);

    // 本地书籍上传
    _addRoute('POST', '/addLocalBook', _addLocalBook);

    // RSS
    _addRoute('GET', '/getRssSources', _rssController.getSources);
    _addRoute('POST', '/saveRssSource', _rssController.saveSource);
    _addRoute('POST', '/deleteRssSources', _rssController.deleteSources);
  }

  /// 添加路由
  void _addRoute(String method, String path, dynamic handler) {
    _routes.add(
      ApiRoute(
        method: method,
        path: path,
        handler: (request) async {
          if (handler is RouteHandler) {
            return await handler(request);
          }

          // 根据方法类型处理查询参数或 POST 数据
          if (method == 'GET') {
            if (handler
                is Future<ApiResponse<dynamic>> Function(Map<String, String>)) {
              return await handler(request.queryParameters);
            }
          } else {
            if (handler is Future<ApiResponse<dynamic>> Function(String?)) {
              return await handler(request.body);
            }
          }

          throw ApiError.internal('无效的处理器签名');
        },
      ),
    );
  }

  /// 处理传入的请求
  Future<ApiResponse<dynamic>?> handleRequest(HttpRequest httpRequest) async {
    if (!_initialized) {
      throw StateError('ApiRouter not initialized. Call initialize() first.');
    }

    final apiRequest = ApiRequest(httpRequest);

    // 读取 POST/PUT 请求的请求体
    if (httpRequest.method == 'POST' ||
        httpRequest.method == 'PUT' ||
        httpRequest.method == 'PATCH') {
      final bodyBytes = await httpRequest.fold<List<int>>(
        <int>[],
        (previous, element) => previous..addAll(element),
      );
      apiRequest.body = utf8.decode(bodyBytes);

      if (apiRequest.isJson && apiRequest.body!.isNotEmpty) {
        try {
          apiRequest.jsonBody =
              jsonDecode(apiRequest.body!) as Map<String, dynamic>;
        } catch (e) {
          return ApiResponse.badRequest('Invalid JSON body');
        }
      }
    }

    // 查找匹配的路由
    final route = _findRoute(apiRequest.method, apiRequest.path);

    if (route == null) {
      return null; // 不是 API 路由，交给静态文件处理
    }

    // 执行中间件链
    try {
      final response = await _middleware.execute(apiRequest, () async {
        // 执行路由处理器
        return await route.handler(apiRequest);
      });

      return response;
    } on ApiError catch (e) {
      return ApiResponse.error(
        e.message,
        statusCode: e.statusCode,
        meta: e.details,
      );
    } catch (e) {
      AppLogger.instance.error('[ApiRouter] 意外错误: $e');
      return ApiResponse.error('服务器内部错误', statusCode: 500);
    }
  }

  /// 查找匹配的路由
  ApiRoute? _findRoute(String method, String path) {
    for (final route in _routes) {
      if (route.method == method && _pathMatches(route.path, path)) {
        return route;
      }
    }
    return null;
  }

  /// 检查路径是否匹配路由模式
  bool _pathMatches(String pattern, String path) {
    // 简单路径匹配（可以用专业的路由库增强）
    if (pattern == path) return true;

    // 处理路径参数 (:id)
    final patternParts = pattern.split('/');
    final pathParts = path.split('/');

    if (patternParts.length != pathParts.length) return false;

    for (int i = 0; i < patternParts.length; i++) {
      if (patternParts[i].startsWith(':')) continue; // 路径参数
      if (patternParts[i] != pathParts[i]) return false;
    }

    return true;
  }

  // 路由处理器实现
  Future<ApiResponse<dynamic>> _getBookDetails(ApiRequest request) async {
    final pathParts = request.path.split('/');
    final bookUrl = Uri.decodeComponent(pathParts.last);
    return _bookController.getBookDetail(bookUrl);
  }

  Future<ApiResponse<dynamic>> _updateBook(ApiRequest request) async {
    final result = await _bookController.saveBook(request.body);
    return result;
  }

  Future<ApiResponse<dynamic>> _importSources(ApiRequest request) async {
    final result = await _bookSourceController.saveSources(request.body);
    return result;
  }

  Future<ApiResponse<dynamic>> _exportSources(ApiRequest request) async {
    final result = await _bookSourceController.getSources();
    return result;
  }

  Future<ApiResponse<dynamic>> _getSystemInfo(ApiRequest request) async {
    return ApiResponse.success({
      'version': '1.0.0',
      'platform': Platform.operatingSystem,
      'apiVersion': 'v1',
      'features': {
        'authentication': false, // 已移除认证功能
        'webdav': true,
        'tts': true,
        'rss': true,
      },
    });
  }

  Future<ApiResponse<dynamic>> _getHealthCheck(ApiRequest request) async {
    return ApiResponse.success({
      'status': 'healthy',
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Future<ApiResponse<dynamic>> _getDebugSessions(ApiRequest request) async {
    final sessionManager = DebugSessionManager();
    return ApiResponse.success(sessionManager.getStatistics());
  }

  // 替换规则处理器
  Future<ApiResponse<dynamic>> _getReplaceRules(ApiRequest request) async {
    return _replaceRuleController.getReplaceRules(
      params: request.queryParameters,
    );
  }

  Future<ApiResponse<dynamic>> _saveReplaceRule(ApiRequest request) async {
    return _replaceRuleController.saveReplaceRule(request.body);
  }

  Future<ApiResponse<dynamic>> _deleteReplaceRule(ApiRequest request) async {
    return _replaceRuleController.deleteReplaceRule(request.body);
  }

  Future<ApiResponse<dynamic>> _testReplaceRule(ApiRequest request) async {
    return _replaceRuleController.testReplaceRule(request.body);
  }

  Future<ApiResponse<dynamic>> _getReplaceRuleGroups(ApiRequest request) async {
    return _replaceRuleController.getReplaceRuleGroups();
  }

  Future<ApiResponse<dynamic>> _setReplaceRuleEnabled(
    ApiRequest request,
  ) async {
    return _replaceRuleController.setRuleEnabled(request.body);
  }

  // 阅读配置处理器
  Future<ApiResponse<dynamic>> _getReadConfig(ApiRequest request) async {
    return _bookController.getReadConfig();
  }

  Future<ApiResponse<dynamic>> _saveReadConfig(ApiRequest request) async {
    return _bookController.saveReadConfig(request.body);
  }

  // 目录刷新处理器
  Future<ApiResponse<dynamic>> _refreshToc(ApiRequest request) async {
    return _bookController.refreshToc(request.queryParameters);
  }

  // 本地书籍上传处理器
  Future<ApiResponse<dynamic>> _addLocalBook(ApiRequest request) async {
    return _bookController.addLocalBook(request.body);
  }

  // 图片代理处理器
  Future<ApiResponse<dynamic>> _proxyImage(ApiRequest request) async {
    final result = await _bookController.proxyImage(request.queryParameters);
    // 这里返回的是原始图片数据，需要特殊处理
    // 由于 ApiResponse 不支持二进制数据，暂时返回 Base64 编码
    final bytes = result['data'] as List<int>;
    return ApiResponse.success({
      'contentType': result['contentType'],
      'data': base64.encode(bytes),
      'size': bytes.length,
    });
  }

  // AI 书源生成器处理器
  Future<ApiResponse<dynamic>> _getAiConfig(ApiRequest request) async {
    return _aiSourceController.getConfigStatus();
  }

  Future<ApiResponse<dynamic>> _configureAi(ApiRequest request) async {
    return _aiSourceController.configureApi(request.body);
  }

  Future<ApiResponse<dynamic>> _testAiConnection(ApiRequest request) async {
    return _aiSourceController.testConnection();
  }

  Future<ApiResponse<dynamic>> _generateAiSource(ApiRequest request) async {
    return _aiSourceController.generateSource(request.body);
  }

  Future<ApiResponse<dynamic>> _fixAiSource(ApiRequest request) async {
    return _aiSourceController.fixSource(request.body);
  }

  Future<ApiResponse<dynamic>> _importAiSource(ApiRequest request) async {
    return _aiSourceController.importSource(request.body);
  }

  Future<ApiResponse<dynamic>> _importAiRssSource(ApiRequest request) async {
    return _aiSourceController.importRssSource(request.body);
  }

  Future<ApiResponse<dynamic>> _testAiSource(ApiRequest request) async {
    return _aiSourceController.testSource(request.body);
  }

  // AI 多 Agent 处理器
  Future<ApiResponse<dynamic>> _configureMultiAgent(ApiRequest request) async {
    return _aiSourceController.configureMultiAgent(request.body);
  }

  Future<ApiResponse<dynamic>> _generateMultiAgent(ApiRequest request) async {
    return _aiSourceController.generateSourceMultiAgent(request.body);
  }

  Future<ApiResponse<dynamic>> _generateMultiAgentRss(
    ApiRequest request,
  ) async {
    return _aiSourceController.generateRssSourceMultiAgent(request.body);
  }

  Future<ApiResponse<dynamic>> _fixMultiAgent(ApiRequest request) async {
    return _aiSourceController.fixSourceMultiAgent(request.body);
  }

  Future<ApiResponse<dynamic>> _getMultiAgentProgress(
    ApiRequest request,
  ) async {
    // SSE 流端点，返回提示信息（实际 SSE 流需要在 WebServer 层特殊处理）
    final stream = _aiSourceController.getProgressStream();
    if (stream == null) {
      return ApiResponse.badRequest('没有进行中的生成任务');
    }
    return ApiResponse.success({
      'message': '请使用 SSE 连接获取进度流',
      'endpoint': '/api/ai/multi-agent/progress',
    });
  }

  Future<ApiResponse<dynamic>> _cancelMultiAgent(ApiRequest request) async {
    return _aiSourceController.cancelGeneration();
  }
}
