import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/pages/source/subscription/rule_subscription_page.dart';
import 'package:legado_ios/providers/rule_subscription_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/subscription/rule_subscription_service.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('立即更新可取消，全部订阅在确认后才应用各自的预览', (tester) async {
    final provider = _FakeRuleSubscriptionProvider();
    addTearDown(provider.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<RuleSubscriptionProvider>.value(
        value: provider,
        child: const MaterialApp(home: RuleSubscriptionPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('规则订阅'), findsOneWidget);
    expect(find.text('暂无订阅'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('rule-subscription-add-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('添加订阅'), findsOneWidget);
    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), '发布规则订阅');
    await tester.enterText(
      textFields.at(1),
      'https://release-subscription.example/sources.json',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, '保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(provider.addCalls, 1);
    expect(provider.subscriptions, hasLength(1));
    expect(find.text('发布规则订阅'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rule-subscription-menu-1001')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('rule-subscription-refresh-1001')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.pumpAndSettle();
    expect(find.text('订阅更新预览'), findsOneWidget);
    expect(find.text('新增（1）'), findsOneWidget);
    expect(provider.applied, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(provider.applied, isEmpty);
    expect(provider.requested, ['发布规则订阅']);

    await provider.addSubscription(
      RuleSubscription(name: '第二个订阅', url: 'https://second.example/rules.json'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('订阅操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新所有订阅'));
    await tester.pumpAndSettle();
    expect(find.text('全部订阅更新预览'), findsOneWidget);
    expect(provider.applied, isEmpty);
    await tester.tap(find.text('应用已预览更新'));
    await tester.pumpAndSettle();
    expect(provider.applied, ['发布规则订阅', '第二个订阅']);
    expect(find.text('订阅更新结果'), findsOneWidget);
  });
}

class _FakeRuleSubscriptionProvider extends RuleSubscriptionProvider {
  _FakeRuleSubscriptionProvider()
    : super(
        repository: RuleSubscriptionRepository(
          databaseService: DatabaseService.instance,
        ),
        dio: Dio(),
        bookSourceRepository: BookSourceRepository(
          databaseService: DatabaseService.instance,
        ),
      );

  final List<RuleSubscription> _subscriptions = <RuleSubscription>[];
  int addCalls = 0;
  final requested = <String>[];
  final applied = <String>[];

  @override
  List<RuleSubscription> get subscriptions =>
      List<RuleSubscription>.unmodifiable(_subscriptions);

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  Future<void> loadSubscriptions() async {}

  @override
  Future<int> getMaxOrder() async => _subscriptions.length;

  @override
  List<RuleSubscription> getSubscriptionsByType(RuleSubscriptionType type) {
    return _subscriptions
        .where((subscription) => subscription.typeEnum == type)
        .toList();
  }

  @override
  Future<bool> addSubscription(RuleSubscription subscription) async {
    addCalls++;
    _subscriptions.add(subscription.copyWith(id: 1000 + addCalls));
    notifyListeners();
    return true;
  }

  @override
  Future<List<SubscriptionUpdatePreview>> previewUpdates({
    required CancelToken cancelToken,
    RuleSubscription? subscription,
    bool dueOnly = false,
  }) async {
    final selected = subscription == null ? _subscriptions : [subscription];
    requested.addAll(selected.map((item) => item.name));
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({
                  'bookSourceUrl': options.uri.origin,
                  'bookSourceName': options.uri.host,
                }),
              ),
            );
          },
        ),
      );
    final service = RuleSubscriptionService(
      dio: dio,
      subscriptionRepository: RuleSubscriptionRepository(),
      bookSourceRepository: _EmptyBookRepository(),
    );
    return service.previewUpdates(selected, cancelToken: cancelToken);
  }

  @override
  Future<Map<int, String>> applyUpdates(
    List<SubscriptionUpdatePreview> previews,
  ) async {
    applied.addAll(previews.map((preview) => preview.subscription.name));
    return {};
  }
}

class _EmptyBookRepository extends Fake implements BookSourceRepository {
  @override
  Future<List<BookSource>> getSourcesByUrls(List<String> sourceUrls) async =>
      [];
}
