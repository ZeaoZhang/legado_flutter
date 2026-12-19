import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/constants/book_card_style.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/providers/rss_search_provider.dart';
import 'package:legado_ios/utils/app_router.dart';

/// RSS 全局文章搜索页面
///
/// 跨所有订阅源搜索文章，支持：
/// - 搜索标题、描述（为性能考虑不搜索正文）
/// - 显示文章来源（订阅源名称）
/// - 防抖搜索（500ms 延迟）
/// - 按源/分组筛选搜索范围
class RssGlobalSearchPage extends StatefulWidget {
  /// 初始搜索选项（可选）
  final RssSearchOptions? initialOptions;

  /// 初始搜索关键词（可选）
  final String? initialKeyword;

  const RssGlobalSearchPage({
    super.key,
    this.initialOptions,
    this.initialKeyword,
  });

  @override
  State<RssGlobalSearchPage> createState() => _RssGlobalSearchPageState();
}

class _RssGlobalSearchPageState extends State<RssGlobalSearchPage> {
  final TextEditingController _searchController = TextEditingController();

  // 当前搜索选项
  late RssSearchOptions _searchOptions;

  // 可用的分组列表
  List<String> _availableGroups = [];

  @override
  void initState() {
    super.initState();
    _searchOptions = widget.initialOptions ?? const RssSearchOptions.all();

    // 避免打开页面时展示上次搜索的错误/结果
    if (widget.initialKeyword == null ||
        widget.initialKeyword!.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<RssSearchProvider>().clearSearchResults();
        }
      });
    }

    // 加载可用分组
    _loadAvailableGroups();

    // 如果有初始关键词，设置并搜索
    if (widget.initialKeyword != null && widget.initialKeyword!.isNotEmpty) {
      _searchController.text = widget.initialKeyword!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _performSearch(widget.initialKeyword!);
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 加载可用的分组列表
  Future<void> _loadAvailableGroups() async {
    final provider = context.read<RssSearchProvider>();
    final groups = await provider.getAvailableGroups();
    if (mounted) {
      setState(() {
        _availableGroups = groups;
      });
    }
  }

  /// 执行搜索
  Future<void> _performSearch(String query) async {
    final provider = context.read<RssSearchProvider>();
    await provider.searchArticlesWithOptions(query, options: _searchOptions);
  }

  /// 显示搜索范围选择菜单
  void _showScopeSelector() {
    final theme = Theme.of(context);
    final rssSources = context.read<RSSManagementProvider>().rssSources;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => SafeArea(
          child: Column(
            children: [
              // 标题（固定）
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      CupertinoIcons.slider_horizontal_3,
                      color: theme.colorScheme.primary,
                    ),
                    Text(
                      '搜索范围',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // 可滚动内容
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    ListTile(
                      title: const Text('取消'),
                      onTap: () => Navigator.pop(context),
                    ),
                    // 全部
                    _buildScopeOption(
                      icon: CupertinoIcons.globe,
                      title: '全部订阅源',
                      subtitle: '搜索所有订阅源中的文章',
                      isSelected: _searchOptions.isAll,
                      onTap: () {
                        setState(() {
                          _searchOptions = const RssSearchOptions.all();
                        });
                        Navigator.pop(context);
                        if (_searchController.text.isNotEmpty) {
                          _performSearch(_searchController.text);
                        }
                      },
                    ),
                    // 按订阅源
                    if (rssSources.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Icon(
                              CupertinoIcons.news,
                              size: 16,
                              color: theme.colorScheme.outline,
                            ),
                            Text(
                              '按订阅源',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...(rssSources.map(
                        (source) => _buildScopeOption(
                          icon: CupertinoIcons.news_solid,
                          title: source.sourceName,
                          isSelected:
                              _searchOptions.scope ==
                                  SearchScope.singleSource &&
                              _searchOptions.sourceUrl == source.sourceUrl,
                          onTap: () {
                            setState(() {
                              _searchOptions = RssSearchOptions.singleSource(
                                source.sourceUrl,
                                name: source.sourceName,
                              );
                            });
                            Navigator.pop(context);
                            if (_searchController.text.isNotEmpty) {
                              _performSearch(_searchController.text);
                            }
                          },
                        ),
                      )),
                    ],
                    // 分组列表
                    if (_availableGroups.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Icon(
                              CupertinoIcons.folder,
                              size: 16,
                              color: theme.colorScheme.outline,
                            ),
                            Text(
                              '按分组',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...(_availableGroups.map(
                        (group) => _buildScopeOption(
                          icon: CupertinoIcons.folder_fill,
                          title: group,
                          isSelected:
                              _searchOptions.scope == SearchScope.group &&
                              _searchOptions.groupName == group,
                          onTap: () {
                            setState(() {
                              _searchOptions = RssSearchOptions.group(group);
                            });
                            Navigator.pop(context);
                            if (_searchController.text.isNotEmpty) {
                              _performSearch(_searchController.text);
                            }
                          },
                        ),
                      )),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScopeOption({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: subtitle != null
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Padding(
                padding: EdgeInsets.only(top: subtitle != null ? 2 : 0),
                child: Icon(
                  icon,
                  color: isSelected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: isSelected ? theme.colorScheme.primary : null,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (isSelected) ...[
                const SizedBox(width: 12),
                Padding(
                  padding: EdgeInsets.only(top: subtitle != null ? 2 : 0),
                  child: Icon(
                    CupertinoIcons.checkmark,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 监听 rssSources 变化，源增删/重命名时自动刷新来源标签显示
    final sourceMap = {
      for (final source in context.watch<RSSManagementProvider>().rssSources)
        source.sourceUrl: source,
    };

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('搜索文章'),
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => Navigator.of(context).pop(),
              child: const Icon(
                CupertinoIcons.back,
                size: 28,
                semanticLabel: '返回',
              ),
            ),
          ),
          // 搜索框和筛选器
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                children: [
                  _buildSearchBar(),
                  const SizedBox(height: 8),
                  _buildScopeChip(),
                ],
              ),
            ),
          ),
          // 内容区域
          _buildContentSliver(sourceMap),
        ],
      ),
    );
  }

  /// 构建搜索范围标签
  Widget _buildScopeChip() {
    final theme = Theme.of(context);

    // 根据搜索范围选择对应图标
    IconData scopeIcon;
    switch (_searchOptions.scope) {
      case SearchScope.all:
        scopeIcon = CupertinoIcons.globe;
        break;
      case SearchScope.singleSource:
        scopeIcon = CupertinoIcons.news_solid;
        break;
      case SearchScope.group:
        scopeIcon = CupertinoIcons.folder_fill;
        break;
      case SearchScope.customList:
        scopeIcon = CupertinoIcons.list_bullet;
        break;
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: _showScopeSelector,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(scopeIcon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _searchOptions.scopeDescription,
                  semanticsLabel:
                      '搜索范围：${_searchOptions.scopeDescription}，更改范围',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_down,
                size: 14,
                color: theme.colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建搜索框
  Widget _buildSearchBar() {
    final theme = Theme.of(context);

    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: CupertinoTextField(
        controller: _searchController,
        placeholder: '搜索标题、内容...',
        placeholderStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        prefix: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Icon(
            CupertinoIcons.search,
            color: theme.colorScheme.onSurfaceVariant,
            size: 20,
          ),
        ),
        suffix: _searchController.text.isNotEmpty
            ? CupertinoButton(
                padding: const EdgeInsets.only(right: 8),
                onPressed: () {
                  _searchController.clear();
                  context.read<RssSearchProvider>().clearSearchResults();
                  setState(() {});
                },
                child: Icon(
                  CupertinoIcons.clear_circled_solid,
                  color: theme.colorScheme.outline,
                  semanticLabel: '清空搜索',
                  size: 18,
                ),
              )
            : null,
        decoration: null,
        style: theme.textTheme.bodyLarge,
        autofocus: true,
        onChanged: (value) {
          // 触发重建以刷新清除按钮显示状态
          setState(() {});

          // 防抖：延迟 500ms 后搜索
          Future.delayed(const Duration(milliseconds: 500), () {
            if (!mounted) return;
            if (_searchController.text == value) {
              _performSearch(value);
            }
          });
        },
        onSubmitted: _performSearch,
      ),
    );
  }

  /// 构建内容区域
  Widget _buildContentSliver(Map<String, RssSource> sourceMap) {
    final theme = Theme.of(context);

    return Consumer<RssSearchProvider>(
      builder: (context, provider, child) {
        // 搜索中
        if (provider.isSearching) {
          return const SliverFillRemaining(
            child: Center(child: CupertinoActivityIndicator()),
          );
        }

        // 错误状态
        if (provider.hasError) {
          return SliverFillRemaining(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      CupertinoIcons.exclamationmark_circle,
                      size: 48,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      provider.error!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        // 空状态或输入不足
        if (_searchController.text.trim().length < 2) {
          return SliverFillRemaining(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.search,
                      size: 36,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '搜索${_searchOptions.scopeDescription}中的文章',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '输入至少 2 个字符开始搜索',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // 无结果
        if (!provider.hasResults) {
          return SliverFillRemaining(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.doc_text_search,
                      size: 36,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '未找到相关文章',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '尝试使用其他关键词或调整搜索范围',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // 搜索结果列表
        return SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 结果统计
              _buildResultHeader(provider.searchResults.length),
              // 结果列表
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                itemCount: provider.searchResults.length,
                itemBuilder: (context, index) {
                  final article = provider.searchResults[index];
                  return _buildArticleItem(article, sourceMap);
                },
              ),
              const SizedBox(height: 32),
            ],
          ),
        );
      },
    );
  }

  /// 构建结果统计头部
  Widget _buildResultHeader(int count) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            CupertinoIcons.doc_text,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          Text(
            '找到 $count 篇相关文章',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArticleItem(
    RssArticle article,
    Map<String, RssSource> sourceMap,
  ) {
    final theme = Theme.of(context);
    final source = sourceMap[article.origin];

    return Card(
      margin: BookCardStyle.cardMargin,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BookCardStyle.cardBorderRadius,
      ),
      color: theme.colorScheme.surface,
      child: InkWell(
        onTap: () => _openArticle(article, source),
        borderRadius: BookCardStyle.cardBorderRadius,
        child: Padding(
          padding: BookCardStyle.cardPadding,
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 来源标签
                if (source != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        source.sourceName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                // 标题
                Text(
                  article.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: article.read
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: BookCardStyle.rowSpacingSmall),
                // 发布日期
                if (article.pubDate != null)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          CupertinoIcons.time,
                          size: BookCardStyle.infoIconSize,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      const SizedBox(width: BookCardStyle.iconTextSpacing),
                      Expanded(
                        child: Text(
                          article.formattedPubDate,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                // 描述
                if (article.description?.isNotEmpty == true) ...[
                  const SizedBox(height: BookCardStyle.rowSpacingSmall),
                  Text(
                    article.getDisplayDescription(100),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openArticle(RssArticle article, RssSource? source) async {
    if (source != null) {
      context.goToRssArticleReader(source: source, article: article);
    } else {
      // 没有找到对应的源，创建一个临时源
      final tempSource = RssSource(
        sourceUrl: article.origin,
        sourceName: article.sort,
      );
      context.goToRssArticleReader(source: tempSource, article: article);
    }
  }
}
