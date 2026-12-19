import 'package:flutter/material.dart';

/// 缓存进度指示器
/// 显示批量缓存时的进度信息
class CacheProgressIndicator extends StatelessWidget {
  final int current;
  final int total;
  final String? chapterTitle;
  final VoidCallback? onCancel;

  const CacheProgressIndicator({
    super.key,
    required this.current,
    required this.total,
    this.chapterTitle,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final progress = total > 0 ? current / total : 0.0;

    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题
          Row(
            children: [
              Icon(Icons.downloading, color: colorScheme.primary, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '正在缓存章节...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // 进度条
          LinearProgressIndicator(
            value: progress,
            backgroundColor: colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
          ),

          const SizedBox(height: 12),

          // 进度文本
          LayoutBuilder(
            builder: (context, constraints) {
              final progressText = Text(
                '已缓存 $current/$total 章',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              );
              final percentageText = Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              );

              if (constraints.maxWidth < 240) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    progressText,
                    const SizedBox(height: 4),
                    percentageText,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: progressText),
                  const SizedBox(width: 12),
                  percentageText,
                ],
              );
            },
          ),

          // 当前章节标题
          if (chapterTitle != null) ...[
            const SizedBox(height: 8),
            Text(
              '当前: $chapterTitle',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.outline,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // 取消按钮
          if (onCancel != null) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.cancel, size: 18),
                label: const Text('取消缓存'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  side: BorderSide(color: colorScheme.error),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 显示缓存进度对话框
void showCacheProgressDialog(
  BuildContext context, {
  required int current,
  required int total,
  String? chapterTitle,
  VoidCallback? onCancel,
}) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      contentPadding: const EdgeInsets.all(20),
      content: CacheProgressIndicator(
        current: current,
        total: total,
        chapterTitle: chapterTitle,
        onCancel: onCancel,
      ),
    ),
  );
}
