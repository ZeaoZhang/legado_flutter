import 'package:flutter/material.dart';

/// Page flip animation types
enum PageFlipAnimation {
  slide, // 滑动翻页
  curl, // 仿真翻页
  fade, // 淡入淡出
  scroll, // 滚动翻页
  cover, // 覆盖翻页
  simulation, // 仿真翻页
  none, // 无动画
}

/// 排版面板和应用阅读偏好共用相同的顺序和名称。
const readerAnimationLabels = {
  PageFlipAnimation.none: '无',
  PageFlipAnimation.slide: '滑动',
  PageFlipAnimation.cover: '覆盖',
  PageFlipAnimation.curl: '卷页',
  PageFlipAnimation.simulation: '仿真',
  PageFlipAnimation.fade: '淡入淡出',
  PageFlipAnimation.scroll: '滚动',
};

/// Page flip animation controller
class PageFlipAnimationController {
  PageFlipAnimationController({
    required this.animationType,
    this.duration = const Duration(milliseconds: 300),
    this.curve = Curves.easeOutCubic,
  });

  final PageFlipAnimation animationType;
  final Duration duration;
  final Curve curve;

  /// Build page transition
  Widget buildTransition({
    required Widget child,
    required Animation<double> animation,
    required PageFlipDirection direction,
  }) {
    switch (animationType) {
      case PageFlipAnimation.slide:
        return _SlidePageTransition(
          animation: animation,
          direction: direction,
          child: RepaintBoundary(child: child),
        );
      case PageFlipAnimation.curl:
        return _CurlPageTransition(
          animation: animation,
          direction: direction,
          child: child,
        );
      case PageFlipAnimation.fade:
        return _FadePageTransition(animation: animation, child: child);
      case PageFlipAnimation.scroll:
        return _ScrollPageTransition(
          animation: animation,
          direction: direction,
          child: RepaintBoundary(child: child),
        );
      case PageFlipAnimation.cover:
        return _CoverPageTransition(
          animation: animation,
          direction: direction,
          child: RepaintBoundary(child: child),
        );
      case PageFlipAnimation.simulation:
        return _SimulationPageTransition(
          animation: animation,
          direction: direction,
          // Keep the animated shadow separate from the static page.
          child: RepaintBoundary(child: child),
        );
      case PageFlipAnimation.none:
        return child;
    }
  }
}

/// Page flip direction
enum PageFlipDirection {
  forward, // 向前翻页
  backward, // 向后翻页
}

/// Slide page transition (滑动翻页)
class _SlidePageTransition extends StatelessWidget {
  const _SlidePageTransition({
    required this.animation,
    required this.direction,
    required this.child,
  });

  final Animation<double> animation;
  final PageFlipDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final offsetAnimation = Tween<Offset>(
      begin: direction == PageFlipDirection.forward
          ? const Offset(1.0, 0.0)
          : const Offset(-1.0, 0.0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));

    return SlideTransition(position: offsetAnimation, child: child);
  }
}

/// Curl page transition (仿真翻页效果)
class _CurlPageTransition extends StatelessWidget {
  const _CurlPageTransition({
    required this.animation,
    required this.direction,
    required this.child,
  });

  final Animation<double> animation;
  final PageFlipDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      // Add RepaintBoundary
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final value = animation.value.clamp(0.0, 1.0);
          final angle =
              (1.0 - value) *
              (direction == PageFlipDirection.forward ? -0.5 : 0.5);

          final opacity = (value * 2).clamp(0.0, 1.0);

          return Transform(
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001) // perspective
              ..rotateY(angle),
            alignment: direction == PageFlipDirection.forward
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: Opacity(opacity: opacity, child: child),
          );
        },
        child: child,
      ),
    );
  }
}

/// Fade page transition (淡入淡出)
class _FadePageTransition extends StatelessWidget {
  const _FadePageTransition({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: animation, child: child);
  }
}

/// Scroll page transition (滚动翻页)
class _ScrollPageTransition extends StatelessWidget {
  const _ScrollPageTransition({
    required this.animation,
    required this.direction,
    required this.child,
  });

  final Animation<double> animation;
  final PageFlipDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final offsetAnimation = Tween<Offset>(
      begin: direction == PageFlipDirection.forward
          ? const Offset(0.0, 1.0)
          : const Offset(0.0, -1.0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut));

    return SlideTransition(position: offsetAnimation, child: child);
  }
}

/// Cover page transition (覆盖翻页)
class _CoverPageTransition extends StatelessWidget {
  const _CoverPageTransition({
    required this.animation,
    required this.direction,
    required this.child,
  });

  final Animation<double> animation;
  final PageFlipDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 背景页面保持不动 (use SizedBox.expand for a lighter widget)
        SizedBox.expand(
          child: Container(color: Theme.of(context).scaffoldBackgroundColor),
        ), // Use scaffold background color
        // 新页面从右侧滑入覆盖
        SlideTransition(
          position:
              Tween<Offset>(
                begin: direction == PageFlipDirection.forward
                    ? const Offset(1.0, 0.0)
                    : const Offset(-1.0, 0.0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        ),
      ],
    );
  }
}

/// Simulation page transition (仿真翻页 - 更真实的书页效果)
class _SimulationPageTransition extends StatelessWidget {
  const _SimulationPageTransition({
    required this.animation,
    required this.direction,
    required this.child,
  });

  final Animation<double> animation;
  final PageFlipDirection direction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      // Add RepaintBoundary
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final value = animation.value;
          final angle =
              (1.0 - value) *
              (direction == PageFlipDirection.forward ? -1.5 : 1.5);
          final scale = 0.8 + (value * 0.2);

          return Transform(
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.002) // perspective
              ..rotateY(angle)
              ..scaleByDouble(scale, scale, scale, 1.0),
            alignment: direction == PageFlipDirection.forward
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Opacity(
              opacity: value,
              child: Container(
                decoration: BoxDecoration(
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: (1.0 - value) * 0.5,
                      ),
                      blurRadius: 20 * (1.0 - value),
                      spreadRadius: 5 * (1.0 - value),
                    ),
                  ],
                ),
                child: child,
              ),
            ),
          );
        },
        child: child,
      ),
    );
  }
}

/// Animated page flip widget
///
/// 使用示例:
/// ```dart
/// AnimatedPageFlip(
///   animationType: PageFlipAnimation.curl,
///   direction: PageFlipDirection.forward,
///   child: TextPageWidget(...),
/// )
/// ```
class AnimatedPageFlip extends StatefulWidget {
  const AnimatedPageFlip({
    super.key,
    required this.child,
    required this.animationType,
    this.direction = PageFlipDirection.forward,
    this.duration = const Duration(milliseconds: 300),
    this.curve = Curves.easeOutCubic,
    this.onAnimationComplete,
  });

  final Widget child;
  final PageFlipAnimation animationType;
  final PageFlipDirection direction;
  final Duration duration;
  final Curve curve;
  final VoidCallback? onAnimationComplete;

  @override
  State<AnimatedPageFlip> createState() => _AnimatedPageFlipState();
}

class _AnimatedPageFlipState extends State<AnimatedPageFlip>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late PageFlipAnimationController _flipController;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(duration: widget.duration, vsync: this);

    _flipController = PageFlipAnimationController(
      animationType: widget.animationType,
      duration: widget.duration,
      curve: widget.curve,
    );

    _controller.forward().then((_) {
      widget.onAnimationComplete?.call();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _flipController.buildTransition(
      child: widget.child,
      animation: _controller,
      direction: widget.direction,
    );
  }
}

/// Page flip gesture detector
///
/// 检测翻页手势并触发相应动画
class PageFlipGestureDetector extends StatefulWidget {
  const PageFlipGestureDetector({
    super.key,
    required this.child,
    required this.onPageFlip,
    this.animationType = PageFlipAnimation.slide,
    this.enableVerticalFlip = false,
    this.horizontalThreshold = 0.3,
    this.verticalThreshold = 0.3,
  });

  final Widget child;
  final Function(PageFlipDirection direction) onPageFlip;
  final PageFlipAnimation animationType;
  final bool enableVerticalFlip;
  final double horizontalThreshold;
  final double verticalThreshold;

  @override
  State<PageFlipGestureDetector> createState() =>
      _PageFlipGestureDetectorState();
}

class _PageFlipGestureDetectorState extends State<PageFlipGestureDetector> {
  double? _startX;
  double? _startY;

  void _handlePanStart(DragStartDetails details) {
    _startX = details.localPosition.dx;
    _startY = details.localPosition.dy;
  }

  void _handlePanEnd(DragEndDetails details) {
    if (_startX == null || _startY == null) return;

    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final dx = details.velocity.pixelsPerSecond.dx;
    final dy = details.velocity.pixelsPerSecond.dy;

    // 检测水平滑动
    if (dx.abs() > dy.abs() &&
        dx.abs() > screenWidth * widget.horizontalThreshold) {
      if (dx > 0) {
        // 向右滑动 - 上一页
        widget.onPageFlip(PageFlipDirection.backward);
      } else {
        // 向左滑动 - 下一页
        widget.onPageFlip(PageFlipDirection.forward);
      }
    }
    // 检测垂直滑动（如果启用）
    else if (widget.enableVerticalFlip &&
        dy.abs() > dx.abs() &&
        dy.abs() > screenHeight * widget.verticalThreshold) {
      if (dy > 0) {
        // 向下滑动 - 上一页
        widget.onPageFlip(PageFlipDirection.backward);
      } else {
        // 向上滑动 - 下一页
        widget.onPageFlip(PageFlipDirection.forward);
      }
    }

    _startX = null;
    _startY = null;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: _handlePanStart,
      onPanEnd: _handlePanEnd,
      child: widget.child,
    );
  }
}
