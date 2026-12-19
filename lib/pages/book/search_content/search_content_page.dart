import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/search_content_result.dart';
import 'package:legado_ios/providers/search_content_provider.dart';
import 'package:legado_ios/pages/book/search_content/widgets/search_result_item.dart';
import 'package:legado_ios/pages/book/search_content/widgets/search_history_list.dart';
import 'package:legado_ios/utils/navigation_utils.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 内容搜索页面
class SearchContentPage extends StatefulWidget {
  final Book book;
  final String? initialKeyword;

  final ReadBookProvider? reader;

  const SearchContentPage({
    super.key,
    required this.book,
    this.initialKeyword,
    this.reader,
  });

  @override
  State<SearchContentPage> createState() => _SearchContentPageState();
}

class _SearchContentPageState extends State<SearchContentPage> {
  late SearchContentProvider _provider;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _provider = SearchContentProvider();
    _provider.setBook(widget.book);
    _provider.loadSearchHistory();

    // 如果有初始关键词，自动搜索
    if (widget.initialKeyword != null && widget.initialKeyword!.isNotEmpty) {
      _searchController.text = widget.initialKeyword!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startSearch();
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _provider.dispose();
    super.dispose();
  }

  void _startSearch() {
    final keyword = _searchController.text.trim();
    if (keyword.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入搜索关键词')));
      return;
    }

    _searchFocusNode.unfocus();
    if (_provider.useRegex) {
      try {
        RegExp(keyword);
      } on FormatException {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('正则表达式格式有误')));
        return;
      }
    }
    _provider.startSearch(widget.book, keyword, reader: widget.reader);
  }

  void _onHistoryTap(String keyword) {
    _searchController.text = keyword;
    _startSearch();
  }

  void _onResultTap(SearchContentResult result) {
    // 返回搜索结果给阅读器
    context.popIfPossible(result);
  }

  void _showSearchOptions() {
    showDialog(
      context: context,
      builder: (context) => _SearchOptionsDialog(provider: _provider),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _provider,
      child: Scaffold(
        appBar: _buildAppBar(),
        body: Consumer<SearchContentProvider>(
          builder: (context, provider, child) {
            if (provider.searchKeyword.isEmpty) {
              return SearchHistoryList(
                history: provider.searchHistory,
                onHistoryTap: _onHistoryTap,
                onHistoryDelete: provider.removeFromHistory,
                onClearAll: provider.clearHistory,
              );
            }
            if (provider.results.isEmpty && !provider.isSearching) {
              return IOSEmptyState(
                icon: Icons.search_off,
                title: '未找到匹配结果',
                subtitle:
                    '${provider.searchCoverageSummary}。'
                    '${provider.searchScopeDescription}。请尝试其他关键词。',
              );
            }
            return CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (provider.isSearching)
                  SliverToBoxAdapter(child: _buildSearchProgress(provider)),
                SliverToBoxAdapter(child: _buildSearchStats(provider)),
                SliverList.builder(
                  itemCount: provider.results.length,
                  itemBuilder: (_, index) {
                    final result = provider.results[index];
                    return SearchResultItem(
                      result: result,
                      onTap: () => _onResultTap(result),
                      isCurrentChapter:
                          result.chapterIndex == widget.book.durChapterIndex,
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      titleSpacing: 0,
      toolbarHeight: MediaQuery.textScalerOf(context).scale(22) + 40,
      title: TextField(
        controller: _searchController,
        focusNode: _searchFocusNode,
        autofocus: widget.initialKeyword == null,
        style: const TextStyle(fontSize: 17),
        decoration: InputDecoration(
          hintText: '搜索书籍内容',
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 8,
          ),
          suffixIcon: ValueListenableBuilder(
            valueListenable: _searchController,
            builder: (_, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: '清空搜索内容',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchController.clear();
                      _provider.clearResults();
                      _searchFocusNode.requestFocus();
                    },
                  ),
          ),
        ),
        textInputAction: TextInputAction.search,
        onSubmitted: (value) => _startSearch(),
        onChanged: (value) {
          if (value.isEmpty) _provider.clearResults();
        },
      ),
      actions: [
        // 搜索选项按钮
        Consumer<SearchContentProvider>(
          builder: (context, provider, child) {
            return IconButton(
              icon: Badge(
                isLabelVisible: provider.caseSensitive || provider.useRegex,
                child: const Icon(Icons.tune),
              ),
              tooltip: '搜索选项',
              onPressed: _showSearchOptions,
            );
          },
        ),
        // 搜索按钮
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: '搜索',
          onPressed: _startSearch,
        ),
      ],
    );
  }

  Widget _buildSearchProgress(SearchContentProvider provider) {
    return Column(
      children: [
        LinearProgressIndicator(value: provider.searchProgress),
        if (provider.currentChapterTitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              '正在搜索：${provider.currentChapterTitle}',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSearchStats(SearchContentProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final statisticsText = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                provider.searchStatistics,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                provider.searchScopeDescription,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );

          final cancelButton = provider.isSearching
              ? TextButton.icon(
                  onPressed: () => provider.cancelSearch(),
                  icon: const Icon(Icons.stop, size: 18),
                  label: const Text('取消'),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                )
              : null;

          if (cancelButton != null && constraints.maxWidth < 340) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                statisticsText,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: cancelButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: statisticsText),
              if (cancelButton != null) ...[
                const SizedBox(width: 12),
                cancelButton,
              ],
            ],
          );
        },
      ),
    );
  }
}

/// 搜索选项对话框
class _SearchOptionsDialog extends StatefulWidget {
  final SearchContentProvider provider;

  const _SearchOptionsDialog({required this.provider});

  @override
  State<_SearchOptionsDialog> createState() => _SearchOptionsDialogState();
}

class _SearchOptionsDialogState extends State<_SearchOptionsDialog> {
  late bool _caseSensitive;
  late bool _useRegex;

  @override
  void initState() {
    super.initState();
    _caseSensitive = widget.provider.caseSensitive;
    _useRegex = widget.provider.useRegex;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      title: const Text('搜索选项'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            title: const Text('区分大小写'),
            subtitle: const Text('精确匹配大小写字母'),
            value: _caseSensitive,
            onChanged: (value) {
              setState(() {
                _caseSensitive = value;
              });
            },
          ),
          SwitchListTile(
            title: const Text('使用正则表达式'),
            subtitle: const Text('支持高级搜索模式'),
            value: _useRegex,
            onChanged: (value) {
              setState(() {
                _useRegex = value;
              });
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () {
            widget.provider.setSearchOptions(
              caseSensitive: _caseSensitive,
              useRegex: _useRegex,
            );
            Navigator.pop(context);
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}
