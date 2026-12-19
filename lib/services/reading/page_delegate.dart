import 'package:flutter/material.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';

/// 翻页动画委托基类
abstract class PageDelegate {
  final PageAnimationType animationType;
  final AnimationController animationController;

  PageDelegate({
    required this.animationType,
    required this.animationController,
  });

  /// 开始拖拽
  void onPanStart(DragStartDetails details);

  /// 拖拽更新
  void onPanUpdate(DragUpdateDetails details);

  /// 拖拽结束
  void onPanEnd(DragEndDetails details);

  /// 绘制页面
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
    PagePosition position, {
    TextSelection? selection,
  });

  /// 计算翻页方向
  PageDirection? calculateDirection(DragUpdateDetails details);

  /// 是否可以翻页
  bool canTurnPage(
    PageDirection direction,
    int currentPageIndex,
    int totalPages,
  );

  /// 完成翻页动画
  Future<void> completeAnimation(PageDirection direction);

  /// 取消翻页动画
  Future<void> cancelAnimation();

  /// 释放资源
  void dispose();
}
