import 'package:flutter/material.dart';
import 'package:legado_ios/models/read_config.dart';

/// Theme-aware colors for reader controls rendered above the reading canvas.
///
/// Reader chrome deliberately follows [ReadConfig] instead of the application
/// theme so menus, status labels, loading states, and recovery actions remain
/// coherent with custom reader colors and wallpapers.
class ReaderChromePalette {
  static const double minimumTextContrast = 4.5;
  static const double minimumControlContrast = 3.0;

  final bool isDark;
  final Color backgroundColor;
  final Color surfaceColor;
  final Color elevatedSurfaceColor;
  final Color borderColor;
  final Color accentColor;
  final Color onAccentColor;
  final Color accentSoftColor;
  final Color onAccentSoftColor;
  final Color destructiveColor;
  final Color destructiveSoftColor;
  final Color onDestructiveSoftColor;
  final Color textColor;
  final Color secondaryTextColor;
  final Color mutedFillColor;
  final Color scrimColor;
  final Color shadowColor;

  const ReaderChromePalette({
    required this.isDark,
    required this.backgroundColor,
    required this.surfaceColor,
    required this.elevatedSurfaceColor,
    required this.borderColor,
    required this.accentColor,
    required this.onAccentColor,
    required this.accentSoftColor,
    required this.onAccentSoftColor,
    required this.destructiveColor,
    required this.destructiveSoftColor,
    required this.onDestructiveSoftColor,
    required this.textColor,
    required this.secondaryTextColor,
    required this.mutedFillColor,
    required this.scrimColor,
    required this.shadowColor,
  });

  factory ReaderChromePalette.fromConfig(ReadConfig config) {
    final backgroundColor = _opaque(config.backgroundColor);
    final baseTextColor = _opaque(config.textColor);
    // 0.179 is the WCAG crossover where black and white have equal contrast.
    final isDark = backgroundColor.computeLuminance() < 0.179;
    final surfaceAnchor = isDark ? Colors.black : Colors.white;
    final surfaceColor = Color.lerp(
      backgroundColor,
      surfaceAnchor,
      isDark ? 0.22 : 0.30,
    )!;
    final elevatedSurfaceColor = Color.lerp(
      surfaceColor,
      baseTextColor,
      isDark ? 0.08 : 0.04,
    )!;
    final baseChromeBackgrounds = <Color>[
      backgroundColor,
      surfaceColor,
      elevatedSurfaceColor,
    ];
    final primaryCandidate = Color.lerp(
      baseTextColor,
      isDark ? Colors.white : Colors.black,
      0.08,
    )!;
    var textColor = _ensureContrastAgainstAll(
      primaryCandidate,
      baseChromeBackgrounds,
      minimumRatio: minimumTextContrast,
    );
    var accentColor = _ensureContrastAgainstAll(
      _deriveAccent(backgroundColor, isDark),
      baseChromeBackgrounds,
      minimumRatio: minimumTextContrast,
    );
    var accentSoftColor = Color.alphaBlend(
      accentColor.withValues(alpha: isDark ? 0.18 : 0.12),
      surfaceColor,
    );
    textColor = _ensureContrastAgainstAll(textColor, [
      ...baseChromeBackgrounds,
      accentSoftColor,
    ], minimumRatio: minimumTextContrast);
    final mutedFillColor = Color.alphaBlend(
      textColor.withValues(alpha: isDark ? 0.08 : 0.05),
      surfaceColor,
    );
    final chromeFillBackgrounds = <Color>[
      ...baseChromeBackgrounds,
      mutedFillColor,
    ];
    accentColor = _ensureContrastAgainstAll(
      accentColor,
      chromeFillBackgrounds,
      minimumRatio: minimumTextContrast,
    );
    accentSoftColor = Color.alphaBlend(
      accentColor.withValues(alpha: isDark ? 0.18 : 0.12),
      surfaceColor,
    );
    final actualChromeBackgrounds = <Color>[
      ...chromeFillBackgrounds,
      accentSoftColor,
    ];
    textColor = _ensureContrastAgainstAll(
      textColor,
      actualChromeBackgrounds,
      minimumRatio: minimumTextContrast,
    );
    final secondaryTextColor = _ensureContrastAgainstAll(
      Color.lerp(textColor, surfaceColor, 0.28)!,
      actualChromeBackgrounds,
      minimumRatio: minimumTextContrast,
    );
    final onAccentColor = ensureContrast(
      _bestEndpointFor(accentColor),
      accentColor,
      minimumRatio: minimumTextContrast,
    );
    final onAccentSoftColor = _ensureContrastAgainstAll(textColor, [
      accentSoftColor,
    ], minimumRatio: minimumTextContrast);
    final destructiveColor = _ensureContrastAgainstAll(
      isDark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30),
      actualChromeBackgrounds,
      minimumRatio: minimumTextContrast,
    );
    final destructiveSoftColor = Color.alphaBlend(
      destructiveColor.withValues(alpha: isDark ? 0.18 : 0.12),
      elevatedSurfaceColor,
    );
    final onDestructiveSoftColor = _ensureContrastAgainstAll(destructiveColor, [
      destructiveSoftColor,
    ], minimumRatio: minimumControlContrast);

    return ReaderChromePalette(
      isDark: isDark,
      backgroundColor: backgroundColor,
      surfaceColor: surfaceColor,
      elevatedSurfaceColor: elevatedSurfaceColor,
      borderColor: _ensureContrastAgainstAll(
        Color.lerp(textColor, surfaceColor, 0.72)!,
        actualChromeBackgrounds,
        minimumRatio: minimumControlContrast,
      ),
      accentColor: accentColor,
      onAccentColor: onAccentColor,
      accentSoftColor: accentSoftColor,
      onAccentSoftColor: onAccentSoftColor,
      destructiveColor: destructiveColor,
      destructiveSoftColor: destructiveSoftColor,
      onDestructiveSoftColor: onDestructiveSoftColor,
      textColor: textColor,
      secondaryTextColor: secondaryTextColor,
      mutedFillColor: mutedFillColor,
      scrimColor: Colors.black.withValues(alpha: isDark ? 0.46 : 0.24),
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.28 : 0.10),
    );
  }

  /// Returns the WCAG contrast ratio after compositing [foreground] over
  /// [background].
  static double contrastRatio(Color foreground, Color background) {
    final opaqueBackground = _opaque(background);
    final opaqueForeground = Color.alphaBlend(foreground, opaqueBackground);
    final foregroundLuminance = opaqueForeground.computeLuminance();
    final backgroundLuminance = opaqueBackground.computeLuminance();
    final lighter = foregroundLuminance > backgroundLuminance
        ? foregroundLuminance
        : backgroundLuminance;
    final darker = foregroundLuminance > backgroundLuminance
        ? backgroundLuminance
        : foregroundLuminance;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Minimally moves [foreground] toward black or white until it reaches the
  /// requested contrast. This keeps custom reader colors recognizable while
  /// guaranteeing readable chrome.
  static Color ensureContrast(
    Color foreground,
    Color background, {
    required double minimumRatio,
  }) {
    final opaqueBackground = _opaque(background);
    final opaqueForeground = Color.alphaBlend(foreground, opaqueBackground);
    if (contrastRatio(opaqueForeground, opaqueBackground) >= minimumRatio) {
      return opaqueForeground;
    }

    final endpoint = _bestEndpointFor(opaqueBackground);
    var lower = 0.0;
    var upper = 1.0;
    for (var iteration = 0; iteration < 24; iteration++) {
      final amount = (lower + upper) / 2;
      final candidate = Color.lerp(opaqueForeground, endpoint, amount)!;
      if (contrastRatio(candidate, opaqueBackground) >= minimumRatio) {
        upper = amount;
      } else {
        lower = amount;
      }
    }
    return Color.lerp(opaqueForeground, endpoint, upper)!;
  }

  static Color _ensureContrastAgainstAll(
    Color foreground,
    List<Color> backgrounds, {
    required double minimumRatio,
  }) {
    final opaqueForeground = _opaque(foreground);
    if (backgrounds.every(
      (background) =>
          contrastRatio(opaqueForeground, background) >= minimumRatio,
    )) {
      return opaqueForeground;
    }

    final blackMinimum = backgrounds
        .map((background) => contrastRatio(Colors.black, background))
        .reduce((left, right) => left < right ? left : right);
    final whiteMinimum = backgrounds
        .map((background) => contrastRatio(Colors.white, background))
        .reduce((left, right) => left < right ? left : right);
    final endpoint = blackMinimum >= whiteMinimum ? Colors.black : Colors.white;
    var lower = 0.0;
    var upper = 1.0;
    for (var iteration = 0; iteration < 24; iteration++) {
      final amount = (lower + upper) / 2;
      final candidate = Color.lerp(opaqueForeground, endpoint, amount)!;
      if (backgrounds.every(
        (background) => contrastRatio(candidate, background) >= minimumRatio,
      )) {
        upper = amount;
      } else {
        lower = amount;
      }
    }
    return Color.lerp(opaqueForeground, endpoint, upper)!;
  }

  static Color _deriveAccent(Color background, bool isDark) {
    final r = background.r;
    final g = background.g;
    final b = background.b;
    if ((r - g).abs() < 0.07 && (r - b).abs() < 0.07 && (g - b).abs() < 0.07) {
      return isDark ? const Color(0xFFE1E1E1) : const Color(0xFF303030);
    }

    if (r > b * 1.15 && r > g * 0.9) {
      return isDark ? const Color(0xFFE8A838) : const Color(0xFFCC7700);
    }
    if (g > r * 1.1 && g > b * 1.1) {
      return isDark ? const Color(0xFF5EC4A0) : const Color(0xFF1A8C5E);
    }
    return isDark ? const Color(0xFF78C1FF) : const Color(0xFF2F6BFF);
  }

  static Color _bestEndpointFor(Color background) {
    return contrastRatio(Colors.black, background) >=
            contrastRatio(Colors.white, background)
        ? Colors.black
        : Colors.white;
  }

  static Color _opaque(Color color) => Color.alphaBlend(color, Colors.white);
}
