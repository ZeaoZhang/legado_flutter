// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'config_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ConfigSync _$ConfigSyncFromJson(Map<String, dynamic> json) => ConfigSync(
  readingSettings: json['reading_settings'] == null
      ? null
      : ReadingSettings.fromJson(
          json['reading_settings'] as Map<String, dynamic>,
        ),
  themePreferences: json['theme_preferences'] == null
      ? null
      : ThemePreferences.fromJson(
          json['theme_preferences'] as Map<String, dynamic>,
        ),
  bookSourceIds: (json['book_sources'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  replaceRuleIds: (json['replace_rules'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  lastSyncTime: (json['last_sync_time'] as num).toInt(),
  deviceId: json['device_id'] as String?,
  version: (json['version'] as num?)?.toInt() ?? 1,
);

Map<String, dynamic> _$ConfigSyncToJson(ConfigSync instance) =>
    <String, dynamic>{
      'reading_settings': instance.readingSettings?.toJson(),
      'theme_preferences': instance.themePreferences?.toJson(),
      'book_sources': instance.bookSourceIds,
      'replace_rules': instance.replaceRuleIds,
      'last_sync_time': instance.lastSyncTime,
      'device_id': instance.deviceId,
      'version': instance.version,
    };

ReadingSettings _$ReadingSettingsFromJson(Map<String, dynamic> json) =>
    ReadingSettings(
      textSize: (json['text_size'] as num?)?.toInt() ?? 20,
      lineSpacing: (json['line_spacing'] as num?)?.toDouble() ?? 1.5,
      paragraphSpacing: (json['paragraph_spacing'] as num?)?.toInt() ?? 12,
      letterSpacing: (json['letter_spacing'] as num?)?.toDouble() ?? 0.1,
      pageAnim: (json['page_anim'] as num?)?.toInt() ?? 0,
      textBold: json['text_bold'] as bool? ?? false,
      textFont: json['text_font'] as String?,
      bgColor: json['bg_color'] as String?,
      textColor: json['text_color'] as String?,
      paddingLeft: (json['padding_left'] as num?)?.toInt() ?? 16,
      paddingRight: (json['padding_right'] as num?)?.toInt() ?? 16,
      paddingTop: (json['padding_top'] as num?)?.toInt() ?? 16,
      paddingBottom: (json['padding_bottom'] as num?)?.toInt() ?? 16,
      autoReadSpeed: (json['auto_read_speed'] as num?)?.toInt() ?? 10,
    );

Map<String, dynamic> _$ReadingSettingsToJson(ReadingSettings instance) =>
    <String, dynamic>{
      'text_size': instance.textSize,
      'line_spacing': instance.lineSpacing,
      'paragraph_spacing': instance.paragraphSpacing,
      'letter_spacing': instance.letterSpacing,
      'page_anim': instance.pageAnim,
      'text_bold': instance.textBold,
      'text_font': instance.textFont,
      'bg_color': instance.bgColor,
      'text_color': instance.textColor,
      'padding_left': instance.paddingLeft,
      'padding_right': instance.paddingRight,
      'padding_top': instance.paddingTop,
      'padding_bottom': instance.paddingBottom,
      'auto_read_speed': instance.autoReadSpeed,
    };

ThemePreferences _$ThemePreferencesFromJson(Map<String, dynamic> json) =>
    ThemePreferences(
      themeMode: json['theme_mode'] as String? ?? 'auto',
      primaryColor: json['primary_color'] as String?,
      accentColor: json['accent_color'] as String?,
      customTheme: json['custom_theme'] as String?,
      useSystemTheme: json['use_system_theme'] as bool? ?? true,
    );

Map<String, dynamic> _$ThemePreferencesToJson(ThemePreferences instance) =>
    <String, dynamic>{
      'theme_mode': instance.themeMode,
      'primary_color': instance.primaryColor,
      'accent_color': instance.accentColor,
      'custom_theme': instance.customTheme,
      'use_system_theme': instance.useSystemTheme,
    };
