import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/web/utils/debug_session_manager.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 源调试 WebSocket 处理器
///
/// 对标原版 Legado 的 RssSourceDebugWebSocket.kt
class RssSourceDebugWebSocket {
  final WebSocket webSocket;
  final RssSourceRepository _repository;
  final RssRefreshService _refreshService;
  final DebugSessionManager _sessionManager = DebugSessionManager();

  String? _currentSourceUrl;
  DateTime? _startTime;
  Timer? _heartbeatTimer;
  CancelToken? _cancelToken;

  static const _notPrintStates = [10, 20, 30, 40];

  RssSourceDebugWebSocket(
    this.webSocket, {
    RssSourceRepository? repository,
    RssRefreshService? refreshService,
  }) : _repository = repository ?? RssSourceRepository.instance,
       _refreshService = refreshService ?? RssRefreshService() {
    _initialize();
  }

  void _initialize() {
    AppLogger.instance.debug('[RssSourceDebugWebSocket] 客户端已连接');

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
          AppLogger.instance.error('[RssSourceDebugWebSocket] 心跳失败: $e');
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
      final tag = message['tag'] as String?;
      // RSS 调试中 key 参数可选，暂不使用
      // final key = message['key'] as String?;

      if (tag == null || tag.isEmpty) {
        _sendLog(-1, 'RSS 源 URL 不能为空');
        _close();
        return;
      }

      // RSS 调试中 key 参数可以为空（使用默认URL）
      final rssSource = await _repository.getSourceByUrl(tag);
      if (rssSource == null) {
        _sendLog(-1, 'RSS 源不存在: $tag');
        _close();
        return;
      }

      // 注册会话
      try {
        _sessionManager.registerRssSourceSession(tag, webSocket);
        _currentSourceUrl = tag;
      } catch (e) {
        _sendLog(-1, e.toString());
        _close();
        return;
      }

      await _startDebug(rssSource);
    } catch (e) {
      AppLogger.instance.error('[RssSourceDebugWebSocket] 消息处理失败: $e');
      _sendLog(-1, '消息格式错误: ${e.toString()}');
      _close();
    }
  }

  /// 开始 RSS 调试
  Future<void> _startDebug(RssSource rssSource) async {
    _startTime = DateTime.now();
    _cancelToken = CancelToken();

    try {
      _sendLog(1, '︾开始解析');

      final sourceUrl = rssSource.sourceUrl;
      _sendLog(1, 'RSS 源: ${rssSource.sourceName}');
      _sendLog(1, 'URL: $sourceUrl');

      // 调用 RSS 服务获取文章列表（调试模式）
      final result = await _refreshService.refreshSourceForDebug(
        sourceUrl,
        onLog: (message) => _sendLog(1, message),
        force: true,
      );

      _sendLog(1, '');
      _sendLog(1, '解析完成，共获取 ${result.fetched} 篇文章');
      _sendLog(1, '新增: ${result.inserted}, 更新: ${result.updated}');
      _sendLog(1000, '︽解析完成');
    } catch (e) {
      AppLogger.instance.error('[RssSourceDebugWebSocket] 调试失败: $e');
      _sendLog(-1, '调试失败: ${e.toString()}');
    }
  }

  void _sendLog(int state, String message, {bool showTime = true}) {
    if (_notPrintStates.contains(state)) {
      return;
    }

    String formattedMessage = message;

    if (showTime && _startTime != null) {
      final elapsed = DateTime.now().difference(_startTime!);
      final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
      final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
      final millis = (elapsed.inMilliseconds % 1000).toString().padLeft(3, '0');
      formattedMessage = '[$minutes:$seconds.$millis] $message';
    }

    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.add(formattedMessage);

        if (state == -1 || state == 1000) {
          Future.delayed(const Duration(milliseconds: 100), _close);
        }
      }
    } catch (e) {
      AppLogger.instance.error('[RssSourceDebugWebSocket] 发送日志失败: $e');
    }
  }

  void _handleClose() {
    AppLogger.instance.debug('[RssSourceDebugWebSocket] 连接已关闭');
    _cleanup();
  }

  void _handleError(dynamic error) {
    AppLogger.instance.error('[RssSourceDebugWebSocket] 连接错误: $error');
    _cleanup();
  }

  void _close() {
    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.close(WebSocketStatus.normalClosure, '调试结束');
      }
    } catch (e) {
      AppLogger.instance.error('[RssSourceDebugWebSocket] 关闭连接失败: $e');
    } finally {
      _cleanup();
    }
  }

  void _cleanup() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    if (_cancelToken != null && !_cancelToken!.isCancelled) {
      _cancelToken!.cancel('调试会话已关闭');
    }
    _cancelToken = null;

    if (_currentSourceUrl != null) {
      _sessionManager.unregisterRssSourceSession(_currentSourceUrl!);
    }

    AppLogger.instance.debug('[RssSourceDebugWebSocket] 资源已清理');
  }
}
