import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';

/// 淡入淡出翻页动画
class FadePageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;

  FadePageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.fade);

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

    // 淡入淡出效果：当前页面逐渐透明，目标页面逐渐显示
    if (_currentDirection == PageDirection.forward && nextPage != null) {
      // 向前翻页：当前页面淡出，下一页面淡入
      _drawTextPageWithOpacity(canvas, size, nextPage, Offset.zero, progress);
      _drawTextPageWithOpacity(
        canvas,
        size,
        currentPage,
        Offset.zero,
        1.0 - progress,
      );
    } else if (_currentDirection == PageDirection.backward &&
        previousPage != null) {
      // 向后翻页：当前页面淡出，上一页面淡入
      _drawTextPageWithOpacity(
        canvas,
        size,
        previousPage,
        Offset.zero,
        progress,
      );
      _drawTextPageWithOpacity(
        canvas,
        size,
        currentPage,
        Offset.zero,
        1.0 - progress,
      );
    } else {
      // 无翻页或无目标页面，直接绘制当前页面
      _drawTextPageWithOpacity(canvas, size, currentPage, Offset.zero, 1.0);
    }
  }

  void _drawTextPageWithOpacity(
    Canvas canvas,
    Size size,
    TextPage page,
    Offset offset,
    double opacity,
  ) {
    canvas.save();

    // 设置裁剪区域
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.translate(offset.dx, offset.dy);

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
    final TextStyle baseStyle = TextStyle(
      fontSize: 18.0,
      color: Colors.black87.withValues(alpha: opacity),
    );

    final TextPainter textPainter = TextPainter(
      text: TextSpan(text: line.textSpan.text, style: baseStyle),
      textDirection: TextDirection.ltr,
    );

    textPainter.layout();
    textPainter.paint(canvas, Offset(0, line.lineTop));
    textPainter.dispose();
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
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Future<void> cancelAnimation() async {
    await animationController.animateBack(
      0.0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    // 清理资源
  }
}
