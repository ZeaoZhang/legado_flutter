import 'package:flutter/material.dart';
import 'package:legado_ios/models/reading/text_selection_info.dart';
import 'package:legado_ios/widgets/reading/cursor_widget.dart';

/// 文本选择覆盖层
///
/// 显示文本选择的高亮区域和可拖动的光标
class TextSelectionOverlay extends StatefulWidget {
  /// 当前选择信息
  final TextSelectionInfo? selection;

  /// 选择高亮颜色
  final Color highlightColor;

  /// 光标颜色
  final Color cursorColor;

  /// 清除选择的回调
  final VoidCallback? onClear;

  /// 开始光标拖动开始回调
  final VoidCallback? onStartCursorDragStart;

  /// 开始光标拖动更新回调
  final ValueChanged<Offset>? onStartCursorDragUpdate;

  /// 开始光标拖动结束回调
  final VoidCallback? onStartCursorDragEnd;

  /// 结束光标拖动开始回调
  final VoidCallback? onEndCursorDragStart;

  /// 结束光标拖动更新回调
  final ValueChanged<Offset>? onEndCursorDragUpdate;

  /// 结束光标拖动结束回调
  final VoidCallback? onEndCursorDragEnd;

  /// 长按显示菜单的回调
  final VoidCallback? onShowMenu;

  const TextSelectionOverlay({
    super.key,
    this.selection,
    this.highlightColor = const Color(0x6633B5E5),
    this.cursorColor = const Color(0xFF33B5E5),
    this.onClear,
    this.onStartCursorDragStart,
    this.onStartCursorDragUpdate,
    this.onStartCursorDragEnd,
    this.onEndCursorDragStart,
    this.onEndCursorDragUpdate,
    this.onEndCursorDragEnd,
    this.onShowMenu,
  });

  @override
  State<TextSelectionOverlay> createState() => _TextSelectionOverlayState();
}

class _TextSelectionOverlayState extends State<TextSelectionOverlay> {
  @override
  Widget build(BuildContext context) {
    if (widget.selection == null || widget.selection!.isEmpty) {
      return const SizedBox.shrink();
    }

    return Stack(
      children: <Widget>[
        // 高亮区域
        Positioned.fill(
          child: CustomPaint(
            painter: _SelectionHighlightPainter(
              rects: widget.selection!.highlightRects,
              color: widget.highlightColor,
            ),
          ),
        ),

        // 起始光标
        CursorWidget(
          position: widget.selection!.startCursorPosition,
          type: CursorType.start,
          color: widget.cursorColor,
          onDragStart: widget.onStartCursorDragStart,
          onDragUpdate: widget.onStartCursorDragUpdate,
          onDragEnd: widget.onStartCursorDragEnd,
        ),

        // 结束光标
        CursorWidget(
          position: widget.selection!.endCursorPosition,
          type: CursorType.end,
          color: widget.cursorColor,
          onDragStart: widget.onEndCursorDragStart,
          onDragUpdate: widget.onEndCursorDragUpdate,
          onDragEnd: widget.onEndCursorDragEnd,
        ),
      ],
    );
  }
}

/// 选择高亮绘制器
class _SelectionHighlightPainter extends CustomPainter {
  final List<Rect> rects;
  final Color color;

  _SelectionHighlightPainter({required this.rects, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (rects.isEmpty) return;

    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // 绘制所有高亮矩形
    for (final Rect rect in rects) {
      canvas.drawRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SelectionHighlightPainter oldDelegate) {
    return oldDelegate.rects != rects || oldDelegate.color != color;
  }
}
