import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/audio_player_provider.dart';

/// 播放速度选择器
class AudioSpeedSelector extends StatelessWidget {
  const AudioSpeedSelector({super.key});

  static const List<double> _speedOptions = [
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
    2.5,
    3.0,
  ];

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        final speedLabel =
            '${provider.playbackSpeed.toStringAsFixed(provider.playbackSpeed == provider.playbackSpeed.toInt() ? 0 : 2)}x';
        return PopupMenuButton<double>(
          tooltip: '播放速度 $speedLabel',
          initialValue: provider.playbackSpeed,
          onSelected: (speed) => provider.setSpeed(speed),
          itemBuilder: (context) => _speedOptions
              .map(
                (speed) => PopupMenuItem<double>(
                  value: speed,
                  child: Row(
                    children: [
                      if (speed == provider.playbackSpeed)
                        const Icon(Icons.check, size: 20)
                      else
                        const SizedBox(width: 20),
                      const SizedBox(width: 8),
                      Text('${speed}x'),
                    ],
                  ),
                ),
              )
              .toList(),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).colorScheme.outline),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Text(
                    speedLabel,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_drop_down, size: 20),
              ],
            ),
          ),
        );
      },
    );
  }
}
