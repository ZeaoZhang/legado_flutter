import 'package:flutter/material.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';
import 'package:legado_ios/pages/reader/delegates/cover_page_delegate.dart';
import 'package:legado_ios/pages/reader/delegates/slide_page_delegate.dart';
import 'package:legado_ios/pages/reader/delegates/simulation_page_delegate.dart';
import 'package:legado_ios/pages/reader/delegates/scroll_page_delegate.dart';
import 'package:legado_ios/pages/reader/delegates/none_page_delegate.dart';

/// 翻页动画类型枚举
enum PageAnimationType {
  /// 覆盖翻页（默认）
  cover(0, '覆盖'),

  /// 滑动翻页
  slide(1, '滑动'),

  /// 仿真翻页
  simulation(2, '仿真'),

  /// 滚动翻页
  scroll(3, '滚动'),

  /// 无动画
  none(4, '无动画');

  /// 数值（用于配置存储）
  final int value;

  /// 显示名称
  final String displayName;

  const PageAnimationType(this.value, this.displayName);

  /// 从数值获取动画类型
  static PageAnimationType fromValue(int value) {
    return PageAnimationType.values.firstWhere(
      (PageAnimationType type) => type.value == value,
      orElse: () => PageAnimationType.cover, // 默认覆盖翻页
    );
  }

  /// 从ReadConfig获取动画类型
  static PageAnimationType fromReadConfig(ReadConfig config) {
    return fromValue(config.pageAnim);
  }
}

/// 翻页动画配置工厂
///
/// 负责创建对应类型的PageDelegate实例
class PageDelegateFactory {
  /// 创建PageDelegate
  ///
  /// 参数：
  /// - type: 动画类型
  /// - animationController: 动画控制器
  /// - config: 阅读配置
  /// - pageSize: 页面大小
  /// - onPageChange: 页面切换回调
  static PageDelegateBase createDelegate({
    required PageAnimationType type,
    required AnimationController animationController,
    required ReadConfig config,
    required Size pageSize,
    PageChangeCallback? onPageChange,
  }) {
    switch (type) {
      case PageAnimationType.cover:
        return CoverPageDelegate(
          animationController: animationController,
          config: config,
          pageSize: pageSize,
          onPageChange: onPageChange,
        );

      case PageAnimationType.slide:
        return SlidePageDelegate(
          animationController: animationController,
          config: config,
          pageSize: pageSize,
          onPageChange: onPageChange,
        );

      case PageAnimationType.simulation:
        return SimulationPageDelegate(
          animationController: animationController,
          config: config,
          pageSize: pageSize,
          onPageChange: onPageChange,
        );

      case PageAnimationType.scroll:
        return ScrollPageDelegate(
          animationController: animationController,
          config: config,
          pageSize: pageSize,
          onPageChange: onPageChange,
        );

      case PageAnimationType.none:
        return NonePageDelegate(
          animationController: animationController,
          config: config,
          pageSize: pageSize,
          onPageChange: onPageChange,
        );
    }
  }
}
