import 'dart:io';
import 'package:json_annotation/json_annotation.dart';

part 'websocket_client_info.g.dart';

/// WebSocket client information
@JsonSerializable()
class WebSocketClientInfo {
  /// Unique client ID
  final String clientId;

  /// Client device name
  final String? deviceName;

  /// Client device type (iOS, Android, Web, etc.)
  final String? deviceType;

  /// Client app version
  final String? appVersion;

  /// Client IP address
  final String? ipAddress;

  /// Connection timestamp
  final int connectedAt;

  /// Last activity timestamp
  int lastActivity;

  /// Client subscription channels
  final List<String> subscriptions;

  /// Is client authenticated
  bool isAuthenticated;

  /// Authentication token
  String? authToken;

  /// User agent
  final String? userAgent;

  WebSocketClientInfo({
    required this.clientId,
    this.deviceName,
    this.deviceType,
    this.appVersion,
    this.ipAddress,
    required this.connectedAt,
    required this.lastActivity,
    this.subscriptions = const [],
    this.isAuthenticated = false,
    this.authToken,
    this.userAgent,
  });

  factory WebSocketClientInfo.fromJson(Map<String, dynamic> json) =>
      _$WebSocketClientInfoFromJson(json);

  Map<String, dynamic> toJson() => _$WebSocketClientInfoToJson(this);

  /// Create client info from WebSocket connection
  factory WebSocketClientInfo.fromWebSocket({
    required String clientId,
    required WebSocket webSocket,
    Map<String, String>? headers,
    String? ipAddress,
  }) {
    final userAgent = headers?['user-agent'];

    return WebSocketClientInfo(
      clientId: clientId,
      ipAddress: ipAddress,
      connectedAt: DateTime.now().millisecondsSinceEpoch,
      lastActivity: DateTime.now().millisecondsSinceEpoch,
      userAgent: userAgent,
    );
  }

  /// Update last activity timestamp
  void updateActivity() {
    lastActivity = DateTime.now().millisecondsSinceEpoch;
  }

  /// Add subscription channel
  void subscribe(String channel) {
    if (!subscriptions.contains(channel)) {
      subscriptions.add(channel);
    }
  }

  /// Remove subscription channel
  void unsubscribe(String channel) {
    subscriptions.remove(channel);
  }

  /// Check if client is subscribed to channel
  bool isSubscribedTo(String channel) {
    return subscriptions.contains(channel);
  }

  /// Get connection duration in seconds
  int get connectionDuration {
    return ((DateTime.now().millisecondsSinceEpoch - connectedAt) / 1000)
        .round();
  }

  /// Get idle duration in seconds
  int get idleDuration {
    return ((DateTime.now().millisecondsSinceEpoch - lastActivity) / 1000)
        .round();
  }

  /// Check if client is idle for more than specified seconds
  bool isIdleFor(int seconds) {
    return idleDuration > seconds;
  }

  /// Create a copy with updated fields
  WebSocketClientInfo copyWith({
    String? clientId,
    String? deviceName,
    String? deviceType,
    String? appVersion,
    String? ipAddress,
    int? connectedAt,
    int? lastActivity,
    List<String>? subscriptions,
    bool? isAuthenticated,
    String? authToken,
    String? userAgent,
  }) {
    return WebSocketClientInfo(
      clientId: clientId ?? this.clientId,
      deviceName: deviceName ?? this.deviceName,
      deviceType: deviceType ?? this.deviceType,
      appVersion: appVersion ?? this.appVersion,
      ipAddress: ipAddress ?? this.ipAddress,
      connectedAt: connectedAt ?? this.connectedAt,
      lastActivity: lastActivity ?? this.lastActivity,
      subscriptions: subscriptions ?? this.subscriptions,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      authToken: authToken ?? this.authToken,
      userAgent: userAgent ?? this.userAgent,
    );
  }

  @override
  String toString() {
    return 'WebSocketClientInfo(clientId: $clientId, deviceName: $deviceName, ipAddress: $ipAddress, authenticated: $isAuthenticated)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is WebSocketClientInfo && other.clientId == clientId;
  }

  @override
  int get hashCode => clientId.hashCode;
}

/// Subscription channels
class SubscriptionChannel {
  static const String readingProgress = 'reading:progress';
  static const String bookmarks = 'bookmarks';
  static const String bookSources = 'book:sources';
  static const String bookUpdates = 'book:updates';
  static const String systemNotifications = 'system:notifications';
  static const String remoteControl = 'remote:control';
  static const String syncEvents = 'sync:events';
  static const String all = '*';

  /// Get all predefined channels
  static List<String> get allChannels => [
    readingProgress,
    bookmarks,
    bookSources,
    bookUpdates,
    systemNotifications,
    remoteControl,
    syncEvents,
  ];

  /// Check if channel is valid
  static bool isValid(String channel) {
    return channel == all || allChannels.contains(channel);
  }
}
