import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/pages/book/cache/widgets/chapter_cache_item.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/utils/share_helper.dart';

/// 书籍缓存详情页
/// 显示单本书的章节缓存详情
class CacheDetailPage extends StatefulWidget {
  final Book book;

  const CacheDetailPage({super.key, required this.book});

  @override
  State<CacheDetailPage> createState() => _CacheDetailPageState();
}

class _CacheDetailPageState extends State<CacheDetailPage> {
  final ChapterRepository _chapterRepository = ChapterRepository();
  final ChapterCacheRepository _cacheRepository = ChapterCacheRepository();

  List<BookChapter> _chapters = [];
  List<CacheInfo> _cacheInfoList = [];
  Set<int> _selectedIndexes = {};
  bool _isLoading = true;
  bool _isSelectMode = false;
  String? _loadError;
  int _loadGeneration = 0;
  Set<String>? _seenCompletedTasks;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData({bool showLoading = true}) async {
    final generation = ++_loadGeneration;
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final chapters = await _chapterRepository.getChaptersByBookUrl(
        widget.book.bookUrl,
      );
      if (!mounted || generation != _loadGeneration) return;
      final cacheInfoList = await _cacheRepository.getBookCacheInfoList(
        widget.book.bookUrl,
      );
      if (!mounted || generation != _loadGeneration) return;

      setState(() {
        _chapters = chapters;
        _cacheInfoList = cacheInfoList;
        _loadError = null;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _loadError = '无法读取章节缓存，请重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Selector<CacheProvider, List<String>>(
      selector: (_, provider) => [
        for (final task in provider.tasks)
          if (task.bookUrl == widget.book.bookUrl && task.isCompleted)
            task.taskId,
      ],
      builder: (context, completedTasks, child) {
        final seen = _seenCompletedTasks;
        if (seen != null && completedTasks.any((id) => !seen.contains(id))) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadData(showLoading: false);
          });
        }
        _seenCompletedTasks = completedTasks.toSet();
        return child!;
      },
      child: _buildDetailView(),
    );
  }

  Widget _buildDetailView() {
    return CacheDetailView(
      book: widget.book,
      chapters: _chapters,
      cacheInfoList: _cacheInfoList,
      selectedIndexes: _selectedIndexes,
      isLoading: _isLoading,
      loadError: _loadError,
      onRetryLoad: _loadData,
      isSelectMode: _isSelectMode,
      onSelectAll: _selectAll,
      onConfirmSelection: _confirmSelection,
      onMenuAction: _handleMenuAction,
      onChapterTap: _handleChapterTap,
      onCacheChapter: _cacheChapter,
      onClearChapter: _clearChapter,
      onCancelSelection: () {
        setState(() {
          _isSelectMode = false;
          _selectedIndexes.clear();
        });
      },
      onCacheSelected: _cacheSelected,
    );
  }

  // ===== 操作方法 =====

  void _handleChapterTap(int index) {
    if (_isSelectMode) {
      setState(() {
        if (_selectedIndexes.contains(index)) {
          _selectedIndexes.remove(index);
        } else {
          _selectedIndexes.add(index);
        }
      });
    }
  }

  void _selectAll() {
    setState(() {
      if (_selectedIndexes.length == _chapters.length) {
        _selectedIndexes.clear();
      } else {
        _selectedIndexes = _chapters.map((c) => c.index).toSet();
      }
    });
  }

  void _confirmSelection() {
    if (_selectedIndexes.isNotEmpty) {
      _cacheSelected();
    } else {
      setState(() => _isSelectMode = false);
    }
  }

  Future<void> _cacheChapter(BookChapter chapter) async {
    final provider = context.read<CacheProvider>();
    final task = await provider.cacheSelectedChapters(widget.book, [
      chapter.index,
    ]);
    _showTaskResult(task, provider, '已创建章节缓存任务');
  }

  Future<void> _clearChapter(BookChapter chapter) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认清理'),
        scrollable: true,
        content: Text('确定要清理《${chapter.title}》的缓存吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (!mounted) return;

    if (confirmed == true) {
      await _cacheRepository.deleteChapterCacheFile(
        widget.book.bookUrl,
        chapter.index,
      );
      if (!mounted) return;
      _loadData();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已清理缓存')));
      }
    }
  }

  Future<void> _cacheSelected() async {
    final provider = context.read<CacheProvider>();
    final task = await provider.cacheSelectedChapters(
      widget.book,
      _selectedIndexes.toList(),
    );
    if (!mounted) return;
    _showTaskResult(task, provider, '已创建选中章节的缓存任务');
    if (task == null) return;

    setState(() {
      _isSelectMode = false;
      _selectedIndexes.clear();
    });
  }

  void _showTaskResult(
    CacheTask? task,
    CacheProvider provider,
    String message,
  ) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(task == null ? provider.error ?? '创建缓存任务失败' : message),
      ),
    );
  }

  Future<void> _handleMenuAction(String action) async {
    final provider = context.read<CacheProvider>();

    switch (action) {
      case 'cache_all':
        final task = await provider.cacheAllChapters(widget.book);
        _showTaskResult(task, provider, '已创建全部章节的缓存任务');
        break;

      case 'cache_unread':
        final task = await provider.cacheUnreadChapters(widget.book);
        _showTaskResult(task, provider, '已创建未读章节的缓存任务');
        break;

      case 'cache_select':
        setState(() => _isSelectMode = true);
        break;

      case 'clear_all':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认清理'),
            content: const Text('确定要清理所有缓存吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('确定'),
              ),
            ],
          ),
        );
        if (!mounted) break;

        if (confirmed == true) {
          await provider.clearBookCache(widget.book.bookUrl);
          if (!mounted) break;
          _loadData();
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('已清理所有缓存')));
          }
        }
        break;
      case 'verify':
        final corruptedIndexes = await provider.verifyCache(
          widget.book.bookUrl,
        );
        if (!mounted) break;
        if (corruptedIndexes.isEmpty) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('缓存完整，无损坏文件')));
        } else {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('发现损坏缓存'),
              content: Text('发现 ${corruptedIndexes.length} 个损坏的缓存文件，是否修复？'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('修复'),
                ),
              ],
            ),
          );
          if (!mounted) break;

          if (confirmed == true) {
            await provider.repairCache(widget.book.bookUrl);
            if (!mounted) break;
            _loadData();
          }
        }
        break;

      case 'export':
        {
          try {
            final file = await provider.exportBookCache(widget.book);
            if (!mounted) break;
            if (file != null) {
              final shared = await ShareHelper.shareFile(
                file.path,
                context: context,
                text: '缓存导出: ${widget.book.name}',
                subject: 'Legado 缓存导出',
              );
              if (mounted && shared) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('缓存已导出')));
              }
            } else {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(provider.error ?? '导出缓存失败'),
                    backgroundColor: AppColorTokens.of(context).error,
                  ),
                );
              }
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('导出缓存失败: $e'),
                  backgroundColor: AppColorTokens.of(context).error,
                ),
              );
            }
          }
        }
        break;
    }
  }
}

class CacheDetailView extends StatelessWidget {
  const CacheDetailView({
    super.key,
    required this.book,
    required this.chapters,
    required this.cacheInfoList,
    required this.selectedIndexes,
    required this.isLoading,
    required this.isSelectMode,
    required this.onSelectAll,
    required this.onConfirmSelection,
    required this.onMenuAction,
    required this.onChapterTap,
    required this.onCacheChapter,
    required this.onClearChapter,
    required this.onCancelSelection,
    required this.onCacheSelected,
    this.loadError,
    this.onRetryLoad,
  });

  final Book book;
  final List<BookChapter> chapters;
  final List<CacheInfo> cacheInfoList;
  final Set<int> selectedIndexes;
  final bool isLoading;
  final bool isSelectMode;
  final String? loadError;
  final VoidCallback? onRetryLoad;
  final VoidCallback onSelectAll;
  final VoidCallback onConfirmSelection;
  final ValueChanged<String> onMenuAction;
  final ValueChanged<int> onChapterTap;
  final ValueChanged<BookChapter> onCacheChapter;
  final ValueChanged<BookChapter> onClearChapter;
  final VoidCallback onCancelSelection;
  final VoidCallback onCacheSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cacheByIndex = {
      for (final info in cacheInfoList) info.chapterIndex: info,
    };
    final totalSize = cacheInfoList.fold<int>(
      0,
      (sum, info) => sum + info.size,
    );
    final formattedSize = _formatCacheDetailSize(totalSize);

    return Scaffold(
      appBar: AppBar(
        title: const Text('缓存详情'),
        actions: [
          if (isSelectMode)
            TextButton(
              onPressed: onSelectAll,
              child: Text(
                selectedIndexes.length == chapters.length ? '取消全选' : '全选',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (isSelectMode)
            IconButton(
              icon: const Icon(Icons.check),
              onPressed: onConfirmSelection,
              tooltip: '确定',
            )
          else if (!isLoading && loadError == null && chapters.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: '更多缓存详情操作',
              onSelected: onMenuAction,
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'cache_all',
                  child: Row(
                    children: [
                      Icon(Icons.download),
                      SizedBox(width: 8),
                      Text('缓存全部'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'cache_unread',
                  child: Row(
                    children: [
                      Icon(Icons.fiber_new),
                      SizedBox(width: 8),
                      Text('缓存未读'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'cache_select',
                  child: Row(
                    children: [
                      Icon(Icons.checklist),
                      SizedBox(width: 8),
                      Text('选择缓存'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'clear_all',
                  child: Row(
                    children: [
                      Icon(Icons.delete),
                      SizedBox(width: 8),
                      Text('清理全部'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'verify',
                  child: Row(
                    children: [
                      Icon(Icons.verified),
                      SizedBox(width: 8),
                      Text('验证缓存'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'export',
                  child: Row(
                    children: [
                      Icon(Icons.upload),
                      SizedBox(width: 8),
                      Text('导出缓存'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null || chapters.isEmpty
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(loadError ?? '暂无章节目录', textAlign: TextAlign.center),
                    if (onRetryLoad != null)
                      TextButton(
                        onPressed: onRetryLoad,
                        child: const Text('重试'),
                      ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                _CacheDetailStatisticsCard(
                  cachedCount: chapters
                      .where(
                        (chapter) => cacheByIndex.containsKey(chapter.index),
                      )
                      .length,
                  totalCount: chapters.length,
                  formattedSize: formattedSize,
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: chapters.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Text(
                            book.name,
                            style: theme.textTheme.titleMedium,
                          ),
                        );
                      }
                      final chapter = chapters[index - 1];

                      return ChapterCacheItem(
                        chapter: chapter,
                        cacheInfo: cacheByIndex[chapter.index],
                        isSelected: selectedIndexes.contains(chapter.index),
                        isSelectMode: isSelectMode,
                        onTap: () => onChapterTap(chapter.index),
                        onCache: () => onCacheChapter(chapter),
                        onClear: () => onClearChapter(chapter),
                      );
                    },
                  ),
                ),
                if (isSelectMode)
                  _CacheDetailSelectionBottomBar(
                    selectedCount: selectedIndexes.length,
                    onCancel: onCancelSelection,
                    onCacheSelected: selectedIndexes.isEmpty
                        ? null
                        : onCacheSelected,
                  ),
              ],
            ),
    );
  }
}

class _CacheDetailStatisticsCard extends StatelessWidget {
  const _CacheDetailStatisticsCard({
    required this.cachedCount,
    required this.totalCount,
    required this.formattedSize,
  });

  final int cachedCount;
  final int totalCount;
  final String formattedSize;

  @override
  Widget build(BuildContext context) {
    final progress = totalCount == 0 ? 0.0 : cachedCount / totalCount;

    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final progressCount = Text(
                  '$cachedCount / $totalCount',
                  softWrap: true,
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                );

                if (constraints.maxWidth < 280) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '缓存进度',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      progressCount,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        '缓存进度',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(child: progressCount),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress, minHeight: 8),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final progressText = Text(
                  '${(progress * 100).toStringAsFixed(1)}%',
                  style: Theme.of(context).textTheme.bodySmall,
                );
                final sizeText = Text(
                  '总大小: $formattedSize',
                  softWrap: true,
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.bodySmall,
                );

                if (constraints.maxWidth < 260) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      progressText,
                      const SizedBox(height: 4),
                      sizeText,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: progressText),
                    const SizedBox(width: 12),
                    Flexible(child: sizeText),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CacheDetailSelectionBottomBar extends StatelessWidget {
  const _CacheDetailSelectionBottomBar({
    required this.selectedCount,
    required this.onCancel,
    required this.onCacheSelected,
  });

  final int selectedCount;
  final VoidCallback onCancel;
  final VoidCallback? onCacheSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: AppColorTokens.of(
              context,
            ).systemGray.withValues(alpha: 0.15),
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final actionButtons = <Widget>[
              OutlinedButton(onPressed: onCancel, child: const Text('取消')),
              FilledButton(
                onPressed: onCacheSelected,
                child: const Text('缓存选中'),
              ),
            ];

            if (constraints.maxWidth < 360 ||
                MediaQuery.textScalerOf(context).scale(14) > 21) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('已选择 $selectedCount 章'),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: actionButtons,
                    ),
                  ),
                ],
              );
            }

            return Row(
              children: [
                Expanded(child: Text('已选择 $selectedCount 章')),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: actionButtons,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _formatCacheDetailSize(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  } else if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(2)} KB';
  } else {
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }
}
