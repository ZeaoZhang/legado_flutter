import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_group.dart';

/// 书籍分组列表项组件
///
/// 显示单个分组的信息，包括：
/// - 分组名称和书籍数量
/// - 显示状态开关
/// - 拖拽排序手柄
/// - 编辑按钮
class BookGroupListItem extends StatelessWidget {
  /// 分组对象
  final BookGroup group;

  /// 分组中的书籍数量
  final int bookCount;

  /// 显示状态变化回调
  final ValueChanged<bool>? onShowChanged;

  /// 编辑按钮点击回调
  final VoidCallback? onEdit;

  /// 删除按钮点击回调
  final VoidCallback? onDelete;

  /// 是否显示拖拽手柄
  final bool showDragHandle;

  const BookGroupListItem({
    super.key,
    required this.group,
    this.bookCount = 0,
    this.onShowChanged,
    this.onEdit,
    this.onDelete,
    this.showDragHandle = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        // 左侧：拖拽手柄
        leading: showDragHandle
            ? Icon(
                Icons.drag_handle,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              )
            : null,
        // 中间：分组名称和书籍数量
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              group.getManageName(),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            // 书籍数量徽章
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$bookCount',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        // 右侧：显示开关和操作按钮
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 显示状态开关
            Semantics(
              label: '显示分组 ${group.getManageName()}',
              child: Switch(
                value: group.show,
                onChanged: onShowChanged,
                activeThumbColor: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            // 编辑按钮
            IconButton(
              icon: Icon(Icons.edit_outlined, color: colorScheme.primary),
              onPressed: onEdit,
              tooltip: '编辑分组 ${group.getManageName()}',
            ),
          ],
        ),
      ),
    );
  }
}

/// 智能分组列表项组件
///
/// 用于显示智能分组（全部、本地、音频等），不支持编辑和删除
class SmartGroupListItem extends StatelessWidget {
  /// 分组对象
  final BookGroup group;

  /// 分组中的书籍数量
  final int bookCount;

  /// 是否选中
  final bool selected;

  /// 点击回调
  final VoidCallback? onTap;

  const SmartGroupListItem({
    super.key,
    required this.group,
    this.bookCount = 0,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // 根据分组类型选择图标
    IconData icon;
    switch (group.groupId) {
      case BookGroup.idAll:
        icon = Icons.library_books;
        break;
      case BookGroup.idLocal:
        icon = Icons.phone_android;
        break;
      case BookGroup.idAudio:
        icon = Icons.audiotrack;
        break;
      case BookGroup.idNetNone:
        icon = Icons.cloud_off;
        break;
      case BookGroup.idLocalNone:
        icon = Icons.folder_off;
        break;
      default:
        icon = Icons.folder;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: selected
            ? colorScheme.primaryContainer.withValues(alpha: 0.5)
            : theme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: selected
            ? Border.all(color: colorScheme.primary, width: 2)
            : null,
        boxShadow: selected
            ? [
                BoxShadow(
                  color: colorScheme.primary.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        onTap: onTap,
        // 左侧：图标
        leading: Icon(
          icon,
          color: selected ? colorScheme.primary : colorScheme.onSurface,
        ),
        // 中间：分组名称
        title: Text(
          group.groupName,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colorScheme.primary : null,
          ),
        ),
        // 右侧：书籍数量
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primary
                : colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$bookCount',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: selected
                  ? colorScheme.onPrimary
                  : colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
