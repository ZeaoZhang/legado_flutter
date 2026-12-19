import 'dart:io';
import 'package:legado_ios/apis/web/web_server_service.dart';
import 'package:legado_ios/apis/web/web_server_config.dart';
import 'package:legado_ios/utils/logger.dart';

/// Manager service for Web Server functionality
/// Provides a unified interface for managing the web server lifecycle
class WebServerManager {
  static WebServerManager? _instance;

  WebServerService? _webServerService;
  WebServerConfig? _config;
  bool _isInitialized = false;

  // Server status callbacks
  Function(String message)? onStatusChanged;
  Function(String error)? onError;
  Function(List<String> addresses)? onAddressesUpdated;

  factory WebServerManager() {
    _instance ??= WebServerManager._internal();
    return _instance!;
  }

  WebServerManager._internal();

  /// Initialize the web server manager
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      _config = WebServerConfig();
      await _config!.initialize();

      _webServerService = WebServerService();

      _isInitialized = true;
      AppLogger.instance.debug('[WebServerManager] Initialized');

      // Auto-start if enabled
      if (_config!.autoStart && _config!.enabled) {
        await start();
      }
    } catch (e) {
      AppLogger.instance.error('[WebServerManager] Initialization failed: $e');
      onError?.call('Web server initialization failed: $e');
    }
  }

  /// Start the web server
  Future<bool> start() async {
    _ensureInitialized();

    if (isRunning) {
      onStatusChanged?.call('Web server is already running');
      return true;
    }

    try {
      // Validate configuration
      final configErrors = _config!.validate();
      if (configErrors.isNotEmpty) {
        final errorMsg = 'Configuration errors: ${configErrors.join(', ')}';
        onError?.call(errorMsg);
        return false;
      }

      onStatusChanged?.call('Starting web server...');

      final success = await _webServerService!.start(port: _config!.port);

      if (success) {
        final addresses = _webServerService!.hostAddresses;
        onStatusChanged?.call('Web server started successfully');
        onAddressesUpdated?.call(addresses);

        // Update config to reflect running state
        _config!.enabled = true;

        AppLogger.instance.debug(
          '[WebServerManager] Server started on port ${_config!.port}',
        );
        AppLogger.instance.debug(
          '[WebServerManager] Available at: ${addresses.join(', ')}',
        );

        return true;
      } else {
        onError?.call('Failed to start web server');
        return false;
      }
    } catch (e) {
      final errorMsg = 'Error starting web server: $e';
      AppLogger.instance.debug('[WebServerManager] $errorMsg');
      onError?.call(errorMsg);
      return false;
    }
  }

  /// Stop the web server
  Future<void> stop() async {
    _ensureInitialized();

    if (!isRunning) {
      onStatusChanged?.call('Web server is not running');
      return;
    }

    try {
      onStatusChanged?.call('Stopping web server...');

      await _webServerService!.stop();

      _config!.enabled = false;
      onStatusChanged?.call('Web server stopped');
      onAddressesUpdated?.call([]);

      AppLogger.instance.debug('[WebServerManager] Server stopped');
    } catch (e) {
      final errorMsg = 'Error stopping web server: $e';
      AppLogger.instance.debug('[WebServerManager] $errorMsg');
      onError?.call(errorMsg);
    }
  }

  /// Restart the web server
  Future<bool> restart() async {
    _ensureInitialized();

    onStatusChanged?.call('Restarting web server...');

    if (isRunning) {
      await stop();
      // Give some time for the server to fully stop
      await Future.delayed(const Duration(milliseconds: 500));
    }

    return await start();
  }

  /// Update server configuration and restart if running
  Future<bool> updateConfig(Map<String, dynamic> newConfig) async {
    _ensureInitialized();

    try {
      final wasRunning = isRunning;
      final oldPort = _config!.port;

      // Update configuration
      await _config!.fromJson(newConfig);

      // Validate new configuration
      final configErrors = _config!.validate();
      if (configErrors.isNotEmpty) {
        final errorMsg = 'Configuration errors: ${configErrors.join(', ')}';
        onError?.call(errorMsg);
        return false;
      }

      onStatusChanged?.call('Configuration updated');

      // Restart if running and port changed
      if (wasRunning && _config!.port != oldPort) {
        onStatusChanged?.call('Port changed, restarting server...');
        return await restart();
      }

      return true;
    } catch (e) {
      final errorMsg = 'Error updating configuration: $e';
      AppLogger.instance.debug('[WebServerManager] $errorMsg');
      onError?.call(errorMsg);
      return false;
    }
  }

  /// Get server status information
  Map<String, dynamic> getServerStatus() {
    _ensureInitialized();

    final addresses = isRunning ? _webServerService!.hostAddresses : <String>[];

    return {
      'running': isRunning,
      'port': _config!.port,
      'addresses': addresses,
      'primaryAddress': addresses.isNotEmpty ? addresses.first : null,
      'uptime': isRunning ? 'Running' : 'Stopped',
      'config': _config!.toJson(),
    };
  }

  /// Get network interfaces and available addresses
  Future<List<NetworkInterface>> getNetworkInterfaces() async {
    try {
      return await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
    } catch (e) {
      AppLogger.instance.error(
        '[WebServerManager] Error getting network interfaces: $e',
      );
      return [];
    }
  }

  /// Test if a port is available
  Future<bool> isPortAvailable(int port) async {
    try {
      final server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
      await server.close();
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Find an available port starting from the given port
  Future<int> findAvailablePort({int startPort = 1122}) async {
    for (int port = startPort; port <= 65535; port++) {
      if (await isPortAvailable(port)) {
        return port;
      }
    }
    throw Exception('No available ports found');
  }

  /// Get server logs (placeholder for future implementation)
  List<Map<String, dynamic>> getServerLogs({int limit = 100}) {
    return [
      {
        'timestamp': DateTime.now().toIso8601String(),
        'level': 'info',
        'message': 'Web server manager initialized',
      },
    ];
  }

  /// Clear server logs
  void clearLogs() {
    AppLogger.instance.debug('[WebServerManager] Logs cleared');
  }

  /// Export server configuration
  Map<String, dynamic> exportConfiguration() {
    _ensureInitialized();
    return _config!.exportConfig();
  }

  /// Import server configuration
  Future<bool> importConfiguration(Map<String, dynamic> config) async {
    _ensureInitialized();

    try {
      await _config!.importConfig(config);
      onStatusChanged?.call('Configuration imported successfully');
      return true;
    } catch (e) {
      final errorMsg = 'Error importing configuration: $e';
      AppLogger.instance.debug('[WebServerManager] $errorMsg');
      onError?.call(errorMsg);
      return false;
    }
  }

  /// Reset configuration to defaults
  Future<void> resetConfiguration() async {
    _ensureInitialized();

    final wasRunning = isRunning;

    if (wasRunning) {
      await stop();
    }

    await _config!.resetToDefaults();
    onStatusChanged?.call('Configuration reset to defaults');

    if (wasRunning) {
      await start();
    }
  }

  /// Dispose resources
  Future<void> dispose() async {
    if (isRunning) {
      await stop();
    }

    _webServerService = null;
    _config = null;
    _isInitialized = false;
    onStatusChanged = null;
    onError = null;
    onAddressesUpdated = null;

    AppLogger.instance.debug('[WebServerManager] Disposed');
  }

  /// Ensure initialization before use
  void _ensureInitialized() {
    if (!_isInitialized) {
      throw StateError(
        'WebServerManager not initialized. Call initialize() first.',
      );
    }
  }

  // Getters
  bool get isInitialized => _isInitialized;
  bool get isRunning => _webServerService?.isRunning ?? false;
  int get port => _config?.port ?? WebServerConfig.defaultPort;
  List<String> get hostAddresses => _webServerService?.hostAddresses ?? [];
  String get primaryAddress => _webServerService?.primaryAddress ?? '';
  WebServerConfig? get config => _config;

  /// Get a quick status summary
  String get statusSummary {
    if (!_isInitialized) return 'Not initialized';
    if (!isRunning) return 'Stopped';

    final addresses = hostAddresses;
    if (addresses.isEmpty) return 'Running (no addresses)';

    return 'Running at ${addresses.first}';
  }
}
