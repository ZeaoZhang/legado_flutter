import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Service for building Material ThemeData from CustomTheme configurations
class ThemeBuilderService {
  /// The black or white foreground with the higher contrast on [fill].
  static Color contrastingForeground(Color fill) =>
      fill.computeLuminance() >= 0.1791287847 ? Colors.black : Colors.white;

  /// Keep the preferred ink when it is readable on all the given surfaces.
  static Color surfaceForeground(Color preferred, List<Color> surfaces) {
    double lowestContrast(Color foreground) {
      var lowest = double.infinity;
      for (final surface in surfaces) {
        final a =
            (foreground.a == 1
                    ? foreground
                    : Color.alphaBlend(foreground, surface))
                .computeLuminance();
        final b = surface.computeLuminance();
        final ratio = a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
        if (ratio < lowest) lowest = ratio;
      }
      return lowest;
    }

    if (lowestContrast(preferred) >= 4.5) return preferred;
    return lowestContrast(Colors.black) >= lowestContrast(Colors.white)
        ? Colors.black
        : Colors.white;
  }

  /// Build a complete ThemeData from a CustomTheme
  static ThemeData buildThemeData(CustomTheme theme) {
    final colors = theme.colors;
    final typography = theme.typography;
    final spacing = theme.spacing;
    final effects = theme.effects;

    final brightness = theme.isDark ? Brightness.dark : Brightness.light;
    Color ink(double opacity) => Color.alphaBlend(
      colors.onSurface.withValues(alpha: opacity),
      colors.surface,
    );
    final rule = colors.divider ?? ink(0.13);
    final control = ink(0.055);
    final selected = ink(0.11);
    final navigationSurface = colors.navigationBar ?? colors.background;
    final inactiveNavigation = surfaceForeground(
      Color.alphaBlend(
        colors.onSurface.withValues(alpha: 0.70),
        navigationSurface,
      ),
      [navigationSurface],
    );
    final tooltipFill = theme.isDark ? colors.surface : colors.onSurface;
    final tooltipInk = contrastingForeground(tooltipFill);
    final muted = surfaceForeground(ink(theme.isDark ? 0.70 : 0.71), [
      colors.background,
      colors.surface,
      colors.cardBackground ?? control,
      colors.dialogBackground ?? colors.surface,
      selected,
    ]);
    // Keep the configured primary for fills; use readable ink on unfilled actions.
    final action = surfaceForeground(colors.primary, [
      colors.background,
      colors.surface,
      colors.cardBackground ?? control,
      colors.dialogBackground ?? colors.surface,
      colors.navigationBar ?? colors.surface,
      selected,
    ]);
    final highContrast = theme.id == 'preset_high_contrast';
    final fieldFocus = highContrast
        ? colors.onSurface
        : surfaceForeground(colors.primary, [control]);
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(spacing.borderRadius),
      borderSide: highContrast
          ? BorderSide(color: colors.onSurface)
          : BorderSide.none,
    );
    final isNeutral =
        HSLColor.fromColor(colors.primary).saturation == 0 &&
        HSLColor.fromColor(colors.secondary).saturation == 0;
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: colors.primary,
          brightness: brightness,
          dynamicSchemeVariant: isNeutral
              ? DynamicSchemeVariant.monochrome
              : DynamicSchemeVariant.tonalSpot,
        ).copyWith(
          primary: colors.primary,
          primaryContainer: isNeutral ? selected : null,
          onPrimaryContainer: isNeutral ? colors.onSurface : null,
          secondary: colors.secondary,
          secondaryContainer: isNeutral ? selected : null,
          onSecondaryContainer: isNeutral ? colors.onSurface : null,
          surface: colors.surface,
          surfaceDim: ink(0.08),
          surfaceBright: colors.surface,
          surfaceContainerLowest: colors.surface,
          surfaceContainerLow: ink(0.035),
          surfaceContainer: control,
          surfaceContainerHigh: ink(0.085),
          surfaceContainerHighest: selected,
          surfaceTint: Colors.transparent,
          outline: ink(0.53),
          outlineVariant: rule,
          error: colors.error,
          onPrimary: colors.onPrimary,
          onSecondary: colors.onSecondary,
          onError: colors.onError,
          onSurface: colors.onSurface,
          onSurfaceVariant: muted,
        );

    // Build text theme
    final textTheme = _buildTextTheme(colorScheme, typography);
    final baseCupertinoTextTheme = const CupertinoTextThemeData();
    final tokens =
        (theme.isDark
                ? AppColorTokens.dark(action)
                : AppColorTokens.light(action))
            .copyWith(
              subtitleText: muted,
              separator: rule,
              listBackground: colors.background,
              cardBackground: colors.cardBackground ?? control,
              systemGray: muted,
              systemGray2: ink(0.54),
              systemGray3: ink(0.35),
              systemGray5: selected,
              chevron: ink(0.53),
              error: colors.error,
              destructive: colors.error,
              info: action,
              secondaryBackground: colors.navigationBar ?? colors.background,
              tertiaryBackground: colors.dialogBackground ?? colors.surface,
              inactive: inactiveNavigation,
            );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      brightness: brightness,

      // Typography
      textTheme: textTheme,
      fontFamily: typography.fontFamily,

      // AppBar theme
      appBarTheme: AppBarThemeData(
        backgroundColor: colors.background,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: colors.onSurface, size: 22),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: colors.statusBar ?? colors.background,
          statusBarIconBrightness: theme.isDark
              ? Brightness.light
              : Brightness.dark,
          statusBarBrightness: theme.isDark
              ? Brightness.dark
              : Brightness.light,
        ),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: colors.onSurface,
          fontSize: 18 * typography.fontScale,
          fontWeight: FontWeight.w600,
        ),
      ),

      // Card theme
      cardTheme: CardThemeData(
        color: tokens.cardBackground,
        surfaceTintColor: Colors.transparent,
        elevation: effects.enableShadows ? spacing.cardElevation : 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.borderRadius),
        ),
        margin: EdgeInsets.all(spacing.baseUnit),
      ),

      // Button themes
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: effects.enableShadows ? spacing.buttonElevation : 0,
          backgroundColor: control,
          foregroundColor: colors.onSurface,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(spacing.borderRadius),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.baseUnit * 2,
            vertical: spacing.baseUnit * 1.5,
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(spacing.borderRadius),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.baseUnit * 2,
            vertical: spacing.baseUnit * 1.5,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: action,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: rule),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(spacing.borderRadius),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.baseUnit * 2,
            vertical: spacing.baseUnit * 1.5,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: action,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(spacing.borderRadius),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.baseUnit * 2,
            vertical: spacing.baseUnit * 1.5,
          ),
        ),
      ),

      // Functional hints and keyboard focus use the same palette across routes.
      tooltipTheme: TooltipThemeData(
        constraints: const BoxConstraints(maxWidth: 280, minHeight: 32),
        textStyle: textTheme.bodySmall?.copyWith(color: tooltipInk),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: tooltipFill,
          borderRadius: BorderRadius.circular(spacing.borderRadius),
          border: Border.all(color: tooltipInk.withValues(alpha: 0.25)),
        ),
      ),
      // Input decoration theme
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: control,
        hintStyle: textTheme.bodyMedium?.copyWith(color: muted),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: fieldFocus, width: 2),
        ),
        errorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.error, width: 1.5),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: spacing.baseUnit * 2,
          vertical: spacing.baseUnit * 1.5,
        ),
      ),

      // Dialog theme
      dialogTheme: DialogThemeData(
        backgroundColor: colors.dialogBackground ?? colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: effects.enableShadows ? spacing.dialogElevation : 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.borderRadius * 2),
        ),
        titleTextStyle: textTheme.headlineSmall?.copyWith(
          color: colors.onSurface,
          fontWeight: typography.headingFontWeight,
        ),
      ),

      // Bottom sheet theme
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.tertiaryBackground,
        surfaceTintColor: Colors.transparent,
        dragHandleSize: const Size(28, 3),
        dragHandleColor: tokens.chevron,
        elevation: effects.enableShadows ? spacing.cardElevation : 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(spacing.borderRadius * 2),
          ),
        ),
      ),

      // Navigation bar theme - 确保选中状态文字可见
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navigationSurface,
        elevation: effects.enableShadows ? spacing.cardElevation : 0,
        height: 80,
        indicatorColor: selected,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: action);
          }
          return IconThemeData(color: inactiveNavigation);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return textTheme.labelMedium?.copyWith(
              fontSize: 12,
              color: action,
              fontWeight: FontWeight.w600,
            );
          }
          return textTheme.labelMedium?.copyWith(
            fontSize: 12,
            color: inactiveNavigation,
          );
        }),
      ),

      // Bottom navigation bar theme
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: navigationSurface,
        elevation: effects.enableShadows ? spacing.cardElevation : 0,
        selectedItemColor: action,
        unselectedItemColor: inactiveNavigation,
        type: BottomNavigationBarType.fixed,
      ),

      // Divider theme
      dividerTheme: DividerThemeData(
        color: rule,
        thickness: 0.5,
        space: spacing.baseUnit,
      ),

      // Chip theme - 使用淡化的 primary 作为选中背景，保持文字可读性
      chipTheme: ChipThemeData(
        backgroundColor: control,
        deleteIconColor: colors.onSurface,
        disabledColor: colors.onSurface.withValues(alpha: 0.3),
        selectedColor: selected,
        secondarySelectedColor: selected,
        padding: EdgeInsets.all(spacing.baseUnit),
        labelPadding: EdgeInsets.symmetric(horizontal: spacing.baseUnit),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.borderRadius),
        ),
        labelStyle: textTheme.labelMedium!.copyWith(color: colors.onSurface),
        secondaryLabelStyle: textTheme.labelMedium!.copyWith(
          color: colors.onSurface,
        ),
        brightness: theme.isDark ? Brightness.dark : Brightness.light,
        checkmarkColor: action,
        side: BorderSide.none,
      ),

      // Floating action button theme
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        elevation: effects.enableShadows ? spacing.buttonElevation : 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.borderRadius * 2),
        ),
      ),

      // Snackbar theme
      snackBarTheme: SnackBarThemeData(
        actionTextColor: Colors.white,
        backgroundColor: theme.isDark ? Colors.grey[800] : Colors.grey[850],
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.borderRadius),
        ),
        behavior: SnackBarBehavior.floating,
        elevation: effects.enableShadows ? spacing.cardElevation : 0,
      ),

      // Tab bar theme - 与中性色 AppBar 保持一致，使用 primary 突出选中态
      tabBarTheme: TabBarThemeData(
        labelColor: colors.onSurface,
        unselectedLabelColor: muted,
        labelStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: textTheme.labelLarge,
        dividerColor: Colors.transparent,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: action, width: 2),
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: action,
        linearTrackColor: selected,
        linearMinHeight: 3,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: fieldFocus,
        selectionColor: fieldFocus.withValues(alpha: 0.22),
        selectionHandleColor: fieldFocus,
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: action,
        inactiveTrackColor: selected,
        thumbColor: action,
        overlayColor: action.withValues(alpha: 0.12),
        trackHeight: 2,
      ),

      // Switch theme
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ink(0.30);
          if (states.contains(WidgetState.selected)) {
            return colors.onPrimary;
          }
          // 未选中时使用 surface 颜色，与 track 形成对比
          return colors.surface;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return control;
          if (states.contains(WidgetState.selected)) {
            return colors.primary;
          }
          return selected;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return action == colors.primary ? Colors.transparent : action;
          }
          // 未选中时显示边框，增强可见性
          return ink(0.45);
        }),
      ),

      // ListTile theme - 确保选中状态文字可见
      listTileTheme: ListTileThemeData(
        selectedColor: action,
        minTileHeight: 48,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        subtitleTextStyle: textTheme.bodyMedium?.copyWith(color: muted),
        selectedTileColor: colors.primary.withValues(alpha: 0.1),
        textColor: colors.onSurface,
        iconColor: colors.onSurface,
      ),

      // Radio theme
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ink(0.33);
          if (states.contains(WidgetState.selected)) {
            return action;
          }
          return colors.onSurface.withValues(alpha: 0.6);
        }),
      ),

      // Checkbox theme
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ink(0.22);
          if (states.contains(WidgetState.selected)) {
            return colors.primary;
          }
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(colors.onPrimary),
        side: BorderSide(color: colorScheme.outline, width: 1.5),
      ),

      // SegmentedButton theme - 确保选中状态文字可见
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return selected;
            return control;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return action;
            }
            return colors.onSurface;
          }),
          side: WidgetStateProperty.all(BorderSide(color: rule)),
        ),
      ),

      // PopupMenu theme - 确保菜单项样式正确
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: effects.enableShadows ? 8 : 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.borderRadius),
        ),
        textStyle: textTheme.bodyMedium?.copyWith(color: colors.onSurface),
      ),

      // DropdownMenu theme
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: textTheme.bodyMedium?.copyWith(color: colors.onSurface),
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(colors.surface),
        ),
      ),

      // ExpansionTile theme
      expansionTileTheme: ExpansionTileThemeData(
        backgroundColor: colors.surface,
        collapsedBackgroundColor: colors.surface,
        textColor: colors.onSurface,
        collapsedTextColor: colors.onSurface,
        iconColor: action,
        collapsedIconColor: colors.onSurface.withValues(alpha: 0.6),
      ),

      // Other properties
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      dividerColor: rule,
      disabledColor: colors.onSurface.withValues(alpha: 0.38),
      highlightColor: action.withValues(alpha: 0.12),
      splashColor: action.withValues(alpha: 0.16),
      hoverColor: action.withValues(alpha: 0.08),
      focusColor: action.withValues(alpha: 0.22),

      // Cupertino 主题覆盖 - 确保 iOS 风格组件跟随自定义主题
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: action,
        primaryContrastingColor: action == colors.primary
            ? colors.onPrimary
            : contrastingForeground(action),
        scaffoldBackgroundColor: colors.background,
        barBackgroundColor: tokens.secondaryBackground,
        applyThemeToAll: true,
        textTheme: CupertinoTextThemeData(
          primaryColor: action,
          textStyle: baseCupertinoTextTheme.textStyle.copyWith(
            color: colors.onSurface,
            fontFamily: typography.fontFamily,
          ),
          navTitleTextStyle: baseCupertinoTextTheme.navTitleTextStyle.copyWith(
            color: colors.onSurface,
            fontFamily: typography.fontFamily,
            fontWeight: FontWeight.w600,
          ),
          navLargeTitleTextStyle: baseCupertinoTextTheme.navLargeTitleTextStyle
              .copyWith(
                color: colors.onSurface,
                fontFamily: typography.fontFamily,
                fontSize: 34 * typography.fontScale,
                height: 1.12,
                letterSpacing: -0.5,
                fontWeight: typography.headingFontWeight,
              ),
        ),
      ),

      // 颜色令牌扩展 - 提供动态主题颜色给 iOS 风格组件
      extensions: [tokens],

      // Platform specific
      platform: TargetPlatform.iOS,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }

  /// Build text theme with custom typography settings
  static TextTheme _buildTextTheme(
    ColorScheme colorScheme,
    ThemeTypography typography,
  ) {
    final baseTextTheme = ThemeData(
      brightness: colorScheme.brightness,
    ).textTheme;

    return TextTheme(
      displayLarge: baseTextTheme.displayLarge?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 57 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      displayMedium: baseTextTheme.displayMedium?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 45 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      displaySmall: baseTextTheme.displaySmall?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 36 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      headlineLarge: baseTextTheme.headlineLarge?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 32 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      headlineMedium: baseTextTheme.headlineMedium?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 28 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      headlineSmall: baseTextTheme.headlineSmall?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 24 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      titleLarge: baseTextTheme.titleLarge?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 22 * typography.fontScale,
        fontWeight: typography.headingFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 16 * typography.fontScale,
        fontWeight: FontWeight.w600,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      titleSmall: baseTextTheme.titleSmall?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 14 * typography.fontScale,
        fontWeight: FontWeight.w600,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      bodyLarge: baseTextTheme.bodyLarge?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 16 * typography.fontScale,
        fontWeight: typography.bodyFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      bodyMedium: baseTextTheme.bodyMedium?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 14 * typography.fontScale,
        fontWeight: typography.bodyFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      bodySmall: baseTextTheme.bodySmall?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 12 * typography.fontScale,
        fontWeight: typography.bodyFontWeight,
        height: typography.lineHeight,
        letterSpacing: typography.letterSpacing,
      ),
      labelLarge: baseTextTheme.labelLarge?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 14 * typography.fontScale,
        fontWeight: FontWeight.w600,
        letterSpacing: typography.letterSpacing,
      ),
      labelMedium: baseTextTheme.labelMedium?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 12 * typography.fontScale,
        fontWeight: typography.bodyFontWeight,
        letterSpacing: typography.letterSpacing,
      ),
      labelSmall: baseTextTheme.labelSmall?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 11 * typography.fontScale,
        fontWeight: typography.bodyFontWeight,
        letterSpacing: typography.letterSpacing,
      ),
    );
  }

  /// Get system overlay style for a theme
  static SystemUiOverlayStyle getSystemUiOverlayStyle(CustomTheme theme) {
    final colors = theme.colors;

    return SystemUiOverlayStyle(
      statusBarColor: colors.statusBar ?? colors.background,
      statusBarIconBrightness: theme.isDark
          ? Brightness.light
          : Brightness.dark,
      statusBarBrightness: theme.isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: colors.navigationBar ?? colors.background,
      systemNavigationBarIconBrightness: theme.isDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarDividerColor: colors.divider,
    );
  }
}
