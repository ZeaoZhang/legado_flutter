import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/proxy_manager.dart';

void main() {
  group('ProxyConfig', () {
    test('生成代理字符串和 URL', () {
      const httpProxy = ProxyConfig(id: 'p1', host: '127.0.0.1', port: 8080);
      const socksProxy = ProxyConfig(
        id: 'p2',
        host: 'proxy.local',
        port: 1080,
        type: ProxyType.socks5,
        username: 'user',
        password: 'pass',
      );

      expect(httpProxy.toProxyString(), equals('PROXY 127.0.0.1:8080'));
      expect(httpProxy.toProxyUrl(), equals('http://127.0.0.1:8080'));
      expect(socksProxy.toProxyString(), equals('SOCKS5 proxy.local:1080'));
      expect(
        socksProxy.toProxyUrl(),
        equals('socks5://user:pass@proxy.local:1080'),
      );
    });
  });

  group('ProxyHealth', () {
    test('连续三次失败后标记为不健康，成功后恢复', () {
      final initial = ProxyHealth.initial('p1');

      final failedOnce = initial.recordFailure('timeout');
      final failedTwice = failedOnce.recordFailure('timeout');
      final failedThreeTimes = failedTwice.recordFailure('timeout');
      final recovered = failedThreeTimes.recordSuccess(responseTime: 120);

      expect(failedOnce.isHealthy, isTrue);
      expect(failedTwice.isHealthy, isTrue);
      expect(failedThreeTimes.isHealthy, isFalse);
      expect(failedThreeTimes.failureCount, equals(3));
      expect(recovered.isHealthy, isTrue);
      expect(recovered.failureCount, equals(0));
      expect(recovered.averageResponseTime, equals(120));
    });
  });

  group('ProxyManager', () {
    late ProxyManager manager;

    setUp(() {
      manager = ProxyManager();
    });

    tearDown(() {
      manager.dispose();
    });

    test('只返回启用且健康的代理', () async {
      await manager.addProxy(
        const ProxyConfig(id: 'enabled', host: '127.0.0.1', port: 8001),
        checkHealth: false,
        persist: false,
      );
      await manager.addProxy(
        const ProxyConfig(
          id: 'disabled',
          host: '127.0.0.1',
          port: 8002,
          enabled: false,
        ),
        checkHealth: false,
        persist: false,
      );

      final selected = manager.getNextProxy();

      expect(selected, isNotNull);
      expect(selected!.id, equals('enabled'));
      expect(manager.getTotalProxyCount(), equals(2));
      expect(manager.getEnabledProxyCount(), equals(1));
      expect(manager.getHealthyProxyCount(), equals(2));
    });

    test('失败三次后跳过不健康代理，成功可恢复', () async {
      await manager.addProxy(
        const ProxyConfig(id: 'bad', host: '127.0.0.1', port: 8001),
        checkHealth: false,
        persist: false,
      );
      await manager.addProxy(
        const ProxyConfig(id: 'good', host: '127.0.0.1', port: 8002),
        checkHealth: false,
        persist: false,
      );

      manager.markProxyFailure('bad', 'timeout');
      manager.markProxyFailure('bad', 'timeout');
      manager.markProxyFailure('bad', 'timeout');

      final attempted = <String>{};
      final selected = manager.getNextProxy(attempted: attempted);
      expect(selected?.id, 'good');
      manager.releaseProxyAttempt(selected!, attempted);
      expect(manager.getNextProxy(attempted: attempted), isNull);

      manager.markProxySuccess('bad', responseTime: 10);
      expect(manager.getAllHealthStatus()['bad']!.isHealthy, isTrue);
    });

    test('统计信息反映成功失败计数', () async {
      await manager.addProxy(
        const ProxyConfig(id: 'p1', host: '127.0.0.1', port: 8001),
        checkHealth: false,
        persist: false,
      );

      manager.markProxySuccess('p1', responseTime: 40);
      manager.markProxyFailure('p1', 'timeout');

      expect(
        manager.getStatistics(),
        allOf(
          containsPair('total', 1),
          containsPair('enabled', 1),
          containsPair('healthy', 1),
          containsPair('totalSuccess', 1),
          containsPair('totalFailure', 1),
          containsPair('averageResponseTime', 40),
        ),
      );
    });
  });
}
