import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'dart:async';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/ui/widgets/empty_state_widget.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/book_reading_label.dart';
import 'package:legado_ios/utils/navigation_utils.dart';
import 'package:legado_ios/pages/book/info/validated_shelf.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/pages/book/search/widgets/search_book_item.dart';
import 'package:legado_ios/pages/book/search/widgets/search_history_widget.dart';
import 'package:legado_ios/pages/book/search/widgets/search_progress_indicator.dart';
import 'package:legado_ios/pages/book/search/widgets/search_sort_menu.dart';

/// 书籍搜索页面
class BookSearchPage extends StatefulWidget {
  const BookSearchPage({super.key});

  @override
  State<BookSearchPage> createState() => _BookSearchPageState();
}

class _BookSearchPageState extends State<BookSearchPage> {
  static const double _contentWidth = 680;
  static const double _gutter = 20;
  static const String _e2eAutoSearchKeyword = String.fromEnvironment(
    'LEGADO_E2E_SEARCH_KEYWORD',
    defaultValue: '',
  );
  static const String _e2eSourceUrl = String.fromEnvironment(
    'LEGADO_E2E_SOURCE_URL',
    defaultValue: '',
  );

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  late BookSearchProvider _searchProvider;
  bool _didResetSearchState = false;
  bool _didTriggerE2eAutoSearch = false;
  Timer? _bookshelfSuggestionDebounce;

  /// 当前搜索选项
  BookSearchOptions _searchOptions = const BookSearchOptions.all();

  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _searchProvider = context.read<BookSearchProvider>();
    _searchProvider.initialize();

    // 添加滚动监听
    _scrollController.addListener(_onScroll);

    if (_e2eAutoSearchKeyword.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduleE2eAutoSearch();
      });
    } else {
      // 检查是否有可恢复的搜索会话
      _checkResumableSession();
    }
  }

  Future<void> _scheduleE2eAutoSearch() async {
    if (_didTriggerE2eAutoSearch || !mounted) {
      return;
    }
    _didTriggerE2eAutoSearch = true;

    // E2E 模式下始终从全新搜索开始。
    await _searchProvider.clearCurrentSession();
    await _searchProvider.initialize();

    if (!mounted) {
      return;
    }

    _searchController.text = _e2eAutoSearchKeyword;
    if (_e2eSourceUrl.isNotEmpty) {
      _searchOptions = BookSearchOptions.singleSource(_e2eSourceUrl);
    }
    setState(() {});

    // 让 TextField 完成一次重建，再发起搜索，避免自动化环境下偶发丢失提交。
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!mounted) {
      return;
    }
    _performSearch();
  }

  /// 恢复关键词和结果，未完成的搜索由进度栏的“继续”按钮恢复。
  Future<void> _checkResumableSession() async {
    final session = await _searchProvider.loadResumableSession();
    if (session != null && mounted) {
      setState(() {
        _searchController.text = session.keyword;
        _searchOptions = session.options ?? const BookSearchOptions.all();
      });
    }
  }

  void _resetSearchStateOnExit() {
    if (_didResetSearchState) {
      return;
    }
    _didResetSearchState = true;
    _searchProvider.resetSearchViewState(notify: false);
  }

  @override
  void dispose() {
    _resetSearchStateOnExit();
    _bookshelfSuggestionDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// 滚动监听方法
  void _onScroll() {
    if (!_scrollController.hasClients ||
        _opening ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final provider = _searchProvider;
    if (provider.hasResults && _scrollController.offset > 0) {
      provider.keepResultOrder();
    }
    if (provider.hasResults &&
        !provider.isStopped &&
        !provider.isPaused &&
        provider.hasMorePages &&
        !provider.hasMoreSources &&
        !provider.isSearching &&
        provider.canAutoLoadNextPage &&
        _scrollController.position.pixels > 0 &&
        _scrollController.position.extentAfter < 160) {
      provider.searchMore();
    }
  }

  /// 执行搜索
  void _performSearch({SearchCandidates? imported}) {
    final keyword = _searchController.text.trim();
    if (keyword.isNotEmpty) {
      _searchFocusNode.unfocus();
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      _searchProvider.searchBooksWithOptions(
        keyword,
        options: _searchOptions,
        imported: imported,
        // 书源加载完成时，用户可能已经离开搜索页。
        confirm: (_) async =>
            mounted && ModalRoute.of(context)?.isCurrent == true,
      );
    }
  }

  Future<void> _importSources() async {
    final keyword = _searchController.text.trim();
    final restart = await context.push<SearchCandidates>(
      '${AppRouter.sourceImportExport}?from=search',
      extra: (_searchOptions, keyword),
    );
    if (mounted && restart != null && keyword.isNotEmpty) {
      _searchController.text = keyword;
      _performSearch(imported: restart);
    }
  }

  void _retry() {
    if (_searchProvider.currentKeyword.isEmpty) {
      _searchProvider.retrySearch();
      return;
    }
    _searchController.text = _searchProvider.currentKeyword;
    _performSearch();
  }

  /// 点击搜索历史
  void _onSearchKeywordTap(String keyword) {
    _searchController.text = keyword;
    _performSearch();
  }

  /// Freeze ordering before cancellation. The keyed row stays mounted under the
  /// pushed route; compensate for header/row height changes after reading.
  Future<void> _openBook({
    SearchBook? result,
    Book? shelved,
    bool read = false,
    BuildContext? row,
  }) async {
    if (_opening) return;
    _opening = true;
    _searchProvider.keepResultOrder();
    final id = _searchProvider.currentSearchId;
    final before = row?.findRenderObject() as RenderBox?;
    final top = before?.localToGlobal(Offset.zero).dy;
    try {
      if (_searchProvider.isSearching) await _searchProvider.pauseSearch();
      if (!mounted ||
          _didResetSearchState ||
          id != _searchProvider.currentSearchId) {
        return;
      }
      await context.push<void>(
        '${shelved == null ? AppRouter.bookInfoFromSearch : AppRouter.bookInfo}${read ? '?read=1' : ''}',
        extra: shelved ?? result,
      );
      if (!mounted || id != _searchProvider.currentSearchId) return;
      await _searchProvider.refreshBookshelfStatus();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          row == null ||
          !row.mounted ||
          top == null ||
          !_scrollController.hasClients ||
          id != _searchProvider.currentSearchId) {
        return;
      }
      final after = row.findRenderObject() as RenderBox?;
      if (after == null || !after.attached || !after.hasSize) return;
      final delta = after.localToGlobal(Offset.zero).dy - top;
      final position = _scrollController.position;
      if (delta.abs() > 0.5) {
        _scrollController.jumpTo(
          (position.pixels + delta).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _compare(BuildContext row, SearchBook book) async {
    _searchProvider.keepResultOrder();
    final routes = [...book.sourceCandidates];
    final evidence = {
      for (final route in routes) route: _searchProvider.evidenceFor(route),
    };
    routes.sort((a, b) {
      final rank = evidence[b]!.rank.compareTo(evidence[a]!.rank);
      return rank == 0 ? a.sourceUrl.compareTo(b.sourceUrl) : rank;
    });
    final selection = await showModalBottomSheet<(BookSourceCandidate, bool)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .8,
          child: ListView.builder(
            itemCount: routes.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return ListTile(
                  title: Text('比较来源 · ${book.name}'),
                  subtitle: const Text('仅显示本机记录，不会自动测试正文。'),
                );
              }
              final route = routes[i - 1];
              final time = route.latestChapterTime;
              final host = Uri.tryParse(route.sourceUrl)?.host;
              return ListTile(
                title: Text(route.sourceName),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (host != null && host.isNotEmpty) Text(host),
                    Text(evidence[route]!.label),
                    Text(evidence[route]!.details),
                    if (route.latestChapterTitle case final title?)
                      Text('最新：$title'),
                    if (time != null && time > 0 && time <= 8640000000000000)
                      Text(
                        '更新：${DateTime.fromMillisecondsSinceEpoch(time).toString().split('.').first}',
                      ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(sheet, (route, false)),
                          child: const Text('详情'),
                        ),
                        if (!BookType.isWebFile(route.type, route.sourceUrl))
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(sheet, (route, true)),
                            child: const Text('试读'),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    if (selection == null || !mounted || !row.mounted) return;
    await _openBook(
      result: book.edition(selection.$1),
      read: selection.$2,
      row: row,
    );
  }

  Future<bool?> _addSearchResultToBookshelf(SearchBook searchBook) async {
    if (BookType.isWebFile(searchBook.type, searchBook.origin)) {
      await _openBook(result: searchBook);
      return null;
    }
    await addSearchBookToShelf(context, searchBook);
    if (mounted) await _searchProvider.refreshBookshelfStatus();
    return null;
  }

  void _shareSearchResult(SearchBook searchBook) {
    final shareText =
        '《${searchBook.name}》\n'
        '作者：${searchBook.author}\n'
        '书源：${searchBook.originName}\n'
        '链接：${searchBook.bookUrl}';
    ShareHelper.shareText(shareText, context: context);
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _resetSearchStateOnExit();
        }
      },
      child: Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          backgroundColor: backgroundColor,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: const Text('搜书'),
          actions: [
            IconButton(
              tooltip: '收藏待查',
              icon: const Icon(Icons.bookmarks_outlined),
              onPressed: () async {
                await showPendingShelf(context);
                if (mounted) await _searchProvider.refreshBookshelfStatus();
              },
            ),
          ],
          leading: BackButton(onPressed: () => context.popIfPossible()),
        ),
        body: Consumer<BookSearchProvider>(
          builder: (context, provider, child) {
            return SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _contentWidth),
                  child: Column(
                    children: [
                      Expanded(child: _buildSearchScrollView(provider)),
                      if (!provider.isStopped &&
                          (provider.isSearching ||
                              provider.isPaused ||
                              provider.totalSources > 0 ||
                              provider.sessionNotice != null))
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: _buildProgress(provider),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSearchScrollView(BookSearchProvider provider) {
    return CustomScrollView(
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(_gutter, 8, _gutter, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSearchBar(),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [_buildPrecisionToggle(), _buildScopeChip()],
                ),
                const Divider(height: 16),
                if (provider.hasResults) _buildResultHeader(provider),
                // 书架搜索建议（输入时显示）
                if (provider.bookshelfSuggestions.isNotEmpty &&
                    !provider.hasResults &&
                    !provider.isSearching)
                  _buildBookshelfSuggestions(provider),
              ],
            ),
          ),
        ),
        if (provider.hasResults)
          _buildResultList(provider)
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(_gutter, 12, _gutter, 24),
            sliver: SliverToBoxAdapter(child: _buildContent(provider)),
          ),
      ],
    );
  }

  Widget _buildProgress(BookSearchProvider provider) =>
      SearchProgressIndicator(provider: provider);

  /// 构建搜索框
  Widget _buildSearchBar() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasSearchText = _searchController.text.isNotEmpty;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: colors.outlineVariant),
    );

    return TextField(
      key: const ValueKey('book-search-input'),
      controller: _searchController,
      focusNode: _searchFocusNode,
      style: theme.textTheme.bodyLarge,
      decoration: InputDecoration(
        labelText: '搜索书名或作者',
        filled: true,
        fillColor: colors.surfaceContainerLow,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasSearchText)
              IconButton(
                key: const ValueKey('book-search-clear'),
                tooltip: '清空搜索关键词',
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  _bookshelfSuggestionDebounce?.cancel();
                  _searchController.clear();
                  _searchProvider.onSearchQueryChanged('');
                  setState(() {});
                },
              ),
            IconButton(
              key: const ValueKey('book-search-submit'),
              tooltip: '执行搜索',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: const Icon(Icons.search),
              onPressed: _performSearch,
            ),
          ],
        ),
      ),
      textInputAction: TextInputAction.search,
      onChanged: (value) {
        setState(() {});
        _bookshelfSuggestionDebounce?.cancel();
        _bookshelfSuggestionDebounce = Timer(
          const Duration(milliseconds: 300),
          () => _searchProvider.onSearchQueryChanged(value),
        );
      },
      onSubmitted: (_) => _performSearch(),
    );
  }

  /// 显示搜索范围菜单，支持单源、多组并集和类型交集。
  Future<void> _showScopeSelector() async {
    final sources = await _searchProvider.getAvailableSearchSources();
    if (!mounted) return;
    final enabledSources = sources.where((source) => source.enabled).toList();
    final sourceTypeStats = <int, int>{};
    String groupKey(String group) => group.trim().toLowerCase();

    final availableGroupNames = <String, String>{};
    for (final source in enabledSources) {
      sourceTypeStats.update(
        source.bookSourceType,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      for (final group
          in source.bookSourceGroup?.split(',') ?? const <String>[]) {
        final trimmed = group.trim();
        if (trimmed.isNotEmpty) {
          availableGroupNames.putIfAbsent(groupKey(trimmed), () => trimmed);
        }
      }
    }
    final groups = availableGroupNames.values.toList()..sort();
    var selectedType = _searchOptions.sourceType;
    final selectedSourceUrl = _searchOptions.sourceUrl;
    final selectedGroups = (_searchOptions.groupNames ?? const <String>[])
        .map(groupKey)
        .where(availableGroupNames.containsKey)
        .toSet();
    if (_searchOptions.scope == SearchScope.group &&
        _searchOptions.groupName != null) {
      selectedGroups.add(groupKey(_searchOptions.groupName!));
    }
    final selectedUrls =
        _searchOptions.scope == SearchScope.customList &&
            _searchOptions.groupNames == null
        ? _searchOptions.sourceUrls?.toSet() ?? <String>{}
        : <String>{};

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: _contentWidth),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          final singleSources = selectedType == null
              ? sources
              : sources
                    .where(
                      (source) => source.bookSourceType == selectedType!.value,
                    )
                    .toList();
          final groupSourceUrls = enabledSources
              .where((source) {
                final sourceGroups = source.bookSourceGroup?.split(',') ?? [];
                return sourceGroups.any(
                  (group) => selectedGroups.contains(groupKey(group)),
                );
              })
              .where(
                (source) =>
                    selectedType == null ||
                    source.bookSourceType == selectedType!.value,
              )
              .map((source) => source.bookSourceUrl)
              .toSet();

          void applyScope(BookSearchOptions options) {
            setState(() => _searchOptions = options);
            Navigator.pop(sheetContext);
            if (_searchController.text.trim().isNotEmpty) _performSearch();
          }

          Widget sectionTitle(String title) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleSmall),
            ),
          );

          final controls = <Widget>[
            sectionTitle('书源类型'),
            RadioListTile<BookSourceType?>(
              title: const Text('不限类型'),
              value: null,
            ),
            ...BookSourceType.values
                .where((type) => (sourceTypeStats[type.value] ?? 0) > 0)
                .map(
                  (type) => RadioListTile<BookSourceType?>(
                    title: Text(type.label),
                    subtitle: Text(
                      '${sourceTypeStats[type.value] ?? 0} 个可用书源 · ${type.description}',
                    ),
                    value: type,
                  ),
                ),
            ListTile(
              leading: const Icon(CupertinoIcons.globe),
              title: const Text('全部书源'),
              subtitle: Text(
                selectedType == null
                    ? '${enabledSources.length} 个已启用书源'
                    : '${sourceTypeStats[selectedType!.value] ?? 0} 个已启用书源',
              ),
              trailing: _searchOptions.scope == SearchScope.all
                  ? const Icon(Icons.check)
                  : null,
              onTap: () =>
                  applyScope(BookSearchOptions.all(type: selectedType)),
            ),
            if (groups.isNotEmpty) ...[
              sectionTitle('选中任一分组'),
              ...groups.map(
                (group) => CheckboxListTile(
                  title: Text(group),
                  value: selectedGroups.contains(groupKey(group)),
                  onChanged: (value) => setSheetState(() {
                    final key = groupKey(group);
                    if (value == true) {
                      selectedGroups.add(key);
                    } else {
                      selectedGroups.remove(key);
                    }
                  }),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: groupSourceUrls.isEmpty
                        ? null
                        : () => applyScope(
                            BookSearchOptions.customList(
                              groupSourceUrls.toList(),
                              type: selectedType,
                              groupNames: selectedGroups.toList(),
                            ),
                          ),
                    icon: const Icon(Icons.check),
                    label: Text(
                      selectedGroups.isEmpty
                          ? '请先选择分组'
                          : '搜索所选分组 · ${groupSourceUrls.length} 个书源',
                    ),
                  ),
                ),
              ),
            ],
            if (selectedUrls.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: OutlinedButton(
                  onPressed: () =>
                      applyScope(_searchOptions.copyWithType(selectedType)),
                  child: Text('保留当前自定义范围 · ${selectedUrls.length} 个书源'),
                ),
              ),
            sectionTitle('单个书源'),
          ];

          return SafeArea(
            child: FractionallySizedBox(
              heightFactor: 0.88,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      _gutter,
                      12,
                      _gutter,
                      16,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Semantics(
                        header: true,
                        child: Text('搜索范围', style: theme.textTheme.titleLarge),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: RadioGroup<BookSourceType?>(
                      groupValue: selectedType,
                      onChanged: (value) => setSheetState(() {
                        selectedType = value;
                      }),
                      child: ListView.builder(
                        itemCount: controls.length + singleSources.length,
                        itemBuilder: (context, index) {
                          if (index < controls.length) return controls[index];
                          final source = singleSources[index - controls.length];
                          return ListTile(
                            leading: Icon(
                              source.enabled
                                  ? CupertinoIcons.book
                                  : CupertinoIcons.bookmark,
                            ),
                            title: Text(source.bookSourceName),
                            subtitle: Text(
                              '${Uri.tryParse(source.bookSourceUrl)?.host ?? source.bookSourceUrl}'
                              '${source.enabled ? '' : ' · 已停用（仅单源调试）'}',
                            ),
                            trailing: selectedSourceUrl == source.bookSourceUrl
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () => applyScope(
                              BookSearchOptions.singleSource(
                                source.bookSourceUrl,
                                type: selectedType,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// 构建搜索范围标签
  Widget _buildScopeChip() {
    final theme = Theme.of(context);

    return TextButton(
      key: const ValueKey('book-search-scope-selector'),
      style: _filterButtonStyle(theme),
      onPressed: _showScopeSelector,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text('范围：${_searchOptions.scopeDescription}')),
          const SizedBox(width: 4),
          const Icon(Icons.keyboard_arrow_down, size: 18),
        ],
      ),
    );
  }

  /// 构建搜索结果头部（统计和排序）
  Widget _buildResultHeader(BookSearchProvider provider) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text('找到 ${provider.searchResults.length} 本书'),
        SearchSortMenu(
          currentSortType: provider.sortType,
          hasUpdateTime: provider.searchResults.any(
            (book) => book.latestChapterSortTime != null,
          ),
          onSortTypeChanged: provider.sortResults,
        ),
        if (provider.isStopped) ...[
          _buildResultNote('搜索已取消，已保留部分结果'),
          TextButton(onPressed: _retry, child: const Text('重新搜索')),
        ] else if (!provider.isSearching &&
            !provider.isPaused &&
            (provider.hasMoreSources || provider.retryableSourceCount > 0))
          _buildResultNote('部分结果 · 点下方进度查看详情'),
      ],
    );
  }

  Widget _buildResultNote(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  ButtonStyle _filterButtonStyle(ThemeData theme) => TextButton.styleFrom(
    foregroundColor: theme.colorScheme.onSurface,
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    visualDensity: VisualDensity.standard,
  );

  Widget _buildPrecisionToggle() {
    return Consumer<SettingsProvider>(
      builder: (context, settings, _) {
        final precisionEnabled = settings.source.precisionSearch;
        final tooltipMessage = precisionEnabled
            ? '精确搜索：仅匹配书名或作者包含关键词的结果\n（更准确，但结果较少）'
            : '模糊搜索：放宽匹配条件以获取更多结果\n（结果更多，但可能包含无关项）';

        return Tooltip(
          message: tooltipMessage,
          child: TextButton(
            key: const ValueKey('book-search-precision-toggle'),
            style: _filterButtonStyle(Theme.of(context)),
            onPressed: () => _handlePrecisionToggle(settings),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  precisionEnabled ? Icons.tune : Icons.manage_search,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(precisionEnabled ? '精确搜索模式' : '模糊搜索模式')),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 处理精确/模糊搜索模式切换，切换后根据需要重新触发搜索
  Future<void> _handlePrecisionToggle(SettingsProvider settings) async {
    final keyword = _searchController.text.trim();
    final success = await settings.togglePrecisionSearch();
    if (success && mounted && keyword.isNotEmpty) {
      _performSearch();
    }
  }

  Widget _buildContent(BookSearchProvider provider) {
    // 空状态（没有书源）- 使用友好的空状态视图
    if (provider.emptyStateType == EmptyStateType.noSources) {
      return EmptyStateWidget(
        type: EmptyStateType.noSources,
        customTitle: provider.userFriendlyError?.title,
        customMessage: provider.userFriendlyError?.message,
        actions: [
          EmptyStateAction(
            label: '导入书源',
            icon: Icons.add,
            isPrimary: true,
            onPressed: _importSources,
          ),
          EmptyStateAction(
            label: '管理书源',
            icon: Icons.source,
            onPressed: () => context.push<void>(AppRouter.sourceList),
          ),
          EmptyStateAction(
            label: '更换范围',
            icon: Icons.tune,
            onPressed: _showScopeSelector,
          ),
          EmptyStateAction(
            label: '重新搜索',
            icon: Icons.refresh,
            onPressed: _retry,
          ),
        ],
      );
    }

    if (provider.isStopped) {
      return EmptyStateWidget(
        type: EmptyStateType.error,
        customTitle: '搜索已取消',
        customMessage: '取消前尚未找到书籍。',
        actions: [
          EmptyStateAction(
            label: '重新搜索',
            icon: Icons.refresh,
            isPrimary: true,
            onPressed: _retry,
          ),
        ],
      );
    }

    // 错误状态（网络错误等）
    // 搜索进行中时优先展示进度/空态，避免单书源失败直接打断整轮搜索。
    if (provider.hasError && !provider.isSearching && !provider.isPaused) {
      return _buildErrorView(provider);
    }

    // 搜索完成但无结果（精确搜索或范围受限时的针对性提示）
    if (provider.emptyStateType == EmptyStateType.noSearchResults &&
        provider.userFriendlyError != null &&
        !provider.isSearching) {
      return _buildEmptyResultWithActions(provider);
    }
    if (provider.isSearching || provider.isPaused) {
      return const SizedBox.shrink();
    }
    if (provider.sessionNotice case final notice?) {
      return Column(
        children: [
          Text(notice),
          TextButton(onPressed: _retry, child: const Text('重新搜索')),
        ],
      );
    }
    return _buildInitialView(provider);
  }

  /// 构建搜索无结果时的针对性提示（对齐 Android 空结果弹窗）
  Widget _buildEmptyResultWithActions(BookSearchProvider provider) {
    final error = provider.userFriendlyError!;

    final actions = <EmptyStateAction>[];
    for (final action in error.actions) {
      switch (action) {
        case ErrorAction.retry:
          actions.add(
            EmptyStateAction(
              label: provider.retryableSourceCount > 0 ? '重试失败书源' : '重新搜索',
              icon: Icons.refresh,
              onPressed: provider.retryableSourceCount > 0
                  ? () => provider.retryFailedSources()
                  : _retry,
            ),
          );
          break;
        case ErrorAction.togglePrecision:
          actions.add(
            EmptyStateAction(
              label: '关闭精确搜索',
              icon: Icons.filter_alt_off,
              isPrimary: true,
              onPressed: () {
                final keyword = _searchController.text.trim();
                final settings = context.read<SettingsProvider>();
                settings.togglePrecisionSearch().then((success) {
                  if (success && mounted && keyword.isNotEmpty) {
                    _performSearch();
                  }
                });
              },
            ),
          );
          break;
        case ErrorAction.changeScope:
          actions.add(
            EmptyStateAction(
              label: '切换到全部书源',
              icon: CupertinoIcons.globe,
              onPressed: () {
                setState(() => _searchOptions = const BookSearchOptions.all());
                final keyword = _searchController.text.trim();
                if (keyword.isNotEmpty) {
                  _performSearch();
                }
              },
            ),
          );
          break;
        default:
          break;
      }
    }

    return EmptyStateWidget(
      type: EmptyStateType.noSearchResults,
      customTitle: error.title,
      customMessage: '${error.message}\n\n${error.suggestion}',
      actions: actions,
    );
  }

  /// 构建书架搜索建议（输入时下拉，对齐 Android SearchActivity 书架建议）
  Widget _buildBookshelfSuggestions(BookSearchProvider provider) {
    final theme = Theme.of(context);
    final suggestions = provider.bookshelfSuggestions;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('书架匹配', style: theme.textTheme.titleSmall),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final book in suggestions)
              TextButton(
                style: _filterButtonStyle(theme),
                onPressed: () => _openBook(shelved: book, read: true),
                child: Text('续读 · ${book.name}'),
              ),
          ],
        ),
        const Divider(height: 16),
      ],
    );
  }

  /// 构建初始视图（搜索历史）
  Widget _buildInitialView(BookSearchProvider provider) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: _importSources,
          icon: const Icon(Icons.add),
          label: const Text('导入书源'),
        ),
        if (provider.searchHistory.isNotEmpty) ...[
          SearchHistoryWidget(
            history: provider.searchHistory,
            onHistoryTap: _onSearchKeywordTap,
            onHistoryDelete: (keyword) => provider.removeFromHistory(keyword),
            onClearAll: () => provider.clearHistory(),
          ),
          const SizedBox(height: 24),
        ],
        if (provider.searchHistory.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '输入书名或作者名开始搜索',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  /// 构建搜索结果列表
  Widget _buildResultList(BookSearchProvider provider) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, 20),
      sliver: SliverList.builder(
        itemCount: provider.searchResults.length,
        itemBuilder: (context, index) {
          final result = provider.searchResults[index];
          final shelved = provider.bookshelfMatch(result);
          final position = shelved?.readingPositionLabel();
          final savedSource = shelved?.originName.trim() ?? '';
          final routes = result.sourceCandidates;
          final primary = routes
              .where((r) => r.sourceUrl == result.origin)
              .firstOrNull;
          return Listener(
            key: ValueKey((
              result.origin,
              result.bookUrl,
              result.name,
              result.author,
            )),
            onPointerDown: (_) => provider.keepResultOrder(),
            child: Builder(
              builder: (row) => SearchBookItem(
                searchResult: result,
                evidence: primary == null
                    ? null
                    : provider.evidenceFor(primary).label,
                lastRead:
                    position != null &&
                        savedSource.isNotEmpty &&
                        savedSource != result.originName.trim()
                    ? '$savedSource · $position'
                    : position,
                onCompare: routes.length < 2
                    ? null
                    : () => _compare(row, result),
                onTap: () => _openBook(result: result, row: row),
                onRead: BookType.isWebFile(result.type, result.origin)
                    ? null
                    : () => _openBook(
                        result: result,
                        shelved: shelved,
                        read: true,
                        row: row,
                      ),
                keyword: provider.currentKeyword,
                sourceCount: result.originCount,
                isInBookshelf: provider.isInBookshelf(result),
                onAddToBookshelf: () => _addSearchResultToBookshelf(result),
                onShare: () => _shareSearchResult(result),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 构建错误视图（紧凑版）
  Widget _buildErrorView(BookSearchProvider provider) {
    final theme = Theme.of(context);
    final errorText = provider.error ?? '';
    final title = switch (errorText) {
      _ when errorText.contains('timeout') || errorText.contains('超时') =>
        '请求超时',
      _
          when errorText.contains('network') ||
              errorText.contains('网络') ||
              errorText.contains('SocketException') =>
        '网络连接失败',
      _ => '搜索出错',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.titleLarge),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const ValueKey('book-search-retry'),
          style: _filterButtonStyle(theme),
          onPressed: _retry,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('重试'),
        ),
      ],
    );
  }
}
