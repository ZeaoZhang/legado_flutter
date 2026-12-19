import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:provider/provider.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/pages/welcome/local_reading_sample.dart';
import 'package:legado_ios/pages/welcome/first_read_actions.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/book_reading_label.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/widgets/common/book_cover_card.dart';
import 'package:legado_ios/widgets/common/scrollbar_list_wrapper.dart';
import 'package:legado_ios/widgets/common/selection_sliver_bar.dart';

/// 书架主页面
/// iOS 原生风格设计
class BookshelfMainPage extends StatefulWidget {
  const BookshelfMainPage({super.key, this.standalone = false});

  final bool standalone;

  @override
  State<BookshelfMainPage> createState() => _BookshelfMainPageState();
}

class _BookshelfMainPageState extends State<BookshelfMainPage>
    with AutomaticKeepAliveClientMixin {
  // 布局模式：grid / list
  bool _isGridMode = true;
  bool _openingSample = false;

  GoRouterDelegate? _routerDelegate;
  bool _hasReader = false;

  // 滚动控制器
  final ScrollController _scrollController = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<BookGroupProvider>().loadGroups();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final delegate = GoRouter.maybeOf(context)?.routerDelegate;
    if (identical(delegate, _routerDelegate)) return;
    _routerDelegate?.removeListener(_onReaderRoutesChanged);
    _routerDelegate = delegate;
    _hasReader = _readerInStack;
    delegate?.addListener(_onReaderRoutesChanged);
  }

  // The media dispatcher replaces its route. Observe the router stack so the
  // refresh happens when the reader closes, including from inside a root tab.
  bool get _readerInStack =>
      _routerDelegate?.currentConfiguration.matches.any(
        (match) => switch (match.route) {
          GoRoute(
            path: AppRouter.reading ||
                AppRouter.audioReader ||
                AppRouter.videoReader,
          ) =>
            true,
          _ => false,
        },
      ) ??
      false;

  void _onReaderRoutesChanged() {
    final hadReader = _hasReader;
    _hasReader = _readerInStack;
    if (hadReader && !_hasReader) {
      context.read<BookshelfProvider>().reloadAfterReading();
    }
  }

  @override
  void dispose() {
    _routerDelegate?.removeListener(_onReaderRoutesChanged);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Consumer<BookshelfProvider>(
      builder: (context, provider, child) {
        final isSelecting = provider.isSelecting;
        final wide = MediaQuery.sizeOf(context).width >= 760;
        final showBack =
            widget.standalone &&
            !isSelecting &&
            (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);

        return Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: _isGridMode ? 1040 : 720),
              child: ScrollbarListWrapper(
                controller: _scrollController,
                thumbVisibility: false,
                thickness: wide ? 6 : 3,
                child: CustomScrollView(
                  controller: _scrollController,
                  slivers: [
                    isSelecting
                        ? _buildSelectionAppBar(context, provider)
                        : _buildTitle(context, provider, showBack),
                    _buildContent(context),
                  ],
                ),
              ),
            ),
          ),
          // 多选模式下显示底部工具栏
          bottomNavigationBar: isSelecting
              ? _buildSelectionBottomBar(context, provider)
              : null,
        );
      },
    );
  }

  Widget _buildTitle(
    BuildContext context,
    BookshelfProvider shelf,
    bool showBack,
  ) {
    return CupertinoSliverNavigationBar(
      automaticallyImplyLeading: false,
      transitionBetweenRoutes: false,
      leading: showBack ? const BackButton() : null,
      largeTitle: const Text('书架'),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      border: null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '搜索',
            onPressed: () => _navigateToSearch(context),
            icon: const Icon(CupertinoIcons.search),
          ),
          Consumer<BookGroupProvider>(
            builder: (context, provider, _) {
              final groups = provider.groups.where(
                (group) => group.groupId != BookGroup.idAll,
              );
              if (groups.isEmpty) return const SizedBox.shrink();
              return PopupMenuButton<int>(
                tooltip: '书架分组',
                icon: const Icon(CupertinoIcons.folder),
                onSelected: shelf.switchGroup,
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: BookGroup.idAll,
                    checked: shelf.currentGroupId == BookGroup.idAll,
                    child: const Text('全部'),
                  ),
                  for (final group in groups)
                    CheckedPopupMenuItem(
                      value: group.groupId,
                      checked: shelf.currentGroupId == group.groupId,
                      child: Text(group.groupName),
                    ),
                ],
              );
            },
          ),
          IconButton(
            tooltip: '更多操作',
            onPressed: () => _showMoreOptions(context),
            icon: const Icon(CupertinoIcons.ellipsis),
          ),
        ],
      ),
    );
  }

  /// 构建多选模式导航栏
  Widget _buildSelectionAppBar(
    BuildContext context,
    BookshelfProvider provider,
  ) {
    final allSelected = provider.selectedCount == provider.bookCount;
    return SelectionSliverBar(
      count: provider.selectedCount,
      allSelected: allSelected,
      onCancel: provider.exitSelectionMode,
      onToggleAll: allSelected
          ? provider.deselectAllBooks
          : provider.selectAllBooks,
    );
  }

  /// 构建书架内容
  Widget _buildContent(BuildContext context) {
    return Consumer<BookshelfProvider>(
      builder: (context, provider, child) {
        if (provider.isLoading) {
          return const SliverFillRemaining(
            child: Center(child: CupertinoActivityIndicator(radius: 14)),
          );
        }

        if (provider.error != null) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: _buildErrorView(context, provider),
          );
        }

        final books = provider.books;
        if (books.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: _buildEmptyView(provider),
          );
        }

        // 计算底部 padding，避免内容被底部导航栏遮挡
        final bottomPadding =
            kBottomNavigationBarHeight +
            MediaQuery.of(context).padding.bottom +
            16;

        // 新导入的书也可能带时间戳，只把有实际阅读位置的书移到首位。
        final recent = provider.sortType == 'lastReadTime'
            ? books.indexWhere(
                (book) =>
                    book.durChapterTime > 0 &&
                    book.readingPositionLabel() != null &&
                    provider.getBookFileStatus(book.bookUrl) != false,
              )
            : -1;
        Book bookAt(int index) {
          if (recent <= 0 || index > recent) return books[index];
          return books[index == 0 ? recent : index - 1];
        }

        return SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding),
          sliver: _isGridMode
              ? _buildGridView(context, books.length, bookAt)
              : SliverList.builder(
                  itemCount: books.length,
                  itemBuilder: (context, index) =>
                      _bookRow(context, provider, bookAt(index)),
                ),
        );
      },
    );
  }

  Widget _buildGridView(
    BuildContext context,
    int count,
    Book Function(int) bookAt,
  ) {
    final provider = context.read<BookshelfProvider>();
    return SliverLayoutBuilder(
      builder: (context, constraints) => SliverGrid(
        gridDelegate: BookCoverCard.gridDelegate(
          context,
          constraints.crossAxisExtent,
          reserveStatus: true,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final book = bookAt(index);
          return BookCoverCard(
            coverUrl: _coverUrl(book),
            title: book.name,
            author: book.author,
            hasUpdate: book.lastCheckCount > 0,
            readingPosition: book.readingPositionLabel(compact: true),
            selected: provider.isSelecting
                ? provider.isBookSelected(book.bookUrl)
                : null,
            onTap: () => _activateBook(context, provider, book),
            onLongPress: () =>
                _activateBook(context, provider, book, showOptions: true),
          );
        }, childCount: count),
      ),
    );
  }

  Widget _bookRow(BuildContext context, BookshelfProvider provider, Book book) {
    final position = book.readingPositionLabel();
    return Semantics(
      button: true,
      child: BookListTile(
        coverUrl: _coverUrl(book),
        title: book.name,
        author: book.author,
        latestChapter: _latestUpdate(book),
        lastReadInfo: position,
        unreadCount: position == null ? 0 : book.unreadChapterCount,
        hasUpdate: book.lastCheckCount > 0,
        selected: provider.isSelecting
            ? provider.isBookSelected(book.bookUrl)
            : null,
        onTap: () => _activateBook(context, provider, book),
        onLongPress: () =>
            _activateBook(context, provider, book, showOptions: true),
      ),
    );
  }

  String? _coverUrl(Book book) {
    final customCover = book.customCoverUrl;
    return customCover != null && customCover.trim().isNotEmpty
        ? customCover
        : book.coverUrl;
  }

  void _activateBook(
    BuildContext context,
    BookshelfProvider provider,
    Book book, {
    bool showOptions = false,
  }) {
    if (provider.isSelecting) {
      provider.toggleBookSelection(book.bookUrl);
    } else if (showOptions) {
      _showBookOptions(context, book);
    } else {
      _openBook(context, book);
    }
  }

  Widget _buildEmptyView(BookshelfProvider shelf) {
    final isAll = shelf.currentGroupId == BookGroup.idAll;
    final missing = shelf.hideMissingFileBooks && shelf.allBookCount > 0;
    return AppStatusPanel(
      icon: CupertinoIcons.book,
      title: missing
          ? '找不到本地文件'
          : isAll
          ? '暂无书籍'
          : '此分组没有书籍',
      message: missing ? '请确认文件仍可访问，或重新选择文件导入。' : null,
      children: [
        if (missing) ...[
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _openingSample ? null : () => _navigateToImport(context),
            child: const Text('从文件导入'),
          ),
        ],
        if (isAll || missing) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: _openingSample ? null : _readSample,
            child: const Text('试读《${LocalReadingSample.title}》'),
          ),
          if (_openingSample) const CupertinoActivityIndicator(),
        ],
      ],
    );
  }

  Future<void> _readSample() async {
    if (_openingSample) return;
    setState(() => _openingSample = true);
    try {
      final book = await prepareLocalReadingSample(context);
      if (mounted) _openBook(context, book);
    } catch (error, stack) {
      AppLogger.instance.error('无法打开本地示例', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时无法打开示例，请重试')));
      }
    } finally {
      if (mounted) setState(() => _openingSample = false);
    }
  }

  /// 错误视图
  Widget _buildErrorView(BuildContext context, BookshelfProvider provider) {
    final colorScheme = Theme.of(context).colorScheme;
    final errorText = provider.error ?? '';
    IconData icon = CupertinoIcons.exclamationmark_circle;
    String title = '加载失败';

    if (errorText.contains('timeout') || errorText.contains('超时')) {
      icon = CupertinoIcons.clock;
      title = '请求超时';
    } else if (errorText.contains('network') ||
        errorText.contains('网络') ||
        errorText.contains('SocketException')) {
      icon = CupertinoIcons.wifi_slash;
      title = '网络连接失败';
    }

    return AppStatusPanel(
      icon: icon,
      iconColor: colorScheme.error,
      title: title,
      message: '无法打开书架。你可以重新加载。',
      children: [
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => provider.loadBooks(),
          child: const Text('重试'),
        ),
      ],
    );
  }

  String? _latestUpdate(Book book) {
    final title = book.latestChapterTitle?.trim() ?? '';
    final time = _formatUpdateTime(book.latestChapterTime);
    if (title.isEmpty) return time == null ? null : '$time更新';
    return time == null ? '最新 · $title' : '最新 · $title · $time';
  }

  String? _formatUpdateTime(int? timestamp) {
    if (timestamp == null || timestamp == 0) return null;
    final dateTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inMinutes < 1) {
      return '刚刚';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}分钟前';
    } else if (difference.inDays < 1) {
      return '${difference.inHours}小时前';
    } else if (difference.inDays < 30) {
      return '${difference.inDays}天前';
    } else {
      return '${dateTime.month}月${dateTime.day}日';
    }
  }

  /// 显示更多选项
  Future<void> _showMoreOptions(BuildContext context) async {
    // 在 await 之前捕获 provider 引用
    final bookshelfProvider = context.read<BookshelfProvider>();

    final value = await showIOSActionSheet<String>(
      context: context,
      actions: [
        const IOSActionSheetAction(
          label: '编辑',
          value: 'edit',
          icon: CupertinoIcons.pencil,
        ),
        IOSActionSheetAction(
          label: _isGridMode ? '列表视图' : '网格视图',
          value: 'layout',
          icon: _isGridMode
              ? CupertinoIcons.list_bullet
              : CupertinoIcons.square_grid_2x2,
        ),
        const IOSActionSheetAction(
          label: '排序',
          value: 'sort',
          icon: CupertinoIcons.arrow_up_arrow_down,
        ),
        const IOSActionSheetAction(
          label: '分组管理',
          value: 'group',
          icon: CupertinoIcons.folder,
        ),
        const IOSActionSheetAction(
          label: '导入书籍',
          value: 'import',
          icon: CupertinoIcons.plus_circle,
        ),
        const IOSActionSheetAction(
          label: '刷新',
          value: 'refresh',
          icon: CupertinoIcons.refresh,
        ),
      ],
    );
    if (!mounted || value == null) return;
    switch (value) {
      case 'edit':
        bookshelfProvider.enterSelectionMode();
        break;
      case 'layout':
        setState(() {
          _isGridMode = !_isGridMode;
        });
        break;
      case 'sort':
        _showSortDialog();
        break;
      case 'group':
        // mounted 已检查，使用 this.context 安全
        _navigateToGroupManage(this.context);
        break;
      case 'import':
        // mounted 已检查，使用 this.context 安全
        _navigateToImport(this.context);
        break;
      case 'refresh':
        bookshelfProvider.loadBooks();
        break;
    }
  }

  /// 显示排序对话框
  Future<void> _showSortDialog() async {
    final value = await showIOSActionSheet<String>(
      context: context,
      title: '选择排序方式',
      actions: const [
        IOSActionSheetAction(label: '按书名排序', value: 'name'),
        IOSActionSheetAction(label: '按作者排序', value: 'author'),
        IOSActionSheetAction(label: '按最近阅读', value: 'lastReadTime'),
        IOSActionSheetAction(label: '按添加时间', value: 'addTime'),
        IOSActionSheetAction(label: '按更新时间', value: 'updateTime'),
      ],
    );
    if (!mounted || value == null) return;
    context.read<BookshelfProvider>().sortBooks(value);
  }

  /// 显示书籍选项
  Future<void> _showBookOptions(BuildContext ctx, Book book) async {
    final value = await showIOSActionSheet<String>(
      context: ctx,
      title: book.name,
      actions: const [
        IOSActionSheetAction(
          label: '书籍详情',
          value: 'detail',
          icon: CupertinoIcons.info_circle,
        ),
        IOSActionSheetAction(
          label: '换源',
          value: 'changeSource',
          icon: CupertinoIcons.arrow_2_squarepath,
        ),
        IOSActionSheetAction(
          label: '缓存',
          value: 'cache',
          icon: CupertinoIcons.arrow_down_circle,
        ),
        IOSActionSheetAction(
          label: '分组',
          value: 'group',
          icon: CupertinoIcons.folder,
        ),
        IOSActionSheetAction(
          label: '选择',
          value: 'select',
          icon: CupertinoIcons.checkmark_circle,
        ),
        IOSActionSheetAction(
          label: '删除',
          value: 'delete',
          icon: CupertinoIcons.trash,
          isDestructive: true,
        ),
      ],
    );
    if (!mounted || value == null) return;
    final provider = context.read<BookshelfProvider>();
    switch (value) {
      case 'detail':
        context.goToBookInfo(book);
        break;
      case 'changeSource':
        final newBook = await context.pushToChangeSource(book);
        if (!mounted) return;
        if (newBook != null) {
          // bookUrl 可能发生变化，刷新列表以展示新书源
          await provider.loadBooks();
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('书源已更换'),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 2),
            ),
          );
        }
        break;
      case 'select':
        // 进入多选模式并选中当前书籍
        provider.enterSelectionMode();
        provider.selectBook(book.bookUrl);
        break;
      case 'delete':
        _confirmDeleteBook(book);
        break;
      default:
        break;
    }
  }

  /// 确认删除书籍
  Future<void> _confirmDeleteBook(Book book) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除《${book.name}》吗？'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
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

    if (!mounted) return;
    if (confirmed == true) {
      final provider = context.read<BookshelfProvider>();
      try {
        await provider.removeBook(book.bookUrl, deleteOriginalFile: false);
      } catch (e) {
        if (!mounted) return;
        // 使用 iOS 风格的提示
        showCupertinoDialog(
          context: context,
          builder: (context) => CupertinoAlertDialog(
            title: const Text('删除失败'),
            content: Text('$e'),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(context),
                child: const Text('确定'),
              ),
            ],
          ),
        );
      }
    }
  }

  void _navigateToSearch(BuildContext context) {
    context.goToSearch();
  }

  void _navigateToGroupManage(BuildContext context) {
    context.goToBookGroup();
  }

  Future<void> _navigateToImport(BuildContext context) =>
      importAndReadBook(context);

  void _openBook(BuildContext context, Book book) {
    context.goToMediaReader(book);
  }

  // ==================== 多选模式相关方法 ====================

  /// 构建多选模式底部工具栏
  Widget _buildSelectionBottomBar(
    BuildContext context,
    BookshelfProvider provider,
  ) {
    final hasSelection = provider.selectedCount > 0;
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: EdgeInsets.only(
        left: 8,
        right: 8,
        top: 8,
        bottom: MediaQuery.of(context).padding.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.outlineVariant, width: 0.5),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        children: [
          _buildBottomBarButton(
            icon: CupertinoIcons.folder,
            label: '分组',
            enabled: hasSelection,
            onTap: hasSelection
                ? () => _showGroupSelectionDialog(context, provider)
                : null,
          ),
          _buildBottomBarButton(
            icon: CupertinoIcons.trash,
            label: '删除',
            color: colors.error,
            enabled: hasSelection,
            onTap: hasSelection
                ? () => _confirmDeleteSelectedBooks(context, provider)
                : null,
          ),
        ],
      ),
    );
  }

  /// 构建底部工具栏按钮
  Widget _buildBottomBarButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    Color? color,
    bool enabled = true,
  }) {
    return TextButton.icon(
      style: color == null
          ? null
          : TextButton.styleFrom(foregroundColor: color),
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }

  /// 显示分组选择对话框
  Future<void> _showGroupSelectionDialog(
    BuildContext context,
    BookshelfProvider provider,
  ) async {
    final groupProvider = context.read<BookGroupProvider>();
    final groups = groupProvider.groups;
    // 在 await 之前捕获 ScaffoldMessenger
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final value = await showIOSActionSheet<int>(
      context: context,
      title: '选择分组',
      message: '将选中的 ${provider.selectedCount} 本书移动到',
      actions: [
        const IOSActionSheetAction(
          label: '未分组',
          value: 0,
          icon: CupertinoIcons.folder,
        ),
        ...groups.map(
          (group) => IOSActionSheetAction(
            label: group.groupName,
            value: group.groupId,
            icon: CupertinoIcons.folder,
          ),
        ),
      ],
    );

    if (!mounted || value == null) return;

    try {
      await provider.moveSelectedBooksToGroup(value);
      if (!mounted) return;
      _showToastWithMessenger(scaffoldMessenger, '已移动到分组');
    } catch (e) {
      if (!mounted) return;
      _showToastWithMessenger(scaffoldMessenger, '移动失败: $e');
    }
  }

  /// 确认删除选中的书籍
  Future<void> _confirmDeleteSelectedBooks(
    BuildContext context,
    BookshelfProvider provider,
  ) async {
    final count = provider.selectedCount;
    // 在 await 之前捕获 ScaffoldMessenger
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除选中的 $count 本书吗？'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    try {
      final result = await provider.removeSelectedBooks(
        deleteOriginalFile: false,
      );
      if (!mounted) return;

      final successCount = result['successCount'] as int;
      final failureCount = result['failureCount'] as int;

      if (failureCount > 0) {
        _showToastWithMessenger(
          scaffoldMessenger,
          '删除完成: 成功 $successCount, 失败 $failureCount',
        );
      } else {
        _showToastWithMessenger(scaffoldMessenger, '已删除 $successCount 本书');
      }
    } catch (e) {
      if (!mounted) return;
      _showToastWithMessenger(scaffoldMessenger, '删除失败: $e');
    }
  }

  /// 使用已捕获的 ScaffoldMessenger 显示提示（用于异步场景）
  void _showToastWithMessenger(
    ScaffoldMessengerState messenger,
    String message,
  ) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
