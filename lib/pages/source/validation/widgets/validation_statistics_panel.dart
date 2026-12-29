import 'package:flutter/material.dart';

class ValidationStatisticsPanel extends StatelessWidget {
  final int totalCount;
  final int completedCount;
  final int successCount;
  final int failedCount;
  final int disabledCount;
  final double progress;
  final bool isValidating;

  const ValidationStatisticsPanel({
    super.key,
    required this.totalCount,
    required this.completedCount,
    required this.successCount,
    required this.failedCount,
    required this.disabledCount,
    required this.progress,
    required this.isValidating,
  });

  @override
  Widget build(BuildContext context) {
    final unresolvedCount = completedCount - successCount - failedCount;
    final successRate = completedCount > 0
        ? (successCount / completedCount * 100).toStringAsFixed(1)
        : '0.0';

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(isValidating ? '验证中' : '验证统计', style: theme.textTheme.titleMedium),
              Text('已验证 $completedCount / $totalCount'),
            ],
          ),
          if (!isValidating) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress, semanticsLabel: '验证进度'),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text('成功率 $successRate%'),
              if (disabledCount > 0) Text('已禁用 $disabledCount'),
              if (unresolvedCount > 0) Text('未确定或需登录 $unresolvedCount'),
            ],
          ),
        ],
      ),
    );
  }
}
