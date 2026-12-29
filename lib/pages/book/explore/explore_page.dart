import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/book_source_groups.dart';
import 'package:legado_ios/widgets/common/book_source_group_picker.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/pages/book/explore/widgets/explore_source_item.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/providers/explore_provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _CategoryRow extends StatefulWidget {
  const _CategoryRow({required this.provider, required this.source});

  final ExploreProvider provider;
  final BookSource source;

  @override
  State<_CategoryRow> createState() => _CategoryRowState();
}

class _CategoryRowState extends State<_CategoryRow> {
  Timer? _expiryTimer;
  DateTime? _expiry;

  @override
  void initState() {
    super.initState();
    _requestCount();
  }

  @override
  void didUpdateWidget(_CategoryRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.source, widget.source) ||
        oldWidget.provider != widget.provider) {
      oldWidget.provider.cancelPendingExploreKindCount(oldWidget.source);
      _requestCount();
    }
  }

  void _requestCount() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.provider.requestExploreKindCount(widget.source);
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    widget.provider.cancelPendingExploreKindCount(widget.source);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final provider = widget.provider;
    final result = provider.exploreKindStatus(source);
    final expires = result?.expires;
    if (_expiry != expires) {
      _expiry = expires;
      _expiryTimer?.cancel();
      if (expires != null) {
        _expiryTimer = Timer(expires.difference(DateTime.now()), () {
          widget.provider.requestExploreKindCount(widget.source);
        });
      }
    }
    final status = switch (result) {
      null => '正在加载分类',
      (count: null, expires: _) => '分类加载失败，点击重试',
      (count: 0, expires: _) => '暂无分类',
      (count: final count?, expires: _) => '$count 个分类',
    };
    return ExploreSourceItem(
      source: source,
      status: status,
      onTap: () => context.goToExploreSource(source),
    );
  }
}

class _ExplorePageState extends State<ExplorePage>
    with AutomaticKeepAliveClientMixin {
  final _categoryQuery = TextEditingController();
  final _sourceQuery = TextEditingController();
  final _categoryScroll = ScrollController();
  final _finderScroll = ScrollController();
  bool _initialLoadPending = true;
  bool _showFilters = false;
  String _submittedQuery = '';
  bool _isReloadingSources = false;
  bool _reloadQueued = false;
  bool _findSources = false;
  String? _categoryGroup;
  List<BookSource>? _indexedSources;
  late BookSourceGroups _categoryGroups;
  late List<String> _categoryNames;
  int? _categoryType;
  static const _categoryTypes = {
    -1: '全部书源',
    BookType.text: '仅文字书源',
    BookType.audio: '仅音频书源',
    BookType.image: '仅漫画书源',
    BookType.file: '仅文件书源',
  };

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<ExploreProvider>();
      setState(() => _initialLoadPending = false);
      if (provider.exploreSources.isEmpty && !provider.isLoadingSources) {
        _reloadSources();
      }
    });
  }

  void _switchMode(bool findSources) {
    if (_findSources == findSources) return;
    FocusScope.of(context).unfocus();
    setState(() => _findSources = findSources);
    if (findSources) {
      final provider = context.read<BookSourceProvider>();
      if (provider.sources.isEmpty && !provider.isLoading) {
        provider.loadSources();
      }
    }
  }

  @override
  void dispose() {
    _categoryQuery.dispose();
    _sourceQuery.dispose();
    _categoryScroll.dispose();
    _finderScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: CustomScrollView(
        controller: _findSources ? _finderScroll : _categoryScroll,
        key: PageStorageKey(
          _findSources ? 'explore-source-finder' : 'explore-categories',
        ),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('发现'),
            automaticallyImplyLeading: false,
            transitionBetweenRoutes: false,
            backgroundColor: theme.scaffoldBackgroundColor,
            border: null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '搜书',
                  onPressed: context.goToSearch,
                  icon: const Icon(CupertinoIcons.search, size: 22),
                ),
                if (!_findSources)
                  IconButton(
                    tooltip: '筛选',
                    isSelected: _showFilters,
                    onPressed: () {
                      FocusScope.of(context).unfocus();
                      if (!_showFilters) _categoryScroll.jumpTo(0);
                      setState(() => _showFilters = !_showFilters);
                    },
                    icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 22),
                    selectedIcon: const Icon(
                      CupertinoIcons.slider_horizontal_3,
                      size: 22,
                      semanticLabel: '筛选已展开',
                    ),
                  ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  _choice('逛分类', !_findSources, () => _switchMode(false)),
                  _choice('找书源', _findSources, () => _switchMode(true)),
                ],
              ),
            ),
          ),
          if (_findSources) ..._buildSourceFinder() else ..._buildCategories(),
        ],
      ),
    );
  }

  Widget _choice(String label, bool selected, VoidCallback action) {
    return ChoiceChip(
      label: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .65,
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      selected: selected,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      onSelected: (_) => action(),
    );
  }

  Widget _clearCondition(String label, VoidCallback action) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: OutlinedButton.icon(
        onPressed: action,
        icon: const Icon(CupertinoIcons.xmark, size: 14),
        label: Text('清除$label', maxLines: 2, overflow: TextOverflow.ellipsis),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          foregroundColor: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _buildFilterPanel() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('名称'),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: CupertinoSearchTextField(
              controller: _categoryQuery,
              placeholder: '输入书源名称',
              onChanged: (value) {
                if (value.isEmpty) _setCategoryQuery('');
              },
              onSubmitted: (value) => _setCategoryQuery(value.trim()),
            ),
          ),
          const SizedBox(height: 8),
          const Text('类型'),
          Wrap(
            spacing: 8,
            children: [
              for (final entry in _categoryTypes.entries)
                _choice(entry.value, entry.key == (_categoryType ?? -1), () {
                  setState(
                    () => _categoryType = entry.key == -1 ? null : entry.key,
                  );
                }),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildCategories() {
    final provider = context.watch<ExploreProvider>();
    final allSources = provider.exploreSources;
    // Loads and searches replace the list. Category count updates reuse it.
    if (!identical(_indexedSources, allSources)) {
      _categoryGroups = BookSourceGroups();
      for (final source in allSources) {
        _categoryGroups.add(source.bookSourceGroup, source.bookSourceUrl);
      }
      _categoryNames = _categoryGroups.names;
      _indexedSources = allSources;
    }
    final groups = _categoryGroups;
    final names = _categoryNames;
    final selected = _categoryGroup;
    final selectedUrls = selected == null ? null : groups.urls(selected);
    final sources = selectedUrls == null && _categoryType == null
        ? allSources
        : allSources.where((source) {
            return (_categoryType == null ||
                    source.bookSourceType == _categoryType) &&
                (selectedUrls == null ||
                    selectedUrls.contains(source.bookSourceUrl));
          }).toList();
    return [
      if (_showFilters) SliverToBoxAdapter(child: _buildFilterPanel()),
      if (_submittedQuery.isNotEmpty ||
          _categoryType != null ||
          _categoryGroup != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                if (_submittedQuery.isNotEmpty)
                  _clearCondition('名称：$_submittedQuery', () {
                    _categoryQuery.clear();
                    _setCategoryQuery('');
                  }),
                if (_categoryType != null)
                  _clearCondition('类型：${_categoryTypes[_categoryType]}', () {
                    setState(() => _categoryType = null);
                  }),
                if (_categoryGroup != null)
                  _clearCondition('分组：$_categoryGroup', () {
                    setState(() => _categoryGroup = null);
                  }),
              ],
            ),
          ),
        ),
      if (names.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (names.length > 3)
                  IconButton(
                    tooltip: '按分组筛选',
                    icon: const Icon(CupertinoIcons.list_bullet),
                    onPressed: () => showBookSourceGroupPicker(
                      context,
                      groups: groups,
                      total: allSources.length,
                      selected: selected,
                      onSelected: (value) =>
                          setState(() => _categoryGroup = value),
                    ),
                  ),
                Expanded(
                  child: SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(20) + 32,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: names.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final name = index == 0 ? null : names[index - 1];
                        return Center(
                          child: _choice(
                            name ?? '全部',
                            sameSourceGroup(selected, name),
                            () => setState(() => _categoryGroup = name),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      if (provider.isLoadingSources ||
          (_initialLoadPending && allSources.isEmpty))
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CupertinoActivityIndicator(),
          ),
        )
      else if (provider.sourceListError case final error?)
        SliverToBoxAdapter(child: _buildErrorView(error))
      else if (sources.isNotEmpty)
        _buildCategoryList(provider, sources)
      else if (_submittedQuery.isEmpty &&
          _categoryGroup == null &&
          _categoryType == null)
        SliverToBoxAdapter(
          child: _emptyState(
            '暂无可逛分类',
            '找书源',
            () => _switchMode(true),
            message: '请导入并启用支持发现的书源。',
          ),
        )
      else
        SliverToBoxAdapter(
          child: _emptyState('没有匹配的书源', '清除筛选', () {
            FocusScope.of(context).unfocus();
            _categoryQuery.clear();
            setState(() {
              _categoryGroup = null;
              _categoryType = null;
              _showFilters = false;
            });
            _setCategoryQuery('');
          }),
        ),
    ];
  }

  void _setCategoryQuery(String query) {
    if (_submittedQuery == query) return;
    setState(() => _submittedQuery = query);
    _reloadSources();
  }

  Future<void> _reloadSources() async {
    if (_isReloadingSources) {
      _reloadQueued = true;
      return;
    }
    final provider = context.read<ExploreProvider>();
    _isReloadingSources = true;
    try {
      do {
        _reloadQueued = false;
        if (_submittedQuery.isNotEmpty) {
          await provider.searchExploreSources(_submittedQuery);
        } else {
          await provider.loadExploreSources();
        }
      } while (mounted && _reloadQueued);
    } finally {
      _isReloadingSources = false;
    }
  }

  Widget _buildErrorView(String message) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Icon(
              CupertinoIcons.wifi_slash,
              size: 32,
              color: theme.colorScheme.error,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '加载失败',
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: _reloadSources,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryList(
    ExploreProvider provider,
    List<BookSource> sources,
  ) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      sliver: SliverList.builder(
        itemCount: sources.length,
        itemBuilder: (context, index) {
          final item = sources[index];
          return _CategoryRow(provider: provider, source: item);
        },
      ),
    );
  }

  List<Widget> _buildSourceFinder() {
    final provider = context.watch<BookSourceProvider>();
    final query = _sourceQuery.text.trim().toLowerCase();
    final sources = query.isEmpty
        ? provider.sources
        : provider.sources.where((source) {
            return source.bookSourceName.toLowerCase().contains(query) ||
                _domain(source).toLowerCase().contains(query) ||
                (source.bookSourceGroup?.toLowerCase().contains(query) ??
                    false);
          }).toList();
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: CupertinoSearchTextField(
              controller: _sourceQuery,
              placeholder: '名称、域名或分组',
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Center(
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () =>
                context.goToSourceImportExport(initialTab: 'import'),
            child: const Text('导入书源'),
          ),
        ),
      ),
      if (provider.isLoading)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CupertinoActivityIndicator(),
          ),
        )
      else if (provider.error != null)
        SliverToBoxAdapter(
          child: _emptyState('加载书源失败。', '重试', provider.loadSources),
        )
      else if (sources.isEmpty)
        SliverToBoxAdapter(
          child: query.isNotEmpty && provider.sources.isNotEmpty
              ? _emptyState('没有匹配的书源', '清除筛选', () {
                  FocusScope.of(context).unfocus();
                  setState(_sourceQuery.clear);
                })
              : _emptyState(
                  '暂无书源',
                  '管理书源',
                  context.goToSourceList,
                  message: '导入书源规则后，可在这里按名称或分组查找。',
                ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          sliver: SliverList.builder(
            itemCount: sources.length,
            itemBuilder: (context, index) {
              final source = sources[index];
              final status = [
                _domain(source),
                if (!source.enabled) '已禁用',
              ].where((value) => value.isNotEmpty).join(' · ');
              return ExploreSourceItem(
                source: source,
                status: status,
                onTap: () => context.goToSourceEdit(source.bookSourceUrl),
              );
            },
          ),
        ),
    ];
  }

  String _domain(BookSource source) =>
      Uri.tryParse(source.bookSourceUrl)?.host ?? '';

  Widget _emptyState(String title, String button, VoidCallback action, {String? message}) {
    return IOSEmptyState(
      icon: CupertinoIcons.compass,
      title: title,
      subtitle: message,
      buttonText: button,
      onButtonPressed: action,
    );
  }
}
