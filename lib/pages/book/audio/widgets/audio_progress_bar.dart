import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/audio_player_provider.dart';

/// 音频进度条组件
class AudioProgressBar extends StatelessWidget {
  const AudioProgressBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        return AudioProgressBarView(
          position: provider.position,
          duration: provider.duration,
          bufferedPosition: provider.bufferedPosition,
          onSeek: provider.seekTo,
          formatDuration: provider.formatDuration,
        );
      },
    );
  }
}

class AudioProgressBarView extends StatelessWidget {
  const AudioProgressBarView({
    super.key,
    required this.position,
    required this.duration,
    required this.bufferedPosition,
    required this.onSeek,
    this.formatDuration = formatAudioDuration,
  });

  final Duration position;
  final Duration duration;
  final Duration bufferedPosition;
  final ValueChanged<Duration> onSeek;
  final String Function(Duration duration) formatDuration;

  @override
  Widget build(BuildContext context) {
    final max = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final currentValue = position.inMilliseconds
        .clamp(0, max.toInt())
        .toDouble();
    final bufferedValue = bufferedPosition.inMilliseconds
        .clamp(0, max.toInt())
        .toDouble();

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4.0,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8.0),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16.0),
          ),
          child: Slider(
            value: currentValue,
            max: max,
            semanticFormatterCallback: (value) =>
                '播放进度 ${formatDuration(Duration(milliseconds: value.toInt()))}',
            onChanged: (value) {
              onSeek(Duration(milliseconds: value.toInt()));
            },
            secondaryTrackValue: bufferedValue,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  formatDuration(position),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  formatDuration(duration),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String formatAudioDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}
