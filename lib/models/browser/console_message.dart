/// 控制台消息类型
enum ConsoleMessageLevel {
  /// 调试信息
  debug,

  /// 普通日志
  log,

  /// 警告信息
  warning,

  /// 错误信息
  error,

  /// 提示信息
  tip,
}

/// 控制台消息
class ConsoleMessage {
  /// 构造函数
  const ConsoleMessage({
    required this.message,
    required this.level,
    required this.timestamp,
    this.sourceUrl,
    this.lineNumber,
  });

  /// 消息内容
  final String message;

  /// 消息级别
  final ConsoleMessageLevel level;

  /// 时间戳
  final DateTime timestamp;

  /// 来源URL
  final String? sourceUrl;

  /// 行号
  final int? lineNumber;

  /// 获取级别标签
  String get levelLabel {
    switch (level) {
      case ConsoleMessageLevel.debug:
        return 'DEBUG';
      case ConsoleMessageLevel.log:
        return 'LOG';
      case ConsoleMessageLevel.warning:
        return 'WARN';
      case ConsoleMessageLevel.error:
        return 'ERROR';
      case ConsoleMessageLevel.tip:
        return 'TIP';
    }
  }

  /// 获取级别图标
  String get levelIcon {
    switch (level) {
      case ConsoleMessageLevel.debug:
        return '🐛';
      case ConsoleMessageLevel.log:
        return 'ℹ️';
      case ConsoleMessageLevel.warning:
        return '⚠️';
      case ConsoleMessageLevel.error:
        return '❌';
      case ConsoleMessageLevel.tip:
        return '💡';
    }
  }

  @override
  String toString() {
    final String time =
        '${timestamp.hour.toString().padLeft(2, '0')}:'
        '${timestamp.minute.toString().padLeft(2, '0')}:'
        '${timestamp.second.toString().padLeft(2, '0')}';

    String result = '[$time] $levelLabel: $message';

    if (sourceUrl != null) {
      result += '\n  at $sourceUrl';
      if (lineNumber != null) {
        result += ':$lineNumber';
      }
    }

    return result;
  }
}
