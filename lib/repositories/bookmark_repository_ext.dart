import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';

/// Extension methods for BookmarkRepository to support sync operations
extension BookmarkRepositorySyncExt on BookmarkRepository {
  /// Get bookmarks by book name and author
  Future<List<Bookmark>> getBookmarksByBook(
    String bookName,
    String bookAuthor,
  ) async {
    return await getBookmarks(bookName: bookName, bookAuthor: bookAuthor);
  }

  /// Insert bookmark
  Future<int> insert(Bookmark bookmark) async {
    return await insertBookmark(bookmark);
  }

  /// Update bookmark
  Future<int> update(Bookmark bookmark) async {
    return await updateBookmark(bookmark);
  }

  /// Delete bookmark by time
  Future<int> deleteByTime(int time) async {
    return await deleteBookmark(time);
  }

  /// Batch insert or update bookmarks
  Future<void> batchInsertOrUpdate(List<Bookmark> bookmarks) async {
    if (bookmarks.isEmpty) return;

    final db = await database;
    final batch = db.batch();

    for (final bookmark in bookmarks) {
      batch.insert(
        'bookmarks',
        bookmark.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }
}
