import 'package:json_annotation/json_annotation.dart';

part 'websocket_message.g.dart';

/// WebSocket message structure for communication
@JsonSerializable()
class WebSocketMessage {
  /// Message type identifier
  final String type;

  /// Message data payload
  final Map<String, dynamic>? data;

  /// Timestamp when message was created
  final int timestamp;

  /// Message ID for tracking
  final String? messageId;

  /// Correlation ID for request-response tracking
  final String? correlationId;

  /// Client ID that sent the message
  final String? clientId;

  const WebSocketMessage({
    required this.type,
    this.data,
    required this.timestamp,
    this.messageId,
    this.correlationId,
    this.clientId,
  });

  factory WebSocketMessage.fromJson(Map<String, dynamic> json) =>
      _$WebSocketMessageFromJson(json);

  Map<String, dynamic> toJson() => _$WebSocketMessageToJson(this);

  /// Create a new message with current timestamp
  factory WebSocketMessage.create({
    required String type,
    Map<String, dynamic>? data,
    String? messageId,
    String? correlationId,
    String? clientId,
  }) {
    return WebSocketMessage(
      type: type,
      data: data,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      messageId: messageId,
      correlationId: correlationId,
      clientId: clientId,
    );
  }

  /// Create a response message
  WebSocketMessage createResponse({
    required String responseType,
    Map<String, dynamic>? responseData,
  }) {
    return WebSocketMessage.create(
      type: responseType,
      data: responseData,
      correlationId: messageId,
      clientId: clientId,
    );
  }

  /// Create an error response
  WebSocketMessage createError({
    required String errorMessage,
    Map<String, dynamic>? errorDetails,
  }) {
    return createResponse(
      responseType: 'error',
      responseData: {
        'message': errorMessage,
        'originalType': type,
        if (errorDetails != null) ...errorDetails,
      },
    );
  }

  @override
  String toString() {
    return 'WebSocketMessage(type: $type, timestamp: $timestamp, messageId: $messageId)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is WebSocketMessage &&
        other.type == type &&
        other.messageId == messageId &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode {
    return type.hashCode ^ messageId.hashCode ^ timestamp.hashCode;
  }
}

/// Message types enumeration
class MessageType {
  // System messages
  static const String welcome = 'welcome';
  static const String ping = 'ping';
  static const String pong = 'pong';
  static const String error = 'error';
  static const String disconnect = 'disconnect';

  // Authentication
  static const String authenticate = 'authenticate';
  static const String authenticated = 'authenticated';
  static const String authError = 'auth_error';

  // Sync events
  static const String syncProgress = 'sync:progress';
  static const String syncBookmark = 'sync:bookmark';
  static const String syncConfig = 'sync:config';
  static const String syncSource = 'sync:source';
  static const String syncComplete = 'sync:complete';

  // Notification events
  static const String notifyChapter = 'notify:chapter';
  static const String notifyUpdate = 'notify:update';
  static const String notifyMessage = 'notify:message';

  // Remote control events
  static const String controlRead = 'control:read';
  static const String controlNavigate = 'control:navigate';
  static const String controlSearch = 'control:search';
  static const String controlTts = 'control:tts';
  static const String controlConfig = 'control:config';

  // Search and debug
  static const String search = 'search';
  static const String searchStarted = 'search_started';
  static const String searchProgress = 'search_progress';
  static const String searchComplete = 'search_complete';
  static const String searchError = 'search_error';

  static const String debug = 'debug';
  static const String debugStarted = 'debug_started';
  static const String debugLog = 'debug_log';
  static const String debugComplete = 'debug_complete';
  static const String debugError = 'debug_error';

  // Subscription
  static const String subscribe = 'subscribe';
  static const String subscribed = 'subscription_success';
  static const String unsubscribe = 'unsubscribe';
  static const String unsubscribed = 'unsubscription_success';
}
