import 'package:flutter/foundation.dart';
import 'dart:async';

/// 自动滚动状态
enum AutoScrollState {
  /// 未启动
  stopped,

  /// 运行中
  running,

  /// 已暂停
  paused,
}

/// 自动滚动服务
///
/// 管理自动翻页和自动滚动功能
class AutoScrollService extends ChangeNotifier {
  /// 当前状态
  AutoScrollState _state = AutoScrollState.stopped;
  AutoScrollState get state => _state;

  /// 滚动速度（秒/页）
  double _speed = 5.0;
  double get speed => _speed;

  /// 暂停时长（秒）
  double _pauseDuration = 1.0;

  /// 是否在章节末尾自动进入下一章
  bool _autoNextChapter = true;
  bool get autoNextChapter => _autoNextChapter;

  /// 定时器
  Timer? _timer;

  /// 已经过的时间（秒）
  double _elapsedTime = 0.0;

  /// 翻页回调
  VoidCallback? _onNextPage;

  /// 下一章回调
  VoidCallback? _onNextChapter;

  /// 是否正在运行
  bool get isRunning => _state == AutoScrollState.running;

  /// 是否已暂停
  bool get isPaused => _state == AutoScrollState.paused;

  /// 是否已停止
  bool get isStopped => _state == AutoScrollState.stopped;

  /// 当前进度（0.0 - 1.0）
  double get progress {
    if (_speed == 0) return 0.0;
    return (_elapsedTime / _speed).clamp(0.0, 1.0);
  }

  /// 剩余时间（秒）
  double get remainingTime {
    return (_speed - _elapsedTime).clamp(0.0, _speed);
  }

  /// 配置滚动参数
  void configure({
    double? speed,
    double? pauseDuration,
    bool? autoNextChapter,
  }) {
    if (speed != null) _speed = speed.clamp(0.5, 60.0);
    if (pauseDuration != null) _pauseDuration = pauseDuration.clamp(0.0, 10.0);
    if (autoNextChapter != null) _autoNextChapter = autoNextChapter;
    notifyListeners();
  }

  /// 设置回调函数
  void setCallbacks({VoidCallback? onNextPage, VoidCallback? onNextChapter}) {
    _onNextPage = onNextPage;
    _onNextChapter = onNextChapter;
  }

  /// 启动自动滚动
  void start() {
    if (_state == AutoScrollState.running) return;

    _state = AutoScrollState.running;
    _elapsedTime = 0.0;
    _startTimer();
    notifyListeners();
  }

  /// 暂停自动滚动
  void pause() {
    if (_state != AutoScrollState.running) return;

    _state = AutoScrollState.paused;
    _stopTimer();
    notifyListeners();
  }

  /// 恢复自动滚动
  void resume() {
    if (_state != AutoScrollState.paused) return;

    _state = AutoScrollState.running;
    _startTimer();
    notifyListeners();
  }

  /// 停止自动滚动
  void stop() {
    _state = AutoScrollState.stopped;
    _elapsedTime = 0.0;
    _stopTimer();
    notifyListeners();
  }

  /// 切换运行/暂停状态
  void toggle() {
    if (_state == AutoScrollState.running) {
      pause();
    } else if (_state == AutoScrollState.paused) {
      resume();
    } else {
      start();
    }
  }

  /// 重置计时器（翻页后调用）
  void resetTimer() {
    _elapsedTime = 0.0;
    notifyListeners();
  }

  /// 启动定时器
  void _startTimer() {
    _stopTimer();

    // 每100ms更新一次
    _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      _elapsedTime += 0.1;

      // 检查是否需要翻页
      if (_elapsedTime >= _speed) {
        _triggerNextPage();
      }

      notifyListeners();
    });
  }

  /// 停止定时器
  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  /// 触发翻页
  void _triggerNextPage() {
    _elapsedTime = 0.0;

    // 调用翻页回调
    _onNextPage?.call();

    // 如果需要暂停，则暂停一段时间后继续
    if (_pauseDuration > 0) {
      pause();
      Future.delayed(
        Duration(milliseconds: (_pauseDuration * 1000).toInt()),
        () {
          if (_state == AutoScrollState.paused) {
            resume();
          }
        },
      );
    }
  }

  /// 触发下一章
  void triggerNextChapter() {
    if (_autoNextChapter) {
      _onNextChapter?.call();
      resetTimer();
    } else {
      stop();
    }
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }
}
