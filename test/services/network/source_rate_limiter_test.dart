import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/network/source_rate_limiter.dart';

void main() {
  group('SourceRateLimiter.fromRule', () {
    test('空规则使用默认 3/1000ms', () {
      final limiter = SourceRateLimiter.fromRule('default-source', null);

      expect(limiter.maxRequests, equals(3));
      expect(limiter.window.inMilliseconds, equals(1000));
      expect(limiter.getStatus(), containsPair('sourceId', 'default-source'));
    });

    test('解析 count/window 规则并限制边界', () {
      final normal = SourceRateLimiter.fromRule('normal', '5/2000');
      final clamped = SourceRateLimiter.fromRule('clamped', '0/1');

      expect(normal.maxRequests, equals(5));
      expect(normal.window.inMilliseconds, equals(2000));
      expect(clamped.maxRequests, equals(1));
      expect(clamped.window.inMilliseconds, equals(100));
    });

    test('纯数字规则表示一次请求的延迟窗口', () {
      final limiter = SourceRateLimiter.fromRule('delay-only', '250');

      expect(limiter.maxRequests, equals(1));
      expect(limiter.window.inMilliseconds, equals(250));
    });
  });

  group('SourceRateLimiter.execute', () {
    test('记录当前窗口请求并可重置', () async {
      final limiter = SourceRateLimiter.fromRule('reset-source', '2/1000');

      final result = await limiter.execute(() async => 'ok');

      expect(result, equals('ok'));
      expect(limiter.getStatus(), containsPair('currentRequests', 1));

      limiter.reset();
      expect(limiter.getStatus(), containsPair('currentRequests', 0));
    });

    test('超过窗口上限时等待最早请求过期', () async {
      final limiter = SourceRateLimiter.fromRule('limited-source', '1/100');
      final stopwatch = Stopwatch()..start();

      await limiter.execute(() async => 'first');
      await limiter.execute(() async => 'second');
      stopwatch.stop();

      expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(80));
      expect(limiter.getStatus(), containsPair('currentRequests', 1));
    });
  });

  group('SourceRateLimiterManager', () {
    tearDown(() {
      SourceRateLimiterManager.instance.dispose();
    });

    test('同一 sourceId 复用限流器实例', () {
      final manager = SourceRateLimiterManager.instance;

      final first = manager.getLimiterSync('source-a', '3/1000');
      final second = manager.getLimiterSync('source-a', '1/100');

      expect(identical(first, second), isTrue);
      expect(manager.limiterCount, equals(1));
      expect(manager.getStatus('source-a'), containsPair('maxRequests', 3));
    });

    test('removeLimiter 和 clearAll 清理管理状态', () {
      final manager = SourceRateLimiterManager.instance;

      manager.getLimiterSync('source-a', null);
      manager.getLimiterSync('source-b', null);
      manager.removeLimiter('source-a');

      expect(manager.getStatus('source-a'), isNull);
      expect(manager.limiterCount, equals(1));

      manager.clearAll();
      expect(manager.limiterCount, equals(0));
    });
  });
}
