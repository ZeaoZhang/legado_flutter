import 'package:legado_ios/pages/rss/widgets/rss_action_sheet.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_tile.dart';
import 'package:legado_ios/providers/rss_articles_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:provider/provider.dart';

class RssArticleListPane extends StatefulWidget {
  const RssArticleListPane({
    super.key,
    required this.scope,
    this.repository,
    this.refreshInvoker,
    this.selectedArticle,
    this.onArticleSelected,
    this.onSourceEdited,
    this.embedded = false,
    this.initialDensity,
    this.autoSelectFirstArticle = false,
  });

  final RssArticleListScope scope;
  final RssRepository? repository;
  final Future<RssRefreshTask> Function(String sourceUrl, {bool force})?
  refreshInvoker;
  final RssArticle? selectedArticle;
  final ValueChanged<RssArticle>? onArticleSelected;
  final ValueChanged<RssSource>? onSourceEdited;
  final bool embedded;
  final RssArticleDensity? initialDensity;
  final bool autoSelectFirstArticle;

  @override
  State<RssArticleListPane> createState() => RssArticleListPaneState();
}

class RssArticleListPaneState extends State<RssArticleListPane>
    with SingleTickerProviderStateMixin {
  late final RssArticlesProvider _provider;
  bool _didAutoSelect = false;
  final ScrollController _scrollController = ScrollController();
  bool _didTriggerLoadMore = false;
  @visibleForTesting
  ScrollController get scrollController => _scrollController;
  @visibleForTesting
  RssArticlesProvider get provider => _provider;

  @override
  void initState() {
    super.initState();
    _provider = RssArticlesProvider(
      repository:
          widget.repository ??
          RssRepository(databaseService: DatabaseService()),
      refreshInvoker: widget.refreshInvoker,
    );
    _scrollController.addListener(_onScroll);
    _initialize();
  }

  @override
  void didUpdateWidget(covariant RssArticleListPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope != widget.scope) {
      _didAutoSelect = false;
      _initialize();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _provider.dispose();
    super.dispose();
  }

  Future<void> _initialize({RssArticleListScope? scope}) async {
    await _provider.initializeScope(scope ?? widget.scope);
    if (!mounted) return;
    if (widget.initialDensity != null) {
      await _provider.setArticleDensity(widget.initialDensity!);
      if (!mounted) return;
    }
    _autoSelectIfNeeded();
  }

  void _autoSelectIfNeeded() {
    if (!widget.autoSelectFirstArticle ||
        _didAutoSelect ||
        _provider.articles.isEmpty) {
      return;
    }
    _didAutoSelect = true;
    widget.onArticleSelected?.call(_provider.articles.first);
  }

  void _onScroll() {
    if (_didTriggerLoadMore ||
        _provider.loadMoreFailed ||
        _provider.isNetworkPaginationMode) {
      return;
    }
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (maxScroll - currentScroll < 200 &&
        _provider.hasMoreData &&
        !_provider.isLoadingMore) {
      _didTriggerLoadMore = true;
      _provider.loadMoreArticles().then((_) {
        if (mounted) {
          _didTriggerLoadMore = false;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = ChangeNotifierProvider<RssArticlesProvider>.value(
      value: _provider,
      child: Consumer<RssArticlesProvider>(
        builder: (context, provider, _) {
          final articles = provider.displayArticles;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (provider.isSelectionMode)
                _SelectionHeader(provider: provider)
              else
                _Header(
                  provider: provider,
                  onMenu: () => _showSourceMenu(context, provider),
                ),
              if (!provider.isSelectionMode && provider.sortEntries.length > 1)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      icon: const Icon(
                        CupertinoIcons.line_horizontal_3_decrease_circle,
                        size: 19,
                      ),
                      label: Text(
                        provider.currentSort ?? '全部分类',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: provider.isLoading || provider.isRefreshing
                          ? null
                          : () => _chooseCategory(context, provider),
                    ),
                  ),
                ),
              if ((articles.isNotEmpty
                      ? provider.inlineError ?? provider.error
                      : null)
                  case final message?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.exclamationmark_triangle,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed:
                            provider.isLoadingMore || provider.isRefreshing
                            ? null
                            : provider.inlineError != null
                            ? () => provider.refresh(force: true)
                            : provider.reload,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                )
              else if (articles.isNotEmpty && _hasNoUpdates(provider))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Semantics(liveRegion: true, child: const Text('暂无更新')),
                ),
              Expanded(child: _buildContent(context, provider, articles)),
            ],
          );
        },
      ),
    );

    if (widget.embedded) return body;
    return CupertinoPageScaffold(child: SafeArea(child: body));
  }

  Widget _buildContent(
    BuildContext context,
    RssArticlesProvider provider,
    List<RssArticle> articles,
  ) {
    final scheme = Theme.of(context).colorScheme;
    if (provider.isLoading && !provider.hasArticles) {
      return Semantics(
        label: '正在加载文章',
        liveRegion: true,
        excludeSemantics: true,
        child: _buildSkeleton(context),
      );
    }
    if (articles.isEmpty) {
      return _buildEmptyState(context, provider);
    }

    final sources = provider.sourceByUrl;
    final starredKeys = context.watch<RssStarProvider?>()?.starredKeys;
    return ListView.builder(
      key: PageStorageKey((provider.scope, provider.currentSort)),
      controller: _scrollController,
      itemCount: articles.length + 1,
      itemBuilder: (context, index) {
        if (index >= articles.length) {
          return _buildListFooter(provider);
        }
        final article = articles[index];
        final source = sources[article.origin] ?? provider.source;
        final sourceName = provider.scope.showsSourceName
            ? source?.sourceName
            : null;
        final isStarred = starredKeys?.contains(article.key) ?? false;
        final isChecked = provider.isSelected(article);

        final tile = provider.articleDensity == RssArticleDensity.compact
            ? RssArticleTile.compact(
                key: ValueKey('rss-article-row-${article.key}'),
                article: article,
                sourceName: sourceName,
                isStarred: isStarred,
                onTap: provider.isSelectionMode
                    ? () => provider.toggleArticleSelection(article)
                    : () => _openArticle(context, provider, source, article),
                trailing: provider.isSelectionMode
                    ? Icon(
                        isChecked
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        color: isChecked ? scheme.primary : scheme.outline,
                        size: 22,
                        semanticLabel: isChecked ? '已选择' : '未选择',
                      )
                    : null,
              )
            : RssArticleTile.balanced(
                key: ValueKey('rss-article-row-${article.key}'),
                article: article,
                sourceName: sourceName,
                isStarred: isStarred,
                onTap: provider.isSelectionMode
                    ? () => provider.toggleArticleSelection(article)
                    : () => _openArticle(context, provider, source, article),
                trailing: provider.isSelectionMode
                    ? Icon(
                        isChecked
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        color: isChecked ? scheme.primary : scheme.outline,
                        size: 22,
                        semanticLabel: isChecked ? '已选择' : '未选择',
                      )
                    : null,
              );

        return GestureDetector(
          onLongPress: () {
            if (!provider.isSelectionMode) {
              provider.enterSelectionMode();
              provider.toggleArticleSelection(article);
            }
          },
          child: Slidable(
            key: ValueKey('slidable-${article.key}'),
            enabled: !provider.isSelectionMode,
            endActionPane: ActionPane(
              motion: const ScrollMotion(),
              children: [
                SlidableAction(
                  onPressed: (_) =>
                      _toggleReadState(context, provider, article),
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  icon: article.read
                      ? CupertinoIcons.eye_slash
                      : CupertinoIcons.eye,
                  label: article.read ? '标记未读' : '标记已读',
                ),
              ],
            ),
            startActionPane: ActionPane(
              motion: const ScrollMotion(),
              children: [
                SlidableAction(
                  onPressed: (_) =>
                      _toggleStarState(context, provider, article),
                  backgroundColor: scheme.secondaryContainer,
                  foregroundColor: scheme.onSecondaryContainer,
                  icon: isStarred
                      ? CupertinoIcons.star_slash
                      : CupertinoIcons.star,
                  label: isStarred ? '取消收藏' : '收藏',
                ),
              ],
            ),
            child: provider.isSelectionMode
                ? Semantics(selected: isChecked, child: tile)
                : Row(
                    children: [
                      Expanded(child: tile),
                      PopupMenuButton<String>(
                        tooltip: '文章操作：${article.title}',
                        icon: const Icon(CupertinoIcons.ellipsis),
                        onSelected: (action) {
                          switch (action) {
                            case 'read':
                              _toggleReadState(context, provider, article);
                            case 'star':
                              _toggleStarState(context, provider, article);
                            case 'select':
                              provider.enterSelectionMode();
                              provider.toggleArticleSelection(article);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'read',
                            child: Text(article.read ? '标记未读' : '标记已读'),
                          ),
                          PopupMenuItem(
                            value: 'star',
                            child: Text(isStarred ? '取消收藏' : '收藏'),
                          ),
                          const PopupMenuItem(
                            value: 'select',
                            child: Text('批量选择'),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _buildSkeleton(BuildContext context) {
    return ListView.builder(
      key: const ValueKey('rss-skeleton-list'),
      itemCount: 8,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 7),
                decoration: BoxDecoration(
                  color: CupertinoColors.systemGrey4.resolveFrom(context),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 16,
                      decoration: BoxDecoration(
                        color: CupertinoColors.systemGrey4.resolveFrom(context),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 14,
                      width: 160 + (index % 3) * 40.0,
                      decoration: BoxDecoration(
                        color: CupertinoColors.systemGrey4.resolveFrom(context),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    if (index % 2 == 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        height: 14,
                        decoration: BoxDecoration(
                          color: CupertinoColors.systemGrey4.resolveFrom(
                            context,
                          ),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildListFooter(RssArticlesProvider provider) {
    if (provider.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }
    if (provider.loadMoreFailed) {
      return Center(
        child: TextButton(
          onPressed: provider.isRefreshing ? null : provider.loadMoreArticles,
          child: const Text('加载更多失败，点击重试'),
        ),
      );
    }
    if (!provider.hasMoreData) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: Text(
            '没有更多了',
            style: TextStyle(color: CupertinoColors.systemGrey, fontSize: 13),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildEmptyState(BuildContext context, RssArticlesProvider provider) {
    final scope = provider.scope;
    final localError = provider.error;
    final error = localError ?? provider.inlineError;
    final refreshesSource = scope.supportsNetworkRefresh;
    final message =
        error ??
        (provider.isRefreshing
            ? '正在刷新订阅'
            : provider.currentSort != null
            ? '此分类暂无文章'
            : _hasNoUpdates(provider)
            ? '暂无更新'
            : _emptyMessage(scope));

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              error != null
                  ? CupertinoIcons.exclamationmark_triangle
                  : CupertinoIcons.news,
              size: 30,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (error == null &&
                provider.currentSort != null &&
                !provider.isRefreshing)
              TextButton(
                onPressed: () => provider.selectSort(null),
                child: const Text('查看全部分类'),
              ),
            if (error != null) ...[
              const SizedBox(height: 12),
              CupertinoButton.filled(
                onPressed: provider.isRefreshing
                    ? null
                    : localError != null
                    ? provider.currentSort == null
                          ? () => _initialize(scope: scope)
                          : provider.reload
                    : refreshesSource
                    ? () => provider.refresh(force: true)
                    : provider.reload,
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _hasNoUpdates(RssArticlesProvider provider) {
    final result = provider.lastResult;
    return result != null &&
        !result.hasPartialFailure &&
        result.inserted == 0 &&
        result.updated == 0;
  }

  Future<void> _toggleReadState(
    BuildContext context,
    RssArticlesProvider provider,
    RssArticle article,
  ) async {
    Slidable.of(context)?.close();
    if (article.read) {
      await provider.markArticleUnread(article);
    } else {
      await provider.markArticleRead(article);
    }
  }

  Future<void> _toggleStarState(
    BuildContext context,
    RssArticlesProvider provider,
    RssArticle article,
  ) async {
    Slidable.of(context)?.close();
    try {
      final starProvider = context.read<RssStarProvider>();
      await starProvider.toggleStar(article);
      if (mounted && provider.scope.kind == RssArticleListScopeKind.starred) {
        await provider.reload();
      }
    } on ProviderNotFoundException {
      if (!context.mounted) return;
      _showToast(context, '收藏功能不可用');
    }
  }

  Future<void> _openArticle(
    BuildContext context,
    RssArticlesProvider provider,
    RssSource? source,
    RssArticle article,
  ) async {
    final navigator = Navigator.of(context);
    final selected = article.markAsRead();
    await provider.markArticleRead(article);
    if (!mounted || !navigator.mounted) return;
    if (widget.onArticleSelected != null) {
      widget.onArticleSelected!(selected);
      return;
    }
    final readerSource =
        source ??
        RssSource(
          sourceUrl: article.origin,
          sourceName: article.origin.trim().isNotEmpty
              ? article.origin.trim()
              : '已删除 RSS 源',
        );
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            RssArticleReaderPage(source: readerSource, article: selected),
      ),
    );
    if (mounted && provider.scope.kind == RssArticleListScopeKind.starred) {
      await provider.reload();
    }
  }

  Future<void> _chooseCategory(
    BuildContext context,
    RssArticlesProvider provider,
  ) async {
    final names = <String?>[
      null,
      ...provider.sortEntries.map((entry) => entry.name).toSet(),
    ];
    final scope = provider.scope;
    final result = await showRssActionSheet<int>(
      context,
      title: '文章分类',
      children: [
        for (var i = 0; i < names.length; i++)
          RssSheetAction<int>(
            value: i,
            icon: i == 0
                ? CupertinoIcons.square_grid_2x2
                : CupertinoIcons.folder,
            label: names[i] ?? '全部分类',
            selected: provider.currentSort == names[i],
          ),
      ],
    );
    if (!mounted || result == null || provider.scope != scope) return;
    await provider.selectSort(names[result]);
  }

  Future<void> _showSourceMenu(
    BuildContext context,
    RssArticlesProvider provider,
  ) async {
    final action = await showRssActionSheet<Object>(
      context,
      title: '文章列表',
      children: [
        const RssSheetSection('列表密度'),
        for (final density in RssArticleDensity.values)
          RssSheetAction<Object>(
            value: density,
            label: density.label,
            icon: density.icon,
            selected: provider.articleDensity == density,
          ),
        if (provider.scope.supportsSourceActions &&
            provider.source != null) ...[
          const Divider(height: 12),
          const RssSheetAction<Object>(
            value: 'edit',
            label: '编辑源',
            icon: Icons.edit_outlined,
          ),
        ],
      ],
    );
    if (!context.mounted || !mounted || action == null) return;
    if (action is RssArticleDensity) {
      await provider.setArticleDensity(action);
      return;
    }
    final source = provider.source;
    if (source == null) return;
    // Resizing behind the editor can dispose this pane, not its host.
    final onSaved = widget.onSourceEdited;
    final result = await context.pushToRssSourceEdit(source);
    if (result == null) return;
    if (onSaved != null) {
      onSaved(result);
    } else if (mounted) {
      await _initialize(scope: RssArticleListScope.source(result));
    }
  }

  void _showToast(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  String _emptyMessage(RssArticleListScope scope) {
    switch (scope.kind) {
      case RssArticleListScopeKind.source:
      case RssArticleListScopeKind.all:
        return '暂无文章';
      case RssArticleListScopeKind.unread:
        return '没有未读文章';
      case RssArticleListScopeKind.starred:
        return '没有收藏文章';
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.provider, required this.onMenu});

  final RssArticlesProvider provider;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        children: <Widget>[
          if (Navigator.of(context).canPop())
            IconButton(
              tooltip: '返回',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(CupertinoIcons.back),
            ),
          Expanded(
            child: Semantics(
              label: provider.scope.title,
              child: ExcludeSemantics(
                child: Text(
                  provider.scope.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          if (provider.scope.supportsNetworkRefresh)
            IconButton(
              tooltip: '刷新订阅',
              icon: provider.isRefreshing
                  ? const CupertinoActivityIndicator()
                  : const Icon(CupertinoIcons.refresh),
              onPressed:
                  provider.isRefreshing ||
                      provider.isLoading ||
                      provider.isLoadingMore
                  ? null
                  : () => provider.refresh(force: true),
            ),
          IconButton(
            tooltip: '文章列表选项',
            icon: const Icon(CupertinoIcons.ellipsis_circle),
            onPressed: onMenu,
          ),
        ],
      ),
    );
  }
}

class _SelectionHeader extends StatelessWidget {
  const _SelectionHeader({required this.provider});

  final RssArticlesProvider provider;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: '取消选择',
            onPressed: provider.exitSelectionMode,
            icon: const Icon(CupertinoIcons.clear_circled),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                '已选择 ${provider.selectedCount}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          if (provider.selectedCount > 0) ...[
            IconButton(
              tooltip: '标记为已读',
              onPressed: provider.batchMarkAsRead,
              icon: const Icon(CupertinoIcons.checkmark_alt),
            ),
            IconButton(
              tooltip: '标记为未读',
              onPressed: provider.batchMarkAsUnread,
              icon: const Icon(CupertinoIcons.eye_slash),
            ),
            IconButton(
              tooltip: '删除所选文章',
              onPressed: () async {
                final confirmed = await showCupertinoDialog<bool>(
                  context: context,
                  builder: (context) => CupertinoAlertDialog(
                    title: Text('删除所选的 ${provider.selectedCount} 篇文章？'),
                    content: const Text('删除后无法撤销。'),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.pop(context),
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
                if (confirmed == true && context.mounted) {
                  await provider.batchDelete();
                }
              },
              icon: Icon(
                CupertinoIcons.delete,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
