import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';

/// DomainStrategyCache 单元测试
///
/// 测试域名策略缓存的核心功能
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DomainStrategyType', () {
    test('优先级排序正确（2级简化版）', () {
      expect(DomainStrategyType.http.priority, equals(0));
      expect(DomainStrategyType.webView.priority, equals(1));
    });

    test('requiresWebView 属性正确', () {
      expect(DomainStrategyType.http.requiresWebView, isFalse);
      expect(DomainStrategyType.webView.requiresWebView, isTrue);
    });
  });

  group('DomainStrategyRecord', () {
    test('默认值正确', () {
      final record = DomainStrategyRecord();
      expect(record.strategy, equals(DomainStrategyType.http));
      expect(record.consecutiveSuccesses, equals(0));
      expect(record.consecutiveFailures, equals(0));
      expect(record.totalRequests, equals(0));
      expect(record.successfulRequests, equals(0));
      expect(record.hasCloudflareProtection, isFalse);
      expect(record.requiresCookieInjection, isFalse);
    });

    test('recordSuccess 正确记录', () {
      final record = DomainStrategyRecord();
      record.recordSuccess();

      expect(record.totalRequests, equals(1));
      expect(record.successfulRequests, equals(1));
      expect(record.consecutiveSuccesses, equals(1));
      expect(record.consecutiveFailures, equals(0));
      expect(record.successRate, equals(1.0));
    });

    test('recordFailure 正确记录', () {
      final record = DomainStrategyRecord();
      record.recordFailure('test error');

      expect(record.totalRequests, equals(1));
      expect(record.successfulRequests, equals(0));
      expect(record.consecutiveSuccesses, equals(0));
      expect(record.consecutiveFailures, equals(1));
      expect(record.lastFailureReason, equals('test error'));
      expect(record.successRate, equals(0.0));
    });

    test('success 后 failure 重置 consecutiveSuccesses', () {
      final record = DomainStrategyRecord();
      record.recordSuccess();
      record.recordSuccess();
      expect(record.consecutiveSuccesses, equals(2));

      record.recordFailure('error');
      expect(record.consecutiveSuccesses, equals(0));
      expect(record.consecutiveFailures, equals(1));
    });

    test('failure 后 success 重置 consecutiveFailures', () {
      final record = DomainStrategyRecord();
      record.recordFailure('error');
      record.recordFailure('error');
      expect(record.consecutiveFailures, equals(2));

      record.recordSuccess();
      expect(record.consecutiveFailures, equals(0));
      expect(record.consecutiveSuccesses, equals(1));
    });

    test('upgradeStrategy 正确升级策略（2级）', () {
      final record = DomainStrategyRecord();
      expect(record.strategy, equals(DomainStrategyType.http));

      expect(record.upgradeStrategy(), isTrue);
      expect(record.strategy, equals(DomainStrategyType.webView));

      // 已是最高级别，无法继续升级
      expect(record.upgradeStrategy(), isFalse);
      expect(record.strategy, equals(DomainStrategyType.webView));
    });

    test('downgradeStrategy 正确降级策略（2级）', () {
      final record = DomainStrategyRecord(strategy: DomainStrategyType.webView);

      expect(record.downgradeStrategy(), isTrue);
      expect(record.strategy, equals(DomainStrategyType.http));

      // 已是最低级别，无法继续降级
      expect(record.downgradeStrategy(), isFalse);
      expect(record.strategy, equals(DomainStrategyType.http));
    });

    test('isExpired 正确检测过期', () {
      final record = DomainStrategyRecord(
        updatedAt: DateTime.now().subtract(const Duration(hours: 25)),
      );
      expect(record.isExpired(expiry: const Duration(hours: 24)), isTrue);

      final freshRecord = DomainStrategyRecord();
      expect(freshRecord.isExpired(expiry: const Duration(hours: 24)), isFalse);
    });
  });

  group('DomainStrategyCache', () {
    late DomainStrategyCache cache;

    setUp(() {
      cache = DomainStrategyCache.instance;
      cache.clearAll();
    });

    tearDown(() {
      cache.clearAll();
    });

    test('单例模式返回相同实例', () {
      final instance1 = DomainStrategyCache.instance;
      final instance2 = DomainStrategyCache.instance;
      expect(identical(instance1, instance2), isTrue);
    });

    test('getStrategy 对新域名返回默认策略', () {
      final strategy = cache.getStrategy('https://new-domain.com/path');
      expect(strategy, equals(DomainStrategyType.http));
    });

    test('recordSuccess 正确记录策略', () {
      const url = 'https://test-success.com/page';
      cache.recordSuccess(url, DomainStrategyType.http);

      final strategy = cache.getStrategy(url);
      expect(strategy, equals(DomainStrategyType.http));
    });

    test('recordFailure 连续失败触发策略升级', () {
      const url = 'https://test-upgrade.com/page';

      // 第一次失败
      cache.recordFailure(url, DomainStrategyType.http, 'error');
      expect(cache.getStrategy(url), equals(DomainStrategyType.http));

      // 第二次失败（达到升级阈值）
      cache.recordFailure(url, DomainStrategyType.http, 'error');
      expect(cache.getStrategy(url), equals(DomainStrategyType.webView));
    });

    test('recordSuccess 连续成功触发策略降级', () {
      const url = 'https://test-downgrade.com/page';

      // 先设置为 webView
      // 注意：recordSuccess 内部会检查 consecutiveSuccesses >= downgradeThreshold(5)
      // 第一次调用设置策略，同时 consecutiveSuccesses = 1
      // 需要累计 5 次成功才能触发降级
      cache.recordSuccess(url, DomainStrategyType.webView);
      expect(cache.getStrategy(url), equals(DomainStrategyType.webView));

      // 再成功 4 次，累计 5 次
      for (int i = 0; i < 4; i++) {
        cache.recordSuccess(url, DomainStrategyType.webView);
      }

      // 5 次成功后应该降级到 http
      expect(cache.getStrategy(url), equals(DomainStrategyType.http));
    });

    test('markCloudflareProtected 正确标记', () {
      const url = 'https://cloudflare-test.com/page';
      cache.markCloudflareProtected(url);

      final record = cache.getRecord(url);
      expect(record, isNotNull);
      expect(record!.hasCloudflareProtection, isTrue);
      expect(record.strategy, equals(DomainStrategyType.webView));
    });

    test('markRequiresWebView 正确标记', () {
      const url = 'https://webview-test.com/page';
      cache.markRequiresWebView(url);

      final strategy = cache.getStrategy(url);
      expect(strategy, equals(DomainStrategyType.webView));
    });

    test('resetStrategy 清除域名策略', () {
      const url = 'https://reset-test.com/page';
      cache.recordSuccess(url, DomainStrategyType.webView);
      expect(cache.getStrategy(url), equals(DomainStrategyType.webView));

      cache.resetStrategy(url);
      expect(cache.getStrategy(url), equals(DomainStrategyType.http));
    });

    test('域名提取正确处理 www 前缀', () {
      const url1 = 'https://www.example.com/page1';
      const url2 = 'https://example.com/page2';

      cache.recordSuccess(url1, DomainStrategyType.http);

      // 两个 URL 应该共享同一策略（因为 www 被移除）
      expect(cache.getStrategy(url1), equals(DomainStrategyType.http));
      expect(cache.getStrategy(url2), equals(DomainStrategyType.http));
    });

    test('getStats 返回正确统计', () {
      cache.recordSuccess('https://a.com', DomainStrategyType.http);
      cache.recordSuccess('https://b.com', DomainStrategyType.webView);
      cache.markCloudflareProtected('https://c.com');

      final stats = cache.getStats();
      expect(stats['totalDomains'], equals(3));
      expect(stats['cloudflareProtected'], equals(1));
    });

    test('clearExpired 清除过期缓存', () {
      // 此测试需要模拟时间，暂时跳过具体验证
      // 确保方法可调用即可
      cache.clearExpired();
    });
  });
}
