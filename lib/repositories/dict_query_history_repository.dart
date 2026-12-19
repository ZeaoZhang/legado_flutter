import 'package:legado_ios/models/dict_query_history.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// Dictionary query history repository
class DictQueryHistoryRepository extends BaseRepository {
  static const String tableName = 'dict_query_history';

  /// Constructor
  DictQueryHistoryRepository({super.databaseService});

  /// Get all query history
  Future<List<DictQueryHistory>> getAllQueryHistory({
    String? orderBy,
    int? limit,
  }) async {
    final maps = await query(
      tableName,
      orderBy: orderBy ?? 'query_time DESC',
      limit: limit,
    );
    return maps
        .map((map) => DictQueryHistory.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Get query history by word
  Future<DictQueryHistory?> getQueryHistoryByWord(String word) async {
    final maps = await query(
      tableName,
      where: 'word = ?',
      whereArgs: [word],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return DictQueryHistory.fromJson(_convertFromDb(maps.first));
  }

  /// Search query history
  Future<List<DictQueryHistory>> searchQueryHistory(
    String keyword, {
    int? limit,
  }) async {
    final maps = await query(
      tableName,
      where: 'word LIKE ?',
      whereArgs: ['%$keyword%'],
      orderBy: 'query_time DESC',
      limit: limit,
    );
    return maps
        .map((map) => DictQueryHistory.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Insert or update query history
  /// If word exists, increments count and updates time
  Future<void> insertOrUpdateQueryHistory(DictQueryHistory history) async {
    final existing = await getQueryHistoryByWord(history.word);
    if (existing != null) {
      // Update existing record
      final updated = existing.incrementCount(dictName: history.dictName);
      await update(
        tableName,
        _convertToDb(updated.toJson()),
        where: 'word = ?',
        whereArgs: [history.word],
      );
    } else {
      // Insert new record
      await insert(tableName, _convertToDb(history.toJson()));
    }
  }

  /// Add or update query (convenience method)
  Future<void> addQuery(String word, {String dictName = ''}) async {
    final history = DictQueryHistory.create(word: word, dictName: dictName);
    await insertOrUpdateQueryHistory(history);
  }

  /// Delete query history
  Future<int> deleteQueryHistory(String word) async {
    return await delete(tableName, where: 'word = ?', whereArgs: [word]);
  }

  /// Batch delete query history
  Future<int> deleteQueryHistories(List<String> words) async {
    if (words.isEmpty) return 0;

    final placeholders = List.filled(words.length, '?').join(',');
    return await delete(
      tableName,
      where: 'word IN ($placeholders)',
      whereArgs: words,
    );
  }

  /// Clear all query history
  Future<int> deleteAllQueryHistory() async {
    return await truncate(tableName);
  }

  /// Get query history count
  Future<int> getQueryHistoryCount() async {
    return await count(tableName);
  }

  /// Get recent queries
  /// Returns most recently queried words
  Future<List<DictQueryHistory>> getRecentQueries({int limit = 20}) async {
    return await getAllQueryHistory(orderBy: 'query_time DESC', limit: limit);
  }

  /// Get frequently queried words
  /// Returns words with highest query count
  Future<List<DictQueryHistory>> getFrequentQueries({int limit = 20}) async {
    return await getAllQueryHistory(
      orderBy: 'query_count DESC, query_time DESC',
      limit: limit,
    );
  }

  /// Get queries older than specified days
  Future<List<DictQueryHistory>> getOldQueries({int days = 30}) async {
    final cutoffTime = DateTime.now()
        .subtract(Duration(days: days))
        .millisecondsSinceEpoch;

    final maps = await query(
      tableName,
      where: 'query_time < ?',
      whereArgs: [cutoffTime],
      orderBy: 'query_time DESC',
    );
    return maps
        .map((map) => DictQueryHistory.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// Delete old queries
  Future<int> deleteOldQueries({int days = 30}) async {
    final cutoffTime = DateTime.now()
        .subtract(Duration(days: days))
        .millisecondsSinceEpoch;

    return await delete(
      tableName,
      where: 'query_time < ?',
      whereArgs: [cutoffTime],
    );
  }

  /// Get query statistics
  Future<Map<String, dynamic>> getQueryStatistics() async {
    final total = await getQueryHistoryCount();

    final totalQueriesResult = await rawQuery('''
      SELECT SUM(query_count) as total_queries
      FROM $tableName
    ''');

    final totalQueries = totalQueriesResult.isNotEmpty
        ? (totalQueriesResult.first['total_queries'] as int? ?? 0)
        : 0;

    final avgCountResult = await rawQuery('''
      SELECT AVG(query_count) as avg_count
      FROM $tableName
    ''');

    final avgCount = avgCountResult.isNotEmpty
        ? (avgCountResult.first['avg_count'] as num? ?? 0).toDouble()
        : 0.0;

    return {
      'total_words': total,
      'total_queries': totalQueries,
      'average_count': avgCount,
    };
  }

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'word': dbMap['word'] ?? '',
      'query_time': dbMap['query_time'] ?? 0,
      'query_count': dbMap['query_count'] ?? 1,
      'dict_name': dbMap['dict_name'] ?? '',
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> historyMap) {
    return {
      'word': historyMap['word'] ?? '',
      'query_time':
          historyMap['query_time'] ??
          historyMap['queryTime'] ??
          DateTime.now().millisecondsSinceEpoch,
      'query_count': historyMap['query_count'] ?? historyMap['queryCount'] ?? 1,
      'dict_name': historyMap['dict_name'] ?? historyMap['dictName'] ?? '',
    };
  }
}
