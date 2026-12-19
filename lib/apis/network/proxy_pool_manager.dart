import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/utils/logger.dart';

/// 代理健康度状态
class ProxyHealth {
  final String proxyId;
  int successCount = 0;
  int failureCount = 0;
  int consecutiveFailures = 0;
  DateTime lastUsed = DateTime.now();
  DateTime? lastSuccess;
  DateTime? lastFailure;
  List<int> responseTimes = [];
  bool isBlocked = false;
  DateTime? blockedUntil;

  ProxyHealth(this.proxyId);

  /// 成功率
  double get successRate {
    final total = successCount + failureCount;
    return total > 0 ? successCount / total : 1.0;
  }

  /// 平均响应时间（毫秒）
  double get avgResponseTime {
    if (responseTimes.isEmpty) return 0;
    return responseTimes.reduce((a, b) => a + b) / responseTimes.length;
  }

  /// 健康度评分（0-100）
  double get healthScore {
    if (isBlocked) return 0;

    // 成功率权重 70%
    final successScore = successRate * 70;

    // 响应时间权重 20%（<1s=20分，>5s=0分）
    final avgTime = avgResponseTime;
    final timeScore = avgTime < 1000
        ? 20.0
        : avgTime < 5000
        ? 20 * (1 - (avgTime - 1000) / 4000)
        : 0.0;

    // 连续失败惩罚 10%
    final failureScore = consecutiveFailures > 0 ? 0 : 10.0;

    return successScore + timeScore + failureScore;
  }

  /// 是否可用
  bool get isUsable {
    if (isBlocked) {
      // 检查封禁是否已过期
      if (blockedUntil != null && DateTime.now().isAfter(blockedUntil!)) {
        isBlocked = false;
        blockedUntil = null;
        consecutiveFailures = 0;
        return true;
      }
      return false;
    }

    // 连续失败超过10次，暂时不可用
    if (consecutiveFailures >= 10) return false;

    // 成功率太低（<20%）且尝试次数足够（>20次）
    if (successCount + failureCount > 20 && successRate < 0.2) return false;

    return true;
  }

  /// 记录成功
  void recordSuccess(int responseTime) {
    successCount++;
    consecutiveFailures = 0;
    lastSuccess = DateTime.now();
    lastUsed = DateTime.now();

    // 保留最近100次响应时间
    responseTimes.add(responseTime);
    if (responseTimes.length > 100) {
      responseTimes.removeAt(0);
    }

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[ProxyHealth] $proxyId 成功 (成功率: ${(successRate * 100).toStringAsFixed(1)}%, 响应: ${responseTime}ms)',
      );
    }
  }

  /// 记录失败
  void recordFailure({bool isTimeout = false}) {
    failureCount++;
    consecutiveFailures++;
    lastFailure = DateTime.now();
    lastUsed = DateTime.now();

    // 连续失败过多，临时封禁
    if (consecutiveFailures >= 5) {
      block(duration: Duration(minutes: 5 * consecutiveFailures));
    }

    if (kDebugMode) {
      AppLogger.instance.warning(
        '[ProxyHealth] $proxyId 失败 (连续: $consecutiveFailures, 成功率: ${(successRate * 100).toStringAsFixed(1)}%)',
      );
    }
  }

  /// 封禁代理
  void block({Duration duration = const Duration(minutes: 30)}) {
    isBlocked = true;
    blockedUntil = DateTime.now().add(duration);

    if (kDebugMode) {
      AppLogger.instance.warning(
        '[ProxyHealth] $proxyId 已封禁 ${duration.inMinutes} 分钟',
      );
    }
  }

  /// 重置统计
  void reset() {
    successCount = 0;
    failureCount = 0;
    consecutiveFailures = 0;
    responseTimes.clear();
    isBlocked = false;
    blockedUntil = null;
  }
}

/// 代理池管理器
///
/// 功能：
/// 1. 管理多个代理
/// 2. 自动健康度监控
/// 3. 智能选择最佳代理
/// 4. 失败自动切换
/// 5. 定期健康检查
class ProxyPoolManager {
  static final ProxyPoolManager _instance = ProxyPoolManager._internal();
  factory ProxyPoolManager() => _instance;
  ProxyPoolManager._internal();

  final List<ProxyConfig> _proxyPool = [];
  final Map<String, ProxyHealth> _proxyHealth = {};
  Timer? _healthCheckTimer;
  bool _isHealthChecking = false;

  /// 当前使用的代理
  ProxyConfig? _currentProxy;

  /// 是否启用代理池
  bool enabled = false;

  /// 初始化代理池
  Future<void> initialize(List<ProxyConfig> proxies) async {
    _proxyPool.clear();
    _proxyHealth.clear();

    for (final proxy in proxies) {
      addProxy(proxy);
    }

    // 启动健康检查定时器（每5分钟）
    _healthCheckTimer?.cancel();
    _healthCheckTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => _performHealthCheck(),
    );

    // 立即执行一次健康检查
    await _performHealthCheck();

    if (kDebugMode) {
      AppLogger.instance.info(
        '[ProxyPoolManager] 初始化完成，代理数量: ${_proxyPool.length}',
      );
    }
  }

  /// 添加代理
  void addProxy(ProxyConfig proxy) {
    if (!_proxyPool.any((p) => p.id == proxy.id)) {
      _proxyPool.add(proxy);
      _proxyHealth[proxy.id] = ProxyHealth(proxy.id);

      if (kDebugMode) {
        AppLogger.instance.info(
          '[ProxyPoolManager] 添加代理: ${proxy.toProxyString()}',
        );
      }
    }
  }

  /// 移除代理
  void removeProxy(String proxyId) {
    _proxyPool.removeWhere((p) => p.id == proxyId);
    _proxyHealth.remove(proxyId);

    if (_currentProxy?.id == proxyId) {
      _currentProxy = null;
    }

    if (kDebugMode) {
      AppLogger.instance.info('[ProxyPoolManager] 移除代理: $proxyId');
    }
  }

  /// 获取最佳代理
  ProxyConfig? getBestProxy() {
    if (_proxyPool.isEmpty || !enabled) return null;

    // 获取所有可用代理并按健康度排序
    final availableProxies = _proxyPool.where((proxy) {
      final health = _proxyHealth[proxy.id];
      return health != null && health.isUsable;
    }).toList();

    if (availableProxies.isEmpty) {
      if (kDebugMode) {
        AppLogger.instance.warning('[ProxyPoolManager] 无可用代理');
      }
      return null;
    }

    // 按健康度评分排序
    availableProxies.sort((a, b) {
      final scoreA = _proxyHealth[a.id]!.healthScore;
      final scoreB = _proxyHealth[b.id]!.healthScore;
      return scoreB.compareTo(scoreA);
    });

    _currentProxy = availableProxies.first;

    if (kDebugMode) {
      final health = _proxyHealth[_currentProxy!.id]!;
      AppLogger.instance.debug(
        '[ProxyPoolManager] 选择代理: ${_currentProxy!.host}:${_currentProxy!.port} '
        '(评分: ${health.healthScore.toStringAsFixed(1)}, 成功率: ${(health.successRate * 100).toStringAsFixed(1)}%)',
      );
    }

    return _currentProxy;
  }

  /// 获取下一个可用代理（轮换）
  ProxyConfig? getNextProxy() {
    if (_proxyPool.isEmpty || !enabled) return null;

    final currentIndex = _currentProxy != null
        ? _proxyPool.indexWhere((p) => p.id == _currentProxy!.id)
        : -1;

    // 从当前代理的下一个开始查找
    for (int i = 1; i <= _proxyPool.length; i++) {
      final index = (currentIndex + i) % _proxyPool.length;
      final proxy = _proxyPool[index];
      final health = _proxyHealth[proxy.id];

      if (health != null && health.isUsable) {
        _currentProxy = proxy;
        return proxy;
      }
    }

    return null;
  }

  /// 报告代理使用结果
  void reportResult(String proxyId, bool success, {int? responseTime}) {
    final health = _proxyHealth[proxyId];
    if (health == null) return;

    if (success && responseTime != null) {
      health.recordSuccess(responseTime);
    } else {
      health.recordFailure();
    }
  }

  /// 获取代理健康度
  ProxyHealth? getHealth(String proxyId) => _proxyHealth[proxyId];

  /// 获取所有代理列表
  List<ProxyConfig> getAllProxies() => List.unmodifiable(_proxyPool);

  /// 获取可用代理列表
  List<ProxyConfig> getAvailableProxies() {
    return _proxyPool.where((proxy) {
      final health = _proxyHealth[proxy.id];
      return health != null && health.isUsable;
    }).toList();
  }

  /// 执行健康检查
  Future<void> _performHealthCheck() async {
    if (_isHealthChecking || _proxyPool.isEmpty) return;

    _isHealthChecking = true;

    if (kDebugMode) {
      AppLogger.instance.info('[ProxyPoolManager] 开始健康检查...');
    }

    try {
      final results = await Future.wait(
        _proxyPool.map((proxy) => _checkProxyHealth(proxy)),
      );

      int available = results.where((r) => r).length;

      if (kDebugMode) {
        AppLogger.instance.info(
          '[ProxyPoolManager] 健康检查完成: $available/${_proxyPool.length} 可用',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[ProxyPoolManager] 健康检查失败', e);
      }
    } finally {
      _isHealthChecking = false;
    }
  }

  /// 检查单个代理健康度
  Future<bool> _checkProxyHealth(ProxyConfig proxy) async {
    try {
      // 使用简单的HTTP请求测试代理
      final client = HttpClient();
      client.findProxy = (uri) => proxy.toProxyString();

      if (proxy.username != null && proxy.password != null) {
        client.addProxyCredentials(
          proxy.host,
          proxy.port,
          'realm',
          HttpClientBasicCredentials(proxy.username!, proxy.password!),
        );
      }

      client.connectionTimeout = const Duration(seconds: 10);

      final startTime = DateTime.now();
      final request = await client.getUrl(Uri.parse('https://www.baidu.com'));
      final response = await request.close();

      await response.drain();
      client.close();

      final responseTime = DateTime.now().difference(startTime).inMilliseconds;

      // 记录成功
      reportResult(proxy.id, true, responseTime: responseTime);

      return true;
    } catch (e) {
      // 记录失败
      reportResult(proxy.id, false);

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[ProxyPoolManager] 代理 ${proxy.host}:${proxy.port} 健康检查失败',
        );
      }

      return false;
    }
  }

  /// 手动触发健康检查
  Future<void> performHealthCheck() async {
    await _performHealthCheck();
  }

  /// 重置所有代理统计
  void resetAllStats() {
    for (final health in _proxyHealth.values) {
      health.reset();
    }

    if (kDebugMode) {
      AppLogger.instance.info('[ProxyPoolManager] 所有代理统计已重置');
    }
  }

  /// 清空代理池
  void clear() {
    _proxyPool.clear();
    _proxyHealth.clear();
    _currentProxy = null;
    _healthCheckTimer?.cancel();

    if (kDebugMode) {
      AppLogger.instance.info('[ProxyPoolManager] 代理池已清空');
    }
  }

  /// 释放资源
  void dispose() {
    _healthCheckTimer?.cancel();
    clear();
  }

  /// 获取统计摘要
  Map<String, dynamic> getStatsSummary() {
    return {
      'total': _proxyPool.length,
      'available': getAvailableProxies().length,
      'blocked': _proxyPool.where((p) {
        final health = _proxyHealth[p.id];
        return health != null && health.isBlocked;
      }).length,
      'currentProxy': _currentProxy?.toProxyString(),
      'enabled': enabled,
    };
  }
}
