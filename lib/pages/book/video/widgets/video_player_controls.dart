import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/video_player_provider.dart';

/// 视频播放控制按钮组
///
/// 提供播放控制功能：
/// - 上一章：切换到上一个视频
/// - 快退 15 秒：向后跳转 15 秒
/// - 播放/暂停：切换播放状态
/// - 快进 15 秒：向前跳转 15 秒
/// - 下一章：切换到下一个视频
///
/// 按钮在无法操作时会自动禁用（如：无上一章/下一章时）
class VideoPlayerControls extends StatelessWidget {
  const VideoPlayerControls({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<VideoPlayerProvider>(
      builder: (context, provider, child) {
        return VideoPlayerControlsView(
          isPlaying: provider.isPlaying,
          canPlayPrevious: provider.canPlayPrevious,
          canPlayNext: provider.canPlayNext,
          onPrevious: provider.playPrevious,
          onRewind: provider.rewind,
          onTogglePlayPause: provider.togglePlayPause,
          onFastForward: provider.fastForward,
          onNext: provider.playNext,
        );
      },
    );
  }
}

class VideoPlayerControlsView extends StatelessWidget {
  const VideoPlayerControlsView({
    super.key,
    required this.isPlaying,
    required this.canPlayPrevious,
    required this.canPlayNext,
    required this.onPrevious,
    required this.onRewind,
    required this.onTogglePlayPause,
    required this.onFastForward,
    required this.onNext,
  });

  final bool isPlaying;
  final bool canPlayPrevious;
  final bool canPlayNext;
  final VoidCallback onPrevious;
  final VoidCallback onRewind;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onFastForward;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.skip_previous, size: 32),
            color: Colors.white,
            onPressed: canPlayPrevious ? onPrevious : null,
            disabledColor: Colors.white.withValues(alpha: 0.5),
            tooltip: '上一章',
          ),
          IconButton(
            icon: const Icon(Icons.fast_rewind, color: Colors.white, size: 32),
            onPressed: onRewind,
            tooltip: '快退 15 秒',
          ),
          IconButton(
            icon: Icon(
              isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
              color: Colors.white,
              size: 56,
            ),
            onPressed: onTogglePlayPause,
            tooltip: isPlaying ? '暂停' : '播放',
          ),
          IconButton(
            icon: const Icon(Icons.fast_forward, color: Colors.white, size: 32),
            onPressed: onFastForward,
            tooltip: '快进 15 秒',
          ),
          IconButton(
            icon: const Icon(Icons.skip_next, size: 32),
            color: Colors.white,
            onPressed: canPlayNext ? onNext : null,
            disabledColor: Colors.white.withValues(alpha: 0.5),
            tooltip: '下一章',
          ),
        ],
      ),
    );
  }
}
