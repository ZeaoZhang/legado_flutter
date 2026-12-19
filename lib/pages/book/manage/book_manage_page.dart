import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/book_manage_provider.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/pages/book/manage/widgets/book_manage_item.dart';
import 'package:legado_ios/pages/book/manage/widgets/book_manage_action_bar.dart';
import 'package:legado_ios/pages/book/manage/widgets/sort_filter_dialog.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 书架管理页面
/// 支持批量操作、排序、筛选等功能
class BookManagePage extends StatefulWidget {
  final int? initialGroupId;

  const BookManagePage({super.key, this.initialGroupId});

  @override
  State<BookManagePage> createState() => _BookManagePageState();
}

class _BookManagePageState extends State<BookManagePage> {
  late BookManageProvider _provider;
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;

  @override
  void initState() {
    super.initState();
    _provider = BookManageProvider(databaseService: DatabaseService());
    _initializeData();
  }

  Future<void> _initializeData() async {
    await _provider.initialize(groupId: widget.initialGroupId);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _provider,
      child: Scaffold(
        appBar: _buildAppBar(),
        body: _buildBody(),
        bottomNavigationBar: _buildBottomBar(),
      ),
    );
  }

  /// 构建 AppBar
  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: _isSearching ? _buildSearchField() : const Text('书架管理'),
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      actions: _buildActions(),
    );
  }

  /// 构建搜索输入框
  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      autofocus: true,
      decoration: const InputDecoration(
        hintText: '搜索书名或作者',
        border: InputBorder.none,
      ),
      onChanged: (value) {
        _provider.setSearchKeyword(value);
      },
    );
  }

  /// 构建操作按钮
  List<Widget> _buildActions() {
    if (_isSearching) {
      return [
        IconButton(
          tooltip: '关闭搜索',
          icon: const Icon(Icons.close),
          onPressed: () {
            setState(() {
              _isSearching = false;
              _searchController.clear();
              _provider.setSearchKeyword('');
            });
          },
        ),
      ];
    }

    return [
      // 全选/反选按钮
      Consumer<BookManageProvider>(
        builder: (context, provider, _) {
          return IconButton(
            icon: Icon(
              provider.isAllSelected ? Icons.deselect : Icons.select_all,
            ),
            tooltip: provider.isAllSelected ? '反选' : '全选',
            onPressed: () {
              if (provider.isAllSelected) {
                provider.invertSelection();
              } else {
                provider.selectAll();
              }
            },
          );
        },
      ),

      // 排序筛选按钮
      IconButton(
        icon: const Icon(Icons.filter_list),
        tooltip: '排序和筛选',
        onPressed: _showSortFilterDialog,
      ),

      // 搜索按钮
      IconButton(
        icon: const Icon(Icons.search),
        tooltip: '搜索',
        onPressed: () {
          setState(() {
            _isSearching = true;
          });
        },
      ),
    ];
  }

  /// 构建主体内容
  Widget _buildBody() {
    return Consumer<BookManageProvider>(
      builder: (context, provider, _) {
        if (provider.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        if (provider.error != null) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: AppColorTokens.of(context).error,
                ),
                const SizedBox(height: 16),
                Text('加载失败: ${provider.error}'),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => provider.loadBooks(),
                  child: const Text('重试'),
                ),
              ],
            ),
          );
        }

        if (provider.books.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.book_outlined,
                  size: 64,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  '没有找到书籍',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                if (provider.searchKeyword.isNotEmpty ||
                    provider.filterGroupId != null ||
                    provider.filterOrigin != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      provider.clearFilters();
                      _searchController.clear();
                    },
                    child: const Text('清除筛选条件'),
                  ),
                ],
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () => provider.loadBooks(),
          child: ListView.builder(
            itemCount: provider.books.length,
            itemBuilder: (context, index) {
              final book = provider.books[index];
              return BookManageItem(
                book: book,
                isSelected: provider.isBookSelected(book.bookUrl),
                onTap: () => provider.toggleBookSelection(book.bookUrl),
                onLongPress: () => _showBookDetails(book),
              );
            },
          ),
        );
      },
    );
  }

  /// 构建底部操作栏
  Widget _buildBottomBar() {
    return Consumer<BookManageProvider>(
      builder: (context, provider, _) {
        return BookManageActionBar(
          selectedCount: provider.selectedCount,
          onMoveToGroup: () => _showMoveToGroupDialog(),
          onDelete: () => _showDeleteConfirmDialog(),
          onCache: () => _batchCacheBooks(),
          onClearCache: () => _showClearCacheConfirmDialog(),
          onMore: () => _showMoreActions(),
        );
      },
    );
  }

  /// 显示排序筛选对话框
  Future<void> _showSortFilterDialog() async {
    final result = await SortFilterDialog.show(
      context,
      sortType: _provider.sortType,
      sortAscending: _provider.sortAscending,
      groupId: _provider.filterGroupId,
      origin: _provider.filterOrigin,
      typeFilter: _provider.typeFilter,
      statusFilter: _provider.statusFilter,
      groups: _provider.groups,
      origins: _provider.getUniqueOrigins(),
    );

    if (result != null) {
      _provider.setSortType(
        result['sortType'],
        ascending: result['sortAscending'],
      );
      _provider.setGroupFilter(result['groupId']);
      _provider.setOriginFilter(result['origin']);
      _provider.setTypeFilter(result['typeFilter']);
      _provider.setStatusFilter(result['statusFilter']);
    }
  }

  /// 显示移动到分组对话框
  Future<void> _showMoveToGroupDialog() async {
    final groups = _provider.groups;

    final selectedGroup = await showDialog<BookGroup>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移动到分组'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: groups.length,
            itemBuilder: (context, index) {
              final group = groups[index];
              return ListTile(
                title: Text(group.groupName),
                onTap: () => Navigator.pop(context, group),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );

    if (selectedGroup != null) {
      final success = await _provider.batchMoveToGroup(selectedGroup.groupId);
      if (mounted) {
        _showResultSnackBar(success, '已移动到 ${selectedGroup.groupName}', '移动失败');
      }
    }
  }

  /// 显示删除确认对话框
  Future<void> _showDeleteConfirmDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除书籍'),
        content: Text('确定要删除选中的 ${_provider.selectedCount} 本书籍吗?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('仅删除书籍'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('删除书籍和缓存'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final success = await _provider.batchDeleteBooks(deleteCompletely: true);
      if (mounted) {
        _showResultSnackBar(success, '删除成功', '删除失败');
      }
    }
  }

  /// 批量缓存书籍
  Future<void> _batchCacheBooks() async {
    final success = await _provider.batchCacheBooks();
    if (mounted) {
      _showResultSnackBar(success, '已开始缓存', '缓存失败');
    }
  }

  /// 显示清除缓存确认对话框
  Future<void> _showClearCacheConfirmDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除缓存'),
        content: Text('确定要清除选中的 ${_provider.selectedCount} 本书籍的缓存吗?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final success = await _provider.batchClearCache();
      if (mounted) {
        _showResultSnackBar(success, '清除成功', '清除失败');
      }
    }
  }

  /// 显示更多操作
  Future<void> _showMoreActions() async {
    await BookManageMoreActionsSheet.show(
      context,
      onUpdateInfo: () async {
        final success = await _provider.batchUpdateBooksInfo();
        if (mounted) {
          _showResultSnackBar(success, '已开始更新', '更新失败');
        }
      },
      onExport: () {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('导出功能开发中')));
      },
      onChangeBookSource: () {
        _handleBatchChangeSource();
      },
    );
  }

  /// 批量更换书源
  Future<void> _handleBatchChangeSource() async {
    final selectedBooks = _provider.selectedBooks;
    if (selectedBooks.isEmpty) {
      return;
    }

    // 目前采用逐本处理的方式：依次打开换源页面，让用户确认
    // 以减少一次性大批量切换带来的复杂度
    for (final book in selectedBooks) {
      if (!mounted) return;
      final newBook = await context.pushToChangeSource(book);

      if (newBook != null && mounted) {
        _showResultSnackBar(true, '已为《${book.name}》更换书源', '更换书源失败');
      }
    }

    // 刷新列表
    if (mounted) {
      await _provider.loadBooks();
    }
  }

  /// 显示书籍详情
  void _showBookDetails(Book book) {
    context.goToBookInfo(book);
  }

  /// 显示操作结果提示
  void _showResultSnackBar(bool success, String successMsg, String errorMsg) {
    final colorTokens = AppColorTokens.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(success ? successMsg : errorMsg),
        backgroundColor: success ? colorTokens.success : colorTokens.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
