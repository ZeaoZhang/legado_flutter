import 'package:flutter/services.dart';

/// 触觉反馈工具类
/// 提供统一的触觉反馈体验
class HapticUtils {
  /// 轻触反馈（用于普通按钮点击）
  static Future<void> light() async {
    await HapticFeedback.lightImpact();
  }

  /// 中等反馈（用于重要操作）
  static Future<void> medium() async {
    await HapticFeedback.mediumImpact();
  }

  /// 重触反馈（用于关键操作）
  static Future<void> heavy() async {
    await HapticFeedback.heavyImpact();
  }

  /// 选择反馈（用于列表项选择、翻页等）
  static Future<void> selection() async {
    await HapticFeedback.selectionClick();
  }

  /// 震动反馈（用于错误、警告）
  static Future<void> vibrate() async {
    await HapticFeedback.vibrate();
  }

  /// 成功反馈（轻触 + 延迟 + 轻触）
  static Future<void> success() async {
    await HapticFeedback.lightImpact();
    await Future.delayed(const Duration(milliseconds: 50));
    await HapticFeedback.lightImpact();
  }

  /// 错误反馈（重触 + 延迟 + 重触）
  static Future<void> error() async {
    await HapticFeedback.heavyImpact();
    await Future.delayed(const Duration(milliseconds: 100));
    await HapticFeedback.heavyImpact();
  }
}
