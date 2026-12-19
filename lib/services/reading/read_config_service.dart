import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/read_record.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/repositories/read_record_repository.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/services/reading/font_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 配置类型
enum ConfigType {
  readConfig, // 阅读配置
  bookmarks, // 书签
  readRecords, // 阅读记录
  replaceRules, // 替换规则
  fonts, // 字体配置
  all, // 全部配置
}

/// 导入导出结果
class ImportExportResult {
  final bool success;
  final String message;
  final Map<String, int> details;
  final String? filePath;

  const ImportExportResult({
    required this.success,
    required this.message,
    this.details = const {},
    this.filePath,
  });

  Map<String, dynamic> toJson() => {
    'success': success,
    'message': message,
    'details': details,
    'filePath': filePath,
  };
}

/// 阅读配置导入导出服务
class ReadConfigImportExportService {
  static ReadConfigImportExportService? _instance;

  late Directory _backupDirectory;
  bool _initialized = false;
  late final BookmarkRepository _bookmarkRepo;
  late final ReadRecordRepository _readRecordRepo;
  late final ReplaceRuleRepository _replaceRuleRepo;
  late final ConfigRepository _configRepo;
  late final FontService _fontService;
  late final Dio _dio;

  static ReadConfigImportExportService get instance {
    _instance ??= ReadConfigImportExportService._();
    return _instance!;
  }

  ReadConfigImportExportService._() {
    _bookmarkRepo = BookmarkRepository();
    _readRecordRepo = ReadRecordRepository();
    _replaceRuleRepo = ReplaceRuleRepository.instance;
    _configRepo = ConfigRepository();
    _fontService = FontService.instance;
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    _initialize();
  }

  /// 初始化服务
  Future<void> _initialize() async {
    if (_initialized) return;

    try {
      final documentsDir = await getApplicationDocumentsDirectory();
      _backupDirectory = Directory('${documentsDir.path}/backups');
      if (!await _backupDirectory.exists()) {
        await _backupDirectory.create(recursive: true);
      }

      _initialized = true;
      AppLogger.instance.debug('[ReadConfigService] 服务初始化完成');
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 初始化失败: $e');
    }
  }

  /// 导出配置到文件
  Future<ImportExportResult> exportConfig({
    Set<ConfigType> types = const {ConfigType.all},
    String? fileName,
    bool shareFile = false,
  }) async {
    if (!_initialized) await _initialize();

    try {
      // 生成文件名
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final defaultFileName = 'legado_config_$timestamp.json';
      final actualFileName = fileName ?? defaultFileName;

      // 收集要导出的数据
      final exportData = await _collectExportData(types);

      // 创建导出文件
      final filePath = '${_backupDirectory.path}/$actualFileName';
      final file = File(filePath);
      await file.writeAsString(jsonEncode(exportData));

      AppLogger.instance.debug('[ReadConfigService] 配置导出完成: $filePath');

      // 分享文件（可选）
      if (shareFile) {
        await ShareHelper.shareFile(filePath, text: '阅读配置备份');
      }

      return ImportExportResult(
        success: true,
        message: '配置导出成功',
        details: _getExportDetails(exportData),
        filePath: filePath,
      );
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 导出配置失败: $e');
      return ImportExportResult(
        success: false,
        message: '导出失败: ${e.toString()}',
      );
    }
  }

  /// 从文件导入配置
  Future<ImportExportResult> importConfig({
    String? filePath,
    bool overwriteExisting = false,
  }) async {
    if (!_initialized) await _initialize();

    try {
      String? selectedPath = filePath;

      // 如果没有指定文件路径，让用户选择文件
      if (selectedPath == null) {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
          allowMultiple: false,
        );

        if (result == null || result.files.isEmpty) {
          return const ImportExportResult(success: false, message: '未选择文件');
        }

        selectedPath = result.files.first.path;
      }

      if (selectedPath == null) {
        return const ImportExportResult(success: false, message: '文件路径无效');
      }

      // 读取配置文件
      final file = File(selectedPath);
      if (!await file.exists()) {
        return const ImportExportResult(success: false, message: '文件不存在');
      }

      final content = await file.readAsString();
      final configData = jsonDecode(content) as Map<String, dynamic>;

      // 执行导入
      final details = await _performImport(configData, overwriteExisting);

      return ImportExportResult(
        success: true,
        message: '配置导入完成',
        details: details,
      );
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 导入配置失败: $e');
      return ImportExportResult(
        success: false,
        message: '导入失败: ${e.toString()}',
      );
    }
  }

  /// 导出到云端（URL分享）
  Future<ImportExportResult> exportToCloud({
    Set<ConfigType> types = const {ConfigType.all},
    String? customUrl,
  }) async {
    try {
      if (!_initialized) await _initialize();
      // 收集要导出的数据
      final exportData = await _collectExportData(types);
      final jsonString = jsonEncode(exportData);

      final uploadUrl = customUrl ?? await _uploadToCloud(jsonString);

      return ImportExportResult(
        success: true,
        message: '配置已上传到云端',
        details: _getExportDetails(exportData),
        filePath: uploadUrl,
      );
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 云端导出失败: $e');
      return ImportExportResult(
        success: false,
        message: '云端导出失败: ${e.toString()}',
      );
    }
  }

  /// 从云端导入配置
  Future<ImportExportResult> importFromCloud(
    String url, {
    bool overwriteExisting = false,
  }) async {
    try {
      final jsonString = await _downloadFromCloud(url);
      final configData = jsonDecode(jsonString) as Map<String, dynamic>;

      // 执行导入
      final details = await _performImport(configData, overwriteExisting);

      return ImportExportResult(
        success: true,
        message: '从云端导入完成',
        details: details,
      );
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 云端导入失败: $e');
      return ImportExportResult(
        success: false,
        message: '云端导入失败: ${e.toString()}',
      );
    }
  }

  /// 创建自动备份
  Future<bool> createAutoBackup({
    Set<ConfigType> types = const {ConfigType.all},
  }) async {
    try {
      final timestamp = DateTime.now();
      final fileName =
          'auto_backup_${timestamp.year}${timestamp.month.toString().padLeft(2, '0')}${timestamp.day.toString().padLeft(2, '0')}_${timestamp.hour.toString().padLeft(2, '0')}${timestamp.minute.toString().padLeft(2, '0')}.json';

      final result = await exportConfig(
        types: types,
        fileName: fileName,
        shareFile: false,
      );

      if (result.success) {
        await _configRepo.setInt(
          ConfigRepository.keyLastBackupTime,
          timestamp.millisecondsSinceEpoch,
        );
        // 清理旧的自动备份文件（保留最近10个）
        await _cleanupOldBackups();
      }

      return result.success;
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 自动备份失败: $e');
      return false;
    }
  }

  /// 恢复最近的备份
  Future<ImportExportResult> restoreLatestBackup({
    bool overwriteExisting = true,
  }) async {
    try {
      final backupFiles = await _getBackupFiles();

      if (backupFiles.isEmpty) {
        return const ImportExportResult(success: false, message: '没有找到备份文件');
      }

      // 选择最新的备份文件
      final latestBackup = backupFiles.first;
      return await importConfig(
        filePath: latestBackup.path,
        overwriteExisting: overwriteExisting,
      );
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 恢复备份失败: $e');
      return ImportExportResult(
        success: false,
        message: '恢复备份失败: ${e.toString()}',
      );
    }
  }

  /// 获取备份文件列表
  Future<List<File>> getBackupFiles() async {
    if (!_initialized) await _initialize();
    return await _getBackupFiles();
  }

  /// 删除备份文件
  Future<bool> deleteBackupFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        AppLogger.instance.debug('[ReadConfigService] 删除备份文件: $filePath');
        return true;
      }
      return false;
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 删除备份文件失败: $e');
      return false;
    }
  }

  /// 清空所有备份
  Future<int> clearAllBackups() async {
    try {
      final backupFiles = await _getBackupFiles();
      int deletedCount = 0;

      for (final file in backupFiles) {
        try {
          await file.delete();
          deletedCount++;
        } catch (e) {
          AppLogger.instance.error(
            '[ReadConfigService] 删除备份文件失败: ${file.path}, $e',
          );
        }
      }

      AppLogger.instance.debug('[ReadConfigService] 清空备份完成: $deletedCount 个文件');
      return deletedCount;
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 清空备份失败: $e');
      return 0;
    }
  }

  /// 获取配置统计信息
  Future<Map<String, dynamic>> getConfigStats() async {
    try {
      final backupFiles = await _getBackupFiles();
      final totalSize = await _calculateBackupSize(backupFiles);

      return {
        'backupCount': backupFiles.length,
        'totalSize': totalSize,
        'latestBackup': backupFiles.isNotEmpty
            ? backupFiles.first.lastModifiedSync().millisecondsSinceEpoch
            : null,
        'oldestBackup': backupFiles.isNotEmpty
            ? backupFiles.last.lastModifiedSync().millisecondsSinceEpoch
            : null,
      };
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 获取配置统计失败: $e');
      return {
        'backupCount': 0,
        'totalSize': 0,
        'latestBackup': null,
        'oldestBackup': null,
      };
    }
  }

  /// 收集要导出的数据
  Future<Map<String, dynamic>> _collectExportData(Set<ConfigType> types) async {
    final exportData = <String, dynamic>{
      'version': '1.0',
      'exportTime': DateTime.now().millisecondsSinceEpoch,
      'appVersion': '1.0.0',
    };

    final includeAll = types.contains(ConfigType.all);

    // 阅读配置 - SharedPreferences
    if (includeAll || types.contains(ConfigType.readConfig)) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final readConfigs = <String, dynamic>{};
        final keys = prefs.getKeys().where(
          (key) =>
              key.startsWith('read_config_') ||
              key.startsWith('reading_') ||
              key.startsWith('reader_'),
        );

        for (final key in keys) {
          final value = prefs.get(key);
          if (value != null) {
            readConfigs[key] = value;
          }
        }

        exportData['readConfigs'] = readConfigs;
      } catch (e) {
        AppLogger.instance.debug('导出阅读配置失败: $e');
        exportData['readConfigs'] = <String, dynamic>{};
      }
    }

    // 书签
    if (includeAll || types.contains(ConfigType.bookmarks)) {
      try {
        final bookmarks = await _bookmarkRepo.getAllBookmarks();
        exportData['bookmarks'] = bookmarks.map((b) => b.toJson()).toList();
      } catch (e) {
        AppLogger.instance.debug('导出书签失败: $e');
        exportData['bookmarks'] = <dynamic>[];
      }
    }

    // 阅读记录
    if (includeAll || types.contains(ConfigType.readRecords)) {
      try {
        final records = await _readRecordRepo.getAllReadRecords();
        exportData['readRecords'] = records.map((r) => r.toJson()).toList();
      } catch (e) {
        AppLogger.instance.debug('导出阅读记录失败: $e');
        exportData['readRecords'] = <dynamic>[];
      }
    }

    // 替换规则
    if (includeAll || types.contains(ConfigType.replaceRules)) {
      try {
        final rules = await _replaceRuleRepo.getAllRules();
        exportData['replaceRules'] = rules.map((r) => r.toJson()).toList();
      } catch (e) {
        AppLogger.instance.debug('导出替换规则失败: $e');
        exportData['replaceRules'] = <dynamic>[];
      }
    }

    // 字体配置
    if (includeAll || types.contains(ConfigType.fonts)) {
      try {
        final fonts = _fontService.getAllFonts();
        exportData['fonts'] = fonts
            .where((font) => font.type != FontType.system)
            .map((font) => font.toJson())
            .toList();
      } catch (e) {
        AppLogger.instance.debug('导出字体配置失败: $e');
        exportData['fonts'] = <dynamic>[];
      }
    }

    return exportData;
  }

  /// 执行导入操作
  Future<Map<String, int>> _performImport(
    Map<String, dynamic> configData,
    bool overwriteExisting,
  ) async {
    final details = <String, int>{};

    // 导入阅读配置
    if (configData.containsKey('readConfigs')) {
      try {
        final configsRaw = configData['readConfigs'];
        if (configsRaw is Map) {
          final configs = Map<String, dynamic>.from(configsRaw);
          final prefs = await SharedPreferences.getInstance();
          for (final entry in configs.entries) {
            final key = entry.key;
            final value = entry.value;
            if (value is String) {
              await prefs.setString(key, value);
            } else if (value is int) {
              await prefs.setInt(key, value);
            } else if (value is double) {
              await prefs.setDouble(key, value);
            } else if (value is bool) {
              await prefs.setBool(key, value);
            } else if (value is List<String>) {
              await prefs.setStringList(key, value);
            } else if (value is List) {
              final list = value.map((e) => e.toString()).toList();
              await prefs.setStringList(key, list);
            }
          }
          details['readConfigs'] = configs.length;
        }
      } catch (e) {
        AppLogger.instance.debug('导入阅读配置失败: $e');
        details['readConfigs'] = 0;
      }
    }

    // 导入书签
    if (configData.containsKey('bookmarks')) {
      try {
        final bookmarksRaw = configData['bookmarks'];
        if (bookmarksRaw is List) {
          int count = 0;
          for (final item in bookmarksRaw) {
            if (item is Map<String, dynamic>) {
              final bookmark = Bookmark.fromJson(item);
              final existing = await _bookmarkRepo.findBookmark(
                bookName: bookmark.bookName,
                bookAuthor: bookmark.bookAuthor,
                chapterIndex: bookmark.chapterIndex,
                chapterPos: bookmark.chapterPos,
              );
              if (overwriteExisting || existing == null) {
                await _bookmarkRepo.insertBookmark(bookmark);
                count++;
              }
            }
          }
          details['bookmarks'] = count;
        }
      } catch (e) {
        AppLogger.instance.debug('导入书签失败: $e');
        details['bookmarks'] = 0;
      }
    }

    // 导入阅读记录
    if (configData.containsKey('readRecords')) {
      try {
        final recordsRaw = configData['readRecords'];
        if (recordsRaw is List) {
          int count = 0;
          for (final item in recordsRaw) {
            if (item is Map<String, dynamic>) {
              final record = ReadRecord.fromJson(item);
              final existing = await _readRecordRepo.getReadRecord(
                record.bookUrl,
              );
              if (overwriteExisting || existing == null) {
                await _readRecordRepo.insertOrUpdateReadRecord(record);
                count++;
              }
            }
          }
          details['readRecords'] = count;
        }
      } catch (e) {
        AppLogger.instance.debug('导入阅读记录失败: $e');
        details['readRecords'] = 0;
      }
    }

    // 导入替换规则
    if (configData.containsKey('replaceRules')) {
      try {
        final rulesRaw = configData['replaceRules'];
        if (rulesRaw is List) {
          int count = 0;
          for (final item in rulesRaw) {
            if (item is Map<String, dynamic>) {
              final rule = ReplaceRule.fromJson(item);
              final exists = await _replaceRuleRepo.ruleExists(rule.id);
              if (overwriteExisting || !exists) {
                await _replaceRuleRepo.insertOrUpdateRule(rule);
                count++;
              }
            }
          }
          details['replaceRules'] = count;
        }
      } catch (e) {
        AppLogger.instance.debug('导入替换规则失败: $e');
        details['replaceRules'] = 0;
      }
    }

    // 导入字体配置
    if (configData.containsKey('fonts')) {
      try {
        final fontsRaw = configData['fonts'];
        if (fontsRaw is List) {
          final fontsToImport = <Map<String, dynamic>>[];
          for (final item in fontsRaw) {
            if (item is Map<String, dynamic>) {
              final font = FontInfo.fromJson(item);
              if (font.type != FontType.system) {
                fontsToImport.add(font.toJson());
              }
            }
          }

          if (fontsToImport.isNotEmpty) {
            final result = await _fontService.importFontConfig(
              jsonEncode({'fonts': fontsToImport, 'currentFont': null}),
            );
            details['fonts'] =
                (result['imported'] as int?) ?? fontsToImport.length;
          } else {
            details['fonts'] = 0;
          }
        }
      } catch (e) {
        AppLogger.instance.debug('导入字体配置失败: $e');
        details['fonts'] = 0;
      }
    }

    return details;
  }

  /// 获取导出详情
  Map<String, int> _getExportDetails(Map<String, dynamic> exportData) {
    final details = <String, int>{};

    final readConfigs = exportData['readConfigs'];
    if (readConfigs is Map) {
      details['readConfigs'] = readConfigs.length;
    } else if (readConfigs is List) {
      details['readConfigs'] = readConfigs.length;
    }

    final bookmarks = exportData['bookmarks'];
    if (bookmarks is List) {
      details['bookmarks'] = bookmarks.length;
    }

    final readRecords = exportData['readRecords'];
    if (readRecords is List) {
      details['readRecords'] = readRecords.length;
    }

    final replaceRules = exportData['replaceRules'];
    if (replaceRules is List) {
      details['replaceRules'] = replaceRules.length;
    }

    final fonts = exportData['fonts'];
    if (fonts is List) {
      details['fonts'] = fonts.length;
    }

    return details;
  }

  /// 获取备份文件列表
  Future<List<File>> _getBackupFiles() async {
    try {
      final files = await _backupDirectory
          .list()
          .where((entity) => entity is File && entity.path.endsWith('.json'))
          .cast<File>()
          .toList();

      // 按修改时间倒序排列
      files.sort(
        (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
      );
      return files;
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 获取备份文件列表失败: $e');
      return [];
    }
  }

  /// 清理旧的备份文件
  Future<void> _cleanupOldBackups([int maxBackups = 10]) async {
    try {
      final backupFiles = await _getBackupFiles();

      if (backupFiles.length > maxBackups) {
        final filesToDelete = backupFiles.skip(maxBackups);
        for (final file in filesToDelete) {
          await file.delete();
        }

        AppLogger.instance.debug(
          '[ReadConfigService] 清理了 ${filesToDelete.length} 个旧备份文件',
        );
      }
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 清理旧备份失败: $e');
    }
  }

  /// 计算备份文件总大小
  Future<int> _calculateBackupSize(List<File> files) async {
    int totalSize = 0;

    for (final file in files) {
      try {
        totalSize += await file.length();
      } catch (e) {
        AppLogger.instance.error(
          '[ReadConfigService] 计算文件大小失败: ${file.path}, $e',
        );
      }
    }

    return totalSize;
  }

  /// 上传到云端（模拟实现）
  Future<String> _uploadToCloud(String jsonString) async {
    try {
      if (!_initialized) await _initialize();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'cloud_backup_$timestamp.json';
      final filePath = '${_backupDirectory.path}/$fileName';
      final file = File(filePath);
      await file.writeAsString(jsonString);

      AppLogger.instance.debug('[ReadConfigService] 云端备份已保存到本地: $filePath');
      return filePath;
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 云端上传失败: $e');
      rethrow;
    }
  }

  /// 从云端下载（模拟实现）
  Future<String> _downloadFromCloud(String url) async {
    try {
      if (url.startsWith('/') || url.startsWith('file://')) {
        final filePath = url.replaceFirst('file://', '');
        final file = File(filePath);
        if (await file.exists()) {
          return await file.readAsString();
        }
        throw Exception('本地文件不存在: $filePath');
      }

      final response = await _dio.get<String>(url);
      if (response.statusCode == 200 && response.data != null) {
        return response.data!;
      }
      throw Exception('下载失败: ${response.statusCode}');
    } catch (e) {
      AppLogger.instance.error('[ReadConfigService] 云端下载失败: $e');
      rethrow;
    }
  }
}
