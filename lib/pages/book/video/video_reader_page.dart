import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/video_player_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/pages/book/video/video_play_state.dart';
import 'package:legado_ios/pages/book/video/widgets/video_player_controls.dart';
import 'package:legado_ios/pages/book/video/widgets/video_progress_bar.dart';
import 'package:legado_ios/pages/book/video/widgets/video_chapter_list.dart';
import 'package:legado_ios/pages/book/video/widgets/video_gesture_detector.dart';
import 'package:legado_ios/pages/book/video/video_fullscreen_page.dart';

/// 视频阅读页面
///
/// 提供视频播放功能，包含：
/// - 视频播放区域（AspectRatio + VideoPlayer）
/// - 控制层（顶部栏 + 底部控制栏）
/// - 自动隐藏控制栏（3 秒后）
/// - 点击切换显示/隐藏
/// - 加载和缓冲指示器
/// - 应用生命周期监听（后台暂停）
class VideoReaderPage extends StatefulWidget {
  final Book book;

  const VideoReaderPage({super.key, required this.book});

  @override
  State<VideoReaderPage> createState() => _VideoReaderPageState();
}

class _VideoReaderPageState extends State<VideoReaderPage>
    with WidgetsBindingObserver {
  late VideoPlayerProvider _provider;
  bool _showControls = true;
  Timer? _hideControlsTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // 初始化 Provider
    _provider = VideoPlayerProvider(
      bookRepository: context.read<BookRepository>(),
      bookSourceRepository: context.read<BookSourceRepository>(),
      bookSourceService: context.read<BookSourceService>(),
      chapterRepository: context.read<ChapterRepository>(),
    );

    // 加载并播放
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _provider.loadAndPlay(widget.book.bookUrl, fallbackBook: widget.book);
    });

    // 启动控制栏自动隐藏
    _startHideControlsTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 应用切到后台时暂停播放
    if (state == AppLifecycleState.paused) {
      _provider.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    _provider.dispose();
    super.dispose();
  }

  /// 切换控制栏显示/隐藏
  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _startHideControlsTimer();
    }
  }

  /// 启动控制栏自动隐藏定时器（3 秒后隐藏）
  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _provider.isPlaying) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  /// 进入全屏模式
  ///
  /// [context] 上下文
  /// [provider] 视频播放器 Provider
  void _enterFullscreen(BuildContext context, VideoPlayerProvider provider) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => VideoFullscreenPage(provider: provider),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<VideoPlayerProvider>.value(
      value: _provider,
      child: Consumer<VideoPlayerProvider>(
        builder: (context, provider, child) {
          return Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                // 视频手势只覆盖播放区域，避免与控制按钮争抢事件。
                Positioned.fill(
                  child: VideoGestureDetector(
                    provider: provider,
                    onTap: _toggleControls,
                    controlsVisible: _showControls,
                    child: Center(child: _buildVideoPlayer(provider)),
                  ),
                ),

                // 控制层（条件显示）
                if (_showControls) ...[
                  _buildTopBar(context, provider),
                  _buildBottomControls(context, provider),
                ],

                // 加载指示器
                if (provider.playState == VideoPlayState.loading ||
                    provider.playState == VideoPlayState.buffering)
                  const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),

                // 错误提示
                if (provider.playState == VideoPlayState.error)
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
                          provider.errorMessage ?? '播放失败',
                          style: const TextStyle(color: Colors.white),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: () {
                            provider.loadAndPlay(
                              widget.book.bookUrl,
                              fallbackBook: widget.book,
                            );
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 构建视频播放器组件
  Widget _buildVideoPlayer(VideoPlayerProvider provider) {
    final controller = provider.controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }

    return AspectRatio(
      aspectRatio: controller.value.aspectRatio,
      child: VideoPlayer(controller),
    );
  }

  /// 构建顶部栏（标题、章节列表、全屏按钮）
  Widget _buildTopBar(BuildContext context, VideoPlayerProvider provider) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        color: Colors.black87,
        child: SafeArea(
          bottom: false,
          child: AppBar(
            primary: false,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            title: Text(
              provider.book?.name ?? '视频播放',
              style: const TextStyle(color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            iconTheme: const IconThemeData(color: Colors.white),
            actions: [
              // 章节列表按钮
              const VideoChapterListButton(),
              // 全屏按钮
              VideoFullscreenButton(
                onPressed: () => _enterFullscreen(context, provider),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建底部控制栏（播放控制、进度条、时间显示）
  Widget _buildBottomControls(
    BuildContext context,
    VideoPlayerProvider provider,
  ) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        color: Colors.black87,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 进度条
              const VideoProgressBar(),

              const SizedBox(height: 8),

              // 播放控件
              const VideoPlayerControls(),

              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class VideoFullscreenButton extends StatelessWidget {
  const VideoFullscreenButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.fullscreen),
      onPressed: onPressed,
      tooltip: '全屏',
    );
  }
}
