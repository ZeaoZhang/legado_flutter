import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:legado_ios/utils/date_utils.dart' as app_date_utils;

/// 章节列表项
/// 显示章节标题、缓存状态、VIP标识等信息
class ChapterListItem extends StatelessWidget {
  final BookChapter chapter;
  final int? chapterNumber;
  final bool isCurrentReading;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const ChapterListItem({
    super.key,
    required this.chapter,
    this.chapterNumber,
    required this.isCurrentReading,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final converterType = context.select<SettingsProvider, int>(
      (settings) => settings.general.chineseConverterType,
    );
    final title = chapter.getDisplayTitle(chineseConverterType: converterType);
    final subtitle = _buildSubtitle(context, title);

    // 当前阅读章节的背景色
    final backgroundColor = isCurrentReading
        ? colorScheme.surfaceContainer
        : colorScheme.surface;

    return Material(
      color: backgroundColor,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 12, 8),
          child: Row(
            children: [
              // 缓存状态图标
              _buildCacheStatusIcon(context),
              const SizedBox(width: 12),

              // 章节信息
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 章节标题
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: isCurrentReading
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (chapter.isVip || chapter.isPay) ...[
                      const SizedBox(height: 4),
                      _buildAccessBadge(context),
                    ],

                    // 章节副信息（章节序号、字数、时间等）
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      subtitle,
                    ],
                    if (isCurrentReading)
                      Text('当前阅读', style: theme.textTheme.labelSmall),
                  ],
                ),
              ),

              // 更多操作按钮
              IconButton(
                icon: const Icon(Icons.more_horiz, size: 20),
                onPressed: onLongPress,
                tooltip: '章节操作',
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建缓存状态图标
  Widget _buildCacheStatusIcon(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Icon(
      chapter.isCached
          ? Icons.cloud_done_outlined
          : Icons.cloud_download_outlined,
      color: colorScheme.onSurfaceVariant,
      size: 20,
      semanticLabel: chapter.isCached ? '已缓存' : '未缓存',
    );
  }

  /// 构建副标题信息
  Widget? _buildSubtitle(BuildContext context, String title) {
    final theme = Theme.of(context);
    final List<String> infoParts = [];

    // 章节序号
    if (chapterNumberFromTitle(title) == null) {
      infoParts.add('第${chapterNumber ?? chapter.index + 1}章');
    }

    // 字数
    if (chapter.wordCount != null && chapter.wordCount!.isNotEmpty) {
      infoParts.add(chapter.wordCount!);
    } else if (chapter.chapterSize > 0) {
      infoParts.add('${(chapter.chapterSize / 1024).toStringAsFixed(1)}KB');
    }

    // 更新时间
    if (chapter.time != null && chapter.time! > 0) {
      final timeStr = app_date_utils.formatTimestamp(chapter.time!);
      infoParts.add(timeStr);
    }

    if (infoParts.isEmpty) return null;
    return Text(
      infoParts.join(' · '),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildAccessBadge(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          chapter.isVip && chapter.isPay
              ? 'VIP · 付费'
              : chapter.isVip
              ? 'VIP'
              : '付费',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
