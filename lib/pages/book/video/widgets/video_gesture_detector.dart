import 'dart:async';
import 'package:flutter/material.dart';
import 'package:legado_ios/providers/video_player_provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

/// 视频手势检测器
///
/// 支持以下手势：
/// - 双击：播放/暂停切换
/// - 横向滑动：快进/快退（显示预览时间）
/// - 左侧纵向滑动：调节屏幕亮度
/// - 右侧纵向滑动：调节系统音量
class VideoGestureDetector extends StatefulWidget {
  /// 子组件（视频播放器）
  final Widget child;

  /// 视频播放器 Provider
  final VideoPlayerProvider provider;

  /// 单击回调
  final VoidCallback? onTap;
  final bool controlsVisible;

  const VideoGestureDetector({
    super.key,
    required this.child,
    required this.provider,
    this.onTap,
    this.controlsVisible = true,
  });

  @override
  State<VideoGestureDetector> createState() => _VideoGestureDetectorState();
}

class _VideoGestureDetectorState extends State<VideoGestureDetector> {
  // 手势状态
  /// 是否正在横向拖拽（快进/快退）
  bool _isHorizontalDragging = false;

  /// 是否正在纵向拖拽（亮度/音量）
  bool _isVerticalDragging = false;

  /// 横向拖拽起始 X 坐标
  double _dragStartX = 0;

  /// 纵向拖拽起始 Y 坐标
  double _dragStartY = 0;

  /// 拖拽起始时的播放位置
  Duration _seekStartPosition = Duration.zero;

  /// 预览的目标位置（用于横向拖拽时显示）
  Duration? _previewPosition;

  // 亮度和音量控制
  /// 屏幕亮度控制器
  final ScreenBrightness _screenBrightness = ScreenBrightness();

  /// 音量控制器
  final VolumeController _volumeController = VolumeController();

  /// 拖拽开始时的亮度值（0.0 - 1.0）
  double _dragStartBrightness = 0.5;

  /// 拖拽开始时的音量值（0.0 - 1.0）
  double _dragStartVolume = 0.5;

  // 显示的提示信息
  /// 提示文本
  String? _hintText;

  /// 提示图标
  IconData? _hintIcon;

  /// 提示定时器（用于自动隐藏）
  Timer? _hintTimer;

  @override
  void initState() {
    super.initState();
    // 初始化音量控制器监听器
    _volumeController.showSystemUI = false; // 不显示系统音量 UI
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    super.dispose();
  }

  /// 显示手势提示
  ///
  /// [icon] 提示图标
  /// [text] 提示文本
  /// 提示会在 800 毫秒后自动隐藏
  void _showHint(IconData icon, String text) {
    setState(() {
      _hintIcon = icon;
      _hintText = text;
    });

    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) {
        setState(() {
          _hintIcon = null;
          _hintText = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: widget.onTap != null,
      label: widget.controlsVisible ? '隐藏视频控制栏' : '显示视频控制栏',
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        // 单击回调
        onTap: widget.onTap,

        // 双击切换播放/暂停
        onDoubleTap: () {
          widget.provider.togglePlayPause();
          _showHint(
            widget.provider.isPlaying ? Icons.pause : Icons.play_arrow,
            widget.provider.isPlaying ? '暂停' : '播放',
          );
        },

        // 横向拖拽（快进/快退）
        onHorizontalDragStart: _onHorizontalDragStart,
        onHorizontalDragUpdate: _onHorizontalDragUpdate,
        onHorizontalDragEnd: _onHorizontalDragEnd,

        // 纵向拖拽（亮度/音量）
        onVerticalDragStart: _onVerticalDragStart,
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: _onVerticalDragEnd,

        child: Stack(
          children: [
            widget.child,

            // 手势提示层
            if (_hintText != null) _buildHintOverlay(),
          ],
        ),
      ),
    );
  }

  /// 构建手势提示覆盖层
  Widget _buildHintOverlay() {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_hintIcon != null) ...[
              Icon(_hintIcon, color: Colors.white, size: 32),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                _hintText!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== 横向拖拽（快进/快退）====================

  /// 横向拖拽开始
  void _onHorizontalDragStart(DragStartDetails details) {
    _isHorizontalDragging = true;
    _dragStartX = details.globalPosition.dx;
    _seekStartPosition = widget.provider.position;
    _previewPosition = _seekStartPosition;
  }

  /// 横向拖拽更新
  ///
  /// 计算快进/快退的时长，并显示预览位置
  /// 规则：每滑动屏幕宽度的 1/3，快进/快退 30 秒
  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_isHorizontalDragging) return;

    final dx = details.globalPosition.dx - _dragStartX;
    final screenWidth = MediaQuery.of(context).size.width;
    final duration = widget.provider.duration;

    // 每滑动屏幕宽度的 1/3，快进/快退 30 秒
    final seekDelta = Duration(seconds: (dx / (screenWidth / 3) * 30).round());
    final tempPosition = _seekStartPosition + seekDelta;
    // Duration 没有 clamp 方法，手动实现
    final Duration newPosition;
    if (tempPosition < Duration.zero) {
      newPosition = Duration.zero;
    } else if (tempPosition > duration) {
      newPosition = duration;
    } else {
      newPosition = tempPosition;
    }

    setState(() {
      _previewPosition = newPosition;
    });

    _showHint(
      dx > 0 ? Icons.fast_forward : Icons.fast_rewind,
      widget.provider.formatDuration(newPosition),
    );
  }

  /// 横向拖拽结束
  ///
  /// 根据最终滑动距离跳转到目标位置
  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!_isHorizontalDragging) return;

    if (_previewPosition != null) {
      widget.provider.seekTo(_previewPosition!);
    }

    _isHorizontalDragging = false;
    _previewPosition = null;
  }

  // ==================== 纵向拖拽（亮度/音量）====================

  /// 纵向拖拽开始
  void _onVerticalDragStart(DragStartDetails details) async {
    _isVerticalDragging = true;
    _dragStartY = details.globalPosition.dy;
    _dragStartX = details.globalPosition.dx;

    // 获取当前亮度和音量
    try {
      _dragStartBrightness = await _screenBrightness.application;
    } catch (e) {
      _dragStartBrightness = 0.5; // 默认值
    }

    try {
      _dragStartVolume = await _volumeController.getVolume();
    } catch (e) {
      _dragStartVolume = 0.5; // 默认值
    }
  }

  /// 纵向拖拽更新
  ///
  /// 左侧调节亮度，右侧调节音量
  /// 规则：每滑动屏幕高度，调整 100%
  void _onVerticalDragUpdate(DragUpdateDetails details) async {
    if (!_isVerticalDragging) return;

    final dy = _dragStartY - details.globalPosition.dy;
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;
    final isLeftSide = _dragStartX < screenWidth / 2;

    // 每滑动屏幕高度，调整 100%
    final deltaPercent = dy / screenHeight;

    if (isLeftSide) {
      // 左侧调节亮度
      final newBrightness = (_dragStartBrightness + deltaPercent).clamp(
        0.0,
        1.0,
      );
      try {
        await _screenBrightness.setApplicationScreenBrightness(newBrightness);
      } catch (e) {
        // 忽略错误（部分设备可能不支持）
      }
      final percent = (newBrightness * 100).round();
      _showHint(Icons.brightness_6, '亮度 $percent%');
    } else {
      // 右侧调节音量
      final newVolume = (_dragStartVolume + deltaPercent).clamp(0.0, 1.0);
      _volumeController.setVolume(newVolume);
      final percent = (newVolume * 100).round();
      _showHint(Icons.volume_up, '音量 $percent%');
    }
  }

  /// 纵向拖拽结束
  void _onVerticalDragEnd(DragEndDetails details) {
    _isVerticalDragging = false;
  }
}
