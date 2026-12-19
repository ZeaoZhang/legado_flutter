import 'dart:ui';

/// 主题配置数据模型
class ThemeConfig {
  /// 主题名称
  final String themeName;

  /// 是否为夜间主题
  final bool isNightTheme;

  /// 主色调
  final String primaryColor;

  /// 强调色
  final String accentColor;

  /// 背景色
  final String backgroundColor;

  /// 底部背景色
  final String? bottomBackground;

  /// 状态栏颜色
  final String? statusBarColor;

  /// 导航栏颜色
  final String? navigationBarColor;

  /// 文本颜色
  final String? textColor;

  /// 次要文本颜色
  final String? secondaryTextColor;

  /// 分割线颜色
  final String? dividerColor;

  /// 是否启用自定义CSS
  final bool enableCustomCss;

  /// 自定义CSS内容
  final String? customCss;

  /// 背景图片路径
  final String? backgroundImage;

  /// 背景图片模糊度 (0-25)
  final int backgroundBlur;

  /// 圆角半径
  final double cornerRadius;

  /// 阴影强度
  final double shadowElevation;

  /// 字体缩放比例
  final double fontScale;

  /// 动画持续时间（毫秒）
  final int animationDuration;

  /// 是否启用动画
  final bool enableAnimations;

  /// 创建时间
  final DateTime? createdAt;

  /// 修改时间
  final DateTime? updatedAt;

  const ThemeConfig({
    required this.themeName,
    required this.isNightTheme,
    required this.primaryColor,
    required this.accentColor,
    required this.backgroundColor,
    this.bottomBackground,
    this.statusBarColor,
    this.navigationBarColor,
    this.textColor,
    this.secondaryTextColor,
    this.dividerColor,
    this.enableCustomCss = false,
    this.customCss,
    this.backgroundImage,
    this.backgroundBlur = 0,
    this.cornerRadius = 8.0,
    this.shadowElevation = 2.0,
    this.fontScale = 1.0,
    this.animationDuration = 300,
    this.enableAnimations = true,
    this.createdAt,
    this.updatedAt,
  });

  /// 从JSON创建主题配置
  factory ThemeConfig.fromJson(Map<String, dynamic> json) {
    return ThemeConfig(
      themeName: json['themeName'] ?? '',
      isNightTheme: json['isNightTheme'] ?? false,
      primaryColor: json['primaryColor'] ?? '#795548',
      accentColor: json['accentColor'] ?? '#E53935',
      backgroundColor: json['backgroundColor'] ?? '#F5F5F5',
      bottomBackground: json['bottomBackground'] ?? '#EEEEEE',
      statusBarColor: json['statusBarColor'],
      navigationBarColor: json['navigationBarColor'],
      textColor: json['textColor'],
      secondaryTextColor: json['secondaryTextColor'],
      dividerColor: json['dividerColor'],
      enableCustomCss: json['enableCustomCss'] ?? false,
      customCss: json['customCss'],
      backgroundImage: json['backgroundImage'],
      backgroundBlur: json['backgroundBlur'] ?? 0,
      cornerRadius: (json['cornerRadius'] ?? 8.0).toDouble(),
      shadowElevation: (json['shadowElevation'] ?? 2.0).toDouble(),
      fontScale: (json['fontScale'] ?? 1.0).toDouble(),
      animationDuration: json['animationDuration'] ?? 300,
      enableAnimations: json['enableAnimations'] ?? true,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : DateTime.now(),
    );
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return {
      'themeName': themeName,
      'isNightTheme': isNightTheme,
      'primaryColor': primaryColor,
      'accentColor': accentColor,
      'backgroundColor': backgroundColor,
      'bottomBackground': bottomBackground,
      'statusBarColor': statusBarColor,
      'navigationBarColor': navigationBarColor,
      'textColor': textColor,
      'secondaryTextColor': secondaryTextColor,
      'dividerColor': dividerColor,
      'enableCustomCss': enableCustomCss,
      'customCss': customCss,
      'backgroundImage': backgroundImage,
      'backgroundBlur': backgroundBlur,
      'cornerRadius': cornerRadius,
      'shadowElevation': shadowElevation,
      'fontScale': fontScale,
      'animationDuration': animationDuration,
      'enableAnimations': enableAnimations,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  /// 复制并修改主题配置
  ThemeConfig copyWith({
    String? themeName,
    bool? isNightTheme,
    String? primaryColor,
    String? accentColor,
    String? backgroundColor,
    String? bottomBackground,
    String? statusBarColor,
    String? navigationBarColor,
    String? textColor,
    String? secondaryTextColor,
    String? dividerColor,
    bool? enableCustomCss,
    String? customCss,
    String? backgroundImage,
    int? backgroundBlur,
    double? cornerRadius,
    double? shadowElevation,
    double? fontScale,
    int? animationDuration,
    bool? enableAnimations,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ThemeConfig(
      themeName: themeName ?? this.themeName,
      isNightTheme: isNightTheme ?? this.isNightTheme,
      primaryColor: primaryColor ?? this.primaryColor,
      accentColor: accentColor ?? this.accentColor,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      bottomBackground: bottomBackground ?? this.bottomBackground,
      statusBarColor: statusBarColor ?? this.statusBarColor,
      navigationBarColor: navigationBarColor ?? this.navigationBarColor,
      textColor: textColor ?? this.textColor,
      secondaryTextColor: secondaryTextColor ?? this.secondaryTextColor,
      dividerColor: dividerColor ?? this.dividerColor,
      enableCustomCss: enableCustomCss ?? this.enableCustomCss,
      customCss: customCss ?? this.customCss,
      backgroundImage: backgroundImage ?? this.backgroundImage,
      backgroundBlur: backgroundBlur ?? this.backgroundBlur,
      cornerRadius: cornerRadius ?? this.cornerRadius,
      shadowElevation: shadowElevation ?? this.shadowElevation,
      fontScale: fontScale ?? this.fontScale,
      animationDuration: animationDuration ?? this.animationDuration,
      enableAnimations: enableAnimations ?? this.enableAnimations,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  /// 解析颜色字符串为Color对象
  Color parseColor(String colorString) {
    try {
      String color = colorString.replaceFirst('#', '');
      if (color.length == 6) {
        color = 'FF$color'; // 添加alpha通道
      }
      return Color(int.parse(color, radix: 16));
    } catch (e) {
      return const Color(0xFF000000); // 默认黑色
    }
  }

  /// 获取主色调
  Color get primaryColorValue => parseColor(primaryColor);

  /// 获取强调色
  Color get accentColorValue => parseColor(accentColor);

  /// 获取背景色
  Color get backgroundColorValue => parseColor(backgroundColor);

  /// 获取底部背景色
  Color get bottomBackgroundValue => bottomBackground != null
      ? parseColor(bottomBackground!)
      : backgroundColorValue;

  /// 获取状态栏颜色
  Color? get statusBarColorValue =>
      statusBarColor != null ? parseColor(statusBarColor!) : null;

  /// 获取导航栏颜色
  Color? get navigationBarColorValue =>
      navigationBarColor != null ? parseColor(navigationBarColor!) : null;

  /// 获取文本颜色
  Color? get textColorValue =>
      textColor != null ? parseColor(textColor!) : null;

  /// 获取次要文本颜色
  Color? get secondaryTextColorValue =>
      secondaryTextColor != null ? parseColor(secondaryTextColor!) : null;

  /// 获取分割线颜色
  Color? get dividerColorValue =>
      dividerColor != null ? parseColor(dividerColor!) : null;

  /// 验证主题配置是否有效
  bool validate() {
    try {
      parseColor(primaryColor);
      parseColor(accentColor);
      parseColor(backgroundColor);
      if (bottomBackground != null) parseColor(bottomBackground!);

      if (statusBarColor != null) parseColor(statusBarColor!);
      if (navigationBarColor != null) parseColor(navigationBarColor!);
      if (textColor != null) parseColor(textColor!);
      if (secondaryTextColor != null) parseColor(secondaryTextColor!);
      if (dividerColor != null) parseColor(dividerColor!);

      return themeName.isNotEmpty &&
          backgroundBlur >= 0 &&
          backgroundBlur <= 25 &&
          cornerRadius >= 0 &&
          shadowElevation >= 0 &&
          fontScale > 0 &&
          animationDuration >= 0;
    } catch (e) {
      return false;
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ThemeConfig &&
        other.themeName == themeName &&
        other.isNightTheme == isNightTheme &&
        other.primaryColor == primaryColor &&
        other.accentColor == accentColor &&
        other.backgroundColor == backgroundColor &&
        other.bottomBackground == bottomBackground;
  }

  @override
  int get hashCode {
    return Object.hash(
      themeName,
      isNightTheme,
      primaryColor,
      accentColor,
      backgroundColor,
      bottomBackground,
    );
  }

  @override
  String toString() {
    return 'ThemeConfig(themeName: $themeName, isNightTheme: $isNightTheme)';
  }
}

/// 预定义主题配置
class DefaultThemeConfigs {
  static List<ThemeConfig> get configs => [
    const ThemeConfig(
      themeName: '默认',
      isNightTheme: false,
      primaryColor: '#795548',
      accentColor: '#E53935',
      backgroundColor: '#F5F5F5',
      bottomBackground: '#EEEEEE',
    ),
    const ThemeConfig(
      themeName: '典雅蓝',
      isNightTheme: false,
      primaryColor: '#03A9F4',
      accentColor: '#AD1457',
      backgroundColor: '#F5F5F5',
      bottomBackground: '#EEEEEE',
    ),
    const ThemeConfig(
      themeName: '黑白',
      isNightTheme: true,
      primaryColor: '#303030',
      accentColor: '#E0E0E0',
      backgroundColor: '#424242',
      bottomBackground: '#424242',
    ),
    const ThemeConfig(
      themeName: 'A屏黑',
      isNightTheme: true,
      primaryColor: '#000000',
      accentColor: '#FFFFFF',
      backgroundColor: '#000000',
      bottomBackground: '#000000',
    ),
    const ThemeConfig(
      themeName: '护眼绿',
      isNightTheme: false,
      primaryColor: '#4CAF50',
      accentColor: '#FF5722',
      backgroundColor: '#E8F5E8',
      bottomBackground: '#C8E6C9',
    ),
    const ThemeConfig(
      themeName: '暖橙',
      isNightTheme: false,
      primaryColor: '#FF9800',
      accentColor: '#9C27B0',
      backgroundColor: '#FFF8E1',
      bottomBackground: '#FFECB3',
    ),
  ];
}
