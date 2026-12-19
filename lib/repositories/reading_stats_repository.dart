import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 阅读统计仓储类
/// 管理书籍的阅读统计数据
class ReadingStatsRepository extends BaseRepository {
  static const String tableName = 'reading_stats';

  /// Constructor
  ReadingStatsRepository({super.databaseService});

  /// Convert from database format (snake_case) to model format (camelCase)
  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'bookUrl': dbMap['book_url'],
      'totalReadTime': dbMap['total_read_time'] ?? 0,
      'todayReadTime': dbMap['today_read_time'] ?? 0,
      'lastReadDate': dbMap['last_read_date'],
      'readSpeed': dbMap['read_speed'] ?? 0,
      'readChapters': dbMap['read_chapters'] ?? 0,
    };
  }

  /// Convert from model format (camelCase) to database format (snake_case)
  Map<String, dynamic> _convertToDb(Map<String, dynamic> modelMap) {
    return {
      'book_url': modelMap['bookUrl'],
      'total_read_time': modelMap['totalReadTime'] ?? 0,
      'today_read_time': modelMap['todayReadTime'] ?? 0,
      'last_read_date': modelMap['lastReadDate'],
      'read_speed': modelMap['readSpeed'] ?? 0,
      'read_chapters': modelMap['readChapters'] ?? 0,
    };
  }

  /// 获取指定书籍的阅读统计
  Future<ReadingStats?> getReadingStats(String bookUrl) async {
    final maps = await query(
      tableName,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return ReadingStats.fromJson(_convertFromDb(maps.first));
  }

  /// 保存阅读统计（插入或更新）
  Future<void> saveReadingStats(ReadingStats stats) async {
    await insert(
      tableName,
      _convertToDb(stats.toJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 删除指定书籍的阅读统计
  Future<int> deleteReadingStats(String bookUrl) async {
    return await delete(tableName, where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  /// 获取所有书籍的总阅读时长
  Future<int> getTotalReadTime() async {
    final result = await rawQuery(
      'SELECT SUM(total_read_time) as total FROM $tableName',
    );
    if (result.isEmpty || result.first['total'] == null) return 0;
    return result.first['total'] as int;
  }
}
