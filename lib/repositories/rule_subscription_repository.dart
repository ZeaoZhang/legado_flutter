import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:sqflite/sqflite.dart';

/// 规则订阅仓储类
///
/// 管理规则订阅的数据访问，支持订阅源的CRUD操作
class RuleSubscriptionRepository extends BaseRepository {
  static const String tableName = 'rule_subscriptions';

  /// Constructor
  RuleSubscriptionRepository({super.databaseService});

  /// 获取所有订阅
  Future<List<RuleSubscription>> getAllSubscriptions({String? orderBy}) async {
    final maps = await query(tableName, orderBy: orderBy ?? 'custom_order ASC');
    return maps.map((map) => RuleSubscription.fromJson(map)).toList();
  }

  /// 根据类型获取订阅
  Future<List<RuleSubscription>> getSubscriptionsByType(
    int type, {
    String? orderBy,
  }) async {
    final maps = await query(
      tableName,
      where: 'type = ?',
      whereArgs: [type],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps.map((map) => RuleSubscription.fromJson(map)).toList();
  }

  /// 根据URL获取订阅
  Future<RuleSubscription?> getSubscriptionByUrl(String url) async {
    final maps = await query(
      tableName,
      where: 'url = ?',
      whereArgs: [url],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RuleSubscription.fromJson(maps.first);
  }

  /// 根据ID获取订阅
  Future<RuleSubscription?> getSubscriptionById(int id) async {
    final maps = await query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RuleSubscription.fromJson(maps.first);
  }

  /// Check the subscription generation and update its sources and metadata in
  /// one transaction. Settings edited locally are left intact.
  Future<bool> commitRefresh(
    RuleSubscription expected, {
    required bool automatic,
    required Future<void> Function(Transaction) writeSources,
    required String? version,
    required int ruleCount,
  }) => transaction((txn) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final (where, args) = _refreshMatch(expected, automatic: automatic);
    final updated = await txn.update(
      tableName,
      {
        'status': 0,
        'last_error': null,
        'last_update': now > expected.lastUpdate
            ? now
            : expected.lastUpdate + 1,
        'version': ?version,
        'rule_count': ruleCount,
      },
      where: where,
      whereArgs: args,
    );
    if (updated == 0) return false;
    await writeSources(txn);
    return true;
  });

  Future<bool> recordAutomaticRefreshFailure(
    RuleSubscription expected,
    String error,
  ) async {
    final (where, args) = _refreshMatch(expected, automatic: true);
    final updated = await update(
      tableName,
      {'status': 2, 'last_error': error},
      where: where,
      whereArgs: args,
    );
    return updated != 0;
  }

  static (String, List<Object>) _refreshMatch(
    RuleSubscription expected, {
    required bool automatic,
  }) => (
    'id = ? AND url = ? AND type = ? AND last_update = ?'
        '${automatic ? ' AND auto_update = ?' : ''}',
    [
      expected.id,
      expected.url,
      expected.type,
      expected.lastUpdate,
      if (automatic) expected.autoUpdate ? 1 : 0,
    ],
  );

  /// 获取需要更新的订阅列表
  Future<List<RuleSubscription>> getSubscriptionsNeedingUpdate() async {
    final all = await getAllSubscriptions();
    return all.where((sub) => sub.needsUpdate).toList();
  }

  /// 获取启用自动更新的订阅
  Future<List<RuleSubscription>> getAutoUpdateSubscriptions() async {
    final maps = await query(
      tableName,
      where: 'auto_update = ?',
      whereArgs: [1],
      orderBy: 'custom_order ASC',
    );
    return maps.map((map) => RuleSubscription.fromJson(map)).toList();
  }

  /// 插入或更新订阅
  Future<void> insertOrUpdateSubscription(RuleSubscription subscription) async {
    await insert(tableName, subscription.toJson());
  }

  /// 批量插入或更新订阅
  Future<void> insertOrUpdateSubscriptions(
    List<RuleSubscription> subscriptions,
  ) async {
    await insertBatch(
      tableName,
      subscriptions.map((sub) => sub.toJson()).toList(),
    );
  }

  /// 更新订阅
  Future<int> updateSubscription(RuleSubscription subscription) async {
    return await update(
      tableName,
      subscription.toJson(),
      where: 'id = ?',
      whereArgs: [subscription.id],
    );
  }

  /// 更新订阅状态
  Future<int> updateSubscriptionStatus(
    int id,
    int status, {
    String? error,
  }) async {
    final data = {'status': status, 'last_error': error};
    return await update(tableName, data, where: 'id = ?', whereArgs: [id]);
  }

  /// 更新订阅信息 (更新时间、版本、规则数)
  Future<int> updateSubscriptionInfo(
    int id, {
    int? lastUpdate,
    String? version,
    int? ruleCount,
  }) async {
    final data = {
      'last_update': ?lastUpdate,
      'version': ?version,
      'rule_count': ?ruleCount,
    };
    return await update(tableName, data, where: 'id = ?', whereArgs: [id]);
  }

  /// 启用/禁用自动更新
  Future<int> setAutoUpdate(int id, bool enabled) async {
    return await update(
      tableName,
      {'auto_update': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 更新订阅间隔
  Future<int> updateUpdateInterval(int id, int hours) async {
    return await update(
      tableName,
      {'update_interval': hours},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 删除订阅
  Future<int> deleteSubscription(int id) async {
    return await delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  /// 批量删除订阅
  Future<int> deleteSubscriptions(List<int> ids) async {
    if (ids.isEmpty) return 0;

    final placeholders = List.filled(ids.length, '?').join(',');
    return await delete(
      tableName,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// 删除指定类型的所有订阅
  Future<int> deleteSubscriptionsByType(int type) async {
    return await delete(tableName, where: 'type = ?', whereArgs: [type]);
  }

  /// 清空所有订阅
  Future<int> deleteAllSubscriptions() async {
    return await truncate(tableName);
  }

  /// 获取订阅数量
  Future<int> getSubscriptionCount() async {
    return await count(tableName);
  }

  /// 获取指定类型的订阅数量
  Future<int> getSubscriptionCountByType(int type) async {
    return await count(tableName, where: 'type = ?', whereArgs: [type]);
  }

  /// 检查订阅是否存在 (通过URL)
  Future<bool> subscriptionExists(String url) async {
    return await exists(tableName, where: 'url = ?', whereArgs: [url]);
  }

  /// 更新订阅排序
  Future<void> updateSubscriptionOrders(
    List<RuleSubscription> subscriptions,
  ) async {
    await transaction((txn) async {
      for (int i = 0; i < subscriptions.length; i++) {
        final subscription = subscriptions[i];
        await txn.update(
          tableName,
          {'custom_order': i + 1},
          where: 'id = ?',
          whereArgs: [subscription.id],
        );
      }
    });
  }

  /// 获取最大排序号
  Future<int> getMaxOrder() async {
    final result = await rawQuery(
      'SELECT MAX(custom_order) as max_order FROM $tableName',
    );
    if (result.isEmpty) return 0;
    return (result.first['max_order'] as int?) ?? 0;
  }

  /// 获取订阅统计信息
  Future<Map<String, dynamic>> getSubscriptionStatistics() async {
    final total = await getSubscriptionCount();

    final typeCountResult = await rawQuery('''
      SELECT type, COUNT(*) as count
      FROM $tableName
      GROUP BY type
    ''');

    final typeCount = <int, int>{};
    for (final row in typeCountResult) {
      final type = row['type'] as int;
      final count = row['count'] as int;
      typeCount[type] = count;
    }

    final autoUpdateCount = await count(
      tableName,
      where: 'auto_update = ?',
      whereArgs: [1],
    );

    return {
      'total': total,
      'auto_update': autoUpdateCount,
      'book_source': typeCount[0] ?? 0,
      'rss_source': typeCount[1] ?? 0,
      'replace_rule': typeCount[2] ?? 0,
      'http_tts': typeCount[3] ?? 0,
      'theme': typeCount[4] ?? 0,
    };
  }
}
