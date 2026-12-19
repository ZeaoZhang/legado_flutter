import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/video_player_provider.dart';

/// 视频进度条组件
///
/// 功能：
/// 1. Slider 可拖动进度条
/// 2. 拖动时显示预览位置
/// 3. 拖动结束后执行 seek 操作
/// 4. 显示当前时间和总时长
class VideoProgressBar extends StatefulWidget {
  const VideoProgressBar({super.key});

  @override
  State<VideoProgressBar> createState() => _VideoProgressBarState();
}

class _VideoProgressBarState extends State<VideoProgressBar> {
  @override
  Widget build(BuildContext context) {
    return Consumer<VideoPlayerProvider>(
      builder: (context, provider, child) {
        return VideoProgressBarView(
          progress: provider.progress,
          duration: provider.duration,
          position: provider.position,
          onSeek: provider.seekTo,
          formatDuration: provider.formatDuration,
        );
      },
    );
  }
}

class VideoProgressBarView extends StatefulWidget {
  const VideoProgressBarView({
    super.key,
    required this.progress,
    required this.duration,
    required this.position,
    required this.onSeek,
    this.formatDuration = formatVideoDuration,
  });

  final double progress;
  final Duration duration;
  final Duration position;
  final ValueChanged<Duration> onSeek;
  final String Function(Duration duration) formatDuration;

  @override
  State<VideoProgressBarView> createState() => _VideoProgressBarViewState();
}

class _VideoProgressBarViewState extends State<VideoProgressBarView> {
  bool _isDragging = false;
  double _dragValue = 0;

  @override
  Widget build(BuildContext context) {
    final progress = _isDragging ? _dragValue : widget.progress;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: Theme.of(context).colorScheme.primary,
              inactiveTrackColor: Colors.white30,
              thumbColor: Theme.of(context).colorScheme.primary,
            ),
            child: Slider(
              value: progress.clamp(0.0, 1.0),
              semanticFormatterCallback: (value) =>
                  '播放进度 ${widget.formatDuration(Duration(milliseconds: (widget.duration.inMilliseconds * value).round()))}',
              onChangeStart: (value) {
                setState(() {
                  _isDragging = true;
                  _dragValue = value;
                });
              },
              onChanged: (value) {
                setState(() {
                  _dragValue = value;
                });
              },
              onChangeEnd: (value) {
                final position = Duration(
                  milliseconds: (widget.duration.inMilliseconds * value)
                      .round(),
                );
                widget.onSeek(position);
                setState(() {
                  _isDragging = false;
                });
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final currentText = Text(
                  widget.formatDuration(
                    _isDragging
                        ? Duration(
                            milliseconds:
                                (widget.duration.inMilliseconds * progress)
                                    .round(),
                          )
                        : widget.position,
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                );
                final durationText = Text(
                  widget.formatDuration(widget.duration),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                );

                if (constraints.maxWidth <
                    220 * MediaQuery.textScalerOf(context).scale(12) / 12) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      currentText,
                      const SizedBox(height: 4),
                      durationText,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: currentText),
                    const SizedBox(width: 12),
                    durationText,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String formatVideoDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}
