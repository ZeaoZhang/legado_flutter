import 'package:flutter/material.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 缓存任务列表项
class TaskListItem extends StatelessWidget {
  final CacheTask task;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onCancel;
  final VoidCallback? onDelete;
  final VoidCallback? onRetry;

  const TaskListItem({
    super.key,
    required this.task,
    this.onPause,
    this.onResume,
    this.onCancel,
    this.onDelete,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 标题和状态
            Text(
              task.bookName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            _buildStatusChip(context),
            const SizedBox(height: 8),

            // 进度信息
            LayoutBuilder(
              builder: (context, constraints) {
                final chapterText = Text(
                  '${task.completedCount}/${task.totalChapters} 章节',
                  style: Theme.of(context).textTheme.bodySmall,
                );
                final progressText = Text(
                  '${task.progress.toStringAsFixed(1)}%',
                  style: Theme.of(context).textTheme.bodySmall,
                );

                if (constraints.maxWidth < 240 ||
                    MediaQuery.textScalerOf(context).scale(14) > 21) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      chapterText,
                      const SizedBox(height: 4),
                      progressText,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: chapterText),
                    const SizedBox(width: 12),
                    progressText,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),

            // 进度条
            LinearProgressIndicator(value: task.progress / 100, minHeight: 6),

            // 失败信息
            if (task.failedCount > 0) ...[
              const SizedBox(height: 8),
              Text(
                '失败: ${task.failedCount} 章节',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColorTokens.of(context).error,
                ),
              ),
            ],

            // 错误信息
            if (task.error != null) ...[
              const SizedBox(height: 8),
              Text(
                task.error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColorTokens.of(context).error,
                ),
              ),
            ],

            // 操作按钮
            if (!task.isCompleted) ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (task.status == CacheTaskStatus.running)
                    TextButton.icon(
                      onPressed: onPause,
                      icon: const Icon(Icons.pause),
                      label: const Text('暂停'),
                    ),
                  if (task.status == CacheTaskStatus.paused)
                    TextButton.icon(
                      onPressed: onResume,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('继续'),
                    ),
                  TextButton.icon(
                    onPressed: onCancel,
                    icon: const Icon(Icons.cancel),
                    label: const Text('取消'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColorTokens.of(context).error,
                    ),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (onRetry != null)
                    TextButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试未缓存章节'),
                    ),
                  TextButton.icon(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete),
                    label: const Text('删除'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color backgroundColor;
    Color textColor;
    String label;

    switch (task.status) {
      case CacheTaskStatus.pending:
        backgroundColor = scheme.surfaceContainerHighest;
        textColor = scheme.onSurfaceVariant;
        label = '等待中';
        break;
      case CacheTaskStatus.running:
        backgroundColor = scheme.primaryContainer;
        textColor = scheme.onPrimaryContainer;
        label = '运行中';
        break;
      case CacheTaskStatus.paused:
        final warningColor = AppColorTokens.of(context).warning;
        backgroundColor = warningColor.withValues(alpha: 0.15);
        textColor = warningColor;
        label = '已暂停';
        break;
      case CacheTaskStatus.completed:
        final tokens = AppColorTokens.of(context);
        final statusColor = task.failedCount > 0
            ? tokens.error
            : tokens.success;
        backgroundColor = statusColor.withValues(alpha: 0.15);
        textColor = statusColor;
        label = task.failedCount > 0 ? '部分失败' : '已完成';
        break;
      case CacheTaskStatus.failed:
        final errorColor = AppColorTokens.of(context).error;
        backgroundColor = errorColor.withValues(alpha: 0.15);
        textColor = errorColor;
        label = '失败';
        break;
      case CacheTaskStatus.cancelled:
        backgroundColor = scheme.surfaceContainerHighest;
        textColor = scheme.onSurfaceVariant;
        label = '已取消';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
