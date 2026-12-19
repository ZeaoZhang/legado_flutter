import 'package:flutter/material.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

/// Adapts Material controls embedded in reader chrome to the selected paper.
class ReaderPanelTheme extends StatelessWidget {
  const ReaderPanelTheme({
    super.key,
    required this.palette,
    required this.child,
  });

  final ReaderChromePalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme.copyWith(
      brightness: palette.isDark ? Brightness.dark : Brightness.light,
      surface: palette.surfaceColor,
      surfaceContainerLowest: palette.surfaceColor,
      surfaceContainerLow: palette.elevatedSurfaceColor,
      surfaceContainer: palette.elevatedSurfaceColor,
      surfaceContainerHigh: palette.mutedFillColor,
      surfaceContainerHighest: palette.mutedFillColor,
      onSurface: palette.textColor,
      onSurfaceVariant: palette.secondaryTextColor,
      primary: palette.accentColor,
      onPrimary: palette.onAccentColor,
      primaryContainer: palette.accentSoftColor,
      onPrimaryContainer: palette.onAccentSoftColor,
      secondary: palette.accentColor,
      onSecondary: palette.onAccentColor,
      secondaryContainer: palette.accentSoftColor,
      onSecondaryContainer: palette.onAccentSoftColor,
      outline: palette.borderColor,
      outlineVariant: palette.borderColor,
      error: palette.destructiveColor,
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: scheme,
        textTheme: theme.textTheme.apply(
          bodyColor: palette.textColor,
          displayColor: palette.textColor,
        ),
        iconTheme: theme.iconTheme.copyWith(color: palette.secondaryTextColor),
        canvasColor: palette.surfaceColor,
        cardColor: palette.elevatedSurfaceColor,
        listTileTheme: theme.listTileTheme.copyWith(
          textColor: palette.textColor,
          iconColor: palette.textColor,
          selectedColor: palette.textColor,
        ),
        popupMenuTheme: theme.popupMenuTheme.copyWith(
          color: palette.elevatedSurfaceColor,
          surfaceTintColor: Colors.transparent,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final style =
                theme.popupMenuTheme.labelTextStyle?.resolve(states) ??
                theme.textTheme.labelLarge;
            final color = states.contains(WidgetState.disabled)
                ? palette.secondaryTextColor
                : palette.textColor;
            return (style ?? const TextStyle()).copyWith(color: color);
          }),
        ),
      ),
      child: child,
    );
  }
}
