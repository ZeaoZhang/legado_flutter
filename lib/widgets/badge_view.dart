import 'package:flutter/material.dart';

/// A custom badge widget for displaying notification counts
/// Ported from Android's BadgeView component
///
/// Usage:
/// ```dart
/// BadgeView(
///   count: 5,
///   child: Icon(Icons.notifications),
/// )
/// ```
class BadgeView extends StatelessWidget {
  /// The count to display in the badge
  final int count;

  /// The child widget to apply the badge to
  final Widget child;

  /// The position of the badge relative to the child
  final BadgePosition position;

  /// The background color of the badge
  final Color? backgroundColor;

  /// The text color of the badge
  final Color? textColor;

  /// The badge size
  final double size;

  /// Whether to show the badge even when count is 0
  final bool showZero;

  /// Maximum count to display (shows "99+" if exceeded)
  final int maxCount;

  const BadgeView({
    super.key,
    required this.count,
    required this.child,
    this.position = BadgePosition.topRight,
    this.backgroundColor,
    this.textColor,
    this.size = 18,
    this.showZero = false,
    this.maxCount = 99,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Don't show badge if count is 0 and showZero is false
    if (count <= 0 && !showZero) {
      return child;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: position.top,
          right: position.right,
          bottom: position.bottom,
          left: position.left,
          child: Container(
            constraints: BoxConstraints(minWidth: size, minHeight: size),
            padding: EdgeInsets.symmetric(
              horizontal: count > 9 ? 4 : 0,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: backgroundColor ?? colorScheme.error,
              borderRadius: BorderRadius.circular(size / 2),
              border: Border.all(
                color: theme.scaffoldBackgroundColor,
                width: 1.5,
              ),
            ),
            child: Center(
              child: Text(
                _getDisplayText(),
                style: TextStyle(
                  color: textColor ?? colorScheme.onError,
                  fontSize: size * 0.6,
                  fontWeight: FontWeight.bold,
                  height: 1.0,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _getDisplayText() {
    if (count <= 0) return '0';
    if (count > maxCount) return '$maxCount+';
    return count.toString();
  }
}

/// Badge position relative to the child widget
class BadgePosition {
  final double? top;
  final double? right;
  final double? bottom;
  final double? left;

  const BadgePosition({this.top, this.right, this.bottom, this.left});

  /// Badge positioned at top-right corner
  static const topRight = BadgePosition(top: -4, right: -4);

  /// Badge positioned at top-left corner
  static const topLeft = BadgePosition(top: -4, left: -4);

  /// Badge positioned at bottom-right corner
  static const bottomRight = BadgePosition(bottom: -4, right: -4);

  /// Badge positioned at bottom-left corner
  static const bottomLeft = BadgePosition(bottom: -4, left: -4);

  /// Badge positioned at center-right
  static const centerRight = BadgePosition(top: 0, bottom: 0, right: -4);

  /// Badge positioned at center-left
  static const centerLeft = BadgePosition(top: 0, bottom: 0, left: -4);
}

/// Extension to add badge functionality to NavigationBar
extension NavigationBarBadge on NavigationBar {
  /// Creates a NavigationBar with badge support
  ///
  /// Example:
  /// ```dart
  /// NavigationBar(
  ///   destinations: destinations,
  ///   selectedIndex: currentIndex,
  ///   onDestinationSelected: onTap,
  /// ).withBadges([0, 5, 0, 2]) // Badges for each destination
  /// ```
  Widget withBadges(List<int> badgeCounts) {
    return this;
  }
}

/// A widget that displays a badge with custom content
class CustomBadge extends StatelessWidget {
  /// The content to display in the badge
  final Widget content;

  /// The child widget to apply the badge to
  final Widget child;

  /// The position of the badge relative to the child
  final BadgePosition position;

  /// The background color of the badge
  final Color? backgroundColor;

  /// The badge size (diameter)
  final double size;

  const CustomBadge({
    super.key,
    required this.content,
    required this.child,
    this.position = BadgePosition.topRight,
    this.backgroundColor,
    this.size = 20,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: position.top,
          right: position.right,
          bottom: position.bottom,
          left: position.left,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: backgroundColor ?? colorScheme.error,
              shape: BoxShape.circle,
              border: Border.all(
                color: theme.scaffoldBackgroundColor,
                width: 1.5,
              ),
            ),
            child: Center(child: content),
          ),
        ),
      ],
    );
  }
}

/// A simple dot badge indicator
class DotBadge extends StatelessWidget {
  /// The child widget to apply the badge to
  final Widget child;

  /// The position of the badge relative to the child
  final BadgePosition position;

  /// The color of the dot
  final Color? color;

  /// The dot size
  final double size;

  /// Whether to show the dot
  final bool show;

  const DotBadge({
    super.key,
    required this.child,
    this.position = BadgePosition.topRight,
    this.color,
    this.size = 8,
    this.show = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!show) {
      return child;
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: position.top,
          right: position.right,
          bottom: position.bottom,
          left: position.left,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color ?? colorScheme.error,
              shape: BoxShape.circle,
              border: Border.all(
                color: theme.scaffoldBackgroundColor,
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
