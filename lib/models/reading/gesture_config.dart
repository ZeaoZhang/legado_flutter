/// 手势配置模型
///
/// 定义9宫格点击区域和对应的动作配置
class GestureConfig {
  /// 点击区域配置映射
  final Map<ClickArea, ClickAction> areaActionMap;

  const GestureConfig({required this.areaActionMap});

  /// 默认配置：左区域翻上页，右区域翻下页,中心区域显示菜单
  factory GestureConfig.defaultConfig() {
    return GestureConfig(
      areaActionMap: const {
        ClickArea.topLeft: ClickAction.previousPage,
        ClickArea.topCenter: ClickAction.none,
        ClickArea.topRight: ClickAction.nextPage,
        ClickArea.middleLeft: ClickAction.previousPage,
        ClickArea.middleCenter: ClickAction.showMenu,
        ClickArea.middleRight: ClickAction.nextPage,
        ClickArea.bottomLeft: ClickAction.previousPage,
        ClickArea.bottomCenter: ClickAction.none,
        ClickArea.bottomRight: ClickAction.nextPage,
      },
    );
  }

  /// 获取指定区域的动作
  ClickAction getAction(ClickArea area) {
    return areaActionMap[area] ?? ClickAction.none;
  }

  /// 根据点击位置计算所在区域
  static ClickArea getAreaFromPosition(
    double dx,
    double dy,
    double screenWidth,
    double screenHeight,
  ) {
    final horizontalZone = dx < screenWidth / 3
        ? 0
        : dx < screenWidth * 2 / 3
        ? 1
        : 2;
    final verticalZone = dy < screenHeight / 3
        ? 0
        : dy < screenHeight * 2 / 3
        ? 1
        : 2;

    return ClickArea.values[verticalZone * 3 + horizontalZone];
  }

  /// 复制配置并修改部分设置
  GestureConfig copyWith({Map<ClickArea, ClickAction>? areaActionMap}) {
    return GestureConfig(areaActionMap: areaActionMap ?? this.areaActionMap);
  }

  /// 序列化为 JSON
  Map<String, dynamic> toJson() {
    return {
      'areaActionMap': areaActionMap.map(
        (key, value) => MapEntry(key.index.toString(), value.index),
      ),
    };
  }

  /// 从 JSON 反序列化
  factory GestureConfig.fromJson(Map<String, dynamic> json) {
    final Map<ClickArea, ClickAction> map = {};
    final areaActionMap = json['areaActionMap'] as Map<String, dynamic>?;
    if (areaActionMap != null) {
      areaActionMap.forEach((key, value) {
        final areaIndex = int.tryParse(key);
        final actionIndex = value is int ? value : null;
        if (areaIndex != null &&
            actionIndex != null &&
            areaIndex >= 0 &&
            areaIndex < ClickArea.values.length &&
            actionIndex >= 0 &&
            actionIndex < ClickAction.values.length) {
          map[ClickArea.values[areaIndex]] = ClickAction.values[actionIndex];
        }
      });
    }
    return GestureConfig(
      areaActionMap: map.isNotEmpty
          ? map
          : GestureConfig.defaultConfig().areaActionMap,
    );
  }
}

/// 9宫格点击区域
enum ClickArea {
  topLeft,
  topCenter,
  topRight,
  middleLeft,
  middleCenter,
  middleRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}

/// 点击动作类型
enum ClickAction {
  none,
  showMenu,
  nextPage,
  previousPage,
  nextChapter,
  previousChapter,
  addBookmark,
  search,
  brightness,
  autoScroll,
}

/// 点击动作扩展方法
extension ClickActionExtension on ClickAction {
  String get displayName {
    switch (this) {
      case ClickAction.none:
        return '无操作';
      case ClickAction.showMenu:
        return '显示菜单';
      case ClickAction.nextPage:
        return '下一页';
      case ClickAction.previousPage:
        return '上一页';
      case ClickAction.nextChapter:
        return '下一章';
      case ClickAction.previousChapter:
        return '上一章';
      case ClickAction.addBookmark:
        return '添加书签';
      case ClickAction.search:
        return '搜索';
      case ClickAction.brightness:
        return '亮度调节';
      case ClickAction.autoScroll:
        return '自动滚动';
    }
  }
}

/// 点击区域扩展方法
extension ClickAreaExtension on ClickArea {
  String get displayName {
    switch (this) {
      case ClickArea.topLeft:
        return '左上';
      case ClickArea.topCenter:
        return '中上';
      case ClickArea.topRight:
        return '右上';
      case ClickArea.middleLeft:
        return '左中';
      case ClickArea.middleCenter:
        return '中心';
      case ClickArea.middleRight:
        return '右中';
      case ClickArea.bottomLeft:
        return '左下';
      case ClickArea.bottomCenter:
        return '中下';
      case ClickArea.bottomRight:
        return '右下';
    }
  }
}
