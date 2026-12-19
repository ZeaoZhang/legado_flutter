import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// Cookie 数据库 DAO
///
/// 负责 Cookie 的数据库持久化操作
/// 使用 url 作为主键，与 Cookie 模型保持一致
class CookieDao {
  final DatabaseService _dbService;

  CookieDao(this._dbService);

  /// Cookie 表名
  static const String tableName = 'cookies';

  /// 创建 Cookie 表
  ///
  /// 使用 url 作为主键
  static String get createTableSql =>
      '''
    CREATE TABLE IF NOT EXISTS $tableName (
      url TEXT PRIMARY KEY,
      cookie TEXT NOT NULL DEFAULT '',
      updated_at INTEGER NOT NULL DEFAULT 0
    )
  ''';

  /// 插入或更新 Cookie
  Future<void> insert(String url, String cookie) async {
    final db = await _dbService.database;
    await db.insert(tableName, {
      'url': url,
      'cookie': cookie,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 获取指定 URL 的 Cookie
  Future<String?> get(String url) async {
    final db = await _dbService.database;
    final results = await db.query(
      tableName,
      where: 'url = ?',
      whereArgs: [url],
    );

    if (results.isEmpty) return null;
    return results.first['cookie'] as String?;
  }

  /// 获取所有 Cookie
  ///
  /// 返回 url -> cookie 的映射
  Future<Map<String, String>> getAll() async {
    final db = await _dbService.database;
    final results = await db.query(tableName);

    final cookies = <String, String>{};
    for (final row in results) {
      final url = row['url'] as String;
      final cookie = row['cookie'] as String?;
      if (cookie != null) {
        cookies[url] = cookie;
      }
    }

    return cookies;
  }

  /// 删除指定 URL 的 Cookie
  Future<void> delete(String url) async {
    final db = await _dbService.database;
    await db.delete(tableName, where: 'url = ?', whereArgs: [url]);
  }

  /// 清空所有 Cookie
  Future<void> deleteAll() async {
    final db = await _dbService.database;
    await db.delete(tableName);
  }

  /// 获取 Cookie 数量
  Future<int> count() async {
    final db = await _dbService.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $tableName',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// 清理过期 Cookie（可选，定期清理）
  Future<void> cleanExpired() async {
    // 可以在这里添加清理逻辑
    // 但Cookie过期检查在CookieManager层面已处理
  }
}
