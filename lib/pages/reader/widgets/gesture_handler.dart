import 'package:flutter/material.dart';
import 'package:legado_ios/models/reading/gesture_config.dart';

/// 手势处理器
///
/// 负责处理阅读页面的各种手势操作，根据配置触发相应的动作
class GestureHandler {
  /// 手势配置
  final GestureConfig config;

  /// 页面大小
  final Size pageSize;

  /// 翻页回调
  final Function()? onNextPage;
  final Function()? onPreviousPage;

  /// 章节切换回调
  final Function()? onNextChapter;
  final Function()? onPreviousChapter;

  /// 菜单切换回调
  final Function()? onToggleMenu;

  /// 书签回调
  final Function()? onAddBookmark;

  /// 搜索回调
  final Function()? onSearch;

  /// 亮度调节回调
  final Function()? onBrightness;

  /// 自动滚动回调
  final Function()? onAutoScroll;

  GestureHandler({
    required this.config,
    required this.pageSize,
    this.onNextPage,
    this.onPreviousPage,
    this.onNextChapter,
    this.onPreviousChapter,
    this.onToggleMenu,
    this.onAddBookmark,
    this.onSearch,
    this.onBrightness,
    this.onAutoScroll,
  });

  /// 处理点击事件
  void handleTap(TapDownDetails details) {
    final dx = details.localPosition.dx;
    final dy = details.localPosition.dy;

    // 根据点击位置获取区域
    final area = GestureConfig.getAreaFromPosition(
      dx,
      dy,
      pageSize.width,
      pageSize.height,
    );

    // 根据区域获取动作
    final action = config.getAction(area);

    // 执行对应的回调
    _executeAction(action);
  }

  /// 执行动作
  void _executeAction(ClickAction action) {
    switch (action) {
      case ClickAction.none:
        break;
      case ClickAction.showMenu:
        onToggleMenu?.call();
        break;
      case ClickAction.nextPage:
        onNextPage?.call();
        break;
      case ClickAction.previousPage:
        onPreviousPage?.call();
        break;
      case ClickAction.nextChapter:
        onNextChapter?.call();
        break;
      case ClickAction.previousChapter:
        onPreviousChapter?.call();
        break;
      case ClickAction.addBookmark:
        onAddBookmark?.call();
        break;
      case ClickAction.search:
        onSearch?.call();
        break;
      case ClickAction.brightness:
        onBrightness?.call();
        break;
      case ClickAction.autoScroll:
        onAutoScroll?.call();
        break;
    }
  }

  /// 处理拖拽手势（用于翻页动画）
  PageDirection? calculateDragDirection(DragUpdateDetails details) {
    final dx = details.delta.dx;
    final dy = details.delta.dy;

    // 水平方向的拖拽
    if (dx.abs() > dy.abs()) {
      if (dx > 0) {
        return PageDirection.previous;
      } else {
        return PageDirection.next;
      }
    }

    // 垂直方向的拖拽（用于滚动模式）
    if (dy.abs() > dx.abs()) {
      if (dy > 0) {
        return PageDirection.previous;
      } else {
        return PageDirection.next;
      }
    }

    return null;
  }
}

/// 翻页方向
enum PageDirection { next, previous }
