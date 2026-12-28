import 'package:dio/dio.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:sqflite/sqflite.dart';

/// 章节仓储类
class ChapterRepository extends BaseRepository {
  ChapterRepository({super.databaseService});
  static const String tableName = 'book_chapters';

  /// Media routing needs only the current chapter's links. Retain the old
  /// list-position semantics for imported TOCs with non-contiguous indices.
  Future<List<String>> getChapterMediaUrls(String bookUrl, int position) async {
    Future<List<Map<String, dynamic>>> at(int offset) => query(
      tableName,
      columns: const ['resource_url', 'url'],
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      orderBy: 'index_num ASC',
      limit: 1,
      offset: offset,
    );
    var rows = await at(position < 0 ? 0 : position);
    if (rows.isEmpty && position > 0) rows = await at(0);
    if (rows.isEmpty) return const [];
    final row = rows.first;
    return [
      for (final url in [row['resource_url'], row['url']])
        if (url is String && url.isNotEmpty) url,
    ];
  }

  /// 获取书籍的所有章节
  Future<List<BookChapter>> getChaptersByBookUrl(
    String bookUrl, {
    String? orderBy,
  }) async {
    final maps = await query(
      tableName,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      orderBy: orderBy ?? 'index_num ASC',
    );
    return maps
        .map((map) => BookChapter.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 根据索引获取章节
  Future<BookChapter?> getChapterByIndex(String bookUrl, int index) async {
    final maps = await query(
      tableName,
      where: 'book_url = ? AND index_num = ?',
      whereArgs: [bookUrl, index],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return BookChapter.fromJson(_convertFromDb(maps.first));
  }

  /// 根据章节URL获取章节
  Future<BookChapter?> getChapterByUrl(
    String bookUrl,
    String chapterUrl,
  ) async {
    final maps = await query(
      tableName,
      where: 'book_url = ? AND url = ?',
      whereArgs: [bookUrl, chapterUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return BookChapter.fromJson(_convertFromDb(maps.first));
  }

  /// 通用获取方法（根据书籍URL和章节索引）
  /// 这是Android版本中使用的方法签名，与getChapterByIndex相同
  Future<BookChapter?> get(String bookUrl, int index) async {
    return await getChapterByIndex(bookUrl, index);
  }

  /// 获取章节范围
  Future<List<BookChapter>> getChaptersRange(
    String bookUrl, {
    required int startIndex,
    required int endIndex,
  }) async {
    final maps = await query(
      tableName,
      where: 'book_url = ? AND index_num >= ? AND index_num <= ?',
      whereArgs: [bookUrl, startIndex, endIndex],
      orderBy: 'index_num ASC',
    );
    return maps
        .map((map) => BookChapter.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 获取已缓存的章节
  Future<List<BookChapter>> getCachedChapters(String bookUrl) async {
    final maps = await query(
      tableName,
      where: 'book_url = ? AND is_cached = ?',
      whereArgs: [bookUrl, 1],
      orderBy: 'index_num ASC',
    );
    return maps
        .map((map) => BookChapter.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 获取未缓存的章节
  Future<List<BookChapter>> getUncachedChapters(String bookUrl) async {
    final maps = await query(
      tableName,
      where: 'book_url = ? AND is_cached = ?',
      whereArgs: [bookUrl, 0],
      orderBy: 'index_num ASC',
    );
    return maps
        .map((map) => BookChapter.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 搜索章节
  Future<List<BookChapter>> searchChapters(
    String bookUrl,
    String keyword,
  ) async {
    final maps = await query(
      tableName,
      where: 'book_url = ? AND title LIKE ?',
      whereArgs: [bookUrl, '%$keyword%'],
      orderBy: 'index_num ASC',
    );
    return maps
        .map((map) => BookChapter.fromJson(_convertFromDb(map)))
        .toList();
  }

  /// 插入或更新章节
  Future<void> insertOrUpdateChapter(BookChapter chapter) async {
    await insert(tableName, _convertToDb(chapter.toJson()));
  }

  /// 批量插入或更新章节
  Future<void> insertOrUpdateChapters(List<BookChapter> chapters) async {
    if (chapters.isEmpty) return;
    await insertBatch(
      tableName,
      chapters.map((chapter) => _convertToDb(chapter.toJson())).toList(),
    );
  }

  /// Publishes a complete source-order TOC and relocates the reading position.
  Future<Book> replaceToc(
    Book book,
    List<BookChapter> chapters, {
    String? latestChapterTitle,
    CancelToken? cancelToken,
    bool? reversed,
    BookChapter? activeChapter,
    void Function()? checkActive,
  }) async {
    if (chapters.isEmpty) throw StateError('获取章节列表为空');
    final reverse = reversed ?? await readTocReversed(book);

    void checkCancellation() {
      if (cancelToken?.cancelError case final error?) throw error;
      checkActive?.call();
    }

    checkCancellation();
    return transaction((txn) async {
      checkCancellation();
      const where = 'book_url = ?';
      final args = [book.bookUrl];
      final shelf = await txn.query(
        BookRepository.tableName,
        columns: [
          'origin',
          'dur_chapter_index',
          'dur_chapter_title',
          'dur_chapter_pos',
          'dur_chapter_time',
          'latest_chapter_title',
          'latest_chapter_time',
        ],
        where: where,
        whereArgs: args,
      );
      final row = shelf.isEmpty ? null : shelf.single;
      if (row != null && row['origin'] != book.origin) {
        throw StateError('书源已更换，目录刷新已过期');
      }
      final oldRows = await txn.query(
        tableName,
        where: where,
        whereArgs: args,
        orderBy: 'index_num ASC',
      );
      final oldChapters = oldRows
          .map((e) => BookChapter.fromJson(_convertFromDb(e)))
          .toList();
      final oldIndex =
          row?['dur_chapter_index'] as int? ?? book.durChapterIndex;
      final oldPos = row?['dur_chapter_pos'] as int? ?? book.durChapterPos;
      final oldTime = row?['dur_chapter_time'] as int? ?? book.durChapterTime;
      final savedTitle =
          row?['dur_chapter_title'] as String? ?? book.durChapterTitle;
      final oldSourceIndex = reverse
          ? oldChapters.length - 1 - oldIndex
          : oldIndex;
      final oldAtIndex =
          oldSourceIndex >= 0 && oldSourceIndex < oldChapters.length
          ? oldChapters[oldSourceIndex]
          : null;
      final oldChapter =
          activeChapter ??
          (savedTitle != null && oldAtIndex?.title != savedTitle
              ? oldChapters
                    .where((chapter) => chapter.title == savedTitle)
                    .singleOrNull
              : oldAtIndex);
      final title = activeChapter?.title ?? savedTitle ?? oldChapter?.title;
      final readingOrder = reverse ? chapters.reversed.toList() : chapters;
      bool sameChapter(BookChapter chapter) =>
          oldChapter != null &&
          chapter.url == oldChapter.url &&
          chapter.title == title;
      final activeIndex = activeChapter?.index ?? oldIndex;
      final sameAtIndex =
          activeIndex >= 0 &&
          activeIndex < chapters.length &&
          sameChapter(readingOrder[activeIndex]);
      final hasProgress =
          activeChapter != null ||
          savedTitle != null ||
          oldTime > 0 ||
          oldPos > 0 ||
          oldIndex != 0;
      var index = hasProgress ? activeIndex : 0;
      if (hasProgress && !sameAtIndex) {
        // Prefer the same resource after insertions, before falling back to
        // title matching. Never commit an ambiguous guess over saved progress.
        final relocated = oldChapter == null
            ? -1
            : readingOrder.indexWhere(sameChapter);
        if (relocated >= 0 &&
            readingOrder.indexWhere(sameChapter, relocated + 1) < 0) {
          index = relocated;
        } else {
          final previousIndex = reverse
              ? oldChapters.length - 1 - activeIndex
              : activeIndex;
          final match = matchChapter(
            title,
            readingOrder,
            reversed: reverse,
            oldIndex: activeIndex,
            oldVolume:
                previousIndex >= 0 &&
                    previousIndex < oldChapters.length &&
                    oldChapters[previousIndex].title == title
                ? chapterVolumeAt(oldChapters, previousIndex)
                : null,
          );
          if (match.ambiguous) throw StateError('章节位置不明确，已保留原目录和阅读进度');
          index = match.index;
        }
      }
      final current = readingOrder[index];
      final latest = resolveLatestChapterTitle(
        chapters,
        preferredTitle: latestChapterTitle,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final previousLatest =
          row?['latest_chapter_title'] as String? ?? book.latestChapterTitle;
      final latestTime = latest == previousLatest
          ? (row?['latest_chapter_time'] as int? ?? book.latestChapterTime)
          : now;
      final position =
          (sameChapter(current) ||
                  (oldChapter == null && current.title == title)) &&
              (activeChapter == null ||
                  activeChapter.title == savedTitle ||
                  (savedTitle == null && activeIndex == oldIndex))
          ? oldPos
          : 0;
      final updated = book.copyWith(
        totalChapterNum: chapters.length,
        durChapterIndex: index,
        durChapterTitle: current.title,
        durChapterPos: position,
        durChapterTime: oldTime,
        latestChapterTitle: latest,
        latestChapterTime: latestTime,
        lastCheckTime: now,
      );

      final cached = {
        for (final chapter in oldChapters)
          if (chapter.isCached)
            (
              chapter.url,
              chapter.title,
              chapter.baseUrl,
              chapter.variable,
              chapter.isVolume,
            ): chapter.chapterSize,
      };
      final batch = txn.batch();
      batch.delete(tableName, where: where, whereArgs: args);
      for (var i = 0; i < chapters.length; i++) {
        final chapter = chapters[i];
        final size =
            cached[(
              chapter.url,
              chapter.title,
              chapter.baseUrl,
              chapter.variable,
              chapter.isVolume,
            )];
        batch.insert(
          tableName,
          _convertToDb(
            chapter
                .copyWith(
                  bookUrl: book.bookUrl,
                  index: i,
                  isCached: size != null || chapter.isCached,
                  chapterSize: size,
                )
                .toJson(),
          ),
        );
      }
      if (row != null) {
        batch.update(
          BookRepository.tableName,
          {
            'toc_url': updated.tocUrl,
            'total_chapter_num': updated.totalChapterNum,
            'latest_chapter_title': latest,
            'latest_chapter_time': latestTime,
            'last_check_time': now,
            'dur_chapter_index': index,
            'dur_chapter_title': current.title,
            'dur_chapter_pos': position,
          },
          where: where,
          whereArgs: args,
        );
      }
      checkCancellation();
      await batch.commit(noResult: true);
      checkCancellation();
      return updated;
    });
  }

  Future<void> insertLocalChapters(
    Transaction txn,
    List<BookChapter> chapters,
  ) async {
    if (chapters.isEmpty) return;
    final batch = txn.batch();
    for (final chapter in chapters) {
      batch.insert(tableName, _convertToDb(chapter.toJson()));
    }
    await batch.commit(noResult: true);
  }

  Future<void> restoreLocalChaptersIfMissing(
    Transaction txn,
    String bookUrl,
    List<BookChapter> chapters,
  ) async {
    final existing = await txn.query(
      tableName,
      columns: ['book_url'],
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      limit: 1,
    );
    if (existing.isEmpty) await insertLocalChapters(txn, chapters);
  }

  /// 更新章节
  Future<int> updateChapter(BookChapter chapter) async {
    return await update(
      tableName,
      _convertToDb(chapter.toJson()),
      where: 'book_url = ? AND index_num = ?',
      whereArgs: [chapter.bookUrl, chapter.index],
    );
  }

  /// 更新章节缓存状态
  Future<int> updateChapterCacheStatus(
    String bookUrl,
    int index,
    bool isCached,
  ) async {
    return await update(
      tableName,
      {'is_cached': isCached ? 1 : 0},
      where: 'book_url = ? AND index_num = ?',
      whereArgs: [bookUrl, index],
    );
  }

  /// 批量更新章节缓存状态
  Future<void> updateChaptersCacheStatus(
    String bookUrl,
    List<int> indexes,
    bool isCached,
  ) async {
    if (indexes.isEmpty) return;

    await transaction((txn) async {
      for (final index in indexes) {
        await txn.update(
          tableName,
          {'is_cached': isCached ? 1 : 0},
          where: 'book_url = ? AND index_num = ?',
          whereArgs: [bookUrl, index],
        );
      }
    });
  }

  /// 删除章节
  Future<int> deleteChapter(String bookUrl, int index) async {
    return await delete(
      tableName,
      where: 'book_url = ? AND index_num = ?',
      whereArgs: [bookUrl, index],
    );
  }

  /// 删除书籍的所有章节
  Future<int> deleteChaptersByBookUrl(String bookUrl) async {
    return await delete(tableName, where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  /// 删除多本书的章节
  Future<int> deleteChaptersByBookUrls(List<String> bookUrls) async {
    if (bookUrls.isEmpty) return 0;

    final placeholders = List.filled(bookUrls.length, '?').join(',');
    return await delete(
      tableName,
      where: 'book_url IN ($placeholders)',
      whereArgs: bookUrls,
    );
  }

  /// 获取章节数量
  Future<int> getChapterCount(String bookUrl) async {
    return await count(tableName, where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  /// 获取已缓存章节数量
  Future<int> getCachedChapterCount(String bookUrl) async {
    return await count(
      tableName,
      where: 'book_url = ? AND is_cached = ?',
      whereArgs: [bookUrl, 1],
    );
  }

  /// 获取总缓存大小（字节）
  Future<int> getTotalCacheSize(String bookUrl) async {
    final result = await rawQuery(
      '''
      SELECT SUM(chapter_size) as total_size
      FROM $tableName
      WHERE book_url = ? AND is_cached = 1
    ''',
      [bookUrl],
    );

    if (result.isEmpty) return 0;
    return (result.first['total_size'] as int?) ?? 0;
  }

  /// 获取所有书籍的缓存统计
  Future<Map<String, dynamic>> getCacheStatistics() async {
    final totalChaptersResult = await rawQuery('''
      SELECT COUNT(*) as count FROM $tableName
    ''');
    final cachedChaptersResult = await rawQuery('''
      SELECT COUNT(*) as count FROM $tableName WHERE is_cached = 1
    ''');
    final totalSizeResult = await rawQuery('''
      SELECT SUM(chapter_size) as total_size FROM $tableName WHERE is_cached = 1
    ''');

    final totalChapters = totalChaptersResult.first['count'] as int;
    final cachedChapters = cachedChaptersResult.first['count'] as int;
    final totalSize = (totalSizeResult.first['total_size'] as int?) ?? 0;

    return {
      'total_chapters': totalChapters,
      'cached_chapters': cachedChapters,
      'uncached_chapters': totalChapters - cachedChapters,
      'total_size': totalSize,
      'cache_percentage': totalChapters > 0
          ? (cachedChapters / totalChapters * 100).toStringAsFixed(1)
          : '0.0',
    };
  }

  /// 检查章节是否存在
  Future<bool> chapterExists(String bookUrl, int index) async {
    return await exists(
      tableName,
      where: 'book_url = ? AND index_num = ?',
      whereArgs: [bookUrl, index],
    );
  }

  /// 清理孤立章节（没有对应书籍的章节）
  Future<int> cleanOrphanedChapters() async {
    return await execute('''
      DELETE FROM $tableName
      WHERE book_url NOT IN (SELECT book_url FROM books)
    ''').then((_) => 0); // execute返回void，这里返回0表示成功
  }

  /// 获取指定书籍的缓存统计信息
  Future<Map<String, int>> getCacheStats(String bookUrl) async {
    final totalResult = await rawQuery(
      'SELECT COUNT(*) as count FROM $tableName WHERE book_url = ?',
      [bookUrl],
    );
    final cachedResult = await rawQuery(
      'SELECT COUNT(*) as count FROM $tableName WHERE book_url = ? AND is_cached = 1',
      [bookUrl],
    );
    final sizeResult = await rawQuery(
      'SELECT SUM(chapter_size) as total_size FROM $tableName WHERE book_url = ? AND is_cached = 1',
      [bookUrl],
    );

    final totalCount = (totalResult.first['count'] as int?) ?? 0;
    final cachedCount = (cachedResult.first['count'] as int?) ?? 0;
    final totalSize = (sizeResult.first['total_size'] as int?) ?? 0;

    return {
      'totalCount': totalCount,
      'cachedCount': cachedCount,
      'uncachedCount': totalCount - cachedCount,
      'totalSize': totalSize,
    };
  }

  /// 批量更新缓存状态（优化版本，使用事务）
  Future<int> batchUpdateCacheStatus(
    String bookUrl,
    Map<int, bool> statusMap,
  ) async {
    if (statusMap.isEmpty) return 0;

    int updateCount = 0;
    await transaction((txn) async {
      for (final entry in statusMap.entries) {
        final result = await txn.update(
          tableName,
          {'is_cached': entry.value ? 1 : 0},
          where: 'book_url = ? AND index_num = ?',
          whereArgs: [bookUrl, entry.key],
        );
        updateCount += result;
      }
    });
    return updateCount;
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'book_url': dbMap['book_url'],
      'url': dbMap['url'],
      'title': dbMap['title'],
      'index': dbMap['index_num'],
      'chapter_size': dbMap['chapter_size'],
      'is_cached': dbMap['is_cached'] == 1,
      'is_volume': dbMap['is_volume'] == 1,
      'is_vip': dbMap['is_vip'] == 1,
      'is_pay': dbMap['is_pay'] == 1,
      'tag': dbMap['tag'],
      'time': dbMap['time'],
      'base_url': dbMap['base_url'],
      'resource_url': dbMap['resource_url'],
      'word_count': dbMap['word_count'],
      'start': dbMap['start'],
      'end': dbMap['end'],
      'start_fragment_id': dbMap['start_fragment_id'],
      'end_fragment_id': dbMap['end_fragment_id'],
      'variable': dbMap['variable'],
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> chapterMap) {
    return {
      'book_url': chapterMap['book_url'],
      'url': chapterMap['url'],
      'title': chapterMap['title'],
      'index_num': chapterMap['index'],
      'chapter_size': chapterMap['chapter_size'] ?? 0,
      'is_cached': (chapterMap['is_cached'] == true) ? 1 : 0,
      'is_volume': chapterMap['is_volume'] == true ? 1 : 0,
      'is_vip': (chapterMap['is_vip'] == true) ? 1 : 0,
      'is_pay': (chapterMap['is_pay'] == true) ? 1 : 0,
      'tag': chapterMap['tag'],
      'time': chapterMap['time'],
      'base_url': chapterMap['base_url'] ?? '',
      'resource_url': chapterMap['resource_url'],
      'word_count': chapterMap['word_count'],
      'start': chapterMap['start'],
      'end': chapterMap['end'],
      'start_fragment_id': chapterMap['start_fragment_id'],
      'end_fragment_id': chapterMap['end_fragment_id'],
      'variable': chapterMap['variable'],
    };
  }
}
