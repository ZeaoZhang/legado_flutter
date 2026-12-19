import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/text_page.dart';

/// 仿真翻页动画（模拟真实书页翻页效果）
class SimulationPageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;

  // 翻页路径点
  late Offset _touchPoint;
  late Offset _bezierControl1;
  late Offset _bezierControl2;

  SimulationPageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.simulation);

  @override
  void onPanStart(DragStartDetails details) {
    _startX = details.localPosition.dx;
    _currentX = _startX;
    _currentDirection = null;
    _touchPoint = details.localPosition;
    animationController.stop();
  }

  @override
  void onPanUpdate(DragUpdateDetails details) {
    _currentX = details.localPosition.dx;
    _touchPoint = details.localPosition;
    final deltaX = _currentX - _startX;

    if (_currentDirection == null && deltaX.abs() > 10) {
      _currentDirection = deltaX > 0
          ? PageDirection.backward
          : PageDirection.forward;
    }

    if (_currentDirection != null) {
      _updateBezierPath();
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

  void _updateBezierPath() {
    if (_currentDirection == null) return;

    final width = _size.width;
    final height = _size.height;

    if (_currentDirection == PageDirection.forward) {
      // 向前翻页：从右边缘开始翻页
      final t = (_startX - _currentX) / width;
      final x = width - width * t;
      _bezierControl1 = Offset(x, _touchPoint.dy * 0.4);
      _bezierControl2 = Offset(x, _touchPoint.dy * 0.6 + height * 0.4);
    } else {
      // 向后翻页：从左边缘开始翻页
      final t = (_currentX - _startX) / width;
      final x = width * t;
      _bezierControl1 = Offset(x, _touchPoint.dy * 0.4);
      _bezierControl2 = Offset(x, _touchPoint.dy * 0.6 + height * 0.4);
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
      // 绘制下一页作为背景
      _drawTextPage(canvas, size, nextPage, Offset.zero);

      // 绘制翻页效果
      if (progress > 0) {
        _drawPageTurn(canvas, size, currentPage, progress, true);
      } else {
        _drawTextPage(canvas, size, currentPage, Offset.zero);
      }
    } else if (_currentDirection == PageDirection.backward &&
        previousPage != null) {
      // 绘制上一页作为背景
      _drawTextPage(canvas, size, previousPage, Offset.zero);

      // 绘制翻页效果
      if (progress > 0) {
        _drawPageTurn(canvas, size, currentPage, progress, false);
      } else {
        _drawTextPage(canvas, size, currentPage, Offset.zero);
      }
    } else {
      _drawTextPage(canvas, size, currentPage, Offset.zero);
    }
  }

  void _drawPageTurn(
    Canvas canvas,
    Size size,
    TextPage page,
    double progress,
    bool isForward,
  ) {
    canvas.save();

    // 创建翻页路径
    final path = Path();

    if (isForward) {
      // 向前翻页路径
      final cornerX = size.width * (1 - progress);
      path.moveTo(cornerX, 0);
      path.quadraticBezierTo(
        _bezierControl1.dx,
        _bezierControl1.dy,
        size.width * 0.5,
        size.height * 0.5,
      );
      path.quadraticBezierTo(
        _bezierControl2.dx,
        _bezierControl2.dy,
        cornerX,
        size.height,
      );
      path.lineTo(size.width, size.height);
      path.lineTo(size.width, 0);
      path.close();
    } else {
      // 向后翻页路径
      final cornerX = size.width * progress;
      path.moveTo(cornerX, 0);
      path.quadraticBezierTo(
        _bezierControl1.dx,
        _bezierControl1.dy,
        size.width * 0.5,
        size.height * 0.5,
      );
      path.quadraticBezierTo(
        _bezierControl2.dx,
        _bezierControl2.dy,
        cornerX,
        size.height,
      );
      path.lineTo(0, size.height);
      path.lineTo(0, 0);
      path.close();
    }

    // 裁剪并绘制翻页部分
    canvas.clipPath(path);

    // 应用3D变换效果
    final transform = Matrix4.identity();
    transform.setEntry(3, 2, 0.001); // 透视

    final rotationAngle = progress * math.pi * 0.3;
    if (isForward) {
      transform.rotateY(-rotationAngle);
    } else {
      transform.rotateY(rotationAngle);
    }

    canvas.transform(transform.storage);

    _drawTextPage(canvas, size, page, Offset.zero);

    // 绘制阴影
    _drawPageShadow(canvas, size, progress, isForward);

    canvas.restore();
  }

  void _drawPageShadow(
    Canvas canvas,
    Size size,
    double progress,
    bool isForward,
  ) {
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.3 * progress)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);

    if (isForward) {
      final shadowPath = Path();
      shadowPath.moveTo(size.width * (1 - progress), 0);
      shadowPath.lineTo(size.width * (1 - progress) - 20, 0);
      shadowPath.lineTo(size.width * (1 - progress) - 20, size.height);
      shadowPath.lineTo(size.width * (1 - progress), size.height);
      shadowPath.close();
      canvas.drawPath(shadowPath, shadowPaint);
    } else {
      final shadowPath = Path();
      shadowPath.moveTo(size.width * progress, 0);
      shadowPath.lineTo(size.width * progress + 20, 0);
      shadowPath.lineTo(size.width * progress + 20, size.height);
      shadowPath.lineTo(size.width * progress, size.height);
      shadowPath.close();
      canvas.drawPath(shadowPath, shadowPaint);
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
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
  }

  @override
  Future<void> cancelAnimation() async {
    await animationController.animateBack(
      0.0,
      duration: const Duration(milliseconds: 300),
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
