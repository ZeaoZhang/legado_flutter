import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/audio_player_provider.dart';

/// 定时关闭对话框
class AudioTimerDialog extends StatelessWidget {
  const AudioTimerDialog({super.key});

  static const List<int> _timerOptions = [
    0, // 关闭定时器
    15,
    30,
    45,
    60,
    90,
    120,
  ];

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        final screenSize = MediaQuery.sizeOf(context);

        return AlertDialog(
          title: const Text('定时关闭'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 360,
              maxHeight: screenSize.height * 0.65,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 当前设置
                  if (provider.timerMinutes > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        '当前设置: ${provider.timerMinutes} 分钟后关闭',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),

                  // 定时选项
                  RadioGroup<int>(
                    groupValue: provider.timerMinutes,
                    onChanged: (value) {
                      if (value != null) {
                        provider.setTimer(value);
                        Navigator.of(context).pop();
                      }
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: _timerOptions
                          .map(
                            (minutes) => RadioListTile<int>(
                              value: minutes,
                              title: Text(
                                minutes == 0 ? '关闭定时器' : '$minutes 分钟后关闭',
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),

                  // 自定义时间
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.edit),
                    title: const Text('自定义时间'),
                    onTap: () {
                      Navigator.of(context).pop();
                      _showCustomTimerDialog(context, provider);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
          ],
        );
      },
    );
  }

  /// 显示自定义定时器对话框
  void _showCustomTimerDialog(
    BuildContext context,
    AudioPlayerProvider provider,
  ) {
    final controller = TextEditingController(
      text: provider.timerMinutes > 0 ? provider.timerMinutes.toString() : '',
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自定义定时关闭'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '分钟数',
            hintText: '请输入分钟数',
            suffixText: '分钟',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final minutes = int.tryParse(controller.text);
              if (minutes != null && minutes > 0) {
                provider.setTimer(minutes);
                Navigator.of(context).pop();
              } else {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('请输入有效的分钟数')));
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}

/// 定时器按钮
class AudioTimerButton extends StatelessWidget {
  const AudioTimerButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        final hasTimer = provider.timerMinutes > 0;

        return IconButton(
          icon: Badge(
            isLabelVisible: hasTimer,
            label: ExcludeSemantics(
              child: Text(provider.timerMinutes.toString()),
            ),
            child: Icon(
              hasTimer ? Icons.timer : Icons.timer_outlined,
              color: hasTimer ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          onPressed: () {
            showDialog(
              context: context,
              builder: (context) => ChangeNotifierProvider.value(
                value: provider,
                child: const AudioTimerDialog(),
              ),
            );
          },
          tooltip: hasTimer ? '${provider.timerMinutes}分钟后关闭' : '定时关闭',
        );
      },
    );
  }
}
