import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/proxy_manager.dart';

/// 代理设置状态管理
///
/// 负责管理代理配置的状态,提供UI绑定接口
class ProxyProvider extends ChangeNotifier {
  final ProxyManager _proxyManager;
  final bool _ownsManager;
  bool _disposed = false;

  bool _isLoading = false;
  bool _loadFailed = false;
  bool get loadFailed => _loadFailed;
  String? _error;

  ProxyProvider({ProxyManager? proxyManager})
    : _ownsManager = proxyManager == null,
      _proxyManager = proxyManager ?? ProxyManager() {
    _proxyManager.addListener(_refresh);
  }

  void _refresh() {
    if (!_disposed) notifyListeners();
  }

  // Getters
  bool get isLoading => _isLoading;
  String? get error => _error;
  ProxyManager get proxyManager => _proxyManager;

  /// 获取所有代理配置
  List<ProxyConfig> get proxies => _proxyManager.getAllProxies();

  /// 获取所有健康状态
  Map<String, ProxyHealth> get healthStatus =>
      _proxyManager.getAllHealthStatus();

  /// 获取统计信息
  Map<String, dynamic> get statistics => _proxyManager.getStatistics();

  /// 获取健康代理数量
  int get healthyProxyCount => _proxyManager.getHealthyProxyCount();

  /// 获取代理总数
  int get totalProxyCount => _proxyManager.getTotalProxyCount();

  /// 获取已启用代理数量
  int get enabledProxyCount => _proxyManager.getEnabledProxyCount();

  /// 初始化(加载保存的代理配置)
  Future<void> initialize() async {
    _loadFailed = false;
    _setLoading(true);
    _clearError();

    try {
      await _proxyManager.loadProxies();
    } catch (e) {
      _loadFailed = true;
      _setError('加载代理配置失败: $e');
      AppLogger.instance.debug('[ProxyProvider] 初始化失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// 添加代理
  Future<bool> addProxy(ProxyConfig config) async {
    _clearError();

    try {
      await _proxyManager.addProxy(config);
      return true;
    } catch (e) {
      _setError('添加代理失败: $e');
      AppLogger.instance.debug('[ProxyProvider] 添加代理失败: $e');
      return false;
    }
  }

  /// 删除代理
  Future<bool> removeProxy(String proxyId) async {
    _clearError();

    try {
      await _proxyManager.removeProxy(proxyId);
      return true;
    } catch (e) {
      _setError('删除代理失败: $e');
      AppLogger.instance.debug('[ProxyProvider] 删除代理失败: $e');
      return false;
    }
  }

  /// 更新代理
  Future<bool> updateProxy(ProxyConfig config) async {
    _clearError();

    try {
      await _proxyManager.updateProxy(config);
      return true;
    } catch (e) {
      _setError('更新代理失败: $e');
      AppLogger.instance.debug('[ProxyProvider] 更新代理失败: $e');
      return false;
    }
  }

  /// 手动触发健康检查
  Future<void> checkAllProxies() async {
    _clearError();

    try {
      await _proxyManager.checkAllProxies();
    } catch (e) {
      _setError('健康检查失败: $e');
      AppLogger.instance.debug('[ProxyProvider] 健康检查失败: $e');
    }
  }

  /// 重置所有健康状态
  void resetAllHealth() {
    _clearError();
    _proxyManager.resetAllHealth();
    _refresh();
  }

  /// 清空所有代理
  Future<bool> clearAll() async {
    _clearError();

    try {
      await _proxyManager.clearAll();
      return true;
    } catch (e) {
      _setError('清空代理失败: $e');
      AppLogger.instance.debug('[ProxyProvider] 清空代理失败: $e');
      return false;
    }
  }

  /// 启动后台健康检查
  void startHealthCheck() {
    _proxyManager.startHealthCheck();
  }

  /// 停止后台健康检查
  void stopHealthCheck() {
    _proxyManager.stopHealthCheck();
  }

  /// 获取特定代理的健康状态
  ProxyHealth? getProxyHealth(String proxyId) {
    return healthStatus[proxyId];
  }

  /// 检查代理ID是否已存在
  bool isProxyIdExists(String id) {
    return proxies.any((p) => p.id == id);
  }

  // 内部方法
  void _setLoading(bool loading) {
    _isLoading = loading;
    _refresh();
  }

  void _setError(String error) {
    _error = error;
    _refresh();
  }

  void _clearError() {
    _error = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _proxyManager.removeListener(_refresh);
    if (_ownsManager) _proxyManager.dispose();
    super.dispose();
  }
}
