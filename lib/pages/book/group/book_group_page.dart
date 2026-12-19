import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/pages/book/group/book_group_edit_page.dart';
import 'package:legado_ios/pages/book/group/widgets/book_group_list_item.dart';

/// 书籍分组管理页面
///
/// 显示所有自定义分组，支持：
/// - 查看所有分组和书籍数量
/// - 添加新分组
/// - 编辑分组
/// - 删除分组
/// - 拖拽排序
/// - 切换显示状态
class BookGroupPage extends StatefulWidget {
  const BookGroupPage({super.key});

  @override
  State<BookGroupPage> createState() => _BookGroupPageState();
}

class _BookGroupPageState extends State<BookGroupPage> {
  @override
  void initState() {
    super.initState();
    // 加载分组数据
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<BookGroupProvider>().loadGroups();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('分组管理'),
        actions: [
          // 添加分组按钮
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '添加分组',
            onPressed: () => _addGroup(context),
          ),
        ],
      ),
      body: Consumer<BookGroupProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.error != null) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 64, color: colorScheme.error),
                  const SizedBox(height: 16),
                  Text(
                    provider.error!,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () => provider.loadGroups(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('重试'),
                  ),
                ],
              ),
            );
          }

          final groups = provider.groups;

          if (groups.isEmpty) {
            return _buildEmptyState(context);
          }

          return Column(
            children: [
              // 统计信息卡片
              _buildStatisticsCard(context, provider),
              // 分组列表
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.only(bottom: 80),
                  itemCount: groups.length,
                  onReorder: (oldIndex, newIndex) {
                    _onReorder(context, provider, oldIndex, newIndex);
                  },
                  itemBuilder: (context, index) {
                    final group = groups[index];
                    final bookCount = provider.getGroupBookCount(group.groupId);

                    return Dismissible(
                      key: Key('group_${group.groupId}'),
                      direction: DismissDirection.endToStart,
                      confirmDismiss: (direction) =>
                          _confirmDelete(context, group),
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        color: Colors.red,
                        child: const Icon(
                          Icons.delete,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                      child: BookGroupListItem(
                        group: group,
                        bookCount: bookCount,
                        showDragHandle: true,
                        onShowChanged: (show) {
                          provider.toggleGroupShow(group.groupId, show);
                        },
                        onEdit: () => _editGroup(context, group),
                        onDelete: () => _deleteGroup(context, provider, group),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      // 悬浮添加按钮
      floatingActionButton: Consumer<BookGroupProvider>(
        builder: (context, provider, child) {
          if (!provider.canAddGroup) {
            return const SizedBox.shrink();
          }

          return FloatingActionButton.extended(
            heroTag: 'book_group_fab',
            onPressed: () => _addGroup(context),
            icon: const Icon(Icons.add),
            label: const Text('新建分组'),
          );
        },
      ),
    );
  }

  /// 构建统计信息卡片
  Widget _buildStatisticsCard(
    BuildContext context,
    BookGroupProvider provider,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primaryContainer,
            colorScheme.primaryContainer.withValues(alpha: 0.7),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: 0.2),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceAround,
        runSpacing: 16,
        spacing: 16,
        children: [
          _buildStatItem(
            context,
            Icons.folder,
            '分组总数',
            '${provider.groupCount}',
          ),
          _buildStatItem(
            context,
            Icons.book,
            '书籍总数',
            '${provider.getGroupBookCount(BookGroup.idAll)}',
          ),
          _buildStatItem(
            context,
            Icons.visibility,
            '显示分组',
            '${provider.getVisibleGroups().length}',
          ),
        ],
      ),
    );
  }

  /// 构建统计项
  Widget _buildStatItem(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      children: [
        Icon(icon, color: colorScheme.primary, size: 28),
        const SizedBox(height: 8),
        Text(
          value,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onPrimaryContainer,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onPrimaryContainer.withValues(alpha: 0.8),
          ),
        ),
      ],
    );
  }

  /// 构建空状态
  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_off_outlined,
            size: 120,
            color: colorScheme.onSurface.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 24),
          Text(
            '还没有自定义分组',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '点击右上角 + 按钮创建第一个分组',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 32),
          FilledButton.icon(
            onPressed: () => _addGroup(context),
            icon: const Icon(Icons.add),
            label: const Text('创建分组'),
          ),
        ],
      ),
    );
  }

  /// 添加分组
  Future<void> _addGroup(BuildContext context) async {
    final provider = context.read<BookGroupProvider>();

    // 检查是否达到上限
    if (!provider.canAddGroup) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('分组已达上限（64个）'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => const BookGroupEditPage()),
    );

    if (result == true && mounted) {
      provider.loadGroups();
    }
  }

  /// 编辑分组
  Future<void> _editGroup(BuildContext context, BookGroup group) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => BookGroupEditPage(group: group)),
    );

    if (!context.mounted) return;

    if (result == true && mounted) {
      context.read<BookGroupProvider>().loadGroups();
    }
  }

  /// 确认删除
  Future<bool?> _confirmDelete(BuildContext context, BookGroup group) async {
    final provider = context.read<BookGroupProvider>();
    final bookCount = provider.getGroupBookCount(group.groupId);

    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认删除'),
        content: Text(
          bookCount > 0
              ? '删除分组「${group.groupName}」将会把该分组下的 $bookCount 本书籍移到未分组。\n\n确定要删除吗？'
              : '确定要删除分组「${group.groupName}」吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  /// 删除分组
  Future<void> _deleteGroup(
    BuildContext context,
    BookGroupProvider provider,
    BookGroup group,
  ) async {
    final confirmed = await _confirmDelete(context, group);
    if (confirmed != true) return;

    final success = await provider.deleteGroup(group.groupId);

    if (!context.mounted) return;

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? '分组已删除' : provider.error ?? '删除失败'),
          backgroundColor: success ? Colors.green : Colors.red,
        ),
      );
    }
  }

  /// 拖拽排序
  void _onReorder(
    BuildContext context,
    BookGroupProvider provider,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }

    final groups = List<BookGroup>.from(provider.groups);
    final item = groups.removeAt(oldIndex);
    groups.insert(newIndex, item);

    provider.updateGroupsOrder(groups);
  }
}
