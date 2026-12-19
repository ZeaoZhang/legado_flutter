import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/subscription/rule_subscription_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/notification_service.dart';

/// 订阅自动更新服务
///
/// 负责在后台定期检查和更新订阅源
class SubscriptionAutoUpdateService {
  final RuleSubscriptionService _subscriptionService;
  final RuleSubscriptionRepository _subscriptionRepository;
  Timer? _timer;
  bool _isRunning = false;
  int? _checkInterval;

  SubscriptionAutoUpdateService({
    required Dio dio,
    required RuleSubscriptionRepository subscriptionRepository,
    required BookSourceRepository bookSourceRepository,
  }) : _subscriptionRepository = subscriptionRepository,
       _subscriptionService = RuleSubscriptionService(
         dio: dio,
         subscriptionRepository: subscriptionRepository,
         bookSourceRepository: bookSourceRepository,
       );

  /// 启动自动更新服务
  ///
  /// [checkInterval] 检查间隔(分钟), 默认60分钟
  void start({int checkInterval = 60}) {
    final interval = checkInterval < 1 ? 60 : checkInterval;
    if (_isRunning) {
      if (_checkInterval == interval) return;
      _timer?.cancel();
      _checkInterval = interval;
      _timer = Timer.periodic(
        Duration(minutes: interval),
        (_) => _checkAndUpdate(),
      );
      AppLogger.instance.info(
        'Updated subscription auto update interval to ${interval}min',
      );
      return;
    }

    _isRunning = true;
    _checkInterval = interval;
    AppLogger.instance.info(
      'Starting subscription auto update service (interval: ${interval}min)',
    );

    // 立即执行一次检查
    _checkAndUpdate();

    // 定期检查
    _timer = Timer.periodic(
      Duration(minutes: interval),
      (_) => _checkAndUpdate(),
    );
  }

  /// 停止自动更新服务
  void stop() {
    if (!_isRunning) return;

    _timer?.cancel();
    _timer = null;
    _isRunning = false;
    _checkInterval = null;
    AppLogger.instance.info('Stopped subscription auto update service');
  }

  /// 检查并更新到期订阅
  Future<void> _checkAndUpdate() async {
    if (!_isRunning) return;

    try {
      AppLogger.instance.info('Checking for due subscriptions...');

      final dueSubscriptions = await _subscriptionRepository
          .getSubscriptionsNeedingUpdate();

      if (dueSubscriptions.isEmpty) {
        AppLogger.instance.info('No subscriptions need updating');
        return;
      }

      AppLogger.instance.info(
        'Found ${dueSubscriptions.length} subscriptions to update',
      );

      final results = await _subscriptionService.updateSubscriptions(
        dueSubscriptions,
        replaceExisting: true,
      );

      final successCount = results.values.where((v) => v >= 0).length;
      final failCount = results.length - successCount;

      AppLogger.instance.info(
        'Auto update completed: $successCount succeeded, $failCount failed',
      );

      // 发送通知 (可选)
      if (successCount > 0) {
        _sendUpdateNotification(successCount, failCount);
      }
    } catch (e) {
      AppLogger.instance.error('Error during auto update', e);
    }
  }

  /// 发送更新通知
  void _sendUpdateNotification(int successCount, int failCount) {
    final notificationService = NotificationService();

    String title;
    String body;

    if (failCount == 0) {
      title = '订阅更新完成';
      body = '成功更新 $successCount 个订阅';
    } else {
      title = '订阅更新完成';
      body = '成功: $successCount, 失败: $failCount';
    }

    notificationService.showNotification(
      id: DateTime.now().millisecondsSinceEpoch % 100000,
      title: title,
      body: body,
      payload: 'subscription_update',
    );

    if (kDebugMode) {
      AppLogger.instance.debug('📢 $title: $body');
    }
  }

  /// 服务是否正在运行
  bool get isRunning => _isRunning;

  /// 当前定时检查间隔（分钟）；未运行时为 null。
  int? get checkIntervalMinutes => _checkInterval;

  /// 释放资源
  void dispose() {
    stop();
  }
}
