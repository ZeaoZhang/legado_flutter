import 'dart:convert';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:sqflite/sqflite.dart';

const localFileDigestKey = 'legado.localFileSha256';

class _SourceChangeCancelled implements Exception {
  const _SourceChangeCancelled();
}

/// 书籍仓储类
class BookRepository extends BaseRepository {
  static const String tableName = 'books';
  static const String bookGroupTableName = 'book_groups';

  BookRepository({super.databaseService});

  /// 获取所有书籍
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async {
    final maps = await query(
      tableName,
      orderBy: orderBy ?? 'dur_chapter_time DESC',
      limit: limit,
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 根据URL获取书籍
  Future<Book?> getBookByUrl(String bookUrl) async {
    final maps = await query(
      tableName,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Book.fromJson(_convertFromDb(maps.first));
  }

  /// 根据名称和作者获取书籍
  Future<Book?> getBookByNameAndAuthor(String name, String author) async {
    final maps = await query(
      tableName,
      where: 'name = ? AND author = ?',
      whereArgs: [name, author],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Book.fromJson(_convertFromDb(maps.first));
  }

  /// 根据分组获取书籍
  Future<List<Book>> getBooksByGroup(int groupId, {String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'group_id = ?',
      whereArgs: [groupId],
      orderBy: orderBy ?? 'name ASC',
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 根据来源获取书籍
  Future<List<Book>> getBooksByOrigin(String origin, {String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'origin = ?',
      whereArgs: [origin],
      orderBy: orderBy ?? 'name ASC',
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 搜索书籍（按名称或作者）
  Future<List<Book>> searchBooks(String keyword, {int? limit}) async {
    final maps = await query(
      tableName,
      where: 'name LIKE ? OR author LIKE ?',
      whereArgs: ['%$keyword%', '%$keyword%'],
      orderBy: 'name ASC',
      limit: limit,
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 根据类型获取书籍
  Future<List<Book>> getBooksByGenre(String genre, {int? limit}) async {
    final maps = await query(
      tableName,
      where: 'kind LIKE ?',
      whereArgs: ['%$genre%'], // Assuming 'kind' field stores genre information
      orderBy: 'name ASC',
      limit: limit,
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 根据作者获取书籍
  Future<List<Book>> getBooksByAuthor(String author, {int? limit}) async {
    final maps = await query(
      tableName,
      where: 'author = ?',
      whereArgs: [author],
      orderBy: 'name ASC',
      limit: limit,
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取最近阅读的书籍
  Future<List<Book>> getRecentBooks({int limit = 10}) async {
    final result = await rawQuery(
      '''
      SELECT b.*
      FROM $tableName b
      LEFT JOIN reading_progress p ON b.book_url = p.book_url
      WHERE (b.dur_chapter_time > 0 AND
             (b.dur_chapter_index > 0 OR b.dur_chapter_pos > 0 OR
              TRIM(COALESCE(b.dur_chapter_title, '')) <> ''))
         OR p.last_read_time > 0
      ORDER BY MAX(b.dur_chapter_time, COALESCE(p.last_read_time, 0)) DESC
      LIMIT ?
    ''',
      [limit],
    );

    return result.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 插入或更新书籍
  Future<void> insertOrUpdateBook(Book book) async {
    await insert(
      tableName,
      await _filterWritableColumns(_convertToDb(book.toJson())),
    );
  }

  /// Switches the book and TOC atomically after checking the original snapshot.
  Future<bool> commitSourceChange(
    Book oldBook,
    Book newBook,
    List<BookChapter> chapters,
    ChapterRepository chapterRepository,
    bool inBookshelf, {
    bool Function()? canCommit,
  }) async {
    const chaptersTable = ChapterRepository.tableName;
    const byUrl = 'book_url = ?';
    final oldArgs = [oldBook.bookUrl];
    final newArgs = [newBook.bookUrl];
    final sameUrl = oldBook.bookUrl == newBook.bookUrl;
    final switched = transaction((txn) async {
      if (canCommit?.call() == false) return false;
      final oldRows = await txn.query(
        tableName,
        where: byUrl,
        whereArgs: oldArgs,
      );
      final oldRow = oldRows.singleOrNull;
      final columns = await _writableBookColumns(txn);
      Map<String, Object?> bookData(Book book) =>
          _onlyWritableColumns(_convertToDb(book.toJson()), columns);
      if ((oldRow != null) != inBookshelf ||
          (oldRow != null &&
              bookData(
                oldBook,
              ).entries.any((entry) => entry.value != oldRow[entry.key]))) {
        throw StateError('原书籍已更新，请重新换源');
      }
      if (!sameUrl &&
          (await txn.query(
            tableName,
            columns: ['book_url'],
            where: byUrl,
            whereArgs: newArgs,
            limit: 1,
          )).isNotEmpty) {
        throw StateError('目标书籍已在书架，无法覆盖其阅读进度');
      }
      if (canCommit?.call() == false) return false;
      if (inBookshelf) {
        if (sameUrl) {
          await txn.update(
            tableName,
            bookData(newBook),
            where: byUrl,
            whereArgs: oldArgs,
          );
        } else {
          await txn.insert(tableName, {...oldRow!, ...bookData(newBook)});
          await txn.delete(tableName, where: byUrl, whereArgs: oldArgs);
          await txn.delete(chaptersTable, where: byUrl, whereArgs: oldArgs);
        }
      }
      await txn.delete(chaptersTable, where: byUrl, whereArgs: newArgs);
      await chapterRepository.insertLocalChapters(txn, chapters);
      await txn.insert(
        'chapter_cache_source_changes',
        {'book_url': newBook.bookUrl},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      if (canCommit?.call() == false) throw const _SourceChangeCancelled();
      return true;
    });
    try {
      return await switched;
    } on _SourceChangeCancelled {
      return false;
    }
  }

  /// Queues restore records in the caller's atomic backup batch.
  Future<void> queueBackupBooks(
    DatabaseExecutor txn,
    Batch batch,
    List<Book> books,
    List<BookGroup> groups,
  ) async {
    for (final group in groups) {
      batch.insert(
        bookGroupTableName,
        _convertGroupToDb(group.toJson()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    if (books.isEmpty) return;
    final columns = await _writableBookColumns(txn);
    for (final book in books) {
      batch.insert(
        tableName,
        _onlyWritableColumns(_convertToDb(book.toJson()), columns),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<List<Book>> getLocalBooksByDigest(String digest) async {
    final rows = await query(
      tableName,
      where: 'origin = ? AND variable LIKE ?',
      whereArgs: ['local', '%$digest%'],
      orderBy: 'book_url ASC',
    );
    return rows
        .map((row) => Book.fromJson(_convertFromDb(row)))
        .where((book) => book.variableMap[localFileDigestKey] == digest)
        .toList();
  }

  /// Recheck identity transactionally without replacing the book or its state.
  Future<Book> reattachLocalBook(
    Book book,
    List<BookChapter> chapters,
    ChapterRepository chapterRepository, {
    Book? confirmedLegacyBook,
  }) => transaction((txn) async {
    final rows = await txn.query(
      tableName,
      where: 'book_url = ?',
      whereArgs: [book.bookUrl],
    );
    final stored = rows.isEmpty
        ? null
        : Book.fromJson(_convertFromDb(rows.single));
    final digest = book.variableMap[localFileDigestKey];
    if (stored == null || stored.origin != 'local' || digest == null) {
      throw StateError('Local book identity changed');
    }
    final storedDigest = stored.variableMap[localFileDigestKey];
    var attached = stored;
    if (confirmedLegacyBook != null) {
      if (storedDigest?.isNotEmpty == true ||
          stored.bookUrl != confirmedLegacyBook.bookUrl ||
          stored.name != confirmedLegacyBook.name ||
          stored.author != confirmedLegacyBook.author) {
        throw StateError('Legacy book identity changed');
      }
      final variable = jsonEncode({
        ...stored.variableMap,
        localFileDigestKey: digest,
      });
      await txn.update(
        tableName,
        {'variable': variable},
        where: 'book_url = ?',
        whereArgs: [stored.bookUrl],
      );
      attached = stored.copyWith(variable: variable);
    } else if (storedDigest != digest) {
      throw StateError('Local book identity changed');
    }
    await chapterRepository.restoreLocalChaptersIfMissing(
      txn,
      book.bookUrl,
      chapters,
    );
    return attached;
  });

  /// Commit the local book and its table of contents together. A collision
  /// must not replace an existing book or its reading progress.
  Future<Book> insertLocalBook(
    Book book,
    List<BookChapter> chapters,
    ChapterRepository chapterRepository,
  ) async {
    final data = await _filterWritableColumns(_convertToDb(book.toJson()));
    return transaction((txn) async {
      await txn.insert(tableName, data);
      await chapterRepository.insertLocalChapters(txn, chapters);
      final rows = await txn.query(
        tableName,
        where: 'book_url = ?',
        whereArgs: [book.bookUrl],
      );
      return Book.fromJson(_convertFromDb(rows.single));
    });
  }

  /// Add a verified online book and its directory in one transaction.
  /// An existing shelf row owns its directory and progress.
  Future<Book?> insertVerifiedBook(
    Book book,
    List<BookChapter> chapters,
    ChapterRepository chapterRepository, {
    required void Function() checkActive,
  }) async {
    final data = await _filterWritableColumns(_convertToDb(book.toJson()));
    return transaction((txn) async {
      checkActive();
      final rows = await txn.query(
        tableName,
        where: 'book_url = ?',
        whereArgs: [book.bookUrl],
        limit: 1,
      );
      checkActive();
      if (rows.isNotEmpty) return Book.fromJson(_convertFromDb(rows.single));
      await txn.insert(tableName, data);
      await txn.delete(
        ChapterRepository.tableName,
        where: 'book_url = ?',
        whereArgs: [book.bookUrl],
      );
      await chapterRepository.insertLocalChapters(txn, chapters);
      checkActive();
      return null;
    });
  }

  /// Returns true only if this call inserted the book, without replacing progress.
  Future<bool> insertBookIfAbsent(Book book) async {
    final data = await _filterWritableColumns(_convertToDb(book.toJson()));
    final db = await database;
    final placeholders = List.filled(data.length, '?').join(', ');
    // Keep the existence check and insert in one SQLite write statement.
    final changed = await db.rawUpdate(
      'INSERT INTO $tableName (${data.keys.join(', ')}) '
      'SELECT $placeholders WHERE NOT EXISTS '
      '(SELECT 1 FROM $tableName WHERE book_url = ?)',
      [...data.values, book.bookUrl],
    );
    return changed == 1;
  }

  /// 批量插入或更新书籍
  Future<void> insertOrUpdateBooks(List<Book> books) async {
    await insertBatch(
      tableName,
      await Future.wait(
        books.map(
          (book) => _filterWritableColumns(_convertToDb(book.toJson())),
        ),
      ),
    );
  }

  /// 更新书籍
  Future<int> updateBook(Book book) async {
    return await update(
      tableName,
      await _filterWritableColumns(_convertToDb(book.toJson())),
      where: 'book_url = ?',
      whereArgs: [book.bookUrl],
    );
  }

  /// 更新书籍阅读进度
  Future<int> updateBookProgress({
    required String bookUrl,
    required int chapterIndex,
    required int chapterPos,
    String? chapterTitle,
  }) async {
    final data = <String, dynamic>{
      'dur_chapter_index': chapterIndex,
      'dur_chapter_pos': chapterPos,
      'dur_chapter_time': DateTime.now().millisecondsSinceEpoch,
    };
    if (chapterTitle != null) {
      data['dur_chapter_title'] = chapterTitle;
    }

    return await update(
      tableName,
      data,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  /// 更新自定义封面
  ///
  /// [bookUrl] 书籍URL
  /// [customCoverUrl] 自定义封面URL，传null表示清除自定义封面
  /// 返回受影响的行数
  Future<int> updateCustomCover(String bookUrl, String? customCoverUrl) async {
    return await update(
      tableName,
      {'custom_cover_url': customCoverUrl},
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  /// 清除自定义封面
  ///
  /// [bookUrl] 书籍URL
  /// 返回受影响的行数
  Future<int> clearCustomCover(String bookUrl) async {
    return await updateCustomCover(bookUrl, null);
  }

  /// 删除书籍
  Future<int> deleteBook(String bookUrl) async {
    return await delete(tableName, where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  /// 批量删除书籍
  Future<int> deleteBooks(List<String> bookUrls) async {
    if (bookUrls.isEmpty) return 0;

    final placeholders = List.filled(bookUrls.length, '?').join(',');
    return await delete(
      tableName,
      where: 'book_url IN ($placeholders)',
      whereArgs: bookUrls,
    );
  }

  /// 获取书籍数量
  Future<int> getBookCount() async {
    return await count(tableName);
  }

  /// 根据分组获取书籍数量
  Future<int> getBookCountByGroup(int groupId) async {
    return await count(tableName, where: 'group_id = ?', whereArgs: [groupId]);
  }

  /// 获取本地书籍数量
  Future<int> getLocalBookCount() async {
    return await count(tableName, where: 'origin = ?', whereArgs: ['local']);
  }

  /// 获取网络书籍数量
  Future<int> getNetworkBookCount() async {
    return await count(tableName, where: 'origin != ?', whereArgs: ['local']);
  }

  /// 检查书籍是否存在
  Future<bool> bookExists(String bookUrl) async {
    return await exists(tableName, where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  // ===== 书架管理专用方法 =====

  /// 带筛选条件的查询书籍
  Future<List<Book>> getBooksWithFilter({
    int? groupId,
    String? origin,
    int? type,
    String? keyword,
    String? orderBy,
  }) async {
    final whereConditions = <String>[];
    final whereArgs = <dynamic>[];

    if (groupId != null) {
      whereConditions.add('group_id = ?');
      whereArgs.add(groupId);
    }

    if (origin != null) {
      whereConditions.add('origin = ?');
      whereArgs.add(origin);
    }

    if (type != null) {
      whereConditions.add('type = ?');
      whereArgs.add(type);
    }

    if (keyword != null && keyword.isNotEmpty) {
      whereConditions.add('(name LIKE ? OR author LIKE ?)');
      whereArgs.add('%$keyword%');
      whereArgs.add('%$keyword%');
    }

    final maps = await query(
      tableName,
      where: whereConditions.isEmpty ? null : whereConditions.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: orderBy ?? 'dur_chapter_time DESC',
    );

    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 批量更新书籍分组
  Future<int> batchUpdateGroup(List<String> bookUrls, int groupId) async {
    if (bookUrls.isEmpty) return 0;

    final placeholders = List.filled(bookUrls.length, '?').join(',');
    return await update(
      tableName,
      {'group_id': groupId},
      where: 'book_url IN ($placeholders)',
      whereArgs: bookUrls,
    );
  }

  /// 批量更新书籍排序
  Future<void> batchUpdateOrder(Map<String, int> bookOrderMap) async {
    if (bookOrderMap.isEmpty) return;

    final db = await database;
    final batch = db.batch();

    for (final entry in bookOrderMap.entries) {
      batch.update(
        tableName,
        {'order': entry.value},
        where: 'book_url = ?',
        whereArgs: [entry.key],
      );
    }

    await batch.commit(noResult: true);
  }

  /// 批量更新书籍字段
  Future<int> batchUpdateField(
    List<String> bookUrls,
    String fieldName,
    dynamic value,
  ) async {
    if (bookUrls.isEmpty) return 0;

    final placeholders = List.filled(bookUrls.length, '?').join(',');
    return await update(
      tableName,
      {fieldName: value},
      where: 'book_url IN ($placeholders)',
      whereArgs: bookUrls,
    );
  }

  /// 获取书籍的所有唯一书源
  Future<List<String>> getUniqueOrigins() async {
    final result = await rawQuery(
      'SELECT DISTINCT origin FROM $tableName ORDER BY origin',
      [],
    );
    return result.map((row) => row['origin'] as String).toList();
  }

  /// 获取所有唯一类型
  Future<List<int>> getUniqueTypes() async {
    final result = await rawQuery(
      'SELECT DISTINCT type FROM $tableName ORDER BY type',
      [],
    );
    return result.map((row) => row['type'] as int).toList();
  }

  /// 获取自上次同步以来已修改的书籍
  Future<List<Book>> getModifiedBooks(DateTime since) async {
    final maps = await query(
      tableName,
      where: 'dur_chapter_time > ?',
      whereArgs: [since.millisecondsSinceEpoch],
    );
    return maps.map((map) => Book.fromJson(_convertFromDb(map))).toList();
  }

  /// 更新书籍的最后同步时间
  Future<int> updateLastSyncTime(String bookUrl) async {
    return await update(
      tableName,
      {'last_sync_time': DateTime.now().millisecondsSinceEpoch},
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  // ===== 书籍分组相关方法 =====

  /// 获取所有分组
  Future<List<BookGroup>> getAllGroups({String? orderBy}) async {
    final maps = await query(
      bookGroupTableName,
      orderBy: orderBy ?? 'order_num ASC',
    );
    return maps
        .map((map) => BookGroup.fromJson(_convertGroupFromDb(map)))
        .toList();
  }

  /// 获取显示的分组
  Future<List<BookGroup>> getVisibleGroups({String? orderBy}) async {
    final maps = await query(
      bookGroupTableName,
      where: 'show = ?',
      whereArgs: [1],
      orderBy: orderBy ?? 'order_num ASC',
    );
    return maps
        .map((map) => BookGroup.fromJson(_convertGroupFromDb(map)))
        .toList();
  }

  /// 根据ID获取分组
  Future<BookGroup?> getGroupById(int groupId) async {
    final maps = await query(
      bookGroupTableName,
      where: 'group_id = ?',
      whereArgs: [groupId],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return BookGroup.fromJson(_convertGroupFromDb(maps.first));
  }

  /// 插入或更新分组
  Future<void> insertOrUpdateGroup(BookGroup group) async {
    await insert(bookGroupTableName, _convertGroupToDb(group.toJson()));
  }

  /// 删除分组
  Future<int> deleteGroup(int groupId) async {
    // 同时更新该分组下的书籍为未分组状态
    await update(
      tableName,
      {'group_id': 0},
      where: 'group_id = ?',
      whereArgs: [groupId],
    );

    return await delete(
      bookGroupTableName,
      where: 'group_id = ?',
      whereArgs: [groupId],
    );
  }

  /// 获取分组数量
  Future<int> getGroupCount() async {
    return await count(bookGroupTableName);
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'book_url': dbMap['book_url'],
      'toc_url': dbMap['toc_url'],
      'origin': dbMap['origin'],
      'origin_name': dbMap['origin_name'],
      'name': dbMap['name'],
      'author': dbMap['author'],
      'kind': dbMap['kind'],
      'custom_tag': dbMap['custom_tag'],
      'cover_url': dbMap['cover_url'],
      'custom_cover_url': dbMap['custom_cover_url'],
      'intro': dbMap['intro'],
      'custom_intro': dbMap['custom_intro'],
      'charset': dbMap['charset'],
      'type': dbMap['type'],
      'group': dbMap['group_id'],
      'latest_chapter_title': dbMap['latest_chapter_title'],
      'latest_chapter_time': dbMap['latest_chapter_time'],
      'last_check_time': dbMap['last_check_time'],
      'last_check_count': dbMap['last_check_count'],
      'total_chapter_num': dbMap['total_chapter_num'],
      'dur_chapter_title': dbMap['dur_chapter_title'],
      'dur_chapter_index': dbMap['dur_chapter_index'],
      'dur_chapter_pos': dbMap['dur_chapter_pos'],
      'dur_chapter_time': dbMap['dur_chapter_time'],
      'word_count': dbMap['word_count'],
      'can_update': dbMap['can_update'] == 1,
      'order': dbMap['order_num'],
      'variable': dbMap['variable'],
      'sync_time': dbMap['last_sync_time'],
      'toc_rule': dbMap['toc_rule'],
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> bookMap) {
    return {
      'book_url': bookMap['book_url'],
      'toc_url': bookMap['toc_url'] ?? '',
      'origin': bookMap['origin'] ?? 'local',
      'origin_name': bookMap['origin_name'] ?? '',
      'name': bookMap['name'] ?? '',
      'author': bookMap['author'] ?? '',
      'kind': bookMap['kind'],
      'custom_tag': bookMap['custom_tag'],
      'cover_url': bookMap['cover_url'],
      'custom_cover_url': bookMap['custom_cover_url'],
      'intro': bookMap['intro'],
      'custom_intro': bookMap['custom_intro'],
      'charset': bookMap['charset'],
      'type': bookMap['type'] ?? 0,
      'group_id': bookMap['group'] ?? 0,
      'latest_chapter_title': bookMap['latest_chapter_title'],
      'latest_chapter_time': bookMap['latest_chapter_time'] ?? 0,
      'last_check_time': bookMap['last_check_time'] ?? 0,
      'last_check_count': bookMap['last_check_count'] ?? 0,
      'total_chapter_num': bookMap['total_chapter_num'] ?? 0,
      'dur_chapter_title': bookMap['dur_chapter_title'],
      'dur_chapter_index': bookMap['dur_chapter_index'] ?? 0,
      'dur_chapter_pos': bookMap['dur_chapter_pos'] ?? 0,
      'dur_chapter_time': bookMap['dur_chapter_time'] ?? 0,
      'word_count': bookMap['word_count'],
      'can_update': (bookMap['can_update'] ?? true) ? 1 : 0,
      'order_num': bookMap['order'] ?? 0,
      'variable': bookMap['variable'],
      'last_sync_time': bookMap['sync_time'] ?? 0,
      'toc_rule': bookMap['toc_rule'],
    };
  }

  Future<Map<String, dynamic>> _filterWritableColumns(
    Map<String, dynamic> data,
  ) async =>
      _onlyWritableColumns(data, await _writableBookColumns(await database));

  Future<Set<String>> _writableBookColumns(DatabaseExecutor db) async =>
      (await db.rawQuery(
        'PRAGMA table_info($tableName)',
      )).map((row) => row['name'] as String).toSet();

  Map<String, dynamic> _onlyWritableColumns(
    Map<String, dynamic> data,
    Set<String> columns,
  ) => Map<String, dynamic>.fromEntries(
    data.entries.where((entry) => columns.contains(entry.key)),
  );

  Map<String, dynamic> _convertGroupFromDb(Map<String, dynamic> dbMap) {
    return {
      'group_id': dbMap['group_id'],
      'group_name': dbMap['group_name'],
      'cover': dbMap['cover'],
      'order': dbMap['order_num'],
      'enable_refresh': dbMap['enable_refresh'] == 1,
      'show': dbMap['show'] == 1,
      'book_sort': dbMap['book_sort'],
    };
  }

  Map<String, dynamic> _convertGroupToDb(Map<String, dynamic> groupMap) {
    return {
      'group_id': groupMap['group_id'],
      'group_name': groupMap['group_name'] ?? '',
      'cover': groupMap['cover'],
      'order_num': groupMap['order'] ?? 0,
      'enable_refresh': (groupMap['enable_refresh'] == true) ? 1 : 0,
      'show': (groupMap['show'] == true) ? 1 : 0,
      'book_sort': groupMap['book_sort'] ?? -1,
    };
  }
}
