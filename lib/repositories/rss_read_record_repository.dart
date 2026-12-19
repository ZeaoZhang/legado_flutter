import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// RSS阅读记录仓储类
/// 管理RSS文章的阅读记录
class RssReadRecordRepository extends BaseRepository {
  static const String tableName = 'rss_read_records';

  /// Constructor
  RssReadRecordRepository({super.databaseService});

  // ===== 基础CRUD操作 =====

  /// 获取阅读记录
  Future<RssReadRecord?> getRssReadRecord(String record) async {
    final maps = await query(
      tableName,
      where: 'record = ?',
      whereArgs: [record],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssReadRecord.fromJson(_convertFromDb(maps.first));
  }

  /// 添加阅读记录
  Future<void> insertRssReadRecord(RssReadRecord record) async {
    await insert(tableName, _convertToDb(record.toJson()));
  }

  /// 标记为已读
  Future<void> markAsRead(String record) async {
    await insert(
      tableName,
      _convertToDb(RssReadRecord.create(record).toJson()),
    );
  }

  /// 删除阅读记录
  Future<int> deleteRssReadRecord(String record) async {
    return await delete(tableName, where: 'record = ?', whereArgs: [record]);
  }

  /// 检查是否已读
  Future<bool> isRead(String record) async {
    return await exists(tableName, where: 'record = ?', whereArgs: [record]);
  }

  // ===== 查询操作 =====

  /// 获取所有阅读记录
  Future<List<RssReadRecord>> getAllRssReadRecords() async {
    final maps = await query(tableName, orderBy: 'read_time DESC');
    return maps
        .map((map) => RssReadRecord.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 获取最近阅读记录
  Future<List<RssReadRecord>> getRecentRssReadRecords({int limit = 100}) async {
    final maps = await query(
      tableName,
      orderBy: 'read_time DESC',
      limit: limit,
    );

    return maps
        .map((map) => RssReadRecord.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 按时间范围获取阅读记录
  Future<List<RssReadRecord>> getRssReadRecordsByTimeRange(
    DateTime startTime,
    DateTime endTime,
  ) async {
    final maps = await query(
      tableName,
      where: 'read_time >= ? AND read_time <= ?',
      whereArgs: [
        startTime.millisecondsSinceEpoch,
        endTime.millisecondsSinceEpoch,
      ],
      orderBy: 'read_time DESC',
    );

    return maps
        .map((map) => RssReadRecord.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 搜索阅读记录
  Future<List<RssReadRecord>> searchRssReadRecords(String query) async {
    final maps = await this.query(
      tableName,
      where: 'record LIKE ?',
      whereArgs: ['%$query%'],
      orderBy: 'read_time DESC',
    );

    return maps
        .map((map) => RssReadRecord.fromJson(_convertFromDb(map)))
        .toList();
  }

  // ===== 统计操作 =====

  /// 获取阅读记录总数
  Future<int> getRssReadRecordCount() async {
    return await count(tableName);
  }

  /// 获取今日阅读数量
  Future<int> getTodayReadCount() async {
    final todayStart = DateTime.now()
        .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0)
        .millisecondsSinceEpoch;

    return await count(
      tableName,
      where: 'read_time >= ?',
      whereArgs: [todayStart],
    );
  }

  /// 获取本周阅读数量
  Future<int> getWeekReadCount() async {
    final now = DateTime.now();
    final weekStart = now
        .subtract(Duration(days: now.weekday - 1))
        .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0)
        .millisecondsSinceEpoch;

    return await count(
      tableName,
      where: 'read_time >= ?',
      whereArgs: [weekStart],
    );
  }

  /// 获取本月阅读数量
  Future<int> getMonthReadCount() async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;

    return await count(
      tableName,
      where: 'read_time >= ?',
      whereArgs: [monthStart],
    );
  }

  /// 获取阅读统计
  Future<Map<String, dynamic>> getRssReadStatistics() async {
    final totalCount = await getRssReadRecordCount();
    final todayCount = await getTodayReadCount();
    final weekCount = await getWeekReadCount();
    final monthCount = await getMonthReadCount();

    return {
      'total_count': totalCount,
      'today_count': todayCount,
      'week_count': weekCount,
      'month_count': monthCount,
    };
  }

  /// 获取每日阅读趋势（最近N天）
  Future<List<Map<String, dynamic>>> getDailyReadTrend({int days = 7}) async {
    final result = <Map<String, dynamic>>[];
    final now = DateTime.now();

    for (int i = days - 1; i >= 0; i--) {
      final date = now.subtract(Duration(days: i));
      final dayStart = date
          .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0)
          .millisecondsSinceEpoch;
      final dayEnd = date
          .copyWith(hour: 23, minute: 59, second: 59, millisecond: 999)
          .millisecondsSinceEpoch;

      final count = await this.count(
        tableName,
        where: 'read_time >= ? AND read_time <= ?',
        whereArgs: [dayStart, dayEnd],
      );

      result.add({
        'date': date.toIso8601String().split('T')[0],
        'count': count,
      });
    }

    return result;
  }

  /// 获取每月阅读趋势（最近N个月）
  Future<List<Map<String, dynamic>>> getMonthlyReadTrend({
    int months = 6,
  }) async {
    final result = <Map<String, dynamic>>[];
    final now = DateTime.now();

    for (int i = months - 1; i >= 0; i--) {
      final date = DateTime(now.year, now.month - i, 1);
      final monthStart = date.millisecondsSinceEpoch;
      final monthEnd = DateTime(
        date.year,
        date.month + 1,
        0,
        23,
        59,
        59,
        999,
      ).millisecondsSinceEpoch;

      final count = await this.count(
        tableName,
        where: 'read_time >= ? AND read_time <= ?',
        whereArgs: [monthStart, monthEnd],
      );

      result.add({
        'month': '${date.year}-${date.month.toString().padLeft(2, '0')}',
        'count': count,
      });
    }

    return result;
  }

  // ===== 批量操作 =====

  /// 批量插入阅读记录
  Future<void> insertRssReadRecords(List<RssReadRecord> records) async {
    await insertBatch(
      tableName,
      records.map((record) => _convertToDb(record.toJson())).toList(),
    );
  }

  /// 批量标记为已读
  Future<void> markMultipleAsRead(List<String> records) async {
    final readRecords = records
        .map((record) => RssReadRecord.create(record))
        .toList();
    await insertRssReadRecords(readRecords);
  }

  /// 批量删除阅读记录
  Future<int> deleteRssReadRecords(List<String> records) async {
    if (records.isEmpty) return 0;

    final placeholders = List.filled(records.length, '?').join(',');
    return await delete(
      tableName,
      where: 'record IN ($placeholders)',
      whereArgs: records,
    );
  }

  /// 清空所有阅读记录
  Future<int> clearAllRssReadRecords() async {
    return await truncate(tableName);
  }

  /// 清理旧的阅读记录（超过指定天数）
  Future<int> cleanOldRssReadRecords({int days = 90}) async {
    final cutoffTime = DateTime.now()
        .subtract(Duration(days: days))
        .millisecondsSinceEpoch;

    return await delete(
      tableName,
      where: 'read_time < ?',
      whereArgs: [cutoffTime],
    );
  }

  // ===== 高级查询 =====

  /// 获取阅读频率最高的时间段
  Future<Map<String, dynamic>> getMostActiveReadingTime() async {
    final records = await getAllRssReadRecords();

    if (records.isEmpty) {
      return {'hour': -1, 'count': 0, 'message': '暂无数据'};
    }

    final hourCounts = <int, int>{};
    for (final record in records) {
      final hour = record.readDateTime.hour;
      hourCounts[hour] = (hourCounts[hour] ?? 0) + 1;
    }

    var maxHour = 0;
    var maxCount = 0;
    hourCounts.forEach((hour, count) {
      if (count > maxCount) {
        maxHour = hour;
        maxCount = count;
      }
    });

    return {
      'hour': maxHour,
      'count': maxCount,
      'time_range': '$maxHour:00 - ${maxHour + 1}:00',
    };
  }

  /// 获取阅读活跃度（按星期）
  Future<Map<String, dynamic>> getWeekdayActivity() async {
    final records = await getAllRssReadRecords();

    if (records.isEmpty) {
      return {
        'weekday_counts': <int, int>{},
        'most_active_day': -1,
        'message': '暂无数据',
      };
    }

    final weekdayCounts = <int, int>{};
    for (final record in records) {
      final weekday = record.readDateTime.weekday;
      weekdayCounts[weekday] = (weekdayCounts[weekday] ?? 0) + 1;
    }

    var maxDay = 1;
    var maxCount = 0;
    weekdayCounts.forEach((day, count) {
      if (count > maxCount) {
        maxDay = day;
        maxCount = count;
      }
    });

    final dayNames = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

    return {
      'weekday_counts': weekdayCounts,
      'most_active_day': maxDay,
      'most_active_day_name': dayNames[maxDay],
      'max_count': maxCount,
    };
  }

  // ===== 导出导入 =====

  /// 导出阅读记录为JSON
  Future<List<Map<String, dynamic>>> exportRssReadRecords() async {
    final records = await getAllRssReadRecords();
    return records.map((record) => record.toJson()).toList();
  }

  /// 从JSON导入阅读记录
  Future<void> importRssReadRecords(
    List<Map<String, dynamic>> recordsJson, {
    bool replace = false,
  }) async {
    if (replace) {
      await clearAllRssReadRecords();
    }

    final records = recordsJson
        .map((json) => RssReadRecord.fromJson(json))
        .toList();
    await insertRssReadRecords(records);
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {'record': dbMap['record'], 'read_time': dbMap['read_time']};
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> recordMap) {
    return {'record': recordMap['record'], 'read_time': recordMap['read_time']};
  }
}
