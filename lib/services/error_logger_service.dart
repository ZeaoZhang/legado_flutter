import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart';

/// Global error logger service
///
/// Handles both Flutter framework errors and uncaught zone errors
/// Writes errors to a persistent log file in the app's document directory
class ErrorLoggerService {
  static final ErrorLoggerService _instance = ErrorLoggerService._internal();
  factory ErrorLoggerService() => _instance;
  ErrorLoggerService._internal();

  File? _logFile;
  bool _initialized = false;
  bool _loggingEnabled = false;
  final _dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss.SSS');

  /// Initialize the error logger
  /// Creates log file in documents directory
  Future<void> initialize() async {
    if (_initialized) return;
    if (kIsWeb) {
      _initialized = true;
      return;
    }

    try {
      final directory = await getApplicationDocumentsDirectory();
      final logDir = Directory('${directory.path}/logs');

      // Create logs directory if it doesn't exist
      if (!await logDir.exists()) {
        await logDir.create(recursive: true);
      }

      // Create log file with current date
      final now = DateTime.now();
      final fileName = 'app_errors_${DateFormat('yyyy-MM-dd').format(now)}.log';
      _logFile = File('${logDir.path}/$fileName');

      // Write header
      await _writeToFile('\n${"=" * 80}\n');
      await _writeToFile('Error Log Started: ${_dateFormat.format(now)}\n');
      await _writeToFile('${"=" * 80}\n\n');

      _initialized = true;
      AppLogger.instance.debug(
        '[ErrorLogger] Initialized. Log file: ${_logFile?.path}',
      );
    } catch (e) {
      AppLogger.instance.debug('[ErrorLogger] Failed to initialize: $e');
    }
  }

  /// 设置日志记录开关
  ///
  /// 当开启时，会确保日志文件已初始化并写入开启记录。
  /// 当关闭时，不再写入后续日志。
  Future<void> setLoggingEnabled(
    bool enabled, {
    String context = '隐私设置',
  }) async {
    if (_loggingEnabled == enabled) return;

    if (enabled) {
      _loggingEnabled = true;
      if (!_initialized) {
        await initialize();
      }
      await logInfo(message: '日志记录已开启', context: context);
      return;
    }

    // 关闭前记录一次状态变更，便于排查日志中断原因
    if (_loggingEnabled && _initialized) {
      await _writeLog(level: 'INFO', message: '日志记录已关闭', context: context);
    }
    _loggingEnabled = false;
  }

  /// 是否启用日志记录
  bool get isLoggingEnabled => _loggingEnabled;

  /// Log an error with stack trace
  Future<void> logError({
    required dynamic error,
    StackTrace? stackTrace,
    String? context,
  }) async {
    if (!_loggingEnabled) return;
    await _writeLog(
      level: 'ERROR',
      context: context,
      error: error,
      stackTrace: stackTrace,
    );

    // Also print to console in debug mode
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[ErrorLogger] Error: $error${context != null ? ' (context: $context)' : ''}',
      );
      if (stackTrace != null) {
        AppLogger.instance.debug(stackTrace.toString());
      }
    }
  }

  /// 记录普通信息日志
  Future<void> logInfo({required String message, String? context}) async {
    if (!_loggingEnabled) return;
    await _writeLog(level: 'INFO', message: message, context: context);
  }

  /// Log a Flutter framework error
  Future<void> logFlutterError(FlutterErrorDetails details) async {
    await logError(
      error: details.exception,
      stackTrace: details.stack,
      context: 'Flutter Framework Error: ${details.context ?? "Unknown"}',
    );
  }

  /// Log a zone error
  Future<void> logZoneError(Object error, StackTrace stackTrace) async {
    await logError(
      error: error,
      stackTrace: stackTrace,
      context: 'Uncaught Zone Error',
    );
  }

  /// 统一写入日志内容
  Future<void> _writeLog({
    required String level,
    String? message,
    dynamic error,
    StackTrace? stackTrace,
    String? context,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    final timestamp = _dateFormat.format(DateTime.now());
    final buffer = StringBuffer();

    buffer.writeln('\n[$timestamp] $level');
    if (context != null) {
      buffer.writeln('Context: $context');
    }
    if (message != null) {
      buffer.writeln('Message: $message');
    }
    if (error != null) {
      buffer.writeln('Error: $error');
    }
    if (stackTrace != null) {
      buffer.writeln('Stack Trace:');
      buffer.writeln(stackTrace.toString());
    }
    buffer.writeln('-' * 80);

    await _writeToFile(buffer.toString());
  }

  /// Write to log file
  Future<void> _writeToFile(String content) async {
    try {
      if (_logFile != null) {
        await _logFile!.writeAsString(
          content,
          mode: FileMode.append,
          flush: true,
        );
      }
    } catch (e) {
      AppLogger.instance.debug('[ErrorLogger] Failed to write to file: $e');
    }
  }

  /// Get the current log file path
  String? get logFilePath => _logFile?.path;

  /// Get all log files
  Future<List<File>> getLogFiles() async {
    if (kIsWeb) {
      return [];
    }

    try {
      final directory = await getApplicationDocumentsDirectory();
      final logDir = Directory('${directory.path}/logs');

      if (!await logDir.exists()) {
        return [];
      }

      final files = await logDir
          .list()
          .where((entity) {
            return entity is File && entity.path.endsWith('.log');
          })
          .map((entity) => entity as File)
          .toList();

      // Sort by modification time, newest first
      files.sort(
        (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
      );

      return files;
    } catch (e) {
      AppLogger.instance.debug('[ErrorLogger] Failed to get log files: $e');
      return [];
    }
  }

  /// 清空所有日志文件
  Future<void> clearAllLogs() async {
    if (kIsWeb) {
      _logFile = null;
      _initialized = true;
      return;
    }

    try {
      final files = await getLogFiles();
      for (final file in files) {
        if (await file.exists()) {
          await file.delete();
        }
      }
      _logFile = null;
      _initialized = false;
      if (_loggingEnabled) {
        await initialize();
        await logInfo(message: '日志文件已清空并重新初始化', context: '日志查看');
      }
    } catch (e) {
      AppLogger.instance.debug('[ErrorLogger] Failed to clear logs: $e');
    }
  }

  /// Clear old log files (keep last N days)
  Future<void> cleanOldLogs({int keepDays = 7}) async {
    if (kIsWeb) {
      return;
    }

    try {
      final files = await getLogFiles();
      final cutoffDate = DateTime.now().subtract(Duration(days: keepDays));

      for (final file in files) {
        final modified = await file.lastModified();
        if (modified.isBefore(cutoffDate)) {
          await file.delete();
          AppLogger.instance.debug(
            '[ErrorLogger] Deleted old log: ${file.path}',
          );
        }
      }
    } catch (e) {
      AppLogger.instance.debug('[ErrorLogger] Failed to clean old logs: $e');
    }
  }

  /// Read the current log file content
  Future<String> readCurrentLog() async {
    if (kIsWeb) {
      return 'No log file available on web';
    }

    try {
      if (_logFile != null && await _logFile!.exists()) {
        return await _logFile!.readAsString();
      }
      return 'No log file available';
    } catch (e) {
      return 'Error reading log file: $e';
    }
  }
}
