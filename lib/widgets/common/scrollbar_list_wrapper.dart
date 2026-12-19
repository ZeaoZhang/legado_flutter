import 'package:flutter/cupertino.dart';

/// 滚动条列表包装组件
/// 为列表添加可拖动的滚动条指示器，显示当前位置
class ScrollbarListWrapper extends StatelessWidget {
  const ScrollbarListWrapper({
    super.key,
    required this.child,
    required this.controller,
    this.thumbVisibility = true,
    this.thickness = 6.0,
    this.thicknessWhileDragging = 10.0,
    this.radius = const Radius.circular(3.0),
    this.radiusWhileDragging = const Radius.circular(5.0),
  });

  /// 子组件（通常是 CustomScrollView 或其他可滚动组件）
  final Widget child;

  /// 滚动控制器
  final ScrollController controller;

  /// 是否始终显示滚动条
  final bool thumbVisibility;

  /// 滚动条默认粗细
  final double thickness;

  /// 拖动时滚动条粗细
  final double thicknessWhileDragging;

  /// 滚动条默认圆角
  final Radius radius;

  /// 拖动时滚动条圆角
  final Radius radiusWhileDragging;

  @override
  Widget build(BuildContext context) {
    // 使用 CupertinoScrollbar 保持 iOS 风格一致性
    return CupertinoScrollbar(
      controller: controller,
      thumbVisibility: thumbVisibility,
      thickness: thickness,
      thicknessWhileDragging: thicknessWhileDragging,
      radius: radius,
      radiusWhileDragging: radiusWhileDragging,
      child: child,
    );
  }
}
