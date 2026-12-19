import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/models/websocket/websocket_client_info.dart';
import 'package:legado_ios/services/websocket/websocket_server.dart';
import 'package:legado_ios/services/websocket/client/websocket_client_service.dart';

/// Provider for WebSocket server functionality
class WebSocketServerProvider with ChangeNotifier {
  WebSocketServer? _server;
  bool _isInitialized = false;
  String? _errorMessage;
  final List<WebSocketClientInfo> _connectedClients = [];
  final List<WebSocketMessage> _recentMessages = [];
  final int _maxRecentMessages = 100;

  WebSocketServerProvider();

  /// Initialize the WebSocket server
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      _server = WebSocketServer(
        heartbeatInterval: 30,
        maxIdleTime: 300,
        requireAuth: false,
        maxClients: 100,
        maxMessagesPerSecond: 10,
      );

      await _server!.initialize();

      // Set up callbacks
      _server!.onClientConnected = (clientId, info) {
        _connectedClients.add(info);
        notifyListeners();
      };

      _server!.onClientDisconnected = (clientId) {
        _connectedClients.removeWhere((client) => client.clientId == clientId);
        notifyListeners();
      };

      _server!.onMessageReceived = (clientId, message) {
        _addRecentMessage(message);
        notifyListeners();
      };

      _server!.onError = (error) {
        _errorMessage = error;
        notifyListeners();
      };

      _isInitialized = true;
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to initialize server: $e';
      notifyListeners();
    }
  }

  /// Start the WebSocket server
  Future<bool> start(int port) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _server!.start(port);
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to start server: $e';
      notifyListeners();
      return false;
    }
  }

  /// Stop the WebSocket server
  Future<void> stop() async {
    if (_server != null && _server!.isRunning) {
      await _server!.stop();
      _connectedClients.clear();
      _errorMessage = null;
      notifyListeners();
    }
  }

  /// Broadcast message to all clients
  Future<void> broadcast(Map<String, dynamic> message) async {
    if (_server != null && _server!.isRunning) {
      await _server!.broadcast(message);
    }
  }

  /// Broadcast to specific channel
  Future<void> broadcastToChannel(
    String channel,
    Map<String, dynamic> message,
  ) async {
    if (_server != null && _server!.isRunning) {
      await _server!.broadcast(message, channel: channel);
    }
  }

  /// Subscribe client to channel
  Future<void> subscribeClient(String clientId, String channel) async {
    if (_server != null && _server!.isRunning) {
      await _server!.subscribeClient(clientId, channel);
      notifyListeners();
    }
  }

  /// Unsubscribe client from channel
  Future<void> unsubscribeClient(String clientId, String channel) async {
    if (_server != null && _server!.isRunning) {
      await _server!.unsubscribeClient(clientId, channel);
      notifyListeners();
    }
  }

  /// Add message to recent messages
  void _addRecentMessage(WebSocketMessage message) {
    _recentMessages.insert(0, message);
    if (_recentMessages.length > _maxRecentMessages) {
      _recentMessages.removeLast();
    }
  }

  /// Clear recent messages
  void clearRecentMessages() {
    _recentMessages.clear();
    notifyListeners();
  }

  /// Clear error message
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // Getters
  bool get isInitialized => _isInitialized;
  bool get isRunning => _server?.isRunning ?? false;
  int get port => _server?.port ?? 0;
  int get clientCount => _server?.clientCount ?? 0;
  List<WebSocketClientInfo> get connectedClients =>
      List.unmodifiable(_connectedClients);
  List<WebSocketMessage> get recentMessages =>
      List.unmodifiable(_recentMessages);
  String? get errorMessage => _errorMessage;
  bool get hasError => _errorMessage != null;

  @override
  void dispose() {
    _server?.stop();
    super.dispose();
  }
}

/// Provider for WebSocket client functionality
class WebSocketClientProvider with ChangeNotifier {
  WebSocketClientService? _client;
  bool _isInitialized = false;
  String? _errorMessage;
  final List<WebSocketMessage> _receivedMessages = [];
  final int _maxStoredMessages = 100;

  WebSocketClientProvider();

  /// Initialize the WebSocket client
  void initialize({
    Duration? reconnectDelay,
    Duration? heartbeatInterval,
    bool? autoReconnect,
    String? authToken,
  }) {
    if (_isInitialized) return;

    _client = WebSocketClientService(
      reconnectDelay: reconnectDelay ?? const Duration(seconds: 2),
      heartbeatInterval: heartbeatInterval ?? const Duration(seconds: 30),
      autoReconnect: autoReconnect ?? true,
      authToken: authToken,
    );

    // Set up callbacks
    _client!.onConnected = () {
      _errorMessage = null;
      notifyListeners();
    };

    _client!.onDisconnected = () {
      notifyListeners();
    };

    _client!.onMessageReceived = (message) {
      _addReceivedMessage(message);
      notifyListeners();
    };

    _client!.onError = (error) {
      _errorMessage = error;
      notifyListeners();
    };

    _isInitialized = true;
    notifyListeners();
  }

  /// Connect to WebSocket server
  Future<void> connect(String serverUrl) async {
    if (!_isInitialized) {
      initialize();
    }

    try {
      await _client!.connect(serverUrl);
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to connect: $e';
      notifyListeners();
    }
  }

  /// Disconnect from WebSocket server
  Future<void> disconnect() async {
    if (_client != null && _client!.isConnected) {
      await _client!.disconnect();
      _receivedMessages.clear();
      _errorMessage = null;
      notifyListeners();
    }
  }

  /// Send message to server
  Future<void> sendMessage(WebSocketMessage message) async {
    if (_client != null && _client!.isConnected) {
      await _client!.sendMessage(message);
    } else {
      _errorMessage = 'Cannot send message: Not connected';
      notifyListeners();
    }
  }

  /// Send message with type and data
  Future<void> send(String type, Map<String, dynamic>? data) async {
    if (_client != null && _client!.isConnected) {
      await _client!.send(type, data);
    } else {
      _errorMessage = 'Cannot send message: Not connected';
      notifyListeners();
    }
  }

  /// Add received message to list
  void _addReceivedMessage(WebSocketMessage message) {
    _receivedMessages.insert(0, message);
    if (_receivedMessages.length > _maxStoredMessages) {
      _receivedMessages.removeLast();
    }
  }

  /// Clear received messages
  void clearReceivedMessages() {
    _receivedMessages.clear();
    notifyListeners();
  }

  /// Clear error message
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // Getters
  bool get isInitialized => _isInitialized;
  bool get isConnected => _client?.isConnected ?? false;
  bool get isReconnecting => _client?.isReconnecting ?? false;
  int get reconnectAttempts => _client?.reconnectAttempts ?? 0;
  String? get serverUrl => _client?.serverUrl;
  List<WebSocketMessage> get receivedMessages =>
      List.unmodifiable(_receivedMessages);
  String? get errorMessage => _errorMessage;
  bool get hasError => _errorMessage != null;

  @override
  void dispose() {
    _client?.dispose();
    super.dispose();
  }
}
