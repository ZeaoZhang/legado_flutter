import 'package:legado_ios/utils/diagnostic/log_entry.dart';

/// 日志监听器接口
///
/// 实现此接口以接收诊断日志事件。
/// 典型用途：诊断工具、日志收集器、实时监控。
abstract class LogListener {
  /// 当新日志产生时被调用
  ///
  /// [entry] 日志条目，包含完整的日志信息
  void onLog(LogEntry entry);

  /// 监听器是否已启用
  ///
  /// 返回 false 可以临时禁用监听器而不移除它
  bool get isEnabled => true;
}

/// 简单的函数式日志监听器
///
/// 用于快速创建监听器而无需实现完整的类
class FunctionLogListener implements LogListener {
  /// 日志回调函数
  final void Function(LogEntry entry) _onLogCallback;

  /// 启用状态
  final bool _enabled;

  /// 创建函数式监听器
  ///
  /// [onLog] 日志回调函数
  /// [enabled] 是否启用（默认为 true）
  FunctionLogListener(this._onLogCallback, {bool enabled = true})
    : _enabled = enabled;

  @override
  void onLog(LogEntry entry) => _onLogCallback(entry);

  @override
  bool get isEnabled => _enabled;
}
