import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';

/// 3D旋转翻页动画
class Rotation3DPageDelegate extends PageDelegate {
  PageDirection? _currentDirection;
  double _startX = 0.0;
  double _currentX = 0.0;
  late Size _size;

  Rotation3DPageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.rotation3D);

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

    // 3D旋转效果
    if (_currentDirection == PageDirection.forward && nextPage != null) {
      // 向前翻页：当前页面Y轴旋转消失，下一页面Y轴旋转出现
      // 先绘制下一页（背景）
      _draw3DRotatedPage(
        canvas,
        size,
        nextPage,
        (1.0 - progress) * math.pi,
        1.0,
      );
      // 再绘制当前页（前景）
      if (progress < 0.5) {
        _draw3DRotatedPage(canvas, size, currentPage, -progress * math.pi, 1.0);
      }
    } else if (_currentDirection == PageDirection.backward &&
        previousPage != null) {
      // 向后翻页：当前页面Y轴旋转消失，上一页面Y轴旋转出现
      // 先绘制上一页（背景）
      _draw3DRotatedPage(
        canvas,
        size,
        previousPage,
        -(1.0 - progress) * math.pi,
        1.0,
      );
      // 再绘制当前页（前景）
      if (progress < 0.5) {
        _draw3DRotatedPage(canvas, size, currentPage, progress * math.pi, 1.0);
      }
    } else {
      // 无翻页或无目标页面，直接绘制当前页面
      _draw3DRotatedPage(canvas, size, currentPage, 0, 1.0);
    }
  }

  void _draw3DRotatedPage(
    Canvas canvas,
    Size size,
    TextPage page,
    double rotationAngle,
    double opacity,
  ) {
    canvas.save();

    // 设置裁剪区域
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));

    // 3D变换中心点为屏幕中心
    final centerX = size.width / 2;
    final centerY = size.height / 2;

    // 创建3D变换矩阵
    final transform = Matrix4.identity();

    // 设置透视效果
    transform.setEntry(3, 2, 0.001); // perspective

    // 移动到旋转中心
    transform.translateByDouble(centerX, centerY, 0.0, 1.0);

    // Y轴旋转
    transform.rotateY(rotationAngle);

    // 移回原点
    transform.translateByDouble(-centerX, -centerY, 0.0, 1.0);

    // 应用变换
    canvas.transform(transform.storage);

    // 计算基于旋转角度的透明度
    final rotationOpacity = (1.0 - (rotationAngle.abs() / math.pi)).clamp(
      0.0,
      1.0,
    );
    final finalOpacity = opacity * rotationOpacity;

    // 绘制背景（带透明度）
    final bgPaint = Paint()
      ..color = Colors.white.withValues(alpha: finalOpacity);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // 绘制文本行（带透明度）
    if (finalOpacity > 0.1) {
      for (final line in page.lines) {
        _drawTextLineWithOpacity(canvas, line, finalOpacity);
      }
    }

    // 添加阴影效果
    if (rotationAngle.abs() > 0.01) {
      final shadowOpacity = (rotationAngle.abs() / math.pi * 0.5).clamp(
        0.0,
        0.5,
      );
      final shadowPaint = Paint()
        ..color = Colors.black.withValues(alpha: shadowOpacity);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        shadowPaint,
      );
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
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutQuad,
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

  @override
  void dispose() {
    // 清理资源
  }
}
