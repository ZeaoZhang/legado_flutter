import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/providers/bookmark_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 书签列表页面
/// iOS 原生风格设计
class BookmarkPage extends StatefulWidget {
  /// 书名（可选，如果提供则只显示该书的书签）
  final String? bookName;

  /// 作者（可选）
  final String? bookAuthor;

  const BookmarkPage({super.key, this.bookName, this.bookAuthor});

  @override
  State<BookmarkPage> createState() => _BookmarkPageState();
}

class _BookmarkPageState extends State<BookmarkPage> {
  BookmarkProvider? _provider;
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isInitialized) {
      _isInitialized = true;
      final databaseService = context.read<DatabaseService>();
      _provider = BookmarkProvider(databaseService: databaseService);
      _loadBookmarks();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _provider?.dispose();
    super.dispose();
  }

  /// 加载书签
  Future<void> _loadBookmarks() async {
    await _provider?.loadBookmarks(
      bookName: widget.bookName,
      bookAuthor: widget.bookAuthor,
    );
  }

  /// 刷新书签列表
  Future<void> _refreshBookmarks() async {
    await _loadBookmarks();
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    // Provider 尚未初始化时，显示加载状态
    if (provider == null) {
      return Scaffold(
        backgroundColor: backgroundColor,
        body: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('书签'),
              backgroundColor: backgroundColor,
              border: null,
              leading: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  }
                },
                child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
              ),
            ),
            const SliverFillRemaining(
              child: Center(child: CupertinoActivityIndicator(radius: 14)),
            ),
          ],
        ),
      );
    }

    return ChangeNotifierProvider.value(
      value: provider,
      child: Scaffold(
        backgroundColor: backgroundColor,
        body: Consumer<BookmarkProvider>(
          builder: (context, provider, child) {
            return CustomScrollView(
              slivers: [
                // 导航栏
                _buildNavigationBar(context, provider, backgroundColor, tokens),
                // 搜索栏（搜索模式下显示）
                if (_isSearching)
                  SliverToBoxAdapter(
                    child: _buildSearchBar(provider, tokens),
                  ),
                // 内容
                if (provider.isLoading)
                  const SliverFillRemaining(
                    child: Center(
                      child: CupertinoActivityIndicator(radius: 14),
                    ),
                  )
                else if (provider.errorMessage != null)
                  SliverFillRemaining(
                    child: _buildErrorWidget(provider, tokens),
                  )
                else if (provider.bookmarkCount == 0)
                  SliverFillRemaining(child: _buildEmptyState())
                else
                  _buildBookmarkList(provider, tokens),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildNavigationBar(
    BuildContext context,
    BookmarkProvider provider,
    Color backgroundColor,
    AppColorTokens tokens,
  ) {
    if (provider.isSelectionMode) {
      return CupertinoSliverNavigationBar(
        largeTitle: Text('已选择 ${provider.selectedCount} 个'),
        backgroundColor: backgroundColor,
        border: null,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => provider.toggleSelectionMode(),
          child: const Icon(CupertinoIcons.xmark, semanticLabel: '退出选择'),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => provider.toggleSelectAll(),
              child: Icon(
                provider.isAllSelected
                    ? CupertinoIcons.checkmark_square_fill
                    : CupertinoIcons.square,
                semanticLabel: provider.isAllSelected ? '取消全选' : '全选',
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: provider.selectedCount > 0
                  ? _confirmDeleteSelected
                  : null,
              child: Icon(
                CupertinoIcons.trash,
                semanticLabel: '删除选中的书签',
                color: provider.selectedCount > 0
                    ? tokens.error
                    : tokens.systemGray3,
              ),
            ),
          ],
        ),
      );
    }

    return CupertinoSliverNavigationBar(
      largeTitle: Text('书签 (${provider.bookmarkCount})'),
      backgroundColor: backgroundColor,
      border: null,
      leading: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          }
        },
        child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () {
              setState(() {
                _isSearching = !_isSearching;
                if (!_isSearching) {
                  _searchController.clear();
                  provider.clearSearch();
                }
              });
            },
            child: Icon(
              _isSearching
                  ? CupertinoIcons.xmark_circle
                  : CupertinoIcons.search,
              semanticLabel: _isSearching ? '关闭搜索' : '搜索书签',
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => _showSortSheet(provider),
            child: const Icon(CupertinoIcons.sort_down, semanticLabel: '排序书签'),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => _showMoreSheet(provider),
            child: const Icon(CupertinoIcons.ellipsis_circle, semanticLabel: '更多书签操作'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(
    BookmarkProvider provider,
    AppColorTokens tokens,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: tokens.cardBackground,
      child: CupertinoSearchTextField(
        controller: _searchController,
        placeholder: '搜索书签...',
        autofocus: true,
        onChanged: (value) => provider.searchBookmarks(value),
        onSuffixTap: () {
          _searchController.clear();
          provider.clearSearch();
        },
      ),
    );
  }

  Widget _buildBookmarkList(
    BookmarkProvider provider,
    AppColorTokens tokens,
  ) {
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final bookmark = provider.bookmarks[index];
        return _buildBookmarkItem(bookmark, provider, tokens);
      }, childCount: provider.bookmarks.length),
    );
  }

  Widget _buildBookmarkItem(
    Bookmark bookmark,
    BookmarkProvider provider,
    AppColorTokens tokens,
  ) {
    final isSelected = provider.isBookmarkSelected(bookmark.time);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
        border: isSelected ? Border.all(color: tokens.primary, width: 2) : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if (provider.isSelectionMode) {
              provider.toggleBookmarkSelection(bookmark.time);
            } else {
              _jumpToBookmark(bookmark);
            }
          },
          onLongPress: () {
            if (!provider.isSelectionMode) {
              provider.toggleSelectionMode();
              provider.toggleBookmarkSelection(bookmark.time);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                // 左侧图标或选择框
                if (provider.isSelectionMode)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Icon(
                      isSelected
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      semanticLabel: isSelected ? '已选择' : '未选择',
                      color: isSelected ? tokens.primary : tokens.systemGray3,
                      size: 24,
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _buildIcon(
                      CupertinoIcons.bookmark_fill,
                      tokens.warning,
                    ),
                  ),
                // 内容
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bookmark.chapterName,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (bookmark.content.isNotEmpty)
                        Text(
                          bookmark.content,
                          style: TextStyle(
                            fontSize: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            bookmark.bookName,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            _formatTime(bookmark.time),
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // 右侧更多操作
                if (!provider.isSelectionMode)
                  IconButton(
                    tooltip: '书签操作',
                    onPressed: () => _showBookmarkActions(bookmark, provider),
                    icon: const Icon(CupertinoIcons.ellipsis),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            CupertinoIcons.bookmark,
            size: 64,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            '暂无书签',
            style: TextStyle(
              fontSize: 18,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '在阅读时添加书签',
            style: TextStyle(
              fontSize: 14,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorWidget(
    BookmarkProvider provider,
    AppColorTokens tokens,
  ) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 64,
            color: tokens.error.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 16),
          Text(
            provider.errorMessage ?? '加载失败',
            style: TextStyle(
              fontSize: 16,
              color: Theme.of(context).colorScheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          CupertinoButton.filled(
            onPressed: _refreshBookmarks,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildIcon(IconData icon, Color color) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(icon, color: Colors.white, size: 18),
    );
  }

  String _formatTime(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays == 0) {
      return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}天前';
    } else {
      return '${date.month}/${date.day}';
    }
  }

  // ========== Action Sheets ==========

  void _showSortSheet(BookmarkProvider provider) {
    final tokens = AppColorTokens.of(context);
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('排序方式'),
        actions: [
          _buildSortAction(
            provider,
            '按时间排序（最新）',
            BookmarkSortType.timeDesc,
            tokens,
          ),
          _buildSortAction(
            provider,
            '按时间排序（最早）',
            BookmarkSortType.timeAsc,
            tokens,
          ),
          _buildSortAction(
            provider,
            '按章节排序（正序）',
            BookmarkSortType.chapterAsc,
            tokens,
          ),
          _buildSortAction(
            provider,
            '按章节排序（倒序）',
            BookmarkSortType.chapterDesc,
            tokens,
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  Widget _buildSortAction(
    BookmarkProvider provider,
    String title,
    BookmarkSortType sortType,
    AppColorTokens tokens,
  ) {
    final isSelected = provider.sortType == sortType;
    return CupertinoActionSheetAction(
      onPressed: () {
        provider.changeSortType(sortType);
        Navigator.pop(context);
      },
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (isSelected)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(
                CupertinoIcons.checkmark,
                size: 18,
                color: tokens.primary,
              ),
            ),
          Text(
            title,
            style: TextStyle(color: isSelected ? tokens.primary : null),
          ),
        ],
      ),
    );
  }

  void _showMoreSheet(BookmarkProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              provider.toggleSelectionMode();
            },
            child: const Text('多选模式'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              _confirmDeleteAll();
            },
            child: const Text('删除全部'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  void _showBookmarkActions(Bookmark bookmark, BookmarkProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(bookmark.chapterName),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _jumpToBookmark(bookmark);
            },
            child: const Text('跳转到此位置'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _editBookmark(bookmark);
            },
            child: const Text('编辑书签'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              _deleteBookmark(bookmark);
            },
            child: const Text('删除'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  // ========== Actions ==========

  void _jumpToBookmark(Bookmark bookmark) {
    Navigator.pop(context, {
      'chapterIndex': bookmark.chapterIndex,
      'chapterPos': bookmark.chapterPos,
    });
  }

  Future<void> _editBookmark(Bookmark bookmark) async {
    final result = await context.pushToBookmarkEdit(bookmark);

    if (result != null) {
      final success = await _provider!.updateBookmark(result);
      if (mounted) {
        _showToast(success ? '书签更新成功' : '书签更新失败');
      }
    }
  }

  Future<void> _deleteBookmark(Bookmark bookmark) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除书签 "${bookmark.chapterName}" 吗？'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final success = await _provider!.deleteBookmark(bookmark.time);
      if (mounted) {
        _showToast(success ? '书签已删除' : '删除失败');
      }
    }
  }

  void _confirmDeleteAll() {
    final provider = _provider!;
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: const Text('确定要删除所有书签吗？此操作不可恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(context);
              final count = await provider.deleteAllBookmarks();
              if (mounted) {
                _showToast('已删除 $count 个书签');
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteSelected() {
    final provider = _provider!;
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除选中的 ${provider.selectedCount} 个书签吗？'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(context);
              final count = await provider.deleteSelectedBookmarks();
              if (mounted) {
                _showToast('已删除 $count 个书签');
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _showToast(String message) {
    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) {
        Future.delayed(const Duration(seconds: 2), () {
          if (dialogContext.mounted && Navigator.canPop(dialogContext)) {
            Navigator.pop(dialogContext);
          }
        });
        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.only(bottom: 100),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        );
      },
    );
  }
}
