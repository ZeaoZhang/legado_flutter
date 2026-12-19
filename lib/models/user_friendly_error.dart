import 'package:flutter/material.dart';

/// 错误类型枚举
enum ErrorType {
  network, // 网络连接失败
  timeout, // 请求超时
  parsing, // 规则解析失败
  sourceDown, // 书源不可用
  permission, // 权限问题
  unknown, // 未知错误
}

/// 错误操作枚举
enum ErrorAction {
  retry, // 重试
  checkNetwork, // 检查网络
  switchSource, // 切换书源
  updateSource, // 更新书源
  retryLater, // 稍后重试
  reportIssue, // 反馈问题
  viewHelp, // 查看帮助
  togglePrecision, // 切换精确搜索
  changeScope, // 更换搜索范围
}

/// 用户友好的错误信息类
class UserFriendlyError {
  final ErrorType type;
  final String title;
  final String message;
  final String suggestion;
  final List<ErrorAction> actions;
  final IconData icon;
  final dynamic originalError;

  const UserFriendlyError({
    required this.type,
    required this.title,
    required this.message,
    required this.suggestion,
    required this.actions,
    required this.icon,
    this.originalError,
  });

  /// 从异常转换为用户友好错误
  static UserFriendlyError fromException(dynamic error) {
    final errorString = error.toString();

    // 网络错误检测
    if (_isNetworkError(errorString)) {
      return UserFriendlyError(
        type: ErrorType.network,
        title: '网络连接失败',
        message: '无法连接到书源服务器\n请检查你的网络连接',
        suggestion: '确保设备已连接到网络，然后重试',
        actions: [ErrorAction.retry, ErrorAction.checkNetwork],
        icon: Icons.wifi_off,
        originalError: error,
      );
    }

    // 超时错误检测
    if (_isTimeoutError(errorString)) {
      return UserFriendlyError(
        type: ErrorType.timeout,
        title: '请求超时',
        message: '书源响应时间过长\n可能是网络不稳定或书源繁忙',
        suggestion: '请稍后重试，或切换到其他书源',
        actions: [ErrorAction.retry, ErrorAction.switchSource],
        icon: Icons.hourglass_empty,
        originalError: error,
      );
    }

    // 解析错误检测
    if (_isParsingError(errorString)) {
      return UserFriendlyError(
        type: ErrorType.parsing,
        title: '规则解析失败',
        message: '书源规则可能已失效\n网站可能已更新或调整',
        suggestion: '尝试更新书源规则，或切换到其他书源',
        actions: [
          ErrorAction.updateSource,
          ErrorAction.switchSource,
          ErrorAction.reportIssue,
        ],
        icon: Icons.build,
        originalError: error,
      );
    }

    // HTTP错误码检测（书源失效）
    if (_isSourceDownError(errorString)) {
      return UserFriendlyError(
        type: ErrorType.sourceDown,
        title: '书源暂时不可用',
        message: '该书源可能已停止服务或正在维护\n请稍后重试或使用其他书源',
        suggestion: '切换到其他书源继续使用',
        actions: [ErrorAction.switchSource, ErrorAction.retryLater],
        icon: Icons.broken_image,
        originalError: error,
      );
    }

    // 权限错误检测
    if (_isPermissionError(errorString)) {
      return UserFriendlyError(
        type: ErrorType.permission,
        title: '访问受限',
        message: '书源需要特殊权限或已被限制访问',
        suggestion: '检查应用权限设置，或联系支持',
        actions: [ErrorAction.viewHelp, ErrorAction.reportIssue],
        icon: Icons.lock,
        originalError: error,
      );
    }

    // 默认未知错误
    return UserFriendlyError(
      type: ErrorType.unknown,
      title: '出现了一些问题',
      message: '发生了意外错误\n我们会尽快修复',
      suggestion: '请稍后重试，或联系支持',
      actions: [ErrorAction.retry, ErrorAction.reportIssue],
      icon: Icons.error_outline,
      originalError: error,
    );
  }

  /// 检测是否为网络错误
  static bool _isNetworkError(String errorString) {
    return errorString.contains('SocketException') ||
        errorString.contains('NetworkException') ||
        errorString.contains('Failed host lookup') ||
        errorString.contains('Network is unreachable') ||
        errorString.contains('Connection refused') ||
        errorString.contains('No address associated with hostname');
  }

  /// 检测是否为超时错误
  static bool _isTimeoutError(String errorString) {
    return errorString.contains('TimeoutException') ||
        errorString.contains('timeout') ||
        errorString.contains('Timeout') ||
        errorString.contains('timed out');
  }

  /// 检测是否为解析错误
  static bool _isParsingError(String errorString) {
    return errorString.contains('FormatException') ||
        errorString.contains('parsing') ||
        errorString.contains('解析') ||
        errorString.contains('parse') ||
        errorString.contains('JSON') ||
        errorString.contains('Unexpected character') ||
        errorString.contains('Invalid format');
  }

  /// 检测是否为书源失效错误
  static bool _isSourceDownError(String errorString) {
    return errorString.contains('404') ||
        errorString.contains('503') ||
        errorString.contains('500') ||
        errorString.contains('502') ||
        errorString.contains('Bad Gateway') ||
        errorString.contains('Service Unavailable') ||
        errorString.contains('Internal Server Error');
  }

  /// 检测是否为权限错误
  static bool _isPermissionError(String errorString) {
    return errorString.contains('403') ||
        errorString.contains('401') ||
        errorString.contains('Forbidden') ||
        errorString.contains('Unauthorized') ||
        errorString.contains('Permission denied');
  }

  /// 获取错误类型的颜色
  Color getColor() {
    switch (type) {
      case ErrorType.network:
        return Colors.orange;
      case ErrorType.timeout:
        return Colors.amber;
      case ErrorType.parsing:
        return Colors.purple;
      case ErrorType.sourceDown:
        return Colors.red;
      case ErrorType.permission:
        return Colors.deepOrange;
      case ErrorType.unknown:
        return Colors.grey;
    }
  }

  @override
  String toString() {
    return 'UserFriendlyError{type: $type, title: $title, message: $message}';
  }
}
