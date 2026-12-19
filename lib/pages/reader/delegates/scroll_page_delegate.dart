import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

/// 滚动翻页实现
///
/// 页面垂直滚动
/// 多页连续显示
/// 类似于ListView
class ScrollPageDelegate extends PageDelegateBase {
  /// 滚动偏移
  double _scrollOffset = 0.0;

  /// 滚动速度
  double _velocity = 0.0;

  ScrollPageDelegate({
    required super.animationController,
    required super.config,
    required super.pageSize,
    super.onPageChange,
  });

  @override
  void onDragStart(DragStartDetails details) {
    // 停止惯性滚动
    _velocity = 0.0;
  }

  @override
  void onDragUpdate(DragUpdateDetails details) {
    // 垂直滚动
    _scrollOffset -= details.delta.dy;

    // 限制滚动范围
    // 向上滚动：可以显示下一页的内容
    // 向下滚动：可以显示上一页的内容
    // 这里我们限制在[-pageHeight, pageHeight]范围内
    _scrollOffset = _scrollOffset.clamp(-pageSize.height, pageSize.height);
  }

  @override
  PageDirection onDragEnd(DragEndDetails details) {
    // 获取滚动速度
    _velocity = details.velocity.pixelsPerSecond.dy;

    // 判断是否需要翻页
    if (_scrollOffset > pageSize.height * 0.7) {
      // 向上滚动超过70%，翻到下一页
      _scrollOffset = 0.0;
      return PageDirection.next;
    } else if (_scrollOffset < -pageSize.height * 0.7) {
      // 向下滚动超过70%，翻到上一页
      _scrollOffset = 0.0;
      return PageDirection.previous;
    } else if (_velocity.abs() > 1000) {
      // 快速滑动
      if (_velocity < 0) {
        // 向上快速滑动，下一页
        _scrollOffset = 0.0;
        return PageDirection.next;
      } else {
        // 向下快速滑动，上一页
        _scrollOffset = 0.0;
        return PageDirection.previous;
      }
    } else {
      // 回弹到当前页
      _startBouncingAnimation();
      return PageDirection.none;
    }
  }

  /// 启动回弹动画
  void _startBouncingAnimation() {
    // 使用动画控制器来平滑回弹
    final double startOffset = _scrollOffset;
    animationController.forward(from: 0.0).then((_) {
      _scrollOffset = 0.0;
    });

    // 监听动画进度
    void listener() {
      _scrollOffset = startOffset * (1 - animationController.value);
    }

    animationController.addListener(listener);

    // 动画完成后移除监听
    void statusListener(AnimationStatus status) {
      if (status == AnimationStatus.completed) {
        animationController.removeListener(listener);
        animationController.removeStatusListener(statusListener);
      }
    }

    animationController.addStatusListener(statusListener);
  }

  @override
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
  ) {
    // 绘制当前页（带偏移）
    if (currentPage != null) {
      canvas.save();
      canvas.translate(0, -_scrollOffset);
      drawTextPage(canvas, size, currentPage, Offset.zero);
      canvas.restore();
    }

    // 如果向上滚动，显示下一页的顶部
    if (_scrollOffset > 0 && nextPage != null) {
      canvas.save();
      canvas.translate(0, size.height - _scrollOffset);
      drawTextPage(canvas, size, nextPage, Offset.zero);
      canvas.restore();
    }

    // 如果向下滚动，显示上一页的底部
    if (_scrollOffset < 0 && previousPage != null) {
      canvas.save();
      canvas.translate(0, -size.height - _scrollOffset);
      drawTextPage(canvas, size, previousPage, Offset.zero);
      canvas.restore();
    }
  }

  @override
  Future<void> startAnimation(PageDirection direction) async {
    // 滚动模式不需要显式的翻页动画
    // 翻页由Provider直接切换
    _scrollOffset = 0.0;
  }

  @override
  Future<void> cancelAnimation() async {
    // 重置滚动偏移
    _scrollOffset = 0.0;
    _velocity = 0.0;
  }
}
