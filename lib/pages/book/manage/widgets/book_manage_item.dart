import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';

/// 书架管理列表项
/// 支持复选框、封面、书籍信息显示
class BookManageItem extends StatelessWidget {
  final Book book;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const BookManageItem({
    super.key,
    required this.book,
    required this.isSelected,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
                    : theme.colorScheme.primaryContainer.withValues(alpha: 0.2))
              : Colors.transparent,
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor.withValues(alpha: 0.1),
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            // 复选框
            Checkbox(
              value: isSelected,
              onChanged: (_) => onTap(),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 12),

            // 书籍封面
            _buildCover(theme),
            const SizedBox(width: 12),

            // 书籍信息
            Expanded(child: _buildBookInfo(theme)),
          ],
        ),
      ),
    );
  }

  /// 构建封面
  Widget _buildCover(ThemeData theme) {
    return Container(
      width: 48,
      height: 64,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: _getCoverWidget(theme),
      ),
    );
  }

  Widget _getCoverWidget(ThemeData theme) {
    final coverUrl = book.customCoverUrl ?? book.coverUrl;

    if (coverUrl != null && coverUrl.isNotEmpty) {
      return Image.network(
        coverUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _buildDefaultCover(theme),
      );
    }

    return _buildDefaultCover(theme);
  }

  Widget _buildDefaultCover(ThemeData theme) {
    return Center(
      child: Icon(
        Icons.book,
        size: 24,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }

  /// 构建书籍信息
  Widget _buildBookInfo(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 书名
        Text(
          book.name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),

        // 作者和书源
        LayoutBuilder(
          builder: (context, constraints) {
            final authorText = Text(
              book.author,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );

            final originChip = book.origin != 'local'
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      book.originName,
                      semanticsLabel: '书源：${book.originName}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                : null;

            if (originChip != null &&
                constraints.maxWidth < 220 * MediaQuery.textScalerOf(context).scale(11) / 11) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [authorText, const SizedBox(height: 4), originChip],
              );
            }

            return Row(
              children: [
                Flexible(child: authorText),
                if (originChip != null) ...[
                  const SizedBox(width: 8),
                  Flexible(child: originChip),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 4),

        // 最新章节
        if (book.latestChapterTitle != null &&
            book.latestChapterTitle!.isNotEmpty)
          Text(
            book.latestChapterTitle!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),

        // 更新时间和进度
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // 更新时间
            if (book.latestChapterTime > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.update,
                    size: 12,
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.6,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _formatTime(book.latestChapterTime),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                ],
              ),

            // 阅读进度
            if (book.totalChapterNum > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.book_outlined,
                    size: 12,
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.6,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${book.durChapterIndex + 1}/${book.totalChapterNum}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  /// 格式化时间显示
  String _formatTime(int timestamp) {
    if (timestamp == 0) return '';

    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays > 365) {
      return '${(diff.inDays / 365).floor()}年前';
    } else if (diff.inDays > 30) {
      return '${(diff.inDays / 30).floor()}月前';
    } else if (diff.inDays > 0) {
      return '${diff.inDays}天前';
    } else if (diff.inHours > 0) {
      return '${diff.inHours}小时前';
    } else if (diff.inMinutes > 0) {
      return '${diff.inMinutes}分钟前';
    } else {
      return '刚刚';
    }
  }
}
