import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/video_player_provider.dart';

/// 章节列表按钮
class VideoChapterListButton extends StatelessWidget {
  const VideoChapterListButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.list, color: Colors.white),
      onPressed: () => _showChapterList(context),
      tooltip: '章节列表',
    );
  }

  void _showChapterList(BuildContext context) {
    final provider = context.read<VideoPlayerProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ChangeNotifierProvider.value(
        value: provider,
        child: const VideoChapterListSheet(),
      ),
    );
  }
}

/// 章节列表底部弹窗
class VideoChapterListSheet extends StatelessWidget {
  const VideoChapterListSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<VideoPlayerProvider>(
      builder: (context, provider, child) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Column(
                children: [
                  // 拖拽指示器
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),

                  // 标题
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final counterText = Text(
                          '${provider.currentChapterIndex + 1}/${provider.chapters.length}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                        );

                        if (constraints.maxWidth < 260) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '章节列表',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              counterText,
                            ],
                          );
                        }

                        return Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '章节列表',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(child: counterText),
                          ],
                        );
                      },
                    ),
                  ),

                  // 章节列表
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: provider.chapters.length,
                      itemBuilder: (context, index) {
                        final chapter = provider.chapters[index];
                        final isCurrent = index == provider.currentChapterIndex;

                        return ListTile(
                          selected: isCurrent,
                          title: Text(
                            chapter.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                              fontWeight: isCurrent ? FontWeight.bold : null,
                            ),
                          ),
                          trailing: isCurrent
                              ? const Icon(Icons.play_arrow)
                              : null,
                          onTap: () {
                            Navigator.pop(context);
                            provider.playChapter(index);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
