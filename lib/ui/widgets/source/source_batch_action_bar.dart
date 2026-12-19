import 'package:flutter/material.dart';

/// Bottom action bar for batch operations in selection mode
class SourceBatchActionBar extends StatelessWidget {
  final int selectedCount;
  final VoidCallback? onSelectAll;
  final VoidCallback? onInvertSelection;
  final VoidCallback? onEnableSelected;
  final VoidCallback? onDisableSelected;
  final VoidCallback? onDeleteSelected;
  final VoidCallback? onExportSelected;
  final VoidCallback? onValidateSelected;
  final VoidCallback? onChangeGroup;
  final VoidCallback? onCancel;

  const SourceBatchActionBar({
    super.key,
    required this.selectedCount,
    this.onSelectAll,
    this.onInvertSelection,
    this.onEnableSelected,
    this.onDisableSelected,
    this.onDeleteSelected,
    this.onExportSelected,
    this.onValidateSelected,
    this.onChangeGroup,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      elevation: 8,
      color: colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Selection count and quick actions
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Text(
                    '已选择 $selectedCount 项',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: onSelectAll,
                    icon: const Icon(Icons.select_all, size: 18),
                    label: const Text('全选'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onInvertSelection,
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: const Text('反选'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  IconButton(
                    onPressed: onCancel,
                    icon: const Icon(Icons.close),
                    tooltip: '取消',
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            // Action buttons
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (onEnableSelected != null)
                      _ActionButton(
                        icon: Icons.check_circle_outline,
                        label: '启用',
                        color: Colors.green,
                        onPressed: selectedCount > 0 ? onEnableSelected : null,
                      ),
                    if (onDisableSelected != null)
                      _ActionButton(
                        icon: Icons.cancel_outlined,
                        label: '禁用',
                        color: Colors.orange,
                        onPressed: selectedCount > 0 ? onDisableSelected : null,
                      ),
                    if (onValidateSelected != null)
                      Builder(
                        builder: (context) {
                          final primaryColor = Theme.of(
                            context,
                          ).colorScheme.primary;
                          return _ActionButton(
                            icon: Icons.verified_user_outlined,
                            label: '验证',
                            color: primaryColor,
                            onPressed: selectedCount > 0
                                ? onValidateSelected
                                : null,
                          );
                        },
                      ),
                    if (onChangeGroup != null)
                      _ActionButton(
                        icon: Icons.folder_outlined,
                        label: '分组',
                        color: Colors.purple,
                        onPressed: selectedCount > 0 ? onChangeGroup : null,
                      ),
                    if (onExportSelected != null)
                      _ActionButton(
                        icon: Icons.file_upload_outlined,
                        label: '导出',
                        color: Colors.indigo,
                        onPressed: selectedCount > 0 ? onExportSelected : null,
                      ),
                    if (onDeleteSelected != null)
                      _ActionButton(
                        icon: Icons.delete_outline,
                        label: '删除',
                        color: Colors.red,
                        onPressed: selectedCount > 0 ? onDeleteSelected : null,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEnabled = onPressed != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Material(
        color: isEnabled
            ? color.withValues(alpha: 0.1)
            : Colors.grey.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 24, color: isEnabled ? color : Colors.grey),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isEnabled ? color : Colors.grey,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
