import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/providers/explore_provider.dart';
import 'package:legado_ios/pages/book/explore/widgets/explore_book_item.dart';
import 'package:legado_ios/widgets/common/book_cover_card.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/pages/book/info/validated_shelf.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';
import 'package:legado_ios/utils/logger.dart';

/// 发现结果页面
/// 显示特定规则下的书籍发现结果
class ExploreResultPage extends StatefulWidget {
  final BookSource source;
  final ExploreKind rule;
  final bool isActive;

  const ExploreResultPage({
    super.key,
    required this.source,
    required this.rule,
    this.isActive = true,
  });

  @override
  State<ExploreResultPage> createState() => _ExploreResultPageState();
}

class _ExploreResultPageState extends State<ExploreResultPage>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();
  bool _isGridMode = false;
  final Set<String> _pendingBookUrls = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _isGridMode = widget.rule.isGridStyle;

    _scheduleLoadIfActive();
  }

  @override
  void didUpdateWidget(covariant ExploreResultPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive &&
        (!oldWidget.isActive ||
            widget.source != oldWidget.source ||
            widget.rule != oldWidget.rule)) {
      _scheduleLoadIfActive();
    }
  }

  void _scheduleLoadIfActive() {
    if (!widget.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) _loadData();
    });
  }

  @override
  void dispose() {
    // 注意：不在这里取消请求，因为 ExploreResultPage 被多个 Tab 共享
    // 请求取消由父页面 ExploreSourcePage.dispose() 统一处理
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.isActive || !_scrollController.hasClients) return;
    if (_scrollController.position.pixels > 0 &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 200) {
      final provider = context.read<ExploreProvider>();
      if (provider.canAutoLoadMore &&
          provider.needsLoginException == null &&
          !provider.isLoadingMore &&
          provider.currentSource == widget.source &&
          provider.currentRule == widget.rule) {
        provider.loadMore();
      }
    }
  }

  Future<void> _loadData() async {
    final provider = context.read<ExploreProvider>();
    await provider.selectSource(widget.source);
    if (!mounted || !widget.isActive) return;
    await provider.selectRule(widget.rule);
  }

  Future<void> _verify(
    ExploreProvider provider,
    NeedsLoginException verification,
  ) async {
    final saved = await SourceLoginFlowHelper.handleNeedsLogin(
      context: context,
      exception: verification,
      source: widget.source,
    );
    if (saved &&
        mounted &&
        widget.isActive &&
        provider.currentSource == widget.source &&
        provider.currentRule == widget.rule) {
      await provider.retryAfterVerification(verification);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return Scaffold(
      body: Consumer<ExploreProvider>(
        builder: (context, provider, child) {
          // 检查是否是当前规则的数据
          final isCurrentRule =
              provider.currentSource == widget.source &&
              provider.currentRule == widget.rule;

          if (!isCurrentRule ||
              !widget.isActive ||
              (provider.isLoading && provider.books.isEmpty)) {
            return const Center(
              child: CircularProgressIndicator(semanticsLabel: '正在加载书单'),
            );
          }

          final verification = provider.needsLoginException;
          final tokenExpired = verification?.isTokenExpired ?? false;
          final needsWebVerification =
              verification?.cookieKey == 'cf_clearance';
          final VoidCallback? onVerify = verification != null && !tokenExpired
              ? () => _verify(provider, verification)
              : null;
          final verifyLabel = needsWebVerification ? '打开网页验证' : '登录书源';

          // 错误状态 - 使用增强的友好错误视图
          if (provider.books.isEmpty &&
              (provider.errorMessage != null ||
                  provider.userFriendlyError != null ||
                  verification != null)) {
            return _buildErrorView(
              tokenExpired
                  ? verification!.userFriendlyMessage
                  : provider.errorMessage ?? '加载失败',
              userFriendlyError: tokenExpired
                  ? null
                  : provider.userFriendlyError,
              onVerify: onVerify,
              verifyLabel: verifyLabel,
            );
          }

          // 空状态
          if (provider.books.isEmpty) {
            return _buildEmptyView();
          }

          // 书籍列表
          final results = RefreshIndicator(
            onRefresh: provider.refresh,
            child: _buildResults(provider),
          );
          if (verification == null) return results;
          return Column(
            children: [
              if (tokenExpired)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(verification.userFriendlyMessage),
                )
              else
                TextButton.icon(
                  onPressed: onVerify,
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text('$verifyLabel以继续加载'),
                ),
              Expanded(child: results),
            ],
          );
        },
      ),
      floatingActionButton:
          context.select<ExploreProvider, bool>(
            (provider) =>
                widget.isActive &&
                provider.currentRule == widget.rule &&
                provider.books.isNotEmpty,
          )
          ? _buildFloatingActionButtons()
          : null,
    );
  }

  Widget _buildResults(ExploreProvider provider) {
    final error = provider.needsLoginException == null
        ? provider.errorMessage
        : null;
    final retry = error == null
        ? null
        : SliverToBoxAdapter(
            child: Center(
              child: Semantics(
                liveRegion: true,
                child: TextButton.icon(
                  onPressed: provider.retryFailedPage,
                  icon: const Icon(Icons.refresh),
                  label: Text(
                    '$error，点击重试',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          );
    final children = SliverChildBuilderDelegate(
      (_, index) => _buildResultItem(provider, index),
      childCount: provider.books.length,
    );
    return CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (retry != null && provider.refreshFailed) retry,
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          sliver: _isGridMode
              ? SliverLayoutBuilder(
                  builder: (context, constraints) => SliverGrid(
                    delegate: children,
                    gridDelegate: BookCoverCard.gridDelegate(
                      context,
                      constraints.crossAxisExtent,
                      reserveStatus: true,
                    ),
                  ),
                )
              : SliverList(delegate: children),
        ),
        if (retry != null && !provider.refreshFailed) retry,
        if (provider.needsLoginException == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              child: Center(
                child: provider.isLoadingMore
                    ? const CircularProgressIndicator(semanticsLabel: '正在加载下一页')
                    : error != null || provider.isLoading
                    ? const SizedBox.shrink()
                    : provider.hasMore
                    ? TextButton(
                        onPressed: provider.loadMore,
                        child: const Text('加载更多'),
                      )
                    : Text(
                        '已显示全部 ${provider.books.length} 本',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildResultItem(ExploreProvider provider, int index) {
    final book = provider.books[index];
    return ExploreBookItem(
      book: book,
      isGridMode: _isGridMode,
      onTap: () => _navigateToBookInfo(book),
      onLongPress: () => _showBookOptions(book),
    );
  }

  Widget _buildErrorView(
    String message, {
    UserFriendlyError? userFriendlyError,
    VoidCallback? onVerify,
    required String verifyLabel,
  }) {
    final theme = Theme.of(context);

    // 使用 UserFriendlyError 的信息（如果有）
    final icon = userFriendlyError?.icon ?? Icons.signal_wifi_off;
    final title = userFriendlyError?.title ?? '加载失败';
    final color = theme.colorScheme.error;
    final detail = userFriendlyError?.message ?? message;
    final suggestion = userFriendlyError?.suggestion;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: color),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (suggestion != null && suggestion.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                suggestion,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 16),
            if (onVerify != null)
              FilledButton.icon(
                onPressed: onVerify,
                icon: const Icon(Icons.verified_user_outlined),
                label: Text(verifyLabel),
              ),
            TextButton.icon(
              onPressed: _loadData,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建空视图
  Widget _buildEmptyView() {
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              '暂无内容',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '这个分类暂无书籍，可切换分类或重试',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            TextButton.icon(
              onPressed: _loadData,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建浮动操作按钮
  Widget _buildFloatingActionButtons() {
    // 使用 hashCode 生成唯一ID，避免 URL 中的特殊字符
    final uniqueId =
        '${widget.source.bookSourceUrl.hashCode}_${widget.rule.url.hashCode}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 切换布局按钮
        FloatingActionButton(
          heroTag: 'explore_layout_$uniqueId',
          tooltip: _isGridMode ? '列表视图' : '封面视图',
          mini: true,
          onPressed: () {
            setState(() {
              _isGridMode = !_isGridMode;
            });
          },
          child: Icon(_isGridMode ? Icons.list : Icons.grid_view),
        ),
        const SizedBox(height: 8),
        // 回到顶部按钮
        FloatingActionButton(
          heroTag: 'explore_top_$uniqueId',
          tooltip: '回到顶部',
          mini: true,
          onPressed: () {
            if (!_scrollController.hasClients) return;
            if (MediaQuery.disableAnimationsOf(context)) {
              _scrollController.jumpTo(0);
              return;
            }
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          },
          child: const Icon(Icons.arrow_upward),
        ),
      ],
    );
  }

  /// 导航到书籍详情页
  void _navigateToBookInfo(SearchBook book) {
    context.goToBookInfoFromSearch(book);
  }

  /// 显示书籍选项菜单
  void _showBookOptions(SearchBook book) {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('书籍详情'),
              onTap: () {
                Navigator.pop(context);
                _navigateToBookInfo(book);
              },
            ),
            if (!BookType.isWebFile(book.type, book.origin))
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('加入书架'),
                onTap: _pendingBookUrls.contains(book.bookUrl)
                    ? null
                    : () {
                        Navigator.pop(context);
                        _addToBookshelf(book);
                      },
              ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('分享书籍'),
              onTap: () {
                Navigator.pop(context);
                _shareBook(book);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 加入书架
  Future<void> _addToBookshelf(SearchBook book) async {
    if (BookType.isWebFile(book.type, book.origin) ||
        _pendingBookUrls.contains(book.bookUrl)) {
      return;
    }
    _pendingBookUrls.add(book.bookUrl);
    String message;
    try {
      final existing = await context.read<BookRepository>().getBookByUrl(
        book.bookUrl,
      );
      if (!mounted) return;
      if (existing != null &&
          (book.origin.isEmpty || existing.origin == book.origin)) {
        message = '已在书架';
      } else {
        final selected = book.origin.isEmpty
            ? book.copyWith(
                origin: widget.source.bookSourceUrl,
                originName: widget.source.bookSourceName,
              )
            : book;
        await addSearchBookToShelf(context, selected);
        return;
      }
    } catch (error, stackTrace) {
      AppLogger.instance.error(
        'Discovery: failed to add book',
        error,
        stackTrace,
      );
      message = '加入书架失败';
    } finally {
      _pendingBookUrls.remove(book.bookUrl);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// 分享书籍
  Future<void> _shareBook(SearchBook book) async {
    try {
      await ShareHelper.shareText(
        '《${book.name}》\n作者：${book.author}\n链接：${book.bookUrl}',
        context: context,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('分享书籍失败')));
    }
  }
}
