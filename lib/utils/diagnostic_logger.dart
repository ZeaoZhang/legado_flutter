import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/diagnostic/log_entry.dart';
import 'package:legado_ios/utils/diagnostic/log_listener.dart';

/// 诊断日志级别
enum LogLevel {
  /// 详细信息（最低级别）
  verbose,

  /// 调试信息
  debug,

  /// 普通信息
  info,

  /// 警告信息
  warning,

  /// 错误信息（最高级别）
  error,
}

/// 诊断日志工具类
///
/// 提供统一的日志输出格式和级别控制，用于书源解析诊断和调试。
///
/// 特性：
/// - 统一的日志前缀格式（全大写下划线）
/// - 日志级别控制
/// - 仅在debug模式下输出
/// - 支持步骤化日志和错误堆栈
class DiagnosticLogger {
  /// 全局最低日志级别（低于此级别的日志不会输出）
  static LogLevel minLevel = LogLevel.debug;

  /// 模块级别日志开关（可以禁用特定模块的日志）
  static final Map<String, bool> _moduleEnabled = {};

  /// 日志监听器列表
  static final List<LogListener> _listeners = [];

  /// 添加日志监听器
  ///
  /// [listener] 日志监听器实例
  static void addListener(LogListener listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  /// 移除日志监听器
  ///
  /// [listener] 要移除的日志监听器实例
  static void removeListener(LogListener listener) {
    _listeners.remove(listener);
  }

  /// 移除所有日志监听器
  static void clearListeners() {
    _listeners.clear();
  }

  /// 通知所有监听器
  static void _notifyListeners(LogEntry entry) {
    for (final listener in _listeners) {
      if (listener.isEnabled) {
        try {
          listener.onLog(entry);
        } catch (e) {
          // 监听器异常不应影响正常日志输出
          debugPrint('[DiagnosticLogger] Listener error: $e');
        }
      }
    }
  }

  /// 标准日志前缀定义
  static const String ruleAnalyzer = 'RULE_ANALYZER';
  static const String bookSourceEngine = 'BOOK_SOURCE_ENGINE';
  static const String analyzeUrl = 'ANALYZE_URL';
  static const String execCss = 'EXEC_CSS';
  static const String execRegex = 'EXEC_REGEX';
  static const String execJs = 'EXEC_JS';
  static const String execXPath = 'EXEC_XPATH';
  static const String execJsonPath = 'EXEC_JSONPATH';
  static const String networkRequest = 'NETWORK_REQUEST';

  /// 设置模块日志开关
  ///
  /// [module] 模块名称（如 ruleAnalyzer）
  /// [enabled] 是否启用该模块的日志
  static void setModuleEnabled(String module, bool enabled) {
    _moduleEnabled[module] = enabled;
  }

  /// 检查模块日志是否启用
  static bool isModuleEnabled(String module) {
    return _moduleEnabled[module] ?? true; // 默认启用
  }

  /// 输出普通日志
  ///
  /// [prefix] 日志前缀（使用预定义常量，如 DiagnosticLogger.ruleAnalyzer）
  /// [message] 日志消息
  /// [level] 日志级别（默认为 debug）
  /// [details] 结构化诊断详情（可选）
  static void log(
    String prefix,
    String message, {
    LogLevel level = LogLevel.debug,
    Map<String, dynamic>? details,
  }) {
    // 检查是否应该输出日志
    if (!kDebugMode) return;
    if (level.index < minLevel.index) return;
    if (!isModuleEnabled(prefix)) return;

    // 创建日志条目
    final entry = LogEntry(
      prefix: prefix,
      message: message,
      level: level,
      timestamp: DateTime.now(),
      details: details,
    );

    // 输出到控制台
    final levelTag = _getLevelTag(level);
    debugPrint('[$prefix]$levelTag $message');

    // 通知监听器
    _notifyListeners(entry);
  }

  /// 输出步骤化日志
  ///
  /// [prefix] 日志前缀
  /// [step] 步骤编号（如 1、2、3）
  /// [description] 步骤描述（如 "执行JavaScript表达式"）
  /// [result] 步骤结果（可选）
  static void logStep(
    String prefix,
    int step,
    String description, {
    String? result,
  }) {
    if (!kDebugMode) return;
    if (!isModuleEnabled(prefix)) return;

    // 构建消息
    final message = result != null
        ? '步骤$step: $description → $result'
        : '步骤$step: $description';

    // 创建日志条目
    final entry = LogEntry(
      prefix: prefix,
      message: message,
      level: LogLevel.debug,
      timestamp: DateTime.now(),
      details: {'step': step, 'description': description, 'result': ?result},
    );

    // 输出到控制台
    debugPrint('[$prefix] $message');

    // 通知监听器
    _notifyListeners(entry);
  }

  /// 输出带分隔线的阶段标记
  ///
  /// [prefix] 日志前缀
  /// [phase] 阶段名称（如 "搜索开始"、"URL解析完成"）
  /// [details] 附加详细信息（可选）
  static void logPhase(
    String prefix,
    String phase, {
    Map<String, dynamic>? details,
  }) {
    if (!kDebugMode) return;
    if (!isModuleEnabled(prefix)) return;

    // 创建主日志条目（阶段开始）
    final phaseEntry = LogEntry(
      prefix: prefix,
      message: '========== $phase ==========',
      level: LogLevel.info,
      timestamp: DateTime.now(),
      details: details,
    );

    // 输出到控制台
    debugPrint('[$prefix] ========== $phase ==========');
    if (details != null) {
      details.forEach((key, value) {
        debugPrint('[$prefix] $key: $value');
      });
    }

    // 通知监听器
    _notifyListeners(phaseEntry);
  }

  /// 输出错误日志
  ///
  /// [prefix] 日志前缀
  /// [message] 错误消息
  /// [error] 错误对象（可选）
  /// [stackTrace] 堆栈跟踪（可选）
  /// [details] 结构化诊断详情（可选）
  /// [includeErrorDetails] 是否自动合并 error/stackTrace 到 details（默认 true）
  static void logError(
    String prefix,
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, dynamic>? details,
    bool includeErrorDetails = true,
  }) {
    if (!kDebugMode) return;
    if (!isModuleEnabled(prefix)) return;

    // 构建 details map
    final Map<String, dynamic> entryDetails = {};
    if (details != null) {
      entryDetails.addAll(details);
    }
    if (includeErrorDetails) {
      if (error != null) {
        entryDetails['error'] = error.toString();
      }
      if (stackTrace != null) {
        entryDetails['stackTrace'] = stackTrace.toString();
      }
    }

    // 创建日志条目
    final entry = LogEntry(
      prefix: prefix,
      message: message,
      level: LogLevel.error,
      timestamp: DateTime.now(),
      details: entryDetails.isNotEmpty ? entryDetails : null,
    );

    // 输出到控制台
    debugPrint('[$prefix][ERROR] $message');
    if (error != null) {
      debugPrint('[$prefix][ERROR] 错误详情: $error');
    }
    if (stackTrace != null) {
      debugPrint('[$prefix][ERROR] 堆栈跟踪:\n$stackTrace');
    }

    // 通知监听器
    _notifyListeners(entry);
  }

  /// 输出警告日志
  ///
  /// [prefix] 日志前缀
  /// [message] 警告消息
  /// [details] 可选的详细信息 Map
  static void logWarning(
    String prefix,
    String message, {
    Map<String, dynamic>? details,
  }) {
    if (!kDebugMode) return;
    if (!isModuleEnabled(prefix)) return;

    final buffer = StringBuffer('[$prefix][WARNING] $message');
    if (details != null && details.isNotEmpty) {
      buffer.write('\n详细信息:');
      details.forEach((key, value) {
        buffer.write('\n  $key: $value');
      });
    }
    debugPrint(buffer.toString());
  }

  /// 输出详细日志（仅在verbose级别）
  ///
  /// [prefix] 日志前缀
  /// [message] 日志消息
  static void logVerbose(String prefix, String message) {
    log(prefix, message, level: LogLevel.verbose);
  }

  /// 获取日志级别标签
  static String _getLevelTag(LogLevel level) {
    switch (level) {
      case LogLevel.verbose:
        return '[VERBOSE]';
      case LogLevel.debug:
        return ''; // debug级别不显示标签
      case LogLevel.info:
        return '[INFO]';
      case LogLevel.warning:
        return '[WARNING]';
      case LogLevel.error:
        return '[ERROR]';
    }
  }

  /// 格式化长字符串（超过maxLength时截断并添加省略号）
  ///
  /// [text] 原始文本
  /// [maxLength] 最大长度（默认200）
  static String truncate(String text, {int maxLength = 200}) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength)}... (共${text.length}字符)';
  }

  /// 格式化内容类型描述
  ///
  /// [content] 内容对象
  /// 返回类型描述字符串，如 "String(长度: 1234)" 或 "Element(标签: div)"
  static String formatContentType(dynamic content) {
    if (content == null) {
      return 'null';
    } else if (content is String) {
      return 'String(长度: ${content.length})';
    } else if (content is List) {
      return 'List(元素数: ${content.length})';
    } else {
      return content.runtimeType.toString();
    }
  }
}
