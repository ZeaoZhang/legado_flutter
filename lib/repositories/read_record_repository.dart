import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/read_record.dart';
import 'package:legado_ios/models/read_record_show.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 阅读记录仓储类
/// 管理用户的阅读记录数据
class ReadRecordRepository extends BaseRepository {
  static const String tableName = 'read_records';

  /// Constructor
  ReadRecordRepository({super.databaseService});

  // ===== 基础CRUD操作 =====

  /// 获取指定书籍的阅读记录
  Future<ReadRecord?> getReadRecord(String bookUrl) async {
    final maps = await query(
      tableName,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return ReadRecord.fromJson(_convertFromDb(maps.first));
  }

  /// 插入或更新阅读记录
  Future<void> insertOrUpdateReadRecord(ReadRecord record) async {
    final existingRecord = await getReadRecord(record.bookUrl);
    if (existingRecord != null) {
      // Update existing record
      await update(
        tableName,
        _convertToDb(record.toJson()),
        where: 'book_url = ?',
        whereArgs: [record.bookUrl],
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      // Insert new record
      await insert(tableName, _convertToDb(record.toJson()));
    }
  }

  /// 删除阅读记录
  Future<int> deleteReadRecord(String bookUrl) async {
    return await delete(tableName, where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  /// 清空所有阅读记录
  Future<int> clearAllReadRecords() async {
    return await truncate(tableName);
  }

  // ===== 查询操作 =====

  /// 获取所有阅读记录
  Future<List<ReadRecord>> getAllReadRecords() async {
    final maps = await query(tableName, orderBy: 'last_read DESC');
    return maps.map((map) => ReadRecord.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取指定书籍的阅读时长
  Future<int?> getReadTime(String bookUrl) async {
    const sql = 'SELECT read_time FROM $tableName WHERE book_url = ?';
    final result = await rawQuery(sql, [bookUrl]);
    if (result.isEmpty || result.first['read_time'] == null) return null;
    return result.first['read_time'] as int;
  }

  /// 搜索阅读记录并返回 ReadRecordShow 列表
  Future<List<ReadRecordShow>> searchReadRecords(String searchKey) async {
    const sql =
        '''
      SELECT book_name, SUM(read_time) as read_time, MAX(last_read) as last_read
      FROM $tableName
      WHERE book_name LIKE ?
      GROUP BY book_name
      ORDER BY book_name ASC
    ''';
    final maps = await rawQuery(sql, ['%$searchKey%']);

    return maps
        .map(
          (map) => ReadRecordShow(
            bookName: map['book_name'] as String,
            readTime: map['read_time'] as int,
            lastRead: map['last_read'] as int,
          ),
        )
        .toList();
  }

  /// 获取总阅读时长
  Future<int> getTotalReadTime() async {
    const sql = 'SELECT SUM(read_time) as total FROM $tableName';
    final result = await rawQuery(sql);
    if (result.isEmpty || result.first['total'] == null) return 0;
    return result.first['total'] as int;
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'deviceId': dbMap['device_id'],
      'bookName': dbMap['book_name'],
      'readTime': dbMap['read_time'] ?? 0,
      'lastRead': dbMap['last_read'] ?? DateTime.now().millisecondsSinceEpoch,
      'bookUrl': dbMap['book_url'],
      'bookAuthor': dbMap['book_author'],
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> recordMap) {
    return {
      'id': recordMap['id'], // id might be null for new records
      'device_id': recordMap['deviceId'],
      'book_name': recordMap['bookName'],
      'read_time': recordMap['readTime'] ?? 0,
      'last_read':
          recordMap['lastRead'] ?? DateTime.now().millisecondsSinceEpoch,
      'book_url': recordMap['bookUrl'],
      'book_author': recordMap['bookAuthor'],
    };
  }
}
