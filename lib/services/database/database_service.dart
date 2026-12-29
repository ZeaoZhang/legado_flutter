import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:synchronized/synchronized.dart';

import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/reading_progress.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/database/cookie_dao.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/utils/rss_read_record_key.dart';

/// 全局 CookieDao 实例（对齐 Android: appDb.cookieDao）
CookieDao get cookieDao => CookieDao(DatabaseService.instance);

class RssSourceSaveException implements Exception {
  const RssSourceSaveException(this.message);
  final String message;

  @override
  String toString() => message;
}

class DatabaseService {
  static final DatabaseService instance = DatabaseService._internal();
  DatabaseService._internal();
  factory DatabaseService() => instance;

  /// 当前数据库版本
  /// v3: 添加 book_sources.variable 字段与复合索引
  static const int _currentVersion = 3;

  static Database? _database;
  static Database? _testDatabase;
  final _snapshotLock = Lock();

  Future<Database> get database async {
    // 优先使用测试数据库（如果已设置）
    if (_testDatabase != null) {
      return _testDatabase!;
    }

    _database ??= await _initDatabase();
    if (_database == null) {
      throw StateError(
        'Failed to initialize database - database is null after initialization',
      );
    }
    return _database!;
  }

  /// 设置测试数据库（仅用于测试）
  Future<void> setTestDatabase(Database testDb) async {
    _testDatabase = testDb;
    await _ensureRuntimeSchema(testDb);
  }

  /// Rebuild the full application schema in an already-open test database.
  ///
  /// This is intentionally limited to tests so release smoke suites can share
  /// the same schema creation path as a fresh app install.
  Future<void> recreateSchemaForTest(Database testDb) async {
    await _onUpgrade(testDb, 0, _currentVersion);
    await _ensureRuntimeSchema(testDb);
  }

  /// 清除测试数据库（测试完成后调用）
  void clearTestDatabase() {
    _testDatabase = null;
  }

  Future<String> getDbPath() async {
    return join(await getDatabasesPath(), AppConstants.databaseName);
  }

  // SQLite includes committed WAL pages without closing the shared connection.
  Future<void> writeSnapshot(String destination) =>
      _snapshotLock.synchronized(() async {
        final db = await database;
        await db.execute('VACUUM INTO ?', [destination]);
      });

  Future<Database> _openSnapshot(String file) =>
      openDatabase(file, readOnly: true, singleInstance: false);

  Future<bool> isCompatibleSnapshot(String file) async {
    final source = await _openSnapshot(file);
    try {
      return await _snapshotProjection(source, await database) != null;
    } finally {
      await source.close();
    }
  }

  // Only known runtime schema additions may be absent. Omit them from the
  // INSERT so the destination supplies its own default (or NULL).
  static const _legacySnapshotColumns = {
    'books': {'toc_rule'},
    'book_sources': {'web_view_delay_time', 'anti_crawler_config'},
    'bookmarks': {'book_url'},
    'replace_rules': {
      'scope_title',
      'scope_content',
      'exclude_scope',
      'timeout',
    },
    'http_tts': {
      'login_url',
      'login_ui',
      'header',
      'js_lib',
      'enabled_cookie_jar',
      'login_check_js',
    },
  };

  // Snapshots created before these runtime tables were added may omit them.
  static const _legacySnapshotTables = {
    'dict_query_history',
    'chapter_cache_source_changes',
    'legacy_chapter_cache_identity',
    'rss_variable_migration_receipts',
  };

  static const _legacyDictColumns = {
    'id': (type: 'INTEGER', pk: 1),
    'name': (type: 'TEXT', pk: 0),
    'url': (type: 'TEXT', pk: 0),
    'enabled': (type: 'INTEGER', pk: 0),
    'rule_type': (type: 'INTEGER', pk: 0),
    'last_update_time': (type: 'INTEGER', pk: 0),
  };
  static const _currentDictColumns = {
    'name': (type: 'TEXT', pk: 1),
    'url_rule': (type: 'TEXT', pk: 0),
    'show_rule': (type: 'TEXT', pk: 0),
    'enabled': (type: 'INTEGER', pk: 0),
    'sort_number': (type: 'INTEGER', pk: 0),
    'last_update_time': (type: 'INTEGER', pk: 0),
  };
  static const _migratedDictColumns = {
    ..._legacyDictColumns,
    'url_rule': (type: 'TEXT', pk: 0),
    'show_rule': (type: 'TEXT', pk: 0),
    'sort_number': (type: 'INTEGER', pk: 0),
  };

  // v1.0.0 keyed rules by id and stored the query in url. An upgraded
  // installation may still have that layout plus the runtime-added columns.
  List<String>? _dictSnapshotProjection(
    Map<String, Map<String, Object?>> source,
    Map<String, Map<String, Object?>> destination,
  ) {
    bool matches(
      Map<String, ({String type, int pk})> schema,
      Map<String, Map<String, Object?>> columns,
    ) =>
        columns.length == schema.length &&
        schema.entries.every((entry) {
          final column = columns[entry.key];
          return column != null &&
              column['hidden'] == 0 &&
              column['pk'] == entry.value.pk &&
              (column['type'] as String).toUpperCase() == entry.value.type;
        });

    final original = matches(_legacyDictColumns, source);
    final migrated = matches(_migratedDictColumns, source);
    if (!original && !migrated && !matches(_currentDictColumns, source)) {
      return null;
    }
    if (matches(_migratedDictColumns, destination)) {
      if (migrated) return _migratedDictColumns.keys.map(_identifier).toList();
      if (original) {
        return [
          ..._legacyDictColumns.keys.map(_identifier),
          '"url" AS "url_rule"',
        ];
      }
    } else if (!matches(_currentDictColumns, destination)) {
      return null;
    }
    return original
        ? ['"name"', '"url" AS "url_rule"', '"enabled"', '"last_update_time"']
        : _currentDictColumns.keys.map(_identifier).toList();
  }

  Future<Map<String, List<String>>?> _snapshotProjection(
    DatabaseExecutor source,
    DatabaseExecutor destination,
  ) async {
    await source.execute('PRAGMA trusted_schema = OFF');
    final version = await source.rawQuery('PRAGMA main.user_version');
    if (version.single.values.single != _currentVersion) return null;
    final required = await _snapshotTables(destination);
    final available = await _snapshotTables(source);
    if (!required.contains('books') ||
        !available.containsAll(required.difference(_legacySnapshotTables)) ||
        !required.containsAll(available)) {
      return null;
    }
    final projection = <String, List<String>>{};
    for (final table in required) {
      if (!available.contains(table)) {
        projection[table] = const [];
        continue;
      }
      final pragma = 'PRAGMA main.table_xinfo(${_identifier(table)})';
      final columns = {
        for (final column in await source.rawQuery(pragma))
          column['name'] as String: column,
      };
      final target = {
        for (final column in await destination.rawQuery(pragma))
          column['name'] as String: column,
      };
      if (table == 'dict_rules') {
        final fields = _dictSnapshotProjection(columns, target);
        if (fields == null) return null;
        projection[table] = fields;
        continue;
      }
      if (columns.keys.any((field) => !target.containsKey(field))) return null;
      final fields = projection[table] = [];
      for (final entry in target.entries) {
        final field = entry.key;
        final column = entry.value;
        final incoming = columns[field];
        if (incoming == null) {
          if (_legacySnapshotColumns[table]?.contains(field) ?? false) continue;
          return null;
        }
        if (incoming['hidden'] != column['hidden'] ||
            incoming['notnull'] != column['notnull'] ||
            incoming['pk'] != column['pk'] ||
            (incoming['type'] as String).toUpperCase() !=
                (column['type'] as String).toUpperCase()) {
          return null;
        }
        fields.add(_identifier(field));
      }
    }
    final result = await source.rawQuery('PRAGMA quick_check(1)');
    return result.single.values.single == 'ok' ? projection : null;
  }

  Future<Set<String>> _snapshotTables(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      "SELECT name, sql FROM main.sqlite_master WHERE type = 'table' "
      "AND name NOT GLOB 'sqlite_*' AND name != 'android_metadata'",
    );
    return {
      for (final row in rows)
        if (!(row['sql'] as String).toUpperCase().startsWith('CREATE TABLE '))
          throw const FormatException('不支持的数据库表结构')
        else
          row['name'] as String,
    };
  }

  // Restore rows, never foreign schema or triggers. SQLite rolls back all
  // tables together on error or interruption; the live file is never replaced.
  Future<void> restoreSnapshot(
    String file, {
    required Set<String> localConfigKeys,
    Set<String> preserveTables = const {},
    Set<String> mergeTables = const {},
    Map<String, String> configOverrides = const {},
  }) => _snapshotLock.synchronized(() async {
    final db = await database;
    final source = await _openSnapshot(file);
    try {
      final projection = await _snapshotProjection(source, db);
      if (projection == null) {
        throw const FormatException('备份损坏或数据库版本不兼容');
      }
      await db.transaction((txn) async {
        // Legacy files belong to this device. Keep their original TOC and
        // union the source-change fences so restoring cannot re-enable them.
        const cacheIdentity = 'legacy_chapter_cache_identity';
        const cacheFence = 'chapter_cache_source_changes';
        final tables = projection.keys.toSet().difference({
          ...preserveTables,
          cacheIdentity,
          // Receipts attest to local SharedPreferences journals only.
          'rss_variable_migration_receipts',
        });
        final keys = tables.contains('config')
            ? localConfigKeys
            : const <String>{};
        final localSettings = keys.isEmpty
            ? const <Map<String, Object?>>[]
            : await txn.query(
                'config',
                where: 'key IN (${List.filled(keys.length, '?').join(',')})',
                whereArgs: keys.toList(),
              );
        await txn.execute('PRAGMA defer_foreign_keys = ON');
        for (final table in tables.toList().reversed) {
          if (table != cacheFence && !mergeTables.contains(table)) {
            await txn.execute('DELETE FROM main.${_identifier(table)}');
          }
        }
        for (final table in tables) {
          final fields = projection[table]!;
          if (fields.isEmpty) continue;
          final cursor = await source.rawQueryCursor(
            'SELECT ${fields.join(', ')} FROM main.${_identifier(table)}',
            null,
          );
          try {
            var batch = txn.batch();
            var count = 0;
            while (await cursor.moveNext()) {
              batch.insert(
                _identifier(table),
                cursor.current,
                conflictAlgorithm: table == cacheFence || mergeTables.contains(table)
                    ? ConflictAlgorithm.ignore
                    : null,
              );
              if (++count == 100) {
                await batch.commit(noResult: true);
                batch = txn.batch();
                count = 0;
              }
            }
            if (count != 0) await batch.commit(noResult: true);
          } finally {
            await cursor.close();
          }
        }
        for (final key in keys) {
          await txn.delete('config', where: 'key = ?', whereArgs: [key]);
        }
        for (final row in localSettings) {
          await txn.insert('config', row);
        }
        for (final entry in configOverrides.entries) {
          await txn.insert('config', {
            'key': entry.key,
            'value': entry.value,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
    } finally {
      await source.close();
    }
  });

  static String _identifier(String value) => '"${value.replaceAll('"', '""')}"';

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), AppConstants.databaseName);

    final db = await openDatabase(
      path,
      version: _currentVersion,
      onConfigure: (db) async {
        // 提高并发读写稳定性，减少测试/高并发场景下的 database is locked
        try {
          await db.execute('PRAGMA busy_timeout = 5000');
        } catch (_) {
          // 部分测试并发场景可能在数据库切换阶段触发锁竞争，忽略并继续
        }
        try {
          await db.execute('PRAGMA journal_mode = WAL');
        } catch (_) {
          // WAL 在极端锁竞争下可能设置失败，降级为默认模式继续运行
        }
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );

    await _ensureRuntimeSchema(db);

    return db;
  }

  Future<void> _ensureRuntimeSchema(Database db) async {
    await _ensureBooksSchema(db);
    if (await _hasTable(db, 'book_sources')) {
      await _addColumnIfMissing(
        db,
        'book_sources',
        'web_view_delay_time',
        'web_view_delay_time INTEGER',
      );
      await _addColumnIfMissing(
        db,
        'book_sources',
        'anti_crawler_config',
        'anti_crawler_config TEXT',
      );
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chapter_cache_source_changes (
        book_url TEXT PRIMARY KEY
      )
    ''');
    await _ensureLegacyChapterCacheIdentity(db);
    await _ensureBookmarksBookUrlColumn(db);
    await _ensureReplaceRuleSchema(db);
    await _ensureHttpTtsSchema(db);
    await _ensureDictSchema(db);
    await _ensureRssReadRecordKeys(db);
    await _ensureRssAggregateIndexes(db);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS rss_variable_migration_receipts (
        token TEXT PRIMARY KEY
      )
    ''');
  }

  Future<void> _ensureLegacyChapterCacheIdentity(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS legacy_chapter_cache_identity (
        book_url TEXT NOT NULL,
        index_num INTEGER NOT NULL,
        url TEXT NOT NULL,
        base_url TEXT NOT NULL,
        title TEXT NOT NULL,
        is_volume INTEGER NOT NULL,
        variable TEXT,
        PRIMARY KEY (book_url, index_num)
      )
    ''');
    final chapterColumns = await db.rawQuery('PRAGMA table_info(book_chapters)');
    final names = {for (final column in chapterColumns) column['name']};
    if (!names.containsAll({
      'book_url', 'index_num', 'url', 'base_url', 'title', 'is_volume', 'variable',
    })) {
      return;
    }
    // A legacy file has only an index. Capture the whole old TOC once, before
    // any chapter can move or be overwritten (including INSERT OR REPLACE).
    // Connection-local triggers keep executable schema out of snapshots.
    for (final (name, operation, condition, url) in const [
      ('delete', 'DELETE', '1', 'OLD.book_url'),
      (
        'update',
        'UPDATE OF book_url, index_num, url, base_url, title, is_volume, variable',
        'OLD.book_url IS NOT NEW.book_url OR OLD.index_num IS NOT NEW.index_num '
            'OR OLD.url IS NOT NEW.url OR OLD.base_url IS NOT NEW.base_url '
            'OR OLD.title IS NOT NEW.title OR OLD.is_volume IS NOT NEW.is_volume '
            'OR OLD.variable IS NOT NEW.variable',
        'OLD.book_url',
      ),
      (
        'insert',
        'INSERT',
        'EXISTS (SELECT 1 FROM book_chapters WHERE book_url = NEW.book_url '
            'AND index_num = NEW.index_num AND (url IS NOT NEW.url '
            'OR base_url IS NOT NEW.base_url OR title IS NOT NEW.title '
            'OR is_volume IS NOT NEW.is_volume OR variable IS NOT NEW.variable))',
        'NEW.book_url',
      ),
    ]) {
      await db.execute('''
        CREATE TEMP TRIGGER IF NOT EXISTS legacy_chapter_cache_capture_$name
        BEFORE $operation ON main.book_chapters
        WHEN ($condition)
          AND NOT EXISTS (SELECT 1 FROM legacy_chapter_cache_identity
                          WHERE book_url = $url)
          AND NOT EXISTS (SELECT 1 FROM books
                          WHERE book_url = $url AND origin = 'local')
          AND NOT EXISTS (SELECT 1 FROM chapter_cache_source_changes
                          WHERE book_url = $url)
        BEGIN
          INSERT INTO legacy_chapter_cache_identity
            (book_url, index_num, url, base_url, title, is_volume, variable)
          SELECT book_url, index_num, url, base_url, title, is_volume, variable
          FROM book_chapters
          WHERE book_url = $url;
        END
      ''');
    }
  }

  Future<void> _ensureBooksSchema(Database db) async {
    if (!await _hasTable(db, 'books')) {
      return;
    }
    await _addColumnIfMissing(db, 'books', 'toc_rule', 'toc_rule TEXT');
  }

  Future<bool> _hasTable(Database db, String table) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    return tables.isNotEmpty;
  }

  Future<void> _ensureBookmarksBookUrlColumn(Database db) async {
    if (!await _hasTable(db, 'bookmarks')) {
      return;
    }
    final columns = await db.rawQuery("PRAGMA table_info(bookmarks)");
    final hasBookUrlColumn = columns.any(
      (column) => column['name'] == 'book_url',
    );

    if (!hasBookUrlColumn) {
      await db.execute('ALTER TABLE bookmarks ADD COLUMN book_url TEXT');
    }

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_bookmarks_book_url ON bookmarks (book_url)',
    );
  }

  Future<bool> _hasColumn(Database db, String table, String column) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    return columns.any((item) => item['name'] == column);
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String columnDefinition,
  ) async {
    if (!await _hasColumn(db, table, column)) {
      await db.execute('ALTER TABLE $table ADD COLUMN $columnDefinition');
    }
  }

  Future<void> _ensureReplaceRuleSchema(Database db) async {
    if (!await _hasTable(db, 'replace_rules')) {
      return;
    }
    await _addColumnIfMissing(
      db,
      'replace_rules',
      'scope_title',
      'scope_title INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      db,
      'replace_rules',
      'scope_content',
      'scope_content INTEGER NOT NULL DEFAULT 1',
    );
    await _addColumnIfMissing(
      db,
      'replace_rules',
      'exclude_scope',
      'exclude_scope TEXT',
    );
    await _addColumnIfMissing(
      db,
      'replace_rules',
      'timeout',
      'timeout INTEGER NOT NULL DEFAULT 3000',
    );
  }

  Future<void> _ensureHttpTtsSchema(Database db) async {
    if (!await _hasTable(db, 'http_tts')) {
      return;
    }
    await _addColumnIfMissing(db, 'http_tts', 'login_url', 'login_url TEXT');
    await _addColumnIfMissing(db, 'http_tts', 'login_ui', 'login_ui TEXT');
    await _addColumnIfMissing(db, 'http_tts', 'header', 'header TEXT');
    await _addColumnIfMissing(db, 'http_tts', 'js_lib', 'js_lib TEXT');
    await _addColumnIfMissing(
      db,
      'http_tts',
      'enabled_cookie_jar',
      'enabled_cookie_jar INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      db,
      'http_tts',
      'login_check_js',
      'login_check_js TEXT',
    );
  }

  Future<void> _ensureDictSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS dict_rules (
        name TEXT PRIMARY KEY,
        url_rule TEXT NOT NULL DEFAULT '',
        show_rule TEXT NOT NULL DEFAULT '',
        enabled INTEGER NOT NULL DEFAULT 1,
        sort_number INTEGER NOT NULL DEFAULT 0,
        last_update_time INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await _addColumnIfMissing(
      db,
      'dict_rules',
      'url_rule',
      'url_rule TEXT NOT NULL DEFAULT ""',
    );
    await _addColumnIfMissing(
      db,
      'dict_rules',
      'show_rule',
      'show_rule TEXT NOT NULL DEFAULT ""',
    );
    await _addColumnIfMissing(
      db,
      'dict_rules',
      'sort_number',
      'sort_number INTEGER NOT NULL DEFAULT 0',
    );
    if (await _hasColumn(db, 'dict_rules', 'url')) {
      await db.execute('''
        UPDATE dict_rules
        SET url_rule = url
        WHERE (url_rule IS NULL OR url_rule = '') AND url IS NOT NULL
      ''');
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS dict_query_history (
        word TEXT PRIMARY KEY,
        query_time INTEGER NOT NULL,
        query_count INTEGER NOT NULL DEFAULT 1,
        dict_name TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  /// Migrate legacy raw-link read records to composite keys.
  /// One match → migrate; zero or multiple matches → delete the raw record.
  Future<void> _ensureRssReadRecordKeys(Database db) async {
    if (!await _hasTable(db, 'rss_read_records') ||
        !await _hasTable(db, 'rss_articles')) {
      return;
    }

    await db.transaction((txn) async {
      final legacyRows = await txn.rawQuery(
        'SELECT record, read_time FROM rss_read_records WHERE instr(record, char(31)) = 0',
      );

      for (final legacy in legacyRows) {
        final link = legacy['record'] as String?;
        final readTime = legacy['read_time'] as int?;
        if (link == null || link.isEmpty || readTime == null) continue;

        final articleRows = await txn.query(
          'rss_articles',
          columns: ['origin', 'link'],
          where: 'link = ?',
          whereArgs: [link],
        );

        if (articleRows.length == 1) {
          final article = articleRows.single;
          final origin = article['origin'] as String?;
          final articleLink = article['link'] as String?;
          if (origin != null &&
              origin.isNotEmpty &&
              articleLink != null &&
              articleLink.isNotEmpty) {
            await txn.insert('rss_read_records', {
              'record': RssReadRecordKey.forArticle(origin, articleLink),
              'read_time': readTime,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }

        await txn.delete(
          'rss_read_records',
          where: 'record = ?',
          whereArgs: [link],
        );
      }
    });
  }

  /// Ensure aggregate query indexes exist.
  Future<void> _ensureRssAggregateIndexes(Database db) async {
    if (await _hasTable(db, 'rss_sources')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_rss_sources_enabled ON rss_sources (enabled)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_rss_sources_custom_order ON rss_sources (custom_order ASC, source_name ASC)',
      );
    }
    if (await _hasTable(db, 'rss_articles')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_rss_articles_origin ON rss_articles (origin)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_rss_articles_origin_order ON rss_articles (origin, order_num DESC)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_rss_articles_order ON rss_articles (order_num DESC)',
      );
    }
    if (await _hasTable(db, 'rss_stars')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_rss_stars_star_time ON rss_stars (star_time DESC)',
      );
    }
  }

  /// 数据库升级时删除旧数据库重建（开发阶段）
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // 开发阶段：版本变更时删除所有表重建（不做迁移）
    // 如需兼容线上升级，可在此补充迁移逻辑
    await db.transaction((txn) async {
      // 删除所有索引
      final indexes = await txn.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND name NOT LIKE 'sqlite_%'",
      );
      for (final index in indexes) {
        final indexName = index['name'] as String;
        await txn.execute('DROP INDEX IF EXISTS $indexName');
      }
      // 删除所有表
      final tables = await txn.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );
      for (final table in tables) {
        final tableName = table['name'] as String;
        await txn.execute('DROP TABLE IF EXISTS $tableName');
      }
    });
    await _onCreate(db, newVersion);
  }

  Future<void> _onCreate(Database db, int version) async {
    // 创建书籍表
    await db.execute('''
      CREATE TABLE books (
        book_url TEXT PRIMARY KEY,
        toc_url TEXT NOT NULL DEFAULT '',
        origin TEXT NOT NULL DEFAULT 'local',
        origin_name TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL DEFAULT '',
        author TEXT NOT NULL DEFAULT '',
        kind TEXT,
        custom_tag TEXT,
        cover_url TEXT,
        custom_cover_url TEXT,
        intro TEXT,
        custom_intro TEXT,
        charset TEXT,
        type INTEGER NOT NULL DEFAULT 0,
        group_id INTEGER NOT NULL DEFAULT 0,
        latest_chapter_title TEXT,
        latest_chapter_time INTEGER NOT NULL DEFAULT 0,
        last_check_time INTEGER NOT NULL DEFAULT 0,
        last_check_count INTEGER NOT NULL DEFAULT 0,
        total_chapter_num INTEGER NOT NULL DEFAULT 0,
        dur_chapter_title TEXT,
        dur_chapter_index INTEGER NOT NULL DEFAULT 0,
        dur_chapter_pos INTEGER NOT NULL DEFAULT 0,
        dur_chapter_time INTEGER NOT NULL DEFAULT 0,
        can_update INTEGER NOT NULL DEFAULT 1,
        order_num INTEGER NOT NULL DEFAULT 0,
        use_replacement INTEGER NOT NULL DEFAULT 1,
        last_sync_time INTEGER NOT NULL DEFAULT 0,
        variable TEXT,
        toc_rule TEXT
      )
    ''');

    // 创建章节表
    await db.execute('''
      CREATE TABLE book_chapters (
        book_url TEXT NOT NULL,
        url TEXT NOT NULL,
        title TEXT NOT NULL,
        index_num INTEGER NOT NULL,
        chapter_size INTEGER NOT NULL DEFAULT 0,
        is_cached INTEGER NOT NULL DEFAULT 0,
        is_volume INTEGER NOT NULL DEFAULT 0,
        base_url TEXT NOT NULL DEFAULT '',
        is_vip INTEGER NOT NULL DEFAULT 0,
        is_pay INTEGER NOT NULL DEFAULT 0,
        resource_url TEXT,
        tag TEXT,
        time INTEGER,
        word_count TEXT,
        start INTEGER,
        end INTEGER,
        start_fragment_id TEXT,
        end_fragment_id TEXT,
        variable TEXT,
        PRIMARY KEY (book_url, index_num),
        FOREIGN KEY (book_url) REFERENCES books (book_url) ON DELETE CASCADE
      )
    ''');

    // 创建书源表
    await db.execute('''
      CREATE TABLE book_sources (
        book_source_url TEXT PRIMARY KEY,
        book_source_name TEXT NOT NULL,
        book_source_group TEXT,
        book_source_type INTEGER NOT NULL DEFAULT 0,
        book_url_pattern TEXT,
        custom_order INTEGER NOT NULL DEFAULT 0,
        enabled INTEGER NOT NULL DEFAULT 1,
        enabled_explore INTEGER NOT NULL DEFAULT 1,
        js_lib TEXT,
        enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
        concurrent_rate TEXT,
        web_view_delay_time INTEGER,
        anti_crawler_config TEXT,
        weight INTEGER NOT NULL DEFAULT 0,
        respond_time INTEGER NOT NULL DEFAULT 5000,
        book_source_comment TEXT,
        last_update_time INTEGER NOT NULL DEFAULT 0,
        variable_comment TEXT,
        variable TEXT,
        header TEXT,
        login_url TEXT,
        login_ui TEXT,
        login_check_js TEXT,
        cover_decode_js TEXT,
        search_url TEXT,
        explore_url TEXT,
        explore_screen TEXT,
        rule_search TEXT,
        rule_explore TEXT,
        rule_book_info TEXT,
        rule_toc TEXT,
        rule_content TEXT
      )
    ''');

    // 创建配置表
    await db.execute('''
      CREATE TABLE config (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    // 创建阅读进度表
    await db.execute('''
      CREATE TABLE reading_progress (
        book_url TEXT PRIMARY KEY,
        chapter_index INTEGER NOT NULL DEFAULT 0,
        page_index INTEGER NOT NULL DEFAULT 0,
        character_index INTEGER NOT NULL DEFAULT 0,
        progress REAL NOT NULL DEFAULT 0.0,
        last_read_time INTEGER NOT NULL DEFAULT 0,
        total_read_time INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建书籍分组表
    await db.execute('''
      CREATE TABLE book_groups (
        group_id INTEGER PRIMARY KEY,
        group_name TEXT NOT NULL DEFAULT '',
        cover TEXT,
        order_num INTEGER NOT NULL DEFAULT 0,
        enable_refresh INTEGER NOT NULL DEFAULT 1,
        show INTEGER NOT NULL DEFAULT 1,
        book_sort INTEGER NOT NULL DEFAULT -1
      )
    ''');

    // 创建书签表
    await db.execute('''
      CREATE TABLE bookmarks (
        time INTEGER PRIMARY KEY,
        book_url TEXT,
        book_name TEXT NOT NULL DEFAULT '',
        book_author TEXT NOT NULL DEFAULT '',
        chapter_index INTEGER NOT NULL DEFAULT 0,
        chapter_pos INTEGER NOT NULL DEFAULT 0,
        chapter_name TEXT NOT NULL DEFAULT '',
        book_text TEXT NOT NULL DEFAULT '',
        content TEXT NOT NULL DEFAULT ''
      )
    ''');

    // 创建替换规则表
    // Note: "group" is a reserved keyword in SQLite, so we use double quotes
    await db.execute('''
      CREATE TABLE replace_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL DEFAULT '',
        "group" TEXT,
        pattern TEXT NOT NULL DEFAULT '',
        replacement TEXT NOT NULL DEFAULT '',
        scope_title INTEGER NOT NULL DEFAULT 0,
        scope_content INTEGER NOT NULL DEFAULT 1,
        exclude_scope TEXT,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        is_regex INTEGER NOT NULL DEFAULT 1,
        scope TEXT,
        timeout INTEGER NOT NULL DEFAULT 3000,
        sort_order INTEGER NOT NULL DEFAULT 0,
        time INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建RSS源表
    await db.execute('''
      CREATE TABLE rss_sources (
        source_url TEXT PRIMARY KEY,
        source_name TEXT NOT NULL DEFAULT '',
        source_icon TEXT NOT NULL DEFAULT '',
        source_group TEXT,
        source_comment TEXT,
        enabled INTEGER NOT NULL DEFAULT 1,
        variable_comment TEXT,
        js_lib TEXT,
        enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
        concurrent_rate TEXT,
        header TEXT,
        login_url TEXT,
        login_ui TEXT,
        login_check_js TEXT,
        cover_decode_js TEXT,
        sort_url TEXT,
        single_url INTEGER NOT NULL DEFAULT 0,
        article_style INTEGER NOT NULL DEFAULT 0,
        rule_articles TEXT,
        rule_next_page TEXT,
        rule_title TEXT,
        rule_pub_date TEXT,
        rule_description TEXT,
        rule_image TEXT,
        rule_link TEXT,
        rule_content TEXT,
        content_whitelist TEXT,
        content_blacklist TEXT,
        should_override_url_loading TEXT,
        style TEXT,
        enable_js INTEGER NOT NULL DEFAULT 1,
        load_with_base_url INTEGER NOT NULL DEFAULT 1,
        inject_js TEXT,
        content_render_mode INTEGER NOT NULL DEFAULT 0,
        last_update_time INTEGER NOT NULL DEFAULT 0,
        custom_order INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建RSS文章表
    await db.execute('''
      CREATE TABLE rss_articles (
        origin TEXT NOT NULL,
        link TEXT NOT NULL,
        sort TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL DEFAULT '',
        order_num INTEGER NOT NULL DEFAULT 0,
        pub_date TEXT,
        description TEXT,
        content TEXT,
        image TEXT,
        group_name TEXT NOT NULL DEFAULT '默认分组',
        read INTEGER NOT NULL DEFAULT 0,
        variable TEXT,
        PRIMARY KEY (origin, link)
      )
    ''');

    // 创建RSS收藏表
    await db.execute('''
      CREATE TABLE rss_stars (
        origin TEXT NOT NULL,
        link TEXT NOT NULL,
        sort TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL DEFAULT '',
        star_time INTEGER NOT NULL,
        pub_date TEXT,
        description TEXT,
        content TEXT,
        image TEXT,
        group_name TEXT NOT NULL DEFAULT '默认分组',
        variable TEXT,
        PRIMARY KEY (origin, link)
      )
    ''');

    // 创建RSS阅读记录表
    await db.execute('''
      CREATE TABLE rss_read_records (
        record TEXT PRIMARY KEY,
        read_time INTEGER NOT NULL
      )
    ''');

    // 创建搜索书籍表
    await db.execute('''
      CREATE TABLE search_books (
        book_url TEXT NOT NULL,
        origin TEXT NOT NULL,
        name TEXT NOT NULL DEFAULT '',
        author TEXT NOT NULL DEFAULT '',
        kind TEXT,
        origin_name TEXT NOT NULL DEFAULT '',
        cover_url TEXT,
        intro TEXT,
        word_count TEXT,
        latest_chapter_title TEXT,
        toc_url TEXT,
        time INTEGER NOT NULL,
        type INTEGER NOT NULL DEFAULT 0,
        origin_order INTEGER NOT NULL DEFAULT 0,
        variable TEXT,
        PRIMARY KEY (book_url, origin)
      )
    ''');

    // 创建搜索关键词表
    await db.execute('''
      CREATE TABLE search_keywords (
        word TEXT PRIMARY KEY,
        usage INTEGER NOT NULL DEFAULT 1,
        last_use_time INTEGER NOT NULL
      )
    ''');

    // 创建缓存表
    await db.execute('''
      CREATE TABLE caches (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        deadline INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建TXT目录规则表
    await db.execute('''
      CREATE TABLE txt_toc_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL DEFAULT '',
        rule TEXT NOT NULL DEFAULT '',
        serialNumber INTEGER NOT NULL DEFAULT 0,
        enable INTEGER NOT NULL DEFAULT 1
      )
    ''');

    // 创建阅读记录表
    await db.execute('''
      CREATE TABLE read_records (
        device_id TEXT NOT NULL,
        book_name TEXT NOT NULL,
        book_author TEXT NOT NULL DEFAULT '',
        read_time INTEGER NOT NULL,
        PRIMARY KEY (device_id, book_name, book_author)
      )
    ''');

    // 创建HTTP TTS表
    await db.execute('''
      CREATE TABLE http_tts (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL DEFAULT '',
        url TEXT NOT NULL DEFAULT '',
        content_type TEXT,
        concurrent_rate TEXT,
        login_url TEXT,
        login_ui TEXT,
        header TEXT,
        js_lib TEXT,
        enabled_cookie_jar INTEGER NOT NULL DEFAULT 0,
        login_check_js TEXT,
        enabled INTEGER NOT NULL DEFAULT 1,
        enable_dic TEXT,
        last_update_time INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建字典规则表
    await db.execute('''
      CREATE TABLE dict_rules (
        name TEXT PRIMARY KEY,
        url_rule TEXT NOT NULL DEFAULT '',
        show_rule TEXT NOT NULL DEFAULT '',
        enabled INTEGER NOT NULL DEFAULT 1,
        sort_number INTEGER NOT NULL DEFAULT 0,
        last_update_time INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建词典查询历史表
    await db.execute('''
      CREATE TABLE dict_query_history (
        word TEXT PRIMARY KEY,
        query_time INTEGER NOT NULL,
        query_count INTEGER NOT NULL DEFAULT 1,
        dict_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    // 创建键盘辅助表
    await db.execute('''
      CREATE TABLE keyboard_assists (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type INTEGER NOT NULL DEFAULT 0,
        key TEXT NOT NULL DEFAULT '',
        value TEXT NOT NULL DEFAULT '',
        serial_no INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建服务器配置表
    await db.execute('''
      CREATE TABLE servers (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL DEFAULT '',
        host TEXT NOT NULL DEFAULT '',
        port INTEGER NOT NULL DEFAULT 0,
        account TEXT,
        password TEXT,
        is_local INTEGER NOT NULL DEFAULT 1,
        last_update_time INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建规则订阅表
    await db.execute('''
      CREATE TABLE rule_subscriptions (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL DEFAULT '',
        url TEXT NOT NULL DEFAULT '',
        type INTEGER NOT NULL DEFAULT 0,
        custom_order INTEGER NOT NULL DEFAULT 0,
        auto_update INTEGER NOT NULL DEFAULT 0,
        last_update INTEGER NOT NULL,
        update_interval INTEGER NOT NULL DEFAULT 24,
        version TEXT,
        rule_count INTEGER NOT NULL DEFAULT 0,
        status INTEGER NOT NULL DEFAULT 0,
        last_error TEXT
      )
    ''');

    // 创建索引
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_rule_subscriptions_type ON rule_subscriptions (type)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_rule_subscriptions_auto_update ON rule_subscriptions (auto_update)',
    );

    // 创建文本标注表
    await db.execute('''
      CREATE TABLE text_annotations (
        id INTEGER PRIMARY KEY,
        book_url TEXT NOT NULL,
        book_name TEXT NOT NULL DEFAULT '',
        book_author TEXT NOT NULL DEFAULT '',
        chapter_index INTEGER NOT NULL,
        chapter_name TEXT NOT NULL DEFAULT '',
        start_offset INTEGER NOT NULL,
        end_offset INTEGER NOT NULL,
        selected_text TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        annotation_type INTEGER NOT NULL DEFAULT 0,
        color TEXT NOT NULL DEFAULT '#FF5722',
        create_time INTEGER NOT NULL,
        update_time INTEGER NOT NULL
      )
    ''');

    // 创建阅读统计表
    await db.execute('''
      CREATE TABLE reading_stats (
        book_url TEXT PRIMARY KEY,
        total_read_time INTEGER NOT NULL DEFAULT 0,
        today_read_time INTEGER NOT NULL DEFAULT 0,
        last_read_date INTEGER,
        read_speed INTEGER NOT NULL DEFAULT 0,
        read_chapters INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 创建索引
    await db.execute(
      'CREATE INDEX idx_books_name_author ON books (name, author)',
    );
    await db.execute(
      'CREATE INDEX idx_chapters_book_url ON book_chapters (book_url)',
    );
    // book_sources 复合索引：优化 200+ 规模查询性能
    await db.execute(
      'CREATE INDEX idx_sources_enabled ON book_sources (enabled)',
    );
    await db.execute(
      'CREATE INDEX idx_sources_enabled_weight ON book_sources (enabled, weight DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_sources_enabled_explore_url ON book_sources (enabled, explore_url)',
    );
    await db.execute(
      'CREATE INDEX idx_progress_book_url ON reading_progress (book_url)',
    );
    await db.execute(
      'CREATE INDEX idx_bookmarks_book ON bookmarks (book_name, book_author)',
    );
    await db.execute(
      'CREATE INDEX idx_bookmarks_book_url ON bookmarks (book_url)',
    );
    await db.execute(
      'CREATE INDEX idx_replace_rules_enabled ON replace_rules (is_enabled)',
    );
    await db.execute(
      'CREATE INDEX idx_rss_sources_enabled ON rss_sources (enabled)',
    );
    await db.execute(
      'CREATE INDEX idx_rss_articles_origin ON rss_articles (origin)',
    );
    await db.execute(
      'CREATE INDEX idx_rss_sources_custom_order ON rss_sources (custom_order ASC, source_name ASC)',
    );
    await db.execute(
      'CREATE INDEX idx_rss_articles_origin_order ON rss_articles (origin, order_num DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_rss_articles_order ON rss_articles (order_num DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_rss_stars_star_time ON rss_stars (star_time DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_search_books_time ON search_books (time)',
    );
    await db.execute(
      'CREATE INDEX idx_search_keywords_time ON search_keywords (last_use_time)',
    );
    await db.execute(
      'CREATE INDEX idx_read_records_time ON read_records (read_time)',
    );
    await db.execute(
      'CREATE INDEX idx_annotations_book_url ON text_annotations (book_url)',
    );
    await db.execute(
      'CREATE INDEX idx_annotations_book_name_author ON text_annotations (book_name, book_author)',
    );
    await db.execute(
      'CREATE INDEX idx_annotations_chapter ON text_annotations (book_url, chapter_index)',
    );
    await db.execute(
      'CREATE INDEX idx_annotations_create_time ON text_annotations (create_time)',
    );
    await db.execute(
      'CREATE INDEX idx_annotations_type ON text_annotations (annotation_type)',
    );
    await db.execute(
      'CREATE INDEX idx_reading_stats_book_url ON reading_stats (book_url)',
    );

    // Cookie 表创建
    // 使用 url 作为主键，与 Cookie 模型和 CookieRepository 保持一致
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cookies (
        url TEXT PRIMARY KEY,
        cookie TEXT NOT NULL DEFAULT '',
        updated_at INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_cookies_updated_at
      ON cookies (updated_at DESC)
    ''');
  }

  // 书籍相关操作
  Future<List<Book>> getAllBooks() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('books');

    return List.generate(maps.length, (i) {
      return Book.fromJson(_convertFromDb(maps[i]));
    });
  }

  Future<Book?> getBook(String bookUrl) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'books',
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );

    if (maps.isNotEmpty) {
      return Book.fromJson(_convertFromDb(maps.first));
    }
    return null;
  }

  Future<void> insertBook(Book book) async {
    final db = await database;
    await db.insert(
      'books',
      _convertToDb(book.toJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateBook(Book book) async {
    final db = await database;
    await db.update(
      'books',
      _convertToDb(book.toJson()),
      where: 'book_url = ?',
      whereArgs: [book.bookUrl],
    );
  }

  Future<void> deleteBook(String bookUrl) async {
    final db = await database;
    await db.delete('books', where: 'book_url = ?', whereArgs: [bookUrl]);
  }

  // 章节相关操作
  Future<List<BookChapter>> getBookChapters(String bookUrl) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'book_chapters',
      where: 'book_url = ?',
      whereArgs: [bookUrl],
      orderBy: 'index_num ASC',
    );

    return List.generate(maps.length, (i) {
      return BookChapter.fromJson(_convertChapterFromDb(maps[i]));
    });
  }

  Future<void> insertChapter(BookChapter chapter) async {
    final db = await database;
    await db.insert(
      'book_chapters',
      _convertChapterToDb(chapter.toJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> insertChapters(List<BookChapter> chapters) async {
    final db = await database;
    final batch = db.batch();

    for (final chapter in chapters) {
      batch.insert(
        'book_chapters',
        _convertChapterToDb(chapter.toJson()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit();
  }

  // 书源相关操作
  Future<List<BookSource>> getAllBookSources() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('book_sources');

    return List.generate(maps.length, (i) {
      return BookSource.fromStorage(_convertSourceFromDb(maps[i]));
    });
  }

  Future<void> insertBookSource(BookSource source) async {
    final db = await database;
    await db.insert(
      'book_sources',
      _convertSourceToDb(source.toRuleJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await SourceEvidence.instance.sourcesChanged([source]);
    BookSourceChangeNotifier.instance.notifyChanged(reason: 'insertBookSource');
  }

  Future<void> updateBookSource(BookSource source) async {
    final db = await database;
    final count = await db.update(
      'book_sources',
      _convertSourceToDb(source.toRuleJson()),
      where: 'book_source_url = ?',
      whereArgs: [source.bookSourceUrl],
    );
    if (count != 0) await SourceEvidence.instance.sourcesChanged([source]);
    BookSourceChangeNotifier.instance.notifyChanged(reason: 'updateBookSource');
  }

  Future<void> deleteBookSource(String sourceUrl) async {
    final db = await database;
    await db.delete(
      'book_sources',
      where: 'book_source_url = ?',
      whereArgs: [sourceUrl],
    );
    await SourceEvidence.instance.removeSources([sourceUrl]);
    BookSourceChangeNotifier.instance.notifyChanged(reason: 'deleteBookSource');
  }

  // 配置相关操作
  Future<Map<String, dynamic>?> getReadConfig() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'config',
      where: 'key = ?',
      whereArgs: ['read_config'],
    );

    if (maps.isNotEmpty) {
      return Map<String, dynamic>.from(maps.first);
    }
    return null;
  }

  Future<void> saveReadConfig(Map<String, dynamic> config) async {
    final db = await database;
    await db.insert('config', {
      'key': 'read_config',
      'value': jsonEncode(config),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // 阅读进度相关操作
  Future<ReadingProgress?> getReadingProgress(String bookUrl) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'reading_progress',
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );

    if (maps.isNotEmpty) {
      return ReadingProgress.fromJson(maps.first);
    }
    return null;
  }

  Future<void> saveReadingProgress(ReadingProgress progress) async {
    final db = await database;
    await db.insert(
      'reading_progress',
      progress.toJson(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteReadingProgress(String bookUrl) async {
    final db = await database;
    await db.delete(
      'reading_progress',
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  // 书籍分组相关操作
  Future<List<Map<String, dynamic>>> getAllBookGroups() async {
    final db = await database;
    return await db.query('book_groups', orderBy: 'order_num ASC');
  }

  Future<void> insertBookGroup(Map<String, dynamic> group) async {
    final db = await database;
    await db.insert(
      'book_groups',
      group,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateBookGroup(Map<String, dynamic> group) async {
    final db = await database;
    await db.update(
      'book_groups',
      group,
      where: 'group_id = ?',
      whereArgs: [group['group_id']],
    );
  }

  Future<void> deleteBookGroup(int groupId) async {
    final db = await database;
    await db.delete('book_groups', where: 'group_id = ?', whereArgs: [groupId]);
  }

  // 书签相关操作
  Future<List<Map<String, dynamic>>> getBookmarks({
    String? bookName,
    String? bookAuthor,
  }) async {
    final db = await database;
    if (bookName != null && bookAuthor != null) {
      return await db.query(
        'bookmarks',
        where: 'book_name = ? AND book_author = ?',
        whereArgs: [bookName, bookAuthor],
        orderBy: 'time DESC',
      );
    }
    return await db.query('bookmarks', orderBy: 'time DESC');
  }

  Future<void> insertBookmark(Map<String, dynamic> bookmark) async {
    final db = await database;
    await db.insert(
      'bookmarks',
      bookmark,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteBookmark(int time) async {
    final db = await database;
    await db.delete('bookmarks', where: 'time = ?', whereArgs: [time]);
  }

  // 替换规则相关操作
  Future<List<Map<String, dynamic>>> getAllReplaceRules() async {
    final db = await database;
    final maps = await db.query('replace_rules', orderBy: 'sort_order ASC');
    return maps.map(_convertReplaceRuleFromDb).toList();
  }

  Future<List<Map<String, dynamic>>> getEnabledReplaceRules() async {
    final db = await database;
    final maps = await db.query(
      'replace_rules',
      where: 'is_enabled = ?',
      whereArgs: [1],
      orderBy: 'sort_order ASC',
    );
    return maps.map(_convertReplaceRuleFromDb).toList();
  }

  Future<void> insertReplaceRule(Map<String, dynamic> rule) async {
    final db = await database;
    await db.insert(
      'replace_rules',
      _convertReplaceRuleToDb(rule),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateReplaceRule(Map<String, dynamic> rule) async {
    final db = await database;
    await db.update(
      'replace_rules',
      _convertReplaceRuleToDb(rule),
      where: 'id = ?',
      whereArgs: [rule['id']],
    );
  }

  Future<void> deleteReplaceRule(int id) async {
    final db = await database;
    await db.delete('replace_rules', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> insertOrUpdateReplaceRule(ReplaceRule rule) async {
    final db = await database;
    await db.insert(
      'replace_rules',
      _convertReplaceRuleToDb(rule.toJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // 阅读记录相关操作
  Future<List<Map<String, dynamic>>> getReadRecords(String deviceId) async {
    final db = await database;
    return await db.query(
      'read_records',
      where: 'device_id = ?',
      whereArgs: [deviceId],
      orderBy: 'read_time DESC',
    );
  }

  Future<void> insertOrUpdateReadRecord(
    String deviceId,
    String bookName,
    int readTime,
  ) async {
    final db = await database;
    await db.insert('read_records', {
      'device_id': deviceId,
      'book_name': bookName,
      'read_time': readTime,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // RSS源相关操作
  Future<List<Map<String, dynamic>>> getAllRssSources() async {
    final db = await database;
    return await db.query('rss_sources');
  }

  Future<List<Map<String, dynamic>>> getEnabledRssSources() async {
    final db = await database;
    return await db.query('rss_sources', where: 'enabled = ?', whereArgs: [1]);
  }

  Future<void> insertRssSource(
    Map<String, dynamic> source, {
    bool replaceExisting = false,
  }) async {
    final db = await database;
    try {
      await db.insert(
        'rss_sources',
        source,
        conflictAlgorithm: replaceExisting ? ConflictAlgorithm.replace : ConflictAlgorithm.abort,
      );
    } on DatabaseException catch (error) {
      if (!error.isUniqueConstraintError()) rethrow;
      throw const RssSourceSaveException('该地址已有订阅源，请使用其他地址');
    }
  }

  /// 批量插入 RSS 源（使用事务提高性能）
  Future<void> insertRssSources(List<Map<String, dynamic>> sources) async {
    if (sources.isEmpty) return;

    final db = await database;
    final batch = db.batch();
    for (final source in sources) {
      batch.insert(
        'rss_sources',
        source,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> updateRssSource(
    String originalUrl,
    Map<String, dynamic> changes, {
    String? variableMigrationToken,
  }) async {
    final db = await database;
    final newUrl = changes['source_url'] as String? ?? originalUrl;
    if (newUrl == originalUrl) {
      final count = await db.update(
        'rss_sources', changes, where: 'source_url = ?', whereArgs: [originalUrl],
      );
      if (count != 1) {
        throw const RssSourceSaveException('原订阅源已不存在，请返回列表重新打开');
      }
      return;
    }
    await db.transaction((txn) async {
      final occupied = await txn.query('rss_sources', columns: ['source_url'],
          where: 'source_url = ?', whereArgs: [newUrl]);
      if (occupied.isNotEmpty) {
        throw const RssSourceSaveException('该地址已有订阅源，请使用其他地址');
      }
      final count = await txn.update(
        'rss_sources', changes,
        where: 'source_url = ?', whereArgs: [originalUrl],
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      if (count != 1) {
        throw const RssSourceSaveException('原订阅源已不存在，请返回列表重新打开');
      }

      // A deleted subscription can leave articles, stars and read keys behind.
      // Never merge a different feed's history into this one.
      final prefix = RssReadRecordKey.forArticle(newUrl, '');
      final existing = await txn.rawQuery('''
        SELECT 1 FROM rss_articles WHERE origin = ?
        UNION ALL SELECT 1 FROM rss_stars WHERE origin = ?
        UNION ALL SELECT 1 FROM rss_read_records WHERE instr(record, ?) = 1
        LIMIT 1
      ''', [newUrl, newUrl, prefix]);
      if (existing.isNotEmpty) {
        throw const RssSourceSaveException('该地址已有文章、收藏或阅读记录，请使用其他地址');
      }
      for (final table in ['rss_articles', 'rss_stars']) {
        await txn.update(table, {'origin': newUrl},
            where: 'origin = ?', whereArgs: [originalUrl]);
      }
      // Bind the exact prefix, not LIKE: URLs may contain % or _.
      final oldPrefix = RssReadRecordKey.forArticle(originalUrl, '');
      await txn.rawUpdate('''
        UPDATE rss_read_records SET record = ? || substr(record, length(?) + 1)
        WHERE instr(record, ?) = 1
      ''', [prefix, oldPrefix, oldPrefix]);
      if (variableMigrationToken != null) {
        await txn.insert('rss_variable_migration_receipts', {
          'token': variableMigrationToken,
        });
      }
    });
  }

  Future<bool> hasRssVariableMigrationReceipt(String token) async {
    final db = await database;
    return (await db.query('rss_variable_migration_receipts',
        where: 'token = ?', whereArgs: [token], limit: 1)).isNotEmpty;
  }

  Future<void> removeRssVariableMigrationReceipt(String token) async {
    final db = await database;
    await db.delete('rss_variable_migration_receipts',
        where: 'token = ?', whereArgs: [token]);
  }

  Future<void> deleteRssSource(String sourceUrl) async {
    final db = await database;
    await db.delete(
      'rss_sources',
      where: 'source_url = ?',
      whereArgs: [sourceUrl],
    );
  }

  // HTTP TTS相关操作
  // HTTP TTS methods
  Future<List<HttpTTS>> getAllHttpTTS() async {
    final db = await database;
    final maps = await db.query('http_tts', orderBy: 'name ASC');
    return maps
        .map((map) => HttpTTS.fromJson(_convertHttpTtsFromDb(map)))
        .toList();
  }

  Future<HttpTTS?> getHttpTTSById(int id) async {
    final db = await database;
    final maps = await db.query(
      'http_tts',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return HttpTTS.fromJson(_convertHttpTtsFromDb(maps.first));
  }

  Future<void> insertHttpTTS(HttpTTS httpTTS) async {
    final db = await database;
    await db.insert(
      'http_tts',
      _convertHttpTtsToDb(httpTTS.toJson()),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateHttpTTS(HttpTTS httpTTS) async {
    final db = await database;
    await db.update(
      'http_tts',
      _convertHttpTtsToDb(httpTTS.toJson()),
      where: 'id = ?',
      whereArgs: [httpTTS.id],
    );
  }

  Future<void> insertOrUpdateHttpTTS(HttpTTS httpTTS) async {
    final existing = await getHttpTTSById(httpTTS.id);
    if (existing != null) {
      await updateHttpTTS(httpTTS);
    } else {
      await insertHttpTTS(httpTTS);
    }
  }

  Future<void> deleteHttpTTS(int id) async {
    final db = await database;
    await db.delete('http_tts', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAllHttpTTS() async {
    final db = await database;
    await db.delete('http_tts');
  }

  // Legacy methods (deprecated but kept for compatibility)
  Future<List<Map<String, dynamic>>> getAllHttpTts() async {
    final httpTTSList = await getAllHttpTTS();
    return httpTTSList.map((tts) => tts.toJson()).toList();
  }

  Future<void> insertHttpTts(Map<String, dynamic> tts) async {
    final httpTTS = HttpTTS.fromJson(tts);
    await insertHttpTTS(httpTTS);
  }

  Future<void> updateHttpTts(Map<String, dynamic> tts) async {
    final httpTTS = HttpTTS.fromJson(tts);
    await updateHttpTTS(httpTTS);
  }

  Future<void> deleteHttpTts(int id) async {
    await deleteHttpTTS(id);
  }

  // 缓存相关操作
  Future<String?> getCache(String key) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;

    // 清理过期缓存
    await db.delete(
      'caches',
      where: 'deadline < ? AND deadline > 0',
      whereArgs: [now],
    );

    final result = await db.query(
      'caches',
      where: 'key = ? AND (deadline = 0 OR deadline > ?)',
      whereArgs: [key, now],
    );

    if (result.isNotEmpty) {
      return result.first['value'] as String?;
    }
    return null;
  }

  Future<void> putCache(String key, String value, {int? deadline}) async {
    final db = await database;
    await db.insert('caches', {
      'key': key,
      'value': value,
      'deadline': deadline ?? 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteCache(String key) async {
    final db = await database;
    await db.delete('caches', where: 'key = ?', whereArgs: [key]);
  }

  // Cookie相关操作
  Future<String?> getCookie(String url) async {
    final db = await database;
    final result = await db.query(
      'cookies',
      where: 'url = ?',
      whereArgs: [url],
    );
    if (result.isNotEmpty) {
      return result.first['cookie'] as String?;
    }
    return null;
  }

  Future<void> saveCookie(String url, String cookie) async {
    final db = await database;
    await db.insert('cookies', {
      'url': url,
      'cookie': cookie,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteCookie(String url) async {
    final db = await database;
    await db.delete('cookies', where: 'url = ?', whereArgs: [url]);
  }

  // TXT目录规则相关操作
  Future<List<Map<String, dynamic>>> getAllTxtTocRules() async {
    final db = await database;
    return await db.query('txt_toc_rules', orderBy: 'serial_number ASC');
  }

  Future<List<Map<String, dynamic>>> getEnabledTxtTocRules() async {
    final db = await database;
    return await db.query(
      'txt_toc_rules',
      where: 'enable = ?',
      whereArgs: [1],
      orderBy: 'serial_number ASC',
    );
  }

  Future<void> insertTxtTocRule(Map<String, dynamic> rule) async {
    final db = await database;
    await db.insert(
      'txt_toc_rules',
      rule,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateTxtTocRule(Map<String, dynamic> rule) async {
    final db = await database;
    await db.update(
      'txt_toc_rules',
      rule,
      where: 'id = ?',
      whereArgs: [rule['id']],
    );
  }

  Future<void> deleteTxtTocRule(int id) async {
    final db = await database;
    await db.delete('txt_toc_rules', where: 'id = ?', whereArgs: [id]);
  }

  // 搜索书籍相关操作
  Future<List<Map<String, dynamic>>> searchBooks(
    String query, {
    String? origin,
  }) async {
    final db = await database;
    String whereClause = '(name LIKE ? OR author LIKE ?)';
    List<dynamic> whereArgs = ['%$query%', '%$query%'];

    if (origin != null) {
      whereClause += ' AND origin = ?';
      whereArgs.add(origin);
    }

    return await db.query(
      'search_books',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'origin_order ASC, time DESC',
    );
  }

  Future<void> insertSearchBook(Map<String, dynamic> book) async {
    final db = await database;
    await db.insert(
      'search_books',
      book,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearSearchBooks({String? origin}) async {
    final db = await database;
    if (origin != null) {
      await db.delete('search_books', where: 'origin = ?', whereArgs: [origin]);
    } else {
      await db.delete('search_books');
    }
  }

  // 复杂查询和关联操作
  Future<List<Map<String, dynamic>>> getBooksWithGroups() async {
    final db = await database;
    return await db.rawQuery('''
      SELECT b.*, g.group_name
      FROM books b
      LEFT JOIN book_groups g ON b.group_id = g.group_id
      ORDER BY b.order_num ASC, b.name ASC
    ''');
  }

  Future<List<Map<String, dynamic>>> getBooksByGroup(int groupId) async {
    final db = await database;
    return await db.query(
      'books',
      where: 'group_id = ?',
      whereArgs: [groupId],
      orderBy: 'order_num ASC, name ASC',
    );
  }

  Future<Map<String, dynamic>?> getBookWithProgress(String bookUrl) async {
    final db = await database;
    final result = await db.rawQuery(
      '''
      SELECT b.*, p.chapter_index, p.page_index, p.character_index,
             p.progress, p.last_read_time, p.total_read_time
      FROM books b
      LEFT JOIN reading_progress p ON b.book_url = p.book_url
      WHERE b.book_url = ?
    ''',
      [bookUrl],
    );

    return result.isNotEmpty ? result.first : null;
  }

  Future<List<Map<String, dynamic>>> getRecentBooks({int limit = 10}) async {
    final db = await database;
    return await db.rawQuery(
      '''
      SELECT b.*, p.last_read_time
      FROM books b
      INNER JOIN reading_progress p ON b.book_url = p.book_url
      WHERE p.last_read_time > 0
      ORDER BY p.last_read_time DESC
      LIMIT ?
    ''',
      [limit],
    );
  }

  // 统计查询
  Future<Map<String, int>> getBookStatistics() async {
    final db = await database;

    final totalBooks = await db.rawQuery('SELECT COUNT(*) as count FROM books');
    final localBooks = await db.rawQuery(
      'SELECT COUNT(*) as count FROM books WHERE origin = \'local\'',
    );
    final totalChapters = await db.rawQuery(
      'SELECT COUNT(*) as count FROM book_chapters',
    );
    final cachedChapters = await db.rawQuery(
      'SELECT COUNT(*) as count FROM book_chapters WHERE is_cached = 1',
    );

    return {
      'totalBooks': totalBooks.first['count'] as int,
      'localBooks': localBooks.first['count'] as int,
      'totalChapters': totalChapters.first['count'] as int,
      'cachedChapters': cachedChapters.first['count'] as int,
    };
  }

  // 数据库字段名转换辅助方法
  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'book_url': dbMap['book_url'] ?? '',
      'toc_url': dbMap['toc_url'] ?? '',
      'origin': dbMap['origin'] ?? 'local',
      'origin_name': dbMap['origin_name'] ?? '',
      'name': dbMap['name'] ?? '',
      'author': dbMap['author'] ?? '',
      'kind': dbMap['kind'],
      'custom_tag': dbMap['custom_tag'],
      'cover_url': dbMap['cover_url'],
      'custom_cover_url': dbMap['custom_cover_url'],
      'intro': dbMap['intro'],
      'custom_intro': dbMap['custom_intro'],
      'charset': dbMap['charset'],
      'type': dbMap['type'] ?? 0,
      'group': dbMap['group_id'] ?? 0,
      'latest_chapter_title': dbMap['latest_chapter_title'],
      'latest_chapter_time': dbMap['latest_chapter_time'] ?? 0,
      'last_check_time': dbMap['last_check_time'] ?? 0,
      'last_check_count': dbMap['last_check_count'] ?? 0,
      'total_chapter_num': dbMap['total_chapter_num'] ?? 0,
      'dur_chapter_title': dbMap['dur_chapter_title'],
      'dur_chapter_index': dbMap['dur_chapter_index'] ?? 0,
      'dur_chapter_pos': dbMap['dur_chapter_pos'] ?? 0,
      'dur_chapter_time': dbMap['dur_chapter_time'] ?? 0,
      'can_update': dbMap['can_update'] == 1,
      'order_num': dbMap['order_num'] ?? 0,
      'use_replacement': dbMap['use_replacement'] == 1,
      'variable': dbMap['variable'],
      'toc_rule': dbMap['toc_rule'],
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> bookMap) {
    return {
      'book_url': bookMap['book_url'],
      'toc_url': bookMap['toc_url'],
      'origin': bookMap['origin'],
      'origin_name': bookMap['origin_name'],
      'name': bookMap['name'],
      'author': bookMap['author'],
      'kind': bookMap['kind'],
      'custom_tag': bookMap['custom_tag'],
      'cover_url': bookMap['cover_url'],
      'custom_cover_url': bookMap['custom_cover_url'],
      'intro': bookMap['intro'],
      'custom_intro': bookMap['custom_intro'],
      'charset': bookMap['charset'],
      'type': bookMap['type'],
      'group_id': bookMap['group'],
      'latest_chapter_title': bookMap['latest_chapter_title'],
      'latest_chapter_time': bookMap['latest_chapter_time'],
      'last_check_time': bookMap['last_check_time'],
      'last_check_count': bookMap['last_check_count'],
      'total_chapter_num': bookMap['total_chapter_num'],
      'dur_chapter_title': bookMap['dur_chapter_title'],
      'dur_chapter_index': bookMap['dur_chapter_index'],
      'dur_chapter_pos': bookMap['dur_chapter_pos'],
      'dur_chapter_time': bookMap['dur_chapter_time'],
      'can_update': (bookMap['can_update'] ?? true) ? 1 : 0,
      'order_num': bookMap['order_num'] ?? 0,
      'use_replacement': (bookMap['use_replacement'] ?? true) ? 1 : 0,
      'variable': bookMap['variable'],
      'toc_rule': bookMap['toc_rule'],
    };
  }

  Map<String, dynamic> _convertChapterFromDb(Map<String, dynamic> dbMap) {
    return {
      'book_url': dbMap['book_url'],
      'url': dbMap['url'],
      'title': dbMap['title'],
      'index': dbMap['index_num'],
      'chapter_size': dbMap['chapter_size'],
      'is_cached': dbMap['is_cached'] == 1,
      'is_vip': dbMap['is_vip'] == 1,
      'is_pay': dbMap['is_pay'] == 1,
      'tag': dbMap['tag'],
      'time': dbMap['time'],
    };
  }

  Map<String, dynamic> _convertChapterToDb(Map<String, dynamic> chapterMap) {
    return {
      'book_url': chapterMap['book_url'],
      'url': chapterMap['url'],
      'title': chapterMap['title'],
      'index_num': chapterMap['index'],
      'chapter_size': chapterMap['chapter_size'],
      'is_cached': (chapterMap['is_cached'] == true) ? 1 : 0,
      'is_vip': (chapterMap['is_vip'] == true) ? 1 : 0,
      'is_pay': (chapterMap['is_pay'] == true) ? 1 : 0,
      'tag': chapterMap['tag'],
      'time': chapterMap['time'],
    };
  }

  Map<String, dynamic> _convertSourceFromDb(Map<String, dynamic> dbMap) {
    // Convert from snake_case (database) to camelCase (model)
    return {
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
      'variable': dbMap['variable'],
      'header': dbMap['header'],
      'loginUrl': dbMap['login_url'],
      'loginUi': dbMap['login_ui'],
      'loginCheckJs': dbMap['login_check_js'],
      'coverDecodeJs': dbMap['cover_decode_js'],
      'searchUrl': dbMap['search_url'],
      'exploreUrl': dbMap['explore_url'],
      'exploreScreen': dbMap['explore_screen'],
      'ruleSearch': dbMap['rule_search'] != null
          ? jsonDecode(dbMap['rule_search'])
          : null,
      'ruleExplore': dbMap['rule_explore'] != null
          ? jsonDecode(dbMap['rule_explore'])
          : null,
      'ruleBookInfo': dbMap['rule_book_info'] != null
          ? jsonDecode(dbMap['rule_book_info'])
          : null,
      'ruleToc': dbMap['rule_toc'] != null
          ? jsonDecode(dbMap['rule_toc'])
          : null,
      'ruleContent': dbMap['rule_content'] != null
          ? jsonDecode(dbMap['rule_content'])
          : null,
    };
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

    return {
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

  Map<String, dynamic> _convertReplaceRuleFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'name': dbMap['name'] ?? '',
      'group': dbMap['group'],
      'pattern': dbMap['pattern'] ?? '',
      'replacement': dbMap['replacement'] ?? '',
      'scope': dbMap['scope'],
      'scope_title': (dbMap['scope_title'] ?? 0) == 1,
      'scope_content': (dbMap['scope_content'] ?? 1) == 1,
      'exclude_scope': dbMap['exclude_scope'],
      'is_enabled': (dbMap['is_enabled'] ?? 1) == 1,
      'is_regex': (dbMap['is_regex'] ?? 1) == 1,
      'timeout_millisecond': dbMap['timeout'] ?? 3000,
      'order': dbMap['sort_order'] ?? 0,
    };
  }

  Map<String, dynamic> _convertReplaceRuleToDb(Map<String, dynamic> ruleMap) {
    return {
      if (ruleMap['id'] != null) 'id': ruleMap['id'],
      'name': ruleMap['name'] ?? '',
      'group': ruleMap['group'] ?? ruleMap['ruleGroup'],
      'pattern': ruleMap['pattern'] ?? '',
      'replacement': ruleMap['replacement'] ?? '',
      'scope': ruleMap['scope'],
      'scope_title':
          (ruleMap['scope_title'] == true || ruleMap['scopeTitle'] == true)
          ? 1
          : 0,
      'scope_content':
          (ruleMap['scope_content'] == true || ruleMap['scopeContent'] == true)
          ? 1
          : 0,
      'exclude_scope': ruleMap['exclude_scope'] ?? ruleMap['excludeScope'],
      'is_enabled':
          (ruleMap['is_enabled'] == true || ruleMap['isEnabled'] == true)
          ? 1
          : 0,
      'is_regex': (ruleMap['is_regex'] == true || ruleMap['isRegex'] == true)
          ? 1
          : 0,
      'timeout':
          ruleMap['timeout_millisecond'] ??
          ruleMap['timeout'] ??
          ruleMap['timeoutMillisecond'] ??
          3000,
      'sort_order': ruleMap['order'] ?? ruleMap['sortOrder'] ?? 0,
      'time': ruleMap['time'] ?? DateTime.now().millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> _convertHttpTtsFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'name': dbMap['name'] ?? '',
      'url': dbMap['url'] ?? '',
      'content_type': dbMap['content_type'],
      'concurrent_rate': dbMap['concurrent_rate'] ?? '0',
      'login_url': dbMap['login_url'],
      'login_ui': dbMap['login_ui'],
      'header': dbMap['header'],
      'js_lib': dbMap['js_lib'],
      'enabled_cookie_jar': (dbMap['enabled_cookie_jar'] ?? 0) == 1,
      'login_check_js': dbMap['login_check_js'],
      'enabled': (dbMap['enabled'] ?? 1) == 1,
      'last_update_time': dbMap['last_update_time'] ?? 0,
    };
  }

  Map<String, dynamic> _convertHttpTtsToDb(Map<String, dynamic> ttsMap) {
    return {
      'id': ttsMap['id'],
      'name': ttsMap['name'] ?? '',
      'url': ttsMap['url'] ?? '',
      'content_type': ttsMap['content_type'] ?? ttsMap['contentType'],
      'concurrent_rate':
          ttsMap['concurrent_rate'] ?? ttsMap['concurrentRate'] ?? '0',
      'login_url': ttsMap['login_url'] ?? ttsMap['loginUrl'],
      'login_ui': ttsMap['login_ui'] ?? ttsMap['loginUi'],
      'header': ttsMap['header'],
      'js_lib': ttsMap['js_lib'] ?? ttsMap['jsLib'],
      'enabled_cookie_jar':
          (ttsMap['enabled_cookie_jar'] == true ||
              ttsMap['enabledCookieJar'] == true)
          ? 1
          : 0,
      'login_check_js': ttsMap['login_check_js'] ?? ttsMap['loginCheckJs'],
      'enabled': (ttsMap['enabled'] ?? true) == true ? 1 : 0,
      'last_update_time':
          ttsMap['last_update_time'] ??
          ttsMap['lastUpdateTime'] ??
          DateTime.now().millisecondsSinceEpoch,
    };
  }

  Future<List<ReadingProgress>> getAllReadingProgress() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('reading_progress');

    return List.generate(maps.length, (i) {
      return ReadingProgress.fromJson(maps[i]);
    });
  }

  // 数据库视图支持
  Future<void> createDatabaseViews() async {
    final db = await database;

    // 创建书籍源部分视图（用于性能优化）
    await db.execute('''
      CREATE VIEW IF NOT EXISTS book_source_parts AS
      SELECT
        book_source_url,
        book_source_name,
        book_source_group,
        enabled,
        last_update_time
      FROM book_sources
    ''');

    // 创建书籍统计视图
    await db.execute('''
      CREATE VIEW IF NOT EXISTS book_statistics AS
      SELECT
        b.origin,
        b.origin_name,
        COUNT(*) as book_count,
        SUM(CASE WHEN b.can_update = 1 THEN 1 ELSE 0 END) as updatable_count,
        AVG(CASE WHEN p.progress > 0 THEN p.progress ELSE NULL END) as avg_progress
      FROM books b
      LEFT JOIN reading_progress p ON b.book_url = p.book_url
      GROUP BY b.origin, b.origin_name
    ''');

    // 创建最近阅读视图
    await db.execute('''
      CREATE VIEW IF NOT EXISTS recent_reads AS
      SELECT
        b.*,
        p.last_read_time,
        p.progress,
        p.chapter_index as current_chapter
      FROM books b
      INNER JOIN reading_progress p ON b.book_url = p.book_url
      WHERE p.last_read_time > 0
      ORDER BY p.last_read_time DESC
    ''');
  }

  // 清理和维护操作
  Future<void> cleanupDatabase() async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;

    // 清理过期缓存
    await db.delete(
      'caches',
      where: 'deadline < ? AND deadline > 0',
      whereArgs: [now],
    );

    // 清理30天前的搜索结果
    final thirtyDaysAgo = now - (30 * 24 * 60 * 60 * 1000);
    await db.delete(
      'search_books',
      where: 'time < ?',
      whereArgs: [thirtyDaysAgo],
    );

    // 清理30天未使用的Cookie
    await db.delete(
      'cookies',
      where: 'updated_at < ? AND updated_at > 0',
      whereArgs: [thirtyDaysAgo],
    );

    // 清理孤立的章节（没有对应书籍的章节）
    await db.execute('''
      DELETE FROM book_chapters
      WHERE book_url NOT IN (SELECT book_url FROM books)
    ''');

    // 清理孤立的阅读进度
    await db.execute('''
      DELETE FROM reading_progress
      WHERE book_url NOT IN (SELECT book_url FROM books)
    ''');

    // VACUUM 数据库以回收空间
    await db.execute('VACUUM');
  }

  // 批量操作支持
  Future<void> batchInsertBooks(List<Book> books) async {
    final db = await database;
    final batch = db.batch();

    for (final book in books) {
      batch.insert(
        'books',
        _convertToDb(book.toJson()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  Future<void> batchInsertSearchBooks(List<Map<String, dynamic>> books) async {
    final db = await database;
    final batch = db.batch();

    for (final book in books) {
      batch.insert(
        'search_books',
        book,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  Future<void> batchUpdateBookProgress(
    List<ReadingProgress> progressList,
  ) async {
    final db = await database;
    final batch = db.batch();

    for (final progress in progressList) {
      batch.insert(
        'reading_progress',
        progress.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  // Close the database connection
  Future<void> close() async {
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }

  // Initialize tables for testing
  Future<void> initializeTables() async {
    // Tables are already created in _onCreate
    // This method is mainly for testing compatibility
  }

  // Factory constructor for testing with a provided database
  factory DatabaseService.forTest(Database db) {
    final service = DatabaseService();
    _database = db;
    return service;
  }
}
