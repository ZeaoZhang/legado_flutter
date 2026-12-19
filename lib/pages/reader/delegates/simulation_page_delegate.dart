import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

/// 仿真翻页动画实现（框架）
///
/// 模拟真实书本翻页
/// 页面卷曲效果
/// 阴影和高光
///
/// 注意：这是框架实现，完整的仿真效果需要复杂的数学计算
/// 当前实现为简化版，后续可以优化
class SimulationPageDelegate extends PageDelegateBase {
  /// 拖拽进度 (0.0 - 1.0)
  double _dragProgress = 0.0;

  /// 翻页方向
  PageDirection _direction = PageDirection.none;

  SimulationPageDelegate({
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
    final double velocity = details.velocity.pixelsPerSecond.dx;
    final double distance = _dragProgress;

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
    final double progress = _dragProgress;

    // 1. 绘制当前页（背景）
    if (currentPage != null) {
      drawTextPage(canvas, size, currentPage, Offset.zero);
    }

    // 2. 根据翻页方向绘制覆盖页（简化版）
    if (_direction == PageDirection.next && nextPage != null) {
      // 从右向左翻页
      final double offsetX = size.width * (1 - progress);

      canvas.save();

      // 添加卷曲效果的路径（简化版：直接裁剪为梯形）
      final Path path = Path()
        ..moveTo(offsetX, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(offsetX, size.height)
        ..close();

      canvas.clipPath(path);

      // 绘制下一页
      drawTextPage(canvas, size, nextPage, Offset(offsetX, 0));

      canvas.restore();

      // 绘制阴影（简化版）
      _drawSimpleShadow(canvas, size, offsetX);
    } else if (_direction == PageDirection.previous && previousPage != null) {
      // 从左向右翻页
      final double offsetX = -size.width * (1 - progress);

      canvas.save();

      final Path path = Path()
        ..moveTo(0, 0)
        ..lineTo(size.width + offsetX, 0)
        ..lineTo(size.width + offsetX, size.height)
        ..lineTo(0, size.height)
        ..close();

      canvas.clipPath(path);

      // 绘制上一页
      drawTextPage(canvas, size, previousPage, Offset(offsetX, 0));

      canvas.restore();

      // 绘制阴影
      _drawSimpleShadow(canvas, size, size.width + offsetX);
    }
  }

  /// 绘制简化的阴影效果
  void _drawSimpleShadow(Canvas canvas, Size size, double edgeX) {
    const double shadowWidth = 15.0;
    final double alpha = _dragProgress * 0.4;

    if (alpha <= 0) return;

    final Gradient gradient = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: <Color>[
        Colors.black.withValues(alpha: alpha),
        Colors.black.withValues(alpha: 0.0),
      ],
    );

    final Rect shadowRect = Rect.fromLTWH(
      edgeX - shadowWidth,
      0,
      shadowWidth,
      size.height,
    );

    final Paint shadowPaint = Paint()
      ..shader = gradient.createShader(shadowRect);

    canvas.drawRect(shadowRect, shadowPaint);
  }

  @override
  Future<void> startAnimation(PageDirection direction) async {
    _direction = direction;
    await super.startAnimation(direction);
  }

  @override
  Future<void> cancelAnimation() async {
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
