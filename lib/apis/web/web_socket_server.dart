import 'dart:io';
import 'package:legado_ios/apis/web/access_session.dart';
import 'package:legado_ios/apis/web/book_source_debug_websocket.dart';
import 'package:legado_ios/apis/web/rss_source_debug_websocket.dart';
import 'package:legado_ios/apis/web/book_search_websocket.dart';
import 'package:legado_ios/utils/logger.dart';

/// WebSocket server for real-time communication with web clients
///
/// 支持路径路由，对标原版 Legado 的 WebSocketServer.kt
class WebSocketServer {
  HttpServer? _server;
  bool _isRunning = false;
  int _port = 1123;
  WebAccessSession? _session;
  final _clients = <WebSocket>{};

  /// Start the WebSocket server
  Future<void> start(int port, {WebAccessSession? session}) async {
    try {
      _port = port;
      _session = session;
      _server = await HttpServer.bind(
        session == null
            ? InternetAddress.loopbackIPv4
            : InternetAddress.anyIPv4,
        port,
      );

      // 不使用 transform(WebSocketTransformer())，需要手动处理以支持路径路由
      _server!.listen(_handleHttpRequest);

      _isRunning = true;
      AppLogger.instance.debug('[WebSocketServer] Started on port $port');
    } catch (e) {
      AppLogger.instance.error('[WebSocketServer] Failed to start: $e');
      rethrow;
    }
  }

  /// 处理 HTTP 请求并根据路径分发到不同的 WebSocket 处理器
  Future<void> _handleHttpRequest(HttpRequest request) async {
    try {
      final origin = request.headers.value('origin');
      final session = _session;
      if ((origin != null &&
              origin != 'http://${request.requestedUri.host}:${_port - 1}') ||
          (session != null &&
              !session.acceptsCookie(
                request.headers.value(HttpHeaders.cookieHeader),
              ))) {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }
      final path = request.uri.path;
      AppLogger.instance.debug('[WebSocketServer] Incoming request: $path');

      // 检查是否为 WebSocket 升级请求
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..write('Not a WebSocket request');
        await request.response.close();
        return;
      }

      // 根据路径分发到不同的处理器
      final webSocket = await WebSocketTransformer.upgrade(request);
      _clients.add(webSocket);
      webSocket.done.then<void>(
        (_) {
          _clients.remove(webSocket);
        },
        onError: (Object _) {
          _clients.remove(webSocket);
        },
      );

      switch (path) {
        case '/bookSourceDebug':
          // 书源调试 WebSocket（对标原版）
          BookSourceDebugWebSocket(webSocket);
          break;

        case '/rssSourceDebug':
          // RSS 源调试 WebSocket
          RssSourceDebugWebSocket(webSocket);
          break;

        case '/searchBook':
          // 书籍搜索 WebSocket
          BookSearchWebSocket(webSocket);
          break;

        default:
          // 未知路径，返回错误
          _sendErrorAndClose(webSocket, '未知的 WebSocket 路径: $path');
      }
    } catch (e) {
      AppLogger.instance.error(
        '[WebSocketServer] Failed to handle request: $e',
      );
      try {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..write('WebSocket connection failed');
        await request.response.close();
      } catch (_) {}
    }
  }

  /// 发送错误信息并关闭连接
  void _sendErrorAndClose(WebSocket webSocket, String message) {
    try {
      webSocket.add(message);
      webSocket.close(WebSocketStatus.goingAway, message);
    } catch (e) {
      AppLogger.instance.error('[WebSocketServer] Error closing socket: $e');
    }
  }

  /// Stop the WebSocket server
  Future<void> stop() async {
    if (!_isRunning) return;

    try {
      // Close server
      await _server?.close(force: true);
      for (final client in _clients.toList()) {
        client.close(WebSocketStatus.goingAway);
      }
      _clients.clear();
      _session = null;
      _server = null;
      _isRunning = false;

      AppLogger.instance.debug('[WebSocketServer] Stopped');
    } catch (e) {
      AppLogger.instance.error('[WebSocketServer] Error stopping: $e');
    }
  }

  // Getters
  bool get isRunning => _isRunning;
  int get port => _port;
}
