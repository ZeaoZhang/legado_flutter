import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'dart:async';

/// 全局错误处理服务
///
/// 负责捕获和记录所有运行时错误
class ErrorHandlerService {
  static final ErrorHandlerService _instance = ErrorHandlerService._internal();
  factory ErrorHandlerService() => _instance;
  ErrorHandlerService._internal();

  /// 错误日志列表
  final List<ErrorLog> _errorLogs = <ErrorLog>[];
  List<ErrorLog> get errorLogs => List<ErrorLog>.unmodifiable(_errorLogs);

  /// 最大日志数量
  static const int maxLogs = 100;

  /// 初始化全局错误捕获
  void initialize() {
    // 捕获 Flutter 框架错误
    FlutterError.onError = (FlutterErrorDetails details) {
      _recordError(
        error: details.exception,
        stackTrace: details.stack,
        context: 'Flutter Framework',
      );

      // 在 debug 模式下仍然打印到控制台
      FlutterError.presentError(details);
    };

    // 捕获异步错误
    runZonedGuarded(
      () {
        // 应用启动代码会在这里
      },
      (Object error, StackTrace stackTrace) {
        _recordError(
          error: error,
          stackTrace: stackTrace,
          context: 'Async Error',
        );
      },
    );
  }

  /// 记录错误
  void _recordError({
    required Object error,
    StackTrace? stackTrace,
    String? context,
  }) {
    final ErrorLog log = ErrorLog(
      error: error,
      stackTrace: stackTrace,
      context: context,
      timestamp: DateTime.now(),
    );

    _errorLogs.add(log);

    // 限制日志数量
    if (_errorLogs.length > maxLogs) {
      _errorLogs.removeAt(0);
    }

    // 打印到控制台
    AppLogger.instance.debug('=== Error Captured ===');
    AppLogger.instance.debug('Context: ${log.context}');
    AppLogger.instance.debug('Error: ${log.error}');
    if (log.stackTrace != null) {
      AppLogger.instance.debug('StackTrace: ${log.stackTrace}');
    }
    AppLogger.instance.debug('======================');
  }

  /// 手动记录错误
  void recordError(Object error, {StackTrace? stackTrace, String? context}) {
    _recordError(error: error, stackTrace: stackTrace, context: context);
  }

  /// 清除所有日志
  void clearLogs() {
    _errorLogs.clear();
  }

  /// 导出日志文本
  String exportLogs() {
    final StringBuffer buffer = StringBuffer();

    buffer.writeln('=== Error Logs ===');
    buffer.writeln('Total: ${_errorLogs.length}');
    buffer.writeln('');

    for (int i = 0; i < _errorLogs.length; i++) {
      final ErrorLog log = _errorLogs[i];
      buffer.writeln('--- Error ${i + 1} ---');
      buffer.writeln('Time: ${log.timestamp}');
      buffer.writeln('Context: ${log.context ?? "Unknown"}');
      buffer.writeln('Error: ${log.error}');
      if (log.stackTrace != null) {
        buffer.writeln('StackTrace:');
        buffer.writeln(log.stackTrace);
      }
      buffer.writeln('');
    }

    return buffer.toString();
  }
}

/// 错误日志数据类
class ErrorLog {
  final Object error;
  final StackTrace? stackTrace;
  final String? context;
  final DateTime timestamp;

  const ErrorLog({
    required this.error,
    this.stackTrace,
    this.context,
    required this.timestamp,
  });
}
