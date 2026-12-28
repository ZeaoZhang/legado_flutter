import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/toc_provider.dart';
import 'package:legado_ios/pages/book/toc/widgets/chapter_list_item.dart';
import 'package:legado_ios/pages/book/toc/widgets/chapter_section_header.dart';
import 'package:legado_ios/pages/book/toc/widgets/toc_filter_bar.dart';
import 'package:legado_ios/pages/book/toc/widgets/cache_progress_indicator.dart';
import 'package:legado_ios/utils/app_router.dart';

/// 目录页面
/// 显示书籍章节目录，支持搜索、排序、筛选、缓存管理等功能
class TocPage extends StatefulWidget {
  final Book book;
  final int? currentChapterIndex;

  const TocPage({super.key, required this.book, this.currentChapterIndex});

  @override
  State<TocPage> createState() => _TocPageState();
}

class _TocPageState extends State<TocPage> {
  late final TocProvider _provider;
  int _locationRevision = 0;

  @override
  void initState() {
    super.initState();
    _provider = TocProvider();
    _loadChapters();
  }

  @override
  void dispose() {
    _provider.dispose();
    super.dispose();
  }

  /// 加载章节列表
  Future<void> _loadChapters() async {
    await _provider.loadChapters(widget.book.bookUrl);
    if (mounted && widget.currentChapterIndex != null) {
      _provider.updateCurrentChapterIndex(widget.currentChapterIndex!);
    }
  }

  /// 刷新章节列表
  Future<void> _refreshChapters() async {
    if (_provider.isLoading) return;
    await _provider.refreshChapters();
    if (!mounted ||
        _provider.errorMessage == null ||
        _provider.allChapters.isEmpty) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('刷新未完成，保留原目录。'),
          action: SnackBarAction(label: '重试', onPressed: _refreshChapters),
        ),
      );
  }

  /// 跳转到当前章节
  void _scrollToCurrentChapter() {
    final index = _provider.currentChapterIndex;
    if (index == null || _provider.isLoading) return;
    if ((_provider.getChapterPositionInFilteredList(index) ?? -1) < 0) {
      _provider.setFilterType(FilterType.all);
    }
    setState(() => _locationRevision++);
  }

  /// 显示章节操作菜单
  void _showChapterMenu(BookChapter chapter) {
    showModalBottomSheet(
      context: context,
      builder: (context) => _buildChapterMenu(chapter),
    );
  }

  /// 构建章节操作菜单
  Widget _buildChapterMenu(BookChapter chapter) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 章节标题
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              chapter.getDisplayTitle(),
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Divider(height: 1),

          // 菜单项
          ListTile(
            leading: const Icon(Icons.play_arrow),
            title: const Text('阅读本章'),
            onTap: () {
              Navigator.pop(context);
              _openChapter(chapter);
            },
          ),
          ListTile(
            leading: Icon(chapter.isCached ? Icons.delete : Icons.download),
            title: Text(chapter.isCached ? '清除缓存' : '缓存本章'),
            onTap: () async {
              Navigator.pop(context);
              if (chapter.isCached) {
                await _clearChapterCache(chapter);
              } else {
                await _cacheChapter(chapter);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_for_offline),
            title: const Text('从此章开始缓存'),
            onTap: () {
              Navigator.pop(context);
              _showBatchCacheDialog(startChapter: chapter);
            },
          ),
          if (_provider.currentChapterIndex != null &&
              chapter.index < _provider.currentChapterIndex!) ...[
            ListTile(
              leading: const Icon(Icons.delete_sweep),
              title: const Text('清除之前的缓存'),
              onTap: () async {
                Navigator.pop(context);
                await _clearCacheBeforeCurrent();
              },
            ),
          ],
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('复制章节标题'),
            onTap: () {
              Navigator.pop(context);
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已复制章节标题')));
            },
          ),
        ],
      ),
    );
  }

  /// 打开章节（返回章节索引）
  void _openChapter(BookChapter chapter) {
    Navigator.pop(context, chapter.index);
  }

  /// 缓存单个章节
  Future<void> _cacheChapter(BookChapter chapter) async {
    final success = await _provider.cacheChapter(chapter);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(success ? '缓存成功' : '缓存失败')));
    }
  }

  /// 清除单个章节缓存
  Future<void> _clearChapterCache(BookChapter chapter) async {
    final success = await _provider.clearChapterCache(chapter);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(success ? '已清除缓存' : '清除失败')));
    }
  }

  /// 清除当前章节之前的缓存
  Future<void> _clearCacheBeforeCurrent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认清除'),
        content: const Text('是否清除当前章节之前的所有缓存？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final clearCount = await _provider.clearCacheBeforeCurrent();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已清除 $clearCount 章缓存')));
      }
    }
  }

  /// 显示批量缓存对话框
  void _showBatchCacheDialog({BookChapter? startChapter}) {
    final startIndex =
        startChapter?.index ?? _provider.currentChapterIndex ?? 0;
    final endIndex = _provider.totalChapterCount - 1;

    showDialog(
      context: context,
      builder: (context) => _BatchCacheDialog(
        provider: _provider,
        startIndex: startIndex,
        endIndex: endIndex,
        onConfirm: (start, end) async {
          Navigator.pop(context);
          await _batchCacheChapters(start, end);
          if (!mounted) return;
        },
      ),
    );
  }

  /// 批量缓存章节
  Future<void> _batchCacheChapters(int startIndex, int endIndex) async {
    // 显示进度对话框
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => ChangeNotifierProvider.value(
        value: _provider,
        child: Consumer<TocProvider>(
          builder: (context, provider, child) {
            if (!provider.isCaching) {
              // 缓存完成，关闭对话框
              Future.microtask(() {
                if (!mounted) return;
                final navigator = Navigator.of(this.context);
                if (navigator.canPop()) {
                  navigator.pop();
                }
              });
              return const SizedBox.shrink();
            }

            return AlertDialog(
              contentPadding: const EdgeInsets.all(20),
              content: CacheProgressIndicator(
                current: provider.cachingCurrent,
                total: provider.cachingTotal,
                chapterTitle: provider.cachingChapterTitle,
                onCancel: () {
                  provider.cancelCaching();
                  Navigator.pop(context);
                },
              ),
            );
          },
        ),
      ),
    );

    // 开始缓存
    final successCount = await _provider.cacheChaptersRange(
      startIndex,
      endIndex,
    );

    // 显示结果
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('成功缓存 $successCount 章')));
    }
  }

  /// 显示更多菜单
  void _showMoreMenu() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.download_for_offline),
              title: const Text('批量缓存'),
              onTap: () {
                Navigator.pop(context);
                _showBatchCacheDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_sweep),
              title: const Text('清除所有缓存'),
              onTap: () async {
                Navigator.pop(context);
                await _clearAllCache();
              },
            ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('刷新目录'),
              onTap: () async {
                Navigator.pop(context);
                await _refreshChapters();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 清除所有缓存
  Future<void> _clearAllCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认清除'),
        content: const Text('是否清除所有章节缓存？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final clearCount = await _provider.clearAllCache();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已清除 $clearCount 章缓存')));
      }
    }
  }

  /// 打开搜索页面
  void _openSearch() async {
    final result = await context.pushToTocSearch(
      book: widget.book,
      provider: _provider,
    );

    if (!mounted) return;
    if (result != null) {
      Navigator.pop(context, result);
    } else if (_provider.searchKeyword.isNotEmpty) {
      _provider.searchChapters('');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _provider,
      child: Scaffold(
        appBar: AppBar(
          title: Consumer<TocProvider>(
            builder: (context, provider, child) {
              final count = provider.numbering.count;
              return Text('目录 ($count章)');
            },
          ),
          actions: [
            IconButton(
              tooltip: '搜索章节',
              icon: const Icon(Icons.search),
              onPressed: _openSearch,
            ),
            IconButton(
              tooltip: '更多目录操作',
              icon: const Icon(Icons.more_vert),
              onPressed: _showMoreMenu,
            ),
          ],
        ),
        body: Column(
          children: [
            // 筛选工具栏
            Consumer<TocProvider>(
              builder: (context, provider, child) {
                return TocFilterBar(
                  provider: provider,
                  onSortToggle: () => provider.toggleSort(),
                  onFilterChanged: (filterType) {
                    provider.setFilterType(filterType);
                  },
                );
              },
            ),

            // 章节列表
            Expanded(
              child: Consumer<TocProvider>(
                builder: (context, provider, child) {
                  if (provider.isLoading) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (provider.errorMessage != null &&
                      provider.allChapters.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(provider.errorMessage!),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: provider.currentBook == null
                                ? _loadChapters
                                : _refreshChapters,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    );
                  }

                  final chapters = provider.filteredChapters;
                  if (chapters.isEmpty) {
                    if (provider.allChapters.isNotEmpty) {
                      return const Center(child: Text('没有符合筛选条件的章节'));
                    }
                    return Center(
                      child: TextButton.icon(
                        onPressed: _refreshChapters,
                        icon: const Icon(Icons.refresh),
                        label: const Text('加载目录'),
                      ),
                    );
                  }

                  // Volume headings, badges and wrapped titles have different
                  // heights. Build outwards from the actual current row.
                  final current = provider.currentChapterIndex;
                  final position = current == null
                      ? null
                      : provider.getChapterPositionInFilteredList(current);
                  final pivot = position == null || position < 0 ? 0 : position;
                  const center = ValueKey('toc-current-sliver');
                  Widget row(int index) {
                    final chapter = chapters[index];
                    if (chapter.isVolume) {
                      return ChapterSectionHeader(
                        title: chapter.getDisplayTitle(),
                      );
                    }
                    return ChapterListItem(
                      chapter: chapter,
                      chapterNumber: provider.numbering.numberAt(chapter.index),
                      isCurrentReading: chapter.index == current,
                      onTap: () => _openChapter(chapter),
                      onLongPress: () => _showChapterMenu(chapter),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: _refreshChapters,
                    child: CustomScrollView(
                      key: ValueKey((
                        pivot,
                        provider.sortType,
                        provider.filterType,
                        _locationRevision,
                      )),
                      center: center,
                      anchor: pivot == 0 ? 0 : .25,
                      slivers: [
                        if (pivot > 0)
                          SliverList.builder(
                            itemCount: pivot,
                            itemBuilder: (_, i) => row(pivot - 1 - i),
                          ),
                        SliverList.builder(
                          key: center,
                          itemCount: chapters.length - pivot,
                          itemBuilder: (_, i) => row(pivot + i),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          heroTag: 'toc_fab',
          onPressed: _scrollToCurrentChapter,
          tooltip: '定位到当前章节',
          child: const Icon(Icons.my_location),
        ),
      ),
    );
  }
}

/// 批量缓存对话框
class _BatchCacheDialog extends StatefulWidget {
  final TocProvider provider;
  final int startIndex;
  final int endIndex;
  final Function(int start, int end) onConfirm;

  const _BatchCacheDialog({
    required this.provider,
    required this.startIndex,
    required this.endIndex,
    required this.onConfirm,
  });

  @override
  State<_BatchCacheDialog> createState() => _BatchCacheDialogState();
}

class _BatchCacheDialogState extends State<_BatchCacheDialog> {
  late int _startIndex;
  late int _endIndex;

  @override
  void initState() {
    super.initState();
    _startIndex = widget.startIndex;
    _endIndex = widget.endIndex;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalCount = _endIndex - _startIndex + 1;

    return AlertDialog(
      title: const Text('批量缓存'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('起始章节: ${_startIndex + 1}', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Text('结束章节: ${_endIndex + 1}', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          Text(
            '共 $totalCount 章',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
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
            widget.onConfirm(_startIndex, _endIndex);
          },
          child: const Text('开始缓存'),
        ),
      ],
    );
  }
}
