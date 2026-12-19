import 'package:flutter/material.dart';

/// 书籍卡片统一样式常量
///
/// 用于 SearchBookItem、ExploreBookItem、SourceComparisonCard、BookListTile 等组件，
/// 确保全局 UI 风格一致。
class BookCardStyle {
  BookCardStyle._();

  // ==================== 卡片外边距 ====================

  /// 列表模式卡片外边距
  static const EdgeInsets cardMargin = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 6,
  );

  /// 网格模式卡片外边距
  static const EdgeInsets gridCardMargin = EdgeInsets.all(4);

  // ==================== 卡片内边距 ====================

  /// 卡片内边距
  static const EdgeInsets cardPadding = EdgeInsets.all(12);

  /// 紧凑模式内边距
  static const EdgeInsets compactCardPadding = EdgeInsets.all(10);

  // ==================== 封面尺寸 ====================

  /// 列表模式封面宽度
  static const double coverWidth = 72;

  /// 列表模式封面高度（3:4 比例）
  static const double coverHeight = 96;

  /// 紧凑模式封面宽度
  static const double compactCoverWidth = 56;

  /// 紧凑模式封面高度
  static const double compactCoverHeight = 75;

  /// 网格模式封面比例
  static const double gridCoverAspectRatio = 2 / 3;

  // ==================== 圆角 ====================

  /// 卡片圆角
  static const double cardRadius = 12;

  /// 封面圆角
  static const double coverRadius = 8;

  /// 标签/芯片圆角
  static const double chipRadius = 10;

  /// 卡片圆角（BorderRadius）
  static final BorderRadius cardBorderRadius = BorderRadius.circular(
    cardRadius,
  );

  /// 封面圆角（BorderRadius）
  static final BorderRadius coverBorderRadius = BorderRadius.circular(
    coverRadius,
  );

  // ==================== 间距 ====================

  /// 封面与内容之间的间距
  static const double coverContentSpacing = 12;

  /// 行间距（小）
  static const double rowSpacingSmall = 4;

  /// 行间距（中）
  static const double rowSpacingMedium = 6;

  /// 行间距（大）
  static const double rowSpacingLarge = 8;

  /// 图标与文字间距
  static const double iconTextSpacing = 4;

  // ==================== 图标尺寸 ====================

  /// 信息行图标尺寸
  static const double infoIconSize = 14;

  /// 箭头图标尺寸
  static const double chevronIconSize = 20;

  // ==================== 辅助方法 ====================

  /// 获取封面占位符装饰（无封面时）
  static BoxDecoration getCoverPlaceholderDecoration(BuildContext context) {
    final theme = Theme.of(context);
    return BoxDecoration(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: coverBorderRadius,
    );
  }

  /// 获取卡片装饰
  static BoxDecoration? getCardDecoration(
    BuildContext context, {
    bool isHighlighted = false,
  }) {
    if (!isHighlighted) return null;

    final theme = Theme.of(context);
    return BoxDecoration(
      borderRadius: cardBorderRadius,
      border: Border.all(color: theme.colorScheme.primary, width: 2),
    );
  }

  /// 获取副标题文字样式（作者、书源等）
  static TextStyle? getSubtitleStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
  }

  /// 获取信息行图标颜色
  static Color getInfoIconColor(BuildContext context) {
    return Theme.of(context).colorScheme.outline;
  }

  /// 获取箭头图标颜色
  static Color getChevronColor(BuildContext context) {
    return Theme.of(context).colorScheme.outline;
  }
}
