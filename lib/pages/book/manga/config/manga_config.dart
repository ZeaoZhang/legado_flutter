import 'package:shared_preferences/shared_preferences.dart';

/// 漫画阅读方向
enum MangaDirection {
  /// 水平翻页
  horizontal,

  /// 垂直滚动
  vertical,
}

/// 漫画缩放模式
enum MangaScaleMode {
  /// 适应宽度
  fitWidth,

  /// 适应高度
  fitHeight,

  /// 自由缩放
  free,
}

/// 漫画阅读配置
class MangaConfig {
  MangaConfig({
    this.direction = MangaDirection.vertical,
    this.scaleMode = MangaScaleMode.fitWidth,
    this.preloadCount = 3,
    this.backgroundColor = 0xFF000000,
    this.enableDoubleTapZoom = true,
    this.enablePinchZoom = true,
    this.disableClickScroll = false,
    this.showPageIndicator = true,
    this.showChapterName = true,
    this.showProgressRatio = true,
  });

  /// 阅读方向
  final MangaDirection direction;

  /// 缩放模式
  final MangaScaleMode scaleMode;

  /// 预加载页数（前后各N页）
  final int preloadCount;

  /// 背景色
  final int backgroundColor;

  /// 启用双击缩放
  final bool enableDoubleTapZoom;

  /// 启用捏合缩放
  final bool enablePinchZoom;

  /// 禁用点击翻页
  final bool disableClickScroll;

  /// 显示页码指示器
  final bool showPageIndicator;

  /// 显示章节名称
  final bool showChapterName;

  /// 显示进度百分比
  final bool showProgressRatio;

  static const String _keyDirection = 'manga_direction';
  static const String _keyScaleMode = 'manga_scale_mode';
  static const String _keyPreloadCount = 'manga_preload_count';
  static const String _keyBackgroundColor = 'manga_background_color';
  static const String _keyEnableDoubleTapZoom = 'manga_enable_double_tap_zoom';
  static const String _keyEnablePinchZoom = 'manga_enable_pinch_zoom';
  static const String _keyDisableClickScroll = 'manga_disable_click_scroll';
  static const String _keyShowPageIndicator = 'manga_show_page_indicator';
  static const String _keyShowChapterName = 'manga_show_chapter_name';
  static const String _keyShowProgressRatio = 'manga_show_progress_ratio';

  /// 从SharedPreferences加载配置
  static Future<MangaConfig> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    return MangaConfig(
      direction: MangaDirection
          .values[prefs.getInt(_keyDirection) ?? MangaDirection.vertical.index],
      scaleMode: MangaScaleMode
          .values[prefs.getInt(_keyScaleMode) ?? MangaScaleMode.fitWidth.index],
      preloadCount: prefs.getInt(_keyPreloadCount) ?? 3,
      backgroundColor: prefs.getInt(_keyBackgroundColor) ?? 0xFF000000,
      enableDoubleTapZoom: prefs.getBool(_keyEnableDoubleTapZoom) ?? true,
      enablePinchZoom: prefs.getBool(_keyEnablePinchZoom) ?? true,
      disableClickScroll: prefs.getBool(_keyDisableClickScroll) ?? false,
      showPageIndicator: prefs.getBool(_keyShowPageIndicator) ?? true,
      showChapterName: prefs.getBool(_keyShowChapterName) ?? true,
      showProgressRatio: prefs.getBool(_keyShowProgressRatio) ?? true,
    );
  }

  /// 保存配置到SharedPreferences
  Future<void> save() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    await prefs.setInt(_keyDirection, direction.index);
    await prefs.setInt(_keyScaleMode, scaleMode.index);
    await prefs.setInt(_keyPreloadCount, preloadCount);
    await prefs.setInt(_keyBackgroundColor, backgroundColor);
    await prefs.setBool(_keyEnableDoubleTapZoom, enableDoubleTapZoom);
    await prefs.setBool(_keyEnablePinchZoom, enablePinchZoom);
    await prefs.setBool(_keyDisableClickScroll, disableClickScroll);
    await prefs.setBool(_keyShowPageIndicator, showPageIndicator);
    await prefs.setBool(_keyShowChapterName, showChapterName);
    await prefs.setBool(_keyShowProgressRatio, showProgressRatio);
  }

  /// 复制并修改配置
  MangaConfig copyWith({
    MangaDirection? direction,
    MangaScaleMode? scaleMode,
    int? preloadCount,
    int? backgroundColor,
    bool? enableDoubleTapZoom,
    bool? enablePinchZoom,
    bool? disableClickScroll,
    bool? showPageIndicator,
    bool? showChapterName,
    bool? showProgressRatio,
  }) {
    return MangaConfig(
      direction: direction ?? this.direction,
      scaleMode: scaleMode ?? this.scaleMode,
      preloadCount: preloadCount ?? this.preloadCount,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      enableDoubleTapZoom: enableDoubleTapZoom ?? this.enableDoubleTapZoom,
      enablePinchZoom: enablePinchZoom ?? this.enablePinchZoom,
      disableClickScroll: disableClickScroll ?? this.disableClickScroll,
      showPageIndicator: showPageIndicator ?? this.showPageIndicator,
      showChapterName: showChapterName ?? this.showChapterName,
      showProgressRatio: showProgressRatio ?? this.showProgressRatio,
    );
  }
}
