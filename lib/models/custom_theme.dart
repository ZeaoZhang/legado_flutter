import 'package:flutter/material.dart';

/// Custom theme model with extended configuration
/// Supports custom colors, fonts, spacing, and advanced features
class CustomTheme {
  /// Unique theme identifier
  final String id;

  /// Theme display name
  final String name;

  /// Theme description
  final String? description;

  /// Whether this is a dark theme
  final bool isDark;

  /// Theme category (reading, nature, tech, etc.)
  final ThemeCategory category;

  /// Color configuration
  final ThemeColors colors;

  /// Optional edits for the opposite brightness while this theme is selected.
  final ThemeColors? alternateColors;

  /// Typography configuration
  final ThemeTypography typography;

  /// Spacing and layout configuration
  final ThemeSpacing spacing;

  /// Visual effects configuration
  final ThemeEffects effects;

  /// Whether this is a built-in preset theme
  final bool isPreset;

  /// Creation timestamp
  final DateTime createdAt;

  /// Last update timestamp
  final DateTime updatedAt;

  /// Theme author/creator
  final String? author;

  /// Theme version
  final String version;

  const CustomTheme({
    required this.id,
    required this.name,
    this.description,
    required this.isDark,
    required this.category,
    required this.colors,
    this.alternateColors,
    required this.typography,
    required this.spacing,
    required this.effects,
    this.isPreset = false,
    required this.createdAt,
    required this.updatedAt,
    this.author,
    this.version = '1.0.0',
  });

  /// Create a copy with modifications
  CustomTheme copyWith({
    String? id,
    String? name,
    String? description,
    bool? isDark,
    ThemeCategory? category,
    ThemeColors? colors,
    ThemeColors? alternateColors,
    ThemeTypography? typography,
    ThemeSpacing? spacing,
    ThemeEffects? effects,
    bool? isPreset,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? author,
    String? version,
  }) {
    return CustomTheme(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      isDark: isDark ?? this.isDark,
      category: category ?? this.category,
      colors: colors ?? this.colors,
      alternateColors: alternateColors ?? this.alternateColors,
      typography: typography ?? this.typography,
      spacing: spacing ?? this.spacing,
      effects: effects ?? this.effects,
      isPreset: isPreset ?? this.isPreset,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      author: author ?? this.author,
      version: version ?? this.version,
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'isDark': isDark,
      'category': category.name,
      'colors': colors.toJson(),
      if (alternateColors != null) 'alternateColors': alternateColors!.toJson(),
      'typography': typography.toJson(),
      'spacing': spacing.toJson(),
      'effects': effects.toJson(),
      'isPreset': isPreset,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'author': author,
      'version': version,
    };
  }

  /// Create from JSON
  factory CustomTheme.fromJson(Map<String, dynamic> json) {
    return CustomTheme(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      isDark: json['isDark'] as bool,
      category: ThemeCategory.values.firstWhere(
        (e) => e.name == json['category'],
        orElse: () => ThemeCategory.custom,
      ),
      colors: ThemeColors.fromJson(json['colors'] as Map<String, dynamic>),
      alternateColors: json['alternateColors'] == null
          ? null
          : ThemeColors.fromJson(
              json['alternateColors'] as Map<String, dynamic>,
            ),
      typography: ThemeTypography.fromJson(
        json['typography'] as Map<String, dynamic>,
      ),
      spacing: ThemeSpacing.fromJson(json['spacing'] as Map<String, dynamic>),
      effects: ThemeEffects.fromJson(json['effects'] as Map<String, dynamic>),
      isPreset: json['isPreset'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      author: json['author'] as String?,
      version: json['version'] as String? ?? '1.0.0',
    );
  }

  /// Validate theme configuration
  List<String> validate() {
    final errors = <String>[];

    if (name.isEmpty) {
      errors.add('Theme name cannot be empty');
    }

    // Validate colors
    errors.addAll(colors.validate(isDark));

    // Validate typography
    errors.addAll(typography.validate());

    // Validate spacing
    errors.addAll(spacing.validate());

    // Validate effects
    errors.addAll(effects.validate());

    return errors;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CustomTheme && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'CustomTheme(id: $id, name: $name, isDark: $isDark)';
}

/// Theme color configuration
class ThemeColors {
  final Color primary;
  final Color primaryVariant;
  final Color secondary;
  final Color secondaryVariant;
  final Color background;
  final Color surface;
  final Color error;
  final Color onPrimary;
  final Color onSecondary;
  final Color onBackground;
  final Color onSurface;
  final Color onError;

  // Additional custom colors
  final Color? accent;
  final Color? statusBar;
  final Color? navigationBar;
  final Color? divider;
  final Color? cardBackground;
  final Color? dialogBackground;

  const ThemeColors({
    required this.primary,
    required this.primaryVariant,
    required this.secondary,
    required this.secondaryVariant,
    required this.background,
    required this.surface,
    required this.error,
    required this.onPrimary,
    required this.onSecondary,
    required this.onBackground,
    required this.onSurface,
    required this.onError,
    this.accent,
    this.statusBar,
    this.navigationBar,
    this.divider,
    this.cardBackground,
    this.dialogBackground,
  });

  ThemeColors copyWith({
    Color? primary,
    Color? primaryVariant,
    Color? secondary,
    Color? secondaryVariant,
    Color? background,
    Color? surface,
    Color? error,
    Color? onPrimary,
    Color? onSecondary,
    Color? onBackground,
    Color? onSurface,
    Color? onError,
    Color? accent,
    Color? statusBar,
    Color? navigationBar,
    Color? divider,
    Color? cardBackground,
    Color? dialogBackground,
  }) {
    return ThemeColors(
      primary: primary ?? this.primary,
      primaryVariant: primaryVariant ?? this.primaryVariant,
      secondary: secondary ?? this.secondary,
      secondaryVariant: secondaryVariant ?? this.secondaryVariant,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      error: error ?? this.error,
      onPrimary: onPrimary ?? this.onPrimary,
      onSecondary: onSecondary ?? this.onSecondary,
      onBackground: onBackground ?? this.onBackground,
      onSurface: onSurface ?? this.onSurface,
      onError: onError ?? this.onError,
      accent: accent ?? this.accent,
      statusBar: statusBar ?? this.statusBar,
      navigationBar: navigationBar ?? this.navigationBar,
      divider: divider ?? this.divider,
      cardBackground: cardBackground ?? this.cardBackground,
      dialogBackground: dialogBackground ?? this.dialogBackground,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'primary': primary.toARGB32(),
      'primaryVariant': primaryVariant.toARGB32(),
      'secondary': secondary.toARGB32(),
      'secondaryVariant': secondaryVariant.toARGB32(),
      'background': background.toARGB32(),
      'surface': surface.toARGB32(),
      'error': error.toARGB32(),
      'onPrimary': onPrimary.toARGB32(),
      'onSecondary': onSecondary.toARGB32(),
      'onBackground': onBackground.toARGB32(),
      'onSurface': onSurface.toARGB32(),
      'onError': onError.toARGB32(),
      'accent': accent?.toARGB32(),
      'statusBar': statusBar?.toARGB32(),
      'navigationBar': navigationBar?.toARGB32(),
      'divider': divider?.toARGB32(),
      'cardBackground': cardBackground?.toARGB32(),
      'dialogBackground': dialogBackground?.toARGB32(),
    };
  }

  factory ThemeColors.fromJson(Map<String, dynamic> json) {
    return ThemeColors(
      primary: Color(json['primary'] as int),
      primaryVariant: Color(json['primaryVariant'] as int),
      secondary: Color(json['secondary'] as int),
      secondaryVariant: Color(json['secondaryVariant'] as int),
      background: Color(json['background'] as int),
      surface: Color(json['surface'] as int),
      error: Color(json['error'] as int),
      onPrimary: Color(json['onPrimary'] as int),
      onSecondary: Color(json['onSecondary'] as int),
      onBackground: Color(json['onBackground'] as int),
      onSurface: Color(json['onSurface'] as int),
      onError: Color(json['onError'] as int),
      accent: json['accent'] != null ? Color(json['accent'] as int) : null,
      statusBar: json['statusBar'] != null
          ? Color(json['statusBar'] as int)
          : null,
      navigationBar: json['navigationBar'] != null
          ? Color(json['navigationBar'] as int)
          : null,
      divider: json['divider'] != null ? Color(json['divider'] as int) : null,
      cardBackground: json['cardBackground'] != null
          ? Color(json['cardBackground'] as int)
          : null,
      dialogBackground: json['dialogBackground'] != null
          ? Color(json['dialogBackground'] as int)
          : null,
    );
  }

  /// Validate color configuration
  List<String> validate(bool isDark) {
    final errors = <String>[];

    // Check contrast ratios
    if (_getContrastRatio(primary, onPrimary) < 4.5) {
      errors.add('Insufficient contrast between primary and onPrimary colors');
    }

    if (_getContrastRatio(background, onBackground) < 4.5) {
      errors.add(
        'Insufficient contrast between background and onBackground colors',
      );
    }

    // Check if colors are appropriate for theme type
    if (isDark && background.computeLuminance() > 0.5) {
      errors.add('Background color is too light for dark theme');
    } else if (!isDark && background.computeLuminance() < 0.5) {
      errors.add('Background color is too dark for light theme');
    }

    return errors;
  }

  double _getContrastRatio(Color color1, Color color2) {
    final lum1 = color1.computeLuminance();
    final lum2 = color2.computeLuminance();
    final lighter = lum1 > lum2 ? lum1 : lum2;
    final darker = lum1 > lum2 ? lum2 : lum1;
    return (lighter + 0.05) / (darker + 0.05);
  }
}

/// Theme typography configuration
class ThemeTypography {
  final String? fontFamily;
  final double fontScale;
  final double lineHeight;
  final double letterSpacing;
  final FontWeight bodyFontWeight;
  final FontWeight headingFontWeight;

  const ThemeTypography({
    this.fontFamily,
    this.fontScale = 1.0,
    this.lineHeight = 1.5,
    this.letterSpacing = 0.0,
    this.bodyFontWeight = FontWeight.normal,
    this.headingFontWeight = FontWeight.bold,
  });

  ThemeTypography copyWith({
    String? fontFamily,
    double? fontScale,
    double? lineHeight,
    double? letterSpacing,
    FontWeight? bodyFontWeight,
    FontWeight? headingFontWeight,
  }) {
    return ThemeTypography(
      fontFamily: fontFamily ?? this.fontFamily,
      fontScale: fontScale ?? this.fontScale,
      lineHeight: lineHeight ?? this.lineHeight,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      bodyFontWeight: bodyFontWeight ?? this.bodyFontWeight,
      headingFontWeight: headingFontWeight ?? this.headingFontWeight,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'fontFamily': fontFamily,
      'fontScale': fontScale,
      'lineHeight': lineHeight,
      'letterSpacing': letterSpacing,
      'bodyFontWeight': bodyFontWeight.value,
      'headingFontWeight': headingFontWeight.value,
    };
  }

  factory ThemeTypography.fromJson(Map<String, dynamic> json) {
    return ThemeTypography(
      fontFamily: json['fontFamily'] as String?,
      fontScale: (json['fontScale'] as num?)?.toDouble() ?? 1.0,
      lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.5,
      letterSpacing: (json['letterSpacing'] as num?)?.toDouble() ?? 0.0,
      bodyFontWeight: _fontWeightFromJson(
        json['bodyFontWeight'],
        FontWeight.normal,
      ),
      headingFontWeight: _fontWeightFromJson(
        json['headingFontWeight'],
        FontWeight.bold,
      ),
    );
  }

  static FontWeight _fontWeightFromJson(Object? value, FontWeight fallback) {
    final rawValue = value is num ? value.toInt() : null;
    if (rawValue == null) return fallback;

    if (rawValue >= 0 && rawValue < FontWeight.values.length) {
      return FontWeight.values[rawValue];
    }

    for (final fontWeight in FontWeight.values) {
      if (fontWeight.value == rawValue) {
        return fontWeight;
      }
    }

    return fallback;
  }

  List<String> validate() {
    final errors = <String>[];

    if (fontScale < 0.5 || fontScale > 2.0) {
      errors.add('Font scale must be between 0.5 and 2.0');
    }

    if (lineHeight < 1.0 || lineHeight > 2.5) {
      errors.add('Line height must be between 1.0 and 2.5');
    }

    return errors;
  }
}

/// Theme spacing configuration
class ThemeSpacing {
  final double baseUnit; // Base spacing unit (typically 8.0)
  final double borderRadius;
  final double cardElevation;
  final double buttonElevation;
  final double dialogElevation;

  const ThemeSpacing({
    this.baseUnit = 8.0,
    this.borderRadius = 8.0,
    this.cardElevation = 2.0,
    this.buttonElevation = 2.0,
    this.dialogElevation = 24.0,
  });

  ThemeSpacing copyWith({
    double? baseUnit,
    double? borderRadius,
    double? cardElevation,
    double? buttonElevation,
    double? dialogElevation,
  }) {
    return ThemeSpacing(
      baseUnit: baseUnit ?? this.baseUnit,
      borderRadius: borderRadius ?? this.borderRadius,
      cardElevation: cardElevation ?? this.cardElevation,
      buttonElevation: buttonElevation ?? this.buttonElevation,
      dialogElevation: dialogElevation ?? this.dialogElevation,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'baseUnit': baseUnit,
      'borderRadius': borderRadius,
      'cardElevation': cardElevation,
      'buttonElevation': buttonElevation,
      'dialogElevation': dialogElevation,
    };
  }

  factory ThemeSpacing.fromJson(Map<String, dynamic> json) {
    return ThemeSpacing(
      baseUnit: (json['baseUnit'] as num?)?.toDouble() ?? 8.0,
      borderRadius: (json['borderRadius'] as num?)?.toDouble() ?? 8.0,
      cardElevation: (json['cardElevation'] as num?)?.toDouble() ?? 2.0,
      buttonElevation: (json['buttonElevation'] as num?)?.toDouble() ?? 2.0,
      dialogElevation: (json['dialogElevation'] as num?)?.toDouble() ?? 24.0,
    );
  }

  List<String> validate() {
    final errors = <String>[];

    if (baseUnit < 4.0 || baseUnit > 16.0) {
      errors.add('Base unit must be between 4.0 and 16.0');
    }

    if (borderRadius < 0.0 || borderRadius > 32.0) {
      errors.add('Border radius must be between 0.0 and 32.0');
    }

    return errors;
  }
}

/// Theme visual effects configuration
class ThemeEffects {
  static const Object _copySentinel = Object();

  final bool enableAnimations;
  final int animationDuration; // in milliseconds
  final Curve animationCurve;
  final double backgroundBlur; // 0-25
  final String? backgroundImage;
  final double backgroundOpacity; // 0.0-1.0
  final bool enableShadows;

  const ThemeEffects({
    this.enableAnimations = true,
    this.animationDuration = 300,
    this.animationCurve = Curves.easeInOut,
    this.backgroundBlur = 0.0,
    this.backgroundImage,
    this.backgroundOpacity = 1.0,
    this.enableShadows = true,
  });

  ThemeEffects copyWith({
    bool? enableAnimations,
    int? animationDuration,
    Curve? animationCurve,
    double? backgroundBlur,
    Object? backgroundImage = _copySentinel,
    double? backgroundOpacity,
    bool? enableShadows,
  }) {
    return ThemeEffects(
      enableAnimations: enableAnimations ?? this.enableAnimations,
      animationDuration: animationDuration ?? this.animationDuration,
      animationCurve: animationCurve ?? this.animationCurve,
      backgroundBlur: backgroundBlur ?? this.backgroundBlur,
      backgroundImage: identical(backgroundImage, _copySentinel)
          ? this.backgroundImage
          : backgroundImage as String?,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      enableShadows: enableShadows ?? this.enableShadows,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'enableAnimations': enableAnimations,
      'animationDuration': animationDuration,
      'animationCurve': animationCurve.toString(),
      'backgroundBlur': backgroundBlur,
      'backgroundImage': backgroundImage,
      'backgroundOpacity': backgroundOpacity,
      'enableShadows': enableShadows,
    };
  }

  factory ThemeEffects.fromJson(Map<String, dynamic> json) {
    return ThemeEffects(
      enableAnimations: json['enableAnimations'] as bool? ?? true,
      animationDuration: json['animationDuration'] as int? ?? 300,
      animationCurve: Curves.easeInOut, // Simplified - you could parse this
      backgroundBlur: (json['backgroundBlur'] as num?)?.toDouble() ?? 0.0,
      backgroundImage: json['backgroundImage'] as String?,
      backgroundOpacity: (json['backgroundOpacity'] as num?)?.toDouble() ?? 1.0,
      enableShadows: json['enableShadows'] as bool? ?? true,
    );
  }

  List<String> validate() {
    final errors = <String>[];

    if (animationDuration < 0 || animationDuration > 1000) {
      errors.add('Animation duration must be between 0 and 1000ms');
    }

    if (backgroundBlur < 0.0 || backgroundBlur > 25.0) {
      errors.add('Background blur must be between 0.0 and 25.0');
    }

    if (backgroundOpacity < 0.0 || backgroundOpacity > 1.0) {
      errors.add('Background opacity must be between 0.0 and 1.0');
    }

    return errors;
  }
}

/// Theme category enumeration
enum ThemeCategory {
  custom,
  default_,
  reading,
  nature,
  tech,
  minimal,
  vibrant,
  monochrome,
  sepia,
}

extension ThemeCategoryExtension on ThemeCategory {
  String get displayName {
    switch (this) {
      case ThemeCategory.custom:
        return '自定义';
      case ThemeCategory.default_:
        return '默认';
      case ThemeCategory.reading:
        return '阅读';
      case ThemeCategory.nature:
        return '自然';
      case ThemeCategory.tech:
        return '科技';
      case ThemeCategory.minimal:
        return '简约';
      case ThemeCategory.vibrant:
        return '鲜艳';
      case ThemeCategory.monochrome:
        return '单色';
      case ThemeCategory.sepia:
        return '复古';
    }
  }

  IconData get icon {
    switch (this) {
      case ThemeCategory.custom:
        return Icons.palette;
      case ThemeCategory.default_:
        return Icons.auto_awesome;
      case ThemeCategory.reading:
        return Icons.book;
      case ThemeCategory.nature:
        return Icons.nature;
      case ThemeCategory.tech:
        return Icons.computer;
      case ThemeCategory.minimal:
        return Icons.minimize;
      case ThemeCategory.vibrant:
        return Icons.colorize;
      case ThemeCategory.monochrome:
        return Icons.contrast;
      case ThemeCategory.sepia:
        return Icons.history;
    }
  }
}
