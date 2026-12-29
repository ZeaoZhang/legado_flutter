import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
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
      if (mounted) context.read<BookGroupProvider>().loadGroups();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BookGroupProvider>();
    final groups = provider.groups;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分组管理'),
        actions: [
          if (groups.isNotEmpty && provider.canAddGroup)
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: '添加分组',
              onPressed: () => _addGroup(context),
            ),
        ],
      ),
      body: SafeArea(top: false, child: _buildContent(context, provider)),
    );
  }

  Widget _buildContent(BuildContext context, BookGroupProvider provider) {
    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.error != null) {
      return AppStatusPanel(
        icon: Icons.error_outline,
        iconColor: Theme.of(context).colorScheme.error,
        title: '加载分组失败',
        message: provider.error,
        children: [
          const SizedBox(height: 16),
          FilledButton(onPressed: provider.loadGroups, child: const Text('重试')),
        ],
      );
    }
    final groups = provider.groups;
    if (groups.isEmpty) {
      return AppStatusPanel(
        icon: Icons.folder_outlined,
        title: '还没有自定义分组',
        message: '创建分组，按自己的方式整理书架。',
        children: [
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _addGroup(context),
            icon: const Icon(Icons.add),
            label: const Text('创建分组'),
          ),
        ],
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ReorderableListView.builder(
          padding: const EdgeInsets.only(bottom: 16),
          header: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Text(
              '共 ${groups.length} 个分组 · 已显示 ${provider.getVisibleGroups().length} 个 · ${provider.getGroupBookCount(BookGroup.idAll)} 本书',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          itemCount: groups.length,
          buildDefaultDragHandles: false,
          onReorder: (from, to) => _onReorder(context, provider, from, to),
          itemBuilder: (context, index) {
            final group = groups[index];
            return Dismissible(
              key: ValueKey(group.groupId),
              direction: DismissDirection.endToStart,
              confirmDismiss: (_) async {
                // 仅在数据库删除成功后由 Provider 移除列表项。
                await _deleteGroup(context, provider, group);
                return false;
              },
              background: Container(
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(end: 28),
                color: scheme.error,
                child: Icon(Icons.delete_outline, color: scheme.onError),
              ),
              child: BookGroupListItem(
                group: group,
                bookCount: provider.getGroupBookCount(group.groupId),
                dragIndex: index,
                onShowChanged: (show) =>
                    provider.toggleGroupShow(group.groupId, show),
                onEdit: () => _editGroup(context, group),
                onDelete: () => _deleteGroup(context, provider, group),
              ),
            );
          },
        ),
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

    if (!context.mounted) return;
    final success = await provider.deleteGroup(group.groupId);

    if (!mounted) return;
    ScaffoldMessenger.of(this.context).showSnackBar(
      SnackBar(content: Text(success ? '分组已删除' : provider.error ?? '删除失败')),
    );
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
