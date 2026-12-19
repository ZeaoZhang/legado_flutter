import 'package:flutter/material.dart';

/// Empty state widget with illustrations and helpful actions
class SourceEmptyState extends StatelessWidget {
  final EmptyStateType type;
  final String? customMessage;
  final String? customSubtitle;
  final VoidCallback? onActionTap;
  final String? actionLabel;

  const SourceEmptyState({
    super.key,
    this.type = EmptyStateType.noSources,
    this.customMessage,
    this.customSubtitle,
    this.onActionTap,
    this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final config = _getEmptyStateConfig(type);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Icon
            ExcludeSemantics(
              child: Icon(
                config.icon,
                size: 32,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),

            // Message
            Text(
              customMessage ?? config.message,
              style: theme.textTheme.titleLarge?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),

            // Subtitle
            Text(
              customSubtitle ?? config.subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),

            // Action button
            if (onActionTap != null) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onActionTap,
                icon: Icon(config.actionIcon),
                label: Text(actionLabel ?? config.actionLabel),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  _EmptyStateConfig _getEmptyStateConfig(EmptyStateType type) {
    switch (type) {
      case EmptyStateType.noSources:
        return _EmptyStateConfig(
          icon: Icons.source_outlined,
          message: '暂无书源',
          subtitle: '添加书源后即可搜索和阅读书籍',
          actionIcon: Icons.add,
          actionLabel: '添加书源',
        );
      case EmptyStateType.noSearchResults:
        return _EmptyStateConfig(
          icon: Icons.search_off,
          message: '没有找到匹配的书源',
          subtitle: '试试其他搜索条件',
          actionIcon: Icons.clear,
          actionLabel: '清除搜索',
        );
      case EmptyStateType.noGroupSources:
        return _EmptyStateConfig(
          icon: Icons.folder_off_outlined,
          message: '该分组暂无书源',
          subtitle: '可以将其他书源移动到此分组',
          actionIcon: Icons.arrow_back,
          actionLabel: '返回',
        );
      case EmptyStateType.loadError:
        return _EmptyStateConfig(
          icon: Icons.error_outline,
          message: '加载失败',
          subtitle: '请检查网络连接或稍后重试',
          actionIcon: Icons.refresh,
          actionLabel: '重试',
        );
    }
  }
}

enum EmptyStateType { noSources, noSearchResults, noGroupSources, loadError }

class _EmptyStateConfig {
  final IconData icon;
  final String message;
  final String subtitle;
  final IconData actionIcon;
  final String actionLabel;

  _EmptyStateConfig({
    required this.icon,
    required this.message,
    required this.subtitle,
    required this.actionIcon,
    required this.actionLabel,
  });
}
