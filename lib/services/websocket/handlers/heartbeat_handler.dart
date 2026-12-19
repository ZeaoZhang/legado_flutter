import 'dart:io';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/services/websocket/handlers/base_handler.dart';

/// Handler for WebSocket heartbeat (ping/pong) messages
class HeartbeatHandler extends BaseWebSocketHandler {
  @override
  String get handlerName => 'HeartbeatHandler';

  @override
  List<String> get supportedTypes => [MessageType.ping];

  @override
  Future<WebSocketMessage?> handle(
    WebSocketMessage message,
    WebSocket client,
    String clientId,
  ) async {
    log('Received ping from client: $clientId');

    // Respond with pong
    return WebSocketMessage.create(
      type: MessageType.pong,
      data: {
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'clientId': clientId,
      },
      correlationId: message.messageId,
    );
  }
}
