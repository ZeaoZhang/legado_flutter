import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 响应式工具类
///
/// 根据不同屏幕尺寸提供适配方案
class ResponsiveUtils {
  /// 设备类型
  static DeviceType getDeviceType(BuildContext context) {
    final double width = MediaQuery.of(context).size.width;

    if (width < 600) {
      return DeviceType.mobile;
    } else if (width < 900) {
      return DeviceType.tablet;
    } else {
      return DeviceType.desktop;
    }
  }

  /// 是否为小屏幕（iPhone SE等）
  static bool isSmallScreen(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    return size.width < 375 || size.height < 667;
  }

  /// 是否为大屏幕（iPhone Pro Max等）
  static bool isLargeScreen(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    return size.width > 414 && size.height > 896;
  }

  /// 是否为iPad
  static bool isTablet(BuildContext context) {
    return getDeviceType(context) == DeviceType.tablet;
  }

  /// 获取适配后的字体大小
  static double getAdaptiveFontSize(BuildContext context, double baseSize) {
    final double width = MediaQuery.of(context).size.width;

    if (width < 375) {
      // 小屏幕：缩小10%
      return baseSize * 0.9;
    } else if (width > 600) {
      // iPad：放大20%
      return baseSize * 1.2;
    } else {
      return baseSize;
    }
  }

  /// 获取适配后的页边距
  static double getAdaptivePadding(BuildContext context, double basePadding) {
    final double width = MediaQuery.of(context).size.width;

    if (width < 375) {
      // 小屏幕：缩小边距
      return basePadding * 0.8;
    } else if (width > 600) {
      // iPad：增大边距
      return basePadding * 1.5;
    } else {
      return basePadding;
    }
  }

  /// 获取安全区域
  static EdgeInsets getSafeAreaPadding(BuildContext context) {
    return MediaQuery.of(context).padding;
  }

  /// 解析弹层/对话框高度，避免在小屏和大字号场景下溢出
  static double resolvePanelHeight(
    BuildContext context, {
    required double factor,
    double minHeight = 280,
    double maxHeight = 640,
    double verticalMargin = 12,
    bool includeBottomInset = true,
  }) {
    final mediaQuery = MediaQuery.of(context);
    final bottomInset = includeBottomInset ? mediaQuery.viewInsets.bottom : 0.0;
    final availableHeight =
        mediaQuery.size.height -
        mediaQuery.padding.top -
        math.max(mediaQuery.padding.bottom, bottomInset) -
        verticalMargin;

    if (availableHeight <= 0) {
      return minHeight;
    }

    final preferredHeight = availableHeight * factor;
    final resolvedHeight = preferredHeight
        .clamp(minHeight, maxHeight)
        .toDouble();
    return math.min(resolvedHeight, availableHeight);
  }

  /// 获取适配后的行间距
  static double getAdaptiveLineSpacing(
    BuildContext context,
    double baseSpacing,
  ) {
    if (isTablet(context)) {
      return baseSpacing * 1.2;
    }
    return baseSpacing;
  }
}

/// 设备类型枚举
enum DeviceType { mobile, tablet, desktop }
