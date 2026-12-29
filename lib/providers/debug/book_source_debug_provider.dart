import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/debug/debug_models.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/models/settings/network_settings.dart';

/// Debug mode for controlling execution flow
enum DebugMode {
  continuous, // Run all steps without stopping
  stepByStep, // Stop at each step
  breakpoints, // Stop only at breakpoints
}

/// Provider for managing book source debugging state
class BookSourceDebugProvider extends ChangeNotifier {
  final BookSourceDebugService _debugService = BookSourceDebugService.instance;

  // Debug session state
  BookSource? _currentSource;
  String? _testInput;
  DebugMode _debugMode = DebugMode.continuous;
  bool _isRunning = false;
  bool _isPaused = false;
  bool _isDisposed = false;

  // Debug data
  final List<DebugStep> _steps = [];
  DebugStep? _currentStep;
  final List<DebugLogEntry> _logs = [];
  final List<NetworkTrace> _networkTraces = [];
  final Map<String, dynamic> _variables = {};
  final List<DebugBreakpoint> _breakpoints = [];

  // Filter and search state
  String _logFilter = '';
  DebugStepType? _selectedStepType;
  bool _showOnlyErrors = false;

  // Stream subscription
  StreamSubscription<DebugLogEntry>? _logSubscription;

  // Getters
  BookSource? get currentSource => _currentSource;
  String? get testInput => _testInput;
  DebugMode get debugMode => _debugMode;
  bool get isRunning => _isRunning;
  bool get isPaused => _isPaused;
  List<DebugStep> get steps => List.unmodifiable(_steps);
  DebugStep? get currentStep => _currentStep;
  List<DebugLogEntry> get logs => List.unmodifiable(_logs);
  List<DebugLogEntry> get filteredLogs => _getFilteredLogs();
  List<NetworkTrace> get networkTraces => List.unmodifiable(_networkTraces);
  Map<String, dynamic> get variables => Map.unmodifiable(_variables);
  List<DebugBreakpoint> get breakpoints => List.unmodifiable(_breakpoints);
  String get logFilter => _logFilter;
  DebugStepType? get selectedStepType => _selectedStepType;
  bool get showOnlyErrors => _showOnlyErrors;

  bool get canStart => !_isRunning && _currentSource != null;
  bool get canPause => _isRunning && !_isPaused;
  bool get canResume => _isRunning && _isPaused;
  bool get canStop => _isRunning;
  bool get canStepNext =>
      _debugMode == DebugMode.stepByStep && _isPaused && _currentStep != null;

  /// Initialize debug session
  Future<void> initializeDebug({
    required BookSource source,
    String? testInput,
    DebugMode mode = DebugMode.continuous,
  }) async {
    _currentSource = source;
    _testInput = testInput;
    _debugMode = mode;
    _clearDebugData();

    // Subscribe to log stream
    _logSubscription?.cancel();
    _logSubscription = _debugService.logStream.listen(_handleLogEntry);

    notifyListeners();
  }

  /// Start debugging
  Future<void> startDebug() async {
    if (_currentSource == null) return;

    try {
      _isRunning = true;
      _isPaused = false;
      notifyListeners();

      final config = DebugConfig(
        testKeyword: _testInput ?? '测试',
        timeout: const Duration(minutes: 5),
        enableVerboseLogging: true,
      );

      final result = await _debugService.startDebugSession(
        _currentSource!,
        customInput: _testInput,
        config: config,
      );

      // Check if still mounted before updating state
      if (_isDisposed) return;

      // Process debug result
      _processDebugResult(result);

      _isRunning = false;
      if (!_isDisposed) {
        notifyListeners();
      }
    } catch (e) {
      if (_isDisposed) return;

      _isRunning = false;
      _addLog(
        '调试异常: ${e.toString()}',
        DebugStepType.connectivity,
        DebugStepStatus.failed,
        error: e.toString(),
      );
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  /// Pause debugging
  void pauseDebug() {
    if (!_isRunning || _isPaused) return;
    _isPaused = true;
    notifyListeners();
  }

  /// Resume debugging
  void resumeDebug() {
    if (!_isRunning || !_isPaused) return;
    _isPaused = false;
    notifyListeners();
  }

  /// Stop debugging
  void stopDebug() {
    if (!_isRunning) return;
    _isRunning = false;
    _isPaused = false;
    _currentStep = null;
    _addLog('调试已停止', DebugStepType.connectivity, DebugStepStatus.skipped);
    notifyListeners();
  }

  /// 取消所有进行中的操作
  void cancelAllOperations() {
    stopDebug();
  }

  /// Step to next debug step (for step-by-step mode)
  Future<void> stepNext() async {
    if (!canStepNext) return;
    _isPaused = false;
    // Execute next step
    notifyListeners();
  }

  /// Set debug mode
  void setDebugMode(DebugMode mode) {
    _debugMode = mode;
    notifyListeners();
  }

  /// Set test input
  void setTestInput(String? input) {
    _testInput = input;
    notifyListeners();
  }

  /// Add breakpoint
  void addBreakpoint(String stepType) {
    final breakpoint = DebugBreakpoint(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      stepType: stepType,
    );
    _breakpoints.add(breakpoint);
    notifyListeners();
  }

  /// Remove breakpoint
  void removeBreakpoint(String id) {
    _breakpoints.removeWhere((bp) => bp.id == id);
    notifyListeners();
  }

  /// Toggle breakpoint enabled state
  void toggleBreakpoint(String id) {
    final index = _breakpoints.indexWhere((bp) => bp.id == id);
    if (index != -1) {
      _breakpoints[index] = _breakpoints[index].copyWith(
        enabled: !_breakpoints[index].enabled,
      );
      notifyListeners();
    }
  }

  /// Set log filter
  void setLogFilter(String filter) {
    _logFilter = filter;
    notifyListeners();
  }

  /// Set step type filter
  void setStepTypeFilter(DebugStepType? stepType) {
    _selectedStepType = stepType;
    notifyListeners();
  }

  /// Toggle show only errors
  void toggleShowOnlyErrors() {
    _showOnlyErrors = !_showOnlyErrors;
    notifyListeners();
  }

  /// Clear all filters
  void clearFilters() {
    _logFilter = '';
    _selectedStepType = null;
    _showOnlyErrors = false;
    notifyListeners();
  }

  /// Export debug session
  String exportDebugSession() {
    if (_currentSource == null) return '';

    final session = DebugSessionResult(
      sourceUrl: _currentSource!.bookSourceUrl,
      sourceName: _currentSource!.bookSourceName,
      startTime: _logs.isNotEmpty ? _logs.first.timestamp : DateTime.now(),
      endTime: _logs.isNotEmpty ? _logs.last.timestamp : DateTime.now(),
      isSuccessful: _logs.any((log) => log.status == DebugStepStatus.success),
      logs: _logs,
    );

    return _debugService.exportDebugLog(session);
  }

  /// Clear debug data
  void _clearDebugData() {
    _steps.clear();
    _currentStep = null;
    _logs.clear();
    _networkTraces.clear();
    _variables.clear();
  }

  /// Handle incoming log entry
  void _handleLogEntry(DebugLogEntry entry) {
    // Check if disposed before processing
    if (_isDisposed) return;

    _logs.add(entry);

    // Update current step based on log entry
    final previous = _currentStep;
    final terminal =
        entry.status != DebugStepStatus.running &&
        entry.status != DebugStepStatus.pending;
    if (previous == null ||
        previous.stepType != entry.stepType.name ||
        previous.endTime != null) {
      if (previous != null && previous.endTime == null) {
        // The session-start event has no terminal log of its own. A change
        // of phase ends it without claiming a successful network request.
        _steps.last = previous.copyWith(
          endTime: entry.timestamp,
          status: 'ended',
          data: previous.data,
        );
      }
      final step = DebugStep(
        id: '${_steps.length}',
        stepType: entry.stepType.name,
        description: entry.message,
        startTime: entry.timestamp,
        status: entry.status.name,
        endTime: terminal ? entry.timestamp : null,
        error: entry.error,
        data: entry.data,
      );
      _steps.add(step);
      _currentStep = step;
    } else {
      previous.logs.add(entry.message);
      final updated = previous.copyWith(
        status: entry.status.name,
        endTime: terminal ? entry.timestamp : null,
        error: entry.error,
        data: entry.data ?? previous.data,
      );
      _steps.last = updated;
      _currentStep = updated;
    }

    // Extract network trace if available
    if (entry.data != null && entry.data!.containsKey('url')) {
      _extractNetworkTrace(entry);
    }

    // Extract variables if available
    if (entry.data != null) {
      entry.data!.forEach((key, value) {
        _variables[key] = value;
      });
    }

    // Check for breakpoints in step-by-step or breakpoint mode
    if (_debugMode != DebugMode.continuous && _isRunning && !_isPaused) {
      if (_debugMode == DebugMode.stepByStep ||
          _hasBreakpointForStepType(entry.stepType)) {
        _isPaused = true;
      }
    }

    if (!_isDisposed) {
      notifyListeners();
    }
  }

  /// Extract network trace from log entry
  void _extractNetworkTrace(DebugLogEntry entry) {
    // This is a simplified implementation
    // In a real scenario, you would extract more detailed network information
    if (entry.data == null) return;

    final trace = NetworkTrace(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      method: entry.data!['method']?.toString() ?? 'GET',
      url: entry.data!['url']?.toString() ?? '',
      requestHeaders: {},
      requestTime: entry.timestamp,
      statusCode: entry.data!['statusCode'] as int?,
      responseHeaders: {},
      responseBody: entry.data!['response'],
      responseTime: entry.timestamp,
    );

    _networkTraces.add(trace);
  }

  /// Check if there's a breakpoint for the given step type
  bool _hasBreakpointForStepType(DebugStepType stepType) {
    return _breakpoints.any((bp) => bp.enabled && bp.stepType == stepType.name);
  }

  /// Add log entry manually
  void _addLog(
    String message,
    DebugStepType stepType,
    DebugStepStatus status, {
    Map<String, dynamic>? data,
    String? error,
  }) {
    final entry = DebugLogEntry(
      timestamp: DateTime.now(),
      message: message,
      stepType: stepType,
      status: status,
      data: data,
      error: error,
    );
    _handleLogEntry(entry);
  }

  /// Process debug result
  void _processDebugResult(DebugSessionResult result) {
    // The logs are already being handled by the stream subscription
    // Here we can do additional processing if needed
    if (kDebugMode) {
      AppLogger.instance.debug(
        'Debug session completed: ${result.isSuccessful ? "成功" : "失败"}',
      );
      AppLogger.instance.debug('Duration: ${result.duration.inSeconds}秒');
      AppLogger.instance.debug('Total logs: ${result.logs.length}');
    }
  }

  /// Get filtered logs based on current filter settings
  List<DebugLogEntry> _getFilteredLogs() {
    var filtered = _logs;

    // Apply text filter
    if (_logFilter.isNotEmpty) {
      filtered = filtered.where((log) {
        return log.message.toLowerCase().contains(_logFilter.toLowerCase()) ||
            (log.error?.toLowerCase().contains(_logFilter.toLowerCase()) ??
                false);
      }).toList();
    }

    // Apply step type filter
    if (_selectedStepType != null) {
      filtered = filtered.where((log) {
        return log.stepType == _selectedStepType;
      }).toList();
    }

    // Apply error-only filter
    if (_showOnlyErrors) {
      filtered = filtered.where((log) {
        return log.status == DebugStepStatus.failed || log.error != null;
      }).toList();
    }

    return filtered;
  }

  /// Format network trace for display
  String formatNetworkTrace(NetworkTrace trace) {
    final buffer = StringBuffer();

    // 请求信息
    buffer.writeln('=== 请求信息 ===');
    buffer.writeln('方法: ${trace.method}');
    buffer.writeln('URL: ${trace.url}');

    // User-Agent 详细信息
    final userAgent = trace.requestHeaders['User-Agent']?.toString();
    if (userAgent != null && userAgent.isNotEmpty) {
      buffer.writeln('\nUser-Agent: $userAgent');

      // 判断 UA 来源
      if (userAgent == const NetworkSettings().userAgent) {
        buffer.writeln('  └ 来源: 默认浏览器标识');
      } else if (UserAgentRotator.isMobileUserAgent(userAgent)) {
        buffer.writeln('  └ ⚠️ 警告: 移动端 UA,可能导致重定向到移动站点');
        buffer.writeln('  └ 建议: 移除自定义 UA 或使用桌面端 UA');
      } else if (userAgent == 'null') {
        buffer.writeln('  └ 来源: 已显式移除 UA');
      } else {
        buffer.writeln('  └ 来源: 自定义浏览器标识');
      }
    } else {
      buffer.writeln('\nUser-Agent: (未设置)');
    }

    // 重定向信息
    if (trace.redirects.isNotEmpty) {
      buffer.writeln('\n=== 重定向链 (${trace.redirects.length}次) ===');
      for (int i = 0; i < trace.redirects.length; i++) {
        final redirect = trace.redirects[i];
        buffer.writeln('第${i + 1}次重定向:');
        buffer.writeln('  [${redirect.statusCode}] ${redirect.from}');
        buffer.writeln('  └> ${redirect.to}');
      }
      buffer.writeln('\n⚠️ 注意: 重定向可能由移动端 UA 触发');
    } else {
      buffer.writeln('\n重定向: 无');
    }

    // 响应信息
    buffer.writeln('\n=== 响应信息 ===');
    buffer.writeln('状态码: ${trace.statusCode ?? "N/A"}');

    if (trace.duration != null) {
      final ms = trace.duration!.inMilliseconds;
      buffer.writeln('响应时间: ${ms}ms');

      // 性能提示
      if (ms > 5000) {
        buffer.writeln('  └ ⚠️ 响应时间较长,可能影响用户体验');
      } else if (ms > 2000) {
        buffer.writeln('  └ 响应时间一般');
      } else if (ms > 0) {
        buffer.writeln('  └ ✓ 响应时间良好');
      }
    }

    final contentLength = trace.responseBody?.toString().length ?? 0;
    buffer.writeln('内容大小: $contentLength 字符');

    // 错误信息
    if (trace.error != null) {
      buffer.writeln('\n=== 错误信息 ===');
      buffer.writeln('❌ ${trace.error}');
    }

    return buffer.toString();
  }

  @override
  void dispose() {
    _isDisposed = true;
    // 取消所有进行中的操作
    cancelAllOperations();
    _logSubscription?.cancel();
    super.dispose();
  }
}
