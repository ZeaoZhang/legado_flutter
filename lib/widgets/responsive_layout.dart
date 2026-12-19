import 'package:flutter/material.dart';

/// 响应式布局组件
/// 根据屏幕宽度自动切换窄屏/宽屏布局
class ResponsiveLayout extends StatelessWidget {
  const ResponsiveLayout({
    super.key,
    required this.narrowLayout,
    required this.wideLayout,
    this.breakpoint = 600,
  });

  /// 窄屏布局（手机）
  final Widget narrowLayout;

  /// 宽屏布局（平板/桌面）
  final Widget wideLayout;

  /// 断点宽度（默认 600dp）
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= breakpoint) {
          return wideLayout;
        }
        return narrowLayout;
      },
    );
  }
}

/// 判断当前是否为宽屏
bool isWideScreen(BuildContext context, {double breakpoint = 600}) {
  return MediaQuery.of(context).size.width >= breakpoint;
}
