import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/repositories/http_tts_repository.dart';
import 'package:legado_ios/repositories/dict_rule_repository.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Configuration export types
enum ConfigExportType {
  bookSources,
  replaceRules,
  readConfig,
  httpTTS,
  rssSources,
  dictRules,
  themes,
  full, // Export all configurations
}

/// Export configuration for settings
class ConfigExportConfig {
  final Set<ConfigExportType> types;
  final bool includeDisabled;
  final bool compressOutput;
  final String? password;
  final String outputPath;
  final String? customFileName;

  const ConfigExportConfig({
    required this.types,
    required this.outputPath,
    this.includeDisabled = false,
    this.compressOutput = true,
    this.password,
    this.customFileName,
  });
}

/// Configuration import result
class ConfigImportResult {
  final bool success;
  final String message;
  final Map<ConfigExportType, int> importCounts;
  final List<String> errors;
  final Duration? duration;

  const ConfigImportResult({
    required this.success,
    required this.message,
    this.importCounts = const {},
    this.errors = const [],
    this.duration,
  });

  int get totalImported =>
      importCounts.values.fold(0, (sum, count) => sum + count);
}

/// Configuration export service for app settings
class ConfigExportService extends ChangeNotifier {
  static ConfigExportService? _instance;

  final Map<String, StreamController<double>> _progressControllers = {};
  bool _isExporting = false;
  bool _isImporting = false;
  late final BookSourceRepository _bookSourceRepo;
  late final ReplaceRuleRepository _replaceRuleRepo;
  late final RssSourceRepository _rssSourceRepo;
  late final HttpTTSRepository _httpTTSRepo;
  late final DictRuleRepository _dictRuleRepo;
  late final ConfigRepository _configRepo;

  static ConfigExportService get instance {
    _instance ??= ConfigExportService._();
    return _instance!;
  }

  ConfigExportService._() {
    _bookSourceRepo = BookSourceRepository();
    _replaceRuleRepo = ReplaceRuleRepository.instance;
    _rssSourceRepo = RssSourceRepository.instance;
    _httpTTSRepo = HttpTTSRepository.instance;
    _dictRuleRepo = DictRuleRepository();
    _configRepo = ConfigRepository();
  }

  bool get isExporting => _isExporting;
  bool get isImporting => _isImporting;

  /// Export configurations based on config
  Future<String> exportConfigurations({
    required ConfigExportConfig config,
    Function(double progress, String status)? onProgress,
  }) async {
    if (_isExporting) {
      throw StateError('Export already in progress');
    }

    _isExporting = true;
    notifyListeners();

    try {
      onProgress?.call(0.1, '准备导出配置...');

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName =
          config.customFileName ??
          'legado_config_$timestamp.${config.compressOutput ? 'zip' : 'json'}';

      final outputFile = File(path.join(config.outputPath, fileName));
      await outputFile.parent.create(recursive: true);

      final exportPath = config.types.contains(ConfigExportType.full)
          ? await _exportFullConfiguration(outputFile, config, onProgress)
          : await _exportPartialConfiguration(outputFile, config, onProgress);

      await _recordBackupTime();
      return exportPath;
    } finally {
      _isExporting = false;
      notifyListeners();
    }
  }

  /// Import configurations from file
  Future<ConfigImportResult> importConfigurations(
    String filePath, {
    bool overwriteExisting = false,
    String? password,
    Function(double progress, String status)? onProgress,
  }) async {
    if (_isImporting) {
      throw StateError('Import already in progress');
    }

    _isImporting = true;
    notifyListeners();

    final stopwatch = Stopwatch()..start();

    try {
      onProgress?.call(0.1, '读取配置文件...');

      final file = File(filePath);
      if (!await file.exists()) {
        return ConfigImportResult(
          success: false,
          message: '配置文件不存在',
          duration: stopwatch.elapsed,
        );
      }

      final isZip = filePath.toLowerCase().endsWith('.zip');

      if (isZip) {
        return await _importFromZip(
          file,
          overwriteExisting,
          password,
          onProgress,
          stopwatch,
        );
      } else {
        return await _importFromJson(
          file,
          overwriteExisting,
          onProgress,
          stopwatch,
        );
      }
    } catch (e) {
      return ConfigImportResult(
        success: false,
        message: '导入失败: ${e.toString()}',
        duration: stopwatch.elapsed,
      );
    } finally {
      _isImporting = false;
      notifyListeners();
    }
  }

  /// Export all configurations
  Future<String> _exportFullConfiguration(
    File outputFile,
    ConfigExportConfig config,
    Function(double progress, String status)? onProgress,
  ) async {
    final exportData = <String, dynamic>{};
    double currentProgress = 0.2;

    // Export book sources
    onProgress?.call(currentProgress, '导出书源...');
    exportData['bookSources'] = await _exportBookSources(
      config.includeDisabled,
    );
    currentProgress += 0.15;

    // Export replace rules
    onProgress?.call(currentProgress, '导出替换规则...');
    exportData['replaceRules'] = await _exportReplaceRules(
      config.includeDisabled,
    );
    currentProgress += 0.1;

    // Export read config
    onProgress?.call(currentProgress, '导出阅读配置...');
    exportData['readConfig'] = await _exportReadConfig();
    currentProgress += 0.1;

    // Export HTTP TTS
    onProgress?.call(currentProgress, '导出TTS配置...');
    exportData['httpTTS'] = await _exportHttpTTS(config.includeDisabled);
    currentProgress += 0.1;

    // Export RSS sources
    onProgress?.call(currentProgress, '导出RSS源...');
    exportData['rssSources'] = await _exportRssSources(config.includeDisabled);
    currentProgress += 0.1;

    // Export dict rules
    onProgress?.call(currentProgress, '导出词典规则...');
    exportData['dictRules'] = await _exportDictRules(config.includeDisabled);
    currentProgress += 0.1;

    // Export themes
    onProgress?.call(currentProgress, '导出主题...');
    exportData['themes'] = await _exportThemes();
    currentProgress += 0.05;

    final packageInfo = await PackageInfo.fromPlatform();

    // Add metadata
    exportData['metadata'] = {
      'version': '1.0',
      'exportTime': DateTime.now().toIso8601String(),
      'appVersion': packageInfo.version,
      'platform': 'iOS',
    };

    onProgress?.call(0.9, '保存配置文件...');

    if (config.compressOutput) {
      await _saveAsZip(outputFile, exportData, config.password);
    } else {
      await _saveAsJson(outputFile, exportData);
    }

    onProgress?.call(1.0, '导出完成');
    return outputFile.path;
  }

  /// Export partial configurations
  Future<String> _exportPartialConfiguration(
    File outputFile,
    ConfigExportConfig config,
    Function(double progress, String status)? onProgress,
  ) async {
    final exportData = <String, dynamic>{};
    final totalTypes = config.types.length;
    int currentType = 0;

    for (final type in config.types) {
      final progress = 0.2 + (currentType / totalTypes) * 0.7;

      switch (type) {
        case ConfigExportType.bookSources:
          onProgress?.call(progress, '导出书源...');
          exportData['bookSources'] = await _exportBookSources(
            config.includeDisabled,
          );
          break;
        case ConfigExportType.replaceRules:
          onProgress?.call(progress, '导出替换规则...');
          exportData['replaceRules'] = await _exportReplaceRules(
            config.includeDisabled,
          );
          break;
        case ConfigExportType.readConfig:
          onProgress?.call(progress, '导出阅读配置...');
          exportData['readConfig'] = await _exportReadConfig();
          break;
        case ConfigExportType.httpTTS:
          onProgress?.call(progress, '导出TTS配置...');
          exportData['httpTTS'] = await _exportHttpTTS(config.includeDisabled);
          break;
        case ConfigExportType.rssSources:
          onProgress?.call(progress, '导出RSS源...');
          exportData['rssSources'] = await _exportRssSources(
            config.includeDisabled,
          );
          break;
        case ConfigExportType.dictRules:
          onProgress?.call(progress, '导出词典规则...');
          exportData['dictRules'] = await _exportDictRules(
            config.includeDisabled,
          );
          break;
        case ConfigExportType.themes:
          onProgress?.call(progress, '导出主题...');
          exportData['themes'] = await _exportThemes();
          break;
        case ConfigExportType.full:
          // This case is handled separately
          break;
      }
      currentType++;
    }

    final packageInfo = await PackageInfo.fromPlatform();

    // Add metadata
    exportData['metadata'] = {
      'version': '1.0',
      'exportTime': DateTime.now().toIso8601String(),
      'types': config.types.map((t) => t.name).toList(),
      'appVersion': packageInfo.version,
      'platform': 'iOS',
    };

    onProgress?.call(0.9, '保存配置文件...');

    if (config.compressOutput) {
      await _saveAsZip(outputFile, exportData, config.password);
    } else {
      await _saveAsJson(outputFile, exportData);
    }

    onProgress?.call(1.0, '导出完成');
    return outputFile.path;
  }

  /// Import from ZIP file
  Future<ConfigImportResult> _importFromZip(
    File file,
    bool overwriteExisting,
    String? password,
    Function(double progress, String status)? onProgress,
    Stopwatch stopwatch,
  ) async {
    try {
      onProgress?.call(0.2, '解压配置文件...');

      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      // Find the main config file
      ArchiveFile? configFile;
      for (final file in archive) {
        if (file.name == 'config.json') {
          configFile = file;
          break;
        }
      }

      if (configFile == null) {
        return ConfigImportResult(
          success: false,
          message: '压缩包中未找到配置文件',
          duration: stopwatch.elapsed,
        );
      }

      onProgress?.call(0.4, '解析配置数据...');

      final configContent = utf8.decode(configFile.content as List<int>);
      final configData = jsonDecode(configContent) as Map<String, dynamic>;

      return await _processImportData(
        configData,
        overwriteExisting,
        onProgress,
        stopwatch,
      );
    } catch (e) {
      return ConfigImportResult(
        success: false,
        message: '解压失败: ${e.toString()}',
        duration: stopwatch.elapsed,
      );
    }
  }

  /// Import from JSON file
  Future<ConfigImportResult> _importFromJson(
    File file,
    bool overwriteExisting,
    Function(double progress, String status)? onProgress,
    Stopwatch stopwatch,
  ) async {
    try {
      onProgress?.call(0.3, '解析配置数据...');

      final content = await file.readAsString();
      final configData = jsonDecode(content) as Map<String, dynamic>;

      return await _processImportData(
        configData,
        overwriteExisting,
        onProgress,
        stopwatch,
      );
    } catch (e) {
      return ConfigImportResult(
        success: false,
        message: '解析失败: ${e.toString()}',
        duration: stopwatch.elapsed,
      );
    }
  }

  /// Process import data
  Future<ConfigImportResult> _processImportData(
    Map<String, dynamic> configData,
    bool overwriteExisting,
    Function(double progress, String status)? onProgress,
    Stopwatch stopwatch,
  ) async {
    final importCounts = <ConfigExportType, int>{};
    final errors = <String>[];
    double currentProgress = 0.5;

    try {
      // Import book sources
      if (configData.containsKey('bookSources')) {
        onProgress?.call(currentProgress, '导入书源...');
        final count = await _importBookSources(
          configData['bookSources'],
          overwriteExisting,
        );
        importCounts[ConfigExportType.bookSources] = count;
        currentProgress += 0.1;
      }

      // Import replace rules
      if (configData.containsKey('replaceRules')) {
        onProgress?.call(currentProgress, '导入替换规则...');
        final count = await _importReplaceRules(
          configData['replaceRules'],
          overwriteExisting,
        );
        importCounts[ConfigExportType.replaceRules] = count;
        currentProgress += 0.1;
      }

      // Import read config
      if (configData.containsKey('readConfig')) {
        onProgress?.call(currentProgress, '导入阅读配置...');
        await _importReadConfig(configData['readConfig']);
        importCounts[ConfigExportType.readConfig] = 1;
        currentProgress += 0.1;
      }

      // Import HTTP TTS
      if (configData.containsKey('httpTTS')) {
        onProgress?.call(currentProgress, '导入TTS配置...');
        final count = await _importHttpTTS(
          configData['httpTTS'],
          overwriteExisting,
        );
        importCounts[ConfigExportType.httpTTS] = count;
        currentProgress += 0.1;
      }

      // Import RSS sources
      if (configData.containsKey('rssSources')) {
        onProgress?.call(currentProgress, '导入RSS源...');
        final count = await _importRssSources(
          configData['rssSources'],
          overwriteExisting,
        );
        importCounts[ConfigExportType.rssSources] = count;
        currentProgress += 0.05;
      }

      // Import dict rules
      if (configData.containsKey('dictRules')) {
        onProgress?.call(currentProgress, '导入词典规则...');
        final count = await _importDictRules(
          configData['dictRules'],
          overwriteExisting,
        );
        importCounts[ConfigExportType.dictRules] = count;
        currentProgress += 0.05;
      }

      // Import themes
      if (configData.containsKey('themes')) {
        onProgress?.call(currentProgress, '导入主题...');
        final count = await _importThemes(
          configData['themes'],
          overwriteExisting,
        );
        importCounts[ConfigExportType.themes] = count;
      }

      onProgress?.call(1.0, '导入完成');

      final totalImported = importCounts.values.fold(
        0,
        (sum, count) => sum + count,
      );

      return ConfigImportResult(
        success: true,
        message: '成功导入 $totalImported 项配置',
        importCounts: importCounts,
        errors: errors,
        duration: stopwatch.elapsed,
      );
    } catch (e) {
      return ConfigImportResult(
        success: false,
        message: '导入过程中发生错误: ${e.toString()}',
        importCounts: importCounts,
        errors: errors,
        duration: stopwatch.elapsed,
      );
    }
  }

  /// Export methods for different data types
  Future<List<Map<String, dynamic>>> _exportBookSources(
    bool includeDisabled,
  ) async {
    try {
      final sources = includeDisabled
          ? await _bookSourceRepo.getAllBookSources()
          : await _bookSourceRepo.getEnabledBookSources();
      return sources.map((source) => source.toJson()).toList();
    } catch (e) {
      AppLogger.instance.error('导出书源失败', e);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _exportReplaceRules(
    bool includeDisabled,
  ) async {
    try {
      final rules = includeDisabled
          ? await _replaceRuleRepo.getAllRules()
          : await _replaceRuleRepo.getEnabledRules();
      return rules.map((rule) => rule.toJson()).toList();
    } catch (e) {
      AppLogger.instance.error('导出替换规则失败', e);
      return [];
    }
  }

  Future<Map<String, dynamic>> _exportReadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where(
        (key) => key.startsWith('read_config_') || key.startsWith('reading_'),
      );
      final config = <String, dynamic>{};
      for (final key in keys) {
        final value = prefs.get(key);
        if (value != null) {
          config[key] = value;
        }
      }
      return config;
    } catch (e) {
      AppLogger.instance.error('导出阅读配置失败', e);
      return {};
    }
  }

  Future<List<Map<String, dynamic>>> _exportHttpTTS(
    bool includeDisabled,
  ) async {
    try {
      final configs = includeDisabled
          ? await _httpTTSRepo.getAllConfigs()
          : await _httpTTSRepo.getEnabledConfigs();
      return configs.map((config) => config.toJson()).toList();
    } catch (e) {
      AppLogger.instance.error('导出TTS配置失败', e);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _exportRssSources(
    bool includeDisabled,
  ) async {
    try {
      final sources = includeDisabled
          ? await _rssSourceRepo.getAllSources()
          : await _rssSourceRepo.getEnabledSources();
      return sources.map((source) => source.toJson()).toList();
    } catch (e) {
      AppLogger.instance.error('导出RSS源失败', e);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _exportDictRules(
    bool includeDisabled,
  ) async {
    try {
      final rules = includeDisabled
          ? await _dictRuleRepo.getAllDictRules()
          : await _dictRuleRepo.getEnabledDictRules();
      return rules.map((rule) => rule.toJson()).toList();
    } catch (e) {
      AppLogger.instance.error('导出词典规则失败', e);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _exportThemes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final themesJson = prefs.getString('custom_themes');
      if (themesJson != null && themesJson.isNotEmpty) {
        final List<dynamic> themes = jsonDecode(themesJson);
        return themes
            .whereType<Map<String, dynamic>>()
            .map((theme) => Map<String, dynamic>.from(theme))
            .toList();
      }
      return [];
    } catch (e) {
      AppLogger.instance.error('导出主题失败', e);
      return [];
    }
  }

  /// Import methods for different data types
  Future<int> _importBookSources(dynamic data, bool overwriteExisting) async {
    if (data is! List) return 0;

    // 收集需要导入的书源（批量导入，只触发一次变更通知）
    final sourcesToImport = <BookSource>[];
    for (final item in data) {
      try {
        if (item is Map<String, dynamic>) {
          final source = BookSource.fromJson(item);
          if (overwriteExisting) {
            sourcesToImport.add(source);
          } else {
            final exists = await _bookSourceRepo.bookSourceExists(
              source.bookSourceUrl,
            );
            if (!exists) {
              sourcesToImport.add(source);
            }
          }
        }
      } catch (e) {
        AppLogger.instance.debug('解析书源失败: $e');
      }
    }

    if (sourcesToImport.isEmpty) return 0;

    try {
      await _bookSourceRepo.insertOrUpdateBookSources(sourcesToImport);
      return sourcesToImport.length;
    } catch (e) {
      // 批量导入失败，回退到单个导入
      AppLogger.instance.debug('批量导入书源失败，尝试逐个导入: $e');
      int count = 0;
      for (final source in sourcesToImport) {
        try {
          await _bookSourceRepo.insertOrUpdateBookSource(source);
          count++;
        } catch (e) {
          AppLogger.instance.debug('导入书源失败: ${source.bookSourceName}');
        }
      }
      return count;
    }
  }

  Future<int> _importReplaceRules(dynamic data, bool overwriteExisting) async {
    if (data is! List) return 0;

    // 收集需要导入的替换规则（批量导入提高性能）
    final rulesToImport = <ReplaceRule>[];
    for (final item in data) {
      try {
        if (item is Map<String, dynamic>) {
          final rule = ReplaceRule.fromJson(item);
          if (overwriteExisting) {
            rulesToImport.add(rule);
          } else {
            final exists = await _replaceRuleRepo.ruleExists(rule.id);
            if (!exists) {
              rulesToImport.add(rule);
            }
          }
        }
      } catch (e) {
        AppLogger.instance.debug('解析替换规则失败: $e');
      }
    }

    if (rulesToImport.isEmpty) return 0;

    try {
      await _replaceRuleRepo.insertOrUpdateRules(rulesToImport);
      return rulesToImport.length;
    } catch (e) {
      // 批量导入失败，回退到单个导入
      AppLogger.instance.debug('批量导入替换规则失败，尝试逐个导入: $e');
      int count = 0;
      for (final rule in rulesToImport) {
        try {
          await _replaceRuleRepo.insertOrUpdateRule(rule);
          count++;
        } catch (e) {
          AppLogger.instance.debug('导入替换规则失败: ${rule.name}');
        }
      }
      return count;
    }
  }

  Future<void> _importReadConfig(dynamic data) async {
    if (data is! Map<String, dynamic>) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in data.entries) {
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
    } catch (e) {
      AppLogger.instance.debug('导入阅读配置失败: $e');
    }
  }

  Future<int> _importHttpTTS(dynamic data, bool overwriteExisting) async {
    if (data is! List) return 0;
    int count = 0;
    for (final item in data) {
      try {
        if (item is Map<String, dynamic>) {
          final config = HttpTTS.fromJson(item);
          final exists = await _httpTTSRepo.configExists(config.id);
          if (overwriteExisting || !exists) {
            await _httpTTSRepo.insertOrUpdate(config);
            count++;
          }
        }
      } catch (e) {
        AppLogger.instance.debug('导入TTS配置失败: $e');
      }
    }
    return count;
  }

  Future<int> _importRssSources(dynamic data, bool overwriteExisting) async {
    if (data is! List) return 0;
    int count = 0;
    for (final item in data) {
      try {
        if (item is Map<String, dynamic>) {
          final source = RssSource.fromJson(item);
          final exists = await _rssSourceRepo.sourceExists(source.sourceUrl);
          if (overwriteExisting || !exists) {
            await _rssSourceRepo.insertOrUpdate(source);
            count++;
          }
        }
      } catch (e) {
        AppLogger.instance.debug('导入RSS源失败: $e');
      }
    }
    return count;
  }

  Future<int> _importDictRules(dynamic data, bool overwriteExisting) async {
    if (data is! List) return 0;
    int count = 0;
    for (final item in data) {
      try {
        if (item is Map<String, dynamic>) {
          final rule = DictRule.fromJson(item);
          final exists = await _dictRuleRepo.dictRuleExists(rule.name);
          if (overwriteExisting || !exists) {
            await _dictRuleRepo.insertOrUpdateDictRule(rule);
            count++;
          }
        }
      } catch (e) {
        AppLogger.instance.debug('导入词典规则失败: $e');
      }
    }
    return count;
  }

  Future<int> _importThemes(dynamic data, bool overwriteExisting) async {
    if (data is! List) return 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (overwriteExisting) {
        await prefs.setString('custom_themes', jsonEncode(data));
        return data.length;
      } else {
        final existingJson = prefs.getString('custom_themes');
        List<dynamic> existingThemes = [];
        if (existingJson != null && existingJson.isNotEmpty) {
          existingThemes = jsonDecode(existingJson);
        }
        final existingNames = existingThemes
            .whereType<Map<String, dynamic>>()
            .map((theme) => theme['name'] as String?)
            .whereType<String>()
            .toSet();
        int added = 0;
        for (final theme in data) {
          if (theme is Map<String, dynamic>) {
            final name = theme['name'] as String?;
            if (name != null && !existingNames.contains(name)) {
              existingThemes.add(theme);
              existingNames.add(name);
              added++;
            }
          }
        }
        await prefs.setString('custom_themes', jsonEncode(existingThemes));
        return added;
      }
    } catch (e) {
      AppLogger.instance.debug('导入主题失败: $e');
      return 0;
    }
  }

  Future<void> _recordBackupTime() async {
    try {
      await _configRepo.setValue(
        ConfigRepository.keyLastBackupTime,
        DateTime.now().toIso8601String(),
      );
    } catch (e) {
      AppLogger.instance.debug('记录备份时间失败: $e');
    }
  }

  /// Save as ZIP file
  Future<void> _saveAsZip(
    File file,
    Map<String, dynamic> data,
    String? password,
  ) async {
    final archive = Archive();

    final jsonContent = const JsonEncoder.withIndent('  ').convert(data);
    final jsonFile = ArchiveFile(
      'config.json',
      jsonContent.length,
      utf8.encode(jsonContent),
    );
    archive.addFile(jsonFile);

    // 密码保护功能: archive 包不支持密码加密，如需此功能需使用其他加密库

    final zipEncoder = ZipEncoder();
    final zipData = zipEncoder.encode(archive);
    await file.writeAsBytes(zipData!);
  }

  /// Save as JSON file
  Future<void> _saveAsJson(File file, Map<String, dynamic> data) async {
    final jsonContent = const JsonEncoder.withIndent('  ').convert(data);
    await file.writeAsString(jsonContent);
  }

  /// Share exported configuration
  Future<void> shareConfiguration(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await ShareHelper.shareFile(filePath, text: '分享 Legado 配置文件');
    }
  }

  /// Get default export path
  Future<String> getDefaultExportPath() async {
    final directory = await getApplicationDocumentsDirectory();
    final exportDir = Directory(path.join(directory.path, 'legado_exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    return exportDir.path;
  }

  @override
  void dispose() {
    for (final controller in _progressControllers.values) {
      controller.close();
    }
    _progressControllers.clear();
    super.dispose();
  }
}

/// Utility functions for configuration export
class ConfigExportUtils {
  /// Get configuration type display name
  static String getConfigTypeName(ConfigExportType type) {
    switch (type) {
      case ConfigExportType.bookSources:
        return '书源';
      case ConfigExportType.replaceRules:
        return '替换规则';
      case ConfigExportType.readConfig:
        return '阅读配置';
      case ConfigExportType.httpTTS:
        return 'TTS配置';
      case ConfigExportType.rssSources:
        return 'RSS源';
      case ConfigExportType.dictRules:
        return '词典规则';
      case ConfigExportType.themes:
        return '主题';
      case ConfigExportType.full:
        return '完整配置';
    }
  }

  /// Get available export types
  static List<ConfigExportType> getAvailableTypes() {
    return ConfigExportType.values;
  }

  /// Generate share URL for configuration
  static String generateShareUrl(Map<String, dynamic> config) {
    final encodedConfig = base64Encode(utf8.encode(jsonEncode(config)));
    return 'legado://import/config?data=$encodedConfig';
  }

  /// Parse share URL
  static Map<String, dynamic>? parseShareUrl(String url) {
    try {
      final uri = Uri.parse(url);
      if (uri.scheme == 'legado' &&
          uri.host == 'import' &&
          uri.pathSegments.contains('config')) {
        final data = uri.queryParameters['data'];
        if (data != null) {
          final decodedData = utf8.decode(base64Decode(data));
          return jsonDecode(decodedData) as Map<String, dynamic>;
        }
      }
    } catch (e) {
      AppLogger.instance.debug('Error parsing share URL: $e');
    }
    return null;
  }
}
