import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';

/// 缩放翻页动画
class ScalePageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;

  ScalePageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.scale);

  @override
  void onPanStart(DragStartDetails details) {
    _startX = details.localPosition.dx;
    _currentX = _startX;
    _currentDirection = null;
    animationController.stop();
  }

  @override
  void onPanUpdate(DragUpdateDetails details) {
    _currentX = details.localPosition.dx;
    final deltaX = _currentX - _startX;

    if (_currentDirection == null && deltaX.abs() > 10) {
      _currentDirection = deltaX > 0
          ? PageDirection.backward
          : PageDirection.forward;
    }

    if (_currentDirection != null) {
      final progress = (deltaX.abs() / _size.width).clamp(0.0, 1.0);
      animationController.value = progress;
    }
  }

  @override
  void onPanEnd(DragEndDetails details) {
    if (_currentDirection == null) return;

    final deltaX = _currentX - _startX;
    final velocity = details.velocity.pixelsPerSecond.dx;
    final shouldComplete =
        deltaX.abs() > _size.width * 0.3 || velocity.abs() > 300;

    if (shouldComplete) {
      completeAnimation(_currentDirection!);
    } else {
      cancelAnimation();
    }
  }

  @override
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
    PagePosition position, {
    TextSelection? selection,
  }) {
    _size = size;

    if (currentPage == null) return;

    final progress = animationController.value;

    // 缩放效果：当前页面缩小淡出，目标页面放大淡入
    if (_currentDirection == PageDirection.forward && nextPage != null) {
      // 向前翻页：当前页面缩小，下一页面放大
      _drawScaledPage(
        canvas,
        size,
        currentPage,
        1.0 - progress * 0.3,
        1.0 - progress,
      );
      _drawScaledPage(canvas, size, nextPage, 0.8 + progress * 0.2, progress);
    } else if (_currentDirection == PageDirection.backward &&
        previousPage != null) {
      // 向后翻页：当前页面缩小，上一页面放大
      _drawScaledPage(
        canvas,
        size,
        currentPage,
        1.0 - progress * 0.3,
        1.0 - progress,
      );
      _drawScaledPage(
        canvas,
        size,
        previousPage,
        0.8 + progress * 0.2,
        progress,
      );
    } else {
      // 无翻页或无目标页面，直接绘制当前页面
      _drawScaledPage(canvas, size, currentPage, 1.0, 1.0);
    }
  }

  void _drawScaledPage(
    Canvas canvas,
    Size size,
    TextPage page,
    double scale,
    double opacity,
  ) {
    canvas.save();

    // 设置裁剪区域
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));

    // 缩放中心点为屏幕中心
    final centerX = size.width / 2;
    final centerY = size.height / 2;

    // 移动到中心点
    canvas.translate(centerX, centerY);

    // 缩放
    canvas.scale(scale);

    // 移回原点
    canvas.translate(-centerX, -centerY);

    // 绘制背景（带透明度）
    final bgPaint = Paint()..color = Colors.white.withValues(alpha: opacity);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // 绘制文本行（带透明度）
    for (final line in page.lines) {
      _drawTextLineWithOpacity(canvas, line, opacity);
    }

    canvas.restore();
  }

  void _drawTextLineWithOpacity(Canvas canvas, TextLine line, double opacity) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: line.text,
        style: line.textSpan.style?.copyWith(
          color: line.textSpan.style?.color?.withValues(alpha: opacity),
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(canvas, Offset(line.textLayout.first.left, line.lineTop));
  }

  @override
  PageDirection? calculateDirection(DragUpdateDetails details) {
    final deltaX = details.localPosition.dx - _startX;
    if (deltaX.abs() < 10) return null;
    return deltaX > 0 ? PageDirection.backward : PageDirection.forward;
  }

  @override
  bool canTurnPage(
    PageDirection direction,
    int currentPageIndex,
    int totalPages,
  ) {
    if (direction == PageDirection.forward) {
      return currentPageIndex < totalPages - 1;
    } else {
      return currentPageIndex > 0;
    }
  }

  @override
  Future<void> completeAnimation(PageDirection direction) async {
    await animationController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  Future<void> cancelAnimation() async {
    await animationController.animateBack(
      0.0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    // 清理资源
  }
}
