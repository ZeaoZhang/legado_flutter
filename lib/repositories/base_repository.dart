import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 基础仓储类
/// 提供通用的数据库访问方法
abstract class BaseRepository {
  final DatabaseService databaseService;

  BaseRepository({DatabaseService? databaseService})
    : databaseService = databaseService ?? DatabaseService();

  /// 获取数据库实例
  Future<Database> get database async => await databaseService.database;

  /// 插入数据
  Future<int> insert(
    String table,
    Map<String, dynamic> data, {
    ConflictAlgorithm conflictAlgorithm = ConflictAlgorithm.replace,
  }) async {
    final db = await database;
    return await db.insert(table, data, conflictAlgorithm: conflictAlgorithm);
  }

  /// 批量插入数据
  Future<void> insertBatch(
    String table,
    List<Map<String, dynamic>> dataList,
  ) async {
    final db = await database;
    final batch = db.batch();

    for (final data in dataList) {
      batch.insert(table, data, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    await batch.commit(noResult: true);
  }

  /// 更新数据
  Future<int> update(
    String table,
    Map<String, dynamic> data, {
    required String where,
    required List<dynamic> whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final db = await database;
    return await db.update(
      table,
      data,
      where: where,
      whereArgs: whereArgs,
      conflictAlgorithm: conflictAlgorithm,
    );
  }

  /// 批量更新数据
  ///
  /// [table] 表名
  /// [dataList] 数据列表
  /// [keyColumn] 用于匹配的主键列名
  Future<void> updateBatch(
    String table,
    List<Map<String, dynamic>> dataList,
    String keyColumn,
  ) async {
    final db = await database;
    final batch = db.batch();

    for (final data in dataList) {
      final keyValue = data[keyColumn];
      if (keyValue != null) {
        batch.update(
          table,
          data,
          where: '$keyColumn = ?',
          whereArgs: [keyValue],
        );
      }
    }

    await batch.commit(noResult: true);
  }

  /// 删除数据
  Future<int> delete(
    String table, {
    String? where,
    List<dynamic>? whereArgs,
  }) async {
    final db = await database;
    return await db.delete(table, where: where, whereArgs: whereArgs);
  }

  /// 查询数据
  Future<List<Map<String, dynamic>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<dynamic>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    final db = await database;
    return await db.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  /// 执行原始查询
  Future<List<Map<String, dynamic>>> rawQuery(
    String sql, [
    List<dynamic>? arguments,
  ]) async {
    final db = await database;
    return await db.rawQuery(sql, arguments);
  }

  /// 执行原始SQL
  Future<void> execute(String sql) async {
    final db = await database;
    await db.execute(sql);
  }

  /// 检查记录是否存在
  Future<bool> exists(
    String table, {
    required String where,
    required List<dynamic> whereArgs,
  }) async {
    final db = await database;
    final result = await db.query(
      table,
      where: where,
      whereArgs: whereArgs,
      limit: 1,
    );
    return result.isNotEmpty;
  }

  /// 获取记录数量
  Future<int> count(
    String table, {
    String? where,
    List<dynamic>? whereArgs,
  }) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $table${where != null ? ' WHERE $where' : ''}',
      whereArgs,
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// 清空表
  Future<int> truncate(String table) async {
    return await delete(table);
  }

  /// 事务操作
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) async {
    final db = await database;
    return await db.transaction(action);
  }
}
