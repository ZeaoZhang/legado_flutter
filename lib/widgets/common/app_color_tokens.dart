import 'package:flutter/material.dart';

/// 应用颜色令牌 - 提供动态主题颜色
///
/// 使用方法：
/// ```dart
/// final tokens = AppColorTokens.of(context);
/// Color primary = tokens.primary;
/// ```
class AppColorTokens extends ThemeExtension<AppColorTokens> {
  /// 主色调 - 用于强调、高亮、TabBar 选中等
  final Color primary;

  /// 副标题/次要文字颜色
  final Color subtitleText;

  /// 分隔线颜色
  final Color separator;

  /// 列表背景颜色
  final Color listBackground;

  /// 卡片背景颜色
  final Color cardBackground;

  /// 系统灰色（用于图标、禁用状态等）
  final Color systemGray;

  /// 系统灰色2（较浅）
  final Color systemGray2;

  /// 系统灰色3（更浅）
  final Color systemGray3;

  /// 系统灰色5（非常浅，用于背景）
  final Color systemGray5;

  /// Chevron/箭头颜色
  final Color chevron;

  /// 错误/危险色（用于删除、警告等）
  final Color error;

  /// 成功色
  final Color success;

  /// 警告色
  final Color warning;

  /// 信息提示色 (iOS Blue)
  final Color info;

  /// 成功浅色背景（用于成功提示背景）
  final Color successLight;

  /// 错误浅色背景（用于错误提示背景）
  final Color errorLight;

  /// 警告浅色背景（用于警告提示背景）
  final Color warningLight;

  /// 破坏性操作色（用于删除确认等）
  final Color destructive;

  /// 第二层背景色（用于导航栏、Tab栏等）
  final Color secondaryBackground;

  /// 第三层背景色（用于弹窗、底部菜单等）
  final Color tertiaryBackground;

  /// 非激活/禁用状态颜色
  final Color inactive;

  const AppColorTokens({
    required this.primary,
    required this.subtitleText,
    required this.separator,
    required this.listBackground,
    required this.cardBackground,
    required this.systemGray,
    required this.systemGray2,
    required this.systemGray3,
    required this.systemGray5,
    required this.chevron,
    required this.error,
    required this.success,
    required this.warning,
    required this.info,
    required this.successLight,
    required this.errorLight,
    required this.warningLight,
    required this.destructive,
    required this.secondaryBackground,
    required this.tertiaryBackground,
    required this.inactive,
  });

  /// 从 context 获取颜色令牌
  static AppColorTokens of(BuildContext context) {
    final extension = Theme.of(context).extension<AppColorTokens>();
    if (extension != null) return extension;

    // 降级处理：从 Theme 推断
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;

    return AppColorTokens(
      primary: colorScheme.primary,
      subtitleText: colorScheme.onSurface.withValues(alpha: 0.6),
      separator: isDark ? const Color(0xFF38383A) : const Color(0xFFC6C6C8),
      listBackground: isDark
          ? const Color(0xFF1C1C1E)
          : const Color(0xFFF2F2F7),
      cardBackground: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      systemGray: isDark ? Colors.white60 : const Color(0xFF8E8E93),
      systemGray2: isDark ? Colors.white38 : const Color(0xFFAEAEB2),
      systemGray3: isDark ? Colors.white24 : const Color(0xFFC7C7CC),
      systemGray5: isDark ? Colors.white10 : const Color(0xFFE5E5EA),
      chevron: colorScheme.onSurface.withValues(alpha: 0.3),
      error: isDark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30),
      success: isDark ? const Color(0xFF30D158) : const Color(0xFF34C759),
      warning: isDark ? const Color(0xFFFF9F0A) : const Color(0xFFFF9500),
      info: isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF),
      successLight: isDark ? const Color(0xFF1B3D1F) : const Color(0xFFE8F5E9),
      errorLight: isDark ? const Color(0xFF3D1B1B) : const Color(0xFFFFEBEE),
      warningLight: isDark ? const Color(0xFF3D2E1B) : const Color(0xFFFFF3E0),
      destructive: isDark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30),
      secondaryBackground: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      tertiaryBackground: isDark ? const Color(0xFF2C2C2E) : Colors.white,
      inactive: isDark ? Colors.white54 : const Color(0xFF8E8E93),
    );
  }

  /// 浅色主题默认值
  static AppColorTokens light(Color primary) {
    return AppColorTokens(
      primary: primary,
      subtitleText: const Color(0xFF8E8E93),
      separator: const Color(0xFFC6C6C8),
      listBackground: const Color(0xFFF2F2F7),
      cardBackground: Colors.white,
      systemGray: const Color(0xFF8E8E93),
      systemGray2: const Color(0xFFAEAEB2),
      systemGray3: const Color(0xFFC7C7CC),
      systemGray5: const Color(0xFFE5E5EA),
      chevron: const Color(0xFFC7C7CC),
      error: const Color(0xFFFF3B30),
      success: const Color(0xFF34C759),
      warning: const Color(0xFFFF9500),
      info: const Color(0xFF007AFF),
      successLight: const Color(0xFFE8F5E9),
      errorLight: const Color(0xFFFFEBEE),
      warningLight: const Color(0xFFFFF3E0),
      destructive: const Color(0xFFFF3B30),
      secondaryBackground: Colors.white,
      tertiaryBackground: Colors.white,
      inactive: const Color(0xFF8E8E93),
    );
  }

  /// 深色主题默认值
  static AppColorTokens dark(Color primary) {
    return AppColorTokens(
      primary: primary,
      subtitleText: Colors.white60,
      separator: const Color(0xFF38383A),
      listBackground: const Color(0xFF000000),
      cardBackground: const Color(0xFF1C1C1E),
      systemGray: Colors.white60,
      systemGray2: Colors.white38,
      systemGray3: Colors.white24,
      systemGray5: Colors.white10,
      chevron: Colors.white24,
      error: const Color(0xFFFF453A),
      success: const Color(0xFF30D158),
      warning: const Color(0xFFFF9F0A),
      info: const Color(0xFF0A84FF),
      successLight: const Color(0xFF1B3D1F),
      errorLight: const Color(0xFF3D1B1B),
      warningLight: const Color(0xFF3D2E1B),
      destructive: const Color(0xFFFF453A),
      secondaryBackground: const Color(0xFF1C1C1E),
      tertiaryBackground: const Color(0xFF2C2C2E),
      inactive: Colors.white54,
    );
  }

  @override
  AppColorTokens copyWith({
    Color? primary,
    Color? subtitleText,
    Color? separator,
    Color? listBackground,
    Color? cardBackground,
    Color? systemGray,
    Color? systemGray2,
    Color? systemGray3,
    Color? systemGray5,
    Color? chevron,
    Color? error,
    Color? success,
    Color? warning,
    Color? info,
    Color? successLight,
    Color? errorLight,
    Color? warningLight,
    Color? destructive,
    Color? secondaryBackground,
    Color? tertiaryBackground,
    Color? inactive,
  }) {
    return AppColorTokens(
      primary: primary ?? this.primary,
      subtitleText: subtitleText ?? this.subtitleText,
      separator: separator ?? this.separator,
      listBackground: listBackground ?? this.listBackground,
      cardBackground: cardBackground ?? this.cardBackground,
      systemGray: systemGray ?? this.systemGray,
      systemGray2: systemGray2 ?? this.systemGray2,
      systemGray3: systemGray3 ?? this.systemGray3,
      systemGray5: systemGray5 ?? this.systemGray5,
      chevron: chevron ?? this.chevron,
      error: error ?? this.error,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      successLight: successLight ?? this.successLight,
      errorLight: errorLight ?? this.errorLight,
      warningLight: warningLight ?? this.warningLight,
      destructive: destructive ?? this.destructive,
      secondaryBackground: secondaryBackground ?? this.secondaryBackground,
      tertiaryBackground: tertiaryBackground ?? this.tertiaryBackground,
      inactive: inactive ?? this.inactive,
    );
  }

  @override
  AppColorTokens lerp(AppColorTokens? other, double t) {
    if (other is! AppColorTokens) return this;
    return AppColorTokens(
      primary: Color.lerp(primary, other.primary, t)!,
      subtitleText: Color.lerp(subtitleText, other.subtitleText, t)!,
      separator: Color.lerp(separator, other.separator, t)!,
      listBackground: Color.lerp(listBackground, other.listBackground, t)!,
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      systemGray: Color.lerp(systemGray, other.systemGray, t)!,
      systemGray2: Color.lerp(systemGray2, other.systemGray2, t)!,
      systemGray3: Color.lerp(systemGray3, other.systemGray3, t)!,
      systemGray5: Color.lerp(systemGray5, other.systemGray5, t)!,
      chevron: Color.lerp(chevron, other.chevron, t)!,
      error: Color.lerp(error, other.error, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      successLight: Color.lerp(successLight, other.successLight, t)!,
      errorLight: Color.lerp(errorLight, other.errorLight, t)!,
      warningLight: Color.lerp(warningLight, other.warningLight, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      secondaryBackground: Color.lerp(
        secondaryBackground,
        other.secondaryBackground,
        t,
      )!,
      tertiaryBackground: Color.lerp(
        tertiaryBackground,
        other.tertiaryBackground,
        t,
      )!,
      inactive: Color.lerp(inactive, other.inactive, t)!,
    );
  }
}
