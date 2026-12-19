import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/read_config.dart';

/// 翻页方向枚举
enum PageDirection {
  /// 下一页
  next,

  /// 上一页
  previous,

  /// 无方向
  none,
}

/// 页面切换回调
typedef PageChangeCallback = void Function(PageDirection direction);

/// 翻页动画委托基类
///
/// 定义了所有翻页动画必须实现的接口和通用行为
/// 提供统一的文本页面绘制方法，供子类使用
abstract class PageDelegateBase {
  /// 动画控制器（由外部传入）
  final AnimationController animationController;

  /// 阅读配置
  final ReadConfig config;

  /// 页面大小
  Size pageSize;

  /// 页面切换回调
  PageChangeCallback? onPageChange;

  /// 当前拖拽位置
  Offset? _dragPosition;

  /// 拖拽起始位置
  Offset? _startPosition;

  /// 是否正在拖拽
  bool _isDragging = false;

  /// 当前翻页方向
  PageDirection _currentDirection = PageDirection.none;

  PageDelegateBase({
    required this.animationController,
    required this.config,
    required this.pageSize,
    this.onPageChange,
  });

  /// 开始拖拽
  void onPanStart(DragStartDetails details) {
    _isDragging = true;
    _startPosition = details.localPosition;
    _dragPosition = details.localPosition;

    // 停止当前动画（如果有）
    if (animationController.isAnimating) {
      animationController.stop();
    }

    onDragStart(details);
  }

  /// 拖拽更新
  void onPanUpdate(DragUpdateDetails details) {
    if (!_isDragging) return;
    _dragPosition = details.localPosition;
    onDragUpdate(details);
  }

  /// 拖拽结束
  void onPanEnd(DragEndDetails details) {
    if (!_isDragging) return;
    _isDragging = false;

    final PageDirection finalDirection = onDragEnd(details);
    _currentDirection = finalDirection;

    // 通知页面切换
    if (finalDirection != PageDirection.none) {
      onPageChange?.call(finalDirection);
    }

    _startPosition = null;
    _dragPosition = null;
  }

  /// 子类实现：拖拽开始的具体行为
  void onDragStart(DragStartDetails details);

  /// 子类实现：拖拽更新的具体行为
  void onDragUpdate(DragUpdateDetails details);

  /// 子类实现：拖拽结束的具体行为
  /// 返回最终的翻页方向
  PageDirection onDragEnd(DragEndDetails details);

  /// 绘制页面
  ///
  /// 参数：
  /// - canvas: 画布
  /// - size: 页面大小
  /// - currentPage: 当前页面
  /// - nextPage: 下一页（可能为空）
  /// - previousPage: 上一页（可能为空）
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
  );

  /// 开始翻页动画
  ///
  /// 参数：
  /// - direction: 翻页方向（前进或后退）
  /// 返回：Future，动画完成时返回
  Future<void> startAnimation(PageDirection direction) async {
    _currentDirection = direction;
    await animationController.forward(from: 0.0);
  }

  /// 取消翻页动画
  Future<void> cancelAnimation() async {
    await animationController.reverse();
  }

  /// 绘制文本页面的通用方法
  ///
  /// 提供给所有子类使用的核心绘制逻辑
  /// 参数：
  /// - canvas: 绘制画布
  /// - size: 页面尺寸
  /// - page: 要绘制的文本页面
  /// - offset: 绘制偏移（用于动画）
  void drawTextPage(Canvas canvas, Size size, TextPage page, Offset offset) {
    // 背景由阅读视图统一绘制，避免自定义壁纸在翻页动画中被纯色覆盖。

    // 1. 应用页边距
    final double contentLeft = offset.dx + config.paddingLeft;
    final double contentTop = offset.dy + config.paddingTop;
    final double contentRight = offset.dx + size.width - config.paddingRight;
    final double contentBottom = offset.dy + size.height - config.paddingBottom;

    // 2. 绘制每一行文本
    for (final line in page.lines) {
      final double lineY = contentTop + line.lineTop;

      // 检查是否在可见区域内
      if (lineY < contentTop || lineY > contentBottom) {
        continue;
      }

      // 创建 TextPainter 绘制该行
      final TextPainter textPainter = TextPainter(
        text: line.textSpan,
        textDirection: TextDirection.ltr,
        textAlign: config.textAlign,
        maxLines: 1,
      );

      // 布局文本
      final double maxWidth = contentRight - contentLeft;
      textPainter.layout(minWidth: 0, maxWidth: maxWidth);

      // 绘制文本
      final double lineX = contentLeft;
      textPainter.paint(canvas, Offset(lineX, lineY));
    }

    // 3. 绘制页眉（章节标题）
    if (config.showTitle && page.chapterTitle.isNotEmpty) {
      _drawHeader(canvas, size, page, offset);
    }

    // 4. 绘制页脚（页码/进度）
    if (config.showProgress) {
      _drawFooter(canvas, size, page, offset);
    }
  }

  /// 绘制页眉
  void _drawHeader(Canvas canvas, Size size, TextPage page, Offset offset) {
    final double headerY = offset.dy + config.paddingTop / 2;
    final double headerX = offset.dx + config.paddingLeft;

    final TextPainter headerPainter = TextPainter(
      text: TextSpan(
        text: page.chapterTitle,
        style: TextStyle(
          color: config.textColor.withValues(alpha: 0.6),
          fontSize: (config.textSize - 2).toDouble(),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '...',
    );

    headerPainter.layout(
      minWidth: 0,
      maxWidth: size.width - config.paddingLeft - config.paddingRight,
    );

    headerPainter.paint(canvas, Offset(headerX, headerY));
  }

  /// 绘制页脚
  void _drawFooter(Canvas canvas, Size size, TextPage page, Offset offset) {
    final double footerY =
        offset.dy + size.height - config.paddingBottom / 2 - 12;
    final double footerX = offset.dx + config.paddingLeft;

    // 页码文本
    final String pageInfo = '${page.pageIndex + 1}/${page.totalPages}';

    // 进度百分比
    final String progressInfo = '${(page.progress * 100).toStringAsFixed(1)}%';

    final TextPainter footerPainter = TextPainter(
      text: TextSpan(
        text: '$pageInfo  $progressInfo',
        style: TextStyle(
          color: config.textColor.withValues(alpha: 0.6),
          fontSize: (config.textSize - 4).toDouble(),
        ),
      ),
      textDirection: TextDirection.ltr,
    );

    footerPainter.layout();
    footerPainter.paint(canvas, Offset(footerX, footerY));
  }

  /// 判断拖拽方向
  PageDirection determineDragDirection(Offset start, Offset current) {
    final double dx = current.dx - start.dx;
    final double dy = current.dy - start.dy;

    // 水平方向的拖拽距离大于垂直方向
    if (dx.abs() > dy.abs()) {
      if (dx > 0) {
        return PageDirection.previous; // 向右拖拽，显示上一页
      } else {
        return PageDirection.next; // 向左拖拽，显示下一页
      }
    }

    return PageDirection.none;
  }

  /// 获取当前拖拽位置
  Offset? get dragPosition => _dragPosition;

  /// 获取拖拽起始位置
  Offset? get startPosition => _startPosition;

  /// 是否正在拖拽
  bool get isDragging => _isDragging;

  /// 是否正在动画
  bool get isAnimating => animationController.isAnimating;

  /// 当前翻页方向
  PageDirection get currentDirection => _currentDirection;

  /// 释放资源
  void dispose() {
    // 子类可以重写此方法以释放额外的资源
  }
}
