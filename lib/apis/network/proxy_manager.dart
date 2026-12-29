import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/proxy_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/proxy_storage_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 代理管理器
///
/// 负责代理池的管理、健康检查、自动切换和降级逻辑。
///
/// 核心功能:
/// - 代理池管理(添加/删除/获取)
/// - 健康检查(定时检查和手动触发)
/// - 失败标记和自动恢复
/// - 标记不可用的代理，避免误用直连
class ProxyManager extends ChangeNotifier {
  final _changes = Lock();
  bool _loaded = false;
  bool _disposed = false;

  /// 代理配置列表
  final List<ProxyConfig> _proxies = [];

  /// 代理健康状态映射 (proxyId -> ProxyHealth)
  final Map<String, ProxyHealth> _healthStatus = {};

  /// 当前轮询索引
  int _currentIndex = 0;

  /// 健康检查定时器
  Timer? _healthCheckTimer;

  /// 健康检查间隔(默认5分钟)
  Duration healthCheckInterval = const Duration(minutes: 5);

  /// 健康检查超时时间
  Duration healthCheckTimeout = const Duration(seconds: 10);

  /// 健康检查URL(默认使用百度)
  String healthCheckUrl = 'https://www.baidu.com';

  ProxyManager({this.recoveryCooldown = const Duration(minutes: 5)});

  final Duration recoveryCooldown;
  final _healthChecks = Map<ProxyConfig, Object>.identity();

  Future<void> addProxy(
    ProxyConfig config, {
    bool checkHealth = false,
    bool persist = true,
  }) async {
    await _changes.synchronized(() async {
      if (persist) await _loadOnce();
      if (_proxies.any((p) => p.id == config.id)) {
        throw StateError('代理已存在');
      }
      if (persist) await _save([..._proxies, config]);
      _proxies.add(config);
      _healthStatus[config.id] = ProxyHealth.initial(config.id);
      _notify();
    });
    if (checkHealth && config.enabled) await _checkProxyHealth(config);
  }

  Future<void> removeProxy(String proxyId, {bool persist = true}) =>
      _changes.synchronized(() async {
        if (persist) await _loadOnce();
        if (persist) {
          await _save(_proxies.where((p) => p.id != proxyId).toList());
        }
        _proxies.removeWhere((p) => p.id == proxyId);
        _healthStatus.remove(proxyId);
        _notify();
      });

  Future<void> updateProxy(ProxyConfig config) =>
      _changes.synchronized(() async {
        await _loadOnce();
        final index = _proxies.indexWhere((p) => p.id == config.id);
        if (index < 0) throw StateError('未找到代理');
        final updated = [..._proxies]..[index] = config;
        await _save(updated);
        _proxies[index] = config;
        _healthStatus[config.id] = ProxyHealth.initial(config.id);
        _notify();
      });

  bool isCurrent(ProxyConfig proxy) => !_disposed && _proxies.contains(proxy);

  /// 获取下一个可用代理
  ///
  /// 使用轮询策略选择代理，跳过仍在冷却中的代理。
  /// 请求传入已尝试的节点，可用正常流量验证冷却结束的代理。
  /// 调用方必须在每次尝试后调用 [releaseProxyAttempt]。
  ProxyConfig? getNextProxy({Set<String>? attempted}) {
    for (var i = 0; i < _proxies.length; i++) {
      _currentIndex = (_currentIndex + 1) % _proxies.length;
      final proxy = _proxies[_currentIndex];
      if (!proxy.enabled || (attempted?.contains(proxy.id) ?? false)) continue;

      final health = _healthStatus[proxy.id];
      if (health != null && !health.isHealthy) {
        if (attempted == null ||
            !health.shouldRetryRecovery(cooldown: recoveryCooldown) ||
            _healthChecks.containsKey(proxy)) {
          continue;
        }
        _healthChecks[proxy] = attempted;
      }
      attempted?.add(proxy.id);
      return proxy;
    }
    return null;
  }

  void releaseProxyAttempt(ProxyConfig proxy, Set<String> attempted) {
    if (identical(_healthChecks[proxy], attempted)) _healthChecks.remove(proxy);
  }

  /// 根据书源ID获取专用代理
  ///
  /// 某些书源可能需要特定的代理配置。
  /// 目前使用通用轮询逻辑,未来可扩展为书源级别的代理绑定。
  ProxyConfig? getProxyForSource(String sourceId) {
    return getNextProxy();
  }

  /// 标记代理失败
  ///
  /// 记录失败信息,连续3次失败后标记为不健康。
  void markProxyFailure(String proxyId, String errorMessage) {
    final health = _healthStatus[proxyId];
    if (health == null) {
      AppLogger.instance.debug('[ProxyManager] 未找到代理健康状态: $proxyId');
      return;
    }

    final newHealth = health.recordFailure(errorMessage);
    _healthStatus[proxyId] = newHealth;
    _notify();

    AppLogger.instance.error(
      '[ProxyManager] 代理失败: $proxyId (连续失败: ${newHealth.failureCount}次, '
      '健康: ${newHealth.isHealthy})',
    );

    if (!newHealth.isHealthy) {
      AppLogger.instance.debug('[ProxyManager] 代理已标记为不健康: $proxyId');
    }
  }

  /// 标记代理成功
  ///
  /// 重置失败计数,更新平均响应时间。
  void markProxySuccess(String proxyId, {int? responseTime}) {
    final health = _healthStatus[proxyId];
    if (health == null) {
      AppLogger.instance.debug('[ProxyManager] 未找到代理健康状态: $proxyId');
      return;
    }

    final newHealth = health.recordSuccess(responseTime: responseTime);
    _healthStatus[proxyId] = newHealth;
    _notify();

    if (responseTime != null) {
      AppLogger.instance.debug(
        '[ProxyManager] 代理成功: $proxyId (响应时间: ${responseTime}ms, '
        '平均: ${newHealth.averageResponseTime}ms)',
      );
    }
  }

  /// 启动后台健康检查
  ///
  /// 定时检查所有代理的健康状态。
  void startHealthCheck() {
    stopHealthCheck();

    _healthCheckTimer = Timer.periodic(healthCheckInterval, (timer) {
      _runHealthCheck();
    });

    AppLogger.instance.debug(
      '[ProxyManager] 健康检查已启动 (间隔: ${healthCheckInterval.inMinutes}分钟)',
    );
  }

  /// 停止后台健康检查
  void stopHealthCheck() {
    _healthCheckTimer?.cancel();
    _healthCheckTimer = null;
    AppLogger.instance.debug('[ProxyManager] 健康检查已停止');
  }

  /// 手动触发健康检查
  Future<void> checkAllProxies() async {
    await _runHealthCheck();
  }

  /// 执行健康检查
  Future<void> _runHealthCheck() async {
    AppLogger.instance.debug('[ProxyManager] 开始健康检查...');

    final enabledProxies = _proxies.where((p) => p.enabled).toList();
    final futures = enabledProxies.map((proxy) => _checkProxyHealth(proxy));

    await Future.wait(futures);

    final healthyCount = _healthStatus.values.where((h) => h.isHealthy).length;
    AppLogger.instance.debug(
      '[ProxyManager] 健康检查完成: $healthyCount/${enabledProxies.length} 个代理健康',
    );
  }

  /// 检查单个代理的健康状态
  Future<void> _checkProxyHealth(ProxyConfig proxy) async {
    if (_healthChecks.containsKey(proxy)) return;
    _healthChecks[proxy] = this;
    final stopwatch = Stopwatch()..start();
    final dio = Dio(
      BaseOptions(
        connectTimeout: healthCheckTimeout,
        receiveTimeout: healthCheckTimeout,
        sendTimeout: healthCheckTimeout,
      ),
    );
    try {
      await configureProxyTransport(dio, proxy);
      final response = await dio.get(healthCheckUrl);
      if (!isCurrent(proxy)) return;
      if (response.statusCode == 200) {
        markProxySuccess(proxy.id, responseTime: stopwatch.elapsedMilliseconds);
      } else {
        markProxyFailure(proxy.id, 'HTTP ${response.statusCode}');
      }
    } catch (error) {
      if (isCurrent(proxy)) {
        markProxyFailure(proxy.id, '连接失败：${error.runtimeType}');
      }
    } finally {
      _healthChecks.remove(proxy);
      dio.close(force: true);
    }
  }

  /// 获取所有代理配置
  List<ProxyConfig> getAllProxies() {
    return List.unmodifiable(_proxies);
  }

  /// 获取所有健康状态
  Map<String, ProxyHealth> getAllHealthStatus() {
    return Map.unmodifiable(_healthStatus);
  }

  /// 获取健康的代理数量
  int getHealthyProxyCount() {
    return _healthStatus.values.where((h) => h.isHealthy).length;
  }

  /// 获取代理总数
  int getTotalProxyCount() {
    return _proxies.length;
  }

  /// 获取已启用的代理数量
  int getEnabledProxyCount() {
    return _proxies.where((p) => p.enabled).length;
  }

  /// 获取代理统计信息
  Map<String, dynamic> getStatistics() {
    final enabled = _proxies.where((p) => p.enabled).toList();
    final checked = enabled
        .map((proxy) => _healthStatus[proxy.id])
        .whereType<ProxyHealth>()
        .where((health) => health.successCount + health.totalFailureCount > 0)
        .toList();
    final healthy = checked
        .where((health) => health.isHealthy && health.successCount > 0)
        .length;

    var totalSuccess = 0;
    var totalFailure = 0;
    var totalResponseTime = 0;
    var responseTimeCount = 0;

    for (final health in checked) {
      totalSuccess += health.successCount;
      totalFailure += health.totalFailureCount;

      if (health.averageResponseTime != null) {
        totalResponseTime += health.averageResponseTime!;
        responseTimeCount++;
      }
    }

    final avgResponseTime = responseTimeCount > 0
        ? totalResponseTime / responseTimeCount
        : 0.0;

    return {
      'total': _proxies.length,
      'enabled': enabled.length,
      'healthy': healthy,
      'unhealthy': checked.length - healthy,
      'unchecked': enabled.length - checked.length,
      'totalSuccess': totalSuccess,
      'totalFailure': totalFailure,
      'averageResponseTime': avgResponseTime.round(),
    };
  }

  /// 重置所有健康状态
  void resetAllHealth() {
    for (final proxy in _proxies) {
      _healthStatus[proxy.id] = ProxyHealth.initial(proxy.id);
    }
    AppLogger.instance.debug('[ProxyManager] 所有代理健康状态已重置');
  }

  Future<void> clearAll({bool persist = true}) =>
      _changes.synchronized(() async {
        if (persist) await _save([]);
        stopHealthCheck();
        _proxies.clear();
        _healthStatus.clear();
        _currentIndex = 0;
        _loaded = true;
        _notify();
      });

  Future<void> loadProxies({bool autoHealthCheck = false}) =>
      _changes.synchronized(() async {
        await _loadOnce();
        if (autoHealthCheck && _proxies.isNotEmpty && !_disposed) {
          startHealthCheck();
        }
      });

  Future<void> _loadOnce() async {
    if (_loaded) return;
    await ProxyStorageService.migrateIfNeeded();
    final saved = await ProxyStorageService.loadProxies();
    if (_disposed) return;
    for (final config in saved) {
      if (_proxies.any((p) => p.id == config.id)) continue;
      _proxies.add(config);
      _healthStatus[config.id] = ProxyHealth.initial(config.id);
    }
    _loaded = true;
    _notify();
  }

  Future<void> _save(List<ProxyConfig> next) async {
    final saved = next.isEmpty
        ? await ProxyStorageService.clearProxies()
        : await ProxyStorageService.saveProxies(next);
    if (!saved) {
      await (await SharedPreferences.getInstance()).reload();
      throw StateError('代理配置未保存');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stopHealthCheck();
    _proxies.clear();
    _healthStatus.clear();
    super.dispose();
  }
}
