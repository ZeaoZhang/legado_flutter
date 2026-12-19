import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/services/backup/transfer_archive.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/models/models.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/source_evidence.dart';

/// 备份服务类
/// 负责数据库的备份和恢复功能
class BackupService {
  static BackupService? _instance;
  final DatabaseService _databaseService = DatabaseService();
  Future<String?>? _autoBackup;
  final transferArchive = TransferArchive();

  static const _localKeys = {
    ConfigRepository.keyBackupPath,
    ConfigRepository.keyLastBackupTime,
    ConfigRepository.keyWebDavConfig,
  };

  BackupService._internal();

  factory BackupService() {
    _instance ??= BackupService._internal();
    return _instance!;
  }

  // ===== 数据库文件备份 =====

  /// Build and verify a new snapshot before publishing it in the backup list.
  Future<String> backupDatabase(String backupPath) async {
    final target = File(backupPath);
    await target.parent.create(recursive: true);
    if (await target.exists()) {
      throw Exception('目标文件已存在，请使用新的备份文件名');
    }
    final stage = await target.parent.createTemp('.snapshot-');
    try {
      final snapshot = File(path.join(stage.path, 'snapshot.db'));
      await _databaseService.writeSnapshot(snapshot.path);
      if (!await _databaseService.isCompatibleSnapshot(snapshot.path)) {
        throw const FormatException('数据库快照校验失败');
      }
      await snapshot.rename(backupPath);
      return backupPath;
    } finally {
      await stage.delete(recursive: true);
    }
  }

  /// 从备份文件恢复数据库
  Future<void> restoreDatabase(String backupPath) async {
    final source = File(backupPath);
    if (!await source.exists()) throw Exception('备份文件不存在');
    // Isolate the selected file from provider changes and SQLite sidecars.
    final stage = await Directory.systemTemp.createTemp('legado-restore-');
    try {
      final snapshot = await source.copy(path.join(stage.path, 'restore.db'));
      await _databaseService.restoreSnapshot(
        snapshot.path,
        localConfigKeys: _localKeys,
      );
      // A full restore also replaces the source list when the backup has
      // no sources. Refresh after commit, never after validation or rollback.
      BookSourceChangeNotifier.instance.notifyChanged(reason: 'restoreBackup');
    } finally {
      await stage.delete(recursive: true);
    }
  }

  /// 创建自动备份（带时间戳）
  Future<String> createAutoBackup(String backupDir) async {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final backupPath = path.join(backupDir, 'legado_backup_$timestamp.db');
    return await backupDatabase(backupPath);
  }

  // ===== JSON数据备份 =====

  /// 导出所有数据到JSON
  Future<Map<String, dynamic>> exportAllDataToJson() async {
    final bookRepo = BookRepository(databaseService: _databaseService);
    final sourceRepo = BookSourceRepository(databaseService: _databaseService);
    final rssRepo = RssRepository(databaseService: _databaseService);
    final configRepo = ConfigRepository(databaseService: _databaseService);

    final books = await bookRepo.getAllBooks();
    final bookGroups = await bookRepo.getAllGroups();
    final bookSources = await sourceRepo.getAllBookSources();
    final rssSources = await rssRepo.getAllSources();
    final configs = await configRepo.getAllConfigs();
    configs.removeWhere((key, _) => _localKeys.contains(key));

    return {
      'version': 1,
      'export_time': DateTime.now().millisecondsSinceEpoch,
      'books': books.map((b) => b.toJson()).toList(),
      'book_groups': bookGroups.map((g) => g.toJson()).toList(),
      'book_sources': bookSources.map((s) => s.toJson()).toList(),
      'rss_sources': rssSources.map((s) => s.toJson()).toList(),
      'configs': configs,
    };
  }

  /// 从JSON导入所有数据
  Future<void> importAllDataFromJson(Map<String, dynamic> data) async {
    try {
      final backup = _decodeBackup(data);
      final bookRepo = BookRepository(databaseService: _databaseService);
      final sourceRepo = BookSourceRepository(
        databaseService: _databaseService,
      );
      final rssRepo = RssRepository(databaseService: _databaseService);
      final configRepo = ConfigRepository(databaseService: _databaseService);
      final db = await _databaseService.database;
      await db.transaction((txn) async {
        final batch = txn.batch();
        await bookRepo.queueBackupBooks(
          txn,
          batch,
          backup.books,
          backup.groups,
        );
        sourceRepo.queueBackupSources(batch, backup.sources);
        rssRepo.queueBackupSources(batch, backup.rssSources);
        configRepo.queueBackupConfigs(batch, backup.configs);
        await batch.commit(noResult: true);
      });
      if (backup.sources.isNotEmpty) {
        await SourceEvidence.instance.sourcesChanged(backup.sources);
        BookSourceChangeNotifier.instance.notifyChanged(reason: 'importBackup');
      }
    } catch (e) {
      throw Exception('数据导入失败: $e');
    }
  }

  /// 导出数据到JSON文件
  Future<String> exportToJsonFile(String filePath) async {
    try {
      final data = await exportAllDataToJson();
      final jsonStr = const JsonEncoder.withIndent('  ').convert(data);

      final file = File(filePath);
      final dir = Directory(path.dirname(filePath));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      await file.writeAsString(jsonStr);
      return filePath;
    } catch (e) {
      throw Exception('导出JSON文件失败: $e');
    }
  }

  static ({
    List<Book> books,
    List<BookGroup> groups,
    List<BookSource> sources,
    List<RssSource> rssSources,
    Map<String, String> configs,
  })
  _decodeBackup(Object? data, {bool requireVersion = false}) {
    if (data is! Map<String, dynamic> ||
        ((requireVersion || data.containsKey('version')) &&
            data['version'] != 1) ||
        !const {
          'books',
          'book_groups',
          'book_sources',
          'rss_sources',
          'configs',
        }.any(data.containsKey)) {
      throw const FormatException('无效的 JSON 备份');
    }

    List<T> decodeRows<T>(String key, T Function(Map<String, dynamic>) decode) {
      if (!data.containsKey(key)) return <T>[];
      final rows = data[key] as List;
      return [for (final row in rows) decode(row as Map<String, dynamic>)];
    }

    String requireKey(Object? value, String key) {
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('无效的 $key');
      }
      return value;
    }

    return (
      books: decodeRows('books', (row) {
        requireKey(row['book_url'], 'book_url');
        return Book.fromJson(row);
      }),
      groups: decodeRows('book_groups', BookGroup.fromJson),
      sources: decodeRows('book_sources', _decodeBookSource),
      rssSources: decodeRows('rss_sources', (row) {
        requireKey(row['source_url'], 'source_url');
        for (final key in const [
          'enabled',
          'enabled_cookie_jar',
          'single_url',
          'enable_js',
          'load_with_base_url',
        ]) {
          _validateFlag(row[key], key);
        }
        return RssSource.fromJson(row);
      }),
      configs: data.containsKey('configs')
          ? (Map<String, String>.from(data['configs'] as Map)
              ..removeWhere((key, _) => _localKeys.contains(key)))
          : <String, String>{},
    );
  }

  static BookSource _decodeBookSource(Map<String, dynamic> row) {
    final url = row['bookSourceUrl'] ?? row['book_source_url'];
    if (url is! String || url.trim().isEmpty) {
      throw const FormatException('无效的 bookSourceUrl');
    }
    // The general-purpose model parser intentionally falls back on malformed
    // fields. Reject malformed values instead of accepting that fallback.
    const rules = {
      'ruleSearch': SearchRule.fromJson,
      'ruleExplore': ExploreRule.fromJson,
      'ruleBookInfo': BookInfoRule.fromJson,
      'ruleToc': TocRule.fromJson,
      'ruleContent': ContentRule.fromJson,
    };
    const numbers = {
      'bookSourceType',
      'customOrder',
      'webViewDelayTime',
      'weight',
      'respondTime',
      'lastUpdateTime',
    };
    const flags = {'enabled', 'enabledExplore', 'enabledCookieJar'};
    final source = BookSource.fromJson(Map.of(row));
    for (final key in source.toJson().keys) {
      final legacyKey = key.replaceAllMapped(
        RegExp('[A-Z]'),
        (match) => '_${match[0]!.toLowerCase()}',
      );
      for (final value in [row[key], if (legacyKey != key) row[legacyKey]]) {
        if (value == null) continue;
        final decodeRule = rules[key];
        if (decodeRule != null) {
          decodeRule(value as Map<String, dynamic>);
        } else if (numbers.contains(key)) {
          if (value is! num &&
              (value is! String || int.tryParse(value) == null)) {
            throw FormatException('无效的 $key');
          }
        } else if (flags.contains(key)) {
          _validateFlag(value, key);
        } else if (value is! String) {
          throw FormatException('无效的 $key');
        }
      }
    }
    return source;
  }

  static void _validateFlag(Object? value, String key) {
    if (value == null ||
        value is bool ||
        value == 0 ||
        value == 1 ||
        value == '0' ||
        value == '1') {
      return;
    }
    throw FormatException('无效的 $key');
  }

  /// 从JSON文件导入数据
  Future<void> importFromJsonFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        throw Exception('文件不存在: $filePath');
      }

      final jsonStr = await file.readAsString();
      final data = jsonDecode(jsonStr);
      if (data is! Map<String, dynamic> || data['version'] != 1) {
        throw const FormatException('无效的 JSON 备份');
      }
      await importAllDataFromJson(data);
    } catch (e) {
      throw Exception('导入JSON文件失败: $e');
    }
  }

  // ===== 分类数据备份 =====

  /// 导出书源到JSON
  Future<Map<String, dynamic>> exportBookSources() async {
    final sourceRepo = BookSourceRepository(databaseService: _databaseService);
    final sources = await sourceRepo.getAllBookSources();

    return {
      'version': 1,
      'export_time': DateTime.now().millisecondsSinceEpoch,
      'book_sources': sources.map((s) => s.toJson()).toList(),
    };
  }

  /// 导入书源
  Future<void> importBookSources(Map<String, dynamic> data) async {
    try {
      final sourceRepo = BookSourceRepository(
        databaseService: _databaseService,
      );

      if (data.containsKey('book_sources')) {
        final sources = (data['book_sources'] as List)
            .map((json) => BookSource.fromJson(json as Map<String, dynamic>))
            .toList();
        await sourceRepo.insertOrUpdateBookSources(sources);
      }
    } catch (e) {
      throw Exception('书源导入失败: $e');
    }
  }

  /// 导出RSS源到JSON
  Future<Map<String, dynamic>> exportRssSources() async {
    final rssRepo = RssRepository(databaseService: _databaseService);
    final sources = await rssRepo.getAllSources();

    return {
      'version': 1,
      'export_time': DateTime.now().millisecondsSinceEpoch,
      'rss_sources': sources.map((s) => s.toJson()).toList(),
    };
  }

  /// 导入RSS源
  Future<void> importRssSources(Map<String, dynamic> data) async {
    try {
      final rssRepo = RssRepository(databaseService: _databaseService);

      if (data.containsKey('rss_sources')) {
        final sources = (data['rss_sources'] as List)
            .map((json) => RssSource.fromJson(json as Map<String, dynamic>))
            .toList();
        await rssRepo.insertOrUpdateSources(sources);
      }
    } catch (e) {
      throw Exception('RSS源导入失败: $e');
    }
  }

  /// 导出书籍数据到JSON
  Future<Map<String, dynamic>> exportBooks() async {
    final bookRepo = BookRepository(databaseService: _databaseService);
    final books = await bookRepo.getAllBooks();
    final groups = await bookRepo.getAllGroups();

    return {
      'version': 1,
      'export_time': DateTime.now().millisecondsSinceEpoch,
      'books': books.map((b) => b.toJson()).toList(),
      'book_groups': groups.map((g) => g.toJson()).toList(),
    };
  }

  /// 导入书籍数据
  Future<void> importBooks(Map<String, dynamic> data) async {
    try {
      final bookRepo = BookRepository(databaseService: _databaseService);

      if (data.containsKey('books')) {
        final booksJson = data['books'] as List;
        final books = <Book>[];
        int skipped = 0;

        for (final json in booksJson) {
          try {
            books.add(Book.fromJson(json as Map<String, dynamic>));
          } catch (e) {
            AppLogger.instance.error('Failed to parse book from backup: $e');
            skipped++;
          }
        }

        if (books.isNotEmpty) {
          await bookRepo.insertOrUpdateBooks(books);
        }

        AppLogger.instance.info(
          'Imported ${books.length} books, skipped $skipped invalid entries',
        );
      }

      if (data.containsKey('book_groups')) {
        final groupsJson = data['book_groups'] as List;
        int skipped = 0;

        for (final json in groupsJson) {
          try {
            await bookRepo.insertOrUpdateGroup(
              BookGroup.fromJson(json as Map<String, dynamic>),
            );
          } catch (e) {
            AppLogger.instance.error(
              'Failed to parse book group from backup: $e',
            );
            skipped++;
          }
        }

        AppLogger.instance.info(
          'Imported book groups, skipped $skipped invalid entries',
        );
      }
    } catch (e) {
      throw Exception('书籍导入失败: $e');
    }
  }

  /// 导出配置到JSON
  Future<Map<String, dynamic>> exportConfigs() async {
    final configRepo = ConfigRepository(databaseService: _databaseService);
    final configs = await configRepo.exportAllConfigs();
    configs.removeWhere((key, _) => _localKeys.contains(key));

    return {
      'version': 1,
      'export_time': DateTime.now().millisecondsSinceEpoch,
      'configs': configs,
    };
  }

  /// 导入配置
  Future<void> importConfigs(Map<String, dynamic> data) async {
    try {
      final configRepo = ConfigRepository(databaseService: _databaseService);

      if (data.containsKey('configs')) {
        final configs = Map<String, dynamic>.from(data['configs'] as Map)
          ..removeWhere((key, _) => _localKeys.contains(key));
        await configRepo.importConfigs(configs);
      }
    } catch (e) {
      throw Exception('配置导入失败: $e');
    }
  }

  // ===== 备份管理 =====

  /// 获取备份文件列表
  Future<List<FileSystemEntity>> getBackupFiles(String backupDir) async {
    try {
      final dir = Directory(backupDir);
      if (!await dir.exists()) {
        return [];
      }

      final files = await dir
          .list(followLinks: false)
          .where(
            (entity) =>
                entity is File &&
                (entity.path.endsWith('.db') ||
                    entity.path.endsWith('.json') ||
                    entity.path.endsWith('.${TransferArchive.extension}')),
          )
          .toList();

      // 按修改时间倒序排序
      files.sort((a, b) {
        final aStat = (a as File).statSync();
        final bStat = (b as File).statSync();
        return bStat.modified.compareTo(aStat.modified);
      });

      return files;
    } catch (e) {
      throw Exception('获取备份文件列表失败: $e');
    }
  }

  /// 删除备份文件
  Future<void> deleteBackupFile(String backupPath) async {
    try {
      final file = File(backupPath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      throw Exception('删除备份文件失败: $e');
    }
  }

  /// 清理旧备份（保留最近N个）
  Future<int> cleanOldBackups(String backupDir, {int keepCount = 5}) async {
    try {
      final files = (await getBackupFiles(backupDir))
          .where((file) => !file.path.endsWith('.${TransferArchive.extension}'))
          .toList();
      if (files.length <= keepCount) {
        return 0;
      }

      final filesToDelete = files.skip(keepCount);
      int count = 0;

      for (final file in filesToDelete) {
        await file.delete();
        count++;
      }

      return count;
    } catch (e) {
      throw Exception('清理旧备份失败: $e');
    }
  }

  /// 获取备份文件信息
  Future<Map<String, dynamic>> getBackupInfo(String backupPath) async {
    try {
      final file = File(backupPath);
      if (!await file.exists()) {
        throw Exception('备份文件不存在');
      }

      final stat = await file.stat();
      final isJson = backupPath.endsWith('.json');

      Map<String, dynamic>? content;
      if (isJson) {
        try {
          final jsonStr = await file.readAsString();
          content = jsonDecode(jsonStr) as Map<String, dynamic>;
        } catch (e) {
          // JSON解析失败
        }
      }

      return {
        'path': backupPath,
        'name': path.basename(backupPath),
        'size': stat.size,
        'size_mb': (stat.size / 1024 / 1024).toStringAsFixed(2),
        'modified': stat.modified.millisecondsSinceEpoch,
        'modified_str': stat.modified.toString(),
        'type': isJson
            ? 'json'
            : (backupPath.endsWith('.${TransferArchive.extension}')
                  ? 'transfer'
                  : 'database'),
        'version': content?['version'],
        'export_time': content?['export_time'],
      };
    } catch (e) {
      throw Exception('获取备份信息失败: $e');
    }
  }

  // ===== 自动备份 =====

  Future<String> backupDirectory() async {
    final configured = await ConfigRepository(
      databaseService: _databaseService,
    ).getBackupPath();
    if (configured != null && configured.isNotEmpty) return configured;
    return path.join(
      (await getApplicationDocumentsDirectory()).path,
      'backups',
    );
  }

  Future<bool> shouldAutoBackup({int? intervalHours}) async {
    try {
      final configRepo = ConfigRepository(databaseService: _databaseService);
      final isAutoBackupEnabled = await configRepo.isAutoBackupEnabled();

      if (!isAutoBackupEnabled) {
        return false;
      }

      final lastBackupTime = await configRepo.getLastBackupTime();
      if (lastBackupTime == null) {
        return true;
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final elapsed = now - lastBackupTime;
      final hours = elapsed / 1000 / 60 / 60;

      final interval =
          intervalHours ??
          await configRepo.getIntOrDefault('auto_backup_interval', 24);
      return hours >= (interval > 0 ? interval : 24);
    } catch (e) {
      return false;
    }
  }

  /// 执行自动备份
  Future<String?> performAutoBackup() => _autoBackup ??= _performAutoBackup()
      .whenComplete(() => _autoBackup = null);

  Future<String?> _performAutoBackup() async {
    try {
      final configRepo = ConfigRepository(databaseService: _databaseService);
      final backupPath = await backupDirectory();
      final backupFile = await createAutoBackup(backupPath);

      // 更新最后备份时间
      await configRepo.setLastBackupTime(DateTime.now().millisecondsSinceEpoch);

      // Never prune unrelated .db files or user JSON exports automatically.
      final limit = await configRepo.getIntOrDefault('max_backup_count', 5);
      final managed = RegExp(r'^legado_backup_[0-9]+\.db$');
      final older = (await getBackupFiles(backupPath)).where(
        (file) =>
            file.path != backupFile &&
            managed.hasMatch(path.basename(file.path)),
      );
      for (final file in older.skip(limit > 0 ? limit - 1 : 4)) {
        await file.delete();
      }

      return backupFile;
    } catch (e) {
      throw Exception('自动备份失败: $e');
    }
  }

  // ===== 数据验证 =====

  /// 验证备份文件
  Future<bool> validateBackupFile(String backupPath) async {
    try {
      final file = File(backupPath);
      if (!await file.exists()) {
        return false;
      }

      if (backupPath.endsWith('.json')) {
        // 验证JSON文件
        final jsonStr = await file.readAsString();
        final data = jsonDecode(jsonStr);
        _decodeBackup(data, requireVersion: true);
        return true;
      } else if (backupPath.endsWith('.db')) {
        return await _databaseService.isCompatibleSnapshot(backupPath);
      }

      return false;
    } catch (e) {
      return false;
    }
  }

  /// 比较备份文件和当前数据库
  Future<Map<String, dynamic>> compareWithCurrent(String backupPath) async {
    try {
      if (!backupPath.endsWith('.json')) {
        throw Exception('仅支持JSON备份文件比较');
      }

      final file = File(backupPath);
      final jsonStr = await file.readAsString();
      final backupData = jsonDecode(jsonStr) as Map<String, dynamic>;

      final currentData = await exportAllDataToJson();

      final bookCountBackup = (backupData['books'] as List?)?.length ?? 0;
      final bookCountCurrent = (currentData['books'] as List?)?.length ?? 0;

      final sourceCountBackup =
          (backupData['book_sources'] as List?)?.length ?? 0;
      final sourceCountCurrent =
          (currentData['book_sources'] as List?)?.length ?? 0;

      final rssCountBackup = (backupData['rss_sources'] as List?)?.length ?? 0;
      final rssCountCurrent =
          (currentData['rss_sources'] as List?)?.length ?? 0;

      return {
        'backup_time': backupData['export_time'],
        'books': {'backup': bookCountBackup, 'current': bookCountCurrent},
        'book_sources': {
          'backup': sourceCountBackup,
          'current': sourceCountCurrent,
        },
        'rss_sources': {'backup': rssCountBackup, 'current': rssCountCurrent},
      };
    } catch (e) {
      throw Exception('备份比较失败: $e');
    }
  }
}
