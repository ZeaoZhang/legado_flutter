import 'dart:convert';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:sqflite/sqflite.dart';

/// 配置仓储类
/// 管理应用配置数据（key-value存储）
class ConfigRepository extends BaseRepository {
  static const String tableName = 'config';

  ConfigRepository({super.databaseService});

  // ===== 通用配置方法 =====

  /// 获取配置值
  Future<String?> getValue(String key) async {
    final maps = await query(
      tableName,
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return maps.first['value'] as String?;
  }

  /// 获取配置值（带默认值）
  Future<String> getValueOrDefault(String key, String defaultValue) async {
    final value = await getValue(key);
    return value ?? defaultValue;
  }

  /// 设置配置值
  Future<void> setValue(String key, String value) async {
    await insert(tableName, {'key': key, 'value': value});
  }

  /// 删除配置
  Future<int> deleteConfig(String key) async {
    return await delete(tableName, where: 'key = ?', whereArgs: [key]);
  }

  /// 检查配置是否存在
  Future<bool> hasConfig(String key) async {
    return await exists(tableName, where: 'key = ?', whereArgs: [key]);
  }

  /// 获取所有配置
  Future<Map<String, String>> getAllConfigs() async {
    final maps = await query(tableName);
    final result = <String, String>{};

    for (final map in maps) {
      result[map['key'] as String] = map['value'] as String;
    }

    return result;
  }

  /// 批量设置配置
  Future<void> setConfigs(Map<String, String> configs) async {
    final dataList = configs.entries
        .map((e) => {'key': e.key, 'value': e.value})
        .toList();
    await insertBatch(tableName, dataList);
  }

  void queueBackupConfigs(Batch batch, Map<String, String> configs) {
    for (final entry in configs.entries) {
      batch.insert(tableName, {
        'key': entry.key,
        'value': entry.value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// 清空所有配置
  Future<int> clearAll() async {
    return await truncate(tableName);
  }

  // ===== JSON配置方法 =====

  /// 获取JSON配置
  Future<Map<String, dynamic>?> getJsonConfig(String key) async {
    final value = await getValue(key);
    if (value == null) return null;

    try {
      return jsonDecode(value) as Map<String, dynamic>;
    } catch (e) {
      return null;
    }
  }

  /// 设置JSON配置
  Future<void> setJsonConfig(String key, Map<String, dynamic> config) async {
    final value = jsonEncode(config);
    await setValue(key, value);
  }

  /// 获取JSON配置（带默认值）
  Future<Map<String, dynamic>> getJsonConfigOrDefault(
    String key,
    Map<String, dynamic> defaultValue,
  ) async {
    final config = await getJsonConfig(key);
    return config ?? defaultValue;
  }

  // ===== 布尔配置方法 =====

  /// 获取布尔配置
  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    final value = await getValue(key);
    if (value == null) return defaultValue;

    return value.toLowerCase() == 'true' || value == '1';
  }

  /// 设置布尔配置
  Future<void> setBool(String key, bool value) async {
    await setValue(key, value ? 'true' : 'false');
  }

  // ===== 整数配置方法 =====

  /// 获取整数配置
  Future<int?> getInt(String key) async {
    final value = await getValue(key);
    if (value == null) return null;

    return int.tryParse(value);
  }

  /// 获取整数配置（带默认值）
  Future<int> getIntOrDefault(String key, int defaultValue) async {
    final value = await getInt(key);
    return value ?? defaultValue;
  }

  /// 设置整数配置
  Future<void> setInt(String key, int value) async {
    await setValue(key, value.toString());
  }

  // ===== 浮点数配置方法 =====

  /// 获取浮点数配置
  Future<double?> getDouble(String key) async {
    final value = await getValue(key);
    if (value == null) return null;

    return double.tryParse(value);
  }

  /// 获取浮点数配置（带默认值）
  Future<double> getDoubleOrDefault(String key, double defaultValue) async {
    final value = await getDouble(key);
    return value ?? defaultValue;
  }

  /// 设置浮点数配置
  Future<void> setDouble(String key, double value) async {
    await setValue(key, value.toString());
  }

  // ===== 列表配置方法 =====

  /// 获取字符串列表配置
  Future<List<String>?> getStringList(String key) async {
    final value = await getValue(key);
    if (value == null) return null;

    try {
      final list = jsonDecode(value) as List<dynamic>;
      return list.map((e) => e.toString()).toList();
    } catch (e) {
      return null;
    }
  }

  /// 获取字符串列表配置（带默认值）
  Future<List<String>> getStringListOrDefault(
    String key,
    List<String> defaultValue,
  ) async {
    final value = await getStringList(key);
    return value ?? defaultValue;
  }

  /// 设置字符串列表配置
  Future<void> setStringList(String key, List<String> value) async {
    final encoded = jsonEncode(value);
    await setValue(key, encoded);
  }

  // ===== 常用应用配置键 =====

  static const String keyReadConfig = 'read_config';
  static const String keyReadBookConfig = 'read_book_config';
  static const String keyThemeConfig = 'theme_config';
  static const String keyWebDavConfig = 'webdav_config';
  static const String keyCustomizationConfig = 'customization_config';
  static const String keyLastBackupTime = 'last_backup_time';
  static const String keyAutoBackup = 'auto_backup';
  static const String keyBackupPath = 'backup_path';
  static const String keyLanguage = 'language';
  static const String keyFontSize = 'font_size';
  static const String keyLineSpacing = 'line_spacing';
  static const String keyParagraphSpacing = 'paragraph_spacing';
  static const String keyBrightness = 'brightness';
  static const String keyFollowSystem = 'follow_system';
  static const String keyImmersiveMode = 'immersive_mode';
  static const String keyPageAnimation = 'page_animation';
  static const String keyVolumeTurnPage = 'volume_turn_page';
  static const String keyClickTurnPage = 'click_turn_page';
  static const String keyAutoRefresh = 'auto_refresh';
  static const String keyRefreshInterval = 'refresh_interval';
  static const String keyDownloadThreadCount = 'download_thread_count';
  static const String keyPreDownloadChapterCount = 'pre_download_chapter_count';

  // ===== 便捷方法 =====

  /// 获取阅读配置
  Future<Map<String, dynamic>?> getReadConfig() async {
    return await getJsonConfig(keyReadConfig);
  }

  /// 保存阅读配置
  Future<void> saveReadConfig(Map<String, dynamic> config) async {
    await setJsonConfig(keyReadConfig, config);
  }

  /// 获取阅读书籍配置
  Future<Map<String, dynamic>?> getReadBookConfig() async {
    return await getJsonConfig(keyReadBookConfig);
  }

  /// 保存阅读书籍配置
  Future<void> saveReadBookConfig(Map<String, dynamic> config) async {
    await setJsonConfig(keyReadBookConfig, config);
  }

  /// 获取主题配置
  Future<Map<String, dynamic>?> getThemeConfig() async {
    return await getJsonConfig(keyThemeConfig);
  }

  /// 保存主题配置
  Future<void> saveThemeConfig(Map<String, dynamic> config) async {
    await setJsonConfig(keyThemeConfig, config);
  }

  /// 获取WebDAV配置
  Future<Map<String, dynamic>?> getWebDavConfig() async {
    return await getJsonConfig(keyWebDavConfig);
  }

  /// 保存WebDAV配置
  Future<void> saveWebDavConfig(Map<String, dynamic> config) async {
    await setJsonConfig(keyWebDavConfig, config);
  }

  /// 获取最后备份时间
  Future<int?> getLastBackupTime() async {
    return await getInt(keyLastBackupTime);
  }

  /// 设置最后备份时间
  Future<void> setLastBackupTime(int timestamp) async {
    await setInt(keyLastBackupTime, timestamp);
  }

  /// 是否启用自动备份
  Future<bool> isAutoBackupEnabled() async {
    return await getBool(keyAutoBackup, defaultValue: false);
  }

  /// 设置自动备份
  Future<void> setAutoBackup(bool enabled) async {
    await setBool(keyAutoBackup, enabled);
  }

  /// 获取备份路径
  Future<String?> getBackupPath() async {
    return await getValue(keyBackupPath);
  }

  /// 设置备份路径
  Future<void> setBackupPath(String path) async {
    await setValue(keyBackupPath, path);
  }

  /// 导出所有配置为JSON
  Future<Map<String, dynamic>> exportAllConfigs() async {
    final configs = await getAllConfigs();
    final result = <String, dynamic>{};

    for (final entry in configs.entries) {
      // 尝试解析JSON配置
      try {
        result[entry.key] = jsonDecode(entry.value);
      } catch (e) {
        // 如果不是JSON，直接存储字符串
        result[entry.key] = entry.value;
      }
    }

    return result;
  }

  /// 从JSON导入配置
  Future<void> importConfigs(Map<String, dynamic> configs) async {
    final dataList = <Map<String, dynamic>>[];

    for (final entry in configs.entries) {
      final value = entry.value is String
          ? entry.value as String
          : jsonEncode(entry.value);
      dataList.add({'key': entry.key, 'value': value});
    }

    await insertBatch(tableName, dataList);
  }

  /// 重置为默认配置
  Future<void> resetToDefaults() async {
    await clearAll();
    // 设置默认配置值
    await setBool(keyFollowSystem, true);
    await setInt(keyFontSize, 18);
    await setDouble(keyLineSpacing, 1.5);
    await setDouble(keyParagraphSpacing, 1.0);
    await setInt(keyPageAnimation, 0);
    await setBool(keyVolumeTurnPage, false);
    await setBool(keyClickTurnPage, true);
    await setBool(keyAutoRefresh, true);
    await setInt(keyRefreshInterval, 24);
    await setInt(keyDownloadThreadCount, 3);
    await setInt(keyPreDownloadChapterCount, 5);
  }
}
