import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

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

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).primaryColor.withValues(alpha: 0.1),
            Theme.of(context).primaryColor.withValues(alpha: 0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border(bottom: BorderSide(color: Colors.grey[300]!, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '验证统计',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (isValidating)
                Builder(
                  builder: (context) {
                    final colorTokens = AppColorTokens.of(context);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colorTokens.warning,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                          SizedBox(width: 4),
                          Text(
                            '验证中',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Builder(
                  builder: (context) {
                    final primaryColor = Theme.of(context).colorScheme.primary;
                    return _buildStatCard(
                      context,
                      label: '总计',
                      value: totalCount.toString(),
                      icon: Icons.source,
                      color: primaryColor,
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Builder(
                  builder: (context) {
                    final colorTokens = AppColorTokens.of(context);
                    return _buildStatCard(
                      context,
                      label: '成功',
                      value: successCount.toString(),
                      icon: Icons.check_circle,
                      color: colorTokens.success,
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Builder(
                  builder: (context) {
                    final colorTokens = AppColorTokens.of(context);
                    return _buildStatCard(
                      context,
                      label: '失败',
                      value: failedCount.toString(),
                      icon: Icons.error,
                      color: colorTokens.error,
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  context,
                  label: '已禁用',
                  value: disabledCount.toString(),
                  icon: Icons.block,
                  color: Colors.grey,
                ),
              ),
            ],
          ),
          if (unresolvedCount > 0) ...[
            const SizedBox(height: 12),
            Text('未确定或需登录：$unresolvedCount'),
          ],
          if (completedCount > 0) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildProgressBar(
                    context,
                    label: '进度',
                    value: completedCount / totalCount,
                    displayText: '$completedCount / $totalCount',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildProgressBar(
                    context,
                    label: '成功率',
                    value: successCount / completedCount,
                    displayText: '$successRate%',
                    color: _getSuccessRateColor(
                      context,
                      double.parse(successRate),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: color.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBar(
    BuildContext context, {
    required String label,
    required double value,
    required String displayText,
    Color? color,
  }) {
    final effectiveColor = color ?? Theme.of(context).primaryColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
            Text(
              displayText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: effectiveColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: value,
            backgroundColor: Colors.grey[300],
            valueColor: AlwaysStoppedAnimation<Color>(effectiveColor),
            minHeight: 8,
          ),
        ),
      ],
    );
  }

  Color _getSuccessRateColor(BuildContext context, double rate) {
    final colorTokens = AppColorTokens.of(context);
    if (rate >= 80) return colorTokens.success;
    if (rate >= 50) return colorTokens.warning;
    return colorTokens.error;
  }
}
