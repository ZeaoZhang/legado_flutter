import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';

/// 书签数据访问层
/// 负责书签的增删改查操作
class BookmarkRepository extends BaseRepository {
  static const String _tableName = 'bookmarks';
  final BookRepository _bookRepository; // Injected

  BookmarkRepository({super.databaseService, BookRepository? bookRepository})
    : _bookRepository =
          bookRepository ?? BookRepository(databaseService: databaseService);

  /// 获取书籍的所有书签
  ///
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// [orderBy] 排序字段 (time, chapter_index)
  /// [ascending] 是否升序
  Future<List<Bookmark>> getBookmarks({
    String? bookName,
    String? bookAuthor,
    String orderBy = 'time DESC',
  }) async {
    final db = await database;

    String? where;
    List<dynamic>? whereArgs;

    if (bookName != null && bookAuthor != null) {
      where = 'book_name = ? AND book_author = ?';
      whereArgs = [bookName, bookAuthor];
    } else if (bookName != null) {
      where = 'book_name = ?';
      whereArgs = [bookName];
    }

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
    );

    return maps.map((map) => Bookmark.fromJson(map)).toList();
  }

  /// 根据ID获取书签
  ///
  /// [time] 书签时间戳（主键）
  Future<Bookmark?> getBookmarkById(int time) async {
    final db = await database;

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: 'time = ?',
      whereArgs: [time],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Bookmark.fromJson(maps.first);
  }

  /// 根据书籍URL获取所有书签
  ///
  /// [bookUrl] 书籍URL
  Future<List<Bookmark>> getByBookUrl(String bookUrl) async {
    final db = await database;
    final book = await _bookRepository.getBookByUrl(bookUrl);

    String where = 'book_url = ?';
    final whereArgs = <dynamic>[bookUrl];

    if (book != null) {
      where = '''
        book_url = ?
        OR ((book_url IS NULL OR book_url = '') AND book_name = ? AND book_author = ?)
      ''';
      whereArgs.addAll([book.name, book.author]);
    }

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: where,
      whereArgs: whereArgs,
      orderBy: 'time DESC',
    );

    return maps.map((map) => Bookmark.fromJson(map)).toList();
  }

  /// 根据位置删除书签
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// [chapterPos] 章节内位置
  Future<int> deleteByPosition(
    String bookUrl,
    int chapterIndex,
    int chapterPos,
  ) async {
    final db = await database;
    final book = await _bookRepository.getBookByUrl(bookUrl);

    String where = 'book_url = ? AND chapter_index = ? AND chapter_pos = ?';
    final whereArgs = <dynamic>[bookUrl, chapterIndex, chapterPos];

    if (book != null) {
      where = '''
        (
          book_url = ?
          OR ((book_url IS NULL OR book_url = '') AND book_name = ? AND book_author = ?)
        )
        AND chapter_index = ? AND chapter_pos = ?
      ''';
      whereArgs
        ..clear()
        ..addAll([bookUrl, book.name, book.author, chapterIndex, chapterPos]);
    }

    return await db.delete(_tableName, where: where, whereArgs: whereArgs);
  }

  /// 添加书签
  ///
  /// [bookmark] 书签对象
  /// Returns: 插入的行数
  Future<int> insertBookmark(Bookmark bookmark) async {
    final db = await database;

    // Update book's dur_chapter_time to mark it as modified
    final String? bookUrl = bookmark.bookUrl;
    if (bookUrl != null && bookUrl.isNotEmpty) {
      await _bookRepository.updateBookProgress(
        bookUrl: bookUrl,
        chapterIndex: bookmark.chapterIndex,
        chapterPos: bookmark.chapterPos,
        chapterTitle: bookmark.chapterName,
      );
    }

    return await db.insert(
      _tableName,
      bookmark.toJson(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 更新书签
  ///
  /// [bookmark] 书签对象
  /// Returns: 更新的行数
  Future<int> updateBookmark(Bookmark bookmark) async {
    final db = await database;

    // Update book's dur_chapter_time to mark it as modified
    final String? bookUrl = bookmark.bookUrl;
    if (bookUrl != null && bookUrl.isNotEmpty) {
      await _bookRepository.updateBookProgress(
        bookUrl: bookUrl,
        chapterIndex: bookmark.chapterIndex,
        chapterPos: bookmark.chapterPos,
        chapterTitle: bookmark.chapterName,
      );
    }

    return await db.update(
      _tableName,
      bookmark.toJson(),
      where: 'time = ?',
      whereArgs: [bookmark.time],
    );
  }

  /// 删除书签
  ///
  /// [time] 书签时间戳（主键）
  /// Returns: 删除的行数
  Future<int> deleteBookmark(int time) async {
    final db = await database;

    // Get the bookmark to find the associated book
    final bookmark = await getBookmarkById(time);
    if (bookmark != null) {
      // Update book's dur_chapter_time to mark it as modified
      final String? bookUrl = bookmark.bookUrl;
      if (bookUrl != null && bookUrl.isNotEmpty) {
        await _bookRepository.updateBookProgress(
          bookUrl: bookUrl,
          chapterIndex: bookmark.chapterIndex,
          chapterPos: bookmark.chapterPos,
          chapterTitle: bookmark.chapterName,
        );
      }
    }

    return await db.delete(_tableName, where: 'time = ?', whereArgs: [time]);
  }

  /// 批量删除书签
  ///
  /// [times] 书签时间戳列表
  /// Returns: 删除的行数
  Future<int> deleteBookmarks(List<int> times) async {
    if (times.isEmpty) return 0;

    final db = await database;
    final batch = db.batch();

    for (final time in times) {
      batch.delete(_tableName, where: 'time = ?', whereArgs: [time]);
    }

    final results = await batch.commit();
    return results.fold<int>(0, (sum, result) => sum + (result as int? ?? 0));
  }

  /// 删除指定书籍的所有书签
  ///
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// Returns: 删除的行数
  Future<int> deleteBookmarksByBook(String bookName, String bookAuthor) async {
    final db = await database;

    return await db.delete(
      _tableName,
      where: 'book_name = ? AND book_author = ?',
      whereArgs: [bookName, bookAuthor],
    );
  }

  /// 根据书籍URL删除所有书签
  ///
  /// [bookUrl] 书籍URL
  /// Returns: 删除的行数
  Future<int> deleteBookmarksByBookUrl(String bookUrl) async {
    final db = await database;
    final book = await _bookRepository.getBookByUrl(bookUrl);

    String where = 'book_url = ?';
    final whereArgs = <dynamic>[bookUrl];

    if (book != null) {
      where = '''
        book_url = ?
        OR ((book_url IS NULL OR book_url = '') AND book_name = ? AND book_author = ?)
      ''';
      whereArgs.addAll([book.name, book.author]);
    }

    return await db.delete(_tableName, where: where, whereArgs: whereArgs);
  }

  /// 搜索书签
  ///
  /// [bookName] 书名（可选）
  /// [bookAuthor] 作者（可选）
  /// [keyword] 搜索关键词（在章节名、书本文本、备注中搜索）
  Future<List<Bookmark>> searchBookmarks({
    String? bookName,
    String? bookAuthor,
    required String keyword,
  }) async {
    final db = await database;

    // 构建WHERE子句
    List<String> conditions = [];
    List<dynamic> whereArgs = [];

    if (bookName != null) {
      conditions.add('book_name = ?');
      whereArgs.add(bookName);
    }

    if (bookAuthor != null) {
      conditions.add('book_author = ?');
      whereArgs.add(bookAuthor);
    }

    // 关键词搜索（在章节名、书本文本、备注中搜索）
    if (keyword.isNotEmpty) {
      conditions.add(
        '(chapter_name LIKE ? OR book_text LIKE ? OR content LIKE ?)',
      );
      final searchPattern = '%$keyword%';
      whereArgs.addAll([searchPattern, searchPattern, searchPattern]);
    }

    final whereClause = conditions.isNotEmpty ? conditions.join(' AND ') : null;

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: whereClause,
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'time DESC',
    );

    return maps.map((map) => Bookmark.fromJson(map)).toList();
  }

  /// 检查章节位置是否已有书签
  ///
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// [chapterIndex] 章节索引
  /// [chapterPos] 章节内位置
  Future<Bookmark?> findBookmark({
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required int chapterPos,
    String? bookUrl,
  }) async {
    final db = await database;
    const legacyBook = 'book_name = ? AND book_author = ?';
    final book = bookUrl == null
        ? legacyBook
        : "(book_url = ? OR ((book_url IS NULL OR book_url = '') AND $legacyBook))";

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: '$book AND chapter_index = ? AND chapter_pos = ?',
      whereArgs: [
        ?bookUrl,
        bookName,
        bookAuthor,
        chapterIndex,
        chapterPos,
      ],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Bookmark.fromJson(maps.first);
  }

  /// 获取书签数量
  ///
  /// [bookName] 书名（可选）
  /// [bookAuthor] 作者（可选）
  Future<int> getBookmarkCount({String? bookName, String? bookAuthor}) async {
    String? where;
    List<dynamic>? whereArgs;

    if (bookName != null && bookAuthor != null) {
      where = 'book_name = ? AND book_author = ?';
      whereArgs = [bookName, bookAuthor];
    }

    return await count(_tableName, where: where, whereArgs: whereArgs);
  }

  /// 获取所有书签（不带过滤）
  Future<List<Bookmark>> getAllBookmarks() async {
    return await getBookmarks();
  }

  /// 清空所有书签
  Future<int> clearAllBookmarks() async {
    return await truncate(_tableName);
  }

  /// 根据书籍名称和作者获取书签
  ///
  /// [bookName] 书名
  /// [bookAuthor] 作者
  Future<List<Bookmark>> getBookmarksByBook(
    String bookName,
    String bookAuthor,
  ) async {
    return await getBookmarks(bookName: bookName, bookAuthor: bookAuthor);
  }

  /// 根据时间删除书签
  ///
  /// [time] 书签时间戳
  /// Returns: 删除的行数
  Future<int> deleteByTime(int time) async {
    return await deleteBookmark(time);
  }

  /// 批量插入书签
  ///
  /// [bookmarks] 书签列表
  Future<void> insertBookmarks(List<Bookmark> bookmarks) async {
    if (bookmarks.isEmpty) return;

    final db = await database;
    final batch = db.batch();

    for (final bookmark in bookmarks) {
      batch.insert(
        _tableName,
        bookmark.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  /// 获取书签统计信息
  Future<Map<String, int>> getBookmarkStats() async {
    final db = await database;

    // 获取总书签数
    final totalCount = await count(_tableName);

    // 获取有备注的书签数
    final withContentResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $_tableName WHERE content != ""',
    );
    final withContentCount = Sqflite.firstIntValue(withContentResult) ?? 0;

    // 获取最近7天的书签数
    final sevenDaysAgo = DateTime.now()
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;
    final recentResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $_tableName WHERE time >= ?',
      [sevenDaysAgo],
    );
    final recentCount = Sqflite.firstIntValue(recentResult) ?? 0;

    // 获取不同书籍的数量
    final booksResult = await db.rawQuery(
      'SELECT COUNT(DISTINCT book_name || "-" || book_author) as count FROM $_tableName',
    );
    final booksCount = Sqflite.firstIntValue(booksResult) ?? 0;

    return {
      'total': totalCount,
      'withContent': withContentCount,
      'recent': recentCount,
      'books': booksCount,
    };
  }
}
