import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/pages/book/group/widgets/book_group_list_item.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// 书籍分组选择对话框
///
/// 用于在书架界面快速切换分组显示
/// 包含智能分组（全部、本地、音频等）和自定义分组
class BookGroupDialog extends StatefulWidget {
  /// 当前选中的分组ID
  final int? currentGroupId;

  /// 分组选择回调
  final ValueChanged<int>? onGroupSelected;

  const BookGroupDialog({super.key, this.currentGroupId, this.onGroupSelected});

  @override
  State<BookGroupDialog> createState() => _BookGroupDialogState();
}

class _BookGroupDialogState extends State<BookGroupDialog> {
  int? _selectedGroupId;

  @override
  void initState() {
    super.initState();
    _selectedGroupId = widget.currentGroupId ?? BookGroup.idAll;

    // 加载分组数据
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<BookGroupProvider>();
      provider.loadGroups();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Dialog(
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 500,
          maxHeight: ResponsiveUtils.resolvePanelHeight(
            context,
            factor: 0.72,
            minHeight: 320,
            maxHeight: 600,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 标题栏
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.primary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.folder_special, color: colorScheme.onPrimary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '选择分组',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭分组选择',
                    icon: Icon(Icons.close, color: colorScheme.onPrimary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            // 分组列表
            Flexible(
              child: Consumer<BookGroupProvider>(
                builder: (context, provider, child) {
                  if (provider.isLoading) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32.0),
                        child: CircularProgressIndicator(),
                      ),
                    );
                  }

                  if (provider.error != null) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.error_outline,
                              size: 48,
                              color: colorScheme.error,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              provider.error!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.error,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: () => provider.loadGroups(),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final smartGroups = provider.getSmartGroups();
                  final customGroups = provider
                      .getVisibleGroups(); // 只显示show=true的分组

                  return ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      // 智能分组区域
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text(
                          '智能分组',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ...smartGroups.map((group) {
                        final bookCount = provider.getGroupBookCount(
                          group.groupId,
                        );
                        return SmartGroupListItem(
                          group: group,
                          bookCount: bookCount,
                          selected: _selectedGroupId == group.groupId,
                          onTap: () {
                            setState(() {
                              _selectedGroupId = group.groupId;
                            });
                          },
                        );
                      }),
                      // 自定义分组区域
                      if (customGroups.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Text(
                            '自定义分组',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.6,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        ...customGroups.map((group) {
                          final bookCount = provider.getGroupBookCount(
                            group.groupId,
                          );
                          return SmartGroupListItem(
                            group: group,
                            bookCount: bookCount,
                            selected: _selectedGroupId == group.groupId,
                            onTap: () {
                              setState(() {
                                _selectedGroupId = group.groupId;
                              });
                            },
                          );
                        }),
                      ],
                    ],
                  );
                },
              ),
            ),
            // 底部按钮
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outline.withValues(alpha: 0.2),
                    width: 1,
                  ),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 380;
                  final manageButton = TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      // 导航到分组管理页面
                      // 这里需要在集成时实现导航逻辑
                    },
                    icon: const Icon(Icons.settings),
                    label: const Text('管理分组'),
                  );
                  final cancelButton = TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  );
                  final confirmButton = FilledButton(
                    onPressed: () {
                      if (_selectedGroupId != null) {
                        widget.onGroupSelected?.call(_selectedGroupId!);
                      }
                      Navigator.of(context).pop(_selectedGroupId);
                    },
                    child: const Text('确定'),
                  );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: manageButton,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            cancelButton,
                            const SizedBox(width: 8),
                            confirmButton,
                          ],
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      manageButton,
                      const Spacer(),
                      cancelButton,
                      const SizedBox(width: 8),
                      confirmButton,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 显示分组选择对话框的便捷方法
///
/// [context] 上下文
/// [currentGroupId] 当前选中的分组ID
/// [onGroupSelected] 分组选择回调
/// 返回选中的分组ID
Future<int?> showBookGroupDialog(
  BuildContext context, {
  int? currentGroupId,
  ValueChanged<int>? onGroupSelected,
}) {
  return showDialog<int>(
    context: context,
    builder: (context) => BookGroupDialog(
      currentGroupId: currentGroupId,
      onGroupSelected: onGroupSelected,
    ),
  );
}
