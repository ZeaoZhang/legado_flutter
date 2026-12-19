import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';

/// 覆盖翻页动画
class CoverPageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;

  CoverPageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.cover);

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

    // 确定翻页方向
    if (_currentDirection == null && deltaX.abs() > 10) {
      _currentDirection = deltaX > 0
          ? PageDirection.backward
          : PageDirection.forward;
    }

    // 更新动画进度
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

    // 绘制背景页面
    TextPage? backgroundPage;
    if (_currentDirection == PageDirection.forward && nextPage != null) {
      backgroundPage = nextPage;
    } else if (_currentDirection == PageDirection.backward &&
        previousPage != null) {
      backgroundPage = previousPage;
    }

    if (backgroundPage != null) {
      _drawTextPage(canvas, size, backgroundPage, Offset.zero);
    }

    // 绘制覆盖页面
    double offsetX = 0.0;
    if (_currentDirection == PageDirection.forward) {
      offsetX = -position.dx;
    } else if (_currentDirection == PageDirection.backward) {
      offsetX = size.width - position.dx;
    }

    final pageOffset = Offset(offsetX, 0);
    _drawTextPage(canvas, size, currentPage, pageOffset);

    // 绘制阴影
    if (_currentDirection != null && animationController.value > 0) {
      _drawShadow(canvas, size, pageOffset, _currentDirection!);
    }
  }

  void _drawTextPage(Canvas canvas, Size size, TextPage page, Offset offset) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);

    // 绘制背景
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // 绘制文本行
    for (final line in page.lines) {
      _drawTextLine(canvas, line);
    }

    canvas.restore();
  }

  void _drawTextLine(Canvas canvas, TextLine line) {
    final TextPainter textPainter = TextPainter(
      text: line.textSpan,
      textDirection: TextDirection.ltr,
    );

    textPainter.layout();
    textPainter.paint(canvas, Offset(0, line.lineTop));
    textPainter.dispose();
  }

  void _drawShadow(
    Canvas canvas,
    Size size,
    Offset pageOffset,
    PageDirection direction,
  ) {
    final shadowPaint = Paint()
      ..shader = LinearGradient(
        begin: direction == PageDirection.forward
            ? Alignment.centerRight
            : Alignment.centerLeft,
        end: direction == PageDirection.forward
            ? Alignment.centerLeft
            : Alignment.centerRight,
        colors: [
          Colors.black.withValues(alpha: 0.3 * animationController.value),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    const shadowWidth = 20.0;
    Rect shadowRect;

    if (direction == PageDirection.forward) {
      shadowRect = Rect.fromLTWH(
        pageOffset.dx - shadowWidth,
        0,
        shadowWidth,
        size.height,
      );
    } else {
      shadowRect = Rect.fromLTWH(
        pageOffset.dx + size.width,
        0,
        shadowWidth,
        size.height,
      );
    }

    canvas.drawRect(shadowRect, shadowPaint);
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

  @override
  void dispose() {
    // 清理资源
  }
}
