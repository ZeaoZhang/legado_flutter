import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:uuid/uuid.dart';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/models/websocket/websocket_client_info.dart';
import 'package:legado_ios/services/websocket/handlers/base_handler.dart';
import 'package:legado_ios/services/websocket/handlers/heartbeat_handler.dart';
import 'package:legado_ios/services/websocket/handlers/sync_handler.dart';
import 'package:legado_ios/services/websocket/handlers/notification_handler.dart';
import 'package:legado_ios/services/websocket/handlers/remote_control_handler.dart';
import 'package:legado_ios/utils/logger.dart';

/// Enhanced WebSocket server with proper client management and message routing
class WebSocketServer {
  HttpServer? _server;
  final Map<String, WebSocket> _clients = {};
  final Map<String, WebSocketClientInfo> _clientInfos = {};
  final WebSocketHandlerRegistry _handlerRegistry = WebSocketHandlerRegistry();

  bool _isRunning = false;
  int _port = 1123;
  final Uuid _uuid = const Uuid();

  // Configuration
  int heartbeatInterval = 30; // seconds
  int maxIdleTime = 300; // 5 minutes
  bool requireAuth = false;
  String? authToken;
  int maxClients = 100;
  bool enableCompression = true;

  // Rate limiting
  final Map<String, List<int>> _messageRateLimits = {};
  int maxMessagesPerSecond = 10;

  // Message queue for offline messages
  final Map<String, List<WebSocketMessage>> _messageQueues = {};

  // Event callbacks
  Function(String clientId, WebSocketClientInfo info)? onClientConnected;
  Function(String clientId)? onClientDisconnected;
  Function(String clientId, WebSocketMessage message)? onMessageReceived;
  Function(String error)? onError;
  final Future<bool> Function(HttpRequest request)? authenticateRequest;

  WebSocketServer({
    this.heartbeatInterval = 30,
    this.maxIdleTime = 300,
    this.requireAuth = false,
    this.authToken,
    this.maxClients = 100,
    this.maxMessagesPerSecond = 10,
    this.authenticateRequest,
  });

  /// Initialize the server and register handlers
  Future<void> initialize() async {
    // Register all message handlers
    _handlerRegistry.register(HeartbeatHandler());
    _handlerRegistry.register(SyncHandler());
    _handlerRegistry.register(
      NotificationHandler(
        onBroadcast: (message) async => await broadcast(message.toJson()),
      ),
    );
    _handlerRegistry.register(RemoteControlHandler());

    AppLogger.instance.debug(
      '[WebSocketServer] Initialized with ${_handlerRegistry.handlers.length} handlers',
    );
  }

  /// Start the WebSocket server
  Future<void> start(int port) async {
    if (_isRunning) {
      AppLogger.instance.debug('[WebSocketServer] Server already running');
      return;
    }

    try {
      _port = port;
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);

      _server!.listen(
        _handleHttpRequest,
        onError: (error) {
          AppLogger.instance.error('[WebSocketServer] Server error: $error');
          onError?.call(error.toString());
        },
      );

      _isRunning = true;

      // Start heartbeat timer
      _startHeartbeatTimer();

      // Start idle client cleanup timer
      _startIdleClientCleanup();

      AppLogger.instance.debug('[WebSocketServer] Started on port $port');
    } catch (e) {
      AppLogger.instance.error('[WebSocketServer] Failed to start: $e');
      onError?.call('Failed to start server: $e');
      rethrow;
    }
  }

  /// Stop the WebSocket server
  Future<void> stop() async {
    if (!_isRunning) return;

    try {
      // Close all client connections
      for (final clientId in _clients.keys.toList()) {
        await _disconnectClient(clientId, reason: 'Server shutting down');
      }

      // Close server
      await _server?.close();
      _server = null;
      _isRunning = false;

      AppLogger.instance.debug('[WebSocketServer] Stopped');
    } catch (e) {
      AppLogger.instance.error('[WebSocketServer] Error stopping: $e');
      onError?.call('Error stopping server: $e');
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    try {
      if (authenticateRequest != null) {
        final allowed = await authenticateRequest!(request);
        if (!allowed) {
          return;
        }
      }

      final webSocket = await WebSocketTransformer.upgrade(request);
      await _handleWebSocketConnection(webSocket, request);
    } catch (e) {
      AppLogger.instance.error('[WebSocketServer] Handshake failed: $e');
      onError?.call('Handshake failed: $e');
      try {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..write('WebSocket handshake failed');
        await request.response.close();
      } catch (_) {}
    }
  }

  /// Handle new WebSocket connections
  Future<void> _handleWebSocketConnection(
    WebSocket webSocket,
    HttpRequest request,
  ) async {
    if (_clients.length >= maxClients) {
      AppLogger.instance.debug(
        '[WebSocketServer] Max clients reached, rejecting connection',
      );
      await webSocket.close(4000, 'Server at maximum capacity');
      return;
    }

    final clientId = _uuid.v4();
    _clients[clientId] = webSocket;

    // Create client info
    final headerMap = <String, String>{};
    request.headers.forEach((name, values) {
      headerMap[name] = values.join(', ');
    });

    final clientInfo = WebSocketClientInfo.fromWebSocket(
      clientId: clientId,
      webSocket: webSocket,
      headers: headerMap,
      ipAddress: request.connectionInfo?.remoteAddress.address,
    );
    _clientInfos[clientId] = clientInfo;

    AppLogger.instance.debug(
      '[WebSocketServer] New client connected: $clientId (${clientInfo.ipAddress ?? 'unknown IP'})',
    );

    // Send welcome message
    await _sendToClient(
      clientId,
      WebSocketMessage.create(
        type: MessageType.welcome,
        data: {
          'message': 'Connected to Legado WebSocket server',
          'clientId': clientId,
          'serverVersion': '1.0.0',
          'requiresAuth': requireAuth,
        },
      ),
    );

    onClientConnected?.call(clientId, clientInfo);

    // Listen for messages
    webSocket.listen(
      (data) => _handleClientMessage(clientId, data),
      onDone: () => _handleClientDisconnect(clientId),
      onError: (error) => _handleClientError(clientId, error),
    );
  }

  /// Handle messages from clients
  Future<void> _handleClientMessage(String clientId, dynamic data) async {
    final clientInfo = _clientInfos[clientId];
    if (clientInfo == null) return;

    // Update last activity
    clientInfo.updateActivity();

    // Rate limiting check
    if (!_checkRateLimit(clientId)) {
      await _sendToClient(
        clientId,
        WebSocketMessage.create(
          type: MessageType.error,
          data: {'message': 'Rate limit exceeded. Please slow down.'},
        ),
      );
      return;
    }

    try {
      final messageJson = jsonDecode(data as String) as Map<String, dynamic>;
      final message = WebSocketMessage.fromJson(messageJson);

      AppLogger.instance.debug(
        '[WebSocketServer] Received from $clientId: ${message.type}',
      );
      onMessageReceived?.call(clientId, message);

      // Check authentication if required
      if (requireAuth && !clientInfo.isAuthenticated) {
        if (message.type == MessageType.authenticate) {
          await _handleAuthentication(clientId, message);
          return;
        } else {
          await _sendToClient(
            clientId,
            message.createError(errorMessage: 'Authentication required'),
          );
          return;
        }
      }

      // Route message to appropriate handler
      final client = _clients[clientId];
      if (client != null) {
        final response = await _handlerRegistry.handleMessage(
          message,
          client,
          clientId,
        );

        if (response != null) {
          await _sendToClient(clientId, response);
        }
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[WebSocketServer] Error handling message from $clientId: $e',
      );
      AppLogger.instance.debug('[WebSocketServer] Stack trace: $stackTrace');

      await _sendToClient(
        clientId,
        WebSocketMessage.create(
          type: MessageType.error,
          data: {
            'message': 'Invalid message format or processing error',
            'error': e.toString(),
          },
        ),
      );
    }
  }

  /// Handle client authentication
  Future<void> _handleAuthentication(
    String clientId,
    WebSocketMessage message,
  ) async {
    final token = message.data?['token'] as String?;
    final deviceName = message.data?['deviceName'] as String?;
    final deviceType = message.data?['deviceType'] as String?;
    final appVersion = message.data?['appVersion'] as String?;

    if (token == null || (requireAuth && token != authToken)) {
      await _sendToClient(
        clientId,
        WebSocketMessage.create(
          type: MessageType.authError,
          data: {'message': 'Invalid authentication token'},
        ),
      );
      await _disconnectClient(clientId, reason: 'Authentication failed');
      return;
    }

    // Update client info
    final clientInfo = _clientInfos[clientId];
    if (clientInfo != null) {
      _clientInfos[clientId] = clientInfo.copyWith(
        isAuthenticated: true,
        authToken: token,
        deviceName: deviceName,
        deviceType: deviceType,
        appVersion: appVersion,
      );
    }

    await _sendToClient(
      clientId,
      WebSocketMessage.create(
        type: MessageType.authenticated,
        data: {'message': 'Authentication successful', 'clientId': clientId},
      ),
    );

    AppLogger.instance.debug(
      '[WebSocketServer] Client authenticated: $clientId',
    );
  }

  /// Handle client disconnection
  void _handleClientDisconnect(String clientId) {
    AppLogger.instance.debug(
      '[WebSocketServer] Client disconnected: $clientId',
    );
    _cleanupClient(clientId);
    onClientDisconnected?.call(clientId);
  }

  /// Handle client connection errors
  void _handleClientError(String clientId, dynamic error) {
    AppLogger.instance.error(
      '[WebSocketServer] Client error ($clientId): $error',
    );
    _cleanupClient(clientId);
    onClientDisconnected?.call(clientId);
  }

  /// Disconnect a client
  Future<void> _disconnectClient(String clientId, {String? reason}) async {
    final client = _clients[clientId];
    if (client != null) {
      try {
        await client.close(
          reason != null
              ? 4001
              : 1000, // 1000 is the standard normal closure code
          reason ?? 'Normal closure',
        );
      } catch (e) {
        AppLogger.instance.error('[WebSocketServer] Error closing client: $e');
      }
    }
    _cleanupClient(clientId);
  }

  /// Cleanup client resources
  void _cleanupClient(String clientId) {
    _clients.remove(clientId);
    _clientInfos.remove(clientId);
    _messageRateLimits.remove(clientId);
    _messageQueues.remove(clientId);
  }

  /// Send message to specific client
  Future<void> _sendToClient(String clientId, WebSocketMessage message) async {
    final client = _clients[clientId];
    if (client == null || client.readyState != WebSocket.open) {
      // Queue message if client is offline
      _queueMessage(clientId, message);
      return;
    }

    try {
      final jsonString = jsonEncode(message.toJson());
      client.add(jsonString);
    } catch (e) {
      AppLogger.instance.error(
        '[WebSocketServer] Error sending to client $clientId: $e',
      );
      _queueMessage(clientId, message);
    }
  }

  /// Broadcast message to all connected clients
  Future<void> broadcast(
    Map<String, dynamic> messageData, {
    List<String>? excludeClients,
    String? channel,
  }) async {
    final message = WebSocketMessage.fromJson(messageData);
    final clientsToRemove = <String>[];

    for (final entry in _clients.entries) {
      final clientId = entry.key;
      final client = entry.value;

      // Skip excluded clients
      if (excludeClients?.contains(clientId) ?? false) continue;

      // Check channel subscription if specified
      if (channel != null) {
        final clientInfo = _clientInfos[clientId];
        if (clientInfo != null && !clientInfo.isSubscribedTo(channel)) {
          continue;
        }
      }

      try {
        if (client.readyState == WebSocket.open) {
          client.add(jsonEncode(message.toJson()));
        } else {
          clientsToRemove.add(clientId);
        }
      } catch (e) {
        AppLogger.instance.error(
          '[WebSocketServer] Error broadcasting to $clientId: $e',
        );
        clientsToRemove.add(clientId);
      }
    }

    // Remove disconnected clients
    for (final clientId in clientsToRemove) {
      _cleanupClient(clientId);
    }
  }

  /// Queue message for offline client
  void _queueMessage(String clientId, WebSocketMessage message) {
    _messageQueues.putIfAbsent(clientId, () => []).add(message);

    // Limit queue size
    final queue = _messageQueues[clientId]!;
    if (queue.length > 100) {
      queue.removeAt(0); // Remove oldest message
    }
  }

  /// Check rate limit for client
  bool _checkRateLimit(String clientId) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final timestamps = _messageRateLimits.putIfAbsent(clientId, () => []);

    // Remove timestamps older than 1 second
    timestamps.removeWhere((timestamp) => now - timestamp > 1000);

    if (timestamps.length >= maxMessagesPerSecond) {
      return false;
    }

    timestamps.add(now);
    return true;
  }

  /// Start heartbeat timer
  void _startHeartbeatTimer() {
    Timer.periodic(Duration(seconds: heartbeatInterval), (timer) {
      if (!_isRunning) {
        timer.cancel();
        return;
      }

      for (final clientId in _clients.keys.toList()) {
        _sendToClient(
          clientId,
          WebSocketMessage.create(
            type: MessageType.ping,
            data: {'timestamp': DateTime.now().millisecondsSinceEpoch},
          ),
        );
      }
    });
  }

  /// Start idle client cleanup timer
  void _startIdleClientCleanup() {
    Timer.periodic(const Duration(minutes: 1), (timer) {
      if (!_isRunning) {
        timer.cancel();
        return;
      }

      for (final entry in _clientInfos.entries.toList()) {
        final clientId = entry.key;
        final clientInfo = entry.value;

        if (clientInfo.isIdleFor(maxIdleTime)) {
          AppLogger.instance.debug(
            '[WebSocketServer] Disconnecting idle client: $clientId',
          );
          _disconnectClient(clientId, reason: 'Idle timeout');
        }
      }
    });
  }

  // Getters
  bool get isRunning => _isRunning;
  int get port => _port;
  int get clientCount => _clients.length;
  List<WebSocketClientInfo> get connectedClients =>
      _clientInfos.values.toList();
  WebSocketHandlerRegistry get handlerRegistry => _handlerRegistry;

  /// Get client info by ID
  WebSocketClientInfo? getClientInfo(String clientId) => _clientInfos[clientId];

  /// Get all client IDs
  List<String> get clientIds => _clients.keys.toList();

  /// Subscribe client to channel
  Future<void> subscribeClient(String clientId, String channel) async {
    final clientInfo = _clientInfos[clientId];
    if (clientInfo != null) {
      clientInfo.subscribe(channel);
      await _sendToClient(
        clientId,
        WebSocketMessage.create(
          type: MessageType.subscribed,
          data: {'channel': channel, 'message': 'Subscribed to $channel'},
        ),
      );
    }
  }

  /// Unsubscribe client from channel
  Future<void> unsubscribeClient(String clientId, String channel) async {
    final clientInfo = _clientInfos[clientId];
    if (clientInfo != null) {
      clientInfo.unsubscribe(channel);
      await _sendToClient(
        clientId,
        WebSocketMessage.create(
          type: MessageType.unsubscribed,
          data: {'channel': channel, 'message': 'Unsubscribed from $channel'},
        ),
      );
    }
  }
}
