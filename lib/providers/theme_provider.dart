import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/services/theme/stored_themes.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:synchronized/synchronized.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/services/theme/theme_scheduler_service.dart';
import 'package:uuid/uuid.dart';

/// Enhanced theme provider with preview, undo/redo, and scheduling support
class ThemeProvider extends ChangeNotifier {
  ThemeProvider({ThemeSchedulerService? scheduler})
    : _schedulerService = scheduler ?? ThemeSchedulerService() {
    _schedulerService.onChange = notifyListeners;
  }

  StoredThemes _themes = const StoredThemes(
    current: null,
    custom: [],
    followSystem: false,
  );
  final _writes = Lock();

  CustomTheme? get _currentTheme => _themes.current;
  bool get _isDarkMode => _currentTheme?.isDark ?? false;
  List<CustomTheme> get _customThemes => _themes.custom;

  // Preview theme (temporary, not saved)
  CustomTheme? _previewTheme;
  bool _isPreviewMode = false;

  // Undo/redo stacks
  final List<CustomTheme> _undoStack = [];
  final List<CustomTheme> _redoStack = [];
  static const int _maxStackSize = 20;

  // Theme scheduler
  final ThemeSchedulerService _schedulerService;

  // Getters
  CustomTheme? get currentTheme =>
      _isPreviewMode ? _previewTheme : _currentTheme;
  bool get isDarkMode => switch (themeMode) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark,
  };
  bool get followSystemBrightness => _themes.followSystem;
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
    if (_schedulerService.activeMode case final mode?) return mode;
    if (followSystemBrightness) {
      return ThemeMode.system;
    }
    return _isDarkMode ? ThemeMode.dark : ThemeMode.light;
  }

  /// Get current ThemeData
  ThemeData get themeData {
    final theme = currentTheme ?? ThemePresets.defaultLight;
    return ThemeBuilderService.buildThemeData(theme);
  }

  /// Keep the global text scale across modes while targeting only the colors
  /// the user sees. Automatic changes never replace the selected theme.
  CustomTheme themeForBrightness(bool dark) =>
      _themeForBrightness(dark, currentTheme);

  CustomTheme _themeForBrightness(bool dark, CustomTheme? selected) {
    final fallback = dark
        ? ThemePresets.defaultDark
        : ThemePresets.defaultLight;
    if (selected == null) return fallback;
    if (selected.isDark == dark) return selected;
    return fallback.copyWith(
      colors: selected.alternateColors,
      typography: fallback.typography.copyWith(
        fontScale: selected.typography.fontScale,
      ),
      updatedAt: selected.updatedAt,
    );
  }

  Future<bool> updateColors(
    bool dark,
    ThemeColors Function(ThemeColors) change,
  ) {
    final preview = _previewTheme;
    return _writes.synchronized(() {
      final active = preview ?? _currentTheme;
      final visible = _themeForBrightness(dark, active);
      final selected = active ?? visible;
      final colors = change(visible.colors);
      return _applyTheme(
        selected.isDark == dark
            ? selected.copyWith(colors: colors)
            : selected.copyWith(alternateColors: colors),
        preview: preview,
      );
    });
  }

  ThemeData get lightThemeData =>
      ThemeBuilderService.buildThemeData(themeForBrightness(false));
  ThemeData get darkThemeData =>
      ThemeBuilderService.buildThemeData(themeForBrightness(true));

  /// Initialize the theme provider
  Future<void> initialize() => _writes.synchronized(() async {
    await _loadSettings();
    notifyListeners();
  });

  /// Refresh after replacing persisted themes without restarting the scheduler.
  Future<void> reloadSettings() {
    final preview = _previewTheme;
    return _writes.synchronized(() async {
      _undoStack.clear();
      _redoStack.clear();
      _clearPreviewIfCurrent(preview);
      await _loadSettings();
      notifyListeners();
    });
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _schedulerService.restore(prefs);
      _themes = StoredThemes.load(prefs);
    } catch (e) {
      AppLogger.instance.debug('Failed to load theme settings: $e');
      _themes = StoredThemes(
        current: ThemePresets.defaultLight,
        custom: _customThemes,
        followSystem: followSystemBrightness,
      );
    }
  }

  Future<bool> updateSchedule(ThemeScheduleConfig config) async {
    if (!config.valid) return false;
    return _writes.synchronized(() => _saveSettings(schedule: config));
  }

  Future<bool> _saveTheme({
    CustomTheme? current,
    List<CustomTheme>? custom,
    bool? followSystem,
    bool stopSchedule = false,
    VoidCallback? onSaved,
  }) => _saveSettings(
    themes: StoredThemes(
      current: current ?? _currentTheme,
      custom: custom ?? _customThemes,
      followSystem: followSystem ?? followSystemBrightness,
    ),
    stopSchedule: stopSchedule,
    onSaved: onSaved,
  );

  // Called only with _writes held. Publish theme selection and history only
  // after persistence; schedule-only writes never touch either.
  Future<bool> _saveSettings({
    StoredThemes? themes,
    ThemeScheduleConfig? schedule,
    bool stopSchedule = false,
    VoidCallback? onSaved,
  }) async {
    final config = stopSchedule && _schedulerService.config.enableAutoSwitch
        ? _schedulerService.config.copyWith(enableAutoSwitch: false)
        : schedule;
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = themes?.toStorage() ?? <String, Object>{};
      if (config != null) {
        entries[ThemeSchedulerService.storageKey] = jsonEncode(config.toJson());
      }
      final next = themes?.current?.effects;
      if (next != null) {
        final previous = StoredThemes.load(prefs).current?.effects;
        if (previous?.backgroundImage != next.backgroundImage ||
            previous?.backgroundBlur != next.backgroundBlur ||
            previous?.backgroundOpacity != next.backgroundOpacity) {
          final reader = ReadConfigManager(sharedPreferences: prefs);
          final updated = await reader.wallpaperChange(
            previous: previous?.backgroundImage,
            image: next.backgroundImage,
            blur: next.backgroundBlur,
            opacity: next.backgroundOpacity,
          );
          if (updated != null) entries[ReadConfigManager.configKey] = updated;
        }
      }
      entries.removeWhere((key, value) => prefs.get(key) == value);
      final result = await SettingsService(prefs).savePreferences(entries);
      if (result != SettingsSaveResult.saved) return false;
    } catch (error) {
      AppLogger.instance.debug('Failed to save theme settings: $error');
      return false;
    }
    if (themes != null) _themes = themes;
    onSaved?.call();
    if (config != null) _schedulerService.apply(config);
    notifyListeners();
    return true;
  }

  /// Apply a theme
  Future<bool> applyTheme(
    CustomTheme theme, {
    bool stopSchedule = false,
  }) {
    final preview = _previewTheme;
    return _writes.synchronized(
      () => _applyTheme(theme, preview: preview, stopSchedule: stopSchedule),
    );
  }

  Future<bool> _applyTheme(
    CustomTheme theme, {
    required CustomTheme? preview,
    bool stopSchedule = false,
    bool clearHistory = false,
  }) {
    final previous = _currentTheme;
    final customIndex = _customThemes.indexWhere((item) => item.id == theme.id);
    return _saveTheme(
      current: theme,
      custom: customIndex < 0
          ? null
          : (List.of(_customThemes)..[customIndex] = theme),
      followSystem: stopSchedule ? false : null,
      stopSchedule: stopSchedule,
      onSaved: () {
        if (clearHistory) {
          _undoStack.clear();
          _redoStack.clear();
        } else if (previous != null && preview == null && previous != theme) {
          _addToUndoStack(previous);
          _redoStack.clear();
        }
        _clearPreviewIfCurrent(preview);
      },
    );
  }

  /// Preview a theme without applying it
  void previewTheme(CustomTheme theme) {
    _previewTheme = theme;
    _isPreviewMode = true;
    notifyListeners();
  }

  /// Cancel theme preview
  void cancelPreview() {
    _clearPreviewIfCurrent(_previewTheme);
    notifyListeners();
  }

  void _clearPreviewIfCurrent(CustomTheme? preview) {
    if (identical(_previewTheme, preview)) {
      _isPreviewMode = false;
      _previewTheme = null;
    }
  }

  /// Apply the currently previewed theme
  Future<void> applyPreviewedTheme() async {
    final preview = _previewTheme;
    if (preview == null) return;
    await _writes.synchronized(() async {
      if (!await _applyTheme(preview, preview: preview) &&
          identical(_previewTheme, preview)) {
        cancelPreview();
      }
    });
  }

  /// 先确定最终外观，再统一持久化，避免退出跟随系统时先闪回上一次的主题。
  Future<bool> setThemeMode(ThemeMode mode) {
    final preview = _previewTheme;
    return _writes.synchronized(() async {
      if (mode == themeMode && !_schedulerService.config.enableAutoSwitch) {
        return true;
      }
      final follow = mode == ThemeMode.system;
      if (!follow && _isDarkMode != (mode == ThemeMode.dark)) {
        return _toggleDarkMode(preview);
      }
      return _saveTheme(followSystem: follow, stopSchedule: true);
    });
  }

  /// Toggle between light and dark mode
  Future<bool> toggleDarkMode() {
    final preview = _previewTheme;
    return _writes.synchronized(() => _toggleDarkMode(preview));
  }

  Future<bool> _toggleDarkMode(CustomTheme? preview) {
    final selected = preview ?? _currentTheme;
    final next = _themeForBrightness(!_isDarkMode, selected);
    return _applyTheme(
      next.copyWith(
        alternateColors: selected?.colors,
        effects: next.effects.copyWith(
          backgroundImage: selected?.effects.backgroundImage,
          backgroundOpacity: selected?.effects.backgroundOpacity,
          backgroundBlur: selected?.effects.backgroundBlur,
        ),
      ),
      preview: preview,
      stopSchedule: true,
    );
  }

  /// Set whether to follow system brightness
  Future<void> setFollowSystemBrightness(bool follow) =>
      _writes.synchronized(() async {
        if (!await _saveTheme(followSystem: follow, stopSchedule: true)) {
          throw StateError('主题未保存，请重试');
        }
      });

  /// Add a custom theme
  Future<void> addCustomTheme(CustomTheme theme) =>
      _writes.synchronized(() async {
        final errors = theme.validate();
        if (errors.isNotEmpty) {
          throw Exception('Invalid theme: ${errors.join(', ')}');
        }

        final custom = List.of(_customThemes);
        final existingIndex = custom.indexWhere((t) => t.id == theme.id);
        if (existingIndex == -1) {
          custom.add(theme);
        } else {
          custom[existingIndex] = theme;
        }
        if (!await _saveTheme(custom: custom)) {
          throw StateError('主题未保存，请重试');
        }
      });

  /// Remove a custom theme
  Future<void> removeCustomTheme(String themeId) =>
      _writes.synchronized(() async {
        final index = _customThemes.indexWhere((t) => t.id == themeId);
        if (index == -1) throw Exception('Theme not found');
        if (_currentTheme?.id == themeId) {
          throw Exception('Cannot remove the currently active theme');
        }

        final custom = List.of(_customThemes)..removeAt(index);
        if (!await _saveTheme(custom: custom)) {
          throw StateError('主题未保存，请重试');
        }
      });

  /// Update a custom theme
  Future<void> updateCustomTheme(String themeId, CustomTheme updatedTheme) =>
      _writes.synchronized(() async {
        final index = _customThemes.indexWhere((t) => t.id == themeId);
        if (index == -1) throw Exception('Theme not found');

        final errors = updatedTheme.validate();
        if (errors.isNotEmpty) {
          throw Exception('Invalid theme: ${errors.join(', ')}');
        }

        final custom = List.of(_customThemes)..[index] = updatedTheme;
        if (!await _saveTheme(
          current: _currentTheme?.id == themeId ? updatedTheme : null,
          custom: custom,
        )) {
          throw StateError('主题未保存，请重试');
        }
      });

  // Imported themes can describe colors and effects, never files on this device.
  CustomTheme _withoutLocalPaths(CustomTheme theme) =>
      theme.effects.backgroundImage == null
      ? theme
      : theme.copyWith(
          effects: theme.effects.copyWith(backgroundImage: null),
          updatedAt: theme.updatedAt,
        );

  List<CustomTheme> parseThemes(String text) {
    try {
      final value = jsonDecode(text);
      final rows = value is List ? value : [value];
      if (rows.isEmpty) throw const FormatException('没有找到主题');
      return rows.map((row) {
        return _withoutLocalPaths(
          CustomTheme.fromJson(row as Map<String, dynamic>),
        );
      }).toList();
    } catch (_) {
      throw const FormatException('无法解析主题，请检查文件格式');
    }
  }

  /// Validate the entire selection before publishing or writing any part of it.
  Future<int> importThemes(Iterable<CustomTheme> selection) =>
      _writes.synchronized(() async {
        final names = allThemes.map((theme) => theme.name).toSet();
        final added = <CustomTheme>[];
        for (final theme in selection) {
          final base = theme.name.trim();
          if (base.isEmpty || theme.validate().isNotEmpty) {
            throw const FormatException('选中的主题名称、颜色或参数无效');
          }
          var name = base;
          for (var suffix = 2; !names.add(name); suffix++) {
            name = '$base ($suffix)';
          }
          added.add(
            _withoutLocalPaths(theme).copyWith(
              id: 'imported_${const Uuid().v4()}',
              isPreset: false,
              name: name,
            ),
          );
        }
        if (added.isEmpty) return 0;
        if (!await _saveTheme(custom: [..._customThemes, ...added])) {
          throw StateError('主题未保存，请重试');
        }
        return added.length;
      });

  Future<int> importThemesFromJson(String jsonString) async =>
      importThemes(parseThemes(jsonString));

  Map<String, dynamic> _exportTheme(CustomTheme theme) {
    final value = theme.toJson();
    (value['effects'] as Map<String, dynamic>).remove('backgroundImage');
    return value;
  }

  String exportThemeToJson(CustomTheme theme) =>
      jsonEncode(_exportTheme(theme));

  String exportAllCustomThemesToJson() =>
      jsonEncode(_customThemes.map(_exportTheme).toList());

  /// Undo last theme change
  Future<void> undo() => _restoreHistory(_undoStack, _addToRedoStack);

  /// Redo last undone theme change
  Future<void> redo() => _restoreHistory(_redoStack, _addToUndoStack);

  Future<void> _restoreHistory(
    List<CustomTheme> stack,
    void Function(CustomTheme) push,
  ) => _writes.synchronized(() async {
    if (stack.isEmpty) return;
    final current = _currentTheme;
    if (!await _saveTheme(
      current: stack.last,
      onSaved: () {
        // clearHistory can run synchronously while the write is pending.
        if (stack.isEmpty) return;
        stack.removeLast();
        if (current != null) push(current);
      },
    )) {
      throw StateError('主题未保存，请重试');
    }
  });

  /// Add theme to undo stack
  void _addToUndoStack(CustomTheme theme) {
    _undoStack.add(theme);
    if (_undoStack.length > _maxStackSize) {
      _undoStack.removeAt(0);
    }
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
  Future<bool> resetToDefault() {
    final preview = _previewTheme;
    return _writes.synchronized(
      () => _applyTheme(
        ThemePresets.defaultLight,
        preview: preview,
        stopSchedule: true,
        clearHistory: true,
      ),
    );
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
