import 'package:legado_ios/models/keyboard_assist.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 键盘辅助仓储类
/// 管理键盘辅助功能数据
class KeyboardAssistRepository extends BaseRepository {
  static const String tableName = 'keyboard_assists';

  /// Constructor
  KeyboardAssistRepository({super.databaseService});

  // ===== 基础CRUD操作 =====

  /// 根据ID获取键盘辅助
  Future<KeyboardAssist?> getKeyboardAssistById(int id) async {
    final maps = await query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return KeyboardAssist.fromJson(_convertFromDb(maps.first));
  }

  /// 插入键盘辅助
  Future<void> insertKeyboardAssist(KeyboardAssist assist) async {
    await insert(tableName, _convertToDb(assist.toJson()));
  }

  /// 更新键盘辅助
  Future<int> updateKeyboardAssist(KeyboardAssist assist) async {
    return await update(
      tableName,
      _convertToDb(assist.toJson()),
      where: 'id = ?',
      whereArgs: [assist.id],
    );
  }

  /// 插入或更新键盘辅助
  Future<void> insertOrUpdateKeyboardAssist(KeyboardAssist assist) async {
    final exists = await getKeyboardAssistById(assist.id);
    if (exists != null) {
      await updateKeyboardAssist(assist);
    } else {
      await insertKeyboardAssist(assist);
    }
  }

  /// 删除键盘辅助
  Future<int> deleteKeyboardAssist(int id) async {
    return await delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  // ===== 查询操作 =====

  /// 获取所有键盘辅助
  Future<List<KeyboardAssist>> getAllKeyboardAssists() async {
    final maps = await query(tableName, orderBy: 'serial_number ASC');
    return maps
        .map((map) => KeyboardAssist.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 按类型获取键盘辅助
  Future<List<KeyboardAssist>> getKeyboardAssistsByType(String type) async {
    final maps = await query(
      tableName,
      where: 'type = ?',
      whereArgs: [type],
      orderBy: 'serial_number ASC',
    );

    return maps
        .map((map) => KeyboardAssist.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 按键值搜索键盘辅助
  Future<List<KeyboardAssist>> searchKeyboardAssists(String query) async {
    final maps = await this.query(
      tableName,
      where: 'key LIKE ? OR value LIKE ?',
      whereArgs: ['%$query%', '%$query%'],
      orderBy: 'serial_number ASC',
    );

    return maps
        .map((map) => KeyboardAssist.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 按键值获取键盘辅助
  Future<KeyboardAssist?> getKeyboardAssistByKey(
    String type,
    String key,
  ) async {
    final maps = await query(
      tableName,
      where: 'type = ? AND key = ?',
      whereArgs: [type, key],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return KeyboardAssist.fromJson(_convertFromDb(maps.first));
  }

  /// 获取所有类型
  Future<List<String>> getAllTypes() async {
    final maps = await rawQuery(
      'SELECT DISTINCT type FROM $tableName ORDER BY type',
    );

    return maps.map((map) => map['type'] as String).toList();
  }

  // ===== 统计操作 =====

  /// 获取键盘辅助总数
  Future<int> getKeyboardAssistCount() async {
    return await count(tableName);
  }

  /// 获取指定类型的键盘辅助数量
  Future<int> getKeyboardAssistCountByType(String type) async {
    return await count(tableName, where: 'type = ?', whereArgs: [type]);
  }

  /// 获取键盘辅助统计信息
  Future<Map<String, dynamic>> getKeyboardAssistStatistics() async {
    final totalCount = await getKeyboardAssistCount();
    final types = await getAllTypes();

    final typeStats = <Map<String, dynamic>>[];
    for (final type in types) {
      final count = await getKeyboardAssistCountByType(type);
      typeStats.add({'type': type, 'count': count});
    }

    return {
      'total_count': totalCount,
      'type_count': types.length,
      'types': typeStats,
    };
  }

  // ===== 批量操作 =====

  /// 批量插入键盘辅助
  Future<void> insertKeyboardAssists(List<KeyboardAssist> assists) async {
    await insertBatch(
      tableName,
      assists.map((assist) => _convertToDb(assist.toJson())).toList(),
    );
  }

  /// 批量删除键盘辅助
  Future<int> deleteKeyboardAssists(List<int> ids) async {
    if (ids.isEmpty) return 0;

    final placeholders = List.filled(ids.length, '?').join(',');
    return await delete(
      tableName,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// 删除指定类型的所有键盘辅助
  Future<int> deleteKeyboardAssistsByType(String type) async {
    return await delete(tableName, where: 'type = ?', whereArgs: [type]);
  }

  /// 清空所有键盘辅助
  Future<int> clearAllKeyboardAssists() async {
    return await truncate(tableName);
  }

  // ===== 序号操作 =====

  /// 更新序号
  Future<int> updateSerialNumber(int id, int newSerialNumber) async {
    return await update(
      tableName,
      {'serial_number': newSerialNumber},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 批量更新序号
  Future<void> reorderKeyboardAssists(List<KeyboardAssist> assists) async {
    for (int i = 0; i < assists.length; i++) {
      await updateSerialNumber(assists[i].id, i);
    }
  }

  /// 获取类型中的最大序号
  Future<int> getMaxSerialNumber(String type) async {
    final maps = await query(
      tableName,
      columns: ['MAX(serial_number) as max_serial'],
      where: 'type = ?',
      whereArgs: [type],
      limit: 1,
    );

    if (maps.isEmpty || maps.first['max_serial'] == null) return 0;
    return maps.first['max_serial'] as int;
  }

  /// 获取下一个序号
  Future<int> getNextSerialNumber(String type) async {
    final maxSerial = await getMaxSerialNumber(type);
    return maxSerial + 1;
  }

  // ===== 排序操作 =====

  /// 按序号排序获取键盘辅助
  Future<List<KeyboardAssist>> getKeyboardAssistsSortedBySerial({
    bool ascending = true,
  }) async {
    final maps = await query(
      tableName,
      orderBy: 'serial_number ${ascending ? 'ASC' : 'DESC'}',
    );

    return maps
        .map((map) => KeyboardAssist.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 按类型和序号排序获取键盘辅助
  Future<List<KeyboardAssist>> getKeyboardAssistsByTypeAndSerial(
    String type, {
    bool ascending = true,
  }) async {
    final maps = await query(
      tableName,
      where: 'type = ?',
      whereArgs: [type],
      orderBy: 'serial_number ${ascending ? 'ASC' : 'DESC'}',
    );

    return maps
        .map((map) => KeyboardAssist.fromJson(_convertFromDb(map)))
        .toList();
  }

  // ===== 验证操作 =====

  /// 检查键值是否已存在
  Future<bool> isKeyExists(String type, String key, {int? excludeId}) async {
    final where = excludeId != null
        ? 'type = ? AND key = ? AND id != ?'
        : 'type = ? AND key = ?';
    final whereArgs = excludeId != null ? [type, key, excludeId] : [type, key];

    return await exists(tableName, where: where, whereArgs: whereArgs);
  }

  // ===== 导出导入 =====

  /// 导出键盘辅助为JSON
  Future<List<Map<String, dynamic>>> exportKeyboardAssists() async {
    final assists = await getAllKeyboardAssists();
    return assists.map((assist) => assist.toJson()).toList();
  }

  /// 导出指定类型的键盘辅助为JSON
  Future<List<Map<String, dynamic>>> exportKeyboardAssistsByType(
    String type,
  ) async {
    final assists = await getKeyboardAssistsByType(type);
    return assists.map((assist) => assist.toJson()).toList();
  }

  /// 从JSON导入键盘辅助
  Future<void> importKeyboardAssists(
    List<Map<String, dynamic>> assistsJson, {
    bool replace = false,
  }) async {
    if (replace) {
      await clearAllKeyboardAssists();
    }

    final assists = assistsJson
        .map((json) => KeyboardAssist.fromJson(json))
        .toList();
    await insertKeyboardAssists(assists);
  }

  // ===== 预设数据操作 =====

  /// 初始化默认键盘辅助数据
  Future<void> initializeDefaultKeyboardAssists() async {
    final count = await getKeyboardAssistCount();
    if (count > 0) return; // 已有数据，不需要初始化

    final defaultAssists = [
      KeyboardAssist.create(
        type: 'url',
        key: 'http://',
        value: 'HTTP协议',
        serialNumber: 1,
      ),
      KeyboardAssist.create(
        type: 'url',
        key: 'https://',
        value: 'HTTPS协议',
        serialNumber: 2,
      ),
      KeyboardAssist.create(
        type: 'rule',
        key: '@css:',
        value: 'CSS选择器',
        serialNumber: 1,
      ),
      KeyboardAssist.create(
        type: 'rule',
        key: '@xpath:',
        value: 'XPath选择器',
        serialNumber: 2,
      ),
      KeyboardAssist.create(
        type: 'rule',
        key: '@json:',
        value: 'JSON选择器',
        serialNumber: 3,
      ),
    ];

    await insertKeyboardAssists(defaultAssists);
  }

  /// 重置为默认键盘辅助数据
  Future<void> resetToDefaultKeyboardAssists() async {
    await clearAllKeyboardAssists();
    await initializeDefaultKeyboardAssists();
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'type': dbMap['type'] ?? '',
      'key': dbMap['key'] ?? '',
      'value': dbMap['value'] ?? '',
      'serial_number': dbMap['serial_no'] ?? 0,
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> assistMap) {
    return {
      'id': assistMap['id'],
      'type': assistMap['type'] ?? '',
      'key': assistMap['key'] ?? '',
      'value': assistMap['value'] ?? '',
      'serial_no': assistMap['serial_number'] ?? 0,
    };
  }
}
