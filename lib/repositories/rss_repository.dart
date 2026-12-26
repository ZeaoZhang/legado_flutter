import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/utils/rss_read_record_key.dart';
import 'package:sqflite/sqflite.dart';

/// RSS仓储类
/// 管理RSS源、文章、收藏和阅读记录
class RssRepository extends BaseRepository {
  static const String rssSourceTable = 'rss_sources';
  static const String rssArticleTable = 'rss_articles';
  static const String rssStarTable = 'rss_stars';
  static const String rssReadRecordTable = 'rss_read_records';

  RssRepository({super.databaseService});

  String _limitOffsetClause({int? limit, int? offset}) {
    final buffer = StringBuffer();
    if (limit != null) buffer.write(' LIMIT $limit');
    if (offset != null && offset > 0) buffer.write(' OFFSET $offset');
    return buffer.toString();
  }

  String get _enabledSourceJoin =>
      'INNER JOIN $rssSourceTable as s ON s.source_url = t1.origin AND s.enabled = 1';

  // ===== RSS源相关方法 =====

  /// 获取所有RSS源
  Future<List<RssSource>> getAllSources({String? orderBy}) async {
    final maps = await query(
      rssSourceTable,
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps
        .map((map) => RssSource.fromJson(_convertSourceFromDb(map)))
        .toList();
  }

  /// 根据URL获取RSS源
  Future<RssSource?> getSourceByUrl(String sourceUrl) async {
    final maps = await query(
      rssSourceTable,
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssSource.fromJson(_convertSourceFromDb(maps.first));
  }

  /// 获取启用的RSS源
  Future<List<RssSource>> getEnabledSources({String? orderBy}) async {
    final maps = await query(
      rssSourceTable,
      where: 'enabled = ?',
      whereArgs: [1],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps
        .map((map) => RssSource.fromJson(_convertSourceFromDb(map)))
        .toList();
  }

  /// 获取禁用的RSS源
  Future<List<RssSource>> getDisabledSources({String? orderBy}) async {
    final maps = await query(
      rssSourceTable,
      where: 'enabled = ?',
      whereArgs: [0],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps
        .map((map) => RssSource.fromJson(_convertSourceFromDb(map)))
        .toList();
  }

  /// 根据分组获取RSS源
  Future<List<RssSource>> getSourcesByGroup(
    String group, {
    String? orderBy,
  }) async {
    final maps = await query(
      rssSourceTable,
      where: '''source_group = ?
        OR source_group LIKE ?
        OR source_group LIKE ?
        OR source_group LIKE ?''',
      whereArgs: [group, '$group,%', '%,$group', '%,$group,%'],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps
        .map((map) => RssSource.fromJson(_convertSourceFromDb(map)))
        .toList();
  }

  /// 根据分组获取启用的RSS源
  Future<List<RssSource>> getEnabledSourcesByGroup(
    String group, {
    String? orderBy,
  }) async {
    final maps = await query(
      rssSourceTable,
      where: '''enabled = 1 AND (
        source_group = ?
        OR source_group LIKE ?
        OR source_group LIKE ?
        OR source_group LIKE ?)''',
      whereArgs: [group, '$group,%', '%,$group', '%,$group,%'],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps
        .map((map) => RssSource.fromJson(_convertSourceFromDb(map)))
        .toList();
  }

  /// 搜索RSS源
  Future<List<RssSource>> searchSources(
    String keyword, {
    String? orderBy,
  }) async {
    final maps = await query(
      rssSourceTable,
      where: '''source_name LIKE ?
        OR source_url LIKE ?
        OR source_group LIKE ?
        OR source_comment LIKE ?''',
      whereArgs: ['%$keyword%', '%$keyword%', '%$keyword%', '%$keyword%'],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps
        .map((map) => RssSource.fromJson(_convertSourceFromDb(map)))
        .toList();
  }

  /// 获取所有分组
  Future<List<String>> getAllGroups() async {
    final maps = await rawQuery(
      "SELECT DISTINCT source_group FROM $rssSourceTable WHERE TRIM(source_group) != ''",
    );

    final groupSet = <String>{};
    for (final map in maps) {
      final groupStr = map['source_group'] as String?;
      if (groupStr != null && groupStr.isNotEmpty) {
        // 处理逗号分隔的分组
        final groups = groupStr
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty);
        groupSet.addAll(groups);
      }
    }

    return groupSet.toList()..sort();
  }

  /// 获取启用源的分组
  Future<List<String>> getEnabledGroups() async {
    final maps = await rawQuery(
      "SELECT DISTINCT source_group FROM $rssSourceTable WHERE TRIM(source_group) != '' AND enabled = 1",
    );

    final groupSet = <String>{};
    for (final map in maps) {
      final groupStr = map['source_group'] as String?;
      if (groupStr != null && groupStr.isNotEmpty) {
        final groups = groupStr
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty);
        groupSet.addAll(groups);
      }
    }

    return groupSet.toList()..sort();
  }

  /// 插入或更新RSS源
  Future<void> insertOrUpdateSource(RssSource source) async {
    await insert(rssSourceTable, _convertSourceToDb(source.toJson()));
  }

  /// Save a newly validated feed and seed its reader list from the preview.
  /// Never replace a source or its reading state if it was already subscribed.
  Future<RssSource> insertStandardFeed(
    RssSource source,
    List<RssArticle> articles, {
    required String requestedUrl,
  }) {
    return transaction((txn) async {
      final matches = await txn.query(
        rssSourceTable,
        where: 'source_url = ? OR source_url = ?',
        whereArgs: [source.sourceUrl, requestedUrl],
        limit: 1,
      );
      if (matches.isNotEmpty) {
        return RssSource.fromJson(_convertSourceFromDb(matches.single));
      }
      await txn.insert(rssSourceTable, _convertSourceToDb(source.toJson()));
      final batch = txn.batch();
      var order = DateTime.now().millisecondsSinceEpoch * 1000 + 100;
      for (final article in articles) {
        batch.insert(
          rssArticleTable,
          _convertArticleToDb(article.copyWith(order: order--).toJson()),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await batch.commit(noResult: true);
      return source;
    });
  }

  /// 批量插入或更新RSS源
  Future<void> insertOrUpdateSources(List<RssSource> sources) async {
    await insertBatch(
      rssSourceTable,
      sources.map((source) => _convertSourceToDb(source.toJson())).toList(),
    );
  }

  void queueBackupSources(Batch batch, List<RssSource> sources) {
    for (final source in sources) {
      batch.insert(
        rssSourceTable,
        _convertSourceToDb(source.toJson()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// 更新RSS源
  Future<int> updateSource(RssSource source) async {
    return await update(
      rssSourceTable,
      _convertSourceToDb(source.toJson()),
      where: 'source_url = ?',
      whereArgs: [source.sourceUrl],
    );
  }

  /// 启用/禁用RSS源
  Future<int> enableSource(String sourceUrl, bool enable) async {
    return await update(
      rssSourceTable,
      {'enabled': enable ? 1 : 0},
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 删除RSS源
  Future<int> deleteSource(String sourceUrl) async {
    // 同时删除该源的所有文章
    await delete(rssArticleTable, where: 'origin = ?', whereArgs: [sourceUrl]);
    return await delete(
      rssSourceTable,
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 根据URL删除RSS源（别名方法）
  Future<int> deleteSourceByUrl(String sourceUrl) async {
    return deleteSource(sourceUrl);
  }

  /// 批量删除RSS源
  Future<int> deleteSources(List<String> sourceUrls) async {
    if (sourceUrls.isEmpty) return 0;

    final placeholders = List.filled(sourceUrls.length, '?').join(',');

    // 删除文章
    await delete(
      rssArticleTable,
      where: 'origin IN ($placeholders)',
      whereArgs: sourceUrls,
    );

    // 删除源
    return await delete(
      rssSourceTable,
      where: 'source_url IN ($placeholders)',
      whereArgs: sourceUrls,
    );
  }

  /// 检查RSS源是否存在
  Future<bool> sourceExists(String sourceUrl) async {
    return await exists(
      rssSourceTable,
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 获取RSS源数量
  Future<int> getSourceCount() async {
    return await count(rssSourceTable);
  }

  /// 获取启用的RSS源数量
  Future<int> getEnabledSourceCount() async {
    return await count(rssSourceTable, where: 'enabled = ?', whereArgs: [1]);
  }

  // ===== RSS文章相关方法 =====

  /// 根据源URL和链接获取文章
  Future<RssArticle?> getArticle(String origin, String link) async {
    final maps = await query(
      rssArticleTable,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssArticle.fromJson(_convertArticleFromDb(maps.first));
  }

  /// 根据链接获取所有匹配的文章（可能跨多个源）。
  ///
  /// 用于 link-only API 解析：当仅提供链接而无 origin 时，
  /// 查询唯一匹配的文章，返回结果用于消歧。
  Future<List<RssArticle>> getArticlesByLink(String link) async {
    final maps = await query(
      rssArticleTable,
      where: 'link = ?',
      whereArgs: [link],
    );
    return maps
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 根据源URL和分类获取文章列表
  Future<List<RssArticle>> getArticlesByOriginSort(
    String origin,
    String sort, {
    String? orderBy,
    int? limit,
  }) async {
    // 联合查询文章和阅读记录
    final result = await rawQuery(
      '''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        IFNULL(t2.read_time, 0) as read_time,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      LEFT JOIN $rssReadRecordTable as t2 ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t1.origin = ? AND t1.sort = ?
      ORDER BY ${orderBy ?? 't1.order_num DESC'}
      ${limit != null ? 'LIMIT $limit' : ''}
      ''',
      [origin, sort],
    );

    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 根据源URL获取所有文章
  Future<List<RssArticle>> getArticlesByOrigin(
    String origin, {
    String? orderBy,
    int? limit,
  }) async {
    final maps = await query(
      rssArticleTable,
      where: 'origin = ?',
      whereArgs: [origin],
      orderBy: orderBy ?? 'order_num DESC',
      limit: limit,
    );
    return maps
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 搜索文章（标题/描述/正文），并携带阅读状态
  Future<List<RssArticle>> searchArticles({
    required String origin,
    required String keyword,
    int? limit,
  }) async {
    final trimmedKeyword = keyword.trim();
    if (trimmedKeyword.isEmpty) return [];

    final likeKeyword = '%$trimmedKeyword%';
    final result = await rawQuery(
      '''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      LEFT JOIN $rssReadRecordTable as t2 ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t1.origin = ?
        AND (
          t1.title LIKE ?
          OR IFNULL(t1.description, '') LIKE ?
          OR IFNULL(t1.content, '') LIKE ?
        )
      ORDER BY t1.order_num DESC
      ${limit != null ? 'LIMIT $limit' : ''}
      ''',
      [origin, likeKeyword, likeKeyword, likeKeyword],
    );

    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 获取所有启用订阅源文章，并携带阅读状态。
  Future<List<RssArticle>> getAllLatestArticlesWithRead({
    int? limit,
    int? offset,
  }) async {
    final result = await rawQuery('''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      $_enabledSourceJoin
      LEFT JOIN $rssReadRecordTable as t2
        ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      ORDER BY t1.order_num DESC
      ${_limitOffsetClause(limit: limit, offset: offset)}
    ''');
    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 获取所有启用订阅源未读文章。
  Future<List<RssArticle>> getAllUnreadArticlesWithRead({
    int? limit,
    int? offset,
  }) async {
    final result = await rawQuery('''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        0 as read
      FROM $rssArticleTable as t1
      $_enabledSourceJoin
      LEFT JOIN $rssReadRecordTable as t2
        ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t2.record IS NULL
      ORDER BY t1.order_num DESC
      ${_limitOffsetClause(limit: limit, offset: offset)}
    ''');
    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 获取所有收藏文章，并携带阅读状态。
  ///
  /// 收藏是用户保存的内容，不按源启用状态过滤。
  Future<List<RssArticle>> getAllStarredArticlesWithRead({
    int? limit,
    int? offset,
  }) async {
    final result = await rawQuery('''
      SELECT
        st.origin, st.link, st.sort, st.title,
        COALESCE(a.order_num, st.star_time) as order_num,
        st.pub_date, st.description, st.content, st.image,
        st.group_name, st.variable,
        CASE WHEN rr.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssStarTable as st
      LEFT JOIN $rssArticleTable as a ON a.origin = st.origin AND a.link = st.link
      LEFT JOIN $rssReadRecordTable as rr
        ON ${RssReadRecordKey.sqlColumnsExpression('st.origin', 'st.link')} = rr.record
      ORDER BY st.star_time DESC
      ${_limitOffsetClause(limit: limit, offset: offset)}
    ''');
    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 获取所有启用订阅源文章数量。
  Future<int> getAllArticleCount() async {
    final result = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $rssArticleTable as t1
      $_enabledSourceJoin
    ''');
    return result.first['count'] as int? ?? 0;
  }

  /// 获取所有启用订阅源未读文章数量。
  Future<int> getAllUnreadArticleCount() async {
    final result = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $rssArticleTable as t1
      $_enabledSourceJoin
      LEFT JOIN $rssReadRecordTable as t2
        ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t2.record IS NULL
    ''');
    return result.first['count'] as int? ?? 0;
  }

  /// 获取所有收藏数量。
  Future<int> getAllStarredArticleCount() async {
    final result = await rawQuery(
      'SELECT COUNT(*) as count FROM $rssStarTable',
    );
    return result.first['count'] as int? ?? 0;
  }

  /// 全局搜索文章（跨所有订阅源），并携带阅读状态
  ///
  /// [keyword] 搜索关键词（至少 2 个字符）
  /// [limit] 返回结果数量限制（默认 100）
  ///
  /// 返回按 order_num 倒序排列的文章列表（与列表页一致）
  /// 注意：为性能考虑，仅搜索标题和描述，不搜索正文
  Future<List<RssArticle>> searchAllArticles({
    required String keyword,
    int limit = 100,
  }) async {
    final trimmedKeyword = keyword.trim();
    // 限制最小关键词长度，避免过于宽泛的搜索导致性能问题
    if (trimmedKeyword.length < 2) return [];

    final likeKeyword = '%$trimmedKeyword%';
    final result = await rawQuery(
      '''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      LEFT JOIN $rssReadRecordTable as t2 ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE (
        t1.title LIKE ?
        OR IFNULL(t1.description, '') LIKE ?
      )
      ORDER BY t1.order_num DESC
      LIMIT $limit
      ''',
      [likeKeyword, likeKeyword],
    );

    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 按指定 RSS 源搜索文章
  ///
  /// [keyword] 搜索关键词（至少 2 个字符）
  /// [sourceUrl] 指定的 RSS 源 URL
  /// [limit] 返回结果数量限制（默认 100）
  Future<List<RssArticle>> searchArticlesBySource({
    required String keyword,
    required String sourceUrl,
    int limit = 100,
  }) async {
    final trimmedKeyword = keyword.trim();
    if (trimmedKeyword.length < 2) return [];

    final likeKeyword = '%$trimmedKeyword%';
    final result = await rawQuery(
      '''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      LEFT JOIN $rssReadRecordTable as t2 ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t1.origin = ?
        AND (
          t1.title LIKE ?
          OR IFNULL(t1.description, '') LIKE ?
        )
      ORDER BY t1.order_num DESC
      LIMIT $limit
      ''',
      [sourceUrl, likeKeyword, likeKeyword],
    );

    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 按分组搜索文章
  ///
  /// [keyword] 搜索关键词（至少 2 个字符）
  /// [groupName] 分组名称
  /// [limit] 返回结果数量限制（默认 100）
  Future<List<RssArticle>> searchArticlesByGroup({
    required String keyword,
    required String groupName,
    int limit = 100,
  }) async {
    final trimmedKeyword = keyword.trim();
    if (trimmedKeyword.length < 2) return [];

    final normalizedGroup = groupName.trim().toLowerCase();
    if (normalizedGroup.isEmpty) return [];

    // 通过内存过滤 groupList，兼容 "A, B" 这类带空格的历史数据
    final sources = await getEnabledSources();
    final sourceUrls = sources
        .where(
          (s) => s.groupList.any((g) => g.toLowerCase() == normalizedGroup),
        )
        .map((s) => s.sourceUrl)
        .toList();
    if (sourceUrls.isEmpty) return [];

    return searchArticlesBySources(
      keyword: keyword,
      sourceUrls: sourceUrls,
      limit: limit,
    );
  }

  /// 按多个 RSS 源搜索文章
  ///
  /// [keyword] 搜索关键词（至少 2 个字符）
  /// [sourceUrls] RSS 源 URL 列表
  /// [limit] 返回结果数量限制（默认 100）
  Future<List<RssArticle>> searchArticlesBySources({
    required String keyword,
    required List<String> sourceUrls,
    int limit = 100,
  }) async {
    final trimmedKeyword = keyword.trim();
    if (trimmedKeyword.length < 2) return [];
    if (sourceUrls.isEmpty) return [];

    final likeKeyword = '%$trimmedKeyword%';
    // 构建 IN 子句的占位符
    final placeholders = List.filled(sourceUrls.length, '?').join(', ');

    final result = await rawQuery(
      '''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      LEFT JOIN $rssReadRecordTable as t2 ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t1.origin IN ($placeholders)
        AND (
          t1.title LIKE ?
          OR IFNULL(t1.description, '') LIKE ?
        )
      ORDER BY t1.order_num DESC
      LIMIT $limit
      ''',
      [...sourceUrls, likeKeyword, likeKeyword],
    );

    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 根据源URL获取所有文章（别名方法）
  Future<List<RssArticle>> getArticlesBySource(
    String sourceUrl, {
    String? orderBy,
    int? limit,
  }) async {
    return getArticlesByOrigin(sourceUrl, orderBy: orderBy, limit: limit);
  }

  /// 获取源下最新的文章列表，并携带阅读状态
  ///
  /// - [limit] 用于限制返回条数
  /// - [offset] 用于分页，从第 [offset] 条开始取（注意：SQL 中 OFFSET 必须放在 LIMIT 之后）
  Future<List<RssArticle>> getLatestArticlesWithRead(
    String origin, {
    int? limit,
    int? offset,
    String? sort,
  }) async {
    final result = await rawQuery(
      '''
      SELECT
        t1.origin, t1.link, t1.sort, t1.title, t1.order_num,
        t1.pub_date, t1.description, t1.content, t1.image,
        t1.group_name, t1.variable,
        CASE WHEN t2.read_time IS NOT NULL THEN 1 ELSE 0 END as read
      FROM $rssArticleTable as t1
      LEFT JOIN $rssReadRecordTable as t2 ON ${RssReadRecordKey.sqlExpression('t1')} = t2.record
      WHERE t1.origin = ? ${sort == null ? '' : 'AND t1.sort = ?'}
      ORDER BY t1.order_num DESC, t1.link ASC
      ${limit != null ? 'LIMIT $limit' : ''}
      ${offset != null && offset > 0 ? 'OFFSET $offset' : ''}
      ''',
      [origin, ?sort],
    );

    return result
        .map((map) => RssArticle.fromJson(_convertArticleFromDb(map)))
        .toList();
  }

  /// 插入或更新文章
  Future<void> insertOrUpdateArticle(RssArticle article) async {
    await insert(rssArticleTable, _convertArticleToDb(article.toJson()));
  }

  /// 批量插入或更新文章
  Future<void> insertOrUpdateArticles(List<RssArticle> articles) async {
    await insertBatch(
      rssArticleTable,
      articles.map((article) => _convertArticleToDb(article.toJson())).toList(),
    );
  }

  /// A fetch can finish after the source was edited or moved. Never write
  /// the old configuration back or recreate articles under a deleted origin.
  Future<void> commitRefresh(
    String origin,
    Iterable<RssArticle> articles, {
    bool updateTimestamp = true,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final source = await txn.query(rssSourceTable, columns: ['source_url'],
          where: 'source_url = ?', whereArgs: [origin]);
      if (source.isEmpty) throw StateError('订阅源已删除或更改地址');
      final batch = txn.batch();
      for (final article in articles) {
        batch.insert(rssArticleTable, _convertArticleToDb(article.toJson()),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (updateTimestamp) {
        batch.update(rssSourceTable, {'last_update_time': DateTime.now().millisecondsSinceEpoch},
            where: 'source_url = ?', whereArgs: [origin]);
      }
      await batch.commit(noResult: true);
    });
  }

  /// 更新文章
  Future<int> updateArticle(RssArticle article) async {
    return await update(
      rssArticleTable,
      _convertArticleToDb(article.toJson()),
      where: 'origin = ? AND link = ?',
      whereArgs: [article.origin, article.link],
    );
  }

  /// 清理旧文章
  Future<int> clearOldArticles(String origin, String sort, int order) async {
    return await delete(
      rssArticleTable,
      where: 'origin = ? AND sort = ? AND order_num < ?',
      whereArgs: [origin, sort, order],
    );
  }

  /// 删除源的所有文章
  Future<int> deleteArticlesByOrigin(String origin) async {
    return await delete(
      rssArticleTable,
      where: 'origin = ?',
      whereArgs: [origin],
    );
  }

  /// 按文章身份批量删除文章及其关联收藏/阅读记录。
  Future<void> deleteArticlesByArticle(Iterable<RssArticle> articles) async {
    final items = articles.toList(growable: false);
    if (items.isEmpty) return;

    await transaction((txn) async {
      for (final article in items) {
        await txn.delete(
          rssArticleTable,
          where: 'origin = ? AND link = ?',
          whereArgs: [article.origin, article.link],
        );
        await txn.delete(
          rssStarTable,
          where: 'origin = ? AND link = ?',
          whereArgs: [article.origin, article.link],
        );
        await txn.delete(
          rssReadRecordTable,
          where: 'record = ?',
          whereArgs: [
            RssReadRecordKey.forArticle(article.origin, article.link),
          ],
        );
      }
    });
  }

  /// 删除指定源的所有文章及其关联收藏/阅读记录。
  Future<void> deleteAllArticles(String sourceUrl) async {
    final rows = await query(
      rssArticleTable,
      columns: ['origin', 'link'],
      where: 'origin = ?',
      whereArgs: [sourceUrl],
    );
    final articles = rows
        .map(
          (row) => RssArticle(
            origin: row['origin'] as String,
            link: row['link'] as String,
          ),
        )
        .toList(growable: false);
    await deleteArticlesByArticle(articles);
  }

  /// 删除所有 RSS 阅读记录。
  Future<void> deleteAllReadRecords() async {
    await truncate(rssReadRecordTable);
  }

  /// 更新文章的源URL
  Future<int> updateArticlesOrigin(String newOrigin, String oldOrigin) async {
    return await update(
      rssArticleTable,
      {'origin': newOrigin},
      where: 'origin = ?',
      whereArgs: [oldOrigin],
    );
  }

  // ===== RSS收藏相关方法 =====

  /// 获取所有收藏
  Future<List<RssStar>> getAllStars({String? orderBy}) async {
    final maps = await query(
      rssStarTable,
      orderBy: orderBy ?? 'star_time DESC',
    );
    return maps
        .map((map) => RssStar.fromJson(_convertStarFromDb(map)))
        .toList();
  }

  /// 根据源和链接获取收藏
  Future<RssStar?> getStar(String origin, String link) async {
    final maps = await query(
      rssStarTable,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssStar.fromJson(_convertStarFromDb(maps.first));
  }

  /// 根据源获取收藏列表
  Future<List<RssStar>> getStarsByOrigin(
    String origin, {
    String? orderBy,
  }) async {
    final maps = await query(
      rssStarTable,
      where: 'origin = ?',
      whereArgs: [origin],
      orderBy: orderBy ?? 'star_time DESC',
    );
    return maps
        .map((map) => RssStar.fromJson(_convertStarFromDb(map)))
        .toList();
  }

  /// 插入或更新收藏
  Future<void> insertOrUpdateStar(RssStar star) async {
    await insert(rssStarTable, _convertStarToDb(star.toJson()));
  }

  /// 删除收藏
  Future<int> deleteStar(String origin, String link) async {
    return await delete(
      rssStarTable,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
    );
  }

  /// 检查是否已收藏
  Future<bool> isStarred(String origin, String link) async {
    return await exists(
      rssStarTable,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
    );
  }

  /// 获取收藏数量
  Future<int> getStarCount() async {
    return await count(rssStarTable);
  }

  /// 切换收藏状态（如果已收藏则取消，未收藏则添加）
  Future<bool> toggleFavorite(RssArticle article) async {
    final starred = await isStarred(article.origin, article.link);
    if (starred) {
      await deleteStar(article.origin, article.link);
      return false;
    } else {
      await insertOrUpdateStar(article.toStar());
      return true;
    }
  }

  // ===== RSS阅读记录相关方法 =====

  /// 获取阅读记录
  Future<RssReadRecord?> getReadRecord(String record) async {
    final maps = await query(
      rssReadRecordTable,
      where: 'record = ?',
      whereArgs: [record],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssReadRecord.fromJson(_convertReadRecordFromDb(maps.first));
  }

  /// 插入或更新阅读记录
  Future<void> insertOrUpdateReadRecord(RssReadRecord record) async {
    await insert(rssReadRecordTable, _convertReadRecordToDb(record.toJson()));
  }

  /// 标记为已读
  Future<void> markAsRead(String link) async {
    final record = RssReadRecord.create(link);
    await insertOrUpdateReadRecord(record);
  }

  /// 标记为未读
  Future<void> markAsUnread(String link) async {
    await deleteReadRecord(link);
  }

  /// 批量标记为已读
  Future<void> markArticlesAsRead(List<String> links) async {
    if (links.isEmpty) return;

    final records = links.map((link) => RssReadRecord.create(link)).toList();
    await insertBatch(
      rssReadRecordTable,
      records.map((r) => _convertReadRecordToDb(r.toJson())).toList(),
    );
  }

  /// 检查是否已读
  Future<bool> isRead(String record) async {
    return await exists(
      rssReadRecordTable,
      where: 'record = ?',
      whereArgs: [record],
    );
  }

  /// 删除阅读记录
  Future<int> deleteReadRecord(String record) async {
    return await delete(
      rssReadRecordTable,
      where: 'record = ?',
      whereArgs: [record],
    );
  }

  /// 清理过期的阅读记录（保留最近N天）
  Future<int> clearOldReadRecords({int days = 30}) async {
    final threshold =
        DateTime.now().millisecondsSinceEpoch - (days * 24 * 60 * 60 * 1000);
    return await delete(
      rssReadRecordTable,
      where: 'read_time < ?',
      whereArgs: [threshold],
    );
  }

  /// 标记文章为已读（origin-aware）
  Future<void> markArticleAsRead({
    required String origin,
    required String link,
  }) async {
    await insertOrUpdateReadRecord(
      RssReadRecord.create(RssReadRecordKey.forArticle(origin, link)),
    );
  }

  /// 标记文章为未读（origin-aware）
  Future<void> markArticleAsUnread({
    required String origin,
    required String link,
  }) async {
    await deleteReadRecord(RssReadRecordKey.forArticle(origin, link));
  }

  /// 批量标记文章为已读（origin-aware）
  Future<void> markArticlesAsReadByArticle(
    Iterable<RssArticle> articles,
  ) async {
    final records = articles
        .map(
          (article) => RssReadRecord.create(
            RssReadRecordKey.forArticle(article.origin, article.link),
          ),
        )
        .toList(growable: false);
    if (records.isEmpty) return;
    await insertBatch(
      rssReadRecordTable,
      records
          .map((record) => _convertReadRecordToDb(record.toJson()))
          .toList(growable: false),
    );
  }

  /// 批量标记文章为未读（origin-aware）
  Future<void> markArticlesAsUnreadByArticle(
    Iterable<RssArticle> articles,
  ) async {
    final records = articles
        .map(
          (article) =>
              RssReadRecordKey.forArticle(article.origin, article.link),
        )
        .toList(growable: false);
    if (records.isEmpty) return;
    final placeholders = List.filled(records.length, '?').join(',');
    await delete(
      rssReadRecordTable,
      where: 'record IN ($placeholders)',
      whereArgs: records,
    );
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertSourceFromDb(Map<String, dynamic> dbMap) {
    return {
      'source_url': dbMap['source_url'],
      'source_name': dbMap['source_name'],
      'source_icon': dbMap['source_icon'],
      'source_group': dbMap['source_group'],
      'source_comment': dbMap['source_comment'],
      'enabled': dbMap['enabled'] == 1,
      'variable_comment': dbMap['variable_comment'],
      'js_lib': dbMap['js_lib'],
      'enabled_cookie_jar': dbMap['enabled_cookie_jar'] == 1,
      'concurrent_rate': dbMap['concurrent_rate'],
      'header': dbMap['header'],
      'login_url': dbMap['login_url'],
      'login_ui': dbMap['login_ui'],
      'login_check_js': dbMap['login_check_js'],
      'cover_decode_js': dbMap['cover_decode_js'],
      'sort_url': dbMap['sort_url'],
      'single_url': dbMap['single_url'] == 1,
      'article_style': dbMap['article_style'],
      'rule_articles': dbMap['rule_articles'],
      'rule_next_page': dbMap['rule_next_page'],
      'rule_title': dbMap['rule_title'],
      'rule_pub_date': dbMap['rule_pub_date'],
      'rule_description': dbMap['rule_description'],
      'rule_image': dbMap['rule_image'],
      'rule_link': dbMap['rule_link'],
      'rule_content': dbMap['rule_content'],
      'content_whitelist': dbMap['content_whitelist'],
      'content_blacklist': dbMap['content_blacklist'],
      'should_override_url_loading': dbMap['should_override_url_loading'],
      'style': dbMap['style'],
      'enable_js': dbMap['enable_js'] == 1,
      'load_with_base_url': dbMap['load_with_base_url'] == 1,
      'inject_js': dbMap['inject_js'],
      'content_render_mode': dbMap['content_render_mode'] ?? 0,
      'last_update_time': dbMap['last_update_time'],
      'custom_order': dbMap['custom_order'],
    };
  }

  Map<String, dynamic> _convertSourceToDb(Map<String, dynamic> sourceMap) {
    return {
      'source_url': sourceMap['source_url'],
      'source_name': sourceMap['source_name'] ?? '',
      'source_icon': sourceMap['source_icon'] ?? '',
      'source_group': sourceMap['source_group'],
      'source_comment': sourceMap['source_comment'],
      'enabled': _toInt(sourceMap['enabled'], defaultValue: 1),
      'variable_comment': sourceMap['variable_comment'],
      'js_lib': sourceMap['js_lib'],
      'enabled_cookie_jar': _toInt(
        sourceMap['enabled_cookie_jar'],
        defaultValue: 1,
      ),
      'concurrent_rate': sourceMap['concurrent_rate'],
      'header': sourceMap['header'],
      'login_url': sourceMap['login_url'],
      'login_ui': sourceMap['login_ui'],
      'login_check_js': sourceMap['login_check_js'],
      'cover_decode_js': sourceMap['cover_decode_js'],
      'sort_url': sourceMap['sort_url'],
      'single_url': _toInt(sourceMap['single_url'], defaultValue: 0),
      'article_style': sourceMap['article_style'] ?? 0,
      'rule_articles': sourceMap['rule_articles'],
      'rule_next_page': sourceMap['rule_next_page'],
      'rule_title': sourceMap['rule_title'],
      'rule_pub_date': sourceMap['rule_pub_date'],
      'rule_description': sourceMap['rule_description'],
      'rule_image': sourceMap['rule_image'],
      'rule_link': sourceMap['rule_link'],
      'rule_content': sourceMap['rule_content'],
      'content_whitelist': sourceMap['content_whitelist'],
      'content_blacklist': sourceMap['content_blacklist'],
      'should_override_url_loading': sourceMap['should_override_url_loading'],
      'style': sourceMap['style'],
      'enable_js': _toInt(sourceMap['enable_js'], defaultValue: 1),
      'load_with_base_url': _toInt(
        sourceMap['load_with_base_url'],
        defaultValue: 1,
      ),
      'inject_js': sourceMap['inject_js'],
      'content_render_mode': _toInt(
        sourceMap['content_render_mode'],
        defaultValue: 0,
      ),
      'last_update_time': sourceMap['last_update_time'] ?? 0,
      'custom_order': sourceMap['custom_order'] ?? 0,
    };
  }

  static int _toInt(dynamic value, {int defaultValue = 0}) {
    if (value == null) return defaultValue;
    if (value is bool) return value ? 1 : 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final lower = value.toLowerCase().trim();
      if (lower == 'true') return 1;
      if (lower == 'false') return 0;
      final intValue = int.tryParse(lower);
      return intValue ?? defaultValue;
    }
    return defaultValue;
  }

  Map<String, dynamic> _convertArticleFromDb(Map<String, dynamic> dbMap) {
    return {
      'origin': dbMap['origin'],
      'sort': dbMap['sort'],
      'title': dbMap['title'],
      'order': dbMap['order_num'],
      'link': dbMap['link'],
      'pub_date': dbMap['pub_date'],
      'description': dbMap['description'],
      'content': dbMap['content'],
      'image': dbMap['image'],
      'group': dbMap['group_name'],
      'read': (dbMap['read'] ?? 0) == 1,
      'variable': dbMap['variable'],
    };
  }

  Map<String, dynamic> _convertArticleToDb(Map<String, dynamic> articleMap) {
    return {
      'origin': articleMap['origin'],
      'sort': articleMap['sort'] ?? '',
      'title': articleMap['title'] ?? '',
      'order_num': articleMap['order'] ?? 0,
      'link': articleMap['link'],
      'pub_date': articleMap['pub_date'],
      'description': articleMap['description'],
      'content': articleMap['content'],
      'image': articleMap['image'],
      'group_name': articleMap['group'] ?? '默认分组',
      'read': (articleMap['read'] == true) ? 1 : 0,
      'variable': articleMap['variable'],
    };
  }

  Map<String, dynamic> _convertStarFromDb(Map<String, dynamic> dbMap) {
    return {
      'origin': dbMap['origin'],
      'sort': dbMap['sort'],
      'title': dbMap['title'],
      'star_time': dbMap['star_time'],
      'link': dbMap['link'],
      'pub_date': dbMap['pub_date'],
      'description': dbMap['description'],
      'content': dbMap['content'],
      'image': dbMap['image'],
      'group': dbMap['group_name'],
      'variable': dbMap['variable'],
    };
  }

  Map<String, dynamic> _convertStarToDb(Map<String, dynamic> starMap) {
    return {
      'origin': starMap['origin'],
      'sort': starMap['sort'] ?? '',
      'title': starMap['title'] ?? '',
      'star_time': starMap['star_time'],
      'link': starMap['link'],
      'pub_date': starMap['pub_date'],
      'description': starMap['description'],
      'content': starMap['content'],
      'image': starMap['image'],
      'group_name': starMap['group'] ?? '默认分组',
      'variable': starMap['variable'],
    };
  }

  Map<String, dynamic> _convertReadRecordFromDb(Map<String, dynamic> dbMap) {
    return {'record': dbMap['record'], 'read_time': dbMap['read_time']};
  }

  Map<String, dynamic> _convertReadRecordToDb(Map<String, dynamic> recordMap) {
    return {'record': recordMap['record'], 'read_time': recordMap['read_time']};
  }
}
