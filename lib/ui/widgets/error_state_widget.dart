import 'package:flutter/material.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';

/// 错误状态Widget
class ErrorStateWidget extends StatelessWidget {
  final UserFriendlyError error;
  final VoidCallback? onRetry;
  final Map<ErrorAction, VoidCallback>? actionHandlers;

  const ErrorStateWidget({
    super.key,
    required this.error,
    this.onRetry,
    this.actionHandlers,
  });

  @override
  Widget build(BuildContext context) {
    return AppStatusPanel(
      icon: error.icon,
      iconColor: Theme.of(context).colorScheme.error,
      title: error.title,
      message: error.message,
      children: [
        if (error.suggestion.isNotEmpty) ...[
          const SizedBox(height: 20),
          _buildSuggestionBox(context, error.suggestion),
        ],
        if (error.actions.any(
          (action) => _getActionCallback(action) != null,
        )) ...[
          const SizedBox(height: 24),
          _buildActionButtons(
            error.actions
                .where((action) => _getActionCallback(action) != null)
                .toList(),
          ),
        ],
        if (error.originalError != null) ...[
          const SizedBox(height: 24),
          _buildTechnicalDetails(context, error.originalError),
        ],
      ],
    );
  }

  /// 构建建议框
  Widget _buildSuggestionBox(BuildContext context, String suggestion) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.lightbulb_outline,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '建议',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  suggestion,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 构建操作按钮
  Widget _buildActionButtons(List<ErrorAction> actions) {
    // 确定主要操作（重试操作优先）
    final primaryAction = actions.contains(ErrorAction.retry)
        ? ErrorAction.retry
        : actions.first;
    final secondaryActions = actions.where((a) => a != primaryAction).toList();

    return Column(
      children: [
        // 主要操作按钮（如重试）
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _getActionCallback(primaryAction),
            icon: Icon(_getActionIcon(primaryAction)),
            label: Text(_getActionLabel(primaryAction)),
          ),
        ),

        // 次要操作按钮
        if (secondaryActions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: secondaryActions
                .map(
                  (action) => OutlinedButton.icon(
                    onPressed: _getActionCallback(action),
                    icon: Icon(_getActionIcon(action), size: 18),
                    label: Text(_getActionLabel(action)),
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }

  /// 构建技术详情（可展开）
  Widget _buildTechnicalDetails(BuildContext context, dynamic originalError) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: Text(
          '技术详情',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
          ),
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.3,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              originalError.toString(),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 获取操作回调
  VoidCallback? _getActionCallback(ErrorAction action) {
    if (action == ErrorAction.retry && onRetry != null) {
      return onRetry;
    }
    return actionHandlers?[action];
  }

  /// 获取操作图标
  IconData _getActionIcon(ErrorAction action) {
    switch (action) {
      case ErrorAction.retry:
        return Icons.refresh;
      case ErrorAction.checkNetwork:
        return Icons.wifi;
      case ErrorAction.switchSource:
        return Icons.swap_horiz;
      case ErrorAction.updateSource:
        return Icons.update;
      case ErrorAction.retryLater:
        return Icons.schedule;
      case ErrorAction.reportIssue:
        return Icons.bug_report;
      case ErrorAction.viewHelp:
        return Icons.help_outline;
      case ErrorAction.togglePrecision:
        return Icons.filter_alt_off;
      case ErrorAction.changeScope:
        return Icons.travel_explore;
    }
  }

  /// 获取操作标签
  String _getActionLabel(ErrorAction action) {
    switch (action) {
      case ErrorAction.retry:
        return '重试';
      case ErrorAction.checkNetwork:
        return '检查网络';
      case ErrorAction.switchSource:
        return '切换书源';
      case ErrorAction.updateSource:
        return '更新书源';
      case ErrorAction.retryLater:
        return '稍后重试';
      case ErrorAction.reportIssue:
        return '反馈问题';
      case ErrorAction.viewHelp:
        return '查看帮助';
      case ErrorAction.togglePrecision:
        return '切换精确搜索';
      case ErrorAction.changeScope:
        return '更换搜索范围';
    }
  }
}
