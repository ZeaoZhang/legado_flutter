import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/cache_info.dart';

/// 书籍缓存列表项
class BookCacheItem extends StatelessWidget {
  final Book book;
  final BookCacheInfo cacheInfo;
  final VoidCallback? onTap;
  final VoidCallback? onCache;
  final VoidCallback? onClear;
  final VoidCallback? onExport;

  const BookCacheItem({
    super.key,
    required this.book,
    required this.cacheInfo,
    this.onTap,
    this.onCache,
    this.onClear,
    this.onExport,
  });

  @override
  Widget build(BuildContext context) {
    final progress = cacheInfo.cacheProgress / 100;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final metadataStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              // 封面
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: CachedNetworkImage(
                  imageUrl: book.coverUrl ?? '',
                  width: 60,
                  height: 80,
                  fit: BoxFit.cover,
                  placeholder: (context, url) => Container(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(Icons.book, color: scheme.onSurfaceVariant),
                  ),
                  errorWidget: (context, url, error) => Container(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(Icons.book, color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // 信息
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.name,
                      style: Theme.of(context).textTheme.titleSmall,
                      softWrap: true,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.author,
                      style: metadataStyle,
                      softWrap: true,
                    ),
                    const SizedBox(height: 8),

                    // 进度条
                    LinearProgressIndicator(value: progress, minHeight: 6),
                    const SizedBox(height: 4),
                    Text(
                      '${cacheInfo.cachedChapterCount}/${cacheInfo.totalChapterCount}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),

                    // 大小信息
                    Text(
                      cacheInfo.formattedCacheSize,
                      style: metadataStyle,
                    ),
                  ],
                ),
              ),

              // 操作按钮
              PopupMenuButton<String>(
                tooltip: '书籍缓存操作',
                icon: const Icon(Icons.more_vert),
                onSelected: (value) {
                  switch (value) {
                    case 'cache':
                      onCache?.call();
                      break;
                    case 'clear':
                      onClear?.call();
                      break;
                    case 'export':
                      onExport?.call();
                      break;
                  }
                },
                itemBuilder: (context) => [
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
                  const PopupMenuItem(
                    value: 'export',
                    child: Row(
                      children: [
                        Icon(Icons.upload),
                        SizedBox(width: 8),
                        Text('导出'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
