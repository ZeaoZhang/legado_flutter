import 'package:json_annotation/json_annotation.dart';

part 'reading_settings.g.dart';

/// Reading interface settings
@JsonSerializable(explicitToJson: true)
class ReadingSettings {
  /// Text selectable
  final bool textSelectAble;

  /// Text full justify (align both sides)
  final bool textFullJustify;

  /// Text bottom justify
  final bool textBottomJustify;

  /// Read body to line height
  final bool readBodyToLh;

  /// Use Chinese layout
  final bool useZhLayout;

  /// Use anti-aliasing
  final bool useAntiAlias;

  /// Hide status bar
  final bool hideStatusBar;

  /// Hide navigation bar
  final bool hideNavigationBar;

  /// Auto read speed (1-10)
  final int autoReadSpeed;

  /// Read brightness (0-255)
  final int readBrightness;

  /// Night brightness (0-255)
  final int nightBrightness;

  /// Show read title bar addition info
  final bool showReadTitleBarAddition;

  /// Read bar style follow page theme
  final bool readBarStyleFollowPage;

  /// Click action for top-left area
  final int clickActionTL;

  /// Click action for top-center area
  final int clickActionTC;

  /// Click action for top-right area
  final int clickActionTR;

  /// Click action for middle-left area
  final int clickActionML;

  /// Click action for middle-center area (menu)
  final int clickActionMC;

  /// Click action for middle-right area
  final int clickActionMR;

  /// Click action for bottom-left area
  final int clickActionBL;

  /// Click action for bottom-center area
  final int clickActionBC;

  /// Click action for bottom-right area
  final int clickActionBR;

  /// No animation scroll page
  final bool noAnimScrollPage;

  /// Volume key page turning
  final bool volumeKeyPage;

  /// Volume key page turning when playing audio
  final bool volumeKeyPageOnPlay;

  /// Mouse wheel page turning
  final bool mouseWheelPage;

  /// Key page on long press
  final bool keyPageOnLongPress;

  /// Page touch slop threshold
  final int pageTouchSlop;

  /// Content select speak mode
  final int contentSelectSpeakMod;

  /// Preview image by click
  final bool previewImageByClick;

  /// Padding display cutouts (for devices with notch)
  final bool paddingDisplayCutouts;

  /// Read URL open in browser
  final bool readUrlInBrowser;

  /// Brightness view position (left or right)
  final bool brightnessVwPos;

  /// Double page horizontal mode
  final String? doublePageHorizontal;

  /// Progress bar behavior (page or chapter)
  final String progressBarBehavior;

  const ReadingSettings({
    this.textSelectAble = true,
    this.textFullJustify = true,
    this.textBottomJustify = true,
    this.readBodyToLh = true,
    this.useZhLayout = false,
    this.useAntiAlias = false,
    this.hideStatusBar = false,
    this.hideNavigationBar = false,
    this.autoReadSpeed = 10,
    this.readBrightness = 100,
    this.nightBrightness = 100,
    this.showReadTitleBarAddition = true,
    this.readBarStyleFollowPage = false,
    this.clickActionTL = 2,
    this.clickActionTC = 2,
    this.clickActionTR = 1,
    this.clickActionML = 2,
    this.clickActionMC = 0,
    this.clickActionMR = 1,
    this.clickActionBL = 2,
    this.clickActionBC = 1,
    this.clickActionBR = 1,
    this.noAnimScrollPage = false,
    this.volumeKeyPage = true,
    this.volumeKeyPageOnPlay = true,
    this.mouseWheelPage = true,
    this.keyPageOnLongPress = false,
    this.pageTouchSlop = 0,
    this.contentSelectSpeakMod = 0,
    this.previewImageByClick = false,
    this.paddingDisplayCutouts = false,
    this.readUrlInBrowser = false,
    this.brightnessVwPos = false,
    this.doublePageHorizontal,
    this.progressBarBehavior = 'page',
  });

  factory ReadingSettings.fromJson(Map<String, dynamic> json) =>
      _$ReadingSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$ReadingSettingsToJson(this);

  ReadingSettings copyWith({
    bool? textSelectAble,
    bool? textFullJustify,
    bool? textBottomJustify,
    bool? readBodyToLh,
    bool? useZhLayout,
    bool? useAntiAlias,
    bool? hideStatusBar,
    bool? hideNavigationBar,
    int? autoReadSpeed,
    int? readBrightness,
    int? nightBrightness,
    bool? showReadTitleBarAddition,
    bool? readBarStyleFollowPage,
    int? clickActionTL,
    int? clickActionTC,
    int? clickActionTR,
    int? clickActionML,
    int? clickActionMC,
    int? clickActionMR,
    int? clickActionBL,
    int? clickActionBC,
    int? clickActionBR,
    bool? noAnimScrollPage,
    bool? volumeKeyPage,
    bool? volumeKeyPageOnPlay,
    bool? mouseWheelPage,
    bool? keyPageOnLongPress,
    int? pageTouchSlop,
    int? contentSelectSpeakMod,
    bool? previewImageByClick,
    bool? paddingDisplayCutouts,
    bool? readUrlInBrowser,
    bool? brightnessVwPos,
    String? doublePageHorizontal,
    String? progressBarBehavior,
  }) {
    return ReadingSettings(
      textSelectAble: textSelectAble ?? this.textSelectAble,
      textFullJustify: textFullJustify ?? this.textFullJustify,
      textBottomJustify: textBottomJustify ?? this.textBottomJustify,
      readBodyToLh: readBodyToLh ?? this.readBodyToLh,
      useZhLayout: useZhLayout ?? this.useZhLayout,
      useAntiAlias: useAntiAlias ?? this.useAntiAlias,
      hideStatusBar: hideStatusBar ?? this.hideStatusBar,
      hideNavigationBar: hideNavigationBar ?? this.hideNavigationBar,
      autoReadSpeed: autoReadSpeed ?? this.autoReadSpeed,
      readBrightness: readBrightness ?? this.readBrightness,
      nightBrightness: nightBrightness ?? this.nightBrightness,
      showReadTitleBarAddition:
          showReadTitleBarAddition ?? this.showReadTitleBarAddition,
      readBarStyleFollowPage:
          readBarStyleFollowPage ?? this.readBarStyleFollowPage,
      clickActionTL: clickActionTL ?? this.clickActionTL,
      clickActionTC: clickActionTC ?? this.clickActionTC,
      clickActionTR: clickActionTR ?? this.clickActionTR,
      clickActionML: clickActionML ?? this.clickActionML,
      clickActionMC: clickActionMC ?? this.clickActionMC,
      clickActionMR: clickActionMR ?? this.clickActionMR,
      clickActionBL: clickActionBL ?? this.clickActionBL,
      clickActionBC: clickActionBC ?? this.clickActionBC,
      clickActionBR: clickActionBR ?? this.clickActionBR,
      noAnimScrollPage: noAnimScrollPage ?? this.noAnimScrollPage,
      volumeKeyPage: volumeKeyPage ?? this.volumeKeyPage,
      volumeKeyPageOnPlay: volumeKeyPageOnPlay ?? this.volumeKeyPageOnPlay,
      mouseWheelPage: mouseWheelPage ?? this.mouseWheelPage,
      keyPageOnLongPress: keyPageOnLongPress ?? this.keyPageOnLongPress,
      pageTouchSlop: pageTouchSlop ?? this.pageTouchSlop,
      contentSelectSpeakMod:
          contentSelectSpeakMod ?? this.contentSelectSpeakMod,
      previewImageByClick: previewImageByClick ?? this.previewImageByClick,
      paddingDisplayCutouts:
          paddingDisplayCutouts ?? this.paddingDisplayCutouts,
      readUrlInBrowser: readUrlInBrowser ?? this.readUrlInBrowser,
      brightnessVwPos: brightnessVwPos ?? this.brightnessVwPos,
      doublePageHorizontal: doublePageHorizontal ?? this.doublePageHorizontal,
      progressBarBehavior: progressBarBehavior ?? this.progressBarBehavior,
    );
  }
}
