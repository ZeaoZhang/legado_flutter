import 'package:json_annotation/json_annotation.dart';

part 'config_sync.g.dart';

/// Configuration sync data model
@JsonSerializable()
class ConfigSync {
  /// Reading settings
  @JsonKey(name: 'reading_settings')
  final ReadingSettings? readingSettings;

  /// Theme preferences
  @JsonKey(name: 'theme_preferences')
  final ThemePreferences? themePreferences;

  /// Book source configuration
  @JsonKey(name: 'book_sources')
  final List<String>? bookSourceIds;

  /// Replace rules configuration
  @JsonKey(name: 'replace_rules')
  final List<String>? replaceRuleIds;

  /// Last sync timestamp
  @JsonKey(name: 'last_sync_time')
  final int lastSyncTime;

  /// Device ID
  @JsonKey(name: 'device_id')
  final String? deviceId;

  /// Version for conflict resolution
  final int version;

  const ConfigSync({
    this.readingSettings,
    this.themePreferences,
    this.bookSourceIds,
    this.replaceRuleIds,
    required this.lastSyncTime,
    this.deviceId,
    this.version = 1,
  });

  factory ConfigSync.fromJson(Map<String, dynamic> json) =>
      _$ConfigSyncFromJson(json);

  Map<String, dynamic> toJson() => _$ConfigSyncToJson(this);

  ConfigSync copyWith({
    ReadingSettings? readingSettings,
    ThemePreferences? themePreferences,
    List<String>? bookSourceIds,
    List<String>? replaceRuleIds,
    int? lastSyncTime,
    String? deviceId,
    int? version,
  }) {
    return ConfigSync(
      readingSettings: readingSettings ?? this.readingSettings,
      themePreferences: themePreferences ?? this.themePreferences,
      bookSourceIds: bookSourceIds ?? this.bookSourceIds,
      replaceRuleIds: replaceRuleIds ?? this.replaceRuleIds,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      deviceId: deviceId ?? this.deviceId,
      version: version ?? this.version,
    );
  }

  @override
  String toString() {
    return 'ConfigSync(syncTime: $lastSyncTime, version: $version)';
  }
}

/// Reading settings configuration
@JsonSerializable()
class ReadingSettings {
  /// Text size
  @JsonKey(name: 'text_size')
  final int textSize;

  /// Line spacing
  @JsonKey(name: 'line_spacing')
  final double lineSpacing;

  /// Paragraph spacing
  @JsonKey(name: 'paragraph_spacing')
  final int paragraphSpacing;

  /// Letter spacing
  @JsonKey(name: 'letter_spacing')
  final double letterSpacing;

  /// Page animation
  @JsonKey(name: 'page_anim')
  final int pageAnim;

  /// Bold text
  @JsonKey(name: 'text_bold')
  final bool textBold;

  /// Font family
  @JsonKey(name: 'text_font')
  final String? textFont;

  /// Background color
  @JsonKey(name: 'bg_color')
  final String? bgColor;

  /// Text color
  @JsonKey(name: 'text_color')
  final String? textColor;

  /// Padding left
  @JsonKey(name: 'padding_left')
  final int paddingLeft;

  /// Padding right
  @JsonKey(name: 'padding_right')
  final int paddingRight;

  /// Padding top
  @JsonKey(name: 'padding_top')
  final int paddingTop;

  /// Padding bottom
  @JsonKey(name: 'padding_bottom')
  final int paddingBottom;

  /// Auto read speed
  @JsonKey(name: 'auto_read_speed')
  final int autoReadSpeed;

  const ReadingSettings({
    this.textSize = 20,
    this.lineSpacing = 1.5,
    this.paragraphSpacing = 12,
    this.letterSpacing = 0.1,
    this.pageAnim = 0,
    this.textBold = false,
    this.textFont,
    this.bgColor,
    this.textColor,
    this.paddingLeft = 16,
    this.paddingRight = 16,
    this.paddingTop = 16,
    this.paddingBottom = 16,
    this.autoReadSpeed = 10,
  });

  factory ReadingSettings.fromJson(Map<String, dynamic> json) =>
      _$ReadingSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$ReadingSettingsToJson(this);

  ReadingSettings copyWith({
    int? textSize,
    double? lineSpacing,
    int? paragraphSpacing,
    double? letterSpacing,
    int? pageAnim,
    bool? textBold,
    String? textFont,
    String? bgColor,
    String? textColor,
    int? paddingLeft,
    int? paddingRight,
    int? paddingTop,
    int? paddingBottom,
    int? autoReadSpeed,
  }) {
    return ReadingSettings(
      textSize: textSize ?? this.textSize,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      pageAnim: pageAnim ?? this.pageAnim,
      textBold: textBold ?? this.textBold,
      textFont: textFont ?? this.textFont,
      bgColor: bgColor ?? this.bgColor,
      textColor: textColor ?? this.textColor,
      paddingLeft: paddingLeft ?? this.paddingLeft,
      paddingRight: paddingRight ?? this.paddingRight,
      paddingTop: paddingTop ?? this.paddingTop,
      paddingBottom: paddingBottom ?? this.paddingBottom,
      autoReadSpeed: autoReadSpeed ?? this.autoReadSpeed,
    );
  }
}

/// Theme preferences configuration
@JsonSerializable()
class ThemePreferences {
  /// Theme mode (light, dark, auto)
  @JsonKey(name: 'theme_mode')
  final String themeMode;

  /// Primary color
  @JsonKey(name: 'primary_color')
  final String? primaryColor;

  /// Accent color
  @JsonKey(name: 'accent_color')
  final String? accentColor;

  /// Custom theme JSON
  @JsonKey(name: 'custom_theme')
  final String? customTheme;

  /// Use system theme
  @JsonKey(name: 'use_system_theme')
  final bool useSystemTheme;

  const ThemePreferences({
    this.themeMode = 'auto',
    this.primaryColor,
    this.accentColor,
    this.customTheme,
    this.useSystemTheme = true,
  });

  factory ThemePreferences.fromJson(Map<String, dynamic> json) =>
      _$ThemePreferencesFromJson(json);

  Map<String, dynamic> toJson() => _$ThemePreferencesToJson(this);

  ThemePreferences copyWith({
    String? themeMode,
    String? primaryColor,
    String? accentColor,
    String? customTheme,
    bool? useSystemTheme,
  }) {
    return ThemePreferences(
      themeMode: themeMode ?? this.themeMode,
      primaryColor: primaryColor ?? this.primaryColor,
      accentColor: accentColor ?? this.accentColor,
      customTheme: customTheme ?? this.customTheme,
      useSystemTheme: useSystemTheme ?? this.useSystemTheme,
    );
  }
}
