import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/toc_provider.dart';
import 'package:legado_ios/utils/chapter_position.dart';

/// 目录搜索页面
/// 提供章节搜索功能，支持关键词高亮显示
class TocSearchPage extends StatefulWidget {
  final Book book;
  final TocProvider provider;

  const TocSearchPage({super.key, required this.book, required this.provider});

  @override
  State<TocSearchPage> createState() => _TocSearchPageState();
}

class _TocSearchPageState extends State<TocSearchPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    // 自动聚焦搜索框
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// 执行搜索
  void _performSearch(String keyword) {
    setState(() {});
    widget.provider.searchChapters(keyword);
  }

  /// 清空搜索
  void _clearSearch() {
    _searchController.clear();
    _performSearch('');
    _focusNode.requestFocus();
  }

  /// 打开章节（返回章节索引）
  void _openChapter(BookChapter chapter) {
    Navigator.pop(context, chapter.index);
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: widget.provider,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: MediaQuery.textScalerOf(context).scale(17) + 40,
          title: TextField(
            controller: _searchController,
            focusNode: _focusNode,
            decoration: InputDecoration(
              hintText: '章名或章号',
              border: InputBorder.none,
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      tooltip: '清空章节搜索',
                      icon: const Icon(Icons.clear),
                      onPressed: _clearSearch,
                    )
                  : null,
            ),
            onChanged: _performSearch,
          ),
        ),
        body: Consumer<TocProvider>(
          builder: (context, provider, child) {
            final keyword = provider.searchKeyword;

            final chapters = provider.filteredChapters;
            if (keyword.isEmpty || chapters.isEmpty) {
              final theme = Theme.of(context);
              final ink = theme.colorScheme.onSurfaceVariant;
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Icon(
                        keyword.isEmpty ? Icons.search : Icons.search_off,
                        size: 64,
                        color: ink,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        keyword.isEmpty ? '输入关键词搜索章节' : '未找到匹配的章节',
                        style: theme.textTheme.bodyLarge?.copyWith(color: ink),
                      ),
                      if (keyword.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          '搜索: "$keyword"',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: ink,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }

            // 显示搜索结果
            return ListView.builder(
              itemCount: chapters.length,
              itemBuilder: (context, index) {
                final chapter = chapters[index];
                final isCurrentReading =
                    chapter.index == provider.currentChapterIndex;

                return _SearchResultItem(
                  chapter: chapter,
                  chapterNumber: provider.numbering.numberAt(chapter.index),
                  keyword: keyword,
                  isCurrentReading: isCurrentReading,
                  onTap: () => _openChapter(chapter),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// 搜索结果项
/// 显示章节信息，并高亮关键词
class _SearchResultItem extends StatelessWidget {
  final BookChapter chapter;
  final int chapterNumber;
  final String keyword;
  final bool isCurrentReading;
  final VoidCallback onTap;

  const _SearchResultItem({
    required this.chapter,
    required this.chapterNumber,
    required this.keyword,
    required this.isCurrentReading,
    required this.onTap,
  });

  /// 高亮关键词
  List<TextSpan> _highlightKeyword(
    String text,
    String keyword,
    Color highlightColor,
  ) {
    if (keyword.isEmpty) {
      return [TextSpan(text: text)];
    }

    final spans = <TextSpan>[];
    final lowerText = text.toLowerCase();
    final lowerKeyword = keyword.toLowerCase();
    int start = 0;

    while (start < text.length) {
      final index = lowerText.indexOf(lowerKeyword, start);
      if (index == -1) {
        // 没有更多匹配，添加剩余文本
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }

      // 添加关键词之前的文本
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }

      // 添加高亮的关键词
      spans.add(
        TextSpan(
          text: text.substring(index, index + keyword.length),
          style: TextStyle(
            backgroundColor: highlightColor,
            fontWeight: FontWeight.bold,
          ),
        ),
      );

      start = index + keyword.length;
    }

    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final title = chapter.getDisplayTitle();
    // 当前阅读章节的背景色
    final backgroundColor = isCurrentReading
        ? colorScheme.primaryContainer.withValues(alpha: 0.3)
        : null;

    // 高亮颜色
    final highlightColor = colorScheme.primary.withValues(alpha: 0.3);

    return Material(
      color: backgroundColor,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              // 缓存状态图标
              Icon(
                chapter.isCached
                    ? Icons.cloud_done
                    : Icons.cloud_download_outlined,
                color: chapter.isCached
                    ? Colors.green[600]
                    : colorScheme.outline,
                size: 20,
              ),
              const SizedBox(width: 12),

              // 章节信息
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 章节标题（高亮关键词）
                    Text.rich(
                      TextSpan(
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: isCurrentReading
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                          fontWeight: isCurrentReading
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        children: _highlightKeyword(
                          title,
                          keyword,
                          highlightColor,
                        ),
                      ),
                    ),

                    if (!chapter.isVolume &&
                        chapterNumberFromTitle(title) == null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '第$chapterNumber章',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // 当前阅读标识
              if (isCurrentReading) ...[
                const SizedBox(width: 8),
                Chip(
                  label: const Text('当前', style: TextStyle(fontSize: 12)),
                  backgroundColor: colorScheme.primary,
                  labelStyle: TextStyle(color: colorScheme.onPrimary),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
