import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/text_page.dart';

/// 滑动翻页动画

class SlidePageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;

  SlidePageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.slide);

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

    if (_currentDirection == PageDirection.forward && nextPage != null) {
      // 向前翻页：当前页面向左滑出，下一页面从右侧滑入
      final currentOffset = Offset(-size.width * progress, 0);
      final nextOffset = Offset(size.width * (1 - progress), 0);

      _drawTextPage(
        canvas,
        size,
        nextPage,
        nextOffset,
        selection: null,
      ); // Only current page has selection
      _drawTextPage(
        canvas,
        size,
        currentPage,
        currentOffset,
        selection: selection,
      );
    } else if (_currentDirection == PageDirection.backward &&
        previousPage != null) {
      // 向后翻页：当前页面向右滑出，上一页面从左侧滑入
      final currentOffset = Offset(size.width * progress, 0);
      final previousOffset = Offset(-size.width * (1 - progress), 0);

      _drawTextPage(
        canvas,
        size,
        previousPage,
        previousOffset,
        selection: null,
      );
      _drawTextPage(
        canvas,
        size,
        currentPage,
        currentOffset,
        selection: selection,
      );
    } else {
      // 无翻页或无目标页面，直接绘制当前页面
      _drawTextPage(
        canvas,
        size,
        currentPage,
        Offset.zero,
        selection: selection,
      );
    }
  }

  void _drawTextPage(
    Canvas canvas,
    Size size,
    TextPage page,
    Offset offset, {
    TextSelection? selection,
  }) {
    canvas.save();

    // 设置裁剪区域
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.translate(offset.dx, offset.dy);

    // 绘制背景
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    TextPage pageToDraw = page;
    if (selection != null && selection.isValid) {
      pageToDraw = page.selectRange(selection.start, selection.end - 1);
    } else {
      pageToDraw = page.clearSelection();
    }

    // 绘制文本行
    for (final line in pageToDraw.lines) {
      _drawTextLineWithOpacity(canvas, line, 1.0);
    }

    canvas.restore();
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
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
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
  void dispose() {
    // 清理资源
  }
}
