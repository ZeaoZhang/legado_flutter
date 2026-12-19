import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// RSS收藏仓储类
/// 管理RSS文章的收藏数据
class RssStarRepository extends BaseRepository {
  static const String tableName = 'rss_stars';

  /// Constructor
  RssStarRepository({super.databaseService});

  // ===== 基础CRUD操作 =====

  /// 获取收藏文章
  Future<RssStar?> getRssStar(String origin, String link) async {
    final maps = await query(
      tableName,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssStar.fromJson(_convertFromDb(maps.first));
  }

  /// 添加收藏
  Future<void> insertRssStar(RssStar star) async {
    await insert(tableName, _convertToDb(star.toJson()));
  }

  /// 删除收藏
  Future<int> deleteRssStar(String origin, String link) async {
    return await delete(
      tableName,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
    );
  }

  /// 检查是否已收藏
  Future<bool> isStarred(String origin, String link) async {
    return await exists(
      tableName,
      where: 'origin = ? AND link = ?',
      whereArgs: [origin, link],
    );
  }

  /// 切换收藏状态
  Future<bool> toggleStar(RssArticle article) async {
    final isCurrentlyStarred = await isStarred(article.origin, article.link);

    if (isCurrentlyStarred) {
      await deleteRssStar(article.origin, article.link);
      return false;
    } else {
      await insertRssStar(article.toStar());
      return true;
    }
  }

  // ===== 查询操作 =====

  /// 获取所有收藏
  Future<List<RssStar>> getAllRssStars() async {
    final maps = await query(tableName, orderBy: 'star_time DESC');
    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  /// 按来源获取收藏
  Future<List<RssStar>> getRssStarsByOrigin(String origin) async {
    final maps = await query(
      tableName,
      where: 'origin = ?',
      whereArgs: [origin],
      orderBy: 'star_time DESC',
    );

    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  /// 按分组获取收藏
  Future<List<RssStar>> getRssStarsByGroup(String group) async {
    final maps = await query(
      tableName,
      where: 'group_name = ?',
      whereArgs: [group],
      orderBy: 'star_time DESC',
    );

    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取最近收藏
  Future<List<RssStar>> getRecentRssStars({int limit = 20}) async {
    final maps = await query(
      tableName,
      orderBy: 'star_time DESC',
      limit: limit,
    );

    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  /// 搜索收藏
  Future<List<RssStar>> searchRssStars(String query) async {
    final maps = await this.query(
      tableName,
      where: 'title LIKE ? OR description LIKE ?',
      whereArgs: ['%$query%', '%$query%'],
      orderBy: 'star_time DESC',
    );

    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取所有分组
  Future<List<String>> getAllGroups() async {
    final maps = await rawQuery(
      'SELECT DISTINCT group_name FROM $tableName ORDER BY group_name',
    );

    return maps.map((map) => map['group_name'] as String).toList();
  }

  /// 获取所有来源
  Future<List<String>> getAllOrigins() async {
    final maps = await rawQuery(
      'SELECT DISTINCT origin FROM $tableName ORDER BY origin',
    );

    return maps.map((map) => map['origin'] as String).toList();
  }

  // ===== 统计操作 =====

  /// 获取收藏总数
  Future<int> getRssStarCount() async {
    return await count(tableName);
  }

  /// 获取指定来源的收藏数
  Future<int> getRssStarCountByOrigin(String origin) async {
    return await count(tableName, where: 'origin = ?', whereArgs: [origin]);
  }

  /// 获取指定分组的收藏数
  Future<int> getRssStarCountByGroup(String group) async {
    return await count(tableName, where: 'group_name = ?', whereArgs: [group]);
  }

  /// 获取收藏统计
  Future<Map<String, dynamic>> getRssStarStatistics() async {
    final totalCount = await getRssStarCount();
    final groups = await getAllGroups();
    final origins = await getAllOrigins();

    final groupStats = <Map<String, dynamic>>[];
    for (final group in groups) {
      final count = await getRssStarCountByGroup(group);
      groupStats.add({'group': group, 'count': count});
    }

    final originStats = <Map<String, dynamic>>[];
    for (final origin in origins) {
      final count = await getRssStarCountByOrigin(origin);
      originStats.add({'origin': origin, 'count': count});
    }

    return {
      'total_count': totalCount,
      'group_count': groups.length,
      'origin_count': origins.length,
      'groups': groupStats,
      'origins': originStats,
    };
  }

  // ===== 批量操作 =====

  /// 批量插入收藏
  Future<void> insertRssStars(List<RssStar> stars) async {
    await insertBatch(
      tableName,
      stars.map((star) => _convertToDb(star.toJson())).toList(),
    );
  }

  /// 批量删除收藏
  Future<int> deleteRssStars(List<RssStar> stars) async {
    int count = 0;
    for (final star in stars) {
      count += await deleteRssStar(star.origin, star.link);
    }
    return count;
  }

  /// 删除指定来源的所有收藏
  Future<int> deleteRssStarsByOrigin(String origin) async {
    return await delete(tableName, where: 'origin = ?', whereArgs: [origin]);
  }

  /// 删除指定分组的所有收藏
  Future<int> deleteRssStarsByGroup(String group) async {
    return await delete(tableName, where: 'group_name = ?', whereArgs: [group]);
  }

  /// 清空所有收藏
  Future<int> clearAllRssStars() async {
    return await truncate(tableName);
  }

  // ===== 分组管理 =====

  /// 更新收藏分组
  Future<void> updateRssStarGroup(
    String origin,
    String link,
    String newGroup,
  ) async {
    final star = await getRssStar(origin, link);
    if (star != null) {
      await insert(
        tableName,
        _convertToDb(star.copyWith(group: newGroup).toJson()),
      );
    }
  }

  /// 批量更新分组
  Future<void> updateRssStarsGroup(List<RssStar> stars, String newGroup) async {
    for (final star in stars) {
      await updateRssStarGroup(star.origin, star.link, newGroup);
    }
  }

  /// 重命名分组
  Future<int> renameGroup(String oldGroup, String newGroup) async {
    return await update(
      tableName,
      {'group_name': newGroup},
      where: 'group_name = ?',
      whereArgs: [oldGroup],
    );
  }

  /// 合并分组
  Future<void> mergeGroups(
    List<String> sourceGroups,
    String targetGroup,
  ) async {
    for (final sourceGroup in sourceGroups) {
      await renameGroup(sourceGroup, targetGroup);
    }
  }

  // ===== 排序操作 =====

  /// 按标题排序获取收藏
  Future<List<RssStar>> getRssStarsSortedByTitle({
    bool ascending = true,
  }) async {
    final maps = await query(
      tableName,
      orderBy: 'title ${ascending ? 'ASC' : 'DESC'}',
    );

    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  /// 按发布时间排序获取收藏
  Future<List<RssStar>> getRssStarsSortedByPubDate({
    bool ascending = false,
  }) async {
    final maps = await query(
      tableName,
      orderBy: 'pub_date ${ascending ? 'ASC' : 'DESC'}',
    );

    return maps.map((map) => RssStar.fromJson(_convertFromDb(map))).toList();
  }

  // ===== 导出导入 =====

  /// 导出收藏为JSON
  Future<List<Map<String, dynamic>>> exportRssStars() async {
    final stars = await getAllRssStars();
    return stars.map((star) => star.toJson()).toList();
  }

  /// 从JSON导入收藏
  Future<void> importRssStars(
    List<Map<String, dynamic>> starsJson, {
    bool replace = false,
  }) async {
    if (replace) {
      await clearAllRssStars();
    }

    final stars = starsJson.map((json) => RssStar.fromJson(json)).toList();
    await insertRssStars(stars);
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'origin': dbMap['origin'],
      'sort': dbMap['sort'] ?? '',
      'title': dbMap['title'] ?? '',
      'star_time': dbMap['star_time'],
      'link': dbMap['link'],
      'pub_date': dbMap['pub_date'],
      'description': dbMap['description'],
      'content': dbMap['content'],
      'image': dbMap['image'],
      'group': dbMap['group_name'] ?? '默认分组',
      'variable': dbMap['variable'],
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> starMap) {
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
}
