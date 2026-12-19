import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

/// 覆盖翻页动画实现
///
/// 新页面从右侧（或左侧）滑入覆盖旧页面
/// 模拟真实的翻书效果，下一页覆盖在当前页上方
class CoverPageDelegate extends PageDelegateBase {
  /// 拖拽进度 (0.0 - 1.0)
  double _dragProgress = 0.0;

  /// 翻页方向
  PageDirection _direction = PageDirection.none;

  /// 阴影画笔

  CoverPageDelegate({
    required super.animationController,
    required super.config,
    required super.pageSize,
    super.onPageChange,
  }) {
    // 初始化阴影画笔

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
    // 记录起始位置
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

    // 1. 绘制当前页（背景）
    if (currentPage != null) {
      drawTextPage(canvas, size, currentPage, Offset.zero);
    }

    // 2. 根据翻页方向绘制覆盖页
    if (_direction == PageDirection.next && nextPage != null) {
      // 从右向左覆盖
      final double offsetX = size.width * (1 - progress);

      // 裁剪区域：只显示已经滑入的部分
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(offsetX, 0, size.width - offsetX, size.height),
      );

      // 绘制下一页
      drawTextPage(canvas, size, nextPage, Offset(offsetX, 0));

      canvas.restore();

      // 绘制阴影
      _drawShadow(canvas, size, offsetX, isNext: true);
    } else if (_direction == PageDirection.previous && previousPage != null) {
      // 从左向右覆盖
      final double offsetX = -size.width * (1 - progress);

      // 裁剪区域：只显示已经滑入的部分
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width + offsetX, size.height));

      // 绘制上一页
      drawTextPage(canvas, size, previousPage, Offset(offsetX, 0));

      canvas.restore();

      // 绘制阴影
      _drawShadow(canvas, size, size.width + offsetX, isNext: false);
    }
  }

  /// 绘制阴影效果
  ///
  /// 参数：
  /// - canvas: 画布
  /// - size: 页面大小
  /// - edgeX: 阴影边缘的X坐标
  /// - isNext: 是否是下一页动画
  void _drawShadow(
    Canvas canvas,
    Size size,
    double edgeX, {
    required bool isNext,
  }) {
    // 阴影宽度
    const double shadowWidth = 10.0;

    // 计算阴影透明度（随着覆盖进度减弱）
    final double alpha = _dragProgress * 0.3;

    if (alpha <= 0) return;

    // 创建渐变
    final Gradient gradient = LinearGradient(
      begin: isNext ? Alignment.centerLeft : Alignment.centerRight,
      end: isNext ? Alignment.centerRight : Alignment.centerLeft,
      colors: <Color>[
        Colors.black.withValues(alpha: alpha),
        Colors.black.withValues(alpha: 0.0),
      ],
    );

    final Rect shadowRect = isNext
        ? Rect.fromLTWH(edgeX - shadowWidth, 0, shadowWidth, size.height)
        : Rect.fromLTWH(edgeX, 0, shadowWidth, size.height);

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
