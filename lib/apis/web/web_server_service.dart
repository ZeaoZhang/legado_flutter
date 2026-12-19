import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'package:legado_ios/apis/web/access_session.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/apis/web/middleware/rate_limiter.dart';
import 'package:legado_ios/apis/web/web_controllers/book_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/book_source_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/chapter_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/config_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/ai_source_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/reading_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/rss_controller.dart';
import 'package:legado_ios/apis/web/web_controllers/search_controller.dart';
import 'package:legado_ios/apis/web/web_server_config.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/apis/web/web_socket_server.dart'
    as legacy_web_socket;
import 'package:legado_ios/utils/logger.dart';

enum WebModule {
  shelf('/vue/'),
  reader('/vue/#/chapter'),
  bookSource('/vue/#/bookSource'),
  rssSource('/vue/#/rssSource');

  const WebModule(this.destination);
  final String destination;
}

/// Shelf powered Web Server providing HTTP API, WebSocket, and static Web UI.
///
/// 简化版 - 已移除认证功能，专注于本地调试
class WebServerService {
  static const Set<String> _legacyApiPaths = {
    'getBookshelf',
    'saveBook',
    'deleteBook',
    'getChapterList',
    'getBookContent',
    'saveBookProgress',
    'getBookSources',
    'saveBookSource',
    'saveBookSources',
    'deleteBookSources',
    'getReadConfig',
    'saveReadConfig',
    'getRssSources',
    'saveRssSource',
    'saveRssSources',
    'deleteRssSources',
    'cover',
    'image',
  };

  WebServerService._internal();

  // Creating the settings provider must not start JS engines or their timers.
  Handler _buildHandler() {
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
    _aiSourceController = AiSourceWebController();

    _router = Router();
    _configureRoutes();

    return const Pipeline()
        .addMiddleware(_corsMiddleware())
        .addMiddleware(_errorHandlingMiddleware())
        .addHandler(_dispatchRequest);
  }

  static WebServerService? _instance;

  factory WebServerService() {
    _instance ??= WebServerService._internal();
    return _instance!;
  }

  // Core services
  final DatabaseService _databaseService = DatabaseService();
  final WebServerConfig _config = WebServerConfig();
  WebAccessSession? _session;
  String? get pairingCode => _session?.invitation;

  HttpServer? _httpServer;
  legacy_web_socket.WebSocketServer? _webSocketServer;

  // Server state
  int _port = 1122;
  bool _isRunning = false;
  final List<String> _hostAddresses = [];

  bool _rateLimitEnabled = true;

  RateLimiter _httpRateLimiter = RateLimiter(
    maxRequests: 120,
    window: const Duration(minutes: 1),
  );
  RateLimiter _wsRateLimiter = RateLimiter(
    maxRequests: 30,
    window: const Duration(minutes: 1),
  );

  SecurityOverrides _overrides = const SecurityOverrides();

  // HTTP pipeline
  late final Router _router;
  late final Handler _handler = _buildHandler();

  // Controllers
  late final BookWebController _bookController;
  late final BookSourceWebController _bookSourceController;
  late final ChapterWebController _chapterController;
  late final SearchWebController _searchController;
  late final ReadingWebController _readingController;
  late final ConfigWebController _configController;
  late final RssWebController _rssController;
  late final AiSourceWebController _aiSourceController;

  /// Start the HTTP and WebSocket servers.
  Future<bool> start({int? port}) async {
    if (_isRunning) {
      AppLogger.instance.debug('[WebServer] Server already running');
      return true;
    }

    try {
      _port = port ?? _port;

      await _initializeSecurity();
      _session = _config.allowRemoteAccess ? WebAccessSession() : null;

      _httpServer = await shelf_io.serve(
        _handler,
        _config.allowRemoteAccess
            ? InternetAddress.anyIPv4
            : InternetAddress.loopbackIPv4,
        _port,
        poweredByHeader: null,
      );
      _httpServer!.autoCompress = true;
      _port = _httpServer!.port;

      _webSocketServer = legacy_web_socket.WebSocketServer();
      await _webSocketServer!.start(_port + 1, session: _session);

      await _updateHostAddresses();
      _isRunning = true;

      AppLogger.instance.debug(
        '[WebServer] HTTP server started on port $_port',
      );
      AppLogger.instance.debug(
        '[WebServer] WebSocket server started on port ${_port + 1}',
      );
      AppLogger.instance.debug(
        '[WebServer] Available at: ${_hostAddresses.join(', ')}',
      );

      return true;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[WebServer] Failed to start server: $e');
      if (kDebugMode) {
        AppLogger.instance.debug(stackTrace.toString());
      }
      await stop();
      return false;
    }
  }

  /// Stop the HTTP and WebSocket servers.
  Future<void> stop() async {
    if (_httpServer == null && _webSocketServer == null) return;

    try {
      await _httpServer?.close(force: true);
      await _webSocketServer?.stop();
    } catch (e, stackTrace) {
      AppLogger.instance.error('[WebServer] Error stopping server: $e');
      if (kDebugMode) {
        AppLogger.instance.debug(stackTrace.toString());
      }
    } finally {
      _httpServer = null;
      _webSocketServer = null;
      _session = null;
      _hostAddresses.clear();
      _isRunning = false;
      AppLogger.instance.debug('[WebServer] Server stopped');
    }
  }

  /// Apply security overrides (mainly for tests).
  void applySecurityOverrides(SecurityOverrides overrides) {
    _overrides = overrides;
    if (_isRunning) {
      _httpRateLimiter = RateLimiter(
        maxRequests: overrides.httpMaxRequests ?? _httpRateLimiter.maxRequests,
        window: overrides.httpWindow ?? _httpRateLimiter.window,
      );
      _wsRateLimiter = RateLimiter(
        maxRequests: overrides.wsMaxRequests ?? _wsRateLimiter.maxRequests,
        window: overrides.wsWindow ?? _wsRateLimiter.window,
      );
      _rateLimitEnabled = overrides.disableRateLimit != true;
    }
  }

  /// Dispatch incoming requests to API router or static asset handler.
  Future<Response> _dispatchRequest(Request request) async {
    final segments = request.url.pathSegments;
    if (isStoreRelease &&
        segments.length >= 2 &&
        segments.first == 'api' &&
        segments[1] == 'ai') {
      return _jsonResponse({
        'isSuccess': false,
        'errorMsg': '请在应用内打开「AI 书源生成」，确认 AI 数据发送后再继续。',
        'data': null,
      }, statusCode: 403);
    }

    if (segments.length == 1 && segments.first == 'web-config') {
      return _jsonResponse({
        'isSuccess': true,
        'errorMsg': '',
        'data': _webEntryPoints(request),
      });
    }

    if (segments.isNotEmpty && segments.first == 'api') {
      return await _handleApiRequest(request);
    }

    if (segments.isNotEmpty && segments.first == 'logs') {
      return _jsonResponse({
        'isSuccess': true,
        'errorMsg': '',
        'data': const <String>[],
      });
    }

    if (_isLegacyApiRequest(request)) {
      return await _handleLegacyRequest(request);
    }

    return await _serveStaticFile(request);
  }

  Future<Response> _handleApiRequest(Request request) async {
    return await _executeSecured(request, (securedRequest) async {
      final response = await _router.call(securedRequest);

      if (response.statusCode == 404) {
        return _jsonResponse({
          'isSuccess': false,
          'errorMsg': 'API endpoint not found: ${request.url.path}',
          'data': null,
        }, statusCode: 404);
      }

      return response;
    });
  }

  bool _isLegacyApiRequest(Request request) {
    final segments = request.url.pathSegments;
    if (segments.length != 1) {
      return false;
    }
    return _legacyApiPaths.contains(segments.first);
  }

  Future<Response> _handleLegacyRequest(Request request) async {
    return await _executeSecured(request, (securedRequest) async {
      final response = await _router.call(securedRequest);

      if (response.statusCode == 404) {
        return await _serveStaticFile(request);
      }

      return response;
    });
  }

  /// Configure REST API routes.
  void _configureRoutes() {
    // Books
    _router.get('/api/books', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _bookController.getBookshelf(params: params));
    });

    _router.get('/api/books/<id>', (Request request, String id) async {
      final bookUrl = Uri.decodeComponent(id);
      return _respond(() => _bookController.getBookDetail(bookUrl));
    });

    _router.post('/api/books', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _bookController.saveBook(body));
    });

    _router.put('/api/books/<id>', (Request request, String id) async {
      final body = await request.readAsString();
      final bookUrl = Uri.decodeComponent(id);
      final data = body.isEmpty
          ? jsonEncode({'bookUrl': bookUrl})
          : jsonEncode(_mergeJson(body, {'bookUrl': bookUrl}));
      return _respond(() => _bookController.saveBook(data));
    });

    _router.delete('/api/books/<id>', (Request request, String id) async {
      final bookUrl = Uri.decodeComponent(id);
      return _respond(() => _bookController.deleteBookByUrl(bookUrl));
    });

    _router.get('/api/books/<id>/cover', (Request request, String id) async {
      final bookUrl = Uri.decodeComponent(id);
      return _respond(() => _bookController.getCover({'path': bookUrl}));
    });

    // Legacy bookshelf routes used by bundled Vue web UI.
    _router.get('/getBookshelf', (Request request) async {
      final params = _mergedParams(request);
      return _legacyJsonResponse(
        () => _bookController.getBookshelf(params: params),
      );
    });

    _router.post('/saveBook', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _bookController.saveBook(body));
    });

    _router.post('/deleteBook', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _bookController.deleteBook(body));
    });

    _router.get('/getChapterList', (Request request) async {
      final params = _mergedParams(request);
      return _legacyJsonResponse(() => _bookController.getChapterList(params));
    });

    _router.get('/getBookContent', (Request request) async {
      final params = _mergedParams(
        request,
        extra: {
          if (request.url.queryParameters['url'] != null)
            'bookUrl': request.url.queryParameters['url']!,
        },
      );
      return _legacyJsonResponse(
        () => _chapterController.getChapterContent(params),
      );
    });

    _router.post('/saveBookProgress', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _bookController.saveBookProgress(body));
    });

    _router.get('/getReadConfig', (Request request) async {
      return _legacyJsonResponse(
        _bookController.getReadConfig,
        stringifyData: true,
      );
    });

    _router.post('/saveReadConfig', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _bookController.saveReadConfig(body));
    });

    _router.get('/cover', (Request request) async {
      return _legacyImageResponse(_mergedParams(request));
    });

    _router.get('/image', (Request request) async {
      return _legacyImageResponse(_mergedParams(request));
    });

    // Chapters
    _router.get('/api/books/<bookId>/chapters', (
      Request request,
      String bookId,
    ) async {
      final params = _mergedParams(
        request,
        extra: {
          'url': Uri.decodeComponent(bookId),
          'bookUrl': Uri.decodeComponent(bookId),
        },
      );
      return _respond(() => _chapterController.getChapterList(params));
    });

    _router.get('/api/chapters/<id>', (Request request, String id) async {
      final params = _mergedParams(
        request,
        extra: {'index': Uri.decodeComponent(id)},
      );
      return _respond(() => _chapterController.getChapterContent(params));
    });

    _router.post('/api/chapters/cache', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _chapterController.cacheChapters(body));
    });

    _router.delete('/api/chapters/cache', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _chapterController.clearCache(body));
    });

    _router.get('/api/chapters/cache/status', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _chapterController.getCacheStatus(params));
    });

    // Search
    _router.get('/api/search', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _searchController.searchLocal(params));
    });

    _router.post('/api/search/online', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _searchController.searchOnline(body));
    });

    _router.get('/api/search/results', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _searchController.getSearchResults(params));
    });

    _router.get('/api/search/history', (Request request) async {
      return _respond(_searchController.getSearchHistory);
    });

    _router.delete('/api/search/history', (Request request) async {
      return _respond(_searchController.clearSearchHistory);
    });

    _router.get('/api/search/hot', (Request request) async {
      return _respond(_searchController.getHotKeywords);
    });

    _router.get('/api/explore', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _searchController.getExplore(params));
    });

    // Reading progress
    _router.get('/api/reading/progress', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _readingController.getProgress(params));
    });

    _router.post('/api/reading/progress', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _readingController.updateProgress(body));
    });

    _router.get('/api/reading/statistics', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _readingController.getStatistics(params));
    });

    _router.post('/api/reading/sync', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _readingController.syncProgress(body));
    });

    // Bookmarks
    _router.get('/api/bookmarks', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _readingController.getBookmarks(params));
    });

    _router.post('/api/bookmarks', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _readingController.addBookmark(body));
    });

    _router.delete('/api/bookmarks', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _readingController.deleteBookmark(body));
    });

    // Book sources
    _router.get('/api/sources', (Request request) async {
      return _respond(_bookSourceController.getSources);
    });

    _router.get('/api/sources/<id>', (Request request, String id) async {
      final params = _mergedParams(
        request,
        extra: {'url': Uri.decodeComponent(id)},
      );
      return _respond(() => _bookSourceController.getSource(params));
    });

    _router.post('/api/sources', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _bookSourceController.saveSource(body));
    });

    _router.put('/api/sources/<id>', (Request request, String id) async {
      final body = await request.readAsString();
      final payload = body.isEmpty
          ? jsonEncode({'bookSourceUrl': Uri.decodeComponent(id)})
          : jsonEncode(
              _mergeJson(body, {'bookSourceUrl': Uri.decodeComponent(id)}),
            );
      return _respond(() => _bookSourceController.saveSource(payload));
    });

    _router.delete('/api/sources/<id>', (Request request, String id) async {
      final payload = jsonEncode([Uri.decodeComponent(id)]);
      return _respond(() => _bookSourceController.deleteSources(payload));
    });

    _router.post('/api/sources/import', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _bookSourceController.saveSources(body));
    });

    _router.get('/api/sources/export', (Request request) async {
      return _respond(_bookSourceController.getSources);
    });

    // Configuration
    _router.get('/api/config', (Request request) async {
      return _respond(_configController.getConfig);
    });

    _router.put('/api/config', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _configController.updateConfig(body));
    });

    _router.get('/api/config/<key>', (Request request, String key) async {
      final params = {'key': Uri.decodeComponent(key)};
      return _respond(() => _configController.getConfigValue(params));
    });

    _router.post('/api/config/export', (Request request) async {
      return _respond(_configController.exportConfig);
    });

    _router.post('/api/config/import', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _configController.importConfig(body));
    });

    _router.post('/api/config/reset', (Request request) async {
      await request.read().drain<void>();
      return _respond(_configController.resetConfig);
    });

    // RSS
    _router.get('/api/rss/sources', (Request request) async {
      return _respond(_rssController.getSources);
    });

    _router.get('/api/rss/sources/<id>', (Request request, String id) async {
      final params = _mergedParams(
        request,
        extra: {'url': Uri.decodeComponent(id)},
      );
      return _respond(() => _rssController.getSource(params));
    });

    _router.post('/api/rss/sources', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _rssController.saveSource(body));
    });

    _router.delete('/api/rss/sources', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _rssController.deleteSources(body));
    });

    _router.get('/api/rss/articles', (Request request) async {
      final params = _mergedParams(request);
      return _respond(() => _rssController.getArticles(params));
    });

    _router.post('/api/rss/articles/read', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _rssController.markAsRead(body));
    });

    _router.post('/api/rss/refresh', (Request request) async {
      final body = await request.readAsString();
      Map<String, String> params;
      if (body.isNotEmpty) {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        params = decoded.map((key, value) => MapEntry(key, '$value'));
      } else {
        params = _mergedParams(request);
      }
      return _respond(() => _rssController.refreshFeed(params));
    });

    // AI source generator
    _router.get('/api/ai/config', (Request request) async {
      return _respond(_aiSourceController.getConfigStatus);
    });

    _router.post('/api/ai/config', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.configureApi(body));
    });

    _router.post('/api/ai/test', (Request request) async {
      await request.read().drain<void>();
      return _respond(_aiSourceController.testConnection);
    });

    _router.post('/api/ai/generate', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.generateSource(body));
    });

    _router.post('/api/ai/fix', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.fixSource(body));
    });

    _router.post('/api/ai/import', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.importSource(body));
    });

    _router.post('/api/ai/import-rss', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.importRssSource(body));
    });

    _router.post('/api/ai/test-source', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.testSource(body));
    });

    _router.post('/api/ai/multi-agent/config', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.configureMultiAgent(body));
    });

    _router.post('/api/ai/multi-agent/generate', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.generateSourceMultiAgent(body));
    });

    _router.post('/api/ai/multi-agent/generate-rss', (Request request) async {
      final body = await request.readAsString();
      return _respond(
        () => _aiSourceController.generateRssSourceMultiAgent(body),
      );
    });

    _router.post('/api/ai/multi-agent/fix', (Request request) async {
      final body = await request.readAsString();
      return _respond(() => _aiSourceController.fixSourceMultiAgent(body));
    });

    _router.get('/api/ai/multi-agent/progress', (Request request) async {
      await request.read().drain<void>();
      final stream = _aiSourceController.getProgressStream();
      if (stream == null) {
        return _toResponse(ApiResponse.badRequest('没有进行中的生成任务'));
      }
      final eventStream = () async* {
        yield ': connected\n\n';
        yield* stream.map(
          (progress) => 'data: ${jsonEncode(progress.toJson())}\n\n',
        );
      }();
      return Response(
        200,
        body: eventStream.transform(utf8.encoder),
        headers: {
          'Content-Type': 'text/event-stream; charset=utf-8',
          'Cache-Control': 'no-cache',
          'Connection': 'keep-alive',
          'X-Accel-Buffering': 'no',
        },
      );
    });

    _router.post('/api/ai/multi-agent/cancel', (Request request) async {
      await request.read().drain<void>();
      return _respond(_aiSourceController.cancelGeneration);
    });

    _router.get('/getBookSources', (Request request) async {
      return _legacyJsonResponse(_bookSourceController.getSources);
    });

    _router.post('/saveBookSource', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _bookSourceController.saveSource(body));
    });

    _router.post('/saveBookSources', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _bookSourceController.saveSources(body));
    });

    _router.post('/deleteBookSources', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(
        () => _bookSourceController.deleteSources(body),
      );
    });

    _router.get('/getRssSources', (Request request) async {
      return _legacyJsonResponse(_rssController.getSources);
    });

    _router.post('/saveRssSource', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _rssController.saveSource(body));
    });

    _router.post('/saveRssSources', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _rssController.saveSource(body));
    });

    _router.post('/deleteRssSources', (Request request) async {
      final body = await request.readAsString();
      return _legacyJsonResponse(() => _rssController.deleteSources(body));
    });

    // System info
    _router.get('/api/system/info', (Request request) async {
      return _jsonResponse({
        'isSuccess': true,
        'errorMsg': '',
        'data': {
          'version': '1.0.0',
          'platform': Platform.operatingSystem,
          'apiVersion': 'v1',
          'httpPort': _port,
          'websocketPort': _port + 1,
          'authenticationEnabled': _session != null,
          'rateLimit': _httpRateLimiter.maxRequests,
          'rateWindowSeconds': _httpRateLimiter.window.inSeconds,
        },
      });
    });

    _router.get('/api/system/health', (Request request) async {
      return _jsonResponse({
        'isSuccess': true,
        'errorMsg': '',
        'data': {
          'status': 'healthy',
          'timestamp': DateTime.now().toIso8601String(),
          'httpServer': _isRunning,
          'websocketServer': _webSocketServer?.isRunning ?? false,
        },
      });
    });

    // WebSocket info
    _router.get('/api/websocket/info', (Request request) async {
      return _jsonResponse({
        'isSuccess': true,
        'errorMsg': '',
        'data': {
          'running': _webSocketServer?.isRunning ?? false,
          'port': _port + 1,
          'clientCount': 0,
          'url': primaryAddress.isNotEmpty
              ? primaryAddress
                    .replaceFirst('http', 'ws')
                    .replaceFirst(RegExp(':$_port\$'), ':${_port + 1}')
              : 'ws://localhost:${_port + 1}',
        },
      });
    });
  }

  /// Wrap controller calls and convert to Shelf responses.
  Future<Response> _respond(Future<dynamic> Function() handler) async {
    final result = await handler();
    return _toResponse(result);
  }

  Future<Response> _legacyJsonResponse(
    Future<dynamic> Function() handler, {
    bool stringifyData = false,
  }) async {
    final result = await handler();
    final payload = _toLegacyPayload(result, stringifyData: stringifyData);
    final statusCode =
        payload.remove('statusCode') as int? ??
        ((payload['isSuccess'] as bool? ?? true) ? 200 : 400);
    return _jsonResponse(payload, statusCode: statusCode);
  }

  Future<Response> _legacyImageResponse(Map<String, String> params) async {
    final imagePath = params['path'] ?? params['url'];
    if (imagePath == null || imagePath.isEmpty) {
      throw ApiError.badRequest('图片路径不能为空');
    }

    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      final proxied = await _bookController.proxyImage({
        ...params,
        'url': imagePath,
      });
      final headers = (proxied['headers'] as Map<String, dynamic>).map(
        (key, value) => MapEntry(key, '$value'),
      );
      return Response(
        proxied['statusCode'] as int? ?? 200,
        body: proxied['data'] as List<int>,
        headers: headers,
      );
    }

    final file = File(imagePath);
    if (!await file.exists()) {
      throw ApiError.notFound('图片文件不存在: $imagePath');
    }

    final bytes = await file.readAsBytes();
    final mimeType = lookupMimeType(imagePath) ?? 'application/octet-stream';
    return Response.ok(
      bytes,
      headers: {
        'Content-Type': mimeType,
        'Content-Length': bytes.length.toString(),
        'Cache-Control': 'public, max-age=86400',
      },
    );
  }

  Response _toResponse(dynamic result) {
    if (result is Response) {
      return result;
    }
    if (result is ApiResponse) {
      final status = result.statusCode ?? (result.isSuccess ? 200 : 500);
      return _jsonResponse(result.toJson(), statusCode: status);
    }
    if (result is Map<String, dynamic>) {
      // 确保 Map 包含必需的字段
      final isSuccess = result['isSuccess'] as bool? ?? true;
      final errorMsg = result['errorMsg'] as String? ?? '';
      final data = result['data'];
      final status = result['statusCode'] as int? ?? (isSuccess ? 200 : 400);

      return _jsonResponse({
        'isSuccess': isSuccess,
        'errorMsg': errorMsg,
        'data': data,
      }, statusCode: status);
    }
    if (result is List) {
      return _jsonResponse({'isSuccess': true, 'errorMsg': '', 'data': result});
    }
    return _jsonResponse({'isSuccess': true, 'errorMsg': '', 'data': result});
  }

  Map<String, dynamic> _toLegacyPayload(
    dynamic result, {
    bool stringifyData = false,
  }) {
    final payload = <String, dynamic>{};

    if (result is ApiResponse) {
      payload.addAll(result.toJson());
      if (result.statusCode != null) {
        payload['statusCode'] = result.statusCode;
      }
    } else if (result is Map<String, dynamic>) {
      payload.addAll(result);
    } else if (result is List) {
      payload['isSuccess'] = true;
      payload['errorMsg'] = '';
      payload['data'] = result;
    } else {
      payload['isSuccess'] = true;
      payload['errorMsg'] = '';
      payload['data'] = result;
    }

    payload['isSuccess'] = payload['isSuccess'] as bool? ?? true;
    payload['errorMsg'] = payload['errorMsg'] as String? ?? '';

    if (payload.containsKey('data')) {
      final normalized = _legacyNormalizeData(payload['data']);
      payload['data'] = stringifyData && normalized != null
          ? jsonEncode(normalized)
          : normalized;
    }

    if (payload.containsKey('meta')) {
      payload['meta'] = _legacyNormalizeData(payload['meta']);
    }

    return payload;
  }

  dynamic _legacyNormalizeData(dynamic value) {
    if (value is List) {
      return value.map(_legacyNormalizeData).toList();
    }

    if (value is Map) {
      return value.map<String, dynamic>((key, entryValue) {
        return MapEntry(
          _snakeToCamel('$key'),
          _legacyNormalizeData(entryValue),
        );
      });
    }

    return value;
  }

  String _snakeToCamel(String value) {
    if (!value.contains('_')) {
      return value;
    }

    final parts = value.split('_');
    if (parts.isEmpty) {
      return value;
    }

    return parts.first +
        parts.skip(1).map((part) {
          if (part.isEmpty) {
            return '';
          }
          return '${part[0].toUpperCase()}${part.substring(1)}';
        }).join();
  }

  /// Serve Flutter asset-based web UI.
  Future<Response> _serveStaticFile(Request request) async {
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, body: 'Method Not Allowed');
    }

    var requestedPath = request.url.path;

    // 默认入口使用 Vue Web UI，避免用户从设置页复制主地址时落到旧界面。
    if (requestedPath.isEmpty || requestedPath == '/') {
      return Response.found('/vue/');
    }

    if (requestedPath == 'index.html') {
      return Response.found('/vue/');
    } else if (requestedPath.endsWith('/')) {
      requestedPath = '${requestedPath}index.html';
    }

    if (requestedPath.contains('..')) {
      return Response.forbidden('Invalid path');
    }

    final assetPath = 'assets/web/$requestedPath';

    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List();
      final mimeType =
          lookupMimeType(requestedPath) ?? 'application/octet-stream';

      if (requestedPath == 'vue/index.html') {
        final html = _injectVueIndexHtml(request, utf8.decode(bytes));
        return Response(
          200,
          body: utf8.encode(html),
          headers: {
            'Content-Type': 'text/html; charset=utf-8',
            'Cache-Control': 'no-cache',
          },
        );
      }

      return Response(
        200,
        body: bytes,
        headers: {'Content-Type': mimeType, 'Cache-Control': 'no-cache'},
      );
    } catch (_) {
      // Fallback to Vue SPA index.html for client-side routing
      if (requestedPath != 'vue/index.html') {
        try {
          final data = await rootBundle.load('assets/web/vue/index.html');
          final html = _injectVueIndexHtml(
            request,
            utf8.decode(data.buffer.asUint8List()),
          );
          return Response(
            200,
            body: utf8.encode(html),
            headers: {
              'Content-Type': 'text/html; charset=utf-8',
              'Cache-Control': 'no-cache',
            },
          );
        } catch (_) {}
      }

      return Response(
        404,
        body: _notFoundHtml(requestedPath),
        headers: {'Content-Type': 'text/html; charset=utf-8'},
      );
    }
  }

  Map<String, String> _webEntryPoints(Request request) {
    final host = _requestHostWithoutPort(request.headers['host']);
    final baseUrl = 'http://$host:$_port';
    return {
      'http': '$baseUrl/',
      'webSocket': 'ws://$host:${_port + 1}/',
      'shelf': '$baseUrl${WebModule.shelf.destination}',
      'reader': '$baseUrl${WebModule.reader.destination}',
      'bookSource': '$baseUrl${WebModule.bookSource.destination}',
      'rssSource': '$baseUrl${WebModule.rssSource.destination}',
    };
  }

  String _requestHostWithoutPort(String? hostHeader) {
    final host = hostHeader?.trim();
    if (host == null || host.isEmpty) {
      return '127.0.0.1';
    }
    if (host.startsWith('[')) {
      final endBracket = host.indexOf(']');
      if (endBracket != -1) {
        return host.substring(0, endBracket + 1);
      }
    }
    final colonIndex = host.lastIndexOf(':');
    if (colonIndex != -1 && host.indexOf(':') == colonIndex) {
      return host.substring(0, colonIndex);
    }
    return host;
  }

  String _injectVueIndexHtml(Request request, String html) {
    final config = jsonEncode(_webEntryPoints(request));
    const style =
        '<style>:root { color-scheme: light dark; } body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif; background: #f2f2f7; } @media (prefers-color-scheme: dark) { body { background: #000000; } }</style>';
    final runtimeConfig = '<script>window.LEGADO_WEB_CONFIG=$config;</script>';
    return html.replaceFirst(
      '<head>',
      '<head>$runtimeConfig$style<base href="/vue/">',
    );
  }

  String _notFoundHtml(String path) {
    return '''
<!DOCTYPE html>
<html lang="zh-CN">
  <head>
    <meta charset="UTF-8">
    <title>404 - Not Found</title>
    <style>
      body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; padding: 48px; color: #2c3e50; background: #f5f6fa; }
      .card { max-width: 560px; margin: 0 auto; background: #fff; border-radius: 16px; padding: 40px; box-shadow: 0 18px 48px rgba(44, 62, 80, 0.08); }
      h1 { margin: 0 0 16px; font-size: 28px; }
      p { margin: 0 0 12px; line-height: 1.6; }
      code { background: #ecf0f1; padding: 2px 6px; border-radius: 4px; }
    </style>
  </head>
  <body>
    <div class="card">
      <h1>页面未找到</h1>
      <p>访问的资源 <code>/$path</code> 不存在。</p>
      <p>请确认地址是否正确，或返回首页继续操作。</p>
      <p><a href="/">返回首页</a></p>
    </div>
  </body>
</html>
''';
  }

  Map<String, String> _mergedParams(
    Request request, {
    Map<String, String>? extra,
  }) {
    final params = <String, String>{};
    params.addAll(request.url.queryParameters);
    request.params.forEach((key, value) {
      params[key] = Uri.decodeComponent(value);
    });
    if (extra != null) {
      params.addAll(extra);
    }
    return params;
  }

  Map<String, dynamic> _mergeJson(String body, Map<String, dynamic> extra) {
    final original = body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>;
    return {...original, ...extra};
  }

  /// Update cached host addresses.
  Future<void> _updateHostAddresses() async {
    _hostAddresses.clear();
    if (_session == null) {
      _hostAddresses.add('http://127.0.0.1:$_port');
      return;
    }
    final addresses = <String>{};

    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: true,
        type: InternetAddressType.IPv4,
      );

      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.type == InternetAddressType.IPv4 &&
              !address.address.startsWith('169.254')) {
            addresses.add('http://${address.address}:$_port');
          }
        }
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[WebServer] Error getting network interfaces: $e',
      );
      if (kDebugMode) {
        AppLogger.instance.debug(stackTrace.toString());
      }
    }

    if (addresses.isEmpty) {
      addresses.add('http://127.0.0.1:$_port');
    }

    _hostAddresses.addAll(addresses.toList()..sort());
  }

  /// JSON response helper.
  ///
  /// 自动确保响应包含前端必需的 `errorMsg` 字段，
  /// 避免新增路由遗漏导致前端报"后端返回内容格式错误"。
  Response _jsonResponse(Map<String, dynamic> payload, {int statusCode = 200}) {
    // 强制确保 errorMsg 字段存在（前端拦截器要求）
    final normalized = Map<String, dynamic>.from(payload);
    if (!normalized.containsKey('errorMsg')) {
      normalized['errorMsg'] = null;
    }
    return Response(
      statusCode,
      body: jsonEncode(normalized),
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-cache',
      },
    );
  }

  /// Middleware for error handling.
  Middleware _errorHandlingMiddleware() {
    return (Handler inner) {
      return (Request request) async {
        try {
          final response = await inner(request);
          return response;
        } on ApiError catch (error, stackTrace) {
          AppLogger.instance.error(
            '[WebServer] API error on ${request.method} ${request.requestedUri}: ${error.message}',
          );
          if (kDebugMode && error.stackTrace != null) {
            AppLogger.instance.debug(error.stackTrace.toString());
          } else if (kDebugMode) {
            AppLogger.instance.debug(stackTrace.toString());
          }
          return _jsonResponse(
            error.toJson(includeStackTrace: kDebugMode),
            statusCode: error.statusCode,
          );
        } catch (e, stackTrace) {
          AppLogger.instance.error(
            '[WebServer] Unexpected error on ${request.method} ${request.requestedUri}: $e',
          );
          if (kDebugMode) {
            AppLogger.instance.debug(stackTrace.toString());
          }
          return _jsonResponse({
            'isSuccess': false,
            'errorMsg': '服务器内部错误',
            'data': kDebugMode
                ? {
                    'exception': e.toString(),
                    'stackTrace': stackTrace.toString(),
                  }
                : null,
          }, statusCode: 500);
        }
      };
    };
  }

  /// Middleware for CORS support.
  Middleware _corsMiddleware() {
    return (Handler inner) {
      return (Request request) async {
        final origin = request.headers['origin'];
        final host = request.headers['host'];
        if (origin != null && origin != 'http://$host') {
          return Response.forbidden('不允许跨站访问');
        }
        final session = _session;
        if (session != null) {
          if (request.method == 'GET' && request.url.path == 'pair') {
            final Map<String, List<String>> query;
            try {
              query = request.url.queryParametersAll;
            } on FormatException {
              // Do not let error logging include the invitation query string.
              return Response(400, body: '配对链接无效');
            }
            final codes = query['code'];
            final cookie = session.pair(
              codes != null && codes.length == 1 ? codes.single : null,
            );
            if (cookie == null) return Response.forbidden('配对链接无效');
            final destinations = query['next'];
            final destination = destinations == null
                ? WebModule.shelf.destination
                : destinations.length == 1
                ? destinations.single
                : null;
            if (destination == null ||
                !WebModule.values.any(
                  (module) => module.destination == destination,
                )) {
              return Response(400, body: '配对目标无效');
            }
            return Response.found(
              destination,
              headers: {
                'set-cookie': '$cookie; HttpOnly; SameSite=Strict; Path=/',
                'referrer-policy': 'no-referrer',
                'cache-control': 'no-store',
              },
            );
          }
          if (!session.acceptsCookie(request.headers['cookie'])) {
            return Response.forbidden('请扫描应用中本次启动的配对二维码');
          }
        }
        if (request.method == 'OPTIONS') {
          return Response.ok('', headers: _corsHeaders(request));
        }

        final response = await inner(request);
        final headers = Map<String, String>.from(response.headers);
        headers.addAll(_corsHeaders(request));
        return response.change(headers: headers);
      };
    };
  }

  Map<String, String> _corsHeaders(Request request) {
    final origin = request.headers['origin'];
    final requestedHeaders =
        request.headers['access-control-request-headers'] ??
        'origin, content-type, accept, authorization, x-api-key';

    return {
      'Access-Control-Allow-Origin': ?origin,
      'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, PATCH, OPTIONS',
      'Access-Control-Allow-Headers': requestedHeaders,
      'Access-Control-Allow-Credentials': 'true',
      'Access-Control-Expose-Headers':
          'Content-Type, Cache-Control, X-RateLimit-Limit, X-RateLimit-Remaining, X-RateLimit-Reset',
    };
  }

  Future<void> _initializeSecurity() async {
    await _config.initialize();

    final httpLimit = _overrides.httpMaxRequests ?? 120;
    final httpWindow = _overrides.httpWindow ?? const Duration(minutes: 1);
    _httpRateLimiter = RateLimiter(maxRequests: httpLimit, window: httpWindow);

    final wsLimit = _overrides.wsMaxRequests ?? 30;
    final wsWindow = _overrides.wsWindow ?? const Duration(minutes: 1);
    _wsRateLimiter = RateLimiter(maxRequests: wsLimit, window: wsWindow);

    _rateLimitEnabled = _overrides.disableRateLimit != true;
  }

  Future<Response> _executeSecured(
    Request request,
    Future<Response> Function(Request securedRequest) handler,
  ) async {
    // 已移除认证功能 - 直接执行处理器
    final clientIp = request.context['shelf.io.connection_info'] != null
        ? (request.context['shelf.io.connection_info'] as HttpConnectionInfo)
              .remoteAddress
              .address
        : 'unknown';

    // 限流检查（如果启用）
    if (_rateLimitEnabled) {
      final rateKey = 'http:$clientIp';
      if (!_httpRateLimiter.allowRequest(rateKey)) {
        return Response(
          429,
          body: jsonEncode({
            'isSuccess': false,
            'errorCode': 'RATE_LIMIT_EXCEEDED',
            'errorMsg': '请求过于频繁，请稍后再试',
          }),
          headers: {
            'Content-Type': 'application/json',
            'X-RateLimit-Limit': _httpRateLimiter.maxRequests.toString(),
            'X-RateLimit-Remaining': '0',
          },
        );
      }
    }

    final response = await handler(request);

    // 添加限流响应头
    if (_rateLimitEnabled) {
      final rateKey = 'http:$clientIp';
      final headers = Map<String, String>.from(response.headers);
      headers['X-RateLimit-Limit'] = _httpRateLimiter.maxRequests.toString();
      headers['X-RateLimit-Remaining'] = _httpRateLimiter
          .getRemainingRequests(rateKey)
          .toString();
      return response.change(headers: headers);
    }

    return response;
  }

  // Public getters
  bool get isRunning => _isRunning;
  int get port => _port;
  int get websocketPort => _port + 1;
  List<String> get hostAddresses => List.unmodifiable(_hostAddresses);
  String get primaryAddress =>
      _hostAddresses.isNotEmpty ? _hostAddresses.first : '';
}

/// 安全覆盖配置（简化版）
class SecurityOverrides {
  final int? httpMaxRequests;
  final Duration? httpWindow;
  final int? wsMaxRequests;
  final Duration? wsWindow;
  final bool? disableRateLimit;
  final bool forceInsecure; // 改名以反映实际用途

  const SecurityOverrides({
    this.httpMaxRequests,
    this.httpWindow,
    this.wsMaxRequests,
    this.wsWindow,
    this.disableRateLimit,
    this.forceInsecure = false,
  });
}
