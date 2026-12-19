import 'package:flutter/material.dart';
import 'package:legado_ios/constants/book_card_style.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/app_router.dart';

/// RSS 文章搜索页面
class RssArticleSearchPage extends StatefulWidget {
  const RssArticleSearchPage({super.key, required this.source});

  final RssSource source;

  @override
  State<RssArticleSearchPage> createState() => _RssArticleSearchPageState();
}

class _RssArticleSearchPageState extends State<RssArticleSearchPage> {
  final TextEditingController _searchController = TextEditingController();
  final RssRepository _repository = RssRepository(
    databaseService: DatabaseService(),
  );

  List<RssArticle> _searchResults = [];
  bool _isSearching = false;
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 执行搜索
  Future<void> _performSearch(String query) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) {
      if (!mounted) return;
      setState(() {
        _searchResults = [];
        _error = null;
        _isSearching = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _isSearching = true;
      _error = null;
    });

    try {
      // 搜索文章：标题、描述、正文
      final results = await _repository.searchArticles(
        origin: widget.source.sourceUrl,
        keyword: trimmedQuery,
      );

      // 防止异步返回覆盖新输入的结果
      if (!mounted) return;
      if (_searchController.text.trim() != trimmedQuery) return;

      setState(() {
        _searchResults = results;
      });
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssArticleSearch] 搜索失败', e, stackTrace);
      if (!mounted) return;
      setState(() {
        _error = '搜索失败: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSearching = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(24) + 32,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: '返回',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: _buildSearchBar(),
      ),
      body: _buildBody(),
    );
  }

  /// 构建搜索框
  Widget _buildSearchBar() {
    final theme = Theme.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            width: 1,
          ),
        ),
        child: TextField(
          controller: _searchController,
          autofocus: true,
          style: theme.textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: '搜索文章标题、内容...',
            hintStyle: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            suffixIconConstraints: const BoxConstraints(minHeight: 44),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 清空按钮
                if (_searchController.text.isNotEmpty)
                  IconButton(
                    tooltip: '清空搜索',
                    visualDensity: VisualDensity.standard,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _searchResults = [];
                        _error = null;
                        _isSearching = false;
                      });
                    },
                    icon: Icon(
                      Icons.cancel,
                      size: 18,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                // 搜索按钮
                IconButton(
                  tooltip: '搜索',
                  visualDensity: VisualDensity.standard,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  onPressed: () => _performSearch(_searchController.text),
                  icon: Icon(
                    Icons.search,
                    size: 22,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          textInputAction: TextInputAction.search,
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
      ),
    );
  }

  Widget _buildBody() {
    final theme = Theme.of(context);

    // 搜索中
    if (_isSearching) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              '搜索中...',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    // 错误状态
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Card(
            elevation: 0,
            color: theme.colorScheme.error.withValues(alpha: 0.08),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: theme.colorScheme.error.withValues(alpha: 0.2),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 40,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 空状态
    if (_searchController.text.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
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
                  Icons.search,
                  size: 40,
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '输入关键词搜索文章',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 无结果
    if (_searchResults.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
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
                  Icons.search_off,
                  size: 40,
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '未找到相关文章',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '尝试使用其他关键词',
                textAlign: TextAlign.center,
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
    return Column(
      children: [
        // 结果统计
        _buildResultHeader(),
        // 结果列表
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: _searchResults.length,
            itemBuilder: (context, index) {
              final article = _searchResults[index];
              return _buildArticleItem(article);
            },
          ),
        ),
      ],
    );
  }

  /// 构建结果统计头部
  Widget _buildResultHeader() {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final icon = Icon(
              Icons.article_outlined,
              size: 16,
              color: theme.colorScheme.primary,
            );
            final label = Text(
              '找到 ${_searchResults.length} 篇相关文章',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            );

            if (constraints.maxWidth < 260) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [icon, const SizedBox(height: 8), label],
              );
            }

            return Row(
              children: [
                icon,
                const SizedBox(width: 8),
                Expanded(child: label),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildArticleItem(RssArticle article) {
    final theme = Theme.of(context);

    return Card(
      margin: BookCardStyle.cardMargin,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BookCardStyle.cardBorderRadius,
      ),
      color: theme.colorScheme.surface,
      child: InkWell(
        onTap: () => _openArticle(article),
        borderRadius: BookCardStyle.cardBorderRadius,
        child: Padding(
          padding: BookCardStyle.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                Wrap(
                  spacing: BookCardStyle.iconTextSpacing,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.access_time,
                      size: BookCardStyle.infoIconSize,
                      color: theme.colorScheme.outline,
                    ),
                    Text(
                      article.formattedPubDate,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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
    );
  }

  Future<void> _openArticle(RssArticle article) async {
    context.goToRssArticleReader(source: widget.source, article: article);
  }
}
