import 'package:flutter/material.dart';

/// 书架管理底部操作栏
/// 显示选中数量和操作按钮
class BookManageActionBar extends StatelessWidget {
  final int selectedCount;
  final VoidCallback? onMoveToGroup;
  final VoidCallback? onDelete;
  final VoidCallback? onCache;
  final VoidCallback? onClearCache;
  final VoidCallback? onUpdateInfo;
  final VoidCallback? onMore;

  const BookManageActionBar({
    super.key,
    required this.selectedCount,
    this.onMoveToGroup,
    this.onDelete,
    this.onCache,
    this.onClearCache,
    this.onUpdateInfo,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEnabled = selectedCount > 0;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 选中数量提示
              if (selectedCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '已选择 $selectedCount 本书籍',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

              // 操作按钮行
              LayoutBuilder(
                builder: (context, constraints) {
                  final buttonMaxWidth = constraints.maxWidth >= 520
                      ? 96.0
                      : constraints.maxWidth >= 400
                      ? 88.0
                      : 84.0;

                  return Wrap(
                    alignment: WrapAlignment.spaceAround,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildActionButton(
                        context: context,
                        icon: Icons.folder_outlined,
                        label: '移动',
                        onTap: isEnabled ? onMoveToGroup : null,
                        maxWidth: buttonMaxWidth,
                      ),
                      _buildActionButton(
                        context: context,
                        icon: Icons.delete_outline,
                        label: '删除',
                        onTap: isEnabled ? onDelete : null,
                        isDestructive: true,
                        maxWidth: buttonMaxWidth,
                      ),
                      _buildActionButton(
                        context: context,
                        icon: Icons.download_outlined,
                        label: '缓存',
                        onTap: isEnabled ? onCache : null,
                        maxWidth: buttonMaxWidth,
                      ),
                      _buildActionButton(
                        context: context,
                        icon: Icons.cleaning_services_outlined,
                        label: '清除缓存',
                        onTap: isEnabled ? onClearCache : null,
                        maxWidth: buttonMaxWidth,
                      ),
                      _buildActionButton(
                        context: context,
                        icon: Icons.more_horiz,
                        label: '更多',
                        onTap: isEnabled ? onMore : null,
                        maxWidth: buttonMaxWidth,
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建操作按钮
  Widget _buildActionButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required double maxWidth,
    VoidCallback? onTap,
    bool isDestructive = false,
  }) {
    final theme = Theme.of(context);
    final isEnabled = onTap != null;

    final color = isDestructive
        ? theme.colorScheme.error
        : theme.colorScheme.onSurface;

    return SizedBox(
      width: maxWidth,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 24,
                color: isEnabled
                    ? color
                    : theme.colorScheme.onSurface.withValues(alpha: 0.3),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isEnabled
                      ? color
                      : theme.colorScheme.onSurface.withValues(alpha: 0.3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 更多操作底部弹出菜单
class BookManageMoreActionsSheet extends StatelessWidget {
  final VoidCallback? onUpdateInfo;
  final VoidCallback? onExport;
  final VoidCallback? onChangeBookSource;

  const BookManageMoreActionsSheet({
    super.key,
    this.onUpdateInfo,
    this.onExport,
    this.onChangeBookSource,
  });

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onUpdateInfo,
    VoidCallback? onExport,
    VoidCallback? onChangeBookSource,
  }) {
    return showModalBottomSheet(
      context: context,
      builder: (context) => BookManageMoreActionsSheet(
        onUpdateInfo: onUpdateInfo,
        onExport: onExport,
        onChangeBookSource: onChangeBookSource,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 标题栏
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(
                  '更多操作',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '关闭更多操作',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // 操作列表
          _buildActionItem(
            context: context,
            icon: Icons.refresh,
            title: '更新书籍信息',
            subtitle: '从书源重新获取书籍信息',
            onTap: onUpdateInfo,
          ),
          _buildActionItem(
            context: context,
            icon: Icons.import_export,
            title: '导出书籍',
            subtitle: '导出书籍信息到文件',
            onTap: onExport,
          ),
          _buildActionItem(
            context: context,
            icon: Icons.swap_horiz,
            title: '更换书源',
            subtitle: '为选中的书籍切换书源',
            onTap: onChangeBookSource,
          ),

          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildActionItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final isEnabled = onTap != null;

    return ListTile(
      enabled: isEnabled,
      leading: Icon(
        icon,
        color: isEnabled
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurface.withValues(alpha: 0.3),
      ),
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle) : null,
      onTap: () {
        Navigator.pop(context);
        onTap?.call();
      },
    );
  }
}
