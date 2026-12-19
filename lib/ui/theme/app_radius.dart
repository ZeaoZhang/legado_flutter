import 'package:flutter/material.dart';

/// 应用圆角规范
/// 统一的圆角定义，确保视觉一致性
class AppRadius {
  /// 小圆角 4dp
  static const double sm = 4.0;

  /// 中等圆角 8dp
  static const double md = 8.0;

  /// 大圆角 12dp
  static const double lg = 12.0;

  /// 超大圆角 16dp
  static const double xl = 16.0;

  /// 圆形
  static const double circle = 999.0;

  /// BorderRadius 快捷方式
  static BorderRadius get smRadius => BorderRadius.circular(sm);
  static BorderRadius get mdRadius => BorderRadius.circular(md);
  static BorderRadius get lgRadius => BorderRadius.circular(lg);
  static BorderRadius get xlRadius => BorderRadius.circular(xl);
}
