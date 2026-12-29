import 'package:legado_ios/apis/network/cookie_manager.dart' as runtime_cookie;
import 'dart:convert';
import 'package:flutter/foundation.dart' show mapEquals;

import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:sqflite/sqflite.dart';

/// 书源仓储类
class BookSourceRepository extends BaseRepository {
  BookSourceRepository({super.databaseService});

  static const String tableName = 'book_sources';

  /// 发现页书源列表专用字段投影（对齐 Android 的 `book_sources_part` 思路）
  ///
  /// 背景：
  /// - example 中书源非常大，`rule_search/rule_explore/...` JSON 字段体积可达 KB~MB；
  /// - 发现页仅展示书源名称/分组/类型/发现URL 等基础信息，不需要解析整套规则；
  /// - 如果仍然全量读取并 `jsonDecode` 规则字段，会导致 UI 首屏阻塞、进入发现页 >30s。
  ///
  /// 处理：
  /// - 列表页只查询必要列，避免读取大字段；
  /// - 列表页不解码 rule_* JSON，点击进入书源后再按需加载完整书源。
  static const List<String> _exploreListColumns = <String>[
    'book_source_url',
    'book_source_name',
    'book_source_group',
    'book_source_type',
    'book_url_pattern',
    'custom_order',
    'enabled',
    'enabled_explore',
    'js_lib',
    'enabled_cookie_jar',
    'concurrent_rate',
    'web_view_delay_time',
    'anti_crawler_config',
    'weight',
    'respond_time',
    'book_source_comment',
    'last_update_time',
    'variable_comment',
    'header',
    'login_url',
    'login_ui',
    'login_check_js',
    'cover_decode_js',
    'search_url',
    'explore_url',
    'explore_screen',
  ];

  /// 获取所有书源
  Future<List<BookSource>> getAllBookSources({String? orderBy}) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      orderBy: orderBy ?? 'weight DESC, last_update_time DESC',
    );
    // Convert from database format to model format
    return maps.map((Map<String, Object?> map) {
      // Use a local conversion method similar to DatabaseService
      return BookSource.fromStorage(_convertSourceFromDb(map));
    }).toList();
  }

  /// Startup validation reads metadata only, not rule or script payloads.
  Future<List<({String url, String name, String? comment})>>
  getBookSourceValidationEntries() async {
    final db = await database;
    final rows = await db.query(
      tableName,
      columns: ['book_source_url', 'book_source_name', 'book_source_comment'],
    );
    return [
      for (final row in rows)
        (
          url: row['book_source_url'] as String,
          name: row['book_source_name'] as String,
          comment: row['book_source_comment'] as String?,
        ),
    ];
  }

  /// Scope picker metadata. Includes disabled sources for explicit testing.
  Future<List<BookSourcePart>> getSearchSourceParts() async {
    final db = await database;
    final rows = await db.query(
      tableName,
      columns: [
        'book_source_url',
        'book_source_name',
        'book_source_group',
        'book_source_type',
        'enabled',
      ],
      // SQLite's default trim only removes spaces. Match Dart String.trim,
      // as used by SearchCandidates, without loading rule payloads.
      where: "trim(search_url, ?) != ''",
      whereArgs: const [
        '\t\n\u000b\f\r \u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004'
        '\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff',
      ],
      orderBy: 'weight DESC, last_update_time DESC',
    );
    return [
      for (final row in rows)
        BookSourcePart(
          bookSourceUrl: row['book_source_url'] as String,
          bookSourceName: row['book_source_name'] as String,
          bookSourceGroup: row['book_source_group'] as String?,
          bookSourceType: row['book_source_type'] as int,
          enabled: row['enabled'] == 1,
        ),
    ];
  }

  /// Convert database row to model format
  Map<String, dynamic> _convertSourceFromDb(Map<String, dynamic> dbMap) {
    return <String, dynamic>{
      'bookSourceUrl': dbMap['book_source_url'],
      'bookSourceName': dbMap['book_source_name'],
      'bookSourceGroup': dbMap['book_source_group'],
      'bookSourceType': dbMap['book_source_type'],
      'bookUrlPattern': dbMap['book_url_pattern'],
      'customOrder': dbMap['custom_order'],
      'enabled': dbMap['enabled'],
      'enabledExplore': dbMap['enabled_explore'],
      'jsLib': dbMap['js_lib'],
      'enabledCookieJar': dbMap['enabled_cookie_jar'],
      'concurrentRate': dbMap['concurrent_rate'],
      'webViewDelayTime': dbMap['web_view_delay_time'],
      'antiCrawlerConfig': dbMap['anti_crawler_config'],
      'weight': dbMap['weight'],
      'respondTime': dbMap['respond_time'],
      'bookSourceComment': dbMap['book_source_comment'],
      'lastUpdateTime': dbMap['last_update_time'],
      'variableComment': dbMap['variable_comment'],
      'header': dbMap['header'],
      'loginUrl': dbMap['login_url'],
      'loginUi': dbMap['login_ui'],
      'loginCheckJs': dbMap['login_check_js'],
      'coverDecodeJs': dbMap['cover_decode_js'],
      'searchUrl': dbMap['search_url'],
      'exploreUrl': dbMap['explore_url'],
      'exploreScreen': dbMap['explore_screen'],
      'ruleSearch': dbMap['rule_search'] != null
          ? _decodeJson(dbMap['rule_search'])
          : null,
      'ruleExplore': dbMap['rule_explore'] != null
          ? _decodeJson(dbMap['rule_explore'])
          : null,
      'ruleBookInfo': dbMap['rule_book_info'] != null
          ? _decodeJson(dbMap['rule_book_info'])
          : null,
      'ruleToc': dbMap['rule_toc'] != null
          ? _decodeJson(dbMap['rule_toc'])
          : null,
      'ruleContent': dbMap['rule_content'] != null
          ? _decodeJson(dbMap['rule_content'])
          : null,
      'cookies': dbMap['cookies'],
      'variable': dbMap['variable'],
    };
  }

  /// 发现页列表：只转换必要字段（不解码 rule_* JSON）
  Map<String, dynamic> _convertSourceFromDbLite(Map<String, Object?> dbMap) {
    return <String, dynamic>{
      'bookSourceUrl': dbMap['book_source_url'],
      'bookSourceName': dbMap['book_source_name'],
      'bookSourceGroup': dbMap['book_source_group'],
      'bookSourceType': dbMap['book_source_type'],
      'bookUrlPattern': dbMap['book_url_pattern'],
      'customOrder': dbMap['custom_order'],
      'enabled': dbMap['enabled'],
      'enabledExplore': dbMap['enabled_explore'],
      'jsLib': dbMap['js_lib'],
      'enabledCookieJar': dbMap['enabled_cookie_jar'],
      'concurrentRate': dbMap['concurrent_rate'],
      'webViewDelayTime': dbMap['web_view_delay_time'],
      'antiCrawlerConfig': dbMap['anti_crawler_config'],
      'weight': dbMap['weight'],
      'respondTime': dbMap['respond_time'],
      'bookSourceComment': dbMap['book_source_comment'],
      'lastUpdateTime': dbMap['last_update_time'],
      'variableComment': dbMap['variable_comment'],
      'header': dbMap['header'],
      'loginUrl': dbMap['login_url'],
      'loginUi': dbMap['login_ui'],
      'loginCheckJs': dbMap['login_check_js'],
      'coverDecodeJs': dbMap['cover_decode_js'],
      'searchUrl': dbMap['search_url'],
      'exploreUrl': dbMap['explore_url'],
      'exploreScreen': dbMap['explore_screen'],
    };
  }

  dynamic _decodeJson(String jsonStr) {
    try {
      return jsonDecode(jsonStr);
    } catch (e) {
      return null;
    }
  }

  Map<String, dynamic> _convertSourceToDb(Map<String, dynamic> sourceMap) {
    // Convert from camelCase (model) to snake_case (database)
    // Helper function to convert rule objects to JSON strings
    String? ruleToJson(dynamic rule) {
      if (rule == null) return null;
      if (rule is Map) {
        return jsonEncode(rule);
      }
      // If it's an object with a toJson method, call it first
      if (rule is SearchRule) {
        return jsonEncode(rule.toJson());
      }
      if (rule is ExploreRule) {
        return jsonEncode(rule.toJson());
      }
      if (rule is BookInfoRule) {
        return jsonEncode(rule.toJson());
      }
      if (rule is TocRule) {
        return jsonEncode(rule.toJson());
      }
      if (rule is ContentRule) {
        return jsonEncode(rule.toJson());
      }
      return null;
    }

    return <String, dynamic>{
      'book_source_url': sourceMap['bookSourceUrl'],
      'book_source_name': sourceMap['bookSourceName'],
      'book_source_group': sourceMap['bookSourceGroup'],
      'book_source_type': sourceMap['bookSourceType'],
      'book_url_pattern': sourceMap['bookUrlPattern'],
      'custom_order': sourceMap['customOrder'],
      'enabled': sourceMap['enabled'],
      'enabled_explore': sourceMap['enabledExplore'],
      'js_lib': sourceMap['jsLib'],
      'enabled_cookie_jar': sourceMap['enabledCookieJar'],
      'concurrent_rate': sourceMap['concurrentRate'],
      'web_view_delay_time': sourceMap['webViewDelayTime'],
      'anti_crawler_config': sourceMap['antiCrawlerConfig'],
      'weight': sourceMap['weight'],
      'respond_time': sourceMap['respondTime'],
      'book_source_comment': sourceMap['bookSourceComment'],
      'last_update_time': sourceMap['lastUpdateTime'],
      'variable_comment': sourceMap['variableComment'],
      'variable': sourceMap['variable'],
      'header': sourceMap['header'],
      'login_url': sourceMap['loginUrl'],
      'login_ui': sourceMap['loginUi'],
      'login_check_js': sourceMap['loginCheckJs'],
      'cover_decode_js': sourceMap['coverDecodeJs'],
      'search_url': sourceMap['searchUrl'],
      'explore_url': sourceMap['exploreUrl'],
      'explore_screen': sourceMap['exploreScreen'],
      'rule_search': ruleToJson(sourceMap['ruleSearch']),
      'rule_explore': ruleToJson(sourceMap['ruleExplore']),
      'rule_book_info': ruleToJson(sourceMap['ruleBookInfo']),
      'rule_toc': ruleToJson(sourceMap['ruleToc']),
      'rule_content': ruleToJson(sourceMap['ruleContent']),
    };
  }

  /// 获取启用的书源
  Future<List<BookSource>> getEnabledBookSources({String? orderBy}) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      where: 'enabled = ?',
      whereArgs: <int>[1],
      orderBy: orderBy ?? 'weight DESC',
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromStorage(_convertSourceFromDb(map)),
        )
        .toList();
  }

  /// Alias for getEnabledBookSources (used by services)
  Future<List<BookSource>> getEnabledSources({String? orderBy}) async {
    return getEnabledBookSources(orderBy: orderBy);
  }

  /// Alias for getBookSourcesByGroup (used by services)
  Future<List<BookSource>> getSourcesByGroup(
    String? group, {
    String? orderBy,
  }) async {
    if (group == null || group.isEmpty) {
      // Return ungrouped sources
      final Database db = await database;
      final List<Map<String, Object?>> maps = await db.query(
        tableName,
        where: 'book_source_group IS NULL OR book_source_group = ?',
        whereArgs: <String>[''],
        orderBy: orderBy ?? 'weight DESC',
      );
      return maps
          .map(
            (Map<String, Object?> map) =>
                BookSource.fromStorage(_convertSourceFromDb(map)),
          )
          .toList();
    }
    return getBookSourcesByGroup(group, orderBy: orderBy);
  }

  /// Get book sources by their URLs
  Future<List<BookSource>> getSourcesByUrls(List<String> sourceUrls) async {
    if (sourceUrls.isEmpty) return <BookSource>[];
    return querySourcesByUrls(await database, sourceUrls);
  }

  Future<List<BookSource>> querySourcesByUrls(
    DatabaseExecutor db,
    List<String> sourceUrls,
  ) async {
    if (sourceUrls.isEmpty) return [];
    final String placeholders = List<String>.filled(
      sourceUrls.length,
      '?',
    ).join(',');
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      where: 'book_source_url IN ($placeholders)',
      whereArgs: sourceUrls,
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromStorage(_convertSourceFromDb(map)),
        )
        .toList();
  }

  /// 根据URL获取书源
  Future<BookSource?> getBookSourceByUrl(String sourceUrl) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      where: 'book_source_url = ?',
      whereArgs: <String>[sourceUrl],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return BookSource.fromStorage(_convertSourceFromDb(maps.first));
  }

  /// 根据分组获取书源
  Future<List<BookSource>> getBookSourcesByGroup(
    String group, {
    String? orderBy,
  }) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      where: 'book_source_group LIKE ?',
      whereArgs: <String>['%$group%'],
      orderBy: orderBy ?? 'weight DESC',
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromStorage(_convertSourceFromDb(map)),
        )
        .toList();
  }

  /// 搜索书源
  Future<List<BookSource>> searchBookSources(
    String keyword, {
    int? limit,
  }) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      where: 'book_source_name LIKE ? OR book_source_url LIKE ?',
      whereArgs: <String>['%$keyword%', '%$keyword%'],
      orderBy: 'weight DESC',
      limit: limit,
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromStorage(_convertSourceFromDb(map)),
        )
        .toList();
  }

  /// 插入或更新书源
  Future<void> insertOrUpdateBookSource(BookSource source) async {
    final Database db = await database;
    await db.insert(
      tableName,
      _convertSourceToDb(source.toRuleJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await SourceEvidence.instance.sourcesChanged([source]);
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'insertOrUpdateBookSource',
    );
  }

  /// 批量插入或更新书源
  Future<void> insertOrUpdateBookSources(List<BookSource> sources) async {
    final Database db = await database;
    final Batch batch = db.batch();
    queueBackupSources(batch, sources);
    await batch.commit(noResult: true);
    await SourceEvidence.instance.sourcesChanged(sources);
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'insertOrUpdateBookSources',
    );
  }

  /// Apply import decisions only against the source observed during review.
  Future<List<BookSource>> importReviewedSources(
    Iterable<(BookSource, BookSource?)> decisions,
  ) async {
    final written = await transaction((txn) async {
      final written = <BookSource>[];
      for (final (source, existing) in decisions) {
        const whereUrl = 'book_source_url = ?';
        final urlArgs = [source.bookSourceUrl];
        final rows = await txn.query(
          tableName,
          columns: existing == null ? const ['book_source_url'] : null,
          where: whereUrl,
          whereArgs: urlArgs,
        );
        if (existing == null) {
          if (rows.isNotEmpty) continue;
          await txn.insert(tableName, _convertSourceToDb(source.toRuleJson()));
        } else {
          if (rows.isEmpty) continue;
          final current = BookSource.fromStorage(_convertSourceFromDb(rows.single));
          // Normalize legacy and current encodings through the same model.
          if (!mapEquals(
            _convertSourceToDb(existing.toRuleJson()),
            _convertSourceToDb(current.toRuleJson()),
          )) {
            continue;
          }
          await txn.update(
            tableName,
            _convertSourceToDb(source.toRuleJson()),
            where: whereUrl,
            whereArgs: urlArgs,
          );
        }
        written.add(source);
      }
      return written;
    });
    if (written.isNotEmpty) {
      await SourceEvidence.instance.sourcesChanged(written);
      BookSourceChangeNotifier.instance.notifyChanged(reason: 'importReviewedSources');
    }
    return written;
  }

  void queueBackupSources(Batch batch, List<BookSource> sources) {
    for (final BookSource source in sources) {
      batch.insert(
        tableName,
        _convertSourceToDb(source.toRuleJson()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// A request owns only `variable`. Compare the persisted request snapshot,
  /// including the prior store, in the UPDATE itself. An edit, replacement,
  /// deletion or competing save must win even with an unchanged timestamp.
  Future<void> saveRequestVariables(BookSource source, String updated) async {
    final expected = _convertSourceToDb(source.toRuleJson());
    final db = await database;
    final count = await db.update(
      tableName,
      {'variable': updated},
      // The fixed storage mapping supplies column names. sqflite doesn't
      // accept null bindings in whereArgs, including the first variable save.
      where: expected.entries
          .map(
            (entry) => entry.value == null
                ? '${entry.key} IS NULL'
                : '${entry.key} IS ?',
          )
          .join(' AND '),
      whereArgs: expected.values.whereType<Object>().toList(growable: false),
    );
    if (count == 0 ||
        BookSource.requestIdentity(source.variableStore) ==
            BookSource.requestIdentity(updated)) {
      return;
    }
    await SourceEvidence.instance.variablesSaved(source, updated);
    BookSourceChangeNotifier.instance.notifyChanged(reason: 'requestIdentity');
  }

  /// 更新书源
  Future<int> updateBookSource(BookSource source) async {
    final Database db = await database;
    final result = await db.update(
      tableName,
      _convertSourceToDb(source.toRuleJson()),
      where: 'book_source_url = ?',
      whereArgs: <String>[source.bookSourceUrl],
    );
    if (result != 0) await SourceEvidence.instance.sourcesChanged([source]);
    BookSourceChangeNotifier.instance.notifyChanged(reason: 'updateBookSource');
    return result;
  }

  /// 启用/禁用书源
  Future<int> setBookSourceEnabled(String sourceUrl, bool enabled) async {
    final result = await update(
      tableName,
      <String, int>{'enabled': enabled ? 1 : 0},
      where: 'book_source_url = ?',
      whereArgs: <String>[sourceUrl],
    );
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'setBookSourceEnabled',
    );
    return result;
  }

  /// 批量启用/禁用书源
  Future<void> setBookSourcesEnabled(
    List<String> sourceUrls,
    bool enabled,
  ) async {
    if (sourceUrls.isEmpty) return;

    await transaction((Transaction txn) async {
      for (final String url in sourceUrls) {
        await txn.update(
          tableName,
          <String, int>{'enabled': enabled ? 1 : 0},
          where: 'book_source_url = ?',
          whereArgs: <String>[url],
        );
      }
    });
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'setBookSourcesEnabled',
    );
  }

  /// 更新书源权重
  Future<int> updateBookSourceWeight(String sourceUrl, int weight) async {
    final result = await update(
      tableName,
      <String, int>{'weight': weight},
      where: 'book_source_url = ?',
      whereArgs: <String>[sourceUrl],
    );
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'updateBookSourceWeight',
    );
    return result;
  }

  /// 删除书源
  Future<int> deleteBookSource(String sourceUrl) async {
    final result = await delete(
      tableName,
      where: 'book_source_url = ?',
      whereArgs: <String>[sourceUrl],
    );
    await SourceEvidence.instance.removeSources([sourceUrl]);
    BookSourceChangeNotifier.instance.notifyChanged(reason: 'deleteBookSource');
    return result;
  }

  /// 批量删除书源
  Future<int> deleteBookSources(List<String> sourceUrls) async {
    if (sourceUrls.isEmpty) return 0;

    final String placeholders = List<String>.filled(
      sourceUrls.length,
      '?',
    ).join(',');
    final result = await delete(
      tableName,
      where: 'book_source_url IN ($placeholders)',
      whereArgs: sourceUrls,
    );
    await SourceEvidence.instance.removeSources(sourceUrls);
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'deleteBookSources',
    );
    return result;
  }

  /// 删除分组下的所有书源
  Future<int> deleteBookSourcesByGroup(String group) async {
    const where = 'book_source_group LIKE ?';
    final args = <String>['%$group%'];
    final (result, deletedUrls) = await transaction((txn) async {
      final rows = await txn.query(
        tableName,
        columns: ['book_source_url'],
        where: where,
        whereArgs: args,
      );
      final count = await txn.delete(tableName, where: where, whereArgs: args);
      return (count, rows.map((row) => row['book_source_url'] as String));
    });
    await SourceEvidence.instance.removeSources(deletedUrls);
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'deleteBookSourcesByGroup',
    );
    return result;
  }

  /// 清空所有书源
  Future<int> deleteAllBookSources() async {
    final (result, deletedUrls) = await transaction((txn) async {
      final rows = await txn.query(tableName, columns: ['book_source_url']);
      final count = await txn.delete(tableName);
      return (count, rows.map((row) => row['book_source_url'] as String));
    });
    await SourceEvidence.instance.clear(deletedUrls);
    BookSourceChangeNotifier.instance.notifyChanged(
      reason: 'deleteAllBookSources',
    );
    return result;
  }

  /// 获取书源数量
  Future<int> getBookSourceCount() async {
    return await count(tableName);
  }

  /// 获取启用的书源数量
  Future<int> getEnabledBookSourceCount() async {
    return await count(tableName, where: 'enabled = ?', whereArgs: <int>[1]);
  }

  /// 更新书源 Cookie
  ///
  /// 历史原因：`book_sources` 表不再维护 `cookies` 字段，统一写入 `cookies` 表。
  /// 只写入指定书源 URL，不将凭证复制到其他子域。
  Future<int> updateCookies(String sourceUrl, String cookies) async {
    final Database db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final urlsToSave = <String>{};

    final rawUrl = sourceUrl.trim();
    if (rawUrl.isNotEmpty) {
      urlsToSave.add(rawUrl);
    }

    if (urlsToSave.isEmpty) {
      return 0;
    }

    final batch = db.batch();
    for (final url in urlsToSave) {
      batch.insert('cookies', <String, dynamic>{
        'url': url,
        'cookie': cookies,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    final cookieManager = runtime_cookie.CookieManager();
    await cookieManager.initialize();
    await cookieManager.replaceCookie(rawUrl, cookies);

    BookSourceChangeNotifier.instance.notifyChanged(reason: 'updateCookies');
    return urlsToSave.length;
  }

  /// 获取分组列表
  Future<List<String>> getBookSourceGroups() async {
    final List<Map<String, Object?>> result = await rawQuery('''
      SELECT DISTINCT book_source_group
      FROM $tableName
      WHERE book_source_group IS NOT NULL AND book_source_group != ''
      ORDER BY book_source_group
    ''');

    final List<String> groups = <String>[];
    for (final Map<String, Object?> row in result) {
      final String? groupStr = row['book_source_group'] as String?;
      if (groupStr != null && groupStr.isNotEmpty) {
        // 分组可能包含多个值，用逗号分隔
        final Iterable<String> groupList = groupStr
            .split(',')
            .map((String e) => e.trim())
            .where((String e) => e.isNotEmpty);
        groups.addAll(groupList);
      }
    }

    return groups.toSet().toList()..sort();
  }

  /// 检查书源是否存在
  Future<bool> bookSourceExists(String sourceUrl) async {
    return await exists(
      tableName,
      where: 'book_source_url = ?',
      whereArgs: <String>[sourceUrl],
    );
  }

  /// 获取书源统计信息
  Future<Map<String, int>> getBookSourceStatistics() async {
    final int total = await getBookSourceCount();
    final int enabled = await getEnabledBookSourceCount();

    final List<Map<String, Object?>> typeCountResult = await rawQuery('''
      SELECT book_source_type, COUNT(*) as count
      FROM $tableName
      GROUP BY book_source_type
    ''');

    final Map<int, int> typeCount = <int, int>{};
    for (final Map<String, Object?> row in typeCountResult) {
      final int type = row['book_source_type'] as int;
      final int count = row['count'] as int;
      typeCount[type] = count;
    }

    return <String, int>{
      'total': total,
      'enabled': enabled,
      'disabled': total - enabled,
      'text': typeCount[0] ?? 0,
      'audio': typeCount[1] ?? 0,
      'image': typeCount[2] ?? 0,
      'file': typeCount[3] ?? 0,
    };
  }

  /// 获取所有启用的、有发现功能的书源
  ///
  /// 对齐 Android 实现：同时检查 enabled、enabled_explore 和 explore_url
  /// - enabled = 1：书源总开关启用
  /// - enabled_explore = 1：发现功能开关启用
  /// - explore_url IS NOT NULL AND != ''：配置了发现规则
  ///
  /// 返回启用且配置了发现URL的书源列表
  Future<List<BookSource>> getExploreEnabledSources({String? orderBy}) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      columns: _exploreListColumns,
      where:
          'enabled = ? AND enabled_explore = ? AND explore_url IS NOT NULL AND explore_url != ?',
      whereArgs: <Object>[1, 1, ''],
      orderBy: orderBy ?? 'weight DESC',
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromJson(_convertSourceFromDbLite(map)),
        )
        .toList();
  }

  /// 根据分组获取启用的、有发现功能的书源
  ///
  /// 对齐 Android 实现：同时检查 enabled、enabled_explore 和 explore_url
  ///
  /// [group] 分组名称
  ///
  /// 返回指定分组下启用且配置了发现URL的书源列表
  Future<List<BookSource>> getExploreEnabledSourcesByGroup(
    String group, {
    String? orderBy,
  }) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      columns: _exploreListColumns,
      where:
          'enabled = ? AND enabled_explore = ? AND explore_url IS NOT NULL AND explore_url != ? AND book_source_group LIKE ?',
      whereArgs: <Object>[1, 1, '', '%$group%'],
      orderBy: orderBy ?? 'weight DESC',
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromJson(_convertSourceFromDbLite(map)),
        )
        .toList();
  }

  /// 获取有发现功能的书源数量
  ///
  /// 对齐 Android 实现：同时检查 enabled、enabled_explore 和 explore_url
  ///
  /// 返回启用且配置了发现URL的书源数量
  Future<int> getExploreEnabledSourceCount() async {
    return await count(
      tableName,
      where:
          'enabled = ? AND enabled_explore = ? AND explore_url IS NOT NULL AND explore_url != ?',
      whereArgs: <Object>[1, 1, ''],
    );
  }

  /// 获取发现分组列表
  ///
  /// 对齐 Android 实现：同时检查 enabled、enabled_explore 和 explore_url
  ///
  /// 返回所有有发现功能的书源的分组列表
  Future<List<String>> getExploreGroups() async {
    final List<Map<String, Object?>> result = await rawQuery('''
      SELECT DISTINCT book_source_group
      FROM $tableName
      WHERE enabled = 1
        AND enabled_explore = 1
        AND explore_url IS NOT NULL
        AND explore_url != ''
        AND book_source_group IS NOT NULL
        AND book_source_group != ''
      ORDER BY book_source_group
    ''');

    final List<String> groups = <String>[];
    for (final Map<String, Object?> row in result) {
      final String? groupStr = row['book_source_group'] as String?;
      if (groupStr != null && groupStr.isNotEmpty) {
        // 分组可能包含多个值，用逗号分隔
        final Iterable<String> groupList = groupStr
            .split(',')
            .map((String e) => e.trim())
            .where((String e) => e.isNotEmpty);
        groups.addAll(groupList);
      }
    }

    return groups.toSet().toList()..sort();
  }

  /// 搜索有发现功能的书源
  ///
  /// 对齐 Android 实现：同时检查 enabled、enabled_explore 和 explore_url
  ///
  /// [keyword] 搜索关键词
  ///
  /// 返回匹配的书源列表
  Future<List<BookSource>> searchExploreEnabledSources(
    String keyword, {
    int? limit,
  }) async {
    final Database db = await database;
    final List<Map<String, Object?>> maps = await db.query(
      tableName,
      columns: _exploreListColumns,
      where: '''
        enabled = ? AND enabled_explore = ? AND explore_url IS NOT NULL AND explore_url != ?
        AND (book_source_name LIKE ? OR book_source_url LIKE ?)
      ''',
      whereArgs: <Object>[1, 1, '', '%$keyword%', '%$keyword%'],
      orderBy: 'weight DESC',
      limit: limit,
    );
    return maps
        .map(
          (Map<String, Object?> map) =>
              BookSource.fromJson(_convertSourceFromDbLite(map)),
        )
        .toList();
  }
}
