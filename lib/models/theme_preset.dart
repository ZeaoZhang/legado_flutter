import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/custom_theme.dart';

/// Predefined theme presets
class ThemePresets {
  /// Get all preset themes
  static List<CustomTheme> get all => [
    defaultLight,
    defaultDark,
    classicBrown,
    sepia,
    oledBlack,
    natureGreen,
    oceanBlue,
    sunsetOrange,
    lavenderPurple,
    cherryBlossomPink,
    highContrast,
    mintGreen,
    royalPurple,
  ];

  /// Default light: black ink on white, with a neutral secondary surface.
  static final CustomTheme defaultLight = CustomTheme(
    id: 'preset_default_light',
    name: '默认浅色',
    description: '白底、墨黑文字与克制的灰阶层次',
    isDark: false,
    category: ThemeCategory.default_,
    colors: const ThemeColors(
      primary: Color(0xFF171717),
      primaryVariant: Color(0xFF303030),
      secondary: Color(0xFF595959),
      secondaryVariant: Color(0xFF444444),
      background: Color(0xFFFFFFFF),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFB3261E),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFFFFFFFF),
      onBackground: Color(0xFF171717),
      onSurface: Color(0xFF171717),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFF6F6F6),
      divider: Color(0xFFE6E6E6),
    ),
    typography: const ThemeTypography(
      lineHeight: 1.35,
      headingFontWeight: FontWeight.w700,
    ),
    spacing: const ThemeSpacing(borderRadius: 8, cardElevation: 0),
    effects: const ThemeEffects(enableShadows: false),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
    author: 'Legado',
    version: '3.0.0',
  );

  /// Default dark: preserve the same neutral hierarchy without pure black.
  static final CustomTheme defaultDark = CustomTheme(
    id: 'preset_default_dark',
    name: '默认深色',
    description: '近黑底、柔白文字与克制的灰阶层次',
    isDark: true,
    category: ThemeCategory.default_,
    colors: const ThemeColors(
      primary: Color(0xFFF1F1F1),
      primaryVariant: Color(0xFFD9D9D9),
      secondary: Color(0xFFB0B0B0),
      secondaryVariant: Color(0xFFC6C6C6),
      background: Color(0xFF151515),
      surface: Color(0xFF151515),
      error: Color(0xFFFFB4AB),
      onPrimary: Color(0xFF171717),
      onSecondary: Color(0xFF171717),
      onBackground: Color(0xFFF1F1F1),
      onSurface: Color(0xFFF1F1F1),
      onError: Color(0xFF390A08),
      cardBackground: Color(0xFF202020),
      divider: Color(0xFF333333),
    ),
    typography: const ThemeTypography(
      lineHeight: 1.35,
      headingFontWeight: FontWeight.w700,
    ),
    spacing: const ThemeSpacing(borderRadius: 8, cardElevation: 0),
    effects: const ThemeEffects(enableShadows: false),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
    author: 'Legado',
    version: '3.0.0',
  );

  /// Updates only the unedited v2 defaults. Customized presets keep their
  /// persisted configuration, even if they still have a default preset ID.
  static CustomTheme upgradeDefault(CustomTheme saved) {
    if (!saved.isPreset || saved.version != '2.0.0') return saved;
    final dark = saved.id == defaultDark.id;
    if (!dark && saved.id != defaultLight.id) return saved;

    final legacyColors = dark
        ? const ThemeColors(
            primary: Color(0xFF0A84FF),
            primaryVariant: Color(0xFF007AFF),
            secondary: Color(0xFF5E5CE6),
            secondaryVariant: Color(0xFF5856D6),
            background: Colors.black,
            surface: Color(0xFF1C1C1E),
            error: Color(0xFFFF453A),
            onPrimary: Colors.white,
            onSecondary: Colors.white,
            onBackground: Colors.white,
            onSurface: Colors.white,
            onError: Colors.black,
            cardBackground: Color(0xFF1C1C1E),
            divider: Color(0xFF38383A),
          )
        : const ThemeColors(
            primary: Color(0xFF007AFF),
            primaryVariant: Color(0xFF0051A8),
            secondary: Color(0xFF5856D6),
            secondaryVariant: Color(0xFF3634A3),
            background: Color(0xFFF2F2F7),
            surface: Colors.white,
            error: Color(0xFFFF3B30),
            onPrimary: Colors.white,
            onSecondary: Colors.white,
            onBackground: Colors.black,
            onSurface: Colors.black,
            onError: Colors.white,
            cardBackground: Colors.white,
            divider: Color(0xFFC6C6C8),
          );
    const legacyType = ThemeTypography(letterSpacing: -0.2);
    const legacySpacing = ThemeSpacing(borderRadius: 12, cardElevation: 0);
    const legacyEffects = ThemeEffects(enableShadows: false);
    final current = dark ? defaultDark : defaultLight;
    if (saved.isDark != dark ||
        saved.name != current.name ||
        !mapEquals(saved.colors.toJson(), legacyColors.toJson()) ||
        !mapEquals(saved.typography.toJson(), legacyType.toJson()) ||
        !mapEquals(saved.spacing.toJson(), legacySpacing.toJson()) ||
        !mapEquals(saved.effects.toJson(), legacyEffects.toJson())) {
      return saved;
    }
    return current;
  }

  /// 3. Classic Brown (Original Default)
  static CustomTheme get classicBrown => CustomTheme(
    id: 'preset_classic_brown',
    name: '经典棕色',
    description: '温暖的经典棕色主题',
    isDark: false,
    category: ThemeCategory.default_,
    colors: const ThemeColors(
      primary: Color(0xFF795548),
      primaryVariant: Color(0xFF5D4037),
      secondary: Color(0xFF8D6E63),
      secondaryVariant: Color(0xFF6D4C41),
      background: Color(0xFFF2F2F7),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFFF3B30),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFFFFFFFF),
      onBackground: Color(0xFF000000),
      onSurface: Color(0xFF000000),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFFFF),
      divider: Color(0xFFC6C6C8),
    ),
    typography: const ThemeTypography(
      fontScale: 1.0,
      lineHeight: 1.5,
      letterSpacing: -0.2,
    ),
    spacing: const ThemeSpacing(borderRadius: 12.0, cardElevation: 0.0),
    effects: const ThemeEffects(
      enableAnimations: true,
      animationDuration: 300,
      enableShadows: false,
    ),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
    author: 'Legado',
    version: '1.2.0',
  );

  /// 4. Sepia (Reading Mode)
  static CustomTheme get sepia => CustomTheme(
    id: 'preset_sepia',
    name: '复古纸张',
    description: '护眼的复古纸张色调',
    isDark: false,
    category: ThemeCategory.reading,
    colors: const ThemeColors(
      primary: Color(0xFF8B7355),
      primaryVariant: Color(0xFF6B5435),
      secondary: Color(0xFFD4A574),
      secondaryVariant: Color(0xFFB8935F),
      background: Color(0xFFFFF8E1),
      surface: Color(0xFFFFF3E0),
      error: Color(0xFF8B4513),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFF000000),
      onBackground: Color(0xFF3E2723),
      onSurface: Color(0xFF3E2723),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFF3E0),
      divider: Color(0xFFE0D5C0),
    ),
    typography: const ThemeTypography(
      fontScale: 1.05,
      lineHeight: 1.6,
      letterSpacing: 0.5,
    ),
    spacing: const ThemeSpacing(borderRadius: 4.0, cardElevation: 1.0),
    effects: const ThemeEffects(
      enableAnimations: true,
      animationDuration: 350,
      enableShadows: false,
    ),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 4. OLED Black
  static CustomTheme get oledBlack => CustomTheme(
    id: 'preset_oled_black',
    name: 'OLED纯黑',
    description: '省电的OLED纯黑主题',
    isDark: true,
    category: ThemeCategory.minimal,
    colors: const ThemeColors(
      primary: Color(0xFF000000),
      primaryVariant: Color(0xFF000000),
      secondary: Color(0xFFFFFFFF),
      secondaryVariant: Color(0xFFE0E0E0),
      background: Color(0xFF000000),
      surface: Color(0xFF121212),
      error: Color(0xFFCF6679),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFF000000),
      onBackground: Color(0xFFFFFFFF),
      onSurface: Color(0xFFFFFFFF),
      onError: Color(0xFF000000),
      cardBackground: Color(0xFF121212),
      divider: Color(0xFF303030),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 0.0, cardElevation: 0.0),
    effects: const ThemeEffects(
      enableAnimations: true,
      animationDuration: 200,
      enableShadows: false,
    ),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 5. Nature Green
  static CustomTheme get natureGreen => CustomTheme(
    id: 'preset_nature_green',
    name: '护眼绿',
    description: '保护眼睛的自然绿色',
    isDark: false,
    category: ThemeCategory.nature,
    colors: const ThemeColors(
      primary: Color(0xFF66BB6A), // 降低饱和度
      primaryVariant: Color(0xFF4CAF50),
      secondary: Color(0xFF9CCC65), // 降低饱和度
      secondaryVariant: Color(0xFF8BC34A),
      background: Color(0xFFE8F5E9),
      surface: Color(0xFFF1F8E9),
      error: Color(0xFFD32F2F),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFF000000),
      onBackground: Color(0xFF2E7D32),
      onSurface: Color(0xFF2E7D32),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFF1F8E9),
      divider: Color(0xFFC8E6C9),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.6),
    spacing: const ThemeSpacing(borderRadius: 12.0, cardElevation: 2.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 300),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 6. Ocean Blue
  static CustomTheme get oceanBlue => CustomTheme(
    id: 'preset_ocean_blue',
    name: '海洋蓝',
    description: '清新的海洋蓝调',
    isDark: false,
    category: ThemeCategory.nature,
    colors: const ThemeColors(
      primary: Color(0xFF42A5F5), // 降低饱和度
      primaryVariant: Color(0xFF2196F3),
      secondary: Color(0xFF29B6F6), // 降低饱和度
      secondaryVariant: Color(0xFF03A9F4),
      background: Color(0xFFE3F2FD),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFD32F2F),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFFFFFFFF),
      onBackground: Color(0xFF1565C0),
      onSurface: Color(0xFF1565C0),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFFFF),
      divider: Color(0xFFBBDEFB),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 16.0, cardElevation: 3.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 300),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 7. Sunset Orange
  static CustomTheme get sunsetOrange => CustomTheme(
    id: 'preset_sunset_orange',
    name: '暖橙',
    description: '温暖的日落橙色',
    isDark: false,
    category: ThemeCategory.vibrant,
    colors: const ThemeColors(
      primary: Color(0xFFFFA726), // 降低饱和度
      primaryVariant: Color(0xFFFF9800),
      secondary: Color(0xFFFFCC80), // 降低饱和度
      secondaryVariant: Color(0xFFFFB74D),
      background: Color(0xFFFFF8E1),
      surface: Color(0xFFFFFDE7),
      error: Color(0xFFD32F2F),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFF000000),
      onBackground: Color(0xFFF57C00),
      onSurface: Color(0xFFF57C00),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFDE7),
      divider: Color(0xFFFFE0B2),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 12.0, cardElevation: 2.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 300),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 8. Lavender Purple
  static CustomTheme get lavenderPurple => CustomTheme(
    id: 'preset_lavender_purple',
    name: '薰衣草紫',
    description: '优雅的薰衣草紫色',
    isDark: false,
    category: ThemeCategory.vibrant,
    colors: const ThemeColors(
      primary: Color(0xFFAB47BC), // 降低饱和度
      primaryVariant: Color(0xFF9C27B0),
      secondary: Color(0xFFCE93D8), // 降低饱和度
      secondaryVariant: Color(0xFFBA68C8),
      background: Color(0xFFF3E5F5),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFD32F2F),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFFFFFFFF),
      onBackground: Color(0xFF6A1B9A),
      onSurface: Color(0xFF6A1B9A),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFFFF),
      divider: Color(0xFFE1BEE7),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 20.0, cardElevation: 2.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 350),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 9. Cherry Blossom Pink
  static CustomTheme get cherryBlossomPink => CustomTheme(
    id: 'preset_cherry_blossom_pink',
    name: '樱花粉',
    description: '浪漫的樱花粉色',
    isDark: false,
    category: ThemeCategory.vibrant,
    colors: const ThemeColors(
      primary: Color(0xFFEC407A), // 降低饱和度
      primaryVariant: Color(0xFFE91E63),
      secondary: Color(0xFFF8BBD0), // 降低饱和度
      secondaryVariant: Color(0xFFF48FB1),
      background: Color(0xFFFCE4EC),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFD32F2F),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFF000000),
      onBackground: Color(0xFFC2185B),
      onSurface: Color(0xFFC2185B),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFFFF),
      divider: Color(0xFFF8BBD0),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 16.0, cardElevation: 2.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 300),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 10. High Contrast
  static CustomTheme get highContrast => CustomTheme(
    id: 'preset_high_contrast',
    name: '高对比度',
    description: '适合弱视用户的高对比度主题',
    isDark: false,
    category: ThemeCategory.monochrome,
    colors: const ThemeColors(
      primary: Color(0xFF000000),
      primaryVariant: Color(0xFF000000),
      secondary: Color(0xFF1976D2),
      secondaryVariant: Color(0xFF0D47A1),
      background: Color(0xFFFFFFFF),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFB00020),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFFFFFFFF),
      onBackground: Color(0xFF000000),
      onSurface: Color(0xFF000000),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFFFF),
      divider: Color(0xFF000000),
    ),
    typography: const ThemeTypography(
      fontScale: 1.1,
      lineHeight: 1.6,
      bodyFontWeight: FontWeight.w500,
      headingFontWeight: FontWeight.w700,
    ),
    spacing: const ThemeSpacing(borderRadius: 4.0, cardElevation: 0.0),
    effects: const ThemeEffects(
      enableAnimations: false,
      animationDuration: 0,
      enableShadows: false,
    ),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 11. Mint Green
  static CustomTheme get mintGreen => CustomTheme(
    id: 'preset_mint_green',
    name: '薄荷绿',
    description: '清新的薄荷绿主题',
    isDark: false,
    category: ThemeCategory.nature,
    colors: const ThemeColors(
      primary: Color(0xFF26C6DA), // 降低饱和度
      primaryVariant: Color(0xFF00BCD4),
      secondary: Color(0xFF80DEEA), // 保持柔和
      secondaryVariant: Color(0xFF4DD0E1),
      background: Color(0xFFE0F7FA),
      surface: Color(0xFFFFFFFF),
      error: Color(0xFFD32F2F),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFF000000),
      onBackground: Color(0xFF00838F),
      onSurface: Color(0xFF00838F),
      onError: Color(0xFFFFFFFF),
      cardBackground: Color(0xFFFFFFFF),
      divider: Color(0xFFB2EBF2),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 14.0, cardElevation: 2.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 300),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// 12. Royal Purple
  static CustomTheme get royalPurple => CustomTheme(
    id: 'preset_royal_purple',
    name: '皇家紫',
    description: '高贵的深紫色主题',
    isDark: true,
    category: ThemeCategory.vibrant,
    colors: const ThemeColors(
      primary: Color(0xFF673AB7),
      primaryVariant: Color(0xFF512DA8),
      secondary: Color(0xFF9575CD),
      secondaryVariant: Color(0xFF7E57C2),
      background: Color(0xFF1A1625),
      surface: Color(0xFF2D2640),
      error: Color(0xFFCF6679),
      onPrimary: Color(0xFFFFFFFF),
      onSecondary: Color(0xFFFFFFFF),
      onBackground: Color(0xFFEDE7F6),
      onSurface: Color(0xFFEDE7F6),
      onError: Color(0xFF000000),
      cardBackground: Color(0xFF2D2640),
      divider: Color(0xFF4A3F5C),
    ),
    typography: const ThemeTypography(fontScale: 1.0, lineHeight: 1.5),
    spacing: const ThemeSpacing(borderRadius: 12.0, cardElevation: 4.0),
    effects: const ThemeEffects(enableAnimations: true, animationDuration: 300),
    isPreset: true,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
    author: 'Legado',
    version: '1.0.0',
  );

  /// Get themes by category
  static List<CustomTheme> getByCategory(ThemeCategory category) {
    return all.where((theme) => theme.category == category).toList();
  }

  /// Get light themes
  static List<CustomTheme> get lightThemes {
    return all.where((theme) => !theme.isDark).toList();
  }

  /// Get dark themes
  static List<CustomTheme> get darkThemes {
    return all.where((theme) => theme.isDark).toList();
  }

  /// Find theme by ID
  static CustomTheme? findById(String id) {
    try {
      return all.firstWhere((theme) => theme.id == id);
    } catch (e) {
      return null;
    }
  }

  /// Find theme by name
  static CustomTheme? findByName(String name) {
    try {
      return all.firstWhere((theme) => theme.name == name);
    } catch (e) {
      return null;
    }
  }
}
