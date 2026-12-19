import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'package:legado_ios/models/reading/theme/reader_theme.dart';

/// 主题服务
///
/// 负责管理阅读器主题，包括：
/// - 加载和保存主题配置
/// - 跟随系统暗黑模式
/// - 自定义主题管理
/// - 主题切换动画
class ThemeService extends ChangeNotifier {
  /// 单例实例
  static final ThemeService _instance = ThemeService._internal();
  factory ThemeService() => _instance;
  ThemeService._internal();

  /// SharedPreferences 实例
  SharedPreferences? _prefs;

  /// 当前主题
  ReaderTheme _currentTheme = ReaderTheme.light;
  ReaderTheme get currentTheme => _currentTheme;

  /// 是否跟随系统
  bool _followSystem = true;
  bool get followSystem => _followSystem;

  /// 自定义主题列表
  final List<ReaderTheme> _customThemes = <ReaderTheme>[];
  List<ReaderTheme> get customThemes => _customThemes;

  /// 所有主题（预设 + 自定义）
  List<ReaderTheme> get allThemes => <ReaderTheme>[
    ...ReaderTheme.presetThemes,
    ..._customThemes,
  ];

  /// 初始化服务
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    await _loadSettings();
  }

  /// 加载设置
  Future<void> _loadSettings() async {
    if (_prefs == null) return;

    // 加载跟随系统设置
    _followSystem = _prefs!.getBool('theme_follow_system') ?? true;

    // 加载当前主题
    final String? themeId = _prefs!.getString('current_theme_id');
    if (themeId != null) {
      // 尝试从预设主题加载
      ReaderTheme? theme = ReaderTheme.getPresetById(themeId);

      // 如果不是预设主题，尝试从自定义主题加载
      if (theme == null) {
        final String? customThemeJson = _prefs!.getString(
          'custom_theme_$themeId',
        );
        if (customThemeJson != null) {
          try {
            theme = ReaderTheme.fromJson(
              json.decode(customThemeJson) as Map<String, dynamic>,
            );
          } catch (e) {
            AppLogger.instance.debug('加载自定义主题失败: $e');
          }
        }
      }

      if (theme != null) {
        _currentTheme = theme;
      }
    }

    // 加载自定义主题列表
    final List<String>? customThemeIds = _prefs!.getStringList(
      'custom_theme_ids',
    );
    if (customThemeIds != null) {
      _customThemes.clear();
      for (final String id in customThemeIds) {
        final String? themeJson = _prefs!.getString('custom_theme_$id');
        if (themeJson != null) {
          try {
            final ReaderTheme theme = ReaderTheme.fromJson(
              json.decode(themeJson) as Map<String, dynamic>,
            );
            _customThemes.add(theme);
          } catch (e) {
            AppLogger.instance.debug('加载自定义主题失败: $e');
          }
        }
      }
    }

    notifyListeners();
  }

  /// 切换主题
  Future<void> setTheme(ReaderTheme theme, {bool animate = true}) async {
    if (_currentTheme.id == theme.id) return;

    _currentTheme = theme;

    // 更新系统状态栏
    _updateSystemUI();

    // 保存设置
    await _saveCurrentTheme();

    notifyListeners();
  }

  /// 切换到系统模式
  Future<void> enableFollowSystem() async {
    _followSystem = true;
    await _prefs?.setBool('theme_follow_system', true);
    notifyListeners();
  }

  /// 禁用系统模式
  Future<void> disableFollowSystem() async {
    _followSystem = false;
    await _prefs?.setBool('theme_follow_system', false);
    notifyListeners();
  }

  /// 根据系统亮度切换主题
  void updateThemeBySystemBrightness(Brightness brightness) {
    if (!_followSystem) return;

    final ReaderTheme targetTheme = brightness == Brightness.dark
        ? ReaderTheme.dark
        : ReaderTheme.light;

    if (_currentTheme.id != targetTheme.id) {
      setTheme(targetTheme, animate: true);
    }
  }

  /// 添加自定义主题
  Future<void> addCustomTheme(ReaderTheme theme) async {
    // 检查是否已存在
    final int existingIndex = _customThemes.indexWhere(
      (ReaderTheme t) => t.id == theme.id,
    );

    if (existingIndex >= 0) {
      // 更新现有主题
      _customThemes[existingIndex] = theme;
    } else {
      // 添加新主题
      _customThemes.add(theme);
    }

    // 保存到本地
    await _saveCustomTheme(theme);
    await _saveCustomThemeIds();

    notifyListeners();
  }

  /// 删除自定义主题
  Future<void> removeCustomTheme(String themeId) async {
    _customThemes.removeWhere((ReaderTheme t) => t.id == themeId);

    // 从本地删除
    await _prefs?.remove('custom_theme_$themeId');
    await _saveCustomThemeIds();

    // 如果删除的是当前主题，切换到默认主题
    if (_currentTheme.id == themeId) {
      await setTheme(ReaderTheme.light);
    }

    notifyListeners();
  }

  /// 保存当前主题
  Future<void> _saveCurrentTheme() async {
    await _prefs?.setString('current_theme_id', _currentTheme.id);
  }

  /// 保存自定义主题
  Future<void> _saveCustomTheme(ReaderTheme theme) async {
    final String themeJson = json.encode(theme.toJson());
    await _prefs?.setString('custom_theme_${theme.id}', themeJson);
  }

  /// 保存自定义主题 ID 列表
  Future<void> _saveCustomThemeIds() async {
    final List<String> ids = _customThemes
        .map((ReaderTheme t) => t.id)
        .toList();
    await _prefs?.setStringList('custom_theme_ids', ids);
  }

  /// 更新系统 UI（状态栏）
  void _updateSystemUI() {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: _currentTheme.statusBarBrightness,
        statusBarIconBrightness: _currentTheme.isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: _currentTheme.backgroundColor,
        systemNavigationBarIconBrightness: _currentTheme.isDark
            ? Brightness.light
            : Brightness.dark,
      ),
    );
  }

  /// 创建主题切换动画控制器
  AnimationController createThemeTransitionController(TickerProvider vsync) {
    return AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: vsync,
    );
  }
}
