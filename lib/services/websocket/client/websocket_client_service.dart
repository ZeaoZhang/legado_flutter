import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/utils/logger.dart';

/// WebSocket client service for connecting to remote WebSocket servers
class WebSocketClientService {
  WebSocketChannel? _channel;
  StreamSubscription? _subscription;

  String? _serverUrl;
  bool _isConnected = false;
  bool _isReconnecting = false;
  int _reconnectAttempts = 0;
  final int _maxReconnectAttempts = 5;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;

  // Configuration
  Duration reconnectDelay = const Duration(seconds: 2);
  Duration heartbeatInterval = const Duration(seconds: 30);
  bool autoReconnect = true;
  String? authToken;

  // Event callbacks
  Function(WebSocketMessage message)? onMessageReceived;
  Function()? onConnected;
  Function()? onDisconnected;
  Function(String error)? onError;

  WebSocketClientService({
    this.reconnectDelay = const Duration(seconds: 2),
    this.heartbeatInterval = const Duration(seconds: 30),
    this.autoReconnect = true,
    this.authToken,
  });

  /// Connect to WebSocket server
  Future<void> connect(String serverUrl) async {
    if (_isConnected) {
      AppLogger.instance.debug('[WebSocketClient] Already connected');
      return;
    }

    try {
      _serverUrl = serverUrl;
      AppLogger.instance.debug('[WebSocketClient] Connecting to $serverUrl');

      // Create WebSocket connection
      final uri = Uri.parse(serverUrl);
      _channel = WebSocketChannel.connect(uri);

      // Listen to messages
      _subscription = _channel!.stream.listen(
        _handleMessage,
        onError: _handleError,
        onDone: _handleDisconnect,
      );

      _isConnected = true;
      _reconnectAttempts = 0;

      AppLogger.instance.debug('[WebSocketClient] Connected to $serverUrl');
      onConnected?.call();

      // Start heartbeat
      _startHeartbeat();

      // Authenticate if token provided
      if (authToken != null) {
        await _authenticate();
      }
    } catch (e) {
      AppLogger.instance.error('[WebSocketClient] Connection failed: $e');
      onError?.call('Connection failed: $e');

      if (autoReconnect) {
        _scheduleReconnect();
      }
    }
  }

  /// Disconnect from WebSocket server
  Future<void> disconnect() async {
    if (!_isConnected) return;

    AppLogger.instance.debug('[WebSocketClient] Disconnecting');

    autoReconnect = false; // Prevent auto reconnect
    _stopHeartbeat();
    _stopReconnect();

    await _subscription?.cancel();
    await _channel?.sink.close(status.goingAway);

    _channel = null;
    _subscription = null;
    _isConnected = false;

    AppLogger.instance.debug('[WebSocketClient] Disconnected');
    onDisconnected?.call();
  }

  /// Send message to server
  Future<void> sendMessage(WebSocketMessage message) async {
    if (!_isConnected || _channel == null) {
      AppLogger.instance.debug(
        '[WebSocketClient] Cannot send message: Not connected',
      );
      onError?.call('Cannot send message: Not connected');
      return;
    }

    try {
      final jsonString = jsonEncode(message.toJson());
      _channel!.sink.add(jsonString);
      AppLogger.instance.debug(
        '[WebSocketClient] Sent message: ${message.type}',
      );
    } catch (e) {
      AppLogger.instance.error('[WebSocketClient] Error sending message: $e');
      onError?.call('Error sending message: $e');
    }
  }

  /// Send message with specific type and data
  Future<void> send(String type, Map<String, dynamic>? data) async {
    final message = WebSocketMessage.create(type: type, data: data);
    await sendMessage(message);
  }

  /// Handle incoming messages
  void _handleMessage(dynamic data) {
    try {
      final messageJson = jsonDecode(data as String) as Map<String, dynamic>;
      final message = WebSocketMessage.fromJson(messageJson);

      AppLogger.instance.debug(
        '[WebSocketClient] Received message: ${message.type}',
      );

      // Handle pong response for heartbeat
      if (message.type == MessageType.pong) {
        AppLogger.instance.debug('[WebSocketClient] Heartbeat pong received');
        return;
      }

      onMessageReceived?.call(message);
    } catch (e) {
      AppLogger.instance.error('[WebSocketClient] Error parsing message: $e');
      onError?.call('Error parsing message: $e');
    }
  }

  /// Handle connection errors
  void _handleError(dynamic error) {
    AppLogger.instance.error('[WebSocketClient] Error: $error');
    onError?.call(error.toString());

    _isConnected = false;

    if (autoReconnect && !_isReconnecting) {
      _scheduleReconnect();
    }
  }

  /// Handle disconnection
  void _handleDisconnect() {
    if (!_isConnected) return;

    AppLogger.instance.debug('[WebSocketClient] Disconnected from server');
    _isConnected = false;
    _stopHeartbeat();

    onDisconnected?.call();

    if (autoReconnect && !_isReconnecting) {
      _scheduleReconnect();
    }
  }

  /// Authenticate with server
  Future<void> _authenticate() async {
    if (authToken == null) return;

    await send(MessageType.authenticate, {
      'token': authToken,
      'deviceName': 'iOS Client',
      'deviceType': 'iOS',
      'appVersion': '1.0.0',
    });
  }

  /// Schedule reconnection attempt
  void _scheduleReconnect() {
    if (_isReconnecting || _reconnectAttempts >= _maxReconnectAttempts) {
      if (_reconnectAttempts >= _maxReconnectAttempts) {
        AppLogger.instance.debug(
          '[WebSocketClient] Max reconnect attempts reached',
        );
        onError?.call('Max reconnect attempts reached');
      }
      return;
    }

    _isReconnecting = true;
    _reconnectAttempts++;

    // Calculate exponential backoff delay
    final delay = Duration(
      seconds: reconnectDelay.inSeconds * _reconnectAttempts,
    );

    AppLogger.instance.debug(
      '[WebSocketClient] Reconnecting in ${delay.inSeconds}s (attempt $_reconnectAttempts/$_maxReconnectAttempts)',
    );

    _reconnectTimer = Timer(delay, () async {
      _isReconnecting = false;
      if (_serverUrl != null) {
        await connect(_serverUrl!);
      }
    });
  }

  /// Stop reconnection timer
  void _stopReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _isReconnecting = false;
    _reconnectAttempts = 0;
  }

  /// Start heartbeat timer
  void _startHeartbeat() {
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (timer) {
      if (_isConnected) {
        send(MessageType.ping, {
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });
      }
    });
  }

  /// Stop heartbeat timer
  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  // Getters
  bool get isConnected => _isConnected;
  bool get isReconnecting => _isReconnecting;
  int get reconnectAttempts => _reconnectAttempts;
  String? get serverUrl => _serverUrl;

  /// Dispose resources
  Future<void> dispose() async {
    await disconnect();
    onMessageReceived = null;
    onConnected = null;
    onDisconnected = null;
    onError = null;
  }
}
