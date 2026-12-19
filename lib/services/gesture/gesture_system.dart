import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Gesture action types for reading interface
enum GestureAction {
  none,
  nextPage,
  previousPage,
  nextChapter,
  previousChapter,
  showMenu,
  addBookmark,
  openSetting,
  showBrightness,
  showTextSelection,
  autoScroll,
  showProgress,
}

/// 9-zone grid configuration for reading gestures
class ReadingGestureConfig {
  final GestureAction topLeft;
  final GestureAction topCenter;
  final GestureAction topRight;
  final GestureAction middleLeft;
  final GestureAction middleCenter;
  final GestureAction middleRight;
  final GestureAction bottomLeft;
  final GestureAction bottomCenter;
  final GestureAction bottomRight;

  const ReadingGestureConfig({
    this.topLeft = GestureAction.previousPage,
    this.topCenter = GestureAction.showMenu,
    this.topRight = GestureAction.nextPage,
    this.middleLeft = GestureAction.previousPage,
    this.middleCenter = GestureAction.showMenu,
    this.middleRight = GestureAction.nextPage,
    this.bottomLeft = GestureAction.previousPage,
    this.bottomCenter = GestureAction.showMenu,
    this.bottomRight = GestureAction.nextPage,
  });

  /// Get action for tap position
  GestureAction getActionForPosition(Offset position, Size size) {
    final x = position.dx / size.width;
    final y = position.dy / size.height;

    if (y < 1 / 3) {
      // Top row
      if (x < 1 / 3) return topLeft;
      if (x < 2 / 3) return topCenter;
      return topRight;
    } else if (y < 2 / 3) {
      // Middle row
      if (x < 1 / 3) return middleLeft;
      if (x < 2 / 3) return middleCenter;
      return middleRight;
    } else {
      // Bottom row
      if (x < 1 / 3) return bottomLeft;
      if (x < 2 / 3) return bottomCenter;
      return bottomRight;
    }
  }

  /// Create a copy with modified actions
  ReadingGestureConfig copyWith({
    GestureAction? topLeft,
    GestureAction? topCenter,
    GestureAction? topRight,
    GestureAction? middleLeft,
    GestureAction? middleCenter,
    GestureAction? middleRight,
    GestureAction? bottomLeft,
    GestureAction? bottomCenter,
    GestureAction? bottomRight,
  }) {
    return ReadingGestureConfig(
      topLeft: topLeft ?? this.topLeft,
      topCenter: topCenter ?? this.topCenter,
      topRight: topRight ?? this.topRight,
      middleLeft: middleLeft ?? this.middleLeft,
      middleCenter: middleCenter ?? this.middleCenter,
      middleRight: middleRight ?? this.middleRight,
      bottomLeft: bottomLeft ?? this.bottomLeft,
      bottomCenter: bottomCenter ?? this.bottomCenter,
      bottomRight: bottomRight ?? this.bottomRight,
    );
  }

  /// Convert to map for serialization
  Map<String, int> toMap() {
    return {
      'topLeft': topLeft.index,
      'topCenter': topCenter.index,
      'topRight': topRight.index,
      'middleLeft': middleLeft.index,
      'middleCenter': middleCenter.index,
      'middleRight': middleRight.index,
      'bottomLeft': bottomLeft.index,
      'bottomCenter': bottomCenter.index,
      'bottomRight': bottomRight.index,
    };
  }

  /// Create from map
  factory ReadingGestureConfig.fromMap(Map<String, dynamic> map) {
    return ReadingGestureConfig(
      topLeft: GestureAction.values[map['topLeft'] ?? 0],
      topCenter: GestureAction.values[map['topCenter'] ?? 5],
      topRight: GestureAction.values[map['topRight'] ?? 1],
      middleLeft: GestureAction.values[map['middleLeft'] ?? 2],
      middleCenter: GestureAction.values[map['middleCenter'] ?? 5],
      middleRight: GestureAction.values[map['middleRight'] ?? 1],
      bottomLeft: GestureAction.values[map['bottomLeft'] ?? 2],
      bottomCenter: GestureAction.values[map['bottomCenter'] ?? 5],
      bottomRight: GestureAction.values[map['bottomRight'] ?? 1],
    );
  }
}

/// Drag selection configuration
class DragSelectConfig {
  final double slideAreaWidth; // Width of left/right slide areas in dp
  final double hotspotRatio; // Percentage of height for auto-scroll zones
  final double maxVelocity; // Maximum auto-scroll velocity
  final Duration longPressDelay; // Delay before long press activation
  final double touchSlop; // Minimum distance to start drag

  const DragSelectConfig({
    this.slideAreaWidth = 16.0,
    this.hotspotRatio = 0.2,
    this.maxVelocity = 10.0,
    this.longPressDelay = const Duration(milliseconds: 600),
    this.touchSlop = 18.0,
  });
}

/// Reading gesture detector widget
class ReadingGestureDetector extends StatefulWidget {
  final Widget child;
  final ReadingGestureConfig config;
  final Function(GestureAction action) onGestureAction;
  final VoidCallback? onLongPress;
  final Function(Offset position)? onTapPosition;
  final bool enabled;

  const ReadingGestureDetector({
    super.key,
    required this.child,
    required this.config,
    required this.onGestureAction,
    this.onLongPress,
    this.onTapPosition,
    this.enabled = true,
  });

  @override
  State<ReadingGestureDetector> createState() => _ReadingGestureDetectorState();
}

class _ReadingGestureDetectorState extends State<ReadingGestureDetector> {
  bool _isLongPressing = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    return GestureDetector(
      onTapUp: (details) {
        if (!_isLongPressing) {
          _handleTap(details.localPosition);
        }
        _isLongPressing = false;
      },
      onLongPress: () {
        _isLongPressing = true;
        widget.onLongPress?.call();
        HapticFeedback.mediumImpact();
      },
      child: widget.child,
    );
  }

  void _handleTap(Offset position) {
    widget.onTapPosition?.call(position);

    final size = context.size;
    if (size == null) return;

    final action = widget.config.getActionForPosition(position, size);
    widget.onGestureAction(action);
  }
}

/// Drag selection detector for list/grid views
class DragSelectionDetector extends StatefulWidget {
  final Widget child;
  final DragSelectConfig config;
  final Function(int startIndex, int endIndex)? onSelectionChanged;
  final Function(int index)? onItemSelected;
  final bool enabled;

  const DragSelectionDetector({
    super.key,
    required this.child,
    this.config = const DragSelectConfig(),
    this.onSelectionChanged,
    this.onItemSelected,
    this.enabled = true,
  });

  @override
  State<DragSelectionDetector> createState() => _DragSelectionDetectorState();
}

class _DragSelectionDetectorState extends State<DragSelectionDetector> {
  bool _isDragging = false;
  int? _startIndex;
  int? _currentIndex;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    return GestureDetector(
      onPanStart: (details) {
        _startDrag(details.localPosition);
      },
      onPanUpdate: (details) {
        _updateDrag(details.localPosition);
      },
      onPanEnd: (details) {
        _endDrag();
      },
      child: widget.child,
    );
  }

  void _startDrag(Offset position) {
    final index = _getIndexFromPosition(position);
    if (index != null) {
      _isDragging = true;
      _startIndex = index;
      _currentIndex = index;
      widget.onItemSelected?.call(index);
      HapticFeedback.selectionClick();
    }
  }

  void _updateDrag(Offset position) {
    if (!_isDragging || _startIndex == null) return;

    final index = _getIndexFromPosition(position);
    if (index != null && index != _currentIndex) {
      _currentIndex = index;
      widget.onSelectionChanged?.call(_startIndex!, index);
      HapticFeedback.selectionClick();
    }
  }

  void _endDrag() {
    _isDragging = false;
    _startIndex = null;
    _currentIndex = null;
  }

  int? _getIndexFromPosition(Offset position) {
    // This would need to be implemented based on the specific
    // list/grid layout. For now, returning null as placeholder.
    // In a real implementation, this would calculate which item
    // index corresponds to the given position.
    return null;
  }
}

/// Page turn animation types
enum PageTurnAnimation {
  slide, // Horizontal slide
  cover, // Cover page effect
  curl, // Page curl effect
  fade, // Fade transition
  none, // No animation
}

/// Page turn gesture detector
class PageTurnGestureDetector extends StatefulWidget {
  final Widget child;
  final VoidCallback? onNextPage;
  final VoidCallback? onPreviousPage;
  final PageTurnAnimation animation;
  final double sensitivity;
  final bool enabled;

  const PageTurnGestureDetector({
    super.key,
    required this.child,
    this.onNextPage,
    this.onPreviousPage,
    this.animation = PageTurnAnimation.slide,
    this.sensitivity = 0.3,
    this.enabled = true,
  });

  @override
  State<PageTurnGestureDetector> createState() =>
      _PageTurnGestureDetectorState();
}

class _PageTurnGestureDetectorState extends State<PageTurnGestureDetector>
    with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _animation;
  bool _isAnimating = false;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _animation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        if (_isAnimating) return;

        final velocity = details.velocity.pixelsPerSecond.dx;
        final screenWidth = MediaQuery.of(context).size.width;
        final threshold = screenWidth * widget.sensitivity;

        if (velocity.abs() > threshold) {
          if (velocity > 0) {
            // Swiped right - previous page
            widget.onPreviousPage?.call();
            _animatePageTurn(false);
          } else {
            // Swiped left - next page
            widget.onNextPage?.call();
            _animatePageTurn(true);
          }
        }
      },
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, child) {
          return Transform(
            transform: _getTransformMatrix(),
            child: widget.child,
          );
        },
      ),
    );
  }

  Matrix4 _getTransformMatrix() {
    switch (widget.animation) {
      case PageTurnAnimation.slide:
        return Matrix4.translationValues(_animation.value * 100, 0, 0);
      case PageTurnAnimation.fade:
        return Matrix4.diagonal3Values(1.0, 1.0, 1.0 - _animation.value * 0.1);
      case PageTurnAnimation.cover:
        return Matrix4.rotationY(_animation.value * 0.5);
      case PageTurnAnimation.curl:
        return Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateX(_animation.value * 0.3);
      case PageTurnAnimation.none:
        return Matrix4.identity();
    }
  }

  void _animatePageTurn(bool forward) {
    if (_isAnimating) return;

    _isAnimating = true;
    _animationController.forward().then((_) {
      _animationController.reset();
      _isAnimating = false;
    });
  }
}

/// Utility class for gesture action descriptions
class GestureActionHelper {
  static const Map<GestureAction, String> _descriptions = {
    GestureAction.none: '无操作',
    GestureAction.nextPage: '下一页',
    GestureAction.previousPage: '上一页',
    GestureAction.nextChapter: '下一章',
    GestureAction.previousChapter: '上一章',
    GestureAction.showMenu: '显示菜单',
    GestureAction.addBookmark: '添加书签',
    GestureAction.openSetting: '打开设置',
    GestureAction.showBrightness: '调节亮度',
    GestureAction.showTextSelection: '文本选择',
    GestureAction.autoScroll: '自动翻页',
    GestureAction.showProgress: '显示进度',
  };

  static const Map<GestureAction, IconData> _icons = {
    GestureAction.none: Icons.block,
    GestureAction.nextPage: Icons.arrow_forward,
    GestureAction.previousPage: Icons.arrow_back,
    GestureAction.nextChapter: Icons.skip_next,
    GestureAction.previousChapter: Icons.skip_previous,
    GestureAction.showMenu: Icons.menu,
    GestureAction.addBookmark: Icons.bookmark_add,
    GestureAction.openSetting: Icons.settings,
    GestureAction.showBrightness: Icons.brightness_6,
    GestureAction.showTextSelection: Icons.text_fields,
    GestureAction.autoScroll: Icons.play_arrow,
    GestureAction.showProgress: Icons.show_chart,
  };

  static String getDescription(GestureAction action) {
    return _descriptions[action] ?? '未知操作';
  }

  static IconData getIcon(GestureAction action) {
    return _icons[action] ?? Icons.help_outline;
  }
}
