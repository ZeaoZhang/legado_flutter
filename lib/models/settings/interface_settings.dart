import 'package:json_annotation/json_annotation.dart';

part 'interface_settings.g.dart';

/// Interface and theme settings
@JsonSerializable(explicitToJson: true)
class InterfaceSettings {
  /// Theme mode (0: auto, 1: light, 2: dark, 3: e-ink)
  final String themeMode;

  /// Transparent status bar
  final bool transparentStatusBar;

  /// Immersive navigation bar
  final bool immNavigationBar;

  /// Screen orientation (auto, portrait, landscape)
  final String? screenOrientation;

  /// System typefaces index
  final int systemTypefaces;

  /// Bar elevation (shadow depth)
  final int elevation;

  /// Use default cover
  final bool useDefaultCover;

  /// Load cover only on WiFi
  final bool loadCoverOnlyWifi;

  /// Optimize render (use canvas recorder)
  final bool optimizeRender;

  /// Show manga UI mode
  final bool showMangaUi;

  const InterfaceSettings({
    this.themeMode = '0',
    this.transparentStatusBar = true,
    this.immNavigationBar = true,
    this.screenOrientation,
    this.systemTypefaces = 0,
    this.elevation = 4,
    this.useDefaultCover = false,
    this.loadCoverOnlyWifi = false,
    this.optimizeRender = false,
    this.showMangaUi = true,
  });

  factory InterfaceSettings.fromJson(Map<String, dynamic> json) =>
      _$InterfaceSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$InterfaceSettingsToJson(this);

  InterfaceSettings copyWith({
    String? themeMode,
    bool? transparentStatusBar,
    bool? immNavigationBar,
    String? screenOrientation,
    int? systemTypefaces,
    int? elevation,
    bool? useDefaultCover,
    bool? loadCoverOnlyWifi,
    bool? optimizeRender,
    bool? showMangaUi,
  }) {
    return InterfaceSettings(
      themeMode: themeMode ?? this.themeMode,
      transparentStatusBar: transparentStatusBar ?? this.transparentStatusBar,
      immNavigationBar: immNavigationBar ?? this.immNavigationBar,
      screenOrientation: screenOrientation ?? this.screenOrientation,
      systemTypefaces: systemTypefaces ?? this.systemTypefaces,
      elevation: elevation ?? this.elevation,
      useDefaultCover: useDefaultCover ?? this.useDefaultCover,
      loadCoverOnlyWifi: loadCoverOnlyWifi ?? this.loadCoverOnlyWifi,
      optimizeRender: optimizeRender ?? this.optimizeRender,
      showMangaUi: showMangaUi ?? this.showMangaUi,
    );
  }

  /// Check if current mode is night theme
  bool get isNightTheme {
    switch (themeMode) {
      case '1':
        return false;
      case '2':
        return true;
      case '3':
        return false;
      default:
        return false;
    }
  }

  /// Check if current mode is e-ink mode
  bool get isEInkMode => themeMode == '3';
}
