import 'package:flutter/material.dart';

/// 全局 ScaffoldMessengerKey，用于在路由切换时清除 SnackBar
final GlobalKey<ScaffoldMessengerState> globalScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// 路由观察器，在页面切换时自动清除 SnackBar
///
/// 解决问题：SnackBar 在页面切换后仍然显示的问题
/// 用法：将此 observer 添加到 GoRouter 的 observers 列表中
class SnackBarRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _clearSnackBars();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _clearSnackBars();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _clearSnackBars();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _clearSnackBars();
  }

  /// 清除当前显示的所有 SnackBar
  void _clearSnackBars() {
    // 使用 addPostFrameCallback 确保在路由动画完成后执行
    WidgetsBinding.instance.addPostFrameCallback((_) {
      globalScaffoldMessengerKey.currentState?.clearSnackBars();
    });
  }
}

/// SnackBar 工具类
///
/// 提供统一的 SnackBar 显示方法，确保所有 SnackBar 都有合适的 duration
class SnackBarUtils {
  SnackBarUtils._();

  /// 默认显示时长（3秒）
  static const Duration defaultDuration = Duration(seconds: 3);

  /// 短时长（1.5秒）
  static const Duration shortDuration = Duration(milliseconds: 1500);

  /// 显示普通信息 SnackBar
  static void showInfo(
    BuildContext context,
    String message, {
    Duration? duration,
    SnackBarAction? action,
  }) {
    _showSnackBar(
      context,
      message,
      duration: duration ?? defaultDuration,
      action: action,
    );
  }

  /// 显示成功 SnackBar
  static void showSuccess(
    BuildContext context,
    String message, {
    Duration? duration,
    SnackBarAction? action,
  }) {
    _showSnackBar(
      context,
      message,
      backgroundColor: Colors.green,
      duration: duration ?? defaultDuration,
      action: action,
    );
  }

  /// 显示错误 SnackBar
  static void showError(
    BuildContext context,
    String message, {
    Duration? duration,
    SnackBarAction? action,
  }) {
    _showSnackBar(
      context,
      message,
      backgroundColor: Colors.red,
      duration: duration ?? defaultDuration,
      action: action,
    );
  }

  /// 显示警告 SnackBar
  static void showWarning(
    BuildContext context,
    String message, {
    Duration? duration,
    SnackBarAction? action,
  }) {
    _showSnackBar(
      context,
      message,
      backgroundColor: Colors.orange,
      duration: duration ?? defaultDuration,
      action: action,
    );
  }

  /// 内部方法：显示 SnackBar
  static void _showSnackBar(
    BuildContext context,
    String message, {
    Color? backgroundColor,
    required Duration duration,
    SnackBarAction? action,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    // 先清除旧的 SnackBar，避免堆叠
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        duration: duration,
        action: action,
      ),
    );
  }

  /// 清除当前 context 下的所有 SnackBar
  static void clearAll(BuildContext context) {
    ScaffoldMessenger.of(context).clearSnackBars();
  }

  /// 使用全局 key 清除所有 SnackBar
  static void clearAllGlobal() {
    globalScaffoldMessengerKey.currentState?.clearSnackBars();
  }
}
