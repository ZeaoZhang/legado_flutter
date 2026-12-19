import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

/// RSS 源仓储
/// 管理 RSS 订阅源的数据持久化
class RssSourceRepository extends BaseRepository {
  static RssSourceRepository? _instance;

  static RssSourceRepository get instance {
    _instance ??= RssSourceRepository._();
    return _instance!;
  }

  RssSourceRepository._({DatabaseService? databaseService})
    : super(databaseService: databaseService ?? DatabaseService.instance);

  static const String tableName = 'rss_sources';

  /// 获取所有 RSS 源
  Future<List<RssSource>> getAllSources({String? orderBy}) async {
    final maps = await query(tableName, orderBy: orderBy ?? 'custom_order ASC');
    return maps.map((map) => RssSource.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取启用的 RSS 源
  Future<List<RssSource>> getEnabledSources({String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'enabled = ?',
      whereArgs: [1],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps.map((map) => RssSource.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取禁用的 RSS 源
  Future<List<RssSource>> getDisabledSources({String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'enabled = ?',
      whereArgs: [0],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps.map((map) => RssSource.fromJson(_convertFromDb(map))).toList();
  }

  /// 根据 URL 获取 RSS 源
  Future<RssSource?> getSourceByUrl(String sourceUrl) async {
    final maps = await query(
      tableName,
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return RssSource.fromJson(_convertFromDb(maps.first));
  }

  Future<List<RssSource>> getSourcesByUrls(
    List<String> urls, {
    DatabaseExecutor? executor,
  }) async {
    if (urls.isEmpty) return [];
    final placeholders = List.filled(urls.length, '?').join(',');
    final rows = await (executor ?? await database).query(
      tableName,
      where: 'source_url IN ($placeholders)',
      whereArgs: urls,
    );
    return [for (final row in rows) RssSource.fromJson(_convertFromDb(row))];
  }

  /// 根据分组获取 RSS 源
  Future<List<RssSource>> getSourcesByGroup(
    String group, {
    String? orderBy,
  }) async {
    final maps = await query(
      tableName,
      where:
          'source_group = ? OR source_group LIKE ? OR source_group LIKE ? OR source_group LIKE ?',
      whereArgs: [group, '$group,%', '%,$group', '%,$group,%'],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps.map((map) => RssSource.fromJson(_convertFromDb(map))).toList();
  }

  /// 搜索 RSS 源
  Future<List<RssSource>> searchSources(
    String keyword, {
    String? orderBy,
  }) async {
    final maps = await query(
      tableName,
      where: 'source_name LIKE ? OR source_url LIKE ? OR source_comment LIKE ?',
      whereArgs: ['%$keyword%', '%$keyword%', '%$keyword%'],
      orderBy: orderBy ?? 'custom_order ASC',
    );
    return maps.map((map) => RssSource.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取所有分组
  Future<List<String>> getAllGroups() async {
    final maps = await rawQuery(
      'SELECT DISTINCT source_group FROM $tableName WHERE TRIM(source_group) != \'\'',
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

  /// 插入或更新 RSS 源
  Future<void> insertOrUpdate(RssSource source) async {
    await insert(tableName, _convertToDb(source.toJson()));
  }

  /// 批量插入或更新 RSS 源
  Future<void> insertOrUpdateBatch(List<RssSource> sources) async {
    final batch = (await database).batch();
    queueUpserts(batch, sources);
    await batch.commit(noResult: true);
  }

  void queueUpserts(Batch batch, List<RssSource> sources) {
    for (final source in sources) {
      batch.insert(
        tableName,
        _convertToDb(source.toJson()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// 更新 RSS 源
  Future<int> updateSource(RssSource source) async {
    return await update(
      tableName,
      _convertToDb(source.toJson()),
      where: 'source_url = ?',
      whereArgs: [source.sourceUrl],
    );
  }

  /// 启用/禁用 RSS 源
  Future<int> setSourceEnabled(String sourceUrl, bool enabled) async {
    return await update(
      tableName,
      {'enabled': enabled ? 1 : 0},
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 批量启用/禁用 RSS 源
  Future<void> setSourcesEnabled(List<String> sourceUrls, bool enabled) async {
    if (sourceUrls.isEmpty) return;

    await transaction((txn) async {
      for (final url in sourceUrls) {
        await txn.update(
          tableName,
          {'enabled': enabled ? 1 : 0},
          where: 'source_url = ?',
          whereArgs: [url],
        );
      }
    });
  }

  /// 更新源排序
  Future<int> updateSourceOrder(String sourceUrl, int order) async {
    return await update(
      tableName,
      {'custom_order': order},
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 删除 RSS 源
  Future<int> deleteSource(String sourceUrl) async {
    return await delete(
      tableName,
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 批量删除 RSS 源
  Future<int> deleteSources(List<String> sourceUrls) async {
    if (sourceUrls.isEmpty) return 0;

    final placeholders = List.filled(sourceUrls.length, '?').join(',');
    return await delete(
      tableName,
      where: 'source_url IN ($placeholders)',
      whereArgs: sourceUrls,
    );
  }

  /// 根据分组删除 RSS 源
  Future<int> deleteSourcesByGroup(String group) async {
    return await delete(
      tableName,
      where:
          'source_group = ? OR source_group LIKE ? OR source_group LIKE ? OR source_group LIKE ?',
      whereArgs: [group, '$group,%', '%,$group', '%,$group,%'],
    );
  }

  /// 清空所有 RSS 源
  Future<int> deleteAllSources() async {
    return await truncate(tableName);
  }

  /// 检查 RSS 源是否存在
  Future<bool> sourceExists(String sourceUrl) async {
    return await exists(
      tableName,
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  /// 获取 RSS 源数量
  Future<int> getSourceCount() async {
    return await count(tableName);
  }

  /// 获取启用的 RSS 源数量
  Future<int> getEnabledSourceCount() async {
    return await count(tableName, where: 'enabled = ?', whereArgs: [1]);
  }

  /// 获取 RSS 源统计信息
  Future<Map<String, int>> getSourceStatistics() async {
    final total = await getSourceCount();
    final enabled = await getEnabledSourceCount();

    final singleUrlCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE single_url = 1
    ''');

    final enableJsCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE enable_js = 1
    ''');

    return {
      'total': total,
      'enabled': enabled,
      'disabled': total - enabled,
      'single_url': (singleUrlCountResult.first['count'] as int?) ?? 0,
      'enable_js': (enableJsCountResult.first['count'] as int?) ?? 0,
    };
  }

  /// 从数据库格式转换
  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'source_url': dbMap['source_url'] ?? '',
      'source_name': dbMap['source_name'] ?? '',
      'source_icon': dbMap['source_icon'] ?? '',
      'source_group': dbMap['source_group'],
      'source_comment': dbMap['source_comment'],
      'enabled': dbMap['enabled'] ?? 1, // 保持整数，由 fromJson 转换器处理
      'variable_comment': dbMap['variable_comment'],
      'js_lib': dbMap['js_lib'],
      'enabled_cookie_jar': dbMap['enabled_cookie_jar'] ?? 1, // 保持整数
      'concurrent_rate': dbMap['concurrent_rate'],
      'header': dbMap['header'],
      'login_url': dbMap['login_url'],
      'login_ui': dbMap['login_ui'],
      'login_check_js': dbMap['login_check_js'],
      'cover_decode_js': dbMap['cover_decode_js'],
      'sort_url': dbMap['sort_url'],
      'single_url': dbMap['single_url'] ?? 0, // 保持整数
      'article_style': dbMap['article_style'] ?? 0,
      'rule_articles': dbMap['rule_articles'],
      'rule_next_page': dbMap['rule_next_page'] ?? dbMap['rule_next_url'],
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
      'enable_js': dbMap['enable_js'] ?? 0, // 保持整数
      'load_with_base_url': dbMap['load_with_base_url'] ?? 0, // 保持整数
      'inject_js': dbMap['inject_js'],
      'content_render_mode': dbMap['content_render_mode'] ?? 0,
      'last_update_time': dbMap['last_update_time'] ?? 0,
      'custom_order': dbMap['custom_order'] ?? 0,
    };
  }

  /// 转换为数据库格式
  Map<String, dynamic> _convertToDb(Map<String, dynamic> sourceMap) {
    return {
      'source_url': sourceMap['source_url'] ?? sourceMap['sourceUrl'] ?? '',
      'source_name': sourceMap['source_name'] ?? sourceMap['sourceName'] ?? '',
      'source_icon': sourceMap['source_icon'] ?? sourceMap['sourceIcon'] ?? '',
      'source_group': sourceMap['source_group'] ?? sourceMap['sourceGroup'],
      'source_comment':
          sourceMap['source_comment'] ?? sourceMap['sourceComment'],
      'enabled': _toInt(sourceMap['enabled']), // 支持 bool 或 int
      'variable_comment':
          sourceMap['variable_comment'] ?? sourceMap['variableComment'],
      'js_lib': sourceMap['js_lib'] ?? sourceMap['jsLib'],
      'enabled_cookie_jar': _toInt(
        sourceMap['enabled_cookie_jar'] ?? sourceMap['enabledCookieJar'],
      ), // 支持 bool 或 int
      'concurrent_rate':
          sourceMap['concurrent_rate'] ?? sourceMap['concurrentRate'],
      'header': sourceMap['header'],
      'login_url': sourceMap['login_url'] ?? sourceMap['loginUrl'],
      'login_ui': sourceMap['login_ui'] ?? sourceMap['loginUi'],
      'login_check_js':
          sourceMap['login_check_js'] ?? sourceMap['loginCheckJs'],
      'cover_decode_js':
          sourceMap['cover_decode_js'] ?? sourceMap['coverDecodeJs'],
      'sort_url': sourceMap['sort_url'] ?? sourceMap['sortUrl'],
      'single_url': _toInt(
        sourceMap['single_url'] ?? sourceMap['singleUrl'],
        defaultValue: 0,
      ), // 支持 bool 或 int
      'article_style':
          sourceMap['article_style'] ?? sourceMap['articleStyle'] ?? 0,
      'rule_articles': sourceMap['rule_articles'] ?? sourceMap['ruleArticles'],
      'rule_next_page':
          sourceMap['rule_next_page'] ?? sourceMap['ruleNextPage'],
      'rule_title': sourceMap['rule_title'] ?? sourceMap['ruleTitle'],
      'rule_pub_date': sourceMap['rule_pub_date'] ?? sourceMap['rulePubDate'],
      'rule_description':
          sourceMap['rule_description'] ?? sourceMap['ruleDescription'],
      'rule_image': sourceMap['rule_image'] ?? sourceMap['ruleImage'],
      'rule_link': sourceMap['rule_link'] ?? sourceMap['ruleLink'],
      'rule_content': sourceMap['rule_content'] ?? sourceMap['ruleContent'],
      'content_whitelist':
          sourceMap['content_whitelist'] ?? sourceMap['contentWhitelist'],
      'content_blacklist':
          sourceMap['content_blacklist'] ?? sourceMap['contentBlacklist'],
      'should_override_url_loading':
          sourceMap['should_override_url_loading'] ??
          sourceMap['shouldOverrideUrlLoading'],
      'style': sourceMap['style'],
      'enable_js': _toInt(
        sourceMap['enable_js'] ?? sourceMap['enableJs'],
      ), // 支持 bool 或 int
      'load_with_base_url': _toInt(
        sourceMap['load_with_base_url'] ?? sourceMap['loadWithBaseUrl'],
        defaultValue: 1,
      ), // 支持 bool 或 int
      'inject_js': sourceMap['inject_js'] ?? sourceMap['injectJs'],
      'content_render_mode':
          sourceMap['content_render_mode'] ??
          sourceMap['contentRenderMode'] ??
          0,
      'last_update_time':
          sourceMap['last_update_time'] ??
          sourceMap['lastUpdateTime'] ??
          DateTime.now().millisecondsSinceEpoch,
      'custom_order':
          sourceMap['custom_order'] ?? sourceMap['customOrder'] ?? 0,
    };
  }

  /// 辅助函数：将 bool 或 int 转换为 int (用于数据库存储)
  static int _toInt(dynamic value, {int defaultValue = 1}) {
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
}
