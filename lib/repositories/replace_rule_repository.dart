import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// Replace rule repository
/// Manages replacement rules for content filtering
class ReplaceRuleRepository extends BaseRepository {
  static ReplaceRuleRepository? _instance;

  static ReplaceRuleRepository get instance {
    _instance ??= ReplaceRuleRepository._();
    return _instance!;
  }

  ReplaceRuleRepository._() : super(databaseService: DatabaseService.instance);

  static const String tableName = 'replace_rules';

  /// Get all replace rules
  Future<List<ReplaceRule>> getAllRules({String? orderBy}) async {
    final maps = await query(tableName, orderBy: orderBy ?? 'sort_order ASC');
    return maps
        .map((map) => ReplaceRule.fromJson(_convertFromDb(map)))
        .toList();
  }

  Future<List<ReplaceRule>> getAllReplaceRules({String? orderBy}) async {
    return getAllRules(orderBy: orderBy);
  }

  /// Get enabled replace rules
  Future<List<ReplaceRule>> getEnabledRules({String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'is_enabled = ?',
      whereArgs: [1],
      orderBy: orderBy ?? 'sort_order ASC',
    );
    return maps
        .map((map) => ReplaceRule.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Get disabled replace rules
  Future<List<ReplaceRule>> getDisabledRules({String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'is_enabled = ?',
      whereArgs: [0],
      orderBy: orderBy ?? 'sort_order ASC',
    );
    return maps
        .map((map) => ReplaceRule.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Get rule by ID
  Future<ReplaceRule?> getRuleById(int id) async {
    final maps = await query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return ReplaceRule.fromJson(_convertFromDb(maps.first));
  }

  /// Get rules by group
  Future<List<ReplaceRule>> getRulesByGroup(
    String group, {
    String? orderBy,
  }) async {
    final maps = await query(
      tableName,
      where:
          '"group" = ? OR "group" LIKE ? OR "group" LIKE ? OR "group" LIKE ?',
      whereArgs: [group, '$group,%', '%,$group', '%,$group,%'],
      orderBy: orderBy ?? 'sort_order ASC',
    );
    return maps
        .map((map) => ReplaceRule.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Search rules by name or pattern
  Future<List<ReplaceRule>> searchRules(
    String keyword, {
    String? orderBy,
  }) async {
    final maps = await query(
      tableName,
      where: 'name LIKE ? OR pattern LIKE ? OR replacement LIKE ?',
      whereArgs: ['%$keyword%', '%$keyword%', '%$keyword%'],
      orderBy: orderBy ?? 'sort_order ASC',
    );
    return maps
        .map((map) => ReplaceRule.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Get all groups
  Future<List<String>> getAllGroups() async {
    final maps = await rawQuery(
      'SELECT DISTINCT "group" FROM $tableName WHERE TRIM("group") != \'\'',
    );

    final groupSet = <String>{};
    for (final map in maps) {
      final groupStr = map['group'] as String?;
      if (groupStr != null && groupStr.isNotEmpty) {
        final groups = groupStr
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty);
        groupSet.addAll(groups);
      }
    }

    return groupSet.toList()..sort();
  }

  /// Insert or update rule
  Future<void> insertOrUpdateRule(ReplaceRule rule) async {
    await insert(tableName, _convertToDb(rule.toJson()));
  }

  /// Batch insert or update rules
  Future<void> insertOrUpdateRules(List<ReplaceRule> rules) async {
    await insertBatch(
      tableName,
      rules.map((rule) => _convertToDb(rule.toJson())).toList(),
    );
  }

  /// Update rule
  Future<int> updateRule(ReplaceRule rule) async {
    return await update(
      tableName,
      _convertToDb(rule.toJson()),
      where: 'id = ?',
      whereArgs: [rule.id],
    );
  }

  /// Enable/disable rule
  Future<int> setRuleEnabled(int id, bool enabled) async {
    return await update(
      tableName,
      {'is_enabled': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Batch enable/disable rules
  Future<void> setRulesEnabled(List<int> ids, bool enabled) async {
    if (ids.isEmpty) return;

    await transaction((txn) async {
      for (final id in ids) {
        await txn.update(
          tableName,
          {'is_enabled': enabled ? 1 : 0},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
  }

  /// Update rule order
  Future<int> updateRuleOrder(int id, int order) async {
    return await update(
      tableName,
      {'sort_order': order},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Delete rule
  Future<int> deleteRule(int id) async {
    return await delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  /// Batch delete rules
  Future<int> deleteRules(List<int> ids) async {
    if (ids.isEmpty) return 0;

    final placeholders = List.filled(ids.length, '?').join(',');
    return await delete(
      tableName,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// Delete rules by group
  Future<int> deleteRulesByGroup(String group) async {
    return await delete(
      tableName,
      where:
          '"group" = ? OR "group" LIKE ? OR "group" LIKE ? OR "group" LIKE ?',
      whereArgs: [group, '$group,%', '%,$group', '%,$group,%'],
    );
  }

  /// Clear all rules
  Future<int> deleteAllRules() async {
    return await truncate(tableName);
  }

  /// Check if rule exists
  Future<bool> ruleExists(int id) async {
    return await exists(tableName, where: 'id = ?', whereArgs: [id]);
  }

  /// Get rule count
  Future<int> getRuleCount() async {
    return await count(tableName);
  }

  /// Get enabled rule count
  Future<int> getEnabledRuleCount() async {
    return await count(tableName, where: 'is_enabled = ?', whereArgs: [1]);
  }

  /// Get rule statistics
  Future<Map<String, int>> getRuleStatistics() async {
    final total = await getRuleCount();
    final enabled = await getEnabledRuleCount();

    final regexCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE is_regex = 1
    ''');

    final scopeTitleCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE scope_title = 1
    ''');

    final scopeContentCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE scope_content = 1
    ''');

    return {
      'total': total,
      'enabled': enabled,
      'disabled': total - enabled,
      'regex': (regexCountResult.first['count'] as int?) ?? 0,
      'scope_title': (scopeTitleCountResult.first['count'] as int?) ?? 0,
      'scope_content': (scopeContentCountResult.first['count'] as int?) ?? 0,
    };
  }

  /// Convert from database format
  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'name': dbMap['name'] ?? '',
      'group': dbMap['group'],
      'pattern': dbMap['pattern'] ?? '',
      'replacement': dbMap['replacement'] ?? '',
      'scope': dbMap['scope'],
      'scope_title': (dbMap['scope_title'] ?? 0) == 1,
      'scope_content': (dbMap['scope_content'] ?? 1) == 1,
      'exclude_scope': dbMap['exclude_scope'],
      'is_enabled': (dbMap['is_enabled'] ?? 1) == 1,
      'is_regex': (dbMap['is_regex'] ?? 1) == 1,
      'timeout_millisecond': dbMap['timeout'] ?? 3000,
      'order': dbMap['sort_order'] ?? 0,
    };
  }

  /// Convert to database format
  Map<String, dynamic> _convertToDb(Map<String, dynamic> ruleMap) {
    return {
      if (ruleMap['id'] != null) 'id': ruleMap['id'],
      'name': ruleMap['name'] ?? '',
      'group': ruleMap['group'] ?? ruleMap['ruleGroup'],
      'pattern': ruleMap['pattern'] ?? '',
      'replacement': ruleMap['replacement'] ?? '',
      'scope': ruleMap['scope'],
      'scope_title':
          (ruleMap['scope_title'] == true || ruleMap['scopeTitle'] == true)
          ? 1
          : 0,
      'scope_content':
          (ruleMap['scope_content'] == true || ruleMap['scopeContent'] == true)
          ? 1
          : 0,
      'exclude_scope': ruleMap['exclude_scope'] ?? ruleMap['excludeScope'],
      'is_enabled':
          (ruleMap['is_enabled'] == true || ruleMap['isEnabled'] == true)
          ? 1
          : 0,
      'is_regex': (ruleMap['is_regex'] == true || ruleMap['isRegex'] == true)
          ? 1
          : 0,
      'timeout':
          ruleMap['timeout_millisecond'] ??
          ruleMap['timeout'] ??
          ruleMap['timeoutMillisecond'] ??
          3000,
      'sort_order': ruleMap['order'] ?? ruleMap['sortOrder'] ?? 0,
      'time': ruleMap['time'] ?? DateTime.now().millisecondsSinceEpoch,
    };
  }
}
