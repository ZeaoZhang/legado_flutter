import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart'; // IOHttpClientAdapter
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
/// - 降级逻辑(所有代理不可用时返回null)
class ProxyManager {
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

  ProxyManager();

  /// 添加代理
  ///
  /// [config] 代理配置
  /// [checkHealth] 是否立即进行健康检查(默认true)
  /// [persist] 是否持久化保存(默认true)
  Future<void> addProxy(
    ProxyConfig config, {
    bool checkHealth = true,
    bool persist = true,
  }) async {
    if (_proxies.any((p) => p.id == config.id)) {
      AppLogger.instance.debug('[ProxyManager] 代理已存在: ${config.id}');
      return;
    }

    _proxies.add(config);
    _healthStatus[config.id] = ProxyHealth.initial(config.id);

    AppLogger.instance.debug('[ProxyManager] 添加代理: ${config.toProxyString()}');

    if (persist) {
      await _saveProxies();
    }

    if (checkHealth && config.enabled) {
      await _checkProxyHealth(config);
    }
  }

  /// 删除代理
  ///
  /// [persist] 是否持久化保存(默认true)
  Future<void> removeProxy(String proxyId, {bool persist = true}) async {
    _proxies.removeWhere((p) => p.id == proxyId);
    _healthStatus.remove(proxyId);
    AppLogger.instance.debug('[ProxyManager] 删除代理: $proxyId');

    if (persist) {
      await _saveProxies();
    }
  }

  /// 获取下一个可用代理
  ///
  /// 使用轮询策略选择代理,跳过不健康的代理。
  /// 如果所有代理都不健康,返回null触发降级逻辑。
  ProxyConfig? getNextProxy() {
    final enabledProxies = _proxies.where((p) => p.enabled).toList();

    if (enabledProxies.isEmpty) {
      AppLogger.instance.debug('[ProxyManager] 无可用代理');
      return null;
    }

    // 尝试最多遍历所有代理一次
    for (var i = 0; i < enabledProxies.length; i++) {
      _currentIndex = (_currentIndex + 1) % enabledProxies.length;
      final proxy = enabledProxies[_currentIndex];
      final health = _healthStatus[proxy.id];

      if (health?.isHealthy ?? true) {
        AppLogger.instance.debug(
          '[ProxyManager] 选择代理: ${proxy.toProxyString()} (索引: $_currentIndex)',
        );
        return proxy;
      }
    }

    // 所有代理都不健康,尝试恢复检查
    _tryRecoveryCheck();

    AppLogger.instance.debug('[ProxyManager] 所有代理都不健康,降级到直连');
    return null;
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
    final stopwatch = Stopwatch()..start();

    try {
      // 创建临时Dio实例用于健康检查
      final dio = Dio(
        BaseOptions(
          connectTimeout: healthCheckTimeout,
          receiveTimeout: healthCheckTimeout,
          sendTimeout: healthCheckTimeout,
        ),
      );

      // 配置代理
      if (!kIsWeb) {
        (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
          final client = HttpClient();
          client.findProxy = (uri) => proxy.toProxyString();

          // 配置代理认证
          if (proxy.username != null && proxy.password != null) {
            client.addProxyCredentials(
              proxy.host,
              proxy.port,
              'realm',
              HttpClientBasicCredentials(proxy.username!, proxy.password!),
            );
          }

          return client;
        };
      }

      // 发送健康检查请求
      final response = await dio.get(healthCheckUrl);

      stopwatch.stop();
      final responseTime = stopwatch.elapsedMilliseconds;

      if (response.statusCode == 200) {
        markProxySuccess(proxy.id, responseTime: responseTime);
        AppLogger.instance.debug(
          '[ProxyManager] 代理健康检查成功: ${proxy.id} (${responseTime}ms)',
        );
      } else {
        markProxyFailure(proxy.id, 'HTTP ${response.statusCode}');
      }

      dio.close();
    } catch (e) {
      stopwatch.stop();
      markProxyFailure(proxy.id, e.toString());
      AppLogger.instance.error('[ProxyManager] 代理健康检查失败: ${proxy.id} - $e');
    }
  }

  /// 尝试恢复检查
  ///
  /// 对不健康且满足恢复条件的代理进行重新检查。
  void _tryRecoveryCheck() {
    final unhealthyProxies = _proxies.where((p) {
      final health = _healthStatus[p.id];
      return health != null && health.shouldRetryRecovery();
    }).toList();

    if (unhealthyProxies.isEmpty) return;

    AppLogger.instance.debug(
      '[ProxyManager] 尝试恢复 ${unhealthyProxies.length} 个不健康代理',
    );

    for (final proxy in unhealthyProxies) {
      _checkProxyHealth(proxy);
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
    final healthy = _healthStatus.values.where((h) => h.isHealthy).length;

    var totalSuccess = 0;
    var totalFailure = 0;
    var totalResponseTime = 0;
    var responseTimeCount = 0;

    for (final health in _healthStatus.values) {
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
      'unhealthy': enabled.length - healthy,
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

  /// 清空所有代理
  ///
  /// [persist] 是否清空持久化存储(默认true)
  Future<void> clearAll({bool persist = true}) async {
    stopHealthCheck();
    _proxies.clear();
    _healthStatus.clear();
    _currentIndex = 0;
    AppLogger.instance.debug('[ProxyManager] 所有代理已清空');

    if (persist) {
      await ProxyStorageService.clearProxies();
    }
  }

  /// 释放资源
  void dispose() {
    stopHealthCheck();
    _proxies.clear();
    _healthStatus.clear();
    AppLogger.instance.debug('[ProxyManager] ProxyManager已释放');
  }

  /// 从持久化存储加载代理配置
  ///
  /// 在应用启动时调用,自动恢复上次保存的代理配置。
  /// [autoHealthCheck] 是否自动启动健康检查(默认true)
  Future<void> loadProxies({bool autoHealthCheck = true}) async {
    try {
      // 先尝试数据迁移
      await ProxyStorageService.migrateIfNeeded();

      // 加载代理配置
      final proxies = await ProxyStorageService.loadProxies();

      if (proxies.isEmpty) {
        AppLogger.instance.debug('[ProxyManager] 没有保存的代理配置');
        return;
      }

      // 批量添加代理(不触发单个保存)
      for (final proxy in proxies) {
        await addProxy(proxy, checkHealth: false, persist: false);
      }

      AppLogger.instance.debug('[ProxyManager] 成功加载 ${proxies.length} 个代理');

      // 启动后台健康检查
      if (autoHealthCheck && proxies.isNotEmpty) {
        startHealthCheck();
      }
    } catch (e) {
      AppLogger.instance.error('[ProxyManager] 加载代理配置失败: $e');
    }
  }

  /// 保存代理配置到持久化存储
  ///
  /// 内部方法,在添加/删除/修改代理时自动调用。
  Future<void> _saveProxies() async {
    try {
      await ProxyStorageService.saveProxies(_proxies);
    } catch (e) {
      AppLogger.instance.error('[ProxyManager] 保存代理配置失败: $e');
    }
  }

  /// 更新代理配置
  ///
  /// 修改现有代理的配置(如启用/禁用、修改地址等)
  Future<void> updateProxy(ProxyConfig updatedProxy) async {
    final index = _proxies.indexWhere((p) => p.id == updatedProxy.id);

    if (index == -1) {
      AppLogger.instance.debug('[ProxyManager] 代理不存在: ${updatedProxy.id}');
      return;
    }

    _proxies[index] = updatedProxy;
    AppLogger.instance.debug(
      '[ProxyManager] 更新代理: ${updatedProxy.toProxyString()}',
    );

    // 如果启用状态改变,重置健康状态
    if (updatedProxy.enabled) {
      _healthStatus[updatedProxy.id] = ProxyHealth.initial(updatedProxy.id);
      await _checkProxyHealth(updatedProxy);
    }

    await _saveProxies();
  }
}
