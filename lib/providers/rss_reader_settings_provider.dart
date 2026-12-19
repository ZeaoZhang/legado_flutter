import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/rss_reader_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// RSS 阅读设置 Provider
class RssReaderSettingsProvider extends ChangeNotifier {
  static const String _key = 'rss_reader_settings';

  RssReaderSettings _settings = const RssReaderSettings();

  RssReaderSettings get settings => _settings;

  /// 初始化：从 SharedPreferences 加载设置
  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_key);
      if (jsonString != null) {
        final json = jsonDecode(jsonString) as Map<String, dynamic>;
        _settings = RssReaderSettings.fromJson(json);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[RssReaderSettingsProvider] 读取设置失败: $e');
    }
  }

  /// 更新设置
  Future<void> updateSettings(RssReaderSettings newSettings) async {
    _settings = newSettings;
    notifyListeners();

    // 持久化
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = jsonEncode(_settings.toJson());
      await prefs.setString(_key, jsonString);
    } catch (e) {
      debugPrint('[RssReaderSettingsProvider] 保存设置失败: $e');
    }
  }

  /// 重置为默认值
  Future<void> reset() async {
    await updateSettings(const RssReaderSettings());
  }
}
