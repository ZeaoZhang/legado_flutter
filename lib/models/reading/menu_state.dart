/// 阅读器菜单状态枚举
///
/// 定义阅读器各种菜单的显示状态
enum ReaderMenuType {
  /// 无菜单显示
  none,

  /// 底部菜单栏
  bottomBar,

  /// 设置菜单（字体、颜色、布局）
  settings,

  /// 章节列表
  chapterList,

  /// 更多选项
  moreOptions,

  /// 朗读控制（预留）
  readAloud,
}

/// 阅读器菜单状态
///
/// 管理当前显示的菜单类型
class ReaderMenuState {
  /// 当前显示的菜单
  final ReaderMenuType currentMenu;

  /// 底部菜单栏是否可见
  bool get isBottomBarVisible => currentMenu != ReaderMenuType.none;

  /// 设置菜单是否可见
  bool get isSettingsVisible => currentMenu == ReaderMenuType.settings;

  /// 章节列表是否可见
  bool get isChapterListVisible => currentMenu == ReaderMenuType.chapterList;

  /// 更多选项是否可见
  bool get isMoreOptionsVisible => currentMenu == ReaderMenuType.moreOptions;

  /// 朗读控制是否可见
  bool get isReadAloudVisible => currentMenu == ReaderMenuType.readAloud;

  const ReaderMenuState({this.currentMenu = ReaderMenuType.none});

  /// 创建无菜单状态
  const ReaderMenuState.hidden() : currentMenu = ReaderMenuType.none;

  /// 创建底部菜单栏状态
  const ReaderMenuState.bottomBar() : currentMenu = ReaderMenuType.bottomBar;

  /// 创建设置菜单状态
  const ReaderMenuState.settings() : currentMenu = ReaderMenuType.settings;

  /// 创建章节列表状态
  const ReaderMenuState.chapterList()
    : currentMenu = ReaderMenuType.chapterList;

  /// 创建更多选项状态
  const ReaderMenuState.moreOptions()
    : currentMenu = ReaderMenuType.moreOptions;

  /// 切换到指定菜单
  ReaderMenuState switchTo(ReaderMenuType type) {
    return ReaderMenuState(currentMenu: type);
  }

  /// 隐藏所有菜单
  ReaderMenuState hide() {
    return const ReaderMenuState.hidden();
  }

  /// 切换底部菜单栏
  ReaderMenuState toggleBottomBar() {
    return ReaderMenuState(
      currentMenu: currentMenu == ReaderMenuType.none
          ? ReaderMenuType.bottomBar
          : ReaderMenuType.none,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReaderMenuState && other.currentMenu == currentMenu;
  }

  @override
  int get hashCode => currentMenu.hashCode;
}
