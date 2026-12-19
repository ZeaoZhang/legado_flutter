import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 章节缓存列表项
class ChapterCacheItem extends StatelessWidget {
  final BookChapter chapter;
  final CacheInfo? cacheInfo;
  final bool isSelected;
  final bool isSelectMode;
  final VoidCallback? onTap;
  final VoidCallback? onCache;
  final VoidCallback? onClear;

  const ChapterCacheItem({
    super.key,
    required this.chapter,
    this.cacheInfo,
    this.isSelected = false,
    this.isSelectMode = false,
    this.onTap,
    this.onCache,
    this.onClear,
  });

  bool get isCached => cacheInfo != null;

  @override
  Widget build(BuildContext context) {
    final successColor = AppColorTokens.of(context).success;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: isSelectMode
          ? Checkbox(value: isSelected, onChanged: (_) => onTap?.call())
          : CircleAvatar(
              backgroundColor: isCached
                  ? successColor.withValues(alpha: 0.15)
                  : scheme.surfaceContainerHighest,
              child: Icon(
                isCached ? Icons.check : Icons.cloud_download_outlined,
                color: isCached ? successColor : scheme.onSurfaceVariant,
                size: 20,
              ),
            ),
      title: Text(chapter.title),
      subtitle: isCached
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('已缓存'),
                Text(cacheInfo!.formattedSize, style: Theme.of(context).textTheme.bodySmall),
              ],
            )
          : const Text('未缓存'),
      trailing: isSelectMode
          ? null
          : PopupMenuButton<String>(
              tooltip: '章节缓存操作',
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                switch (value) {
                  case 'cache':
                    onCache?.call();
                    break;
                  case 'clear':
                    onClear?.call();
                    break;
                }
              },
              itemBuilder: (context) => [
                if (!isCached)
                  const PopupMenuItem(
                    value: 'cache',
                    child: Row(
                      children: [
                        Icon(Icons.download),
                        SizedBox(width: 8),
                        Text('缓存'),
                      ],
                    ),
                  ),
                if (isCached)
                  const PopupMenuItem(
                    value: 'clear',
                    child: Row(
                      children: [
                        Icon(Icons.delete),
                        SizedBox(width: 8),
                        Text('清理'),
                      ],
                    ),
                  ),
              ],
            ),
      selected: isSelected,
      onTap: onTap,
    );
  }
}
