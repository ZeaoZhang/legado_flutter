/// 翻页动画类型
enum PageAnimationType {
  /// 覆盖动画
  cover,

  /// 滑动动画
  slide,

  /// 仿真动画
  simulation,

  /// 滚动动画
  scroll,

  /// 无动画
  none,

  /// 淡入淡出动画
  fade,

  /// 缩放动画
  scale,

  /// 3D旋转动画
  rotation3D,
}

/// 翻页动画类型扩展
extension PageAnimationTypeExtension on PageAnimationType {
  /// 显示名称
  String get displayName {
    switch (this) {
      case PageAnimationType.cover:
        return '覆盖';
      case PageAnimationType.slide:
        return '滑动';
      case PageAnimationType.simulation:
        return '仿真';
      case PageAnimationType.scroll:
        return '滚动';
      case PageAnimationType.none:
        return '无动画';
      case PageAnimationType.fade:
        return '淡入淡出';
      case PageAnimationType.scale:
        return '缩放';
      case PageAnimationType.rotation3D:
        return '3D旋转';
    }
  }

  /// 动画描述
  String get description {
    switch (this) {
      case PageAnimationType.cover:
        return '新页面覆盖旧页面';
      case PageAnimationType.slide:
        return '页面左右滑动切换';
      case PageAnimationType.simulation:
        return '模拟真实翻书效果';
      case PageAnimationType.scroll:
        return '垂直滚动翻页';
      case PageAnimationType.none:
        return '直接切换，无过渡';
      case PageAnimationType.fade:
        return '淡出淡入过渡';
      case PageAnimationType.scale:
        return '缩放过渡效果';
      case PageAnimationType.rotation3D:
        return '3D立体翻转';
    }
  }
}

/// 翻页方向
enum PageDirection {
  /// 向前翻页
  forward,

  /// 向后翻页
  backward,
}

/// 翻页状态
enum PageState {
  /// 静止状态
  idle,

  /// 拖拽中
  dragging,

  /// 动画中
  animating,

  /// 取消动画
  canceling,
}

/// 页面位置信息
class PagePosition {
  final double dx;
  final double dy;
  final double width;
  final double height;

  const PagePosition({
    required this.dx,
    required this.dy,
    required this.width,
    required this.height,
  });

  PagePosition copyWith({
    double? dx,
    double? dy,
    double? width,
    double? height,
  }) {
    return PagePosition(
      dx: dx ?? this.dx,
      dy: dy ?? this.dy,
      width: width ?? this.width,
      height: height ?? this.height,
    );
  }

  @override
  String toString() {
    return 'PagePosition(dx: $dx, dy: $dy, size: ${width}x$height)';
  }
}
