import 'package:flutter/material.dart';

/// Responsive breakpoints for different screen sizes
class Breakpoints {
  Breakpoints._();

  /// Mobile phones (portrait)
  static const double mobile = 600;

  /// Tablets and large phones (portrait)
  static const double tablet = 900;

  /// Tablets (landscape) and desktop
  static const double desktop = 1200;

  /// Large desktop screens
  static const double desktopLarge = 1800;
}

/// Screen size categories
enum ScreenSize { mobile, tablet, desktop, desktopLarge }

/// Device orientation
enum DeviceOrientation { portrait, landscape }

/// Responsive builder widget
///
/// Builds different layouts based on screen size
class ResponsiveBuilder extends StatelessWidget {
  const ResponsiveBuilder({
    super.key,
    required this.mobile,
    this.tablet,
    this.desktop,
    this.desktopLarge,
  });

  /// Widget for mobile screens
  final Widget mobile;

  /// Widget for tablet screens (falls back to mobile)
  final Widget? tablet;

  /// Widget for desktop screens (falls back to tablet or mobile)
  final Widget? desktop;

  /// Widget for large desktop screens (falls back to desktop, tablet, or mobile)
  final Widget? desktopLarge;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth;

        if (width >= Breakpoints.desktopLarge) {
          return desktopLarge ?? desktop ?? tablet ?? mobile;
        } else if (width >= Breakpoints.desktop) {
          return desktop ?? tablet ?? mobile;
        } else if (width >= Breakpoints.tablet) {
          return tablet ?? mobile;
        } else {
          return mobile;
        }
      },
    );
  }
}

/// Orientation builder widget
///
/// Builds different layouts based on device orientation
class OrientationBuilder extends StatelessWidget {
  const OrientationBuilder({super.key, required this.portrait, this.landscape});

  /// Widget for portrait orientation
  final Widget portrait;

  /// Widget for landscape orientation (falls back to portrait)
  final Widget? landscape;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.of(context).orientation == Orientation.portrait
        ? portrait
        : (landscape ?? portrait);
  }
}

/// Extension methods for BuildContext to easily access responsive utilities
extension ResponsiveContext on BuildContext {
  /// Get current screen width
  double get screenWidth => MediaQuery.of(this).size.width;

  /// Get current screen height
  double get screenHeight => MediaQuery.of(this).size.height;

  /// Check if device is in portrait orientation
  bool get isPortrait =>
      MediaQuery.of(this).orientation == Orientation.portrait;

  /// Check if device is in landscape orientation
  bool get isLandscape =>
      MediaQuery.of(this).orientation == Orientation.landscape;

  /// Get current screen size category
  ScreenSize get screenSize {
    final double width = screenWidth;

    if (width >= Breakpoints.desktopLarge) {
      return ScreenSize.desktopLarge;
    } else if (width >= Breakpoints.desktop) {
      return ScreenSize.desktop;
    } else if (width >= Breakpoints.tablet) {
      return ScreenSize.tablet;
    } else {
      return ScreenSize.mobile;
    }
  }

  /// Check if current screen is mobile
  bool get isMobile => screenWidth < Breakpoints.mobile;

  /// Check if current screen is tablet
  bool get isTablet =>
      screenWidth >= Breakpoints.mobile && screenWidth < Breakpoints.desktop;

  /// Check if current screen is desktop
  bool get isDesktop => screenWidth >= Breakpoints.desktop;

  /// Check if current screen is large desktop
  bool get isDesktopLarge => screenWidth >= Breakpoints.desktopLarge;

  /// Get responsive value based on screen size
  T responsive<T>({required T mobile, T? tablet, T? desktop, T? desktopLarge}) {
    final double width = screenWidth;

    if (width >= Breakpoints.desktopLarge) {
      return desktopLarge ?? desktop ?? tablet ?? mobile;
    } else if (width >= Breakpoints.desktop) {
      return desktop ?? tablet ?? mobile;
    } else if (width >= Breakpoints.tablet) {
      return tablet ?? mobile;
    } else {
      return mobile;
    }
  }

  /// Get responsive padding
  EdgeInsets responsivePadding({
    required EdgeInsets mobile,
    EdgeInsets? tablet,
    EdgeInsets? desktop,
  }) {
    return responsive<EdgeInsets>(
      mobile: mobile,
      tablet: tablet,
      desktop: desktop,
    );
  }

  /// Get responsive font size
  double responsiveFontSize({
    required double mobile,
    double? tablet,
    double? desktop,
  }) {
    return responsive<double>(mobile: mobile, tablet: tablet, desktop: desktop);
  }

  /// Get device pixel ratio
  double get devicePixelRatio => MediaQuery.of(this).devicePixelRatio;

  /// Get text scale factor
  double get textScaleFactor => MediaQuery.of(this).textScaler.scale(1.0);

  /// Get safe area padding
  EdgeInsets get safeAreaPadding => MediaQuery.of(this).padding;

  /// Get view insets (keyboard height, etc.)
  EdgeInsets get viewInsets => MediaQuery.of(this).viewInsets;

  /// Check if keyboard is visible
  bool get isKeyboardVisible => viewInsets.bottom > 0;
}

/// Adaptive grid builder
///
/// Creates a grid with adaptive column count based on screen size
class AdaptiveGrid extends StatelessWidget {
  const AdaptiveGrid({
    super.key,
    required this.children,
    this.mobileColumns = 2,
    this.tabletColumns = 3,
    this.desktopColumns = 4,
    this.spacing = 16.0,
    this.aspectRatio = 1.0,
  });

  /// Grid items
  final List<Widget> children;

  /// Number of columns on mobile
  final int mobileColumns;

  /// Number of columns on tablet
  final int tabletColumns;

  /// Number of columns on desktop
  final int desktopColumns;

  /// Spacing between items
  final double spacing;

  /// Aspect ratio of items
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final int columnCount = context.responsive<int>(
      mobile: mobileColumns,
      tablet: tabletColumns,
      desktop: desktopColumns,
    );

    return GridView.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columnCount,
        crossAxisSpacing: spacing,
        mainAxisSpacing: spacing,
        childAspectRatio: aspectRatio,
      ),
      itemCount: children.length,
      itemBuilder: (context, index) => children[index],
    );
  }
}

/// Value based on screen size
class ResponsiveValue<T> {
  const ResponsiveValue({
    required this.mobile,
    this.tablet,
    this.desktop,
    this.desktopLarge,
  });

  final T mobile;
  final T? tablet;
  final T? desktop;
  final T? desktopLarge;

  T getValue(BuildContext context) {
    return context.responsive<T>(
      mobile: mobile,
      tablet: tablet,
      desktop: desktop,
      desktopLarge: desktopLarge,
    );
  }
}
