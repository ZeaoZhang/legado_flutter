import 'package:flutter/material.dart';

/// 光标类型枚举
enum CursorType {
  /// 起始光标（向下箭头）
  start,

  /// 结束光标（向上箭头）
  end,
}

/// 文本选择光标 Widget
///
/// 显示可拖动的选择光标，用于调整文本选择范围
/// 参考 iOS 系统的文本选择样式
class CursorWidget extends StatefulWidget {
  /// 光标位置（屏幕坐标）
  final Offset position;

  /// 光标类型（起始或结束）
  final CursorType type;

  /// 光标颜色
  final Color color;

  /// 开始拖动回调
  final VoidCallback? onDragStart;

  /// 拖动更新回调
  final ValueChanged<Offset>? onDragUpdate;

  /// 拖动结束回调
  final VoidCallback? onDragEnd;

  /// 注意：默认颜色应使用 Theme.of(context).colorScheme.primary
  /// 但由于构造函数无法访问 context，调用方应显式传入主题色
  const CursorWidget({
    super.key,
    required this.position,
    required this.type,
    required this.color,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
  });

  @override
  State<CursorWidget> createState() => _CursorWidgetState();
}

class _CursorWidgetState extends State<CursorWidget> {
  /// 当前拖动的偏移量
  Offset _dragOffset = Offset.zero;

  /// 是否正在拖动
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    // 计算实际显示位置
    final Offset displayPosition = widget.position + _dragOffset;

    return Positioned(
      left: displayPosition.dx - 22, // 居中对齐（控制点宽度的一半）
      top: widget.type == CursorType.start
          ? displayPosition.dy -
                44 // 起始光标在上方
          : displayPosition.dy, // 结束光标在下方
      child: GestureDetector(
        onPanStart: _handlePanStart,
        onPanUpdate: _handlePanUpdate,
        onPanEnd: _handlePanEnd,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          child: CustomPaint(
            size: const Size(44, 44),
            painter: _CursorPainter(
              type: widget.type,
              color: widget.color,
              isActive: _isDragging,
            ),
          ),
        ),
      ),
    );
  }

  void _handlePanStart(DragStartDetails details) {
    setState(() {
      _isDragging = true;
      _dragOffset = Offset.zero;
    });
    widget.onDragStart?.call();
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    setState(() {
      _dragOffset += details.delta;
    });

    // 通知父组件新的位置
    final Offset newPosition = widget.position + _dragOffset;
    widget.onDragUpdate?.call(newPosition);
  }

  void _handlePanEnd(DragEndDetails details) {
    setState(() {
      _isDragging = false;
      _dragOffset = Offset.zero;
    });
    widget.onDragEnd?.call();
  }
}

/// 光标绘制器
class _CursorPainter extends CustomPainter {
  final CursorType type;
  final Color color;
  final bool isActive;

  _CursorPainter({
    required this.type,
    required this.color,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final Paint shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.2)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);

    final double centerX = size.width / 2;
    final double centerY = size.height / 2;

    // 绘制垂直线（增加活跃时的宽度）
    final double lineWidth = isActive ? 3.0 : 2.0;
    final Rect lineRect = Rect.fromCenter(
      center: Offset(centerX, centerY),
      width: lineWidth,
      height: 24,
    );

    // 绘制阴影
    canvas.drawRect(lineRect.shift(const Offset(1, 1)), shadowPaint);

    // 绘制线条
    canvas.drawRect(lineRect, paint);

    // 绘制控制点（圆形或三角形）
    if (type == CursorType.start) {
      // 起始光标：在顶部绘制圆形控制点
      _drawStartCursor(canvas, centerX, centerY - 12, paint, shadowPaint);
    } else {
      // 结束光标：在底部绘制圆形控制点
      _drawEndCursor(canvas, centerX, centerY + 12, paint, shadowPaint);
    }
  }

  /// 绘制起始光标（顶部圆形）
  void _drawStartCursor(
    Canvas canvas,
    double x,
    double y,
    Paint paint,
    Paint shadowPaint,
  ) {
    final double radius = isActive ? 10.0 : 8.0;

    // 绘制阴影
    canvas.drawCircle(Offset(x + 1, y + 1), radius, shadowPaint);

    // 绘制圆形
    canvas.drawCircle(Offset(x, y), radius, paint);

    // 绘制白色边框
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(Offset(x, y), radius, borderPaint);
  }

  /// 绘制结束光标（底部圆形）
  void _drawEndCursor(
    Canvas canvas,
    double x,
    double y,
    Paint paint,
    Paint shadowPaint,
  ) {
    final double radius = isActive ? 10.0 : 8.0;

    // 绘制阴影
    canvas.drawCircle(Offset(x + 1, y + 1), radius, shadowPaint);

    // 绘制圆形
    canvas.drawCircle(Offset(x, y), radius, paint);

    // 绘制白色边框
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(Offset(x, y), radius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CursorPainter oldDelegate) {
    return oldDelegate.type != type ||
        oldDelegate.color != color ||
        oldDelegate.isActive != isActive;
  }
}
