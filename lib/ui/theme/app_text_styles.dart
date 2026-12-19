import 'package:flutter/material.dart';

/// 应用文字样式规范
/// 统一的文字样式定义，确保视觉一致性
class AppTextStyles {
  /// 大标题 28sp
  static const TextStyle largeTitle = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w700,
    height: 1.2,
  );

  /// 标题1 24sp
  static const TextStyle title1 = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );

  /// 标题2 20sp
  static const TextStyle title2 = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  /// 标题3 18sp
  static const TextStyle title3 = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  /// 副标题 16sp
  static const TextStyle subtitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  /// 正文 15sp
  static const TextStyle body = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  /// 说明文字 13sp
  static const TextStyle caption = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );

  /// 小字 11sp
  static const TextStyle footnote = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 1.2,
  );
}
