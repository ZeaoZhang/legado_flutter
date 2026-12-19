import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 辅助功能服务
///
/// 管理无障碍功能设置
class AccessibilityService extends ChangeNotifier {
  static final AccessibilityService _instance =
      AccessibilityService._internal();
  factory AccessibilityService() => _instance;
  AccessibilityService._internal();

  SharedPreferences? _prefs;

  /// 是否启用 VoiceOver 支持
  bool _enableVoiceOver = true;
  bool get enableVoiceOver => _enableVoiceOver;

  /// 是否启用高对比度模式
  bool _enableHighContrast = false;
  bool get enableHighContrast => _enableHighContrast;

  /// 是否减弱动画
  bool _reduceAnimations = false;
  bool get reduceAnimations => _reduceAnimations;

  /// 动态字体缩放倍数（1.0 = 正常）
  double _textScaleFactor = 1.0;
  double get textScaleFactor => _textScaleFactor;

  /// 初始化
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    await _loadSettings();
  }

  /// 加载设置
  Future<void> _loadSettings() async {
    if (_prefs == null) return;

    _enableVoiceOver = _prefs!.getBool('accessibility_voice_over') ?? true;
    _enableHighContrast =
        _prefs!.getBool('accessibility_high_contrast') ?? false;
    _reduceAnimations =
        _prefs!.getBool('accessibility_reduce_animations') ?? false;
    _textScaleFactor = _prefs!.getDouble('accessibility_text_scale') ?? 1.0;

    notifyListeners();
  }

  /// 设置 VoiceOver 支持
  Future<void> setEnableVoiceOver(bool enable) async {
    _enableVoiceOver = enable;
    await _prefs?.setBool('accessibility_voice_over', enable);
    notifyListeners();
  }

  /// 设置高对比度模式
  Future<void> setEnableHighContrast(bool enable) async {
    _enableHighContrast = enable;
    await _prefs?.setBool('accessibility_high_contrast', enable);
    notifyListeners();
  }

  /// 设置减弱动画
  Future<void> setReduceAnimations(bool reduce) async {
    _reduceAnimations = reduce;
    await _prefs?.setBool('accessibility_reduce_animations', reduce);
    notifyListeners();
  }

  /// 设置文本缩放
  Future<void> setTextScaleFactor(double factor) async {
    _textScaleFactor = factor.clamp(0.8, 2.0);
    await _prefs?.setDouble('accessibility_text_scale', _textScaleFactor);
    notifyListeners();
  }

  /// 获取动画时长（考虑减弱动画设置）
  Duration getAnimationDuration(Duration baseDuration) {
    if (_reduceAnimations) {
      return Duration(milliseconds: baseDuration.inMilliseconds ~/ 2);
    }
    return baseDuration;
  }

  /// 根据系统设置更新
  void updateFromMediaQuery(BuildContext context) {
    final MediaQueryData mediaQuery = MediaQuery.of(context);

    // 更新文本缩放
    final systemTextScale = mediaQuery.textScaler.scale(1.0);
    if (systemTextScale != _textScaleFactor) {
      setTextScaleFactor(systemTextScale);
    }

    // 更新减弱动画
    if (mediaQuery.disableAnimations != _reduceAnimations) {
      setReduceAnimations(mediaQuery.disableAnimations);
    }
  }
}
