import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/debug/debug_models.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Timeline view showing debug step execution flow
class DebugStepTimeline extends StatelessWidget {
  const DebugStepTimeline({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<BookSourceDebugProvider>(
      builder: (context, provider, child) {
        final steps = provider.steps;

        if (steps.isEmpty) {
          return _buildEmptyState(context);
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: steps.length,
          itemBuilder: (context, index) {
            final step = steps[index];
            final isLast = index == steps.length - 1;
            final isCurrent = provider.currentStep?.id == step.id;

            return _buildStepItem(context, step, isLast, isCurrent);
          },
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.timeline,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('暂无执行步骤', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '开始调试后将显示执行流程',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepItem(
    BuildContext context,
    DebugStep step,
    bool isLast,
    bool isCurrent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = _getStatusColor(context, step.status);
    final stepTypeColor = _getStepTypeColor(context, step.stepType);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Timeline indicator
        SizedBox(
          width: 40,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isCurrent
                      ? Theme.of(context).colorScheme.primary
                      : statusColor,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: isCurrent
                      ? [
                          BoxShadow(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.5),
                            blurRadius: 8,
                            spreadRadius: 2,
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  _getStatusIcon(step.status),
                  color: Colors.white,
                  size: 20,
                ),
              ),
              if (!isLast)
                Container(
                  width: 2,
                  height: 72,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [statusColor, statusColor.withValues(alpha: 0.3)],
                    ),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(width: 16),

        // Step content
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isCurrent
                  ? Color.alphaBlend(
                      scheme.primary.withValues(alpha: 0.05),
                      Theme.of(context).cardColor,
                    )
                  : Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isCurrent
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).dividerColor,
                width: isCurrent ? 2 : 1,
              ),
              boxShadow: isCurrent
                  ? [
                      BoxShadow(
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.1),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Step header
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stepTypeBadge = Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: stepTypeColor.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        step.stepType,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    );
                    final statusBadge = Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _getStatusLabel(step.status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    );
                    final durationText = step.duration != null
                        ? Text(
                            '${step.duration!.inMilliseconds}ms',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurface,
                              fontFamily: 'monospace',
                            ),
                          )
                        : null;

                    if (constraints.maxWidth < 320 ||
                        MediaQuery.textScalerOf(context).scale(11) > 15) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [stepTypeBadge, statusBadge],
                          ),
                          if (durationText != null) ...[
                            const SizedBox(height: 8),
                            durationText,
                          ],
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Flexible(child: stepTypeBadge),
                        const SizedBox(width: 8),
                        Flexible(child: statusBadge),
                        if (durationText != null) ...[
                          const Spacer(),
                          durationText,
                        ],
                      ],
                    );
                  },
                ),

                const SizedBox(height: 12),

                // Description
                Text(
                  step.description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                // Logs
                if (step.logs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: step.logs.map<Widget>((log) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.chevron_right,
                                size: 16,
                                color: scheme.onSurface,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  log,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],

                // Error
                if (step.error != null) ...[
                  const SizedBox(height: 12),
                  Builder(
                    builder: (context) {
                      final errorColor = AppColorTokens.of(context).error;
                      return Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: errorColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: errorColor.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error, size: 16, color: errorColor),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                step.error!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],

                // Data preview
                if (step.data != null && step.data!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildDataPreview(context, step.data!),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDataPreview(BuildContext context, Map<String, dynamic> data) {
    // Show only first few items
    final previewItems = data.entries.take(3).toList();
    final hasMore = data.length > 3;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final ink = Theme.of(context).colorScheme.onSurface;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: primaryColor.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: primaryColor.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              Icon(Icons.data_object, size: 14, color: ink),
              Text(
                '数据 (${data.length})',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ...previewItems.map((entry) {
            final formattedValue = _formatValue(entry.value);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final useStackedLayout =
                      constraints.maxWidth < 280 || textScale > 1.1;

                  final keyStyle = TextStyle(
                    fontSize: 11,
                    color: ink,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  );
                  final valueStyle = TextStyle(
                    fontSize: 11,
                    color: ink,
                    fontFamily: 'monospace',
                  );

                  if (useStackedLayout) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${entry.key}:',
                          style: keyStyle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(formattedValue, style: valueStyle),
                        ),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        flex: 2,
                        child: Text(
                          '${entry.key}:',
                          style: keyStyle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(formattedValue, style: valueStyle),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          }),
          if (hasMore)
            Text(
              '... 还有 ${data.length - 3} 项',
              style: TextStyle(
                fontSize: 11,
                color: ink,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
  }

  String _formatValue(dynamic value) {
    if (value == null) return 'null';
    if (value is String && value.length > 50) {
      return '"${value.substring(0, 50)}..."';
    }
    if (value is List) return '[${value.length} items]';
    if (value is Map) return '{${value.length} entries}';
    return value.toString();
  }

  Color _getStatusColor(BuildContext context, String status) {
    final colors = AppColorTokens.of(context);
    switch (status.toLowerCase()) {
      case 'success':
        return colors.success;
      case 'failed':
        return colors.error;
      case 'running':
        return Colors.blueAccent; // 使用 blueAccent 作为兜底，调用处会用 primaryColor
      case 'pending':
        return Colors.grey;
      case 'skipped':
        return colors.warning;
      default:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'success':
        return Icons.check;
      case 'failed':
        return Icons.close;
      case 'running':
        return Icons.refresh;
      case 'pending':
        return Icons.schedule;
      case 'skipped':
        return Icons.skip_next;
      case 'ended':
        return Icons.done;
      default:
        return Icons.help_outline;
    }
  }

  String _getStatusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'success':
        return '成功';
      case 'failed':
        return '失败';
      case 'running':
        return '运行中';
      case 'pending':
        return '等待';
      case 'skipped':
        return '跳过';
      case 'ended':
        return '已结束';
      default:
        return status;
    }
  }

  Color _getStepTypeColor(BuildContext context, String stepType) {
    final colors = AppColorTokens.of(context);
    switch (stepType.toLowerCase()) {
      case 'connectivity':
        return Colors.purple;
      case 'search':
        return Colors.blueAccent; // 使用 blueAccent 作为兜底
      case 'bookinfo':
        return colors.success;
      case 'toc':
        return colors.warning;
      case 'content':
        return Colors.teal;
      case 'explore':
        return Colors.pink;
      default:
        return Colors.grey;
    }
  }
}
