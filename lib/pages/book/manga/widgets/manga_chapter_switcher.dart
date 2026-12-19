import 'package:flutter/material.dart';

/// 漫画章节切换器
class MangaChapterSwitcher extends StatelessWidget {
  const MangaChapterSwitcher({
    required this.currentChapterIndex,
    required this.totalChapters,
    required this.onChapterChanged,
    super.key,
  });

  final int currentChapterIndex;
  final int totalChapters;
  final ValueChanged<int> onChapterChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _buildHandle(),
            const SizedBox(height: 8),
            _buildTitle(context),
            const Divider(),
            _buildSlider(context),
            const SizedBox(height: 16),
            _buildButtons(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHandle() {
    return Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: Colors.grey[300],
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _buildTitle(BuildContext context) {
    return Text('选择章节', style: Theme.of(context).textTheme.titleLarge);
  }

  Widget _buildSlider(BuildContext context) {
    return Column(
      children: <Widget>[
        LayoutBuilder(
          builder: (context, constraints) {
            final firstLabel = const Text('第 1 章');
            final currentLabel = Text('第 ${currentChapterIndex + 1} 章');
            final lastLabel = Text('第 $totalChapters 章');

            if (constraints.maxWidth < 260) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  currentLabel,
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      Expanded(child: firstLabel),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: lastLabel,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }

            return Row(
              children: <Widget>[
                Expanded(child: firstLabel),
                Expanded(
                  child: Align(
                    alignment: Alignment.center,
                    child: currentLabel,
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: lastLabel,
                  ),
                ),
              ],
            );
          },
        ),
        Slider(
          value: currentChapterIndex.toDouble(),
          min: 0,
          max: totalChapters > 0 ? (totalChapters - 1).toDouble() : 0,
          divisions: totalChapters > 1 ? totalChapters - 1 : null,
          label: '第 ${currentChapterIndex + 1} 章',
          semanticFormatterCallback: (value) => '第 ${value.round() + 1} 章',
          onChanged: totalChapters > 1
              ? (double value) {
                  onChapterChanged(value.round());
                }
              : null,
        ),
      ],
    );
  }

  Widget _buildButtons(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final previousButton = ElevatedButton.icon(
          onPressed: currentChapterIndex > 0
              ? () {
                  onChapterChanged(currentChapterIndex - 1);
                }
              : null,
          icon: const Icon(Icons.skip_previous),
          label: const Text('上一章'),
        );
        final nextButton = ElevatedButton.icon(
          onPressed: currentChapterIndex < totalChapters - 1
              ? () {
                  onChapterChanged(currentChapterIndex + 1);
                }
              : null,
          icon: const Icon(Icons.skip_next),
          label: const Text('下一章'),
        );

        if (constraints.maxWidth < 320 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              previousButton,
              const SizedBox(height: 8),
              nextButton,
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: <Widget>[previousButton, nextButton],
        );
      },
    );
  }
}
