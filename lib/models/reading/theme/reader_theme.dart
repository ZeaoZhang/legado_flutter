import 'package:flutter/material.dart';

/// 阅读器主题配置
///
/// 支持多种预设主题（日间、夜间、护眼、羊皮纸等）
/// 可自定义背景色、文字色、控件色等
class ReaderTheme {
  /// 主题名称
  final String name;

  /// 主题ID（用于持久化）
  final String id;

  /// 背景颜色
  final Color backgroundColor;

  /// 文字颜色
  final Color textColor;

  /// 次要文字颜色（用于页眉页脚）
  final Color secondaryTextColor;

  /// 菜单背景色
  final Color menuBackgroundColor;

  /// 菜单文字颜色
  final Color menuTextColor;

  /// 控件颜色（按钮、滑块等）
  final Color widgetColor;

  /// 分隔线颜色
  final Color dividerColor;

  /// 状态栏亮度（light 或 dark）
  final Brightness statusBarBrightness;

  /// 是否为暗黑模式
  final bool isDark;

  const ReaderTheme({
    required this.name,
    required this.id,
    required this.backgroundColor,
    required this.textColor,
    required this.secondaryTextColor,
    required this.menuBackgroundColor,
    required this.menuTextColor,
    required this.widgetColor,
    required this.dividerColor,
    required this.statusBarBrightness,
    required this.isDark,
  });

  /// 从配置创建主题
  factory ReaderTheme.fromConfig({
    required String name,
    required String id,
    required Color backgroundColor,
    required Color textColor,
    bool? isDark,
  }) {
    // 自动判断是否为暗黑模式
    final bool darkMode = isDark ?? backgroundColor.computeLuminance() < 0.5;

    // 根据背景色亮度自动计算其他颜色
    final Color secondaryText = darkMode
        ? textColor.withValues(alpha: textColor.a * 0.6)
        : textColor.withValues(alpha: textColor.a * 0.7);

    final Color menuBg = darkMode
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.05),
            backgroundColor,
          )
        : Color.alphaBlend(
            Colors.black.withValues(alpha: 0.05),
            backgroundColor,
          );

    final Color widgetColor = darkMode ? Colors.blue[300]! : Colors.blue[700]!;

    final Color dividerColor = darkMode
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.12);

    return ReaderTheme(
      name: name,
      id: id,
      backgroundColor: backgroundColor,
      textColor: textColor,
      secondaryTextColor: secondaryText,
      menuBackgroundColor: menuBg,
      menuTextColor: textColor,
      widgetColor: widgetColor,
      dividerColor: dividerColor,
      statusBarBrightness: darkMode ? Brightness.dark : Brightness.light,
      isDark: darkMode,
    );
  }

  /// 复制并修改主题
  ReaderTheme copyWith({
    String? name,
    String? id,
    Color? backgroundColor,
    Color? textColor,
    Color? secondaryTextColor,
    Color? menuBackgroundColor,
    Color? menuTextColor,
    Color? widgetColor,
    Color? dividerColor,
    Brightness? statusBarBrightness,
    bool? isDark,
  }) {
    return ReaderTheme(
      name: name ?? this.name,
      id: id ?? this.id,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      textColor: textColor ?? this.textColor,
      secondaryTextColor: secondaryTextColor ?? this.secondaryTextColor,
      menuBackgroundColor: menuBackgroundColor ?? this.menuBackgroundColor,
      menuTextColor: menuTextColor ?? this.menuTextColor,
      widgetColor: widgetColor ?? this.widgetColor,
      dividerColor: dividerColor ?? this.dividerColor,
      statusBarBrightness: statusBarBrightness ?? this.statusBarBrightness,
      isDark: isDark ?? this.isDark,
    );
  }

  /// 转换为 JSON
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'id': id,
      'backgroundColor': backgroundColor.toARGB32(),
      'textColor': textColor.toARGB32(),
      'secondaryTextColor': secondaryTextColor.toARGB32(),
      'menuBackgroundColor': menuBackgroundColor.toARGB32(),
      'menuTextColor': menuTextColor.toARGB32(),
      'widgetColor': widgetColor.toARGB32(),
      'dividerColor': dividerColor.toARGB32(),
      'statusBarBrightness': statusBarBrightness.name,
      'isDark': isDark,
    };
  }

  /// 从 JSON 创建
  factory ReaderTheme.fromJson(Map<String, dynamic> json) {
    return ReaderTheme(
      name: json['name'] as String,
      id: json['id'] as String,
      backgroundColor: Color(json['backgroundColor'] as int),
      textColor: Color(json['textColor'] as int),
      secondaryTextColor: Color(json['secondaryTextColor'] as int),
      menuBackgroundColor: Color(json['menuBackgroundColor'] as int),
      menuTextColor: Color(json['menuTextColor'] as int),
      widgetColor: Color(json['widgetColor'] as int),
      dividerColor: Color(json['dividerColor'] as int),
      statusBarBrightness: Brightness.values.firstWhere(
        (Brightness b) => b.name == json['statusBarBrightness'],
        orElse: () => Brightness.light,
      ),
      isDark: json['isDark'] as bool,
    );
  }

  // ===== 预设主题 =====

  /// 日间模式（更柔和的白色）
  static ReaderTheme get light => ReaderTheme.fromConfig(
    name: '日间',
    id: 'light',
    backgroundColor: const Color(0xFFF9F9F9), // 稍微带一点点灰，不刺眼
    textColor: const Color(0xFF222222),
    isDark: false,
  );

  /// 夜间模式（深灰偏蓝，更现代）
  static ReaderTheme get dark => ReaderTheme.fromConfig(
    name: '夜间',
    id: 'dark',
    backgroundColor: const Color(0xFF1E1E24),
    textColor: const Color(0xFFB0B0B5),
    isDark: true,
  );

  /// AMOLED 黑（保持纯黑）
  static ReaderTheme get amoled => ReaderTheme.fromConfig(
    name: 'AMOLED',
    id: 'amoled',
    backgroundColor: const Color(0xFF000000),
    textColor: const Color(0xFFB0B0B0),
    isDark: true,
  );

  /// 护眼模式（更自然的豆沙绿）
  static ReaderTheme get eyeCare => ReaderTheme.fromConfig(
    name: '护眼',
    id: 'eye_care',
    backgroundColor: const Color(0xFFC7EDCC),
    textColor: const Color(0xFF333333),
    isDark: false,
  );

  /// 羊皮纸模式（更有质感的米黄）
  static ReaderTheme get parchment => ReaderTheme.fromConfig(
    name: '羊皮纸',
    id: 'parchment',
    backgroundColor: const Color(0xFFF6EED5), // 暖色调
    textColor: const Color(0xFF5A4635), // 深棕色字
    isDark: false,
  );

  /// 蓝色护眼（清新的淡蓝）
  static ReaderTheme get blueEyeCare => ReaderTheme.fromConfig(
    name: '淡蓝',
    id: 'blue_eye_care',
    backgroundColor: const Color(0xFFDBE6F3),
    textColor: const Color(0xFF223344),
    isDark: false,
  );

  /// [NEW] 静谧夜（深蓝灰，极客风）
  static ReaderTheme get quietNight => ReaderTheme.fromConfig(
    name: '静谧夜',
    id: 'quiet_night',
    backgroundColor: const Color(0xFF232836),
    textColor: const Color(0xFFAABBC3),
    isDark: true,
  );

  /// [NEW] 暖纸（类似Kindle暖光）
  static ReaderTheme get warmPaper => ReaderTheme.fromConfig(
    name: '暖纸',
    id: 'warm_paper',
    backgroundColor: const Color(0xFFF7F1E3),
    textColor: const Color(0xFF423732),
    isDark: false,
  );

  /// 获取所有预设主题
  static List<ReaderTheme> get presetThemes => <ReaderTheme>[
    light,
    dark,
    amoled,
    quietNight, // New
    eyeCare,
    parchment,
    warmPaper, // New
    blueEyeCare,
  ];

  /// 根据 ID 获取预设主题
  static ReaderTheme? getPresetById(String id) {
    try {
      return presetThemes.firstWhere((ReaderTheme t) => t.id == id);
    } catch (e) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReaderTheme &&
        other.id == id &&
        other.name == name &&
        other.backgroundColor == backgroundColor &&
        other.textColor == textColor;
  }

  @override
  int get hashCode {
    return Object.hash(id, name, backgroundColor, textColor);
  }

  @override
  String toString() {
    return 'ReaderTheme(name: $name, id: $id, isDark: $isDark)';
  }
}
