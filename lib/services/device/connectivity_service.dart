import 'package:legado_ios/utils/logger.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';

/// Service to monitor network connectivity status.
class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal() {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityChange,
    );
  }

  final Connectivity _connectivity = Connectivity();
  late StreamSubscription<dynamic> _connectivitySubscription;
  List<ConnectivityResult> _latestResults = const <ConnectivityResult>[];

  ConnectivityResult _connectionStatus = ConnectivityResult.none;
  ConnectivityResult get connectionStatus => _connectionStatus;

  final _statusController = StreamController<ConnectivityResult>.broadcast();
  Stream<ConnectivityResult> get onConnectivityChanged =>
      _statusController.stream;

  /// Initializes the service and gets the initial connection status.
  Future<void> initialize() async {
    final result = await _connectivity.checkConnectivity();
    _updateConnectionStatus(_normalizeResult(result));
    AppLogger.instance.debug(
      '[ConnectivityService] Initial status: $_connectionStatus ($_latestResults)',
    );
  }

  void _handleConnectivityChange(dynamic result) {
    final normalized = _normalizeResult(result);
    _updateConnectionStatus(normalized);
  }

  List<ConnectivityResult> _normalizeResult(dynamic result) {
    if (result is ConnectivityResult) {
      return <ConnectivityResult>[result];
    }
    if (result is List<ConnectivityResult>) {
      return result;
    }
    return const <ConnectivityResult>[ConnectivityResult.none];
  }

  /// Updates the connection status and notifies listeners.
  void _updateConnectionStatus(List<ConnectivityResult> results) {
    _latestResults = results;
    final primary = results.isNotEmpty
        ? results.first
        : ConnectivityResult.none;
    if (_connectionStatus != primary) {
      _connectionStatus = primary;
      _statusController.add(_connectionStatus);
      AppLogger.instance.debug(
        '[ConnectivityService] Status changed to: $_connectionStatus ($_latestResults)',
      );
    }
  }

  /// Checks if the device is currently connected to Wi-Fi.
  bool get isWifiConnected =>
      _latestResults.contains(ConnectivityResult.wifi) ||
      _connectionStatus == ConnectivityResult.wifi;

  /// Checks if the device is currently connected to mobile data.
  bool get isMobileConnected =>
      _latestResults.contains(ConnectivityResult.mobile) ||
      _connectionStatus == ConnectivityResult.mobile;

  /// Checks if the device is currently connected to any network.
  bool get isConnected =>
      _latestResults.any((result) => result != ConnectivityResult.none) ||
      _connectionStatus != ConnectivityResult.none;

  /// Disposes the stream subscription.
  void dispose() {
    _connectivitySubscription.cancel();
    _statusController.close();
    AppLogger.instance.debug('[ConnectivityService] Disposed');
  }
}
