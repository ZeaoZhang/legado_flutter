import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// Dictionary rule repository
class DictRuleRepository extends BaseRepository {
  static const String tableName = 'dict_rules';

  /// Constructor
  DictRuleRepository({super.databaseService});

  /// Get all dictionary rules
  Future<List<DictRule>> getAllDictRules({String? orderBy}) async {
    final maps = await query(
      tableName,
      orderBy: orderBy ?? 'sort_number ASC, last_update_time DESC',
    );
    return maps.map((map) => DictRule.fromJson(_convertFromDb(map))).toList();
  }

  /// Get enabled dictionary rules
  Future<List<DictRule>> getEnabledDictRules({String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'enabled = ?',
      whereArgs: [1],
      orderBy: orderBy ?? 'sort_number ASC, last_update_time DESC',
    );
    return maps.map((map) => DictRule.fromJson(_convertFromDb(map))).toList();
  }

  /// Get dictionary rule by name
  Future<DictRule?> getDictRuleByName(String name) async {
    final maps = await query(
      tableName,
      where: 'name = ?',
      whereArgs: [name],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return DictRule.fromJson(_convertFromDb(maps.first));
  }

  /// Search dictionary rules
  Future<List<DictRule>> searchDictRules(String keyword, {int? limit}) async {
    final maps = await query(
      tableName,
      where: 'name LIKE ? OR url_rule LIKE ?',
      whereArgs: ['%$keyword%', '%$keyword%'],
      orderBy: 'sort_number ASC',
      limit: limit,
    );
    return maps.map((map) => DictRule.fromJson(_convertFromDb(map))).toList();
  }

  /// Insert or update dictionary rule
  Future<void> insertOrUpdateDictRule(DictRule rule) async {
    final data = _convertToDb(rule.toJson());
    if (await dictRuleExists(rule.name)) {
      await update(tableName, data, where: 'name = ?', whereArgs: [rule.name]);
    } else {
      await insert(tableName, data);
    }
  }

  /// Batch insert or update dictionary rules
  Future<void> insertOrUpdateDictRules(List<DictRule> rules) async {
    for (final rule in rules) {
      await insertOrUpdateDictRule(rule);
    }
  }

  /// Update dictionary rule
  Future<int> updateDictRule(DictRule rule) async {
    return await update(
      tableName,
      _convertToDb(rule.toJson()),
      where: 'name = ?',
      whereArgs: [rule.name],
    );
  }

  /// Enable/disable dictionary rule
  Future<int> setDictRuleEnabled(String name, bool enabled) async {
    return await update(
      tableName,
      {'enabled': enabled ? 1 : 0},
      where: 'name = ?',
      whereArgs: [name],
    );
  }

  /// Batch enable/disable dictionary rules
  Future<void> setDictRulesEnabled(List<String> names, bool enabled) async {
    if (names.isEmpty) return;

    await transaction((txn) async {
      for (final name in names) {
        await txn.update(
          tableName,
          {'enabled': enabled ? 1 : 0},
          where: 'name = ?',
          whereArgs: [name],
        );
      }
    });
  }

  /// Update dictionary rule sort number
  Future<int> updateDictRuleSortNumber(String name, int sortNumber) async {
    return await update(
      tableName,
      {'sort_number': sortNumber},
      where: 'name = ?',
      whereArgs: [name],
    );
  }

  /// Delete dictionary rule
  Future<int> deleteDictRule(String name) async {
    return await delete(tableName, where: 'name = ?', whereArgs: [name]);
  }

  /// Batch delete dictionary rules
  Future<int> deleteDictRules(List<String> names) async {
    if (names.isEmpty) return 0;

    final placeholders = List.filled(names.length, '?').join(',');
    return await delete(
      tableName,
      where: 'name IN ($placeholders)',
      whereArgs: names,
    );
  }

  /// Clear all dictionary rules
  Future<int> deleteAllDictRules() async {
    return await truncate(tableName);
  }

  /// Get dictionary rule count
  Future<int> getDictRuleCount() async {
    return await count(tableName);
  }

  /// Get enabled dictionary rule count
  Future<int> getEnabledDictRuleCount() async {
    return await count(tableName, where: 'enabled = ?', whereArgs: [1]);
  }

  /// Check if dictionary rule exists
  Future<bool> dictRuleExists(String name) async {
    return await exists(tableName, where: 'name = ?', whereArgs: [name]);
  }

  /// Get dictionary rule statistics
  Future<Map<String, int>> getDictRuleStatistics() async {
    final total = await getDictRuleCount();
    final enabled = await getEnabledDictRuleCount();

    return {'total': total, 'enabled': enabled, 'disabled': total - enabled};
  }

  /// Reorder dictionary rules
  /// Updates sort numbers for a list of rules
  Future<void> reorderDictRules(List<String> orderedNames) async {
    await transaction((txn) async {
      for (int i = 0; i < orderedNames.length; i++) {
        await txn.update(
          tableName,
          {'sort_number': i},
          where: 'name = ?',
          whereArgs: [orderedNames[i]],
        );
      }
    });
  }

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'name': dbMap['name'] ?? '',
      'url_rule': dbMap['url_rule'] ?? dbMap['url'] ?? '',
      'show_rule': dbMap['show_rule'] ?? '',
      'enabled': (dbMap['enabled'] ?? 1) == 1,
      'sort_number': dbMap['sort_number'] ?? 0,
      'last_update_time': dbMap['last_update_time'] ?? 0,
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> ruleMap) {
    return {
      'name': ruleMap['name'] ?? '',
      'url_rule': ruleMap['url_rule'] ?? ruleMap['urlRule'] ?? '',
      'show_rule': ruleMap['show_rule'] ?? ruleMap['showRule'] ?? '',
      'enabled': (ruleMap['enabled'] ?? true) == true ? 1 : 0,
      'sort_number': ruleMap['sort_number'] ?? ruleMap['sortNumber'] ?? 0,
      'last_update_time':
          ruleMap['last_update_time'] ??
          ruleMap['lastUpdateTime'] ??
          DateTime.now().millisecondsSinceEpoch,
    };
  }
}
