import 'package:legado_ios/utils/diagnostic/log_entry.dart';

/// 诊断报告
///
/// 包含规则执行的完整诊断信息，支持多种格式化输出。
class DiagnosticReport {
  /// 执行的规则
  final String rule;

  /// 输入内容
  final dynamic input;

  /// 收集的日志列表
  final List<LogEntry> logs;

  /// 执行结果
  final dynamic result;

  /// 是否成功
  final bool success;

  /// 执行耗时
  final Duration executionTime;

  /// 错误消息（如果失败）
  final String? errorMessage;

  /// 创建诊断报告
  const DiagnosticReport({
    required this.rule,
    required this.input,
    required this.logs,
    required this.result,
    required this.success,
    required this.executionTime,
    this.errorMessage,
  });

  /// 获取日志统计信息
  Map<String, int> get logStatistics {
    final stats = <String, int>{
      'total': logs.length,
      'verbose': 0,
      'debug': 0,
      'info': 0,
      'warning': 0,
      'error': 0,
    };

    for (final log in logs) {
      stats[log.levelTag.toLowerCase()] =
          (stats[log.levelTag.toLowerCase()] ?? 0) + 1;
    }

    return stats;
  }

  /// 获取错误日志
  List<LogEntry> get errorLogs {
    return logs
        .where((log) => log.level.index >= 4)
        .toList(); // warning + error
  }

  /// 格式化为纯文本报告
  String formatText() {
    final buffer = StringBuffer();

    // 标题
    buffer.writeln('═══════════════════════════════════════════════');
    buffer.writeln('规则诊断报告');
    buffer.writeln('═══════════════════════════════════════════════');
    buffer.writeln();

    // 基本信息
    buffer.writeln('【规则】 $rule');
    buffer.writeln('【状态】 ${success ? "✓ 成功" : "✗ 失败"}');
    buffer.writeln('【耗时】 ${executionTime.inMilliseconds}ms');
    buffer.writeln();

    // 输入信息
    buffer.writeln('【输入】');
    final inputType = input.runtimeType.toString();
    if (input is String) {
      final preview = input.length > 100
          ? '${input.substring(0, 100)}...'
          : input;
      buffer.writeln('  类型: $inputType (${input.length} 字符)');
      buffer.writeln('  预览: $preview');
    } else {
      buffer.writeln('  类型: $inputType');
      buffer.writeln('  内容: $input');
    }
    buffer.writeln();

    // 结果信息
    buffer.writeln('【结果】');
    if (result != null) {
      buffer.writeln('  类型: ${result.runtimeType}');
      if (result is List) {
        buffer.writeln('  数量: ${result.length} 项');
        if (result.isNotEmpty) {
          buffer.writeln('  示例: ${result.first}');
        }
      } else {
        final resultStr = result.toString();
        final preview = resultStr.length > 100
            ? '${resultStr.substring(0, 100)}...'
            : resultStr;
        buffer.writeln('  内容: $preview');
      }
    } else {
      buffer.writeln('  内容: null');
    }
    buffer.writeln();

    // 日志统计
    final stats = logStatistics;
    buffer.writeln('【日志统计】');
    buffer.writeln('  总计: ${stats['total']} 条');
    buffer.writeln('  详细: ${stats['verbose']} 条');
    buffer.writeln('  调试: ${stats['debug']} 条');
    buffer.writeln('  信息: ${stats['info']} 条');
    buffer.writeln('  警告: ${stats['warning']} 条');
    buffer.writeln('  错误: ${stats['error']} 条');
    buffer.writeln();

    // 执行步骤
    if (logs.isNotEmpty) {
      buffer.writeln('【执行步骤】');
      for (var i = 0; i < logs.length; i++) {
        final log = logs[i];
        final time = log.timestamp.toString().substring(11, 23); // HH:mm:ss.SSS
        // ignore: unused_local_variable - time is used in string interpolation below
        buffer.writeln('  ${i + 1}. [$time] [${log.prefix}] ${log.message}');

        // 如果有详细信息，展示关键字段
        if (log.details != null && log.details!.isNotEmpty) {
          log.details!.forEach((key, value) {
            if (key != 'stackTrace') {
              // 堆栈跟踪太长，不在这里显示
              buffer.writeln('     - $key: $value');
            }
          });
        }
      }
      buffer.writeln();
    }

    // 错误信息
    if (!success || errorLogs.isNotEmpty) {
      buffer.writeln('【错误与警告】');
      if (errorMessage != null) {
        buffer.writeln('  错误消息: $errorMessage');
      }
      for (final errorLog in errorLogs) {
        buffer.writeln('  [${errorLog.levelTag}] ${errorLog.message}');
        if (errorLog.details?['error'] != null) {
          buffer.writeln('    错误: ${errorLog.details!['error']}');
        }
      }
      buffer.writeln();
    }

    buffer.writeln('═══════════════════════════════════════════════');

    return buffer.toString();
  }

  /// 格式化为Markdown报告
  String formatMarkdown() {
    final buffer = StringBuffer();

    // 标题
    buffer.writeln('# 规则诊断报告');
    buffer.writeln();

    // 摘要
    buffer.writeln('## 摘要');
    buffer.writeln();
    buffer.writeln('| 项目 | 内容 |');
    buffer.writeln('|------|------|');
    buffer.writeln('| 规则 | `$rule` |');
    buffer.writeln('| 状态 | ${success ? "✅ 成功" : "❌ 失败"} |');
    buffer.writeln('| 耗时 | ${executionTime.inMilliseconds}ms |');
    final stats = logStatistics;
    buffer.writeln(
      '| 日志 | ${stats['total']} 条 (错误: ${stats['error']}, 警告: ${stats['warning']}) |',
    );
    buffer.writeln();

    // 输入输出
    buffer.writeln('## 输入与输出');
    buffer.writeln();
    buffer.writeln('### 输入');
    buffer.writeln('```');
    if (input is String) {
      final preview = input.length > 500
          ? '${input.substring(0, 500)}...'
          : input;
      buffer.writeln(preview);
    } else {
      buffer.writeln(input);
    }
    buffer.writeln('```');
    buffer.writeln();

    buffer.writeln('### 输出');
    buffer.writeln('```');
    if (result != null) {
      if (result is List) {
        buffer.writeln(
          '类型: List<${result.isNotEmpty ? result.first.runtimeType : 'dynamic'}> (${result.length} 项)',
        );
        if (result.isNotEmpty) {
          buffer.writeln('示例: ${result.first}');
        }
      } else {
        buffer.writeln(result);
      }
    } else {
      buffer.writeln('null');
    }
    buffer.writeln('```');
    buffer.writeln();

    // 执行步骤
    if (logs.isNotEmpty) {
      buffer.writeln('## 执行步骤');
      buffer.writeln();
      for (var i = 0; i < logs.length; i++) {
        final log = logs[i];
        final icon = _getLogIcon(log.level.index);

        buffer.writeln('${i + 1}. $icon **[${log.prefix}]** ${log.message}');

        if (log.details != null && log.details!.isNotEmpty) {
          log.details!.forEach((key, value) {
            if (key != 'stackTrace') {
              buffer.writeln('   - *$key*: `$value`');
            }
          });
        }
      }
      buffer.writeln();
    }

    // 错误与警告
    if (!success || errorLogs.isNotEmpty) {
      buffer.writeln('## 错误与警告');
      buffer.writeln();
      if (errorMessage != null) {
        buffer.writeln('**错误消息**: $errorMessage');
        buffer.writeln();
      }
      for (final errorLog in errorLogs) {
        buffer.writeln('- **[${errorLog.levelTag}]** ${errorLog.message}');
        if (errorLog.details?['error'] != null) {
          buffer.writeln('  ```');
          buffer.writeln('  ${errorLog.details!['error']}');
          buffer.writeln('  ```');
        }
        if (errorLog.details?['stackTrace'] != null) {
          buffer.writeln('  <details>');
          buffer.writeln('  <summary>查看堆栈跟踪</summary>');
          buffer.writeln();
          buffer.writeln('  ```');
          buffer.writeln('  ${errorLog.details!['stackTrace']}');
          buffer.writeln('  ```');
          buffer.writeln('  </details>');
        }
      }
    }

    return buffer.toString();
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return {
      'rule': rule,
      'success': success,
      'executionTime': executionTime.inMilliseconds,
      'input': {
        'type': input.runtimeType.toString(),
        'value': input is String && input.length > 500
            ? '${input.substring(0, 500)}...'
            : input.toString(),
      },
      'result': {
        'type': result?.runtimeType.toString(),
        'value': result is List
            ? {'count': result.length, 'items': result.take(10).toList()}
            : result?.toString(),
      },
      'logs': logs.map((log) => log.toJson()).toList(),
      'statistics': logStatistics,
      if (errorMessage != null) 'errorMessage': errorMessage,
    };
  }

  /// 获取日志级别对应的图标
  String _getLogIcon(int levelIndex) {
    switch (levelIndex) {
      case 0: // verbose
        return '🔍';
      case 1: // debug
        return '🐛';
      case 2: // info
        return 'ℹ️';
      case 3: // warning
        return '⚠️';
      case 4: // error
        return '❌';
      default:
        return '📝';
    }
  }

  @override
  String toString() => formatText();
}
