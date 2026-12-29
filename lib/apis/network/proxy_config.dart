import 'package:json_annotation/json_annotation.dart';

part 'proxy_config.g.dart';

/// 代理类型枚举
enum ProxyType {
  /// HTTP代理
  http,

  /// HTTPS代理
  https,

  /// SOCKS5代理
  socks5,
}

/// 代理配置
///
/// 定义单个代理服务器的配置信息,包括地址、端口、认证等。
/// 支持HTTP、HTTPS和SOCKS5三种代理类型。
@JsonSerializable()
class ProxyConfig {
  /// 代理ID(用于识别和缓存)
  final String id;

  /// 代理主机地址
  final String host;

  /// 代理端口
  final int port;

  /// 代理类型
  final ProxyType type;

  /// 用户名(可选,用于代理认证)
  final String? username;

  /// 密码(可选,用于代理认证)
  final String? password;

  /// 是否启用
  final bool enabled;

  /// 备注说明
  final String? description;

  const ProxyConfig({
    required this.id,
    required this.host,
    required this.port,
    this.type = ProxyType.http,
    this.username,
    this.password,
    this.enabled = true,
    this.description,
  });

  /// 从JSON创建
  factory ProxyConfig.fromJson(Map<String, dynamic> json) =>
      _$ProxyConfigFromJson(json);

  /// 转换为JSON
  Map<String, dynamic> toJson() => _$ProxyConfigToJson(this);

  /// 生成代理字符串
  ///
  /// 返回格式: "PROXY host:port" 或 "SOCKS5 host:port"
  /// 用于配置HttpClient的findProxy
  String toProxyString() {
    final prefix = type == ProxyType.socks5 ? 'SOCKS5' : 'PROXY';
    return '$prefix $host:$port';
  }

  /// 生成完整代理URL
  ///
  /// 返回格式: "http://username:password@host:port"
  /// 包含认证信息(如果有)
  String toProxyUrl() {
    final scheme = _getScheme();
    if (username != null && password != null) {
      return '$scheme://$username:$password@$host:$port';
    }
    return '$scheme://$host:$port';
  }

  /// 获取协议名称
  String _getScheme() {
    switch (type) {
      case ProxyType.http:
        return 'http';
      case ProxyType.https:
        return 'https';
      case ProxyType.socks5:
        return 'socks5';
    }
  }

  /// 复制并修改
  ProxyConfig copyWith({
    String? id,
    String? host,
    int? port,
    ProxyType? type,
    String? username,
    String? password,
    bool? enabled,
    String? description,
  }) {
    return ProxyConfig(
      id: id ?? this.id,
      host: host ?? this.host,
      port: port ?? this.port,
      type: type ?? this.type,
      username: username ?? this.username,
      password: password ?? this.password,
      enabled: enabled ?? this.enabled,
      description: description ?? this.description,
    );
  }

  @override
  String toString() {
    return 'ProxyConfig(id: $id, host: $host, port: $port, type: $type, enabled: $enabled)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ProxyConfig &&
        other.id == id &&
        other.host == host &&
        other.port == port &&
        other.type == type &&
        other.username == username &&
        other.password == password &&
        other.enabled == enabled &&
        other.description == description;
  }

  @override
  int get hashCode {
    return Object.hash(
      id,
      host,
      port,
      type,
      username,
      password,
      enabled,
      description,
    );
  }
}

/// 代理健康状态
///
/// 记录代理服务器的健康检查结果和历史统计信息。
@JsonSerializable()
class ProxyHealth {
  /// 代理ID(关联到ProxyConfig.id)
  final String proxyId;

  /// 是否健康
  final bool isHealthy;

  /// 连续失败次数
  final int failureCount;

  /// 最后检查时间
  final DateTime lastCheckTime;

  /// 最后成功时间(可选)
  final DateTime? lastSuccessTime;

  /// 最后失败时间(可选)
  final DateTime? lastFailureTime;

  /// 最后失败原因
  final String? lastErrorMessage;

  /// 平均响应时间(毫秒)
  final int? averageResponseTime;

  /// 成功请求总数
  final int successCount;

  /// 失败请求总数
  final int totalFailureCount;

  const ProxyHealth({
    required this.proxyId,
    this.isHealthy = true,
    this.failureCount = 0,
    required this.lastCheckTime,
    this.lastSuccessTime,
    this.lastFailureTime,
    this.lastErrorMessage,
    this.averageResponseTime,
    this.successCount = 0,
    this.totalFailureCount = 0,
  });

  /// 从JSON创建
  factory ProxyHealth.fromJson(Map<String, dynamic> json) =>
      _$ProxyHealthFromJson(json);

  /// 转换为JSON
  Map<String, dynamic> toJson() => _$ProxyHealthToJson(this);

  /// 创建初始健康状态
  factory ProxyHealth.initial(String proxyId) {
    return ProxyHealth(
      proxyId: proxyId,
      isHealthy: true,
      lastCheckTime: DateTime.now(),
    );
  }

  /// 记录成功
  ProxyHealth recordSuccess({int? responseTime}) {
    final now = DateTime.now();
    return ProxyHealth(
      proxyId: proxyId,
      isHealthy: true,
      failureCount: 0,
      lastCheckTime: now,
      lastSuccessTime: now,
      lastFailureTime: lastFailureTime,
      lastErrorMessage: null,
      averageResponseTime: responseTime != null
          ? _calculateAverageResponseTime(responseTime)
          : averageResponseTime,
      successCount: successCount + 1,
      totalFailureCount: totalFailureCount,
    );
  }

  /// 记录失败
  ProxyHealth recordFailure(String errorMessage) {
    final now = DateTime.now();
    final newFailureCount = failureCount + 1;

    return ProxyHealth(
      proxyId: proxyId,
      isHealthy: newFailureCount < 3, // 连续3次失败则标记为不健康
      failureCount: newFailureCount,
      lastCheckTime: now,
      lastSuccessTime: lastSuccessTime,
      lastFailureTime: now,
      lastErrorMessage: errorMessage,
      averageResponseTime: averageResponseTime,
      successCount: successCount,
      totalFailureCount: totalFailureCount + 1,
    );
  }

  /// 重置健康状态
  ProxyHealth reset() {
    return ProxyHealth(
      proxyId: proxyId,
      isHealthy: true,
      failureCount: 0,
      lastCheckTime: DateTime.now(),
      lastSuccessTime: lastSuccessTime,
      lastFailureTime: lastFailureTime,
      lastErrorMessage: null,
      averageResponseTime: averageResponseTime,
      successCount: successCount,
      totalFailureCount: totalFailureCount,
    );
  }

  /// 计算平均响应时间(使用指数移动平均)
  int _calculateAverageResponseTime(int newResponseTime) {
    if (averageResponseTime == null) {
      return newResponseTime;
    }
    // EMA: 新值权重0.3,旧值权重0.7
    return ((averageResponseTime! * 0.7) + (newResponseTime * 0.3)).round();
  }

  /// 获取成功率(0-100)
  double get successRate {
    final total = successCount + totalFailureCount;
    if (total == 0) return 100.0;
    return (successCount / total) * 100;
  }

  /// 是否需要恢复检查
  ///
  /// 不健康的代理在5分钟后可以尝试恢复检查
  bool shouldRetryRecovery({Duration cooldown = const Duration(minutes: 5)}) {
    if (isHealthy) return false;
    final failedAt = lastFailureTime;
    return failedAt == null || DateTime.now().difference(failedAt) >= cooldown;
  }

  @override
  String toString() {
    return 'ProxyHealth(proxyId: $proxyId, isHealthy: $isHealthy, '
        'failureCount: $failureCount, successRate: ${successRate.toStringAsFixed(1)}%)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ProxyHealth &&
        other.proxyId == proxyId &&
        other.isHealthy == isHealthy &&
        other.failureCount == failureCount &&
        other.lastCheckTime == lastCheckTime &&
        other.lastSuccessTime == lastSuccessTime &&
        other.lastFailureTime == lastFailureTime &&
        other.lastErrorMessage == lastErrorMessage &&
        other.averageResponseTime == averageResponseTime &&
        other.successCount == successCount &&
        other.totalFailureCount == totalFailureCount;
  }

  @override
  int get hashCode {
    return Object.hash(
      proxyId,
      isHealthy,
      failureCount,
      lastCheckTime,
      lastSuccessTime,
      lastFailureTime,
      lastErrorMessage,
      averageResponseTime,
      successCount,
      totalFailureCount,
    );
  }
}
