import 'package:flutter/material.dart';
import 'package:legado_ios/constants/book_card_style.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';

/// 搜索结果书籍项组件
class SearchBookItem extends StatelessWidget {
  final SearchBook searchResult;
  final VoidCallback onTap;
  final VoidCallback? onRead;
  final VoidCallback? onLongPress;
  final String? keyword;
  final int? sourceCount;
  final bool isInBookshelf;

  /// Null result means the validation flow already displayed its own feedback.
  final Future<bool?> Function()? onAddToBookshelf;
  final String? evidence;
  final String? lastRead;
  final VoidCallback? onCompare;
  final VoidCallback? onShare;

  const SearchBookItem({
    super.key,
    required this.searchResult,
    required this.onTap,
    this.onRead,
    this.onLongPress,
    this.keyword,
    this.sourceCount,
    this.isInBookshelf = false,
    this.onAddToBookshelf,
    this.evidence,
    this.lastRead,
    this.onCompare,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final openActions = onLongPress ?? () => _showActionMenu(context);
    final actions = [
      IconButton(
        tooltip: '更多操作：${searchResult.name}',
        onPressed: openActions,
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        icon: const Icon(Icons.more_horiz),
      ),
      if (onCompare != null)
        TextButton(onPressed: onCompare, child: const Text('比较')),
      if (onRead != null)
        TextButton(onPressed: onRead, child: Text(isInBookshelf ? '续读' : '试读')),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Don't squeeze the title between a cover and a column of actions
        // when the reader increases text size or narrows the window.
        final stacked =
            constraints.maxWidth <
            BookCardStyle.coverWidth +
                BookCardStyle.coverContentSpacing +
                MediaQuery.textScalerOf(context).scale(204);
        final details = InkWell(
          onTap: onTap,
          onLongPress: openActions,
          child: Padding(
            padding: EdgeInsets.only(top: 16, bottom: stacked ? 4 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: CoverImageView(
                    coverUrl: searchResult.coverUrl,
                    bookName: searchResult.name,
                    width: stacked
                        ? BookCardStyle.compactCoverWidth
                        : BookCardStyle.coverWidth,
                    aspectRatio: BookCardStyle.gridCoverAspectRatio,
                    decodeToConstraints: true,
                  ),
                ),
                const SizedBox(width: BookCardStyle.coverContentSpacing),
                Expanded(child: _buildBookInfo(context)),
              ],
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stacked) ...[
              details,
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: details),
                  Column(children: actions),
                ],
              ),
            const Divider(height: 1),
          ],
        );
      },
    );
  }

  /// 构建书籍信息
  Widget _buildBookInfo(BuildContext context) {
    final theme = Theme.of(context);
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final source = [
      if (isInBookshelf) '已在书架',
      if (searchResult.originName.isNotEmpty) searchResult.originName,
      if ((sourceCount ?? 0) > 1) '$sourceCount 个书源',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHighlightedText(
          context,
          searchResult.name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          maxLines: 2,
        ),
        if (searchResult.author.isNotEmpty)
          Text(
            searchResult.author,
            style: subtitleStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        if (source.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            source,
            style: subtitleStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        if (evidence != null)
          Text(
            evidence!,
            style: subtitleStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (lastRead != null)
          Text(
            lastRead!,
            style: subtitleStyle?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (searchResult.latestChapterTitle != null &&
            searchResult.latestChapterTitle!.isNotEmpty)
          Text(
            '最新 · ${searchResult.latestChapterTitle}',
            style: subtitleStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (searchResult.intro != null && searchResult.intro!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            searchResult.intro!,
            style: theme.textTheme.bodyMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  /// 构建高亮关键词的文本
  Widget _buildHighlightedText(
    BuildContext context,
    String text, {
    TextStyle? style,
    int? maxLines,
  }) {
    if (keyword == null || keyword!.isEmpty) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }

    final lowerText = text.toLowerCase();
    final lowerKeyword = keyword!.toLowerCase();
    final startIndex = lowerText.indexOf(lowerKeyword);

    if (startIndex == -1) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }

    final endIndex = startIndex + keyword!.length;
    final beforeMatch = text.substring(0, startIndex);
    final match = text.substring(startIndex, endIndex);
    final afterMatch = text.substring(endIndex);

    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: beforeMatch),
          TextSpan(
            text: match,
            style: style?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          TextSpan(text: afterMatch),
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// 显示操作菜单
  void _showActionMenu(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('查看详情'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  onTap();
                },
              ),
              ListTile(
                leading: Icon(isInBookshelf ? Icons.library_books : Icons.add),
                title: const Text('加入书架'),
                subtitle: isInBookshelf ? const Text('已在书架中') : null,
                enabled: !isInBookshelf,
                onTap: isInBookshelf
                    ? null
                    : () async {
                        Navigator.pop(sheetContext);
                        final add = onAddToBookshelf;
                        if (add == null) {
                          messenger.showSnackBar(
                            const SnackBar(content: Text('当前页面不支持加入书架')),
                          );
                          return;
                        }
                        final success = await add();
                        if (success != null && messenger.mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(success ? '已加入书架' : '加入书架失败'),
                            ),
                          );
                        }
                      },
              ),
              ListTile(
                leading: const Icon(Icons.share),
                title: const Text('分享'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (onShare != null) {
                    onShare!();
                  } else {
                    final shareText =
                        '《${searchResult.name}》\n'
                        '作者：${searchResult.author}\n'
                        '书源：${searchResult.originName}\n'
                        '链接：${searchResult.bookUrl}';
                    ShareHelper.shareText(shareText, context: context);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
