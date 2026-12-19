import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import 'package:legado_ios/providers/video_player_provider.dart';
import 'package:legado_ios/pages/book/video/video_play_state.dart';
import 'package:legado_ios/pages/book/video/widgets/video_player_controls.dart';
import 'package:legado_ios/pages/book/video/widgets/video_progress_bar.dart';
import 'package:legado_ios/pages/book/video/widgets/video_gesture_detector.dart';

/// 全屏视频播放页面
///
/// 提供沉浸式全屏播放体验，包括：
/// - 跟随设备当前方向和系统 UI 设置
/// - 完整的播放控制（播放/暂停、进度条、时间显示）
/// - 自动隐藏控制栏（3 秒后）
class VideoFullscreenPage extends StatefulWidget {
  /// 视频播放器 Provider（从外部传入，避免重新创建）
  final VideoPlayerProvider provider;

  const VideoFullscreenPage({super.key, required this.provider});

  @override
  State<VideoFullscreenPage> createState() => _VideoFullscreenPageState();
}

class _VideoFullscreenPageState extends State<VideoFullscreenPage> {
  /// 控制栏是否显示
  bool _showControls = true;

  /// 控制栏自动隐藏定时器
  Timer? _hideControlsTimer;

  @override
  void initState() {
    super.initState();

    // 全屏只改变播放器布局，不修改应用的全局方向或系统栏策略。
    // 启动控制栏自动隐藏定时器
    _startHideControlsTimer();
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    super.dispose();
  }

  /// 切换控制栏显示/隐藏
  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });

    // 如果显示控制栏，启动自动隐藏定时器
    if (_showControls) {
      _startHideControlsTimer();
    }
  }

  /// 启动控制栏自动隐藏定时器（3 秒后隐藏）
  ///
  /// 注意：仅在播放中才自动隐藏，暂停时不隐藏
  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.provider.isPlaying) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // 使用 value provider 避免重新创建 Provider 实例
    return ChangeNotifierProvider<VideoPlayerProvider>.value(
      value: widget.provider,
      child: Consumer<VideoPlayerProvider>(
        builder: (context, provider, child) => Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              // 视频手势只覆盖播放区域，避免与控制按钮争抢事件。
              Positioned.fill(
                child: VideoGestureDetector(
                  provider: provider,
                  onTap: _toggleControls,
                  controlsVisible: _showControls,
                  child: Center(child: _buildVideoPlayer()),
                ),
              ),

              // 控制层（条件显示）
              if (_showControls) ...[_buildTopBar(), _buildBottomControls()],

              // 加载指示器
              if (widget.provider.playState == VideoPlayState.loading ||
                  widget.provider.playState == VideoPlayState.buffering)
                const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),

              // 错误提示
              if (widget.provider.playState == VideoPlayState.error)
                Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: Colors.white,
                        size: 48,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.provider.errorMessage ?? '播放失败',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建视频播放器组件
  Widget _buildVideoPlayer() {
    final controller = widget.provider.controller;

    // 检查播放器是否已初始化
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }

    return AspectRatio(
      aspectRatio: controller.value.aspectRatio,
      child: VideoPlayer(controller),
    );
  }

  /// 构建顶部栏（标题、退出全屏按钮）
  Widget _buildTopBar() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.all(16),
        color: Colors.black87,
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              VideoFullscreenExitButton(
                onPressed: () => Navigator.pop(context),
              ),
              const SizedBox(width: 8),

              // 章节标题
              Expanded(
                child: Text(
                  widget.provider.currentChapter?.title ?? '视频播放',
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建底部控制栏（进度条、播放控制）
  Widget _buildBottomControls() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.all(16),
        color: Colors.black87,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              // 进度条
              VideoProgressBar(),
              SizedBox(height: 8),

              // 播放控件
              VideoPlayerControls(),
            ],
          ),
        ),
      ),
    );
  }
}

class VideoFullscreenExitButton extends StatelessWidget {
  const VideoFullscreenExitButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.fullscreen_exit, color: Colors.white, size: 28),
      onPressed: onPressed,
      tooltip: '退出全屏',
    );
  }
}
