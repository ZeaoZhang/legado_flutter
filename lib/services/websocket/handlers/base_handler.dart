import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'package:legado_ios/models/websocket/websocket_message.dart';

/// Base handler for WebSocket messages
abstract class BaseWebSocketHandler {
  /// Handler name for logging
  String get handlerName;

  /// Message types this handler can process
  List<String> get supportedTypes;

  /// Check if this handler can process the given message type
  bool canHandle(String messageType) {
    return supportedTypes.contains(messageType);
  }

  /// Handle the incoming message
  Future<WebSocketMessage?> handle(
    WebSocketMessage message,
    WebSocket client,
    String clientId,
  );

  /// Log handler activity
  void log(String message) {
    AppLogger.instance.debug('[$handlerName] $message');
  }

  /// Log error
  void logError(String message, [dynamic error, StackTrace? stackTrace]) {
    AppLogger.instance.debug('[$handlerName] ERROR: $message');
    if (error != null) {
      AppLogger.instance.debug('[$handlerName] Error details: $error');
    }
    if (stackTrace != null) {
      AppLogger.instance.debug('[$handlerName] Stack trace: $stackTrace');
    }
  }

  /// Create success response
  WebSocketMessage createSuccessResponse(
    WebSocketMessage originalMessage, {
    Map<String, dynamic>? data,
    String? message,
  }) {
    return originalMessage.createResponse(
      responseType: '${originalMessage.type}:success',
      responseData: {'message': ?message, if (data != null) ...data},
    );
  }

  /// Create error response
  WebSocketMessage createErrorResponse(
    WebSocketMessage originalMessage, {
    required String error,
    Map<String, dynamic>? details,
  }) {
    return originalMessage.createError(
      errorMessage: error,
      errorDetails: details,
    );
  }

  /// Validate required fields in message data
  bool validateRequiredFields(
    Map<String, dynamic>? data,
    List<String> requiredFields,
  ) {
    if (data == null) return false;

    for (final field in requiredFields) {
      if (!data.containsKey(field) || data[field] == null) {
        return false;
      }
    }
    return true;
  }

  /// Get field from message data with default value
  T? getField<T>(Map<String, dynamic>? data, String key, [T? defaultValue]) {
    if (data == null) return defaultValue;
    final value = data[key];
    if (value == null) return defaultValue;
    if (value is T) return value;
    return defaultValue;
  }
}

/// Handler registry for managing all message handlers
class WebSocketHandlerRegistry {
  final List<BaseWebSocketHandler> _handlers = [];

  /// Register a handler
  void register(BaseWebSocketHandler handler) {
    if (!_handlers.contains(handler)) {
      _handlers.add(handler);
      AppLogger.instance.debug(
        '[HandlerRegistry] Registered handler: ${handler.handlerName}',
      );
    }
  }

  /// Unregister a handler
  void unregister(BaseWebSocketHandler handler) {
    _handlers.remove(handler);
    AppLogger.instance.debug(
      '[HandlerRegistry] Unregistered handler: ${handler.handlerName}',
    );
  }

  /// Find handler for message type
  BaseWebSocketHandler? findHandler(String messageType) {
    for (final handler in _handlers) {
      if (handler.canHandle(messageType)) {
        return handler;
      }
    }
    return null;
  }

  /// Handle message by finding appropriate handler
  Future<WebSocketMessage?> handleMessage(
    WebSocketMessage message,
    WebSocket client,
    String clientId,
  ) async {
    final handler = findHandler(message.type);
    if (handler == null) {
      AppLogger.instance.debug(
        '[HandlerRegistry] No handler found for type: ${message.type}',
      );
      return message.createError(
        errorMessage: 'No handler available for message type: ${message.type}',
      );
    }

    try {
      return await handler.handle(message, client, clientId);
    } catch (e, stackTrace) {
      AppLogger.instance.debug('[HandlerRegistry] Error handling message: $e');
      AppLogger.instance.debug('[HandlerRegistry] Stack trace: $stackTrace');
      return message.createError(errorMessage: 'Error processing message: $e');
    }
  }

  /// Get all registered handlers
  List<BaseWebSocketHandler> get handlers => List.unmodifiable(_handlers);

  /// Clear all handlers
  void clear() {
    _handlers.clear();
    AppLogger.instance.debug('[HandlerRegistry] All handlers cleared');
  }
}
