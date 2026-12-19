import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';
import 'package:legado_ios/utils/diagnostic/diagnostic_report.dart';
import 'package:legado_ios/utils/diagnostic/log_entry.dart';
import 'package:legado_ios/utils/diagnostic/log_listener.dart';

/// 规则诊断运行器
///
/// 用于执行规则并收集详细的诊断信息。
/// 通过日志监听器机制捕获规则执行过程中的所有日志，
/// 生成结构化的诊断报告。
///
/// 使用示例：
/// ```dart
/// final runner = RuleDiagnosticRunner();
/// final analyzer = RuleAnalyzer();
/// final report = await runner.diagnose(
///   analyzer: analyzer,
///   rule: '.title@text',
///   content: '<div class="title">测试</div>',
/// );
/// final markdown = report.formatMarkdown();
/// ```
class RuleDiagnosticRunner implements LogListener {
  /// 收集的日志列表
  final List<LogEntry> _logs = [];

  /// 是否正在诊断中
  bool _isDiagnosing = false;

  /// 监听器是否启用
  @override
  bool get isEnabled => _isDiagnosing;

  /// 执行规则诊断
  ///
  /// [analyzer] RuleAnalyzer 实例
  /// [rule] 要执行的规则
  /// [content] 输入内容（HTML/JSON/文本等）
  /// [expectedResult] 期望的结果（可选，用于对比）
  ///
  /// 返回包含完整诊断信息的 [DiagnosticReport]
  Future<DiagnosticReport> diagnose({
    required RuleAnalyzer analyzer,
    required String rule,
    required dynamic content,
    dynamic expectedResult,
  }) async {
    // 清空之前的日志
    _logs.clear();
    _isDiagnosing = true;

    // 注册监听器
    DiagnosticLogger.addListener(this);

    dynamic result;
    String? errorMessage;
    bool success = false;
    final stopwatch = Stopwatch()..start();

    try {
      // 执行规则分析
      result = await analyzer.analyze(rule, content);
      success = result != null;

      // 如果提供了期望结果，进行对比
      if (expectedResult != null && result != expectedResult) {
        errorMessage = '结果不符合预期。期望: $expectedResult, 实际: $result';
        success = false;
      }
    } catch (e, stackTrace) {
      errorMessage = e.toString();
      success = false;

      // 记录错误日志
      DiagnosticLogger.logError(
        'DIAGNOSTIC_RUNNER',
        '规则执行异常',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      stopwatch.stop();
      _isDiagnosing = false;

      // 移除监听器
      DiagnosticLogger.removeListener(this);
    }

    // 生成诊断报告
    return DiagnosticReport(
      rule: rule,
      input: content,
      logs: List.unmodifiable(_logs),
      result: result,
      success: success,
      executionTime: stopwatch.elapsed,
      errorMessage: errorMessage,
    );
  }

  /// 批量诊断多个规则
  ///
  /// [analyzer] RuleAnalyzer 实例
  /// [testCases] 测试用例列表，每个用例包含 rule 和 content
  ///
  /// 返回诊断报告列表
  Future<List<DiagnosticReport>> diagnoseBatch({
    required RuleAnalyzer analyzer,
    required List<Map<String, dynamic>> testCases,
  }) async {
    final reports = <DiagnosticReport>[];

    for (final testCase in testCases) {
      final report = await diagnose(
        analyzer: analyzer,
        rule: testCase['rule'] as String,
        content: testCase['content'],
        expectedResult: testCase['expected'],
      );
      reports.add(report);
    }

    return reports;
  }

  /// 生成批量诊断的汇总报告
  ///
  /// [reports] 诊断报告列表
  /// 返回汇总的 Markdown 文本
  String generateBatchSummary(List<DiagnosticReport> reports) {
    final buffer = StringBuffer();

    // 标题
    buffer.writeln('# 批量诊断报告');
    buffer.writeln();

    // 汇总统计
    final totalTests = reports.length;
    final passedTests = reports.where((r) => r.success).length;
    final failedTests = totalTests - passedTests;
    final totalTime = reports.fold<int>(
      0,
      (sum, r) => sum + r.executionTime.inMilliseconds,
    );

    buffer.writeln('## 汇总');
    buffer.writeln();
    buffer.writeln('| 项目 | 数量 |');
    buffer.writeln('|------|------|');
    buffer.writeln('| 总测试数 | $totalTests |');
    buffer.writeln('| ✅ 通过 | $passedTests |');
    buffer.writeln('| ❌ 失败 | $failedTests |');
    buffer.writeln(
      '| 成功率 | ${(passedTests / totalTests * 100).toStringAsFixed(1)}% |',
    );
    buffer.writeln('| 总耗时 | ${totalTime}ms |');
    buffer.writeln(
      '| 平均耗时 | ${(totalTime / totalTests).toStringAsFixed(1)}ms |',
    );
    buffer.writeln();

    // 失败案例
    if (failedTests > 0) {
      buffer.writeln('## 失败案例');
      buffer.writeln();
      for (var i = 0; i < reports.length; i++) {
        final report = reports[i];
        if (!report.success) {
          buffer.writeln('### 案例 ${i + 1}: ${report.rule}');
          buffer.writeln();
          buffer.writeln('**错误**: ${report.errorMessage ?? "未知错误"}');
          buffer.writeln();
          if (report.errorLogs.isNotEmpty) {
            buffer.writeln('**错误日志**:');
            for (final log in report.errorLogs) {
              buffer.writeln('- ${log.message}');
            }
            buffer.writeln();
          }
        }
      }
    }

    // 性能分析
    buffer.writeln('## 性能分析');
    buffer.writeln();
    buffer.writeln('| 规则 | 耗时 | 日志数 |');
    buffer.writeln('|------|------|--------|');
    for (final report in reports) {
      final rule = report.rule.length > 50
          ? '${report.rule.substring(0, 47)}...'
          : report.rule;
      buffer.writeln(
        '| `$rule` | ${report.executionTime.inMilliseconds}ms | ${report.logs.length} |',
      );
    }
    buffer.writeln();

    return buffer.toString();
  }

  /// 日志监听器回调
  @override
  void onLog(LogEntry entry) {
    if (_isDiagnosing) {
      _logs.add(entry);
    }
  }

  /// 清空日志
  void clear() {
    _logs.clear();
  }
}
