import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/subscription/rule_subscription_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 规则订阅Provider
///
/// 管理规则订阅的状态和业务逻辑
class RuleSubscriptionProvider with ChangeNotifier {
  final RuleSubscriptionRepository _repository;
  final RuleSubscriptionService _service;

  List<RuleSubscription> _subscriptions = [];
  bool _isLoading = false;
  String? _error;
  Map<int, String> _changeSummaries = {};

  RuleSubscriptionProvider({
    required RuleSubscriptionRepository repository,
    required Dio dio,
    required BookSourceRepository bookSourceRepository,
  }) : _repository = repository,
       _service = RuleSubscriptionService(
         dio: dio,
         subscriptionRepository: repository,
         bookSourceRepository: bookSourceRepository,
       );

  // Getters
  List<RuleSubscription> get subscriptions => _subscriptions;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? changeSummary(int id) => _changeSummaries[id];

  /// 按类型筛选订阅
  List<RuleSubscription> getSubscriptionsByType(RuleSubscriptionType type) {
    return _subscriptions.where((sub) => sub.typeEnum == type).toList();
  }

  /// 获取自动更新订阅数量
  int get autoUpdateCount {
    return _subscriptions.where((sub) => sub.autoUpdate).length;
  }

  /// 加载所有订阅
  Future<void> loadSubscriptions() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _subscriptions = await _repository.getAllSubscriptions();
      _changeSummaries = await _service.getSummaries(_subscriptions);
      AppLogger.instance.info('Loaded ${_subscriptions.length} subscriptions');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to load subscriptions', e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 验证订阅类型是否可添加
  ///
  /// 仅允许已实现的订阅类型（书源、RSS）
  /// 未实现的类型（替换规则、HTTP TTS、主题）将被阻止
  bool canAddType(RuleSubscriptionType type) {
    return RuleSubscription.isTypeImplemented(type);
  }

  /// 添加订阅
  Future<bool> addSubscription(RuleSubscription subscription) async {
    try {
      // 检查类型是否已实现
      if (!canAddType(subscription.typeEnum)) {
        _error = '该订阅类型暂未开放';
        notifyListeners();
        return false;
      }

      // 检查URL是否已存在
      final exists = await _repository.subscriptionExists(subscription.url);
      if (exists) {
        _error = '订阅URL已存在';
        notifyListeners();
        return false;
      }

      await _repository.insertOrUpdateSubscription(subscription);
      await loadSubscriptions();
      AppLogger.instance.info('Added subscription: ${subscription.name}');
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to add subscription', e);
      notifyListeners();
      return false;
    }
  }

  /// 更新订阅
  Future<bool> updateSubscription(RuleSubscription subscription) async {
    try {
      await _repository.updateSubscription(subscription);
      await loadSubscriptions();
      AppLogger.instance.info('Updated subscription: ${subscription.name}');
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to update subscription', e);
      notifyListeners();
      return false;
    }
  }

  /// 删除订阅
  Future<bool> deleteSubscription(int id) async {
    try {
      await _repository.deleteSubscription(id);
      await _service.removeSummary(id);
      await loadSubscriptions();
      AppLogger.instance.info('Deleted subscription: $id');
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to delete subscription', e);
      notifyListeners();
      return false;
    }
  }

  /// 启用/禁用自动更新
  Future<void> setAutoUpdate(int id, bool enabled) async {
    try {
      await _repository.setAutoUpdate(id, enabled);
      await loadSubscriptions();
      AppLogger.instance.info('Set auto update for subscription $id: $enabled');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to set auto update', e);
      notifyListeners();
    }
  }

  Future<List<SubscriptionUpdatePreview>> previewUpdates({
    required CancelToken cancelToken,
    RuleSubscription? subscription,
    bool dueOnly = false,
  }) async {
    final subscriptions = subscription != null
        ? [subscription]
        : dueOnly
        ? await _repository.getSubscriptionsNeedingUpdate()
        : await _repository.getAllSubscriptions();
    return _service.previewUpdates(subscriptions, cancelToken: cancelToken);
  }

  Future<Map<int, String>> applyUpdates(
    List<SubscriptionUpdatePreview> previews,
  ) async {
    final failures = <int, String>{};
    for (final preview in previews) {
      if (preview.error != null) continue;
      try {
        await _service.applyPreview(preview);
      } catch (error) {
        failures[preview.subscription.id] = error.toString();
        AppLogger.instance.error('Failed to apply subscription update', error);
      }
    }
    await loadSubscriptions();
    return failures;
  }

  /// 验证订阅URL
  Future<bool> validateUrl(String url) async {
    try {
      return await _service.validateSubscriptionUrl(url);
    } catch (e) {
      AppLogger.instance.error('URL validation failed', e);
      return false;
    }
  }

  /// 更新订阅排序
  Future<void> reorderSubscriptions(List<RuleSubscription> newOrder) async {
    try {
      await _repository.updateSubscriptionOrders(newOrder);
      await loadSubscriptions();
      AppLogger.instance.info('Reordered subscriptions');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to reorder subscriptions', e);
      notifyListeners();
    }
  }

  /// 获取订阅统计信息
  Future<Map<String, dynamic>> getStatistics() async {
    try {
      return await _repository.getSubscriptionStatistics();
    } catch (e) {
      AppLogger.instance.error('Failed to get subscription statistics', e);
      return {};
    }
  }

  /// 清除错误信息
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// 获取最大排序号
  Future<int> getMaxOrder() async {
    return await _repository.getMaxOrder();
  }

  /// 清空所有订阅
  ///
  /// 删除所有订阅记录，通常需要用户二次确认
  /// 返回删除的订阅数量
  Future<int> clearAllSubscriptions() async {
    try {
      final count = await _repository.getSubscriptionCount();

      if (count == 0) {
        return 0;
      }

      await _repository.deleteAllSubscriptions();
      for (final subscription in _subscriptions) {
        await _service.removeSummary(subscription.id);
      }
      await loadSubscriptions();

      AppLogger.instance.info('Cleared all subscriptions: $count items');
      return count;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('Failed to clear all subscriptions', e);
      notifyListeners();
      rethrow;
    }
  }
}
