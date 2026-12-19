import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:legado_ios/models/read_record.dart';

/// 阅读历史排序类型
enum ReadRecordSortType {
  lastRead, // 按最后阅读时间排序
  readTime, // 按阅读时长排序
  bookName, // 按书名排序
}

/// 阅读历史过滤配置
class ReadRecordFilter {
  final String? bookName;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? minReadTime; // 最小阅读时长（毫秒）
  final int? maxReadTime; // 最大阅读时长（毫秒）

  const ReadRecordFilter({
    this.bookName,
    this.startDate,
    this.endDate,
    this.minReadTime,
    this.maxReadTime,
  });
}

/// 阅读统计数据
class ReadingStats {
  final int totalBooks;
  final int totalReadTime; // 总阅读时长（毫秒）
  final int totalDays; // 阅读天数
  final double averageReadTime; // 平均每本书阅读时长（分钟）
  final double dailyReadTime; // 日均阅读时长（分钟）
  final Map<String, int> bookReadTimes; // 各书籍阅读时长
  final Map<String, int> monthlyReadTimes; // 月度阅读时长统计
  final int readSpeed; // 阅读速度
  final int readChapters; // 阅读章节数
  final String? favoriteGenre; // 偏好类型
  final int longestSession; // 最长会话
  final int wordsRead; // 累计字数

  const ReadingStats({
    required this.totalBooks,
    required this.totalReadTime,
    required this.totalDays,
    required this.averageReadTime,
    required this.dailyReadTime,
    required this.bookReadTimes,
    required this.monthlyReadTimes,
    this.readSpeed = 0,
    this.readChapters = 0,
    this.favoriteGenre,
    this.longestSession = 0,
    this.wordsRead = 0,
  });

  Map<String, dynamic> toJson() => {
    'totalBooks': totalBooks,
    'totalReadTime': totalReadTime,
    'totalDays': totalDays,
    'averageReadTime': averageReadTime,
    'dailyReadTime': dailyReadTime,
    'bookReadTimes': bookReadTimes,
    'monthlyReadTimes': monthlyReadTimes,
    'readSpeed': readSpeed,
    'readChapters': readChapters,
    'favoriteGenre': favoriteGenre,
    'longestSession': longestSession,
    'wordsRead': wordsRead,
  };
}

/// 阅读历史管理服务
class ReadRecordService {
  static ReadRecordService? _instance;

  late Database _database;
  static const String _tableName = 'read_records';

  final Map<String, ReadRecord> _records = {}; // key: deviceId-bookName
  final StreamController<List<ReadRecord>> _recordsController =
      StreamController.broadcast();

  /// 通知记录数据变化
  void _notifyRecordsChanged() {
    final records = getAllRecords();
    _recordsController.add(records);
  }

  // 当前阅读会话
  ReadRecord? _currentSession;
  Timer? _sessionTimer;
  DateTime? _sessionStartTime;

  static ReadRecordService get instance {
    _instance ??= ReadRecordService._();
    return _instance!;
  }

  ReadRecordService._() {
    _initDatabase();
    _startSessionTimer();
  }

  Future<void> _initDatabase() async {
    String path = await getDatabasesPath();
    path = join(path, 'legado_read_records.db');
    _database = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableName(
            deviceId TEXT,
            bookName TEXT,
            readTime INTEGER,
            lastRead INTEGER,
            bookUrl TEXT,
            bookAuthor TEXT,
            PRIMARY KEY (deviceId, bookName)
          )
          ''');
      },
    );
    await _loadRecords();
  }

  /// 阅读记录变化流
  Stream<List<ReadRecord>> get recordsStream => _recordsController.stream;

  /// 获取所有阅读记录
  List<ReadRecord> getAllRecords({
    ReadRecordSortType sortType = ReadRecordSortType.lastRead,
    bool ascending = false,
  }) {
    final records = _records.values.toList();

    // 排序
    switch (sortType) {
      case ReadRecordSortType.lastRead:
        records.sort(
          (a, b) => ascending
              ? a.lastReadTime.compareTo(b.lastReadTime)
              : b.lastReadTime.compareTo(a.lastReadTime),
        );
        break;
      case ReadRecordSortType.readTime:
        records.sort(
          (a, b) => ascending
              ? a.readTime.compareTo(b.readTime)
              : b.readTime.compareTo(a.readTime),
        );
        break;
      case ReadRecordSortType.bookName:
        records.sort(
          (a, b) => ascending
              ? a.bookName.compareTo(b.bookName)
              : b.bookName.compareTo(a.bookName),
        );
        break;
    }

    return records;
  }

  /// 根据设备和书籍获取阅读记录
  ReadRecord? getRecord(String deviceId, String bookName) {
    final key = '$deviceId-$bookName';
    return _records[key];
  }

  /// 过滤阅读记录
  List<ReadRecord> filterRecords(
    ReadRecordFilter filter, {
    ReadRecordSortType sortType = ReadRecordSortType.lastRead,
    bool ascending = false,
  }) {
    List<ReadRecord> filtered = _records.values.toList();

    // 应用过滤条件
    if (filter.bookName != null && filter.bookName!.isNotEmpty) {
      filtered = filtered
          .where(
            (r) => r.bookName.toLowerCase().contains(
              filter.bookName!.toLowerCase(),
            ),
          )
          .toList();
    }

    if (filter.startDate != null) {
      filtered = filtered
          .where(
            (r) =>
                r.lastReadTime.isAfter(filter.startDate!) ||
                r.lastReadTime.isAtSameMomentAs(filter.startDate!),
          )
          .toList();
    }

    if (filter.endDate != null) {
      filtered = filtered
          .where(
            (r) =>
                r.lastReadTime.isBefore(filter.endDate!) ||
                r.lastReadTime.isAtSameMomentAs(filter.endDate!),
          )
          .toList();
    }

    if (filter.minReadTime != null) {
      filtered = filtered
          .where((r) => r.readTime >= filter.minReadTime!)
          .toList();
    }

    if (filter.maxReadTime != null) {
      filtered = filtered
          .where((r) => r.readTime <= filter.maxReadTime!)
          .toList();
    }

    // 排序
    switch (sortType) {
      case ReadRecordSortType.lastRead:
        filtered.sort(
          (a, b) => ascending
              ? a.lastReadTime.compareTo(b.lastReadTime)
              : b.lastReadTime.compareTo(a.lastReadTime),
        );
        break;
      case ReadRecordSortType.readTime:
        filtered.sort(
          (a, b) => ascending
              ? a.readTime.compareTo(b.readTime)
              : b.readTime.compareTo(a.readTime),
        );
        break;
      case ReadRecordSortType.bookName:
        filtered.sort(
          (a, b) => ascending
              ? a.bookName.compareTo(b.bookName)
              : b.bookName.compareTo(a.bookName),
        );
        break;
    }

    return filtered;
  }

  /// 开始阅读会话
  void startReadingSession(String deviceId, String bookName) {
    // 结束当前会话
    if (_currentSession != null) {
      endReadingSession();
    }

    final key = '$deviceId-$bookName';
    _currentSession =
        _records[key] ??
        ReadRecord(
          deviceId: deviceId,
          bookName: bookName,
          bookUrl: '',
          bookAuthor: '',
        );
    _sessionStartTime = DateTime.now();

    AppLogger.instance.debug('[ReadRecordService] 开始阅读会话: $bookName');
  }

  /// 结束阅读会话
  Future<void> endReadingSession() async {
    if (_currentSession == null || _sessionStartTime == null) {
      return;
    }

    final sessionTime = DateTime.now()
        .difference(_sessionStartTime!)
        .inMilliseconds;
    if (sessionTime > 5000) {
      // 只记录超过5秒的阅读时间
      final updatedRecord = _currentSession!.addReadTime(sessionTime);
      await addOrUpdateRecord(updatedRecord);
    }

    _currentSession = null;
    _sessionStartTime = null;

    AppLogger.instance.debug('[ReadRecordService] 结束阅读会话，时长: ${sessionTime}ms');
  }

  /// 暂停阅读会话（应用切换到后台时）
  void pauseReadingSession() {
    if (_currentSession != null && _sessionStartTime != null) {
      final sessionTime = DateTime.now()
          .difference(_sessionStartTime!)
          .inMilliseconds;
      if (sessionTime > 1000) {
        // 记录超过1秒的阅读时间
        _currentSession = _currentSession!.addReadTime(sessionTime);
      }
      _sessionStartTime = DateTime.now(); // 重置开始时间
    }
  }

  /// 恢复阅读会话（应用回到前台时）
  void resumeReadingSession() {
    if (_currentSession != null) {
      _sessionStartTime = DateTime.now();
    }
  }

  /// 添加或更新阅读记录
  Future<bool> addOrUpdateRecord(ReadRecord record) async {
    try {
      final key = record.primaryKey;
      _records[key] = record;
      await _database.insert(
        _tableName,
        record.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      _notifyRecordsChanged();
      return true;
    } catch (e) {
      AppLogger.instance.debug(
        '[ReadRecordService] Error adding or updating record: $e',
      );
      return false;
    }
  }

  /// 删除阅读记录
  Future<bool> deleteRecord(String deviceId, String bookName) async {
    try {
      final key = '$deviceId-$bookName';
      final record = _records.remove(key);
      if (record == null) {
        return false;
      }

      await _database.delete(
        _tableName,
        where: 'deviceId = ? AND bookName = ?',
        whereArgs: [deviceId, bookName],
      );
      _notifyRecordsChanged();

      AppLogger.instance.debug('[ReadRecordService] 删除阅读记录: $bookName');
      return true;
    } catch (e) {
      AppLogger.instance.debug('[ReadRecordService] Error deleting record: $e');
      return false;
    }
  }

  /// 批量删除阅读记录
  Future<int> deleteRecords(List<String> keys) async {
    int deletedCount = 0;

    for (final key in keys) {
      if (_records.containsKey(key)) {
        final record = _records[key]!;
        await _database.delete(
          _tableName,
          where: 'deviceId = ? AND bookName = ?',
          whereArgs: [record.deviceId, record.bookName],
        );
        _records.remove(key);
        deletedCount++;
      }
    }

    if (deletedCount > 0) {
      _notifyRecordsChanged();
      AppLogger.instance.debug(
        '[ReadRecordService] 批量删除阅读记录: ${deletedCount.toString()} 个',
      );
    }

    return deletedCount;
  }

  /// 清理过期记录（超过指定天数未阅读的记录）
  Future<int> cleanupOldRecords(int daysThreshold) async {
    final threshold = DateTime.now().subtract(Duration(days: daysThreshold));
    final keysToDelete = <String>[];

    for (final entry in _records.entries) {
      if (entry.value.lastReadTime.isBefore(threshold)) {
        keysToDelete.add(entry.key);
      }
    }

    return await deleteRecords(keysToDelete);
  }

  /// 获取阅读统计数据
  ReadingStats getReadingStats({DateTime? startDate, DateTime? endDate}) {
    List<ReadRecord> records = _records.values.toList();

    // 应用时间过滤
    if (startDate != null) {
      records = records
          .where(
            (r) =>
                r.lastReadTime.isAfter(startDate) ||
                r.lastReadTime.isAtSameMomentAs(startDate),
          )
          .toList();
    }

    if (endDate != null) {
      records = records
          .where(
            (r) =>
                r.lastReadTime.isBefore(endDate) ||
                r.lastReadTime.isAtSameMomentAs(endDate),
          )
          .toList();
    }

    if (records.isEmpty) {
      return const ReadingStats(
        totalBooks: 0,
        totalReadTime: 0,
        totalDays: 0,
        averageReadTime: 0,
        dailyReadTime: 0,
        bookReadTimes: {},
        monthlyReadTimes: {},
      );
    }

    // 计算统计数据
    final totalReadTime = records.fold<int>(0, (sum, r) => sum + r.readTime);
    final bookReadTimes = <String, int>{};
    final monthlyReadTimes = <String, int>{};
    final readingDays = <String>{};
    int totalWordsRead = 0;
    int longestSession = 0;
    int totalChapters = 0;

    for (final record in records) {
      // 按书籍统计
      bookReadTimes[record.bookName] =
          (bookReadTimes[record.bookName] ?? 0) + record.readTime;

      // 按月统计
      final monthKey =
          '${record.lastReadTime.year}-${record.lastReadTime.month.toString().padLeft(2, '0')}';
      monthlyReadTimes[monthKey] =
          (monthlyReadTimes[monthKey] ?? 0) + record.readTime;

      // 统计阅读天数
      final dayKey =
          '${record.lastReadTime.year}-${record.lastReadTime.month}-${record.lastReadTime.day}';
      readingDays.add(dayKey);

      // 累计字数 (假设每分钟阅读速度为250字，这里需要更精确的统计)
      totalWordsRead += (record.readTime / 60000 * 250).round();

      // 最长会话 (这里需要从ReadRecord中获取，目前ReadRecord没有sessionTime)
      // 暂时用readTime作为近似值
      if (record.readTime > longestSession) {
        longestSession = record.readTime;
      }

      // 累计章节数 (需要ReadRecord包含章节信息)
      // 暂时假设每本书有50章
      totalChapters += 50; // Placeholder
    }

    final totalDays = readingDays.length;
    final averageReadTime = records.isNotEmpty
        ? (totalReadTime / records.length / 1000 / 60)
        : 0.0;
    final dailyReadTime = totalDays > 0
        ? (totalReadTime / totalDays / 1000 / 60)
        : 0.0;

    return ReadingStats(
      totalBooks: records.length,
      totalReadTime: totalReadTime,
      totalDays: totalDays,
      averageReadTime: averageReadTime,
      dailyReadTime: dailyReadTime,
      bookReadTimes: bookReadTimes,
      monthlyReadTimes: monthlyReadTimes,
      readSpeed: 250, // Placeholder
      readChapters: totalChapters,
      favoriteGenre: '科幻小说', // Placeholder
      longestSession: (longestSession / 60000).round(),
      wordsRead: totalWordsRead,
    );
  }

  /// 获取每日阅读时长统计
  Map<String, int> getDailyReadingStats({
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final stats = <String, int>{};
    final allRecords = _records.values.toList();

    // Determine the date range
    DateTime start =
        startDate ?? DateTime.now().subtract(const Duration(days: 6));
    DateTime end = endDate ?? DateTime.now();

    // Populate stats map with all days in the range, initialized to 0
    for (int i = 0; i <= end.difference(start).inDays; i++) {
      final date = start.add(Duration(days: i));
      final dateKey =
          '${date.year.toString()}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      stats[dateKey] = 0;
    }

    for (final record in allRecords) {
      final recordDate = record.lastReadTime;
      if ((startDate == null ||
              recordDate.isAfter(startDate) ||
              recordDate.isAtSameMomentAs(startDate)) &&
          (endDate == null ||
              recordDate.isBefore(endDate) ||
              recordDate.isAtSameMomentAs(endDate))) {
        final dateKey =
            '${recordDate.year.toString()}-${recordDate.month.toString().padLeft(2, '0')}-${recordDate.day.toString().padLeft(2, '0')}';
        if (stats.containsKey(dateKey)) {
          stats[dateKey] = stats[dateKey]! + record.readTime;
        }
      }
    }

    return stats;
  }

  /// 获取最近阅读的书籍
  List<ReadRecord> getRecentlyReadBooks(int limit) {
    final records = getAllRecords(sortType: ReadRecordSortType.lastRead);
    return records.take(limit).toList();
  }

  /// 获取阅读时长最多的书籍
  List<ReadRecord> getMostReadBooks(int limit) {
    final records = getAllRecords(sortType: ReadRecordSortType.readTime);
    return records.take(limit).toList();
  }

  /// 导出阅读记录
  String exportRecords({List<ReadRecord>? records}) {
    final data = records ?? _records.values.toList();
    final exportData = {
      'version': '1.0',
      'exportTime': DateTime.now().millisecondsSinceEpoch,
      'count': data.length,
      'records': data.map((r) => r.toJson()).toList(),
    };

    return jsonEncode(exportData);
  }

  /// 导入阅读记录
  Future<Map<String, dynamic>> importRecords(
    String jsonData, {
    bool overwriteExisting = false,
  }) async {
    try {
      final data = jsonDecode(jsonData) as Map<String, dynamic>;
      final recordsData = data['records'] as List<dynamic>;

      int importedCount = 0;
      int skippedCount = 0;
      int failedCount = 0;

      for (final recordData in recordsData) {
        try {
          final record = ReadRecord.fromJson(
            recordData as Map<String, dynamic>,
          );
          final key = record.primaryKey;

          if (_records.containsKey(key) && !overwriteExisting) {
            skippedCount++;
            continue;
          }

          _records[key] = record;
          await _database.insert(
            _tableName,
            record.toJson(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          importedCount++;
        } catch (e) {
          AppLogger.instance.debug(
            '[ReadRecordService] Error importing record: $e',
          );
          failedCount++;
        }
      }

      if (importedCount > 0) {
        _notifyRecordsChanged();
      }

      return {
        'success': true,
        'imported': importedCount,
        'skipped': skippedCount,
        'failed': failedCount,
        'total': recordsData.length,
      };
    } catch (e) {
      return {
        'success': false,
        'error': e.toString(),
        'imported': 0,
        'skipped': 0,
        'failed': 0,
        'total': 0,
      };
    }
  }

  /// 清空所有记录
  Future<void> clearAllRecords() async {
    _records.clear();
    await _database.delete(_tableName);
    _notifyRecordsChanged();
    AppLogger.instance.debug('[ReadRecordService] 已清空所有阅读记录');
  }

  /// 启动会话计时器
  void _startSessionTimer() {
    _sessionTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (_currentSession != null && _sessionStartTime != null) {
        final sessionTime = DateTime.now().difference(_sessionStartTime!);
        if (sessionTime.inMinutes >= 1) {
          // 每分钟自动保存当前会话
          _currentSession = _currentSession!.addReadTime(
            sessionTime.inMilliseconds,
          );
          _sessionStartTime = DateTime.now();
        }
      }
    });
  }

  /// 加载阅读记录
  Future<void> _loadRecords() async {
    try {
      final List<Map<String, dynamic>> maps = await _database.query(_tableName);
      _records.clear();
      for (var map in maps) {
        final record = ReadRecord.fromJson(map);
        _records[record.primaryKey] = record;
      }
      AppLogger.instance.debug(
        '[ReadRecordService] 阅读记录加载完成: ${_records.length} 个',
      );
    } catch (e) {
      AppLogger.instance.debug('[ReadRecordService] Error loading records: $e');
    }
  }

  /// 释放资源
  void dispose() {
    _sessionTimer?.cancel();
    endReadingSession();
    _recordsController.close();
    _database.close();
  }
}
