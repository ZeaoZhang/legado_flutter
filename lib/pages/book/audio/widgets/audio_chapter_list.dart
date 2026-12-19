import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/providers/audio_player_provider.dart';

/// 音频章节列表对话框
class AudioChapterListDialog extends StatefulWidget {
  const AudioChapterListDialog({super.key});

  @override
  State<AudioChapterListDialog> createState() => _AudioChapterListDialogState();
}

class _AudioChapterListDialogState extends State<AudioChapterListDialog> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    // 滚动到当前章节
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<AudioPlayerProvider>();
      if (provider.currentChapterIndex > 0) {
        final position = provider.currentChapterIndex * 56.0; // ListTile 高度约56
        _scrollController.animateTo(
          position,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        final screenSize = MediaQuery.sizeOf(context);

        return Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: screenSize.height * 0.8,
            ),
            child: Column(
              children: [
                // 标题栏
                AppBar(
                  title: const Text('章节列表'),
                  automaticallyImplyLeading: false,
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: '关闭章节列表',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),

                // 章节列表
                Expanded(
                  child: provider.chapters.isEmpty
                      ? const Center(child: Text('暂无章节'))
                      : ListView.builder(
                          controller: _scrollController,
                          itemCount: provider.chapters.length,
                          itemBuilder: (context, index) {
                            final chapter = provider.chapters[index];
                            final isCurrent =
                                index == provider.currentChapterIndex;

                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: isCurrent
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(
                                        context,
                                      ).colorScheme.surfaceContainerHighest,
                                foregroundColor: isCurrent
                                    ? Theme.of(context).colorScheme.onPrimary
                                    : Theme.of(context).colorScheme.onSurface,
                                child: Text('${index + 1}'),
                              ),
                              title: Text(
                                chapter.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isCurrent
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  fontWeight: isCurrent
                                      ? FontWeight.bold
                                      : null,
                                ),
                              ),
                              trailing: isCurrent
                                  ? Icon(
                                      Icons.volume_up,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    )
                                  : null,
                              selected: isCurrent,
                              onTap: () {
                                provider.playChapter(index);
                                Navigator.of(context).pop();
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 章节列表按钮
class AudioChapterListButton extends StatelessWidget {
  const AudioChapterListButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioPlayerProvider>(
      builder: (context, provider, child) {
        return IconButton(
          icon: const Icon(Icons.list),
          onPressed: () {
            showDialog(
              context: context,
              builder: (context) => ChangeNotifierProvider.value(
                value: provider,
                child: const AudioChapterListDialog(),
              ),
            );
          },
          tooltip: '章节列表',
        );
      },
    );
  }
}
