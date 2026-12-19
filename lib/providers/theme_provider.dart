import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/services/theme/theme_scheduler_service.dart';
import 'package:dio/dio.dart';

/// Enhanced theme provider with preview, undo/redo, and scheduling support
class ThemeProvider extends ChangeNotifier {
  static const String _currentThemeIdKey = 'current_theme_id';
  static const String _customThemesKey = 'custom_themes';
  static const String _followSystemKey = 'follow_system_brightness';
  // 保存当前主题的完整配置（用于持久化用户对预设主题的颜色修改）
  static const String _currentThemeConfigKey = 'current_theme_config';

  // Current active theme
  CustomTheme? _currentTheme;
  bool _isDarkMode = false;
  bool _followSystemBrightness = false;

  // Custom themes
  List<CustomTheme> _customThemes = [];

  // Preview theme (temporary, not saved)
  CustomTheme? _previewTheme;
  bool _isPreviewMode = false;

  // Undo/redo stacks
  final List<CustomTheme> _undoStack = [];
  final List<CustomTheme> _redoStack = [];
  static const int _maxStackSize = 20;

  // Theme scheduler
  final ThemeSchedulerService _schedulerService = ThemeSchedulerService();

  // Getters
  CustomTheme? get currentTheme =>
      _isPreviewMode ? _previewTheme : _currentTheme;
  bool get isDarkMode => _isDarkMode;
  bool get followSystemBrightness => _followSystemBrightness;
  List<CustomTheme> get customThemes => List.unmodifiable(_customThemes);
  bool get isPreviewMode => _isPreviewMode;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  ThemeSchedulerService get schedulerService => _schedulerService;

  /// Get all available themes (presets + custom)
  List<CustomTheme> get allThemes => [...ThemePresets.all, ..._customThemes];

  /// 获取当前的 ThemeMode（供 MaterialApp 使用）
  ///
  /// 返回值：
  /// - ThemeMode.system: 跟随系统
  /// - ThemeMode.dark: 强制深色
  /// - ThemeMode.light: 强制浅色
  ThemeMode get themeMode {
    if (_followSystemBrightness) {
      return ThemeMode.system;
    }
    return _isDarkMode ? ThemeMode.dark : ThemeMode.light;
  }

  /// Get current ThemeData
  ThemeData get themeData {
    final theme = currentTheme ?? ThemePresets.defaultLight;
    return ThemeBuilderService.buildThemeData(theme);
  }

  /// Get light theme data
  ThemeData get lightThemeData {
    final lightTheme = _currentTheme?.isDark == false
        ? _currentTheme!
        : ThemePresets.defaultLight;
    return ThemeBuilderService.buildThemeData(lightTheme);
  }

  /// Get dark theme data
  ThemeData get darkThemeData {
    final darkTheme = _currentTheme?.isDark == true
        ? _currentTheme!
        : ThemePresets.defaultDark;
    return ThemeBuilderService.buildThemeData(darkTheme);
  }

  /// Initialize the theme provider
  Future<void> initialize() async {
    await _loadSettings();
    await _schedulerService.initialize();

    // Set up scheduler callback
    _schedulerService.onDarkModeChanged = (isDark) {
      if (_followSystemBrightness) {
        _switchToDarkMode(isDark);
      }
    };

    notifyListeners();
  }

  /// Load settings from storage
  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Load custom themes
      final customThemesJson = prefs.getString(_customThemesKey);
      if (customThemesJson != null) {
        final List<dynamic> themesList = jsonDecode(customThemesJson);
        _customThemes = themesList
            .map((json) => CustomTheme.fromJson(json as Map<String, dynamic>))
            .toList();
      }

      // 优先从完整配置加载当前主题（支持用户对预设主题的颜色修改）
      final currentThemeConfigJson = prefs.getString(_currentThemeConfigKey);
      if (currentThemeConfigJson != null) {
        try {
          final configMap =
              jsonDecode(currentThemeConfigJson) as Map<String, dynamic>;
          _currentTheme = ThemePresets.upgradeDefault(
            CustomTheme.fromJson(configMap),
          );
        } catch (e) {
          AppLogger.instance.debug(
            'Failed to load theme config, falling back to ID: $e',
          );
          _currentTheme = null;
        }
      }

      // 如果完整配置加载失败，回退到按 ID 查找
      if (_currentTheme == null) {
        final currentThemeId = prefs.getString(_currentThemeIdKey);
        if (currentThemeId != null) {
          _currentTheme = allThemes.firstWhere(
            (theme) => theme.id == currentThemeId,
            orElse: () => ThemePresets.defaultLight,
          );
        } else {
          _currentTheme = ThemePresets.defaultLight;
        }
      }

      _isDarkMode = _currentTheme?.isDark ?? false;

      // Load system brightness setting
      _followSystemBrightness = prefs.getBool(_followSystemKey) ?? false;
    } catch (e) {
      AppLogger.instance.debug('Failed to load theme settings: $e');
      _currentTheme = ThemePresets.defaultLight;
      _isDarkMode = false;
    }
  }

  /// Save settings to storage
  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Save current theme ID
      if (_currentTheme != null) {
        await prefs.setString(_currentThemeIdKey, _currentTheme!.id);

        // 保存当前主题的完整配置（支持用户对预设主题的颜色修改持久化）
        final themeConfigJson = jsonEncode(_currentTheme!.toJson());
        await prefs.setString(_currentThemeConfigKey, themeConfigJson);
      }

      // Save custom themes
      final customThemesJson = jsonEncode(
        _customThemes.map((theme) => theme.toJson()).toList(),
      );
      await prefs.setString(_customThemesKey, customThemesJson);

      // Save system brightness setting
      await prefs.setBool(_followSystemKey, _followSystemBrightness);
    } catch (e) {
      AppLogger.instance.debug('Failed to save theme settings: $e');
    }
  }

  /// Apply a theme
  Future<void> applyTheme(CustomTheme theme) async {
    // 保存当前主题到撤销栈（仅当主题真正变化时）
    // 注意：这里移除了 ID 比较，因为用户可能修改同一主题的颜色属性
    if (_currentTheme != null && !_isPreviewMode && _currentTheme != theme) {
      _addToUndoStack(_currentTheme!);
    }

    _currentTheme = theme;
    _isDarkMode = theme.isDark;
    _isPreviewMode = false;
    _previewTheme = null;

    await _saveSettings();
    notifyListeners();
  }

  /// Preview a theme without applying it
  void previewTheme(CustomTheme theme) {
    _previewTheme = theme;
    _isPreviewMode = true;
    notifyListeners();
  }

  /// Cancel theme preview
  void cancelPreview() {
    _isPreviewMode = false;
    _previewTheme = null;
    notifyListeners();
  }

  /// Apply the currently previewed theme
  Future<void> applyPreviewedTheme() async {
    if (_previewTheme != null) {
      await applyTheme(_previewTheme!);
    }
    _isPreviewMode = false;
    _previewTheme = null;
  }

  /// Toggle between light and dark mode
  Future<void> toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;

    // Find appropriate theme
    final matchingTheme = allThemes.firstWhere(
      (theme) => theme.isDark == _isDarkMode,
      orElse: () =>
          _isDarkMode ? ThemePresets.defaultDark : ThemePresets.defaultLight,
    );

    await applyTheme(matchingTheme);
  }

  /// Switch to dark mode
  Future<void> _switchToDarkMode(bool isDark) async {
    if (_isDarkMode == isDark) return;
    await toggleDarkMode();
  }

  /// Set whether to follow system brightness
  Future<void> setFollowSystemBrightness(bool follow) async {
    _followSystemBrightness = follow;
    await _saveSettings();
    notifyListeners();
  }

  /// Add a custom theme
  Future<void> addCustomTheme(CustomTheme theme) async {
    // Validate theme
    final errors = theme.validate();
    if (errors.isNotEmpty) {
      throw Exception('Invalid theme: ${errors.join(', ')}');
    }

    // Check for duplicate ID
    final existingIndex = _customThemes.indexWhere((t) => t.id == theme.id);
    if (existingIndex != -1) {
      // Update existing theme
      _customThemes[existingIndex] = theme;
    } else {
      // Add new theme
      _customThemes.add(theme);
    }

    await _saveSettings();
    notifyListeners();
  }

  /// Remove a custom theme
  Future<void> removeCustomTheme(String themeId) async {
    final theme = _customThemes.firstWhere(
      (t) => t.id == themeId,
      orElse: () => throw Exception('Theme not found'),
    );

    // Don't allow removing the current theme
    if (_currentTheme?.id == themeId) {
      throw Exception('Cannot remove the currently active theme');
    }

    _customThemes.remove(theme);
    await _saveSettings();
    notifyListeners();
  }

  /// Update a custom theme
  Future<void> updateCustomTheme(
    String themeId,
    CustomTheme updatedTheme,
  ) async {
    final index = _customThemes.indexWhere((t) => t.id == themeId);
    if (index == -1) {
      throw Exception('Theme not found');
    }

    // Validate theme
    final errors = updatedTheme.validate();
    if (errors.isNotEmpty) {
      throw Exception('Invalid theme: ${errors.join(', ')}');
    }

    _customThemes[index] = updatedTheme;

    // If this is the current theme, update it
    if (_currentTheme?.id == themeId) {
      _currentTheme = updatedTheme;
    }

    await _saveSettings();
    notifyListeners();
  }

  /// Import themes from JSON
  Future<int> importThemesFromJson(String jsonString) async {
    try {
      final dynamic decoded = jsonDecode(jsonString);
      final List<dynamic> themesList = decoded is List ? decoded : [decoded];

      int importedCount = 0;
      for (final themeJson in themesList) {
        try {
          final theme = CustomTheme.fromJson(themeJson as Map<String, dynamic>);

          // Validate theme
          final errors = theme.validate();
          if (errors.isEmpty) {
            await addCustomTheme(theme);
            importedCount++;
          }
        } catch (e) {
          AppLogger.instance.debug('Failed to import theme: $e');
        }
      }

      return importedCount;
    } catch (e) {
      throw Exception('Failed to parse theme JSON: $e');
    }
  }

  /// Export theme to JSON
  String exportThemeToJson(CustomTheme theme) {
    return jsonEncode(theme.toJson());
  }

  /// Export all custom themes to JSON
  String exportAllCustomThemesToJson() {
    final themesList = _customThemes.map((theme) => theme.toJson()).toList();
    return jsonEncode(themesList);
  }

  Future<int> importThemesFromUrl(String url) async {
    if (url.isEmpty) throw ArgumentError('URL cannot be empty');
    final dio = Dio();
    final response = await dio.get(url);
    if (response.statusCode != 200) {
      throw Exception(
        'Failed to import themes from URL: HTTP ${response.statusCode}',
      );
    }
    final data = response.data;
    final List<dynamic> themesList;
    if (data is List) {
      themesList = data;
    } else if (data is String) {
      themesList = jsonDecode(data);
    } else {
      throw Exception('Unexpected response format');
    }
    int count = 0;
    for (final themeJson in themesList) {
      if (themeJson is Map<String, dynamic>) {
        final theme = CustomTheme.fromJson(themeJson);
        _customThemes.add(theme);
        count++;
      }
    }
    await _saveSettings();
    notifyListeners();
    return count;
  }

  /// Undo last theme change
  Future<void> undo() async {
    if (_undoStack.isEmpty) return;

    final previousTheme = _undoStack.removeLast();

    // Add current theme to redo stack
    if (_currentTheme != null) {
      _addToRedoStack(_currentTheme!);
    }

    _currentTheme = previousTheme;
    _isDarkMode = previousTheme.isDark;

    await _saveSettings();
    notifyListeners();
  }

  /// Redo last undone theme change
  Future<void> redo() async {
    if (_redoStack.isEmpty) return;

    final nextTheme = _redoStack.removeLast();

    // Add current theme to undo stack
    if (_currentTheme != null) {
      _addToUndoStack(_currentTheme!);
    }

    _currentTheme = nextTheme;
    _isDarkMode = nextTheme.isDark;

    await _saveSettings();
    notifyListeners();
  }

  /// Add theme to undo stack
  void _addToUndoStack(CustomTheme theme) {
    _undoStack.add(theme);
    if (_undoStack.length > _maxStackSize) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear(); // Clear redo stack when new action is performed
  }

  /// Add theme to redo stack
  void _addToRedoStack(CustomTheme theme) {
    _redoStack.add(theme);
    if (_redoStack.length > _maxStackSize) {
      _redoStack.removeAt(0);
    }
  }

  /// Clear undo/redo history
  void clearHistory() {
    _undoStack.clear();
    _redoStack.clear();
    notifyListeners();
  }

  /// Reset to default theme
  Future<void> resetToDefault() async {
    await applyTheme(ThemePresets.defaultLight);
    clearHistory();
  }

  /// Get theme by ID
  CustomTheme? getThemeById(String id) {
    try {
      return allThemes.firstWhere((theme) => theme.id == id);
    } catch (e) {
      return null;
    }
  }

  /// Get themes by category
  List<CustomTheme> getThemesByCategory(ThemeCategory category) {
    return allThemes.where((theme) => theme.category == category).toList();
  }

  /// Search themes by name
  List<CustomTheme> searchThemes(String query) {
    final lowerQuery = query.toLowerCase();
    return allThemes.where((theme) {
      return theme.name.toLowerCase().contains(lowerQuery) ||
          (theme.description?.toLowerCase().contains(lowerQuery) ?? false);
    }).toList();
  }

  @override
  void dispose() {
    _schedulerService.dispose();
    super.dispose();
  }
}
