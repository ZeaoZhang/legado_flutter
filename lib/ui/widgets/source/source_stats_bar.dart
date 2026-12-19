import 'package:flutter/material.dart';

/// Statistics display bar showing source counts
class SourceStatsBar extends StatelessWidget {
  final int totalCount;
  final int enabledCount;
  final int disabledCount;
  final VoidCallback? onBatchTap;

  const SourceStatsBar({
    super.key,
    required this.totalCount,
    required this.enabledCount,
    required this.disabledCount,
    this.onBatchTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: colorScheme.surface,
      child: Row(
        children: [
          _StatChip(label: '总计', count: totalCount, color: colorScheme.primary),
          const SizedBox(width: 8),
          _StatChip(
            label: '启用',
            count: enabledCount,
            color: colorScheme.tertiary,
          ),
          const SizedBox(width: 8),
          _StatChip(
            label: '禁用',
            count: disabledCount,
            color: colorScheme.error,
          ),
          const Spacer(),
          if (onBatchTap != null)
            OutlinedButton.icon(
              onPressed: onBatchTap,
              icon: const Icon(Icons.checklist, size: 18),
              label: const Text('批量操作'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _StatChip({
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    // 直接使用 colorScheme 提供的颜色，M3 会自动处理对比度
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            count.toString(),
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
