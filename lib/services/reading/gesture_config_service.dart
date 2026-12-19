import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/reading/gesture_config.dart';

/// 手势配置服务
///
/// 管理手势配置的加载、保存和更新
class GestureConfigService extends ChangeNotifier {
  /// SharedPreferences 键
  static const String _keyGestureConfig = 'gesture_config';
  static const String _keyLongPressConfig = 'long_press_config';

  /// 当前手势配置（点击）
  GestureConfig _tapConfig = GestureConfig.defaultConfig();
  GestureConfig get tapConfig => _tapConfig;

  /// 长按手势配置
  GestureConfig _longPressConfig = GestureConfig.defaultConfig();
  GestureConfig get longPressConfig => _longPressConfig;

  /// SharedPreferences 实例
  SharedPreferences? _prefs;

  /// 初始化服务
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    await loadConfigs();
  }

  /// 加载配置
  Future<void> loadConfigs() async {
    if (_prefs == null) {
      await initialize();
    }

    try {
      // 加载点击配置
      final tapJsonStr = _prefs?.getString(_keyGestureConfig);
      if (tapJsonStr != null) {
        final tapJson = json.decode(tapJsonStr) as Map<String, dynamic>;
        _tapConfig = GestureConfig.fromJson(tapJson);
      } else {
        _tapConfig = GestureConfig.defaultConfig();
      }

      // 加载长按配置
      final longPressJsonStr = _prefs?.getString(_keyLongPressConfig);
      if (longPressJsonStr != null) {
        final longPressJson =
            json.decode(longPressJsonStr) as Map<String, dynamic>;
        _longPressConfig = GestureConfig.fromJson(longPressJson);
      } else {
        // 长按默认配置：中心区域显示选择菜单
        _longPressConfig = const GestureConfig(
          areaActionMap: {
            ClickArea.topLeft: ClickAction.none,
            ClickArea.topCenter: ClickAction.none,
            ClickArea.topRight: ClickAction.none,
            ClickArea.middleLeft: ClickAction.none,
            ClickArea.middleCenter: ClickAction.none, // 长按由文本选择处理
            ClickArea.middleRight: ClickAction.none,
            ClickArea.bottomLeft: ClickAction.none,
            ClickArea.bottomCenter: ClickAction.none,
            ClickArea.bottomRight: ClickAction.none,
          },
        );
      }

      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('加载手势配置失败: $e');
      _tapConfig = GestureConfig.defaultConfig();
      _longPressConfig = GestureConfig.defaultConfig();
    }
  }

  /// 保存点击配置
  Future<void> saveTapConfig(GestureConfig config) async {
    _tapConfig = config;

    try {
      final jsonStr = json.encode(_tapConfig.toJson());
      await _prefs?.setString(_keyGestureConfig, jsonStr);
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('保存点击手势配置失败: $e');
    }
  }

  /// 保存长按配置
  Future<void> saveLongPressConfig(GestureConfig config) async {
    _longPressConfig = config;

    try {
      final jsonStr = json.encode(_longPressConfig.toJson());
      await _prefs?.setString(_keyLongPressConfig, jsonStr);
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('保存长按手势配置失败: $e');
    }
  }

  /// 更新指定区域的点击动作
  Future<void> updateTapAction(ClickArea area, ClickAction action) async {
    final newMap = Map<ClickArea, ClickAction>.from(_tapConfig.areaActionMap);
    newMap[area] = action;

    await saveTapConfig(GestureConfig(areaActionMap: newMap));
  }

  /// 更新指定区域的长按动作
  Future<void> updateLongPressAction(ClickArea area, ClickAction action) async {
    final newMap = Map<ClickArea, ClickAction>.from(
      _longPressConfig.areaActionMap,
    );
    newMap[area] = action;

    await saveLongPressConfig(GestureConfig(areaActionMap: newMap));
  }

  /// 重置为默认配置
  Future<void> resetToDefault() async {
    await saveTapConfig(GestureConfig.defaultConfig());

    // 长按默认配置
    await saveLongPressConfig(
      const GestureConfig(
        areaActionMap: {
          ClickArea.topLeft: ClickAction.none,
          ClickArea.topCenter: ClickAction.none,
          ClickArea.topRight: ClickAction.none,
          ClickArea.middleLeft: ClickAction.none,
          ClickArea.middleCenter: ClickAction.none,
          ClickArea.middleRight: ClickAction.none,
          ClickArea.bottomLeft: ClickAction.none,
          ClickArea.bottomCenter: ClickAction.none,
          ClickArea.bottomRight: ClickAction.none,
        },
      ),
    );
  }

  /// 导出配置为 JSON
  Map<String, dynamic> exportConfig() {
    return {
      'tap': _tapConfig.toJson(),
      'long_press': _longPressConfig.toJson(),
    };
  }

  /// 从 JSON 导入配置
  Future<void> importConfig(Map<String, dynamic> json) async {
    try {
      if (json.containsKey('tap')) {
        final tapConfig = GestureConfig.fromJson(
          json['tap'] as Map<String, dynamic>,
        );
        await saveTapConfig(tapConfig);
      }

      if (json.containsKey('long_press')) {
        final longPressConfig = GestureConfig.fromJson(
          json['long_press'] as Map<String, dynamic>,
        );
        await saveLongPressConfig(longPressConfig);
      }
    } catch (e) {
      AppLogger.instance.debug('导入手势配置失败: $e');
    }
  }
}
