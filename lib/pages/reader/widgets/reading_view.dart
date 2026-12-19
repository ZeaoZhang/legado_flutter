import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/reading/page_animation_config.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';
import 'package:legado_ios/pages/reader/widgets/page_painter.dart';

typedef ReaderBackgroundImageBuilder =
    Widget Function(BuildContext context, File imageFile);

/// 核心阅读视图组件
///
/// 负责：
/// - 页面渲染（使用 CustomPainter）
/// - 翻页动画（使用 PageDelegate）
/// - 手势处理（委托给外部）
class ReadingView extends StatefulWidget {
  /// 当前页
  final TextPage? currentPage;

  /// 上一页
  final TextPage? previousPage;

  /// 下一页
  final TextPage? nextPage;

  /// 阅读配置
  final ReadConfig config;

  /// 点击事件回调
  final void Function(TapDownDetails)? onTap;

  /// 翻页回调
  final PageChangeCallback? onPageChange;

  const ReadingView({
    super.key,
    required this.currentPage,
    this.previousPage,
    this.nextPage,
    required this.config,
    this.onTap,
    this.onPageChange,
  });

  @override
  State<ReadingView> createState() => _ReadingViewState();
}

class _ReadingViewState extends State<ReadingView>
    with SingleTickerProviderStateMixin {
  /// 动画控制器
  late AnimationController _animationController;

  /// 当前使用的PageDelegate
  PageDelegateBase? _pageDelegate;

  /// 当前动画类型
  PageAnimationType? _currentAnimationType;

  @override
  void initState() {
    super.initState();

    // 创建动画控制器
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // 监听动画状态
    _animationController.addListener(_onAnimationUpdate);
    _animationController.addStatusListener(_onAnimationStatusUpdate);

    // 创建初始的PageDelegate
    _createPageDelegate();
  }

  @override
  void didUpdateWidget(ReadingView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // 检查配置是否改变
    final PageAnimationType newType = PageAnimationType.fromReadConfig(
      widget.config,
    );
    if (_currentAnimationType != newType) {
      // 动画类型改变，重新创建Delegate
      _createPageDelegate();
    } else if (_pageDelegate != null) {
      // 更新页面大小（如果需要）
      final Size size = MediaQuery.of(context).size;
      if (_pageDelegate!.pageSize != size) {
        _pageDelegate!.pageSize = size;
      }
    }
  }

  @override
  void dispose() {
    _animationController.removeListener(_onAnimationUpdate);
    _animationController.removeStatusListener(_onAnimationStatusUpdate);
    _animationController.dispose();
    _pageDelegate?.dispose();
    super.dispose();
  }

  /// 创建PageDelegate
  void _createPageDelegate() {
    // 释放旧的Delegate
    _pageDelegate?.dispose();

    // 获取动画类型
    final PageAnimationType animType = PageAnimationType.fromReadConfig(
      widget.config,
    );
    _currentAnimationType = animType;

    // 获取页面大小
    final Size size = MediaQuery.of(context).size;

    // 创建新的Delegate
    _pageDelegate = PageDelegateFactory.createDelegate(
      type: animType,
      animationController: _animationController,
      config: widget.config,
      pageSize: size,
      onPageChange: widget.onPageChange,
    );

    // 触发重绘
    setState(() {});
  }

  /// 动画更新回调
  void _onAnimationUpdate() {
    // 触发重绘
    setState(() {});
  }

  /// 动画状态更新回调
  void _onAnimationStatusUpdate(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      // 动画完成
      AppLogger.instance.debug('翻页动画完成');
    } else if (status == AnimationStatus.dismissed) {
      // 动画取消
      AppLogger.instance.debug('翻页动画取消');
    }
  }

  /// 处理拖拽开始
  void _handlePanStart(DragStartDetails details) {
    _pageDelegate?.onPanStart(details);
  }

  /// 处理拖拽更新
  void _handlePanUpdate(DragUpdateDetails details) {
    _pageDelegate?.onPanUpdate(details);
    setState(() {}); // 触发重绘以显示拖拽效果
  }

  /// 处理拖拽结束
  void _handlePanEnd(DragEndDetails details) {
    _pageDelegate?.onPanEnd(details);
  }

  @override
  Widget build(BuildContext context) {
    if (_pageDelegate == null) {
      // Delegate尚未创建
      return ReaderBackground(
        config: widget.config,
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    return GestureDetector(
      onTapDown: widget.onTap,
      onPanStart: _handlePanStart,
      onPanUpdate: _handlePanUpdate,
      onPanEnd: _handlePanEnd,
      child: ReaderBackground(
        config: widget.config,
        child: CustomPaint(
          size: Size.infinite,
          painter: PagePainter(
            delegate: _pageDelegate!,
            currentPage: widget.currentPage,
            nextPage: widget.nextPage,
            previousPage: widget.previousPage,
          ),
        ),
      ),
    );
  }
}

/// 阅读背景层。
///
/// 参考 Legado Android 的思路，背景图根据当前配置独立于文字页绘制；
/// 翻页委托只绘制文字，避免每页再次覆盖纯色背景导致自定义壁纸失效。
class ReaderBackground extends StatelessWidget {
  final ReadConfig config;
  final Widget child;
  final ReaderBackgroundImageBuilder? imageBuilder;

  const ReaderBackground({
    super.key,
    required this.config,
    required this.child,
    this.imageBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final backgroundColor = config.backgroundColor;
    final imagePath = config.backgroundImage?.trim();

    if (imagePath == null || imagePath.isEmpty) {
      return ColoredBox(color: backgroundColor, child: child);
    }

    final imageFile = File(imagePath);
    final imageOpacity = config.backgroundImageOpacity.clamp(0.0, 1.0);
    final image =
        imageBuilder?.call(context, imageFile) ??
        Image.file(
          imageFile,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          errorBuilder: (context, error, stackTrace) {
            AppLogger.instance.debug('加载阅读背景图片失败: $error');
            return const SizedBox.shrink();
          },
        );

    Widget imageLayer = Positioned.fill(
      child: Opacity(opacity: imageOpacity, child: image),
    );

    final blur = config.backgroundImageBlur.clamp(0.0, 25.0);
    if (blur > 0) {
      imageLayer = Positioned.fill(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Opacity(opacity: imageOpacity, child: image),
        ),
      );
    }

    return ColoredBox(
      color: backgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          imageLayer,
          DecoratedBox(
            decoration: BoxDecoration(
              color: backgroundColor.withValues(
                alpha: config.isDark ? 0.42 : 0.24,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
