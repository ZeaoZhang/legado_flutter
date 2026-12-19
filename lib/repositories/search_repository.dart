import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_keyword.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 搜索仓储类
/// 管理搜索结果和搜索历史
class SearchRepository extends BaseRepository {
  SearchRepository({super.databaseService});

  static const String searchBookTable = 'search_books';
  static const String searchKeywordTable = 'search_keywords';

  // ===== 搜索书籍相关方法 =====

  /// 获取所有搜索书籍
  Future<List<SearchBook>> getAll({String? orderBy, int? limit}) async {
    final maps = await query(
      searchBookTable,
      orderBy: orderBy ?? 'time DESC',
      limit: limit,
    );
    return maps
        .map((map) => SearchBook.fromJson(_convertSearchBookFromDb(map)))
        .toList();
  }

  /// 根据书籍URL获取搜索书籍
  Future<SearchBook?> getSearchBook(String bookUrl) async {
    final maps = await query(
      searchBookTable,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return SearchBook.fromJson(_convertSearchBookFromDb(maps.first));
  }

  /// 根据名称和作者获取搜索书籍（来源于启用的书源）
  Future<SearchBook?> getFirstByNameAuthor(String name, String author) async {
    final result = await rawQuery(
      '''
      SELECT * FROM $searchBookTable
      WHERE name = ? AND author = ?
      AND origin IN (SELECT book_source_url FROM book_sources WHERE enabled = 1)
      ORDER BY origin_order ASC
      LIMIT 1
      ''',
      [name, author],
    );

    if (result.isEmpty) return null;
    return SearchBook.fromJson(_convertSearchBookFromDb(result.first));
  }

  /// 搜索书籍（按名称或作者）
  Future<List<SearchBook>> searchBooks(
    String query, {
    String? origin,
    String? orderBy,
    int? limit,
  }) async {
    String whereClause = '(name LIKE ? OR author LIKE ?)';
    List<dynamic> whereArgs = ['%$query%', '%$query%'];

    if (origin != null) {
      whereClause += ' AND origin = ?';
      whereArgs.add(origin);
    }

    final maps = await this.query(
      searchBookTable,
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: orderBy ?? 'origin_order ASC, time DESC',
      limit: limit,
    );

    return maps
        .map((map) => SearchBook.fromJson(_convertSearchBookFromDb(map)))
        .toList();
  }

  /// 换源查询（根据书名作者获取所有来源的书籍）
  Future<List<SearchBook>> changeSource(
    String name,
    String author, {
    String? sourceGroup,
    String? keyword,
  }) async {
    String sql;
    List<dynamic> args;

    if (keyword != null && keyword.isNotEmpty) {
      // 带关键词搜索
      sql =
          '''
        SELECT
          t1.name, t1.author, t1.origin, t1.origin_name, t1.cover_url, t1.book_url,
          t1.type, t1.time, t1.intro, t1.kind, t1.latest_chapter_title, t1.toc_url,
          t1.variable, t1.word_count, t2.weight as origin_order
        FROM $searchBookTable as t1
        INNER JOIN book_sources as t2 ON t1.origin = t2.book_source_url
        WHERE t1.name = ? AND t1.author LIKE ?
        AND t2.enabled = 1
        AND (t1.origin_name LIKE ? OR t1.latest_chapter_title LIKE ?)
        ${sourceGroup != null ? "AND (t2.book_source_group = ? OR t2.book_source_group LIKE ? OR t2.book_source_group LIKE ? OR t2.book_source_group LIKE ?)" : ""}
        ORDER BY t2.weight DESC, t2.book_source_name ASC
      ''';

      args = [name, '%$author%', '%$keyword%', '%$keyword%'];
      if (sourceGroup != null) {
        args.addAll([
          sourceGroup,
          '$sourceGroup,%',
          '%,$sourceGroup',
          '%,$sourceGroup,%',
        ]);
      }
    } else {
      // 不带关键词搜索
      sql =
          '''
        SELECT
          t1.name, t1.author, t1.origin, t1.origin_name, t1.cover_url, t1.book_url,
          t1.type, t1.time, t1.intro, t1.kind, t1.latest_chapter_title, t1.toc_url,
          t1.variable, t1.word_count, t2.weight as origin_order
        FROM $searchBookTable as t1
        INNER JOIN book_sources as t2 ON t1.origin = t2.book_source_url
        WHERE t1.name = ? AND t1.author LIKE ?
        AND t2.enabled = 1
        ${sourceGroup != null ? "AND (t2.book_source_group = ? OR t2.book_source_group LIKE ? OR t2.book_source_group LIKE ? OR t2.book_source_group LIKE ?)" : ""}
        ORDER BY t2.weight DESC, t2.book_source_name ASC
      ''';

      args = [name, '%$author%'];
      if (sourceGroup != null) {
        args.addAll([
          sourceGroup,
          '$sourceGroup,%',
          '%,$sourceGroup',
          '%,$sourceGroup,%',
        ]);
      }
    }

    final result = await rawQuery(sql, args);
    return result
        .map((map) => SearchBook.fromJson(_convertSearchBookFromDb(map)))
        .toList();
  }

  /// 获取有封面的启用书源搜索结果
  Future<List<SearchBook>> getEnableHasCover(String name, String author) async {
    const sql =
        '''
      SELECT
        t1.name, t1.author, t1.origin, t1.origin_name, t1.cover_url, t1.book_url,
        t1.type, t1.time, t1.intro, t1.kind, t1.latest_chapter_title, t1.toc_url,
        t1.variable, t1.word_count, t2.weight as origin_order
      FROM $searchBookTable as t1
      INNER JOIN book_sources as t2 ON t1.origin = t2.book_source_url
      WHERE t1.name = ? AND t1.author = ?
      AND t1.cover_url IS NOT NULL AND t1.cover_url != ''
      AND t2.enabled = 1
      ORDER BY t2.weight DESC
    ''';

    final result = await rawQuery(sql, [name, author]);
    return result
        .map((map) => SearchBook.fromJson(_convertSearchBookFromDb(map)))
        .toList();
  }

  /// 插入或更新搜索书籍
  Future<void> insertOrUpdateSearchBook(SearchBook book) async {
    await insert(searchBookTable, _convertSearchBookToDb(book.toJson()));
  }

  /// 批量插入或更新搜索书籍
  Future<void> insertOrUpdateSearchBooks(List<SearchBook> books) async {
    await insertBatch(
      searchBookTable,
      books.map((book) => _convertSearchBookToDb(book.toJson())).toList(),
    );
  }

  /// 更新搜索书籍
  Future<int> updateSearchBook(SearchBook book) async {
    return await update(
      searchBookTable,
      _convertSearchBookToDb(book.toJson()),
      where: 'book_url = ? AND origin = ?',
      whereArgs: [book.bookUrl, book.origin],
    );
  }

  /// 删除搜索书籍
  Future<int> deleteSearchBook(String bookUrl, String origin) async {
    return await delete(
      searchBookTable,
      where: 'book_url = ? AND origin = ?',
      whereArgs: [bookUrl, origin],
    );
  }

  /// 清除指定书籍的所有搜索结果
  Future<int> clearSearchBooks(String name, String author) async {
    return await delete(
      searchBookTable,
      where: 'name = ? AND author = ?',
      whereArgs: [name, author],
    );
  }

  /// 清除指定书源的搜索结果
  Future<int> clearSearchBooksByOrigin(String origin) async {
    return await delete(
      searchBookTable,
      where: 'origin = ?',
      whereArgs: [origin],
    );
  }

  /// 清除过期的搜索结果
  Future<int> clearExpiredSearchBooks({int days = 7}) async {
    final threshold =
        DateTime.now().millisecondsSinceEpoch - (days * 24 * 60 * 60 * 1000);
    return await delete(
      searchBookTable,
      where: 'time < ?',
      whereArgs: [threshold],
    );
  }

  /// 清空所有搜索书籍
  Future<int> clearAllSearchBooks() async {
    return await truncate(searchBookTable);
  }

  /// 删除所有搜索书籍（别名方法）
  Future<int> deleteAll() async {
    return clearAllSearchBooks();
  }

  /// 获取搜索书籍数量
  Future<int> getSearchBookCount() async {
    return await count(searchBookTable);
  }

  /// 获取指定书籍的搜索结果数量
  Future<int> getSearchBookCountByNameAuthor(String name, String author) async {
    return await count(
      searchBookTable,
      where: 'name = ? AND author = ?',
      whereArgs: [name, author],
    );
  }

  // ===== 搜索关键词相关方法 =====

  /// 获取所有搜索关键词
  Future<List<SearchKeyword>> getAllKeywords() async {
    final maps = await query(searchKeywordTable);
    return maps
        .map((map) => SearchKeyword.fromJson(_convertKeywordFromDb(map)))
        .toList();
  }

  /// 根据关键词获取
  Future<SearchKeyword?> getKeyword(String word) async {
    final maps = await query(
      searchKeywordTable,
      where: 'word = ?',
      whereArgs: [word],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return SearchKeyword.fromJson(_convertKeywordFromDb(maps.first));
  }

  /// 按使用次数排序获取关键词
  Future<List<SearchKeyword>> getKeywordsByUsage({int? limit}) async {
    final maps = await query(
      searchKeywordTable,
      orderBy: 'usage DESC',
      limit: limit,
    );
    return maps
        .map((map) => SearchKeyword.fromJson(_convertKeywordFromDb(map)))
        .toList();
  }

  /// 按时间排序获取关键词
  Future<List<SearchKeyword>> getKeywordsByTime({int? limit}) async {
    final maps = await query(
      searchKeywordTable,
      orderBy: 'last_use_time DESC',
      limit: limit,
    );
    return maps
        .map((map) => SearchKeyword.fromJson(_convertKeywordFromDb(map)))
        .toList();
  }

  /// 搜索关键词
  Future<List<SearchKeyword>> searchKeywords(String query, {int? limit}) async {
    final maps = await this.query(
      searchKeywordTable,
      where: 'word LIKE ?',
      whereArgs: ['%$query%'],
      orderBy: 'usage DESC',
      limit: limit,
    );
    return maps
        .map((map) => SearchKeyword.fromJson(_convertKeywordFromDb(map)))
        .toList();
  }

  /// 插入或更新搜索关键词
  Future<void> insertOrUpdateKeyword(SearchKeyword keyword) async {
    await insert(searchKeywordTable, _convertKeywordToDb(keyword.toJson()));
  }

  /// 记录搜索（新增或更新关键词使用次数）
  Future<void> recordSearch(String word) async {
    final existing = await getKeyword(word);

    if (existing != null) {
      // 更新使用次数和时间
      final updated = existing.incrementUsage();
      await insertOrUpdateKeyword(updated);
    } else {
      // 新增关键词
      final newKeyword = SearchKeyword.create(word);
      await insertOrUpdateKeyword(newKeyword);
    }
  }

  /// 更新关键词
  Future<int> updateKeyword(SearchKeyword keyword) async {
    return await update(
      searchKeywordTable,
      _convertKeywordToDb(keyword.toJson()),
      where: 'word = ?',
      whereArgs: [keyword.word],
    );
  }

  /// 删除关键词
  Future<int> deleteKeyword(String word) async {
    return await delete(
      searchKeywordTable,
      where: 'word = ?',
      whereArgs: [word],
    );
  }

  /// 批量删除关键词
  Future<int> deleteKeywords(List<String> words) async {
    if (words.isEmpty) return 0;

    final placeholders = List.filled(words.length, '?').join(',');
    return await delete(
      searchKeywordTable,
      where: 'word IN ($placeholders)',
      whereArgs: words,
    );
  }

  /// 清空所有搜索关键词
  Future<int> clearAllKeywords() async {
    return await truncate(searchKeywordTable);
  }

  /// 清理旧的搜索关键词（保留最近N天）
  Future<int> clearOldKeywords({int days = 30}) async {
    final threshold =
        DateTime.now().millisecondsSinceEpoch - (days * 24 * 60 * 60 * 1000);
    return await delete(
      searchKeywordTable,
      where: 'last_use_time < ?',
      whereArgs: [threshold],
    );
  }

  /// 清理低频关键词（使用次数少于阈值）
  Future<int> clearLowFrequencyKeywords({int minUsage = 2}) async {
    return await delete(
      searchKeywordTable,
      where: 'usage < ?',
      whereArgs: [minUsage],
    );
  }

  /// 获取热门搜索关键词
  Future<List<SearchKeyword>> getHotKeywords({
    int limit = 10,
    int minUsage = 3,
  }) async {
    final maps = await query(
      searchKeywordTable,
      where: 'usage >= ?',
      whereArgs: [minUsage],
      orderBy: 'usage DESC',
      limit: limit,
    );
    return maps
        .map((map) => SearchKeyword.fromJson(_convertKeywordFromDb(map)))
        .toList();
  }

  /// 获取最近搜索关键词
  Future<List<SearchKeyword>> getRecentKeywords({int limit = 10}) async {
    return await getKeywordsByTime(limit: limit);
  }

  /// 获取关键词数量
  Future<int> getKeywordCount() async {
    return await count(searchKeywordTable);
  }

  /// 检查关键词是否存在
  Future<bool> keywordExists(String word) async {
    return await exists(
      searchKeywordTable,
      where: 'word = ?',
      whereArgs: [word],
    );
  }

  // ===== 统计信息 =====

  /// 获取搜索统计信息
  Future<Map<String, dynamic>> getSearchStatistics() async {
    final keywordCount = await getKeywordCount();
    final searchBookCount = await getSearchBookCount();

    // 获取热门关键词
    final hotKeywords = await getHotKeywords(limit: 5);

    // 获取最近搜索
    final recentKeywords = await getRecentKeywords(limit: 5);

    // 计算平均使用次数
    final allKeywords = await getAllKeywords();
    final totalUsage = allKeywords.fold<int>(0, (sum, k) => sum + k.usage);
    final avgUsage = keywordCount > 0 ? totalUsage / keywordCount : 0.0;

    return {
      'keyword_count': keywordCount,
      'search_book_count': searchBookCount,
      'avg_usage': avgUsage.toStringAsFixed(2),
      'total_usage': totalUsage,
      'hot_keywords': hotKeywords
          .map((k) => {'word': k.word, 'usage': k.usage})
          .toList(),
      'recent_keywords': recentKeywords
          .map((k) => {'word': k.word, 'time': k.formattedLastUseTime})
          .toList(),
    };
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertSearchBookFromDb(Map<String, dynamic> dbMap) {
    return {
      'book_url': dbMap['book_url'],
      'name': dbMap['name'],
      'author': dbMap['author'],
      'kind': dbMap['kind'],
      'origin_name': dbMap['origin_name'],
      'origin': dbMap['origin'],
      'cover_url': dbMap['cover_url'],
      'intro': dbMap['intro'],
      'word_count': dbMap['word_count'],
      'latest_chapter_title': dbMap['latest_chapter_title'],
      'toc_url': dbMap['toc_url'],
      'time': dbMap['time'],
      'type': dbMap['type'],
      'origin_order': dbMap['origin_order'],
      'variable': dbMap['variable'],
    };
  }

  Map<String, dynamic> _convertSearchBookToDb(Map<String, dynamic> bookMap) {
    return {
      'book_url': bookMap['book_url'],
      'name': bookMap['name'] ?? '',
      'author': bookMap['author'] ?? '',
      'kind': bookMap['kind'],
      'origin_name': bookMap['origin_name'] ?? '',
      'origin': bookMap['origin'] ?? '',
      'cover_url': bookMap['cover_url'],
      'intro': bookMap['intro'],
      'word_count': bookMap['word_count'],
      'latest_chapter_title': bookMap['latest_chapter_title'],
      'toc_url': bookMap['toc_url'],
      'time': bookMap['time'],
      'type': bookMap['type'] ?? 0,
      'origin_order': bookMap['origin_order'] ?? 0,
      'variable': bookMap['variable'],
    };
  }

  Map<String, dynamic> _convertKeywordFromDb(Map<String, dynamic> dbMap) {
    return {
      'word': dbMap['word'],
      'usage': dbMap['usage'],
      'last_use_time': dbMap['last_use_time'],
    };
  }

  Map<String, dynamic> _convertKeywordToDb(Map<String, dynamic> keywordMap) {
    return {
      'word': keywordMap['word'],
      'usage': keywordMap['usage'] ?? 1,
      'last_use_time': keywordMap['last_use_time'],
    };
  }

  // ===== 维护方法 =====

  /// 优化搜索数据（清理过期+低频+压缩数据库）
  Future<void> optimizeSearchData() async {
    await clearExpiredSearchBooks();
    await clearOldKeywords();
    await clearLowFrequencyKeywords();
    await execute('VACUUM');
  }
}
