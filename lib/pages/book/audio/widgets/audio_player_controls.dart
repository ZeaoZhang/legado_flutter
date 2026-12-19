import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/audio_player_provider.dart';
import 'package:legado_ios/pages/book/audio/audio_play_state.dart';

/// 音频播放控制组件
class AudioPlayerControls extends StatelessWidget {
  const AudioPlayerControls({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        return AudioPlayerControlsView(
          playState: provider.playState,
          isPlaying: provider.isPlaying,
          canPlayPrevious: provider.canPlayPrevious,
          canPlayNext: provider.canPlayNext,
          onPrevious: provider.playPrevious,
          onTogglePlayPause: provider.togglePlayPause,
          onNext: provider.playNext,
        );
      },
    );
  }
}

class AudioPlayerControlsView extends StatelessWidget {
  const AudioPlayerControlsView({
    super.key,
    required this.playState,
    required this.isPlaying,
    required this.canPlayPrevious,
    required this.canPlayNext,
    required this.onPrevious,
    required this.onTogglePlayPause,
    required this.onNext,
  });

  final AudioPlayState playState;
  final bool isPlaying;
  final bool canPlayPrevious;
  final bool canPlayNext;
  final VoidCallback onPrevious;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onNext;

  /// 构建播放/暂停按钮
  Widget _buildPlayPauseButton(BuildContext context) {
    Widget icon;

    switch (playState) {
      case AudioPlayState.loading:
      case AudioPlayState.buffering:
        icon = const SizedBox(
          width: 48,
          height: 48,
          child: CircularProgressIndicator(),
        );
        break;
      case AudioPlayState.playing:
        icon = const Icon(Icons.pause_circle_filled, size: 64);
        break;
      case AudioPlayState.paused:
      case AudioPlayState.stop:
      case AudioPlayState.error:
        icon = const Icon(Icons.play_circle_filled, size: 64);
        break;
    }

    final isBusy =
        playState == AudioPlayState.loading ||
        playState == AudioPlayState.buffering;

    return IconButton(
      icon: icon,
      onPressed: isBusy ? null : onTogglePlayPause,
      tooltip: isPlaying ? '暂停' : '播放',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.skip_previous, size: 36),
            onPressed: canPlayPrevious ? onPrevious : null,
            tooltip: '上一章',
          ),
          _buildPlayPauseButton(context),
          IconButton(
            icon: const Icon(Icons.skip_next, size: 36),
            onPressed: canPlayNext ? onNext : null,
            tooltip: '下一章',
          ),
        ],
      ),
    );
  }
}
