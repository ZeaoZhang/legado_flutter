import 'package:flutter/material.dart';
import 'package:legado_ios/models/read_config.dart';

/// Reading-scene colors shared by the reader menu and chapter list.
///
/// The accent is chosen from the reading background family, while both the
/// accent and its foreground keep enough contrast for small controls.
class ReaderPalette {
  final bool isDark;
  final Color surfaceColor;
  final Color elevatedSurfaceColor;
  final Color borderColor;
  final Color accentColor;
  final Color onAccentColor;
  final Color accentSoftColor;
  final Color textColor;
  final Color secondaryTextColor;
  final Color mutedFillColor;
  final Color shadowColor;
  final Color scrimColor;

  const ReaderPalette({
    required this.isDark,
    required this.surfaceColor,
    required this.elevatedSurfaceColor,
    required this.borderColor,
    required this.accentColor,
    required this.onAccentColor,
    required this.accentSoftColor,
    required this.textColor,
    required this.secondaryTextColor,
    required this.mutedFillColor,
    required this.shadowColor,
    required this.scrimColor,
  });

  factory ReaderPalette.fromConfig(ReadConfig config) {
    final backgroundColor = config.backgroundColor;
    final baseTextColor = config.textColor;
    final isDark = backgroundColor.computeLuminance() < 0.5;
    final neutralAnchor = isDark
        ? const Color(0xFF101214)
        : const Color(0xFFF8FAFC);
    final surfaceColor = Color.lerp(
      backgroundColor,
      neutralAnchor,
      isDark ? 0.22 : 0.30,
    )!;
    final elevatedSurfaceColor = Color.lerp(
      surfaceColor,
      baseTextColor,
      isDark ? 0.08 : 0.04,
    )!;
    final textColor = Color.lerp(
      baseTextColor,
      isDark ? const Color(0xFFF2F3F5) : const Color(0xFF15171A),
      0.08,
    )!;
    final accentColor = _deriveAccent(backgroundColor, isDark);
    final onAccentColor = _bestForeground(accentColor);

    return ReaderPalette(
      isDark: isDark,
      surfaceColor: surfaceColor.withValues(alpha: isDark ? 0.96 : 0.985),
      elevatedSurfaceColor: elevatedSurfaceColor.withValues(
        alpha: isDark ? 0.93 : 0.98,
      ),
      borderColor: textColor.withValues(alpha: isDark ? 0.14 : 0.09),
      accentColor: accentColor,
      onAccentColor: onAccentColor,
      accentSoftColor: accentColor.withValues(alpha: isDark ? 0.18 : 0.11),
      textColor: textColor,
      secondaryTextColor: textColor.withValues(alpha: isDark ? 0.72 : 0.66),
      mutedFillColor: textColor.withValues(alpha: isDark ? 0.08 : 0.05),
      shadowColor: const Color(
        0xFF080A0C,
      ).withValues(alpha: isDark ? 0.28 : 0.10),
      scrimColor: const Color(
        0xFF080A0C,
      ).withValues(alpha: isDark ? 0.30 : 0.18),
    );
  }

  static Color _deriveAccent(Color background, bool isDark) {
    final r = background.r;
    final g = background.g;
    final b = background.b;

    if (r > b * 1.15 && r > g * 0.9) {
      return isDark ? const Color(0xFFF2B84B) : const Color(0xFF864700);
    }
    if (g > r * 1.1 && g > b * 1.1) {
      return isDark ? const Color(0xFF70D8B2) : const Color(0xFF075F40);
    }
    return isDark ? const Color(0xFF78C1FF) : const Color(0xFF1F53CC);
  }

  static Color _bestForeground(Color background) {
    const darkForeground = Color(0xFF101214);
    const lightForeground = Color(0xFFF7F9FC);
    return contrastRatio(background, darkForeground) >=
            contrastRatio(background, lightForeground)
        ? darkForeground
        : lightForeground;
  }

  static double contrastRatio(Color first, Color second) {
    final lighter = first.computeLuminance() >= second.computeLuminance()
        ? first.computeLuminance()
        : second.computeLuminance();
    final darker = first.computeLuminance() < second.computeLuminance()
        ? first.computeLuminance()
        : second.computeLuminance();
    return (lighter + 0.05) / (darker + 0.05);
  }
}
