import 'dart:io';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/models/websocket/websocket_event.dart';
import 'package:legado_ios/services/websocket/handlers/base_handler.dart';

/// Handler for notification-related WebSocket messages
class NotificationHandler extends BaseWebSocketHandler {
  @override
  String get handlerName => 'NotificationHandler';

  @override
  List<String> get supportedTypes => [
    MessageType.notifyChapter,
    MessageType.notifyUpdate,
    MessageType.notifyMessage,
  ];

  // Callback for broadcasting notifications to all clients
  final Future<void> Function(WebSocketMessage)? onBroadcast;

  NotificationHandler({this.onBroadcast});

  @override
  Future<WebSocketMessage?> handle(
    WebSocketMessage message,
    WebSocket client,
    String clientId,
  ) async {
    log('Handling notification message: ${message.type}');

    switch (message.type) {
      case MessageType.notifyChapter:
        return await _handleNewChapter(message, clientId);
      case MessageType.notifyUpdate:
        return await _handleAppUpdate(message, clientId);
      case MessageType.notifyMessage:
        return await _handleSystemMessage(message, clientId);
      default:
        return createErrorResponse(
          message,
          error: 'Unknown notification type: ${message.type}',
        );
    }
  }

  /// Handle new chapter notification
  Future<WebSocketMessage?> _handleNewChapter(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'New chapter data is required',
      );
    }

    final requiredFields = [
      'bookUrl',
      'bookName',
      'chapterName',
      'chapterIndex',
    ];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = NewChapterEvent.fromJson(data);

      log(
        'New chapter notification for ${event.bookName}: ${event.chapterName}',
      );

      // Broadcast to all connected clients
      final broadcastMessage = WebSocketMessage.create(
        type: MessageType.notifyChapter,
        data: event.toJson(),
      );

      await onBroadcast?.call(broadcastMessage);

      return createSuccessResponse(
        message,
        message: 'New chapter notification broadcasted',
        data: {'bookUrl': event.bookUrl, 'chapterIndex': event.chapterIndex},
      );
    } catch (e, stackTrace) {
      logError('Error handling new chapter notification', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to process notification: $e',
      );
    }
  }

  /// Handle app update notification
  Future<WebSocketMessage?> _handleAppUpdate(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(message, error: 'App update data is required');
    }

    final requiredFields = ['version', 'updateUrl', 'changeLog'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = AppUpdateEvent.fromJson(data);

      log('App update notification: version ${event.version}');

      // Broadcast to all connected clients
      final broadcastMessage = WebSocketMessage.create(
        type: MessageType.notifyUpdate,
        data: event.toJson(),
      );

      await onBroadcast?.call(broadcastMessage);

      return createSuccessResponse(
        message,
        message: 'App update notification broadcasted',
        data: {'version': event.version},
      );
    } catch (e, stackTrace) {
      logError('Error handling app update notification', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to process notification: $e',
      );
    }
  }

  /// Handle system message notification
  Future<WebSocketMessage?> _handleSystemMessage(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'System message data is required',
      );
    }

    final requiredFields = ['title', 'message', 'level'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = SystemMessageEvent.fromJson(data);

      log('System message notification: ${event.title} (${event.level})');

      // Broadcast to all connected clients
      final broadcastMessage = WebSocketMessage.create(
        type: MessageType.notifyMessage,
        data: event.toJson(),
      );

      await onBroadcast?.call(broadcastMessage);

      return createSuccessResponse(
        message,
        message: 'System message broadcasted',
        data: {'title': event.title, 'level': event.level},
      );
    } catch (e, stackTrace) {
      logError('Error handling system message notification', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to process notification: $e',
      );
    }
  }
}
