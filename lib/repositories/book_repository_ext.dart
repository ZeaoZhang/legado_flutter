import 'package:legado_ios/repositories/book_repository.dart';

/// Extension methods for BookRepository to support sync operations
extension BookRepositorySyncExt on BookRepository {
  /// Update sync time for a book
  Future<int> updateSyncTime(String bookUrl) async {
    return await update(
      BookRepository.tableName,
      {'sync_time': DateTime.now().millisecondsSinceEpoch},
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  /// Update reading progress
  Future<int> updateProgress(
    String bookUrl,
    int chapterIndex,
    int chapterPos,
    String? chapterTitle,
  ) async {
    final data = <String, dynamic>{
      'dur_chapter_index': chapterIndex,
      'dur_chapter_pos': chapterPos,
      'dur_chapter_time': DateTime.now().millisecondsSinceEpoch,
    };

    if (chapterTitle != null) {
      data['dur_chapter_title'] = chapterTitle;
    }

    return await update(
      BookRepository.tableName,
      data,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  /// Get books that need sync (local progress is newer than sync time)
  Future<List<String>> getBooksNeedingSync() async {
    final result = await rawQuery('''
      SELECT book_url
      FROM ${BookRepository.tableName}
      WHERE dur_chapter_time > sync_time
      ORDER BY dur_chapter_time DESC
      ''', []);

    return result.map((row) => row['book_url'] as String).toList();
  }

  /// Get last sync time for all books
  Future<Map<String, int>> getAllSyncTimes() async {
    final result = await rawQuery('''
      SELECT book_url, sync_time
      FROM ${BookRepository.tableName}
      WHERE sync_time > 0
      ''', []);

    return Map.fromEntries(
      result.map(
        (row) => MapEntry(row['book_url'] as String, row['sync_time'] as int),
      ),
    );
  }
}
