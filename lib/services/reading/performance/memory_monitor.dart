import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

/// 内存监控器
///
/// 监控应用内存使用情况
class MemoryMonitor {
  /// 构造函数
  MemoryMonitor({
    this.sampleInterval = const Duration(seconds: 5),
    this.memoryThresholdMB = 150,
  });

  /// 采样间隔（默认5秒）
  final Duration sampleInterval;

  /// 内存阈值（MB）（超过此值会报警）
  final int memoryThresholdMB;

  /// 是否正在监控
  bool _isMonitoring = false;
  bool get isMonitoring => _isMonitoring;

  /// 定时器
  Timer? _timer;

  /// 当前内存使用（MB）
  double _currentMemoryMB = 0.0;
  double get currentMemoryMB => _currentMemoryMB;

  /// 峰值内存使用（MB）
  double _peakMemoryMB = 0.0;
  double get peakMemoryMB => _peakMemoryMB;

  /// 平均内存使用（MB）
  double _averageMemoryMB = 0.0;
  double get averageMemoryMB => _averageMemoryMB;

  /// 内存使用历史（最近20次）
  final List<double> _memoryHistory = <double>[];

  /// 内存警告回调
  ValueChanged<String>? onMemoryWarning;

  /// 开始监控
  void startMonitoring() {
    if (_isMonitoring) return;

    _isMonitoring = true;

    // 启动定时器
    _timer = Timer.periodic(sampleInterval, (_) {
      _sampleMemory();
    });

    // 立即采样一次
    _sampleMemory();

    AppLogger.instance.debug('内存监控: 已启动');
  }

  /// 停止监控
  void stopMonitoring() {
    if (!_isMonitoring) return;

    _isMonitoring = false;

    _timer?.cancel();
    _timer = null;

    AppLogger.instance.debug('内存监控: 已停止');
  }

  /// 采样内存使用情况
  void _sampleMemory() {
    if (!_isMonitoring) return;

    try {
      // 获取当前进程的常驻内存大小（字节）
      final int rssBytes = ProcessInfo.currentRss;

      // 转换为 MB
      _currentMemoryMB = rssBytes / (1024 * 1024);

      // 更新峰值
      if (_currentMemoryMB > _peakMemoryMB) {
        _peakMemoryMB = _currentMemoryMB;
      }

      // 更新历史记录
      _memoryHistory.add(_currentMemoryMB);
      if (_memoryHistory.length > 20) {
        _memoryHistory.removeAt(0);
      }

      // 计算平均值
      if (_memoryHistory.isNotEmpty) {
        final double sum = _memoryHistory.reduce((double a, double b) => a + b);
        _averageMemoryMB = sum / _memoryHistory.length;
      }

      // 检查内存警告
      if (_currentMemoryMB > memoryThresholdMB) {
        final String warning =
            '内存使用过高: ${_currentMemoryMB.toStringAsFixed(1)} MB > $memoryThresholdMB MB';
        AppLogger.instance.debug('⚠️ 内存警告: $warning');
        onMemoryWarning?.call(warning);
      }

      AppLogger.instance.debug(
        '内存采样: ${_currentMemoryMB.toStringAsFixed(1)} MB '
        '(峰值: ${_peakMemoryMB.toStringAsFixed(1)} MB, '
        '平均: ${_averageMemoryMB.toStringAsFixed(1)} MB)',
      );
    } catch (e) {
      AppLogger.instance.debug('内存采样失败: $e');
    }
  }

  /// 获取统计信息
  ///
  /// 返回: Map 包含内存统计数据
  Map<String, dynamic> getStats() {
    return <String, dynamic>{
      'isMonitoring': _isMonitoring,
      'currentMemoryMB': _currentMemoryMB.toStringAsFixed(1),
      'peakMemoryMB': _peakMemoryMB.toStringAsFixed(1),
      'averageMemoryMB': _averageMemoryMB.toStringAsFixed(1),
      'memoryThresholdMB': memoryThresholdMB,
      'samples': _memoryHistory.length,
    };
  }

  /// 打印统计信息
  void printStats() {
    final Map<String, dynamic> stats = getStats();
    AppLogger.instance.debug('===== 内存使用统计 =====');
    AppLogger.instance.debug('监控状态: ${stats['isMonitoring'] ? '运行中' : '已停止'}');
    AppLogger.instance.debug('当前内存: ${stats['currentMemoryMB']} MB');
    AppLogger.instance.debug('峰值内存: ${stats['peakMemoryMB']} MB');
    AppLogger.instance.debug('平均内存: ${stats['averageMemoryMB']} MB');
    AppLogger.instance.debug('内存阈值: ${stats['memoryThresholdMB']} MB');
    AppLogger.instance.debug('采样次数: ${stats['samples']}');
    AppLogger.instance.debug('=======================');
  }

  /// 重置统计数据
  void reset() {
    _currentMemoryMB = 0.0;
    _peakMemoryMB = 0.0;
    _averageMemoryMB = 0.0;
    _memoryHistory.clear();

    AppLogger.instance.debug('内存监控: 重置统计数据');
  }

  /// 释放资源
  void dispose() {
    stopMonitoring();
  }
}
