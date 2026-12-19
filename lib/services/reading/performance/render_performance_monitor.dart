import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 渲染性能监控器
///
/// 监控 FPS、帧时间等渲染性能指标
/// 参考 Android 版本的性能监控实现
class RenderPerformanceMonitor {
  /// 构造函数
  RenderPerformanceMonitor({
    this.sampleDuration = const Duration(seconds: 1),
    this.fpsThreshold = 55,
  });

  /// 采样周期（默认1秒）
  final Duration sampleDuration;

  /// FPS 阈值（低于此值会报警）
  final int fpsThreshold;

  /// 是否正在监控
  bool _isMonitoring = false;
  bool get isMonitoring => _isMonitoring;

  /// 定时器
  Timer? _timer;

  /// 帧计数器
  int _frameCount = 0;

  /// 当前 FPS
  double _currentFps = 60.0;
  double get currentFps => _currentFps;

  /// 平均 FPS
  double _averageFps = 60.0;
  double get averageFps => _averageFps;

  /// 最低 FPS
  double _minFps = 60.0;
  double get minFps => _minFps;

  /// 最高 FPS
  double _maxFps = 60.0;
  double get maxFps => _maxFps;

  /// FPS 历史记录（最近 10 次）
  final List<double> _fpsHistory = <double>[];

  /// 帧时间（毫秒）
  final List<double> _frameTimeHistory = <double>[];

  /// 上一次帧时间戳
  Duration? _lastFrameTimestamp;

  /// 性能警告回调
  ValueChanged<String>? onPerformanceWarning;

  /// 开始监控
  void startMonitoring() {
    if (_isMonitoring) return;

    _isMonitoring = true;
    _frameCount = 0;
    _lastFrameTimestamp = null;

    // 注册帧回调（使用 postFrameCallback 循环调用）
    _scheduleNextFrame();

    // 启动定时器（每秒统计一次）
    _timer = Timer.periodic(sampleDuration, (_) {
      _calculateFps();
    });

    AppLogger.instance.debug('渲染性能监控: 已启动');
  }

  /// 调度下一帧回调
  void _scheduleNextFrame() {
    if (!_isMonitoring) return;

    SchedulerBinding.instance.scheduleFrameCallback((Duration timestamp) {
      _onFrame(timestamp);
      _scheduleNextFrame(); // 继续调度下一帧
    });
  }

  /// 停止监控
  void stopMonitoring() {
    if (!_isMonitoring) return;

    _isMonitoring = false;

    // 取消定时器
    _timer?.cancel();
    _timer = null;

    AppLogger.instance.debug('渲染性能监控: 已停止');
  }

  /// 帧回调
  void _onFrame(Duration timestamp) {
    if (!_isMonitoring) return;

    _frameCount++;

    // 计算帧时间
    if (_lastFrameTimestamp != null) {
      final double frameTime =
          (timestamp - _lastFrameTimestamp!).inMicroseconds / 1000.0;

      _frameTimeHistory.add(frameTime);

      // 只保留最近100帧
      if (_frameTimeHistory.length > 100) {
        _frameTimeHistory.removeAt(0);
      }
    }

    _lastFrameTimestamp = timestamp;
  }

  /// 计算 FPS
  void _calculateFps() {
    if (_frameCount == 0) {
      _currentFps = 0.0;
      return;
    }

    // 计算当前 FPS
    _currentFps = _frameCount / sampleDuration.inSeconds.toDouble();

    // 更新历史记录
    _fpsHistory.add(_currentFps);
    if (_fpsHistory.length > 10) {
      _fpsHistory.removeAt(0);
    }

    // 更新统计数据
    _updateStats();

    // 检查性能警告
    if (_currentFps < fpsThreshold) {
      final String warning =
          'FPS 过低: ${_currentFps.toStringAsFixed(1)} < $fpsThreshold';
      AppLogger.instance.debug('⚠️ 性能警告: $warning');
      onPerformanceWarning?.call(warning);
    }

    // 重置帧计数
    _frameCount = 0;
  }

  /// 更新统计数据
  void _updateStats() {
    if (_fpsHistory.isEmpty) return;

    // 计算平均 FPS
    final double sum = _fpsHistory.reduce((double a, double b) => a + b);
    _averageFps = sum / _fpsHistory.length;

    // 计算最小和最大 FPS
    _minFps = _fpsHistory.reduce((double a, double b) => a < b ? a : b);
    _maxFps = _fpsHistory.reduce((double a, double b) => a > b ? a : b);
  }

  /// 获取平均帧时间（毫秒）
  double getAverageFrameTime() {
    if (_frameTimeHistory.isEmpty) return 0.0;

    final double sum = _frameTimeHistory.reduce((double a, double b) => a + b);
    return sum / _frameTimeHistory.length;
  }

  /// 获取最大帧时间（毫秒）
  double getMaxFrameTime() {
    if (_frameTimeHistory.isEmpty) return 0.0;

    return _frameTimeHistory.reduce((double a, double b) => a > b ? a : b);
  }

  /// 获取统计信息
  ///
  /// 返回: Map 包含性能统计数据
  Map<String, dynamic> getStats() {
    return <String, dynamic>{
      'isMonitoring': _isMonitoring,
      'currentFps': _currentFps.toStringAsFixed(1),
      'averageFps': _averageFps.toStringAsFixed(1),
      'minFps': _minFps.toStringAsFixed(1),
      'maxFps': _maxFps.toStringAsFixed(1),
      'averageFrameTime': '${getAverageFrameTime().toStringAsFixed(2)} ms',
      'maxFrameTime': '${getMaxFrameTime().toStringAsFixed(2)} ms',
      'fpsThreshold': fpsThreshold,
    };
  }

  /// 打印统计信息
  void printStats() {
    final Map<String, dynamic> stats = getStats();
    AppLogger.instance.debug('===== 渲染性能统计 =====');
    AppLogger.instance.debug('监控状态: ${stats['isMonitoring'] ? '运行中' : '已停止'}');
    AppLogger.instance.debug('当前 FPS: ${stats['currentFps']}');
    AppLogger.instance.debug('平均 FPS: ${stats['averageFps']}');
    AppLogger.instance.debug('最低 FPS: ${stats['minFps']}');
    AppLogger.instance.debug('最高 FPS: ${stats['maxFps']}');
    AppLogger.instance.debug('平均帧时间: ${stats['averageFrameTime']}');
    AppLogger.instance.debug('最大帧时间: ${stats['maxFrameTime']}');
    AppLogger.instance.debug('FPS 阈值: ${stats['fpsThreshold']}');
    AppLogger.instance.debug('=======================');
  }

  /// 重置统计数据
  void reset() {
    _frameCount = 0;
    _currentFps = 60.0;
    _averageFps = 60.0;
    _minFps = 60.0;
    _maxFps = 60.0;
    _fpsHistory.clear();
    _frameTimeHistory.clear();
    _lastFrameTimestamp = null;

    AppLogger.instance.debug('渲染性能监控: 重置统计数据');
  }

  /// 释放资源
  void dispose() {
    stopMonitoring();
  }
}
