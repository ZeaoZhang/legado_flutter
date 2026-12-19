import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';

/// Modern Material 3 card widget for displaying book source items
/// Inspired by Android Legado's item_book_source.xml layout
class SourceItemCard extends StatelessWidget {
  final BookSource source;
  final bool isSelected;
  final bool showHostHeader;
  final String? hostHeader;
  final String? validationMessage;
  final bool isValidating;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onEnabledChanged;
  final VoidCallback? onEdit;
  final VoidCallback? onMore;
  final ValueChanged<bool>? onSelectChanged;

  const SourceItemCard({
    super.key,
    required this.source,
    this.isSelected = false,
    this.showHostHeader = false,
    this.hostHeader,
    this.validationMessage,
    this.isValidating = false,
    this.onTap,
    this.onLongPress,
    this.onEnabledChanged,
    this.onEdit,
    this.onMore,
    this.onSelectChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Host header (only shown when grouped by host)
        if (showHostHeader && hostHeader != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              hostHeader!,
              style: theme.textTheme.titleSmall?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),

        // Main card
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          elevation: isSelected ? 4 : 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: isSelected
                ? BorderSide(color: colorScheme.primary, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: checkbox, title, enabled switch, actions
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Selection checkbox
                      if (onSelectChanged != null)
                        Checkbox(
                          value: isSelected,
                          onChanged: (value) =>
                              onSelectChanged?.call(value ?? false),
                          visualDensity: VisualDensity.compact,
                        ),

                      // Source name and group
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    source.bookSourceName,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: source.enabled
                                              ? colorScheme.onSurface
                                              : colorScheme.onSurface
                                                    .withValues(alpha: 0.5),
                                        ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // Explore indicator
                                if (source.exploreUrl?.isNotEmpty == true)
                                  _ExploreIndicator(
                                    enabled: source.enabledExplore,
                                  ),
                              ],
                            ),
                            if (source.bookSourceGroup?.isNotEmpty == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: source.bookSourceGroup!
                                      .split(',')
                                      .map(
                                        (group) =>
                                            _GroupChip(group: group.trim()),
                                      )
                                      .toList(),
                                ),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 8),

                      // Enabled switch
                      Transform.scale(
                        scale: 0.85,
                        child: Switch(
                          value: source.enabled,
                          onChanged: onEnabledChanged,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),

                      // Edit button
                      if (onEdit != null)
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          iconSize: 20,
                          visualDensity: VisualDensity.compact,
                          onPressed: onEdit,
                          tooltip: '编辑',
                        ),

                      // More menu button
                      if (onMore != null)
                        IconButton(
                          icon: const Icon(Icons.more_vert),
                          iconSize: 20,
                          visualDensity: VisualDensity.compact,
                          onPressed: onMore,
                          tooltip: '更多',
                        ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  // Source URL
                  Text(
                    source.bookSourceUrl,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontFamily: 'monospace',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),

                  // Comment
                  if (source.bookSourceComment?.isNotEmpty == true) ...[
                    const SizedBox(height: 4),
                    Text(
                      source.bookSourceComment!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.8,
                        ),
                        fontStyle: FontStyle.italic,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],

                  // Validation status
                  if (validationMessage != null || isValidating) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (isValidating)
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                colorScheme.primary,
                              ),
                            ),
                          ),
                        if (validationMessage != null) ...[
                          if (isValidating) const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              validationMessage!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: _getValidationColor(
                                  validationMessage!,
                                  colorScheme,
                                ),
                                fontSize: 12,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],

                  // Statistics row (response time, last update)
                  if (source.respondTime > 0 || source.lastUpdateTime > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (source.respondTime > 0) ...[
                          Icon(
                            Icons.speed,
                            size: 14,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${source.respondTime}ms',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        if (source.lastUpdateTime > 0) ...[
                          Icon(
                            Icons.update,
                            size: 14,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _formatUpdateTime(source.lastUpdateTime),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Color _getValidationColor(String message, ColorScheme colorScheme) {
    if (message.contains('成功') || message.contains('通过')) {
      return Colors.green;
    } else if (message.contains('失败') || message.contains('错误')) {
      return Colors.red;
    } else {
      return colorScheme.onSurfaceVariant;
    }
  }

  String _formatUpdateTime(int timestamp) {
    if (timestamp == 0) return '未更新';

    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays > 30) {
      return '${diff.inDays ~/ 30}月前';
    } else if (diff.inDays > 0) {
      return '${diff.inDays}天前';
    } else if (diff.inHours > 0) {
      return '${diff.inHours}小时前';
    } else if (diff.inMinutes > 0) {
      return '${diff.inMinutes}分钟前';
    } else {
      return '刚刚';
    }
  }
}

/// Explore feature indicator badge
class _ExploreIndicator extends StatelessWidget {
  final bool enabled;

  const _ExploreIndicator({required this.enabled});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: enabled ? '发现已启用' : '发现已禁用',
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: enabled ? Colors.green : Colors.red,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Group chip badge
class _GroupChip extends StatelessWidget {
  final String group;

  const _GroupChip({required this.group});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        group,
        semanticsLabel: '分组：$group',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
