import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/services/subscription/subscription_auto_update_service.dart';

class _NoopSubscriptionRepository extends RuleSubscriptionRepository {
  @override
  Future<List<RuleSubscription>> getSubscriptionsNeedingUpdate() async =>
      const <RuleSubscription>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('运行中更新间隔会重建计时器，停止后清理状态', () async {
    final service = SubscriptionAutoUpdateService(
      dio: Dio(),
      subscriptionRepository: _NoopSubscriptionRepository(),
      bookSourceRepository: BookSourceRepository(),
    );
    addTearDown(service.dispose);

    service.start(checkInterval: 15);
    expect(service.isRunning, isTrue);
    expect(service.checkIntervalMinutes, 15);

    service.start(checkInterval: 45);
    expect(service.isRunning, isTrue);
    expect(service.checkIntervalMinutes, 45);

    service.start(checkInterval: 45);
    expect(service.checkIntervalMinutes, 45);

    service.stop();
    expect(service.isRunning, isFalse);
    expect(service.checkIntervalMinutes, isNull);
  });
}
