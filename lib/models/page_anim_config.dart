/// 翻页动画类型枚举
enum PageAnimType {
  /// 无动画
  none(0, '无动画'),

  /// 覆盖
  cover(1, '覆盖'),

  /// 滑动
  slide(2, '滑动'),

  /// 仿真翻页
  simulation(3, '仿真'),

  /// 滚动
  scroll(4, '滚动'),

  /// 淡入淡出
  fade(5, '淡入淡出');

  const PageAnimType(this.value, this.label);

  final int value;
  final String label;

  static PageAnimType fromValue(int value) {
    return PageAnimType.values.firstWhere(
      (e) => e.value == value,
      orElse: () => PageAnimType.cover,
    );
  }
}

/// 点击区域动作类型
enum ClickAction {
  /// 无动作
  none(-1, '无动作'),

  /// 菜单
  menu(0, '菜单'),

  /// 下一页
  nextPage(1, '下一页'),

  /// 上一页
  prevPage(2, '上一页'),

  /// 下一章
  nextChapter(3, '下一章'),

  /// 上一章
  prevChapter(4, '上一章'),

  /// 朗读上一段
  readAloudPrevParagraph(5, '朗读上一段'),

  /// 朗读下一段
  readAloudNextParagraph(6, '朗读下一段'),

  /// 添加书签
  addBookmark(7, '添加书签'),

  /// 编辑内容
  editContent(8, '编辑内容'),

  /// 替换净化开关
  toggleReplace(9, '替换净化开关'),

  /// 目录
  chapterList(10, '目录'),

  /// 搜索
  search(11, '搜索'),

  /// 同步进度
  syncProgress(12, '同步进度'),

  /// 朗读暂停/继续
  readAloudToggle(13, '朗读暂停/继续');

  const ClickAction(this.value, this.label);

  final int value;
  final String label;

  static ClickAction fromValue(int value) {
    return ClickAction.values.firstWhere(
      (e) => e.value == value,
      orElse: () => ClickAction.none,
    );
  }
}

/// 点击区域配置
class ClickAreaConfig {
  final ClickAction topLeft;
  final ClickAction topCenter;
  final ClickAction topRight;
  final ClickAction middleLeft;
  final ClickAction middleCenter;
  final ClickAction middleRight;
  final ClickAction bottomLeft;
  final ClickAction bottomCenter;
  final ClickAction bottomRight;

  const ClickAreaConfig({
    this.topLeft = ClickAction.none,
    this.topCenter = ClickAction.menu,
    this.topRight = ClickAction.none,
    this.middleLeft = ClickAction.prevPage,
    this.middleCenter = ClickAction.menu,
    this.middleRight = ClickAction.nextPage,
    this.bottomLeft = ClickAction.none,
    this.bottomCenter = ClickAction.menu,
    this.bottomRight = ClickAction.none,
  });

  ClickAreaConfig copyWith({
    ClickAction? topLeft,
    ClickAction? topCenter,
    ClickAction? topRight,
    ClickAction? middleLeft,
    ClickAction? middleCenter,
    ClickAction? middleRight,
    ClickAction? bottomLeft,
    ClickAction? bottomCenter,
    ClickAction? bottomRight,
  }) {
    return ClickAreaConfig(
      topLeft: topLeft ?? this.topLeft,
      topCenter: topCenter ?? this.topCenter,
      topRight: topRight ?? this.topRight,
      middleLeft: middleLeft ?? this.middleLeft,
      middleCenter: middleCenter ?? this.middleCenter,
      middleRight: middleRight ?? this.middleRight,
      bottomLeft: bottomLeft ?? this.bottomLeft,
      bottomCenter: bottomCenter ?? this.bottomCenter,
      bottomRight: bottomRight ?? this.bottomRight,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'topLeft': topLeft.value,
      'topCenter': topCenter.value,
      'topRight': topRight.value,
      'middleLeft': middleLeft.value,
      'middleCenter': middleCenter.value,
      'middleRight': middleRight.value,
      'bottomLeft': bottomLeft.value,
      'bottomCenter': bottomCenter.value,
      'bottomRight': bottomRight.value,
    };
  }

  factory ClickAreaConfig.fromJson(Map<String, dynamic> json) {
    return ClickAreaConfig(
      topLeft: ClickAction.fromValue(json['topLeft'] as int? ?? -1),
      topCenter: ClickAction.fromValue(json['topCenter'] as int? ?? 0),
      topRight: ClickAction.fromValue(json['topRight'] as int? ?? -1),
      middleLeft: ClickAction.fromValue(json['middleLeft'] as int? ?? 2),
      middleCenter: ClickAction.fromValue(json['middleCenter'] as int? ?? 0),
      middleRight: ClickAction.fromValue(json['middleRight'] as int? ?? 1),
      bottomLeft: ClickAction.fromValue(json['bottomLeft'] as int? ?? -1),
      bottomCenter: ClickAction.fromValue(json['bottomCenter'] as int? ?? 0),
      bottomRight: ClickAction.fromValue(json['bottomRight'] as int? ?? -1),
    );
  }

  ClickAction getActionForPosition(
    double dx,
    double dy,
    double width,
    double height,
  ) {
    // 3x3 grid division
    final horizontalSection = dx < width / 3 ? 0 : (dx < width * 2 / 3 ? 1 : 2);
    final verticalSection = dy < height / 3 ? 0 : (dy < height * 2 / 3 ? 1 : 2);

    if (verticalSection == 0) {
      // Top row
      if (horizontalSection == 0) return topLeft;
      if (horizontalSection == 1) return topCenter;
      return topRight;
    } else if (verticalSection == 1) {
      // Middle row
      if (horizontalSection == 0) return middleLeft;
      if (horizontalSection == 1) return middleCenter;
      return middleRight;
    } else {
      // Bottom row
      if (horizontalSection == 0) return bottomLeft;
      if (horizontalSection == 1) return bottomCenter;
      return bottomRight;
    }
  }
}
