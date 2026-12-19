import 'package:legado_ios/utils/diagnostic_logger.dart';

/// 日志条目数据类
///
/// 表示诊断系统中的单条日志记录，包含完整的日志元信息。
/// 用于诊断工具收集和分析规则执行过程。
class LogEntry {
  /// 日志前缀（模块标识）
  final String prefix;

  /// 日志消息内容
  final String message;

  /// 日志级别
  final LogLevel level;

  /// 日志时间戳
  final DateTime timestamp;

  /// 额外的详细信息（可选）
  final Map<String, dynamic>? details;

  /// 创建日志条目
  const LogEntry({
    required this.prefix,
    required this.message,
    required this.level,
    required this.timestamp,
    this.details,
  });

  /// 获取日志级别的标签文本
  String get levelTag {
    switch (level) {
      case LogLevel.verbose:
        return 'VERBOSE';
      case LogLevel.debug:
        return 'DEBUG';
      case LogLevel.info:
        return 'INFO';
      case LogLevel.warning:
        return 'WARNING';
      case LogLevel.error:
        return 'ERROR';
    }
  }

  /// 格式化为可读的文本（用于调试输出）
  String format() {
    final time = timestamp.toString().substring(11, 23); // HH:mm:ss.SSS
    final levelStr = level == LogLevel.debug ? '' : '[$levelTag]';
    return '$time [$prefix]$levelStr $message';
  }

  /// 转换为JSON（用于序列化）
  Map<String, dynamic> toJson() {
    return {
      'prefix': prefix,
      'message': message,
      'level': levelTag,
      'timestamp': timestamp.toIso8601String(),
      if (details != null) 'details': details,
    };
  }

  @override
  String toString() => format();
}
