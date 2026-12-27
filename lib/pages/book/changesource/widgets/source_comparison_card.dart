import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/search_book_result.dart';

/// One entry in the comparison list. The entire row can open chapter review;
/// neither the chapter count nor the search response time rates reading quality.
class SourceComparisonCard extends StatelessWidget {
  const SourceComparisonCard({
    super.key,
    required this.result,
    required this.comparison,
    this.currentBook,
    this.isCurrentSource = false,
    this.compact = false,
    this.onTap,
    this.onChangeTap,
    this.onRetryToc,
  });

  final SearchBookResult result;
  final Map<String, dynamic> comparison;
  final Book? currentBook;
  final bool isCurrentSource;
  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onChangeTap;
  final VoidCallback? onRetryToc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = result.originName.trim().isEmpty
        ? Uri.tryParse(result.origin)?.host.nonEmpty ?? result.origin
        : result.originName;
    final sameEdition =
        currentBook != null &&
        result.name.trim() == currentBook!.name.trim() &&
        result.author.trim() == currentBook!.author.trim();
    final identity = [
      result.name.trim(),
      result.author.trim(),
    ].where((text) => text.isNotEmpty).join(' · ');
    final chapter = result.latestChapterTitle?.trim();
    final countComparison = comparison['chapterCount'] as Map<String, dynamic>?;
    final isLoadingToc = countComparison?['newDisplay'] == '加载中';
    final metadata = <String>[
      if (result.chapterCount > 0)
        '${result.chapterCount} 章'
      else if (!isCurrentSource && isLoadingToc)
        '正在读取目录',
      if (!sameEdition && result.similarity > 0)
        '匹配 ${result.displaySimilarity}',
      if (result.respondTime > 0) '搜索用时 ${result.displayRespondTime}',
    ];
    final unknown =
        !isCurrentSource && result.chapterCount <= 0 && !isLoadingToc;
    final review = isCurrentSource ? null : onChangeTap ?? onTap;
    final actionLabel = MediaQuery.textScalerOf(context).scale(14) > 21
        ? '核对'
        : '核对章节';
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      color: colors.onSurface,
      fontWeight: FontWeight.w600,
      height: 1.24,
    );
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.35,
    );
    return Semantics(
      button: review != null,
      selected: isCurrentSource,
      hint: review == null ? null : '核对章节位置后再确认切换',
      child: Material(
        color: isCurrentSource
            ? colors.surfaceContainerLow
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: review,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 4 : 8,
              vertical: compact ? 9 : 12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: titleStyle)),
                    if (isCurrentSource)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text('使用中', style: metaStyle),
                      )
                    else if (review != null)
                      Padding(
                        key: ValueKey<String>(
                          'change-source-action-${result.originName}',
                        ),
                        padding: const EdgeInsets.only(left: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              actionLabel,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              CupertinoIcons.chevron_forward,
                              color: colors.primary,
                              size: 13,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (!sameEdition && identity.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(identity, style: metaStyle),
                ],
                if (metadata.isNotEmpty || unknown) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 3,
                    children: [
                      if (unknown)
                        if (onRetryToc == null)
                          Text('目录数量未知', style: metaStyle)
                        else
                          TextButton.icon(
                            onPressed: onRetryToc,
                            icon: const Icon(
                              CupertinoIcons.arrow_clockwise,
                              size: 15,
                            ),
                            label: const Text('重试读取目录'),
                          ),
                      for (final metric in metadata)
                        Text(metric, style: metaStyle),
                    ],
                  ),
                ],
                if (chapter != null && chapter.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '最新 · $chapter',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}
