import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

/// 页面绘制器
///
/// 使用CustomPainter绘制文本页面和翻页动画
class PagePainter extends CustomPainter {
  /// 翻页动画委托
  final PageDelegateBase delegate;

  /// 当前页
  final TextPage? currentPage;

  /// 下一页
  final TextPage? nextPage;

  /// 上一页
  final TextPage? previousPage;

  PagePainter({
    required this.delegate,
    required this.currentPage,
    required this.nextPage,
    required this.previousPage,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 使用委托绘制页面
    delegate.drawPage(canvas, size, currentPage, nextPage, previousPage);
  }

  @override
  bool shouldRepaint(PagePainter oldDelegate) {
    // 只要有任何变化都重绘
    return oldDelegate.currentPage != currentPage ||
        oldDelegate.nextPage != nextPage ||
        oldDelegate.previousPage != previousPage ||
        oldDelegate.delegate != delegate;
  }
}
