import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

/// 无动画翻页实现
///
/// 直接切换页面，无过渡动画
/// 性能最优，适合快速阅读场景
class NonePageDelegate extends PageDelegateBase {
  /// 最小拖拽距离（像素）
  static const double _minDragDistance = 50.0;

  NonePageDelegate({
    required super.animationController,
    required super.config,
    required super.pageSize,
    super.onPageChange,
  });

  @override
  void onDragStart(DragStartDetails details) {
    // 无动画模式不需要特殊处理
  }

  @override
  void onDragUpdate(DragUpdateDetails details) {
    // 无动画模式不需要实时更新
  }

  @override
  PageDirection onDragEnd(DragEndDetails details) {
    if (startPosition == null || dragPosition == null) {
      return PageDirection.none;
    }

    // 计算拖拽距离
    final double dx = (dragPosition!.dx - startPosition!.dx).abs();
    final double dy = (dragPosition!.dy - startPosition!.dy).abs();

    // 只有当拖拽距离超过最小阈值，且水平方向为主要方向时，才触发翻页
    if (dx > _minDragDistance && dx > dy) {
      // 判断方向
      final PageDirection direction = determineDragDirection(
        startPosition!,
        dragPosition!,
      );

      if (direction != PageDirection.none) {
        // 直接回调，不启动动画
        return direction;
      }
    }

    return PageDirection.none;
  }

  @override
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
  ) {
    // 无动画模式：直接绘制当前页，不显示过渡效果
    if (currentPage != null) {
      drawTextPage(canvas, size, currentPage, Offset.zero);
    }
  }

  @override
  Future<void> startAnimation(PageDirection direction) async {
    // 无动画模式：直接完成，不执行动画
    // 立即设置为完成状态
    animationController.value = 1.0;
  }

  @override
  Future<void> cancelAnimation() async {
    // 无动画模式：直接重置
    animationController.value = 0.0;
  }
}
