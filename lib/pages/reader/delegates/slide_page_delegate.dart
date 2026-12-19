import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

/// 滑动翻页动画实现
///
/// 旧页面和新页面同时移动
/// 旧页面滑出，新页面滑入
/// 类似于PageView的效果
class SlidePageDelegate extends PageDelegateBase {
  /// 拖拽进度 (0.0 - 1.0)
  double _dragProgress = 0.0;

  /// 翻页方向
  PageDirection _direction = PageDirection.none;

  SlidePageDelegate({
    required super.animationController,
    required super.config,
    required super.pageSize,
    super.onPageChange,
  }) {
    // 监听动画进度
    animationController.addListener(_onAnimationUpdate);
  }

  /// 动画进度更新回调
  void _onAnimationUpdate() {
    // 动画进度也更新 _dragProgress
    _dragProgress = animationController.value;
  }

  @override
  void onDragStart(DragStartDetails details) {
    _dragProgress = 0.0;
    _direction = PageDirection.none;
  }

  @override
  void onDragUpdate(DragUpdateDetails details) {
    if (startPosition == null) return;

    final double dx = details.localPosition.dx - startPosition!.dx;

    // 根据拖拽方向确定翻页方向
    if (dx > 0) {
      _direction = PageDirection.previous;
      _dragProgress = (dx / pageSize.width).clamp(0.0, 1.0);
    } else if (dx < 0) {
      _direction = PageDirection.next;
      _dragProgress = (dx.abs() / pageSize.width).clamp(0.0, 1.0);
    }
  }

  @override
  PageDirection onDragEnd(DragEndDetails details) {
    // 根据拖拽速度和距离决定是完成翻页还是取消
    final double velocity = details.velocity.pixelsPerSecond.dx;
    final double distance = _dragProgress;

    // 判断条件：
    // 1. 拖拽距离超过一半
    // 2. 或者拖拽速度足够快（超过500像素/秒）
    if (distance > 0.5 || velocity.abs() > 500) {
      // 完成翻页
      startAnimation(_direction);
      return _direction;
    } else {
      // 取消翻页
      cancelAnimation();
      _direction = PageDirection.none;
      return PageDirection.none;
    }
  }

  @override
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
  ) {
    // 获取动画进度
    final double progress = _dragProgress;

    if (_direction == PageDirection.next &&
        nextPage != null &&
        currentPage != null) {
      // 向左滑动，显示下一页

      // 1. 计算旧页偏移（向左滑出）
      final double oldOffset = -size.width * progress;

      // 2. 绘制旧页（当前页向左移动）
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(oldOffset, 0, size.width, size.height));
      drawTextPage(canvas, size, currentPage, Offset(oldOffset, 0));
      canvas.restore();

      // 3. 计算新页偏移（从右滑入）
      final double newOffset = size.width * (1 - progress);

      // 4. 绘制新页（下一页从右侧进入）
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(newOffset, 0, size.width, size.height));
      drawTextPage(canvas, size, nextPage, Offset(newOffset, 0));
      canvas.restore();
    } else if (_direction == PageDirection.previous &&
        previousPage != null &&
        currentPage != null) {
      // 向右滑动，显示上一页

      // 1. 计算旧页偏移（向右滑出）
      final double oldOffset = size.width * progress;

      // 2. 绘制旧页（当前页向右移动）
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));
      drawTextPage(canvas, size, currentPage, Offset(oldOffset, 0));
      canvas.restore();

      // 3. 计算新页偏移（从左滑入）
      final double newOffset = -size.width * (1 - progress);

      // 4. 绘制新页（上一页从左侧进入）
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(newOffset, 0, size.width, size.height));
      drawTextPage(canvas, size, previousPage, Offset(newOffset, 0));
      canvas.restore();
    } else {
      // 无动画状态，直接绘制当前页
      if (currentPage != null) {
        drawTextPage(canvas, size, currentPage, Offset.zero);
      }
    }
  }

  @override
  Future<void> startAnimation(PageDirection direction) async {
    _direction = direction;
    await super.startAnimation(direction);
  }

  @override
  Future<void> cancelAnimation() async {
    // 反向动画回到起始状态
    if (_dragProgress > 0) {
      await animationController.reverse(from: _dragProgress);
    }
    _direction = PageDirection.none;
    _dragProgress = 0.0;
  }

  @override
  void dispose() {
    animationController.removeListener(_onAnimationUpdate);
    super.dispose();
  }
}
