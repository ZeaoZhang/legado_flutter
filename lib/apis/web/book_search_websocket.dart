import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/web/utils/debug_session_manager.dart';
import 'package:legado_ios/apis/web/utils/search_book_web_serializer.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/full_source_search_runner.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书籍搜索 WebSocket 处理器
///
/// 对标原版 Legado 的 BookSearchWebSocket.kt
///
/// 功能：
/// - 接收搜索请求：{"key": "搜索关键词"}
/// - 多书源并发搜索
/// - 实时推送搜索结果（JSON 格式）
class BookSearchWebSocket {
  final WebSocket webSocket;
  final BookSourceRepository _repository;
  final FullSourceSearchRunner _searchRunner;
  final DebugSessionManager _sessionManager = DebugSessionManager();

  String? _sessionId;
  Timer? _heartbeatTimer;
  CancelToken? _cancelToken;
  bool _includeCompletion = false;

  BookSearchWebSocket(
    this.webSocket, {
    BookSourceRepository? repository,
    BookSourceService? bookSourceService,
    FullSourceSearchRunner? searchRunner,
  }) : _repository = repository ?? BookSourceRepository(),
       _searchRunner =
           searchRunner ??
           FullSourceSearchRunner(
             bookSourceService:
                 bookSourceService ?? BookSourceService(BookSourceRepository()),
           ) {
    _initialize();
  }

  void _initialize() {
    AppLogger.instance.debug('[BookSearchWebSocket] 客户端已连接');

    _startHeartbeat();

    webSocket.listen(
      _handleMessage,
      onDone: _handleClose,
      onError: _handleError,
      cancelOnError: false,
    );
  }

  void _startHeartbeat() {
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (webSocket.readyState == WebSocket.open) {
        try {
          webSocket.add('ping');
        } catch (e) {
          AppLogger.instance.error('[BookSearchWebSocket] 心跳失败: $e');
          timer.cancel();
        }
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _handleMessage(dynamic data) async {
    try {
      final message = jsonDecode(data as String) as Map<String, dynamic>;
      final key = message['key'] as String?;
      _includeCompletion = message['includeCompletion'] == true;

      if (key == null || key.isEmpty) {
        _sendError('搜索关键词不能为空');
        _close('关键词为空');
        return;
      }

      await _startSearch(key);
    } catch (e) {
      AppLogger.instance.error('[BookSearchWebSocket] 消息处理失败: $e');
      _sendError('消息格式错误: ${e.toString()}');
      _close('格式错误');
    }
  }

  /// 开始搜索
  Future<void> _startSearch(String keyword) async {
    _cancelToken = CancelToken();

    // 注册会话
    try {
      _sessionId = _sessionManager.registerSearchSession(webSocket);
    } catch (e) {
      _sendError(e.toString());
      _close('会话限制');
      return;
    }

    try {
      // 获取所有启用的书源
      final allSources = await _repository.getAllBookSources();
      final enabledSources = allSources.where((s) {
        return s.enabled && s.searchUrl != null && s.searchUrl!.isNotEmpty;
      }).toList();

      if (enabledSources.isEmpty) {
        _sendError('没有可用的搜索书源');
        _close('无可用书源');
        return;
      }

      AppLogger.instance.debug(
        '[BookSearchWebSocket] 开始搜索: $keyword，书源数: ${enabledSources.length}',
      );

      final snapshot = await _streamSearchResults(enabledSources, keyword);
      if (_includeCompletion) {
        _sendCompletion(snapshot);
      }

      _close('搜索完成');
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) {
        AppLogger.instance.debug('[BookSearchWebSocket] 搜索已取消');
        _close('搜索已取消');
      } else {
        AppLogger.instance.error('[BookSearchWebSocket] 搜索失败: $e');
        _sendError('搜索失败: ${e.toString()}');
        _close('搜索失败');
      }
    }
  }

  Future<FullSourceSearchSnapshot> _streamSearchResults(
    List<BookSource> enabledSources,
    String keyword,
  ) async {
    const maxConcurrent = 1;
    const timeout = Duration(seconds: 10);

    return _searchRunner.run(
      sessionId: _sessionId ?? 'websocket-search',
      keyword: keyword,
      sources: enabledSources,
      maxConcurrent: maxConcurrent,
      timeout: timeout,
      cancelToken: _cancelToken,
      onBatch: (books, _) => _sendResults(books),
      onUpdate: (snapshot) {
        AppLogger.instance.debug(
          '[BookSearchWebSocket] 进度: ${snapshot.completedSources}/${snapshot.totalSources}',
        );
      },
    );
  }

  /// 发送搜索结果
  void _sendResults(List<SearchBook> books) {
    try {
      if (webSocket.readyState == WebSocket.open) {
        final jsonData = jsonEncode(
          books.map(SearchBookWebSerializer.toJson).toList(),
        );
        webSocket.add(jsonData);
      }
    } catch (e) {
      AppLogger.instance.error('[BookSearchWebSocket] 发送结果失败: $e');
    }
  }

  /// 发送错误信息
  void _sendError(String message) {
    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.add(message);
      }
    } catch (e) {
      AppLogger.instance.error('[BookSearchWebSocket] 发送错误失败: $e');
    }
  }

  void _sendCompletion(FullSourceSearchSnapshot snapshot) {
    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.add(
          jsonEncode({
            'type': 'completed',
            'sessionId': snapshot.sessionId,
            'keyword': snapshot.keyword,
            'status': snapshot.status,
            'totalSources': snapshot.totalSources,
            'completedSources': snapshot.completedSources,
            'resultCount': snapshot.resultCount,
            'errorCount': snapshot.errorCount,
            'errors': snapshot.errors.map((error) => error.toJson()).toList(),
            'startedAt': snapshot.startedAt.toIso8601String(),
            'completedAt': snapshot.completedAt?.toIso8601String(),
          }),
        );
      }
    } catch (e) {
      AppLogger.instance.error('[BookSearchWebSocket] 发送完成消息失败: $e');
    }
  }

  void _handleClose() {
    AppLogger.instance.debug('[BookSearchWebSocket] 连接已关闭');
    _cleanup();
  }

  void _handleError(dynamic error) {
    AppLogger.instance.error('[BookSearchWebSocket] 连接错误: $error');
    _cleanup();
  }

  void _close(String reason) {
    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.close(WebSocketStatus.normalClosure, reason);
      }
    } catch (e) {
      AppLogger.instance.error('[BookSearchWebSocket] 关闭连接失败: $e');
    } finally {
      _cleanup();
    }
  }

  void _cleanup() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    if (_cancelToken != null && !_cancelToken!.isCancelled) {
      _cancelToken!.cancel('搜索会话已关闭');
    }
    _cancelToken = null;

    if (_sessionId != null) {
      _sessionManager.unregisterSearchSession(_sessionId!);
    }

    AppLogger.instance.debug('[BookSearchWebSocket] 资源已清理');
  }
}
