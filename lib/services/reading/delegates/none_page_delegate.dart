import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';

/// 无动画翻页 - 直接切换
class NonePageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;
  bool _shouldTurnPage = false;

  NonePageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.none);

  @override
  void onPanStart(DragStartDetails details) {
    _startX = details.localPosition.dx;
    _currentX = _startX;
    _currentDirection = null;
    _shouldTurnPage = false;
    animationController.stop();
    animationController.value = 0.0;
  }

  @override
  void onPanUpdate(DragUpdateDetails details) {
    _currentX = details.localPosition.dx;
    final deltaX = _currentX - _startX;

    // 判断翻页方向，但不显示动画
    if (_currentDirection == null && deltaX.abs() > 10) {
      _currentDirection = deltaX > 0
          ? PageDirection.backward
          : PageDirection.forward;
    }
  }

  @override
  void onPanEnd(DragEndDetails details) {
    if (_currentDirection == null) return;

    final deltaX = _currentX - _startX;
    final velocity = details.velocity.pixelsPerSecond.dx;

    // 判断是否应该翻页
    _shouldTurnPage = deltaX.abs() > _size.width * 0.3 || velocity.abs() > 300;

    if (_shouldTurnPage) {
      // 直接完成翻页，无动画
      animationController.value = 1.0;
      completeAnimation(_currentDirection!);
    } else {
      // 取消翻页
      animationController.value = 0.0;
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

    // 无动画模式：直接显示当前页面，不显示过渡效果
    if (_currentDirection == null || animationController.value == 0.0) {
      _drawTextPage(canvas, size, currentPage, Offset.zero);
    } else if (animationController.value >= 1.0) {
      // 已完成翻页，显示目标页面
      if (_currentDirection == PageDirection.forward && nextPage != null) {
        _drawTextPage(canvas, size, nextPage, Offset.zero);
      } else if (_currentDirection == PageDirection.backward &&
          previousPage != null) {
        _drawTextPage(canvas, size, previousPage, Offset.zero);
      } else {
        _drawTextPage(canvas, size, currentPage, Offset.zero);
      }
    } else {
      // 拖拽过程中仍显示当前页面
      _drawTextPage(canvas, size, currentPage, Offset.zero);
    }
  }

  void _drawTextPage(Canvas canvas, Size size, TextPage page, Offset offset) {
    canvas.save();

    // 设置裁剪区域
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.translate(offset.dx, offset.dy);

    // 绘制背景
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // 绘制文本行
    for (final line in page.lines) {
      _drawTextLineWithOpacity(canvas, line, 1.0);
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
    // 无动画，直接完成
    animationController.value = 1.0;
  }

  @override
  Future<void> cancelAnimation() async {
    // 无动画，直接重置
    animationController.value = 0.0;
  }

  @override
  void dispose() {
    // 清理资源
  }
}
