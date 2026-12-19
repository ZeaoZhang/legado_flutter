import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/cover_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/slide_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/simulation_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/scroll_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/none_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/fade_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/scale_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/rotation3d_page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';

/// 页面动画管理器
class PageAnimationManager {
  PageDelegate? _currentDelegate;
  late AnimationController _animationController;
  PageAnimationType _animationType = PageAnimationType.slide;

  // 回调函数
  VoidCallback? onPageChanged;
  Function(PageDirection direction)? onPageTurning;

  PageAnimationManager({
    required TickerProvider vsync,
    PageAnimationType? initialType,
  }) {
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: vsync,
    );

    _animationType = initialType ?? PageAnimationType.slide;
    _createDelegate();

    _animationController.addStatusListener(_onAnimationStatusChanged);
  }

  /// 创建对应的动画委托
  void _createDelegate() {
    // Only dispose if delegate was already initialized
    _currentDelegate?.dispose();

    switch (_animationType) {
      case PageAnimationType.cover:
        _currentDelegate = CoverPageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.slide:
        _currentDelegate = SlidePageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.simulation:
        _currentDelegate = SimulationPageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.scroll:
        _currentDelegate = ScrollPageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.none:
        _currentDelegate = NonePageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.fade:
        _currentDelegate = FadePageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.scale:
        _currentDelegate = ScalePageDelegate(
          animationController: _animationController,
        );
        break;
      case PageAnimationType.rotation3D:
        _currentDelegate = Rotation3DPageDelegate(
          animationController: _animationController,
        );
        break;
    }
  }

  /// 设置动画类型
  void setAnimationType(PageAnimationType type) {
    if (_animationType == type) return;

    _animationType = type;
    _createDelegate();
  }

  /// 获取当前动画类型
  PageAnimationType get animationType => _animationType;

  @visibleForTesting
  PageDelegate? get currentDelegateForTesting => _currentDelegate;

  /// 获取动画控制器
  AnimationController get animationController => _animationController;

  /// 开始拖拽
  void onPanStart(DragStartDetails details) {
    _currentDelegate?.onPanStart(details);
  }

  /// 拖拽更新
  void onPanUpdate(DragUpdateDetails details) {
    _currentDelegate?.onPanUpdate(details);
  }

  /// 拖拽结束
  void onPanEnd(DragEndDetails details) {
    _currentDelegate?.onPanEnd(details);
  }

  /// 绘制页面
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
    PagePosition position, {
    TextSelection? selection,
  }) {
    _currentDelegate?.drawPage(
      canvas,
      size,
      currentPage,
      nextPage,
      previousPage,
      position,
      selection: selection,
    );
  }

  /// 计算翻页方向
  PageDirection? calculateDirection(DragUpdateDetails details) {
    return _currentDelegate?.calculateDirection(details);
  }

  /// 是否可以翻页
  bool canTurnPage(
    PageDirection direction,
    int currentPageIndex,
    int totalPages,
  ) {
    return _currentDelegate?.canTurnPage(
          direction,
          currentPageIndex,
          totalPages,
        ) ??
        false;
  }

  /// 程序化翻页（不通过手势）
  Future<void> turnPage(PageDirection direction) async {
    if (_animationController.isAnimating) return;
    if (_currentDelegate == null) return;

    onPageTurning?.call(direction);
    await _currentDelegate!.completeAnimation(direction);
  }

  /// 跳转到指定页面
  Future<void> jumpToPage(int pageIndex) async {
    if (_animationController.isAnimating) return;

    // 直接跳转，不使用动画
    _animationController.reset();
    onPageChanged?.call();
  }

  /// 动画状态监听
  void _onAnimationStatusChanged(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.completed:
        onPageChanged?.call();
        _animationController.reset();
        break;
      case AnimationStatus.dismissed:
        _animationController.reset();
        break;
      default:
        break;
    }
  }

  /// 停止当前动画
  void stopAnimation() {
    _animationController.stop();
  }

  /// 重置动画
  void resetAnimation() {
    _animationController.reset();
  }

  /// 释放资源
  void dispose() {
    _currentDelegate?.dispose();
    _animationController.dispose();
  }
}
