import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/theme_config.dart';

/// 主题管理服务
class ThemeService extends ChangeNotifier {
  static ThemeService? _instance;
  static ThemeService get instance => _instance ??= ThemeService._();

  ThemeService._();

  static const String _prefsKey = 'theme_configs';
  static const String _currentThemeKey = 'current_theme';
  static const String _isNightModeKey = 'is_night_mode';

  List<ThemeConfig> _themes = [];
  ThemeConfig? _currentTheme;
  bool _isNightMode = false;
  bool _isInitialized = false;

  /// 获取所有主题
  List<ThemeConfig> get themes => List.unmodifiable(_themes);

  /// 获取当前主题
  ThemeConfig? get currentTheme => _currentTheme;

  /// 是否为夜间模式
  bool get isNightMode => _isNightMode;

  /// 是否已初始化
  bool get isInitialized => _isInitialized;

  /// 初始化主题服务
  Future<void> initialize() async {
    if (_isInitialized) return;

    await _loadThemes();
    await _loadCurrentTheme();
    await _loadNightMode();

    _isInitialized = true;
    notifyListeners();
  }

  /// 加载所有主题配置
  Future<void> _loadThemes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final themesJson = prefs.getString(_prefsKey);

      if (themesJson != null) {
        final List<dynamic> themesList = jsonDecode(themesJson);
        _themes = themesList.map((json) => ThemeConfig.fromJson(json)).toList();
      }

      // 如果没有保存的主题，使用默认主题
      if (_themes.isEmpty) {
        _themes = DefaultThemeConfigs.configs;
        await _saveThemes();
      }
    } catch (e) {
      // 出错时使用默认主题
      _themes = DefaultThemeConfigs.configs;
      await _saveThemes();
    }
  }

  /// 保存主题配置到本地
  Future<void> _saveThemes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final themesJson = jsonEncode(
        _themes.map((theme) => theme.toJson()).toList(),
      );
      await prefs.setString(_prefsKey, themesJson);
    } catch (e) {
      AppLogger.instance.debug('保存主题配置失败: $e');
    }
  }

  /// 加载当前主题
  Future<void> _loadCurrentTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final themeName = prefs.getString(_currentThemeKey);

      if (themeName != null) {
        _currentTheme = _themes.firstWhere(
          (theme) => theme.themeName == themeName,
          orElse: () => _themes.first,
        );
      } else {
        _currentTheme = _themes.first;
      }
    } catch (e) {
      _currentTheme = _themes.isNotEmpty ? _themes.first : null;
    }
  }

  /// 加载夜间模式设置
  Future<void> _loadNightMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isNightMode = prefs.getBool(_isNightModeKey) ?? false;
    } catch (e) {
      _isNightMode = false;
    }
  }

  /// 设置当前主题
  Future<void> setCurrentTheme(ThemeConfig theme) async {
    if (_currentTheme == theme) return;

    _currentTheme = theme;
    _isNightMode = theme.isNightTheme;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_currentThemeKey, theme.themeName);
      await prefs.setBool(_isNightModeKey, _isNightMode);
    } catch (e) {
      AppLogger.instance.debug('保存当前主题失败: $e');
    }

    notifyListeners();
  }

  /// 切换日夜间模式
  Future<void> toggleNightMode() async {
    _isNightMode = !_isNightMode;

    // 查找匹配的主题
    final matchingTheme = _themes.firstWhere(
      (theme) => theme.isNightTheme == _isNightMode,
      orElse: () => _currentTheme!,
    );

    await setCurrentTheme(matchingTheme);
  }

  /// 添加新主题
  Future<void> addTheme(ThemeConfig theme) async {
    if (!theme.validate()) {
      throw ArgumentError('主题配置无效');
    }

    // 检查是否已存在同名主题
    final existingIndex = _themes.indexWhere(
      (t) => t.themeName == theme.themeName,
    );
    if (existingIndex != -1) {
      _themes[existingIndex] = theme;
    } else {
      _themes.add(theme);
    }

    await _saveThemes();
    notifyListeners();
  }

  /// 删除主题
  Future<void> removeTheme(String themeName) async {
    final index = _themes.indexWhere((theme) => theme.themeName == themeName);
    if (index == -1) return;

    // 不能删除当前使用的主题
    if (_currentTheme?.themeName == themeName) {
      throw StateError('不能删除当前使用的主题');
    }

    _themes.removeAt(index);
    await _saveThemes();
    notifyListeners();
  }

  /// 更新主题
  Future<void> updateTheme(String oldName, ThemeConfig newTheme) async {
    if (!newTheme.validate()) {
      throw ArgumentError('主题配置无效');
    }

    final index = _themes.indexWhere((theme) => theme.themeName == oldName);
    if (index == -1) {
      throw ArgumentError('主题不存在');
    }

    _themes[index] = newTheme;

    // 如果更新的是当前主题，同时更新当前主题
    if (_currentTheme?.themeName == oldName) {
      _currentTheme = newTheme;
    }

    await _saveThemes();
    notifyListeners();
  }

  /// 从JSON字符串导入主题
  Future<bool> importThemeFromJson(String jsonString) async {
    try {
      final json = jsonDecode(jsonString);

      if (json is List) {
        // 批量导入
        int importCount = 0;
        for (final themeJson in json) {
          final theme = ThemeConfig.fromJson(themeJson);
          if (theme.validate()) {
            await addTheme(theme);
            importCount++;
          }
        }
        return importCount > 0;
      } else {
        // 单个导入
        final theme = ThemeConfig.fromJson(json);
        if (theme.validate()) {
          await addTheme(theme);
          return true;
        }
      }
    } catch (e) {
      AppLogger.instance.debug('导入主题失败: $e');
    }
    return false;
  }

  /// 导出主题为JSON字符串
  String exportThemeToJson(ThemeConfig theme) {
    return jsonEncode(theme.toJson());
  }

  /// 导出所有主题为JSON字符串
  String exportAllThemesToJson() {
    return jsonEncode(_themes.map((theme) => theme.toJson()).toList());
  }

  /// 重置为默认主题
  Future<void> resetToDefault() async {
    _themes = DefaultThemeConfigs.configs;
    _currentTheme = _themes.first;
    _isNightMode = false;

    await _saveThemes();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currentThemeKey, _currentTheme!.themeName);
    await prefs.setBool(_isNightModeKey, false);

    notifyListeners();
  }

  /// 创建Flutter ThemeData
  ThemeData createThemeData(ThemeConfig config) {
    final brightness = config.isNightTheme ? Brightness.dark : Brightness.light;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: config.primaryColorValue,
      brightness: brightness,
      primary: config.primaryColorValue,
      secondary: config.accentColorValue,
      surface: config.backgroundColorValue,
      onSurface:
          config.textColorValue ??
          (config.isNightTheme ? Colors.white : Colors.black),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      brightness: brightness,

      // 应用栏主题
      appBarTheme: AppBarTheme(
        backgroundColor: config.primaryColorValue,
        foregroundColor: Colors.white,
        elevation: config.shadowElevation,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor:
              config.statusBarColorValue ?? config.primaryColorValue,
          statusBarIconBrightness: config.isNightTheme
              ? Brightness.light
              : Brightness.dark,
        ),
      ),

      // 卡片主题
      cardTheme: CardThemeData(
        elevation: config.shadowElevation,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(config.cornerRadius),
        ),
      ),

      // 按钮主题
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(config.cornerRadius),
          ),
        ),
      ),

      // 输入框主题
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(config.cornerRadius),
        ),
      ),

      // 字体大小
      textTheme: ThemeData.light().textTheme.apply(
        fontSizeFactor: config.fontScale,
      ),

      // 分割线颜色
      dividerColor: config.dividerColorValue,
    );
  }

  /// 应用系统UI样式
  void applySystemUiStyle(ThemeConfig config) {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: config.statusBarColorValue ?? config.primaryColorValue,
        statusBarIconBrightness: config.isNightTheme
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: config.isNightTheme
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor:
            config.navigationBarColorValue ?? config.bottomBackgroundValue,
        systemNavigationBarIconBrightness: config.isNightTheme
            ? Brightness.light
            : Brightness.dark,
      ),
    );
  }

  /// 获取背景图片
  Future<ui.Image?> getBackgroundImage(ThemeConfig config) async {
    if (config.backgroundImage == null || config.backgroundImage!.isEmpty) {
      return null;
    }

    try {
      final file = File(config.backgroundImage!);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        return frame.image;
      }
    } catch (e) {
      AppLogger.instance.debug('加载背景图片失败: $e');
    }
    return null;
  }
}

/// 导航服务，用于获取当前上下文
class NavigationService {
  static late BuildContext context;

  static void setContext(BuildContext ctx) {
    context = ctx;
  }
}
