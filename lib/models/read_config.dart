import 'package:flutter/material.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/reading/reader_typography_preset.dart';

part 'read_config.g.dart';

const Object _copySentinel = Object();

@JsonSerializable()
class ReadConfig {
  // 字体大小
  @JsonKey(name: 'text_size')
  final int textSize;

  // 行间距
  @JsonKey(name: 'line_spacing')
  final double lineSpacing;

  // 段落间距
  @JsonKey(name: 'paragraph_spacing')
  final double paragraphSpacing;

  // 字体
  @JsonKey(name: 'text_font')
  final String? textFont;

  // 是否粗体
  @JsonKey(name: 'text_bold')
  final bool textBold;

  // 翻页动画
  @JsonKey(name: 'page_anim')
  final int pageAnim;

  // 阅读模式
  @JsonKey(name: 'read_mode')
  final int readMode;

  // 主题
  final String theme;

  // 背景颜色 (十六进制字符串)
  @JsonKey(name: 'bg_color')
  final String? bgColorHex;

  // 背景图片路径
  @JsonKey(name: 'background_image')
  final String? backgroundImage;

  // 背景图片模糊半径
  @JsonKey(name: 'background_image_blur')
  final double backgroundImageBlur;

  // 背景图片透明度
  @JsonKey(name: 'background_image_opacity')
  final double backgroundImageOpacity;

  // 文字颜色 (十六进制字符串)
  @JsonKey(name: 'text_color')
  final String? textColorHex;

  // 页边距
  @JsonKey(name: 'padding_left')
  final double paddingLeft;
  @JsonKey(name: 'padding_top')
  final double paddingTop;
  @JsonKey(name: 'padding_right')
  final double paddingRight;
  @JsonKey(name: 'padding_bottom')
  final double paddingBottom;

  // 屏幕常亮
  @JsonKey(name: 'screen_always_on')
  final bool screenAlwaysOn;

  // 音量键翻页
  @JsonKey(name: 'volume_key_page')
  final bool volumeKeyPage;

  // 全屏阅读
  @JsonKey(name: 'full_screen')
  final bool fullScreen;

  // 隐藏状态栏
  @JsonKey(name: 'hide_status_bar')
  final bool hideStatusBar;

  // 隐藏导航栏
  @JsonKey(name: 'hide_navigation_bar')
  final bool hideNavigationBar;

  // Android版本对齐的新字段
  // 是否反转目录
  @JsonKey(name: 'reverse_toc')
  final bool reverseToc;

  // 是否重新分段
  @JsonKey(name: 're_segment')
  final bool reSegment;

  // 图片显示样式
  @JsonKey(name: 'image_style')
  final String? imageStyle;

  // 是否使用替换规则
  @JsonKey(name: 'use_replace_rule')
  final bool? useReplaceRule;

  // 要删除的标签
  @JsonKey(name: 'del_tag')
  final int delTag;

  // 文字转语音引擎
  @JsonKey(name: 'tts_engine')
  final String? ttsEngine;

  // 是否拆分长章节
  @JsonKey(name: 'split_long_chapter')
  final bool splitLongChapter;

  // 模拟阅读模式
  @JsonKey(name: 'read_simulating')
  final bool readSimulating;

  // 阅读模拟开始日期 (ISO 8601 string)
  @JsonKey(name: 'start_date')
  final String? startDate;

  // 模拟开始章节
  @JsonKey(name: 'start_chapter')
  final int? startChapter;

  // 每日章节数
  @JsonKey(name: 'daily_chapters')
  final int dailyChapters;

  // 字间距
  @JsonKey(name: 'letter_spacing')
  final double letterSpacing;

  // 文本对齐方式 (0=left, 1=center, 2=justify)
  @JsonKey(name: 'text_align')
  final int textAlignValue;

  // 显示标题
  @JsonKey(name: 'show_title')
  final bool showTitle;

  // 显示顶部章节名
  @JsonKey(name: 'show_top_title')
  final bool showTopTitle;

  // 显示进度
  @JsonKey(name: 'show_progress')
  final bool showProgress;

  // 显示时间
  @JsonKey(name: 'show_time')
  final bool showTime;

  // 显示电量
  @JsonKey(name: 'show_battery')
  final bool showBattery;

  // 自动翻到下一章（用于朗读）
  @JsonKey(name: 'auto_next_chapter')
  final bool autoNextChapter;

  // Auto-scroll interval in seconds
  @JsonKey(name: 'auto_scroll_interval')
  final double autoScrollInterval;

  ReadConfig({
    this.textSize = 20, // 阅读 App 常用大小 18-22
    this.lineSpacing = 1.8, // 阅读 App 常用行距 1.5-2.0
    this.paragraphSpacing = 16.0, // 段落间距适当增大
    this.textFont, // 默认使用系统字体
    this.textBold = false,
    this.pageAnim = 1, // 默认覆盖动画
    this.readMode = 0, // 默认分页模式
    this.theme = 'light',
    this.bgColorHex,
    this.backgroundImage,
    this.backgroundImageBlur = 0.0,
    this.backgroundImageOpacity = 1.0,
    this.textColorHex,
    this.paddingLeft = 16.0, // 左右边距加大，阅读更舒适
    this.paddingTop = 10.0, // 增加上边距，避免与状态栏太近
    this.paddingRight = 16.0,
    this.paddingBottom = 30.0, // 增加下边距，为进度条留出空间
    this.screenAlwaysOn = false,
    this.volumeKeyPage = true,
    this.fullScreen = false,
    this.hideStatusBar = false,
    this.hideNavigationBar = false,
    // Android版本对齐字段
    this.reverseToc = false,
    this.reSegment = false,
    this.imageStyle,
    this.useReplaceRule,
    this.delTag = 0,
    this.ttsEngine,
    this.splitLongChapter = true,
    this.readSimulating = false,
    this.startDate,
    this.startChapter,
    this.dailyChapters = 3,
    this.letterSpacing = 0.0,
    this.textAlignValue = 2, // 默认两端对齐
    this.showTitle = true,
    this.showTopTitle = true,
    this.showProgress = true,
    this.showTime = true,
    this.showBattery = true,
    this.autoNextChapter = true,
    this.autoScrollInterval = 5.0, // Default to 5 seconds
  });

  factory ReadConfig.fromJson(Map<String, dynamic> json) =>
      _$ReadConfigFromJson(json);

  Map<String, dynamic> toJson() => _$ReadConfigToJson(this);

  ReadConfig copyWith({
    int? textSize,
    double? lineSpacing,
    double? paragraphSpacing,
    String? textFont,
    bool? textBold,
    int? pageAnim,
    int? readMode,
    String? theme,
    String? bgColorHex,
    Object? backgroundImage = _copySentinel,
    double? backgroundImageBlur,
    double? backgroundImageOpacity,
    String? textColorHex,
    double? paddingLeft,
    double? paddingTop,
    double? paddingRight,
    double? paddingBottom,
    bool? screenAlwaysOn,
    bool? volumeKeyPage,
    bool? fullScreen,
    bool? hideStatusBar,
    bool? hideNavigationBar,
    // Android版本对齐字段
    bool? reverseToc,
    bool? reSegment,
    String? imageStyle,
    bool? useReplaceRule,
    int? delTag,
    String? ttsEngine,
    bool? splitLongChapter,
    bool? readSimulating,
    String? startDate,
    int? startChapter,
    int? dailyChapters,
    double? letterSpacing,
    int? textAlignValue,
    bool? showTitle,
    bool? showTopTitle,
    bool? showProgress,
    bool? showTime,
    bool? showBattery,
    bool? autoNextChapter,
    double? autoScrollInterval,
  }) {
    return ReadConfig(
      textSize: textSize ?? this.textSize,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      textFont: textFont ?? this.textFont,
      textBold: textBold ?? this.textBold,
      pageAnim: pageAnim ?? this.pageAnim,
      readMode: readMode ?? this.readMode,
      theme: theme ?? this.theme,
      bgColorHex: bgColorHex ?? this.bgColorHex,
      backgroundImage: identical(backgroundImage, _copySentinel)
          ? this.backgroundImage
          : backgroundImage as String?,
      backgroundImageBlur: backgroundImageBlur ?? this.backgroundImageBlur,
      backgroundImageOpacity:
          backgroundImageOpacity ?? this.backgroundImageOpacity,
      textColorHex: textColorHex ?? this.textColorHex,
      paddingLeft: paddingLeft ?? this.paddingLeft,
      paddingTop: paddingTop ?? this.paddingTop,
      paddingRight: paddingRight ?? this.paddingRight,
      paddingBottom: paddingBottom ?? this.paddingBottom,
      screenAlwaysOn: screenAlwaysOn ?? this.screenAlwaysOn,
      volumeKeyPage: volumeKeyPage ?? this.volumeKeyPage,
      fullScreen: fullScreen ?? this.fullScreen,
      hideStatusBar: hideStatusBar ?? this.hideStatusBar,
      hideNavigationBar: hideNavigationBar ?? this.hideNavigationBar,
      // Android版本对齐字段
      reverseToc: reverseToc ?? this.reverseToc,
      reSegment: reSegment ?? this.reSegment,
      imageStyle: imageStyle ?? this.imageStyle,
      useReplaceRule: useReplaceRule ?? this.useReplaceRule,
      delTag: delTag ?? this.delTag,
      ttsEngine: ttsEngine ?? this.ttsEngine,
      splitLongChapter: splitLongChapter ?? this.splitLongChapter,
      readSimulating: readSimulating ?? this.readSimulating,
      startDate: startDate ?? this.startDate,
      startChapter: startChapter ?? this.startChapter,
      dailyChapters: dailyChapters ?? this.dailyChapters,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      textAlignValue: textAlignValue ?? this.textAlignValue,
      showTitle: showTitle ?? this.showTitle,
      showTopTitle: showTopTitle ?? this.showTopTitle,
      showProgress: showProgress ?? this.showProgress,
      showTime: showTime ?? this.showTime,
      showBattery: showBattery ?? this.showBattery,
      autoNextChapter: autoNextChapter ?? this.autoNextChapter,
      autoScrollInterval: autoScrollInterval ?? this.autoScrollInterval,
    );
  }

  // Computed properties and getters

  /// 背景颜色 (Color对象)
  Color get backgroundColor => _parseColor(bgColorHex, Colors.white);

  /// 是否配置了背景图片
  bool get hasBackgroundImage =>
      backgroundImage != null && backgroundImage!.trim().isNotEmpty;

  /// 文字颜色 (Color对象)
  Color get textColor => _parseColor(textColorHex, Colors.black);

  static final _nonHexDigit = RegExp(r'[^0-9a-fA-F]');

  static Color _parseColor(String? hex, Color fallback) {
    if (hex == null) return fallback;
    final digits = hex.startsWith('#') ? hex.substring(1) : hex;
    if ((digits.length != 6 && digits.length != 8) ||
        _nonHexDigit.hasMatch(digits)) {
      return fallback;
    }
    final value = int.parse(digits, radix: 16);
    return Color(digits.length == 6 ? 0xFF000000 | value : value);
  }

  // Expose hex values for serialization compatibility
  @Deprecated('Use bgColorHex instead')
  String? get bgColor => bgColorHex;

  @Deprecated('Use textColorHex instead')
  String? get textColorValue => textColorHex;

  /// 文本样式
  TextStyle get textStyle {
    return TextStyle(
      fontSize: textSize.toDouble(),
      fontWeight: textBold ? FontWeight.bold : FontWeight.normal,
      fontFamily: textFont,
      letterSpacing: letterSpacing,
    );
  }

  /// 文本对齐方式
  TextAlign get textAlign {
    switch (textAlignValue) {
      case 0:
        return TextAlign.left;
      case 1:
        return TextAlign.center;
      case 2:
        return TextAlign.justify;
      default:
        return TextAlign.justify;
    }
  }

  /// 页边距
  EdgeInsets get pageMargin {
    return EdgeInsets.fromLTRB(
      paddingLeft,
      paddingTop,
      paddingRight,
      paddingBottom,
    );
  }

  /// 阅读界面使用的统一页内边距
  EdgeInsets get pagePadding => pageMargin;

  /// 是否是深色模式
  bool get isDark => backgroundColor.computeLuminance() < 0.5;

  // Static factory methods for predefined themes

  /// 白天模式配置 - 阅读 App 常用配置
  static ReadConfig get defaultConfig {
    final typography = ReaderTypographyPreset.standard.presetValues;
    return ReadConfig(
      theme: 'light',
      bgColorHex: '#FFFAFAFA', // 米白色，比纯白更护眼
      backgroundImage: null,
      backgroundImageBlur: 0.0,
      backgroundImageOpacity: 1.0,
      textColorHex: '#FF333333', // 深灰色，比纯黑更柔和
      textSize: typography.textSize,
      lineSpacing: typography.lineSpacing,
      paragraphSpacing: typography.paragraphSpacing,
      letterSpacing: typography.letterSpacing,
      paddingLeft: typography.paddingHorizontal,
      paddingRight: typography.paddingHorizontal,
      paddingTop: typography.paddingTop,
      paddingBottom: typography.paddingBottom,
      showTitle: true,
      showTopTitle: true,
      showProgress: true,
      showTime: true,
      showBattery: true,
      textAlignValue: 2,
    );
  }

  /// 夜间模式配置
  static ReadConfig get darkConfig {
    final typography = ReaderTypographyPreset.standard.presetValues;
    return ReadConfig(
      theme: 'dark',
      bgColorHex: '#FF1C1C1E', // iOS 深色背景
      backgroundImage: null,
      backgroundImageBlur: 0.0,
      backgroundImageOpacity: 1.0,
      textColorHex: '#FFD1D1D6', // iOS 深色模式文字色
      textSize: typography.textSize,
      lineSpacing: typography.lineSpacing,
      paragraphSpacing: typography.paragraphSpacing,
      letterSpacing: typography.letterSpacing,
      paddingLeft: typography.paddingHorizontal,
      paddingRight: typography.paddingHorizontal,
      paddingTop: typography.paddingTop,
      paddingBottom: typography.paddingBottom,
      showTitle: true,
      showTopTitle: true,
      showProgress: true,
      showTime: true,
      showBattery: true,
      textAlignValue: 2,
    );
  }

  static ReadConfig get eyeCareConfig {
    final typography = ReaderTypographyPreset.standard.presetValues;
    return ReadConfig(
      theme: 'eyeCare',
      bgColorHex: '#FFCCE8CF', // 经典绿豆沙护眼色
      backgroundImage: null,
      backgroundImageBlur: 0.0,
      backgroundImageOpacity: 1.0,
      textColorHex: '#FF2D3A2E', // 深绿色文字
      textSize: typography.textSize,
      lineSpacing: typography.lineSpacing,
      paragraphSpacing: typography.paragraphSpacing,
      letterSpacing: typography.letterSpacing,
      paddingLeft: typography.paddingHorizontal,
      paddingRight: typography.paddingHorizontal,
      paddingTop: typography.paddingTop,
      paddingBottom: typography.paddingBottom,
      showTitle: true,
      showTopTitle: true,
      showProgress: true,
      showTime: true,
      showBattery: true,
      textAlignValue: 2,
    );
  }

  /// 羊皮纸模式配置 - 仿古纸张
  static ReadConfig get parchmentConfig {
    final typography = ReaderTypographyPreset.standard.presetValues;
    return ReadConfig(
      theme: 'parchment',
      bgColorHex: '#FFF5E6D3', // 羊皮纸色
      backgroundImage: null,
      backgroundImageBlur: 0.0,
      backgroundImageOpacity: 1.0,
      textColorHex: '#FF4A3728', // 深棕色文字
      textSize: typography.textSize,
      lineSpacing: typography.lineSpacing,
      paragraphSpacing: typography.paragraphSpacing,
      letterSpacing: typography.letterSpacing,
      paddingLeft: typography.paddingHorizontal,
      paddingRight: typography.paddingHorizontal,
      paddingTop: typography.paddingTop,
      paddingBottom: typography.paddingBottom,
      showTitle: true,
      showTopTitle: true,
      showProgress: true,
      showTime: true,
      showBattery: true,
      textAlignValue: 2,
    );
  }

  /// 纯黑模式配置 - OLED 省电
  static ReadConfig get amoledConfig {
    final typography = ReaderTypographyPreset.standard.presetValues;
    return ReadConfig(
      theme: 'amoled',
      bgColorHex: '#FF000000', // 纯黑
      backgroundImage: null,
      backgroundImageBlur: 0.0,
      backgroundImageOpacity: 1.0,
      textColorHex: '#FFCCCCCC', // 浅灰文字
      textSize: typography.textSize,
      lineSpacing: typography.lineSpacing,
      paragraphSpacing: typography.paragraphSpacing,
      letterSpacing: typography.letterSpacing,
      paddingLeft: typography.paddingHorizontal,
      paddingRight: typography.paddingHorizontal,
      paddingTop: typography.paddingTop,
      paddingBottom: typography.paddingBottom,
      showTitle: true,
      showTopTitle: true,
      showProgress: true,
      showTime: true,
      showBattery: true,
      textAlignValue: 2,
    );
  }
}
