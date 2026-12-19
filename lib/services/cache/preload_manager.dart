import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/preload_task.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 预加载管理器
/// 统一管理预加载配置、服务和任务
class PreloadManager {
  static PreloadManager? _instance;
  final PreloadService _preloadService;

  factory PreloadManager({
    required ChapterRepository chapterRepository,
    required BookRepository bookRepository,
    required ChapterCacheService chapterCacheService,
    required Battery battery,
    required Connectivity connectivity,
  }) {
    _instance ??= PreloadManager._internal(
      chapterRepository: chapterRepository,
      bookRepository: bookRepository,
      chapterCacheService: chapterCacheService,
      battery: battery,
      connectivity: connectivity,
    );
    return _instance!;
  }

  static void resetForTest() {
    _instance?.dispose();
    _instance = null;
  }

  PreloadManager._internal({
    required ChapterRepository chapterRepository,
    required BookRepository bookRepository,
    required ChapterCacheService chapterCacheService,
    required Battery battery,
    required Connectivity connectivity,
  }) : _preloadService = PreloadService(
         chapterRepository: chapterRepository,
         bookRepository: bookRepository,
         chapterCacheService: chapterCacheService,
         battery: battery,
         connectivity: connectivity,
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

  // 是否已初始化
  bool _initialized = false;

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

  /// 初始化
  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    // 加载配置
    final PreloadConfig config = await loadConfig();
    _preloadService.updateConfig(config);

    // 如果启用，启动服务
    if (config.enabled) {
      await _preloadService.start();
    }

    _initialized = true;
  }

  /// 加载配置
  Future<PreloadConfig> loadConfig() async {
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
  Future<bool> saveConfig(PreloadConfig config) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_configKey, encodeConfigForStorage(config));

      // 更新服务配置
      _preloadService.updateConfig(config);

      // 根据配置启动或停止服务
      if (config.enabled) {
        await _preloadService.start();
      } else {
        _preloadService.stop();
      }

      return true;
    } catch (e) {
      AppLogger.instance.debug('[PreloadManager] 保存预加载配置失败: $e');
      return false;
    }
  }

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
    if (!_initialized) {
      await initialize();
    }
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

  /// 启动预加载服务
  Future<void> start() async {
    await _preloadService.start();
  }

  /// 停止预加载服务
  void stop() {
    _preloadService.stop();
  }

  /// 清理资源
  void dispose() {
    _preloadService.dispose();
  }
}
