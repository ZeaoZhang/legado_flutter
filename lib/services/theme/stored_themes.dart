import 'dart:convert';

import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The persisted theme selection, independent of previews and scheduling.
class StoredThemes {
  const StoredThemes({
    required this.current,
    required this.custom,
    required this.followSystem,
  });

  final CustomTheme? current;
  final List<CustomTheme> custom;
  final bool followSystem;

  static const _idKey = 'current_theme_id';
  static const _configKey = 'current_theme_config';
  static const _customKey = 'custom_themes';
  static const _followKey = 'follow_system_brightness';

  factory StoredThemes.load(SharedPreferences prefs) {
    final raw = prefs.getString(_customKey);
    final custom = raw == null
        ? <CustomTheme>[]
        : (jsonDecode(raw) as List)
              .map(
                (value) => CustomTheme.fromJson(value as Map<String, dynamic>),
              )
              .toList();
    CustomTheme? current;
    final config = prefs.getString(_configKey);
    if (config != null) {
      try {
        current = ThemePresets.upgradeDefault(
          CustomTheme.fromJson(jsonDecode(config) as Map<String, dynamic>),
        );
      } catch (e) {
        AppLogger.instance.debug(
          'Failed to load theme config, falling back to ID: $e',
        );
      }
    }
    if (current == null) {
      final id = prefs.getString(_idKey);
      current = [...ThemePresets.all, ...custom].firstWhere(
        (theme) => theme.id == id,
        orElse: () => ThemePresets.defaultLight,
      );
    }
    return StoredThemes(
      current: current,
      custom: custom,
      followSystem: prefs.getBool(_followKey) ?? false,
    );
  }

  Map<String, Object> toStorage() => {
    if (current != null) ...{
      _idKey: current!.id,
      _configKey: jsonEncode(current!.toJson()),
    },
    _customKey: jsonEncode(custom.map((theme) => theme.toJson()).toList()),
    _followKey: followSystem,
  };
}
