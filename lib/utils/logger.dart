import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

/// 日志级别枚举
enum LogLevel { debug, info, warning, error }

/// 统一日志管理器
class AppLogger {
  static final AppLogger _instance = AppLogger._internal();
  static AppLogger get instance => _instance;

  late Logger _logger;
  bool _isInitialized = false;

  AppLogger._internal();

  /// 初始化日志系统
  void initialize({
    String loggerName = 'LegadoApp',
    Level level = Level.INFO,
    bool enableConsoleOutput = true,
  }) {
    if (_isInitialized) return;

    _logger = Logger(loggerName);

    // 设置日志级别
    Logger.root.level = level;

    if (enableConsoleOutput) {
      Logger.root.onRecord.listen((record) {
        final timestamp = record.time.toIso8601String();
        final level = record.level.name.padRight(7);
        final loggerName = record.loggerName;
        final message = record.message;

        // 在开发模式下使用 debugPrint，生产模式下可以写入文件
        if (kDebugMode) {
          debugPrint('[$timestamp] [$level] [$loggerName] $message');

          // 如果有异常，也打印异常信息
          if (record.error != null) {
            debugPrint('Error: ${record.error}');
          }
          if (record.stackTrace != null) {
            debugPrint('StackTrace: ${record.stackTrace}');
          }
        }
      });
    }

    _isInitialized = true;
  }

  /// Ensure logger is initialized (for testing and safety)
  void _ensureInitialized() {
    if (!_isInitialized) {
      initialize();
    }
  }

  /// 调试日志
  void debug(String message, [Object? error, StackTrace? stackTrace]) {
    _ensureInitialized();
    _logger.fine(message, error, stackTrace);
  }

  /// 信息日志
  void info(String message, [Object? error, StackTrace? stackTrace]) {
    _ensureInitialized();
    _logger.info(message, error, stackTrace);
  }

  /// 警告日志
  void warning(String message, [Object? error, StackTrace? stackTrace]) {
    _ensureInitialized();
    _logger.warning(message, error, stackTrace);
  }

  /// 错误日志
  void error(String message, [Object? error, StackTrace? stackTrace]) {
    _ensureInitialized();
    _logger.severe(message, error, stackTrace);
  }

  /// 致命错误日志
  void fatal(String message, [Object? error, StackTrace? stackTrace]) {
    _ensureInitialized();
    _logger.shout(message, error, stackTrace);
  }

  /// 网络请求日志
  void network(
    String method,
    String url, {
    int? statusCode,
    String? requestBody,
    String? responseBody,
    Duration? duration,
  }) {
    final sb = StringBuffer();
    sb.write('[$method] $url');

    if (statusCode != null) {
      sb.write(' -> $statusCode');
    }

    if (duration != null) {
      sb.write(' (${duration.inMilliseconds}ms)');
    }

    if (requestBody != null && requestBody.isNotEmpty) {
      sb.write('\nRequest: $requestBody');
    }

    if (responseBody != null && responseBody.isNotEmpty) {
      sb.write('\nResponse: $responseBody');
    }

    info(sb.toString());
  }

  /// 性能日志
  void performance(
    String operation,
    Duration duration, {
    Map<String, dynamic>? metadata,
  }) {
    final sb = StringBuffer();
    sb.write('Performance: $operation took ${duration.inMilliseconds}ms');

    if (metadata != null && metadata.isNotEmpty) {
      sb.write(' | Metadata: $metadata');
    }

    info(sb.toString());
  }

  /// 用户行为日志
  void userAction(String action, {Map<String, dynamic>? parameters}) {
    final sb = StringBuffer();
    sb.write('UserAction: $action');

    if (parameters != null && parameters.isNotEmpty) {
      sb.write(' | Parameters: $parameters');
    }

    info(sb.toString());
  }

  /// 数据库操作日志
  void database(
    String operation,
    String table, {
    String? query,
    int? affectedRows,
    Duration? duration,
  }) {
    final sb = StringBuffer();
    sb.write('Database: $operation on $table');

    if (affectedRows != null) {
      sb.write(' ($affectedRows rows)');
    }

    if (duration != null) {
      sb.write(' in ${duration.inMilliseconds}ms');
    }

    if (query != null) {
      sb.write('\nQuery: $query');
    }

    debug(sb.toString());
  }

  /// 创建带标签的日志器
  Logger createLogger(String name) {
    return Logger('$_logger.name.$name');
  }

  @visibleForTesting
  void reset() {
    _isInitialized = false;
  }

  /// 检查是否已初始化
  bool get isInitialized => _isInitialized;
}

/// 便捷的全局日志方法
void logDebug(String message, [Object? error, StackTrace? stackTrace]) {
  AppLogger.instance.debug(message, error, stackTrace);
}

void logInfo(String message, [Object? error, StackTrace? stackTrace]) {
  AppLogger.instance.info(message, error, stackTrace);
}

void logWarning(String message, [Object? error, StackTrace? stackTrace]) {
  AppLogger.instance.warning(message, error, stackTrace);
}

void logError(String message, [Object? error, StackTrace? stackTrace]) {
  AppLogger.instance.error(message, error, stackTrace);
}

void logNetwork(
  String method,
  String url, {
  int? statusCode,
  String? requestBody,
  String? responseBody,
  Duration? duration,
}) {
  AppLogger.instance.network(
    method,
    url,
    statusCode: statusCode,
    requestBody: requestBody,
    responseBody: responseBody,
    duration: duration,
  );
}

void logPerformance(
  String operation,
  Duration duration, {
  Map<String, dynamic>? metadata,
}) {
  AppLogger.instance.performance(operation, duration, metadata: metadata);
}

void logUserAction(String action, {Map<String, dynamic>? parameters}) {
  AppLogger.instance.userAction(action, parameters: parameters);
}

void logDatabase(
  String operation,
  String table, {
  String? query,
  int? affectedRows,
  Duration? duration,
}) {
  AppLogger.instance.database(
    operation,
    table,
    query: query,
    affectedRows: affectedRows,
    duration: duration,
  );
}
