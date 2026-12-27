import 'dart:convert';

import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/reading/reader_image_style_resolver.dart';
import 'package:legado_ios/services/settings/settings_import_validator.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/theme/stored_themes.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The portable part of a device snapshot. No arbitrary preference keys are
/// accepted, even if the archive contains a valid database.
class TransferPreferences {
  const TransferPreferences._(this._app, this._reader, this._themes);

  final AppConfig _app;
  final Map<String, dynamic> _reader;
  final StoredThemes _themes;

  static Future<String> capture() async {
    final prefs = await SharedPreferences.getInstance();
    final app = await SettingsService(prefs).loadConfig();
    final reader = await ReadConfigManager(
      sharedPreferences: prefs,
    ).loadReadConfig();
    final themes = StoredThemes.load(prefs);
    final document = {
      'app': SettingsImportValidator.portableSettings(app),
      'reader': _portableReader(reader),
      'theme': {
        'current': _portableTheme(themes.current!),
        'custom': themes.custom.map(_portableTheme).toList(),
        'followSystem': themes.followSystem,
      },
    };
    // Never export an archive that cannot pass the import preview.
    _decode(document);
    return jsonEncode(document);
  }

  static TransferPreferences parse(String raw) => _decode(jsonDecode(raw));

  static TransferPreferences _decode(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.length != 3 ||
        value['app'] is! Map<String, dynamic> ||
        value['reader'] is! Map<String, dynamic> ||
        value['theme'] is! Map<String, dynamic>) {
      throw const FormatException('迁移设置格式无效');
    }
    final app = SettingsImportValidator.parsePortable(value['app']);
    final reader = value['reader'] as Map<String, dynamic>;
    _validateReader(reader);
    final theme = value['theme'] as Map<String, dynamic>;
    if (theme.length != 3 ||
        theme['custom'] is! List ||
        theme['followSystem'] is! bool) {
      throw const FormatException('迁移主题格式无效');
    }
    final custom = (theme['custom'] as List).map(_parseTheme).toList();
    if (custom.map((theme) => theme.id).toSet().length != custom.length) {
      throw const FormatException('迁移主题标识重复');
    }
    return TransferPreferences._(
      app,
      reader,
      StoredThemes(
        current: _parseTheme(theme['current']),
        custom: custom,
        followSystem: theme['followSystem'] as bool,
      ),
    );
  }

  Future<void> restoreWith(Future<void> Function() commit) async {
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsService(prefs);
    final current = await settings.loadConfig();
    final app = current.copyWith(
      general: _app.general,
      source: _app.source,
      reading: _app.reading,
      interface: _app.interface,
      network: _app.network,
      cache: _app.cache,
      performance: _app.performance,
      // The section loaders also recognize pre-canonical installations.
      backup: await settings.loadBackupSettings(),
      webService: await settings.loadWebServiceSettings(),
      privacy: await settings.loadPrivacySettings(),
    );
    final reader = await ReadConfigManager(
      sharedPreferences: prefs,
    ).loadReadConfig();
    final localReader = reader.toJson()..addAll(_reader);
    final localThemes = StoredThemes.load(prefs);
    final wallpapers = {
      for (final theme in [...localThemes.custom, localThemes.current!])
        theme.id: theme.effects.backgroundImage,
    };
    CustomTheme preserveWallpaper(CustomTheme theme) => theme.copyWith(
      effects: theme.effects.copyWith(backgroundImage: wallpapers[theme.id]),
    );
    final themes = StoredThemes(
      current: preserveWallpaper(_themes.current!),
      custom: _themes.custom.map(preserveWallpaper).toList(),
      followSystem: _themes.followSystem,
    );
    await settings.saveTransferWith(app, {
      ReadConfigManager.configKey: jsonEncode(localReader),
      ...themes.toStorage(),
    }, commit);
  }
}

const _systemFonts = {'PingFang SC', 'Songti SC', 'Kaiti SC', 'Heiti SC'};

// File-backed fonts, wallpaper paths, engine IDs and simulation progress
// belong to the destination. The selected system font is portable.
Map<String, dynamic> _portableReader(ReadConfig config) {
  final result = config.toJson()
    ..remove('background_image')
    ..remove('tts_engine')
    ..remove('start_date')
    ..remove('start_chapter');
  if (!_systemFonts.contains(config.textFont)) result['text_font'] = null;
  return result;
}

final _hex = RegExp(r'^#?(?:[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$');
final _themeId = RegExp(r'^[a-zA-Z0-9_-]+$');
final _readerFields = _portableReader(ReadConfig());

void _validateReader(Map<String, dynamic> json) {
  if (json.length != _readerFields.length) {
    throw const FormatException('迁移阅读设置字段无效');
  }
  for (final field in _readerFields.entries) {
    final value = json[field.key];
    bool inRange(num min, num max) =>
        value is num && value >= min && value <= max;
    final valid = switch (field.key) {
      'text_size' => value is int && inRange(12, 48),
      'line_spacing' => inRange(1.2, 2.2),
      'paragraph_spacing' => inRange(0, 30),
      'letter_spacing' => inRange(0, 1),
      'padding_left' || 'padding_right' => inRange(8, 80),
      'padding_top' => inRange(0, 80),
      'padding_bottom' => inRange(16, 140),
      'background_image_blur' => inRange(0, 25),
      'background_image_opacity' => inRange(0, 1),
      'auto_scroll_interval' => inRange(0.001, 86400),
      'page_anim' =>
        value is int && inRange(0, PageFlipAnimation.values.length - 1),
      'text_align' => value is int && inRange(0, 2),
      'read_mode' => value is int && inRange(0, 1),
      'daily_chapters' => value is int && inRange(1, 2147483647),
      'del_tag' => value is int && inRange(0, 2147483647),
      'text_font' => value == null || _systemFonts.contains(value),
      'bg_color' || 'text_color' =>
        value == null || value is String && _hex.hasMatch(value),
      'image_style' =>
        value == null ||
            value is String && ReaderImageStyleResolver.normalize(value) != null,
      'theme' => value is String && value.length <= 64 && _themeId.hasMatch(value),
      'use_replace_rule' => value == null || value is bool,
      _ => field.value is bool && value is bool,
    };
    if (!json.containsKey(field.key) || !valid) {
      throw FormatException('迁移阅读设置无效：${field.key}');
    }
  }
}

Map<String, dynamic> _portableTheme(CustomTheme theme) {
  final json = theme.toJson();
  (json['effects'] as Map<String, dynamic>).remove('backgroundImage');
  if (!_systemFonts.contains(theme.typography.fontFamily)) {
    (json['typography'] as Map<String, dynamic>)['fontFamily'] = null;
  }
  return json;
}

CustomTheme _parseTheme(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('迁移主题无效');
  }
  final CustomTheme theme;
  try {
    theme = CustomTheme.fromJson(value);
  } on TypeError {
    throw const FormatException('迁移主题字段类型无效');
  }
  // CustomTheme.fromJson tolerates missing fields, unknown enum names and
  // legacy font weights. An archive must contain the exact current schema.
  if (!_matches(value, _portableTheme(theme)) ||
      theme.id.length > 256 ||
      !_themeId.hasMatch(theme.id) ||
      theme.name.trim().isEmpty ||
      theme.typography.validate().isNotEmpty ||
      theme.spacing.validate().isNotEmpty ||
      theme.effects.validate().isNotEmpty ||
      theme.typography.letterSpacing.abs() > 32 ||
      [
        theme.spacing.cardElevation,
        theme.spacing.buttonElevation,
        theme.spacing.dialogElevation,
      ].any((value) => value < 0 || value > 64)) {
    throw const FormatException('迁移主题设置无效');
  }
  // Built-in palettes and edited presets can have lower contrast than the
  // custom theme editor recommends. Apply its contrast checks only to custom themes.
  if (!theme.isPreset && theme.colors.validate(theme.isDark).isNotEmpty) {
    throw const FormatException('迁移自定义主题配色无效');
  }
  return theme;
}

bool _matches(Map<String, dynamic> actual, Map<String, dynamic> expected) {
  if (actual.length != expected.length) return false;
  for (final entry in expected.entries) {
    if (!actual.containsKey(entry.key)) return false;
    final value = actual[entry.key];
    final canonical = entry.value;
    if (canonical is Map<String, dynamic>) {
      if (value is! Map<String, dynamic> || !_matches(value, canonical)) {
        return false;
      }
    } else if (canonical != value || (canonical is int && value is! int)) {
      return false;
    }
  }
  return true;
}
