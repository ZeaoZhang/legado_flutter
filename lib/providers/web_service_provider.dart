import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/apis/web/web_server_config.dart';
import 'package:legado_ios/apis/web/web_server_service.dart' as api_web;
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/web/web_server_service.dart';

/// Web 服务状态管理 Provider
class WebServiceProvider extends ChangeNotifier {
  final WebServerService _serverService;

  bool _isRunning = false;
  String? _error;
  List<String> _ipAddresses = [];
  bool _isLoading = false;
  bool _initialized = false;

  WebServiceProvider({WebServerService? serverService})
    : _serverService = serverService ?? WebServerService();

  /// 服务器是否正在运行
  bool get isRunning => _isRunning;

  /// 错误信息
  String? get error => _error;

  /// 本地 IP 地址列表
  List<String> get ipAddresses => List.unmodifiable(_ipAddresses);

  /// 是否正在加载
  bool get isLoading => _isLoading;

  /// 服务器端口
  int get port => _serverService.port;

  /// 服务器地址
  String? get serverAddress => _serverService.serverAddress;

  /// 主 IP 地址（用于显示）
  String get primaryIpAddress {
    if (_ipAddresses.isEmpty) return 'localhost';

    // 优先返回 192.168.x.x 或 10.x.x.x
    final privateIp = _ipAddresses.firstWhere(
      (ip) => ip.startsWith('192.168.') || ip.startsWith('10.'),
      orElse: () => _ipAddresses.first,
    );

    return privateIp;
  }

  /// 完整的访问地址
  String get fullAddress => 'http://$primaryIpAddress:$port';

  /// 初始化
  Future<void> initialize() async {
    if (_initialized) {
      _isRunning = _serverService.isRunning;
      if (_ipAddresses.isEmpty) {
        await _loadIpAddresses();
      } else {
        notifyListeners();
      }
      return;
    }

    _initialized = true;
    _isRunning = _serverService.isRunning;
    await _loadIpAddresses();

    try {
      final prefs = await SharedPreferences.getInstance();
      final settings = await SettingsService(prefs).loadWebServiceSettings();

      if (settings.autoStart && !_serverService.isRunning) {
        await startServer(port: settings.webPort);
      } else {
        notifyListeners();
      }
    } catch (e) {
      AppLogger.instance.debug('[WebServiceProvider] 初始化 Web 服务配置失败: $e');
    }
  }

  /// 加载本地 IP 地址
  Future<void> _loadIpAddresses() async {
    try {
      final config = WebServerConfig();
      await config.initialize();
      _ipAddresses = config.allowRemoteAccess
          ? await WebServerService.getLocalIpAddresses()
          : ['127.0.0.1'];
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('[WebServiceProvider] 加载IP地址失败: $e');
    }
  }

  /// 启动服务器
  Future<bool> startServer({int? port}) async {
    if (_isRunning) {
      _setError('服务器已在运行');
      return false;
    }

    _setLoading(true);
    _clearError();

    try {
      final targetPort = port ?? 1122;
      final success = await _serverService.startServer(port: targetPort);

      if (success) {
        _isRunning = true;
        await _loadIpAddresses(); // 刷新 IP 地址
        notifyListeners();
        return true;
      } else {
        _setError('启动服务器失败，端口可能已被占用');
        return false;
      }
    } catch (e) {
      _setError('启动服务器失败: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  /// 停止服务器
  Future<void> stopServer() async {
    if (!_isRunning) {
      return;
    }

    _setLoading(true);
    _clearError();

    try {
      await _serverService.stopServer();
      _isRunning = false;
      notifyListeners();
    } catch (e) {
      _setError('停止服务器失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// 切换服务器状态
  Future<bool> toggleServer({int? port}) async {
    if (_isRunning) {
      await stopServer();
      return false;
    } else {
      return await startServer(port: port);
    }
  }

  /// 更新端口并重启服务器（如果正在运行）
  Future<void> updatePort(int newPort) async {
    final wasRunning = _isRunning;

    if (wasRunning) {
      await stopServer();
    }

    if (wasRunning) {
      await startServer(port: newPort);
    }
  }

  /// 设置错误
  void _setError(String error) {
    _error = error;
    notifyListeners();
  }

  /// 清除错误
  void _clearError() {
    _error = null;
  }

  /// 设置加载状态
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  @override
  void dispose() {
    _serverService.dispose();
    super.dispose();
  }
}

extension WebServiceBrowserLinks on WebServiceProvider {
  /// Use the active session rather than the saved LAN preference.
  Uri browserUri({api_web.WebModule? module}) {
    final base = Uri.parse(fullAddress);
    final code = isRunning ? api_web.WebServerService().pairingCode : null;
    if (code == null) {
      return module == null ? base : base.resolve(module.destination);
    }
    return base.replace(
      path: '/pair',
      queryParameters: {'code': code, 'next': ?module?.destination},
    );
  }
}
