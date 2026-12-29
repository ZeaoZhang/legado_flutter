import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/preload_task.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:synchronized/synchronized.dart';

/// 预加载管理器
/// 统一管理预加载配置、服务和任务
class PreloadManager {
  final PreloadService _preloadService;
  final _writes = Lock();

  PreloadManager({
    required ChapterRepository chapterRepository,
    required BookSourceRepository bookSourceRepository,
    required ChapterCacheService chapterCacheService,
    required Battery battery,
    required Connectivity connectivity,
  }) : _preloadService = PreloadService(
         chapterRepository: chapterRepository,
         bookSourceRepository: bookSourceRepository,
         chapterCacheService: chapterCacheService,
         battery: battery,
         connectivity: connectivity,
         loadConfig: readStoredConfig,
       );

  /// Get preload service instance
  PreloadService get preloadService => _preloadService;

  /// Task update stream passthrough
  Stream<PreloadTask> get taskUpdates => _preloadService.taskUpdates;

  /// Statistics update stream passthrough
  Stream<PreloadStatistics> get statisticsUpdates =>
      _preloadService.statisticsUpdates;

  // 配置键
  static const String _configKey = 'preload_config';

  static String encodeConfigForStorage(PreloadConfig config) {
    return jsonEncode(config.toJson());
  }

  static PreloadConfig decodeConfigFromStorage(String configJson) {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) {
      throw const FormatException('preload_config must be a JSON object');
    }
    return PreloadConfig.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<void> initialize() => _preloadService.initialize();

  // Background downloads may start without a reader or settings widget.
  static Future<PreloadConfig> readStoredConfig() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? configJson = prefs.getString(_configKey);

      if (configJson != null) {
        return decodeConfigFromStorage(configJson);
      }
    } catch (e) {
      AppLogger.instance.debug('[PreloadManager] 加载预加载配置失败: $e');
    }

    return const PreloadConfig();
  }

  /// 保存配置
  Future<bool> saveConfig(PreloadConfig config) =>
      _writes.synchronized(() async {
        try {
          await initialize();
          final prefs = await SharedPreferences.getInstance();
          final result = await SettingsService(
            prefs,
          ).savePreferences({_configKey: encodeConfigForStorage(config)});
          if (result != SettingsSaveResult.saved) return false;
          _preloadService.updateConfig(config);
          return true;
        } catch (e) {
          AppLogger.instance.debug('[PreloadManager] 保存预加载配置失败: $e');
          return false;
        }
      });

  /// 获取当前配置
  PreloadConfig getConfig() {
    return _preloadService.config;
  }

  /// 更新配置
  Future<bool> updateConfig(PreloadConfig config) async {
    return await saveConfig(config);
  }

  /// 触发预加载
  Future<void> triggerPreload(Book book, int currentChapterIndex) async {
    await _preloadService.triggerPreload(book, currentChapterIndex);
  }

  /// 更新阅读速度
  void updateReadingSpeed(int charsRead, int durationMs) {
    _preloadService.updateReadingSpeed(charsRead, durationMs);
  }

  /// 取消书籍的所有预加载任务
  void cancelBookTasks(String bookUrl) {
    _preloadService.cancelBookTasks(bookUrl);
  }

  /// 清理资源
  void dispose() {
    _preloadService.dispose();
  }
}
