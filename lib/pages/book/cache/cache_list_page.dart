import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/pages/book/cache/widgets/book_cache_item.dart';
import 'package:legado_ios/pages/book/cache/widgets/cache_statistics_card.dart';
import 'package:legado_ios/pages/book/cache/widgets/task_list_item.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 缓存列表页面
/// 显示所有书籍的缓存信息和任务管理
class CacheListPage extends StatefulWidget {
  const CacheListPage({super.key, this.autoInitialize = true});

  final bool autoInitialize;

  @override
  State<CacheListPage> createState() => _CacheListPageState();
}

class _CacheListPageState extends State<CacheListPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    // 初始化数据
    if (widget.autoInitialize) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<CacheProvider>().initialize();
      });
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<CacheProvider>(
      builder: (context, provider, child) {
        return CacheListView(
          tabController: _tabController,
          isLoading: provider.isLoading,
          error: provider.error,
          statistics: provider.statistics,
          books: provider.booksWithCache,
          tasks: provider.tasks,
          isCacheOverLimit: provider.isCacheOverLimit,
          cacheSizeLimit: provider.cacheSizeLimit,
          getBookCacheInfo: provider.getBookCacheInfo,
          onRefresh: _refresh,
          onOpenSettings: _openSettings,
          onMenuAction: _handleMenuAction,
          onSelectBooksToCache: _selectBooksToCache,
          onOpenBookCacheDetail: _openBookCacheDetail,
          onCacheBook: _cacheBook,
          onClearBookCache: _clearBookCache,
          onExportBookCache: _exportBookCache,
          onClearCompletedTasks: () {
            provider.clearCompletedTasks();
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('已清理已完成的任务')));
          },
          onPauseTask: provider.pauseTask,
          onResumeTask: provider.resumeTask,
          onCancelTask: provider.cancelTask,
          onDeleteTask: provider.deleteTask,
          onRetryTask: _retryTask,
        );
      },
    );
  }

  // ===== 操作方法 =====

  Future<void> _refresh() async {
    await context.read<CacheProvider>().refresh();
  }

  void _openSettings() {
    context.goToCacheSettings();
  }

  void _openBookCacheDetail(Book book) {
    context.goToCacheDetail(book);
  }

  Future<void> _selectBooksToCache() async {
    final provider = context.read<CacheProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final books = await provider.cacheCandidates();
      if (!mounted) return;
      if (books.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('暂无可添加的在线文本书籍，本地书可直接离线阅读')),
        );
        return;
      }
      final selected = await showCacheBookPicker(context, books);
      if (selected == null || !mounted) return;
      var started = 0;
      for (final book in selected) {
        if (await provider.cacheAllChapters(book) != null) started++;
      }
      if (!mounted) return;
      if (started > 0) _tabController.animateTo(1);
      messenger.showSnackBar(
        SnackBar(content: Text('已创建 $started/${selected.length} 个缓存任务')),
      );
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(const SnackBar(content: Text('无法读取书架，请重试')));
      }
    }
  }

  final Set<String> _retryingTasks = {};

  Future<void> _retryTask(CacheTask task) async {
    if (!_retryingTasks.add(task.taskId)) return;
    final provider = context.read<CacheProvider>();
    try {
      final book = await BookRepository().getBookByUrl(task.bookUrl);
      if (!mounted) return;
      final completed = task.completedIndexes.toSet();
      final retry = book == null
          ? null
          : await provider.cacheSelectedChapters(
              book,
              task.chapterIndexes
                  .where((index) => !completed.contains(index))
                  .toList(),
            );
      if (!mounted) return;
      if (retry != null) provider.deleteTask(task.taskId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            book == null
                ? '书籍已不存在，无法重试缓存'
                : retry == null
                ? '缓存重试未能启动'
                : '已创建缓存重试任务',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('缓存重试失败：$error')));
    } finally {
      _retryingTasks.remove(task.taskId);
    }
  }

  Future<void> _cacheBook(Book book) async {
    final provider = context.read<CacheProvider>();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('缓存选项'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.select_all),
              title: const Text('缓存全部章节'),
              onTap: () => Navigator.pop(context, 'all'),
            ),
            ListTile(
              leading: const Icon(Icons.new_releases),
              title: const Text('缓存未读章节'),
              onTap: () => Navigator.pop(context, 'unread'),
            ),
            ListTile(
              leading: const Icon(Icons.list),
              title: const Text('前往章节选择'),
              onTap: () => Navigator.pop(context, 'range'),
            ),
          ],
        ),
      ),
    );

    if (mounted && result != null) {
      switch (result) {
        case 'all':
          final task = await provider.cacheAllChapters(book);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  task == null
                      ? provider.error ?? '创建缓存任务失败'
                      : '已创建《${book.name}》的缓存任务',
                ),
              ),
            );
          }
          break;
        case 'unread':
          final task = await provider.cacheUnreadChapters(book);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  task == null
                      ? provider.error ?? '创建缓存任务失败'
                      : '已创建《${book.name}》的未读章节缓存任务',
                ),
              ),
            );
          }
          break;
        case 'range':
          if (mounted) _openBookCacheDetail(book);
          break;
      }
    }
  }

  Future<void> _clearBookCache(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认清理'),
        scrollable: true,
        content: Text('确定要清理《${book.name}》的所有缓存吗？'),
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

    if (confirmed == true && mounted) {
      final count = await context.read<CacheProvider>().clearBookCache(
        book.bookUrl,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已清理 $count 个缓存文件')));
      }
    }
  }

  Future<void> _exportBookCache(Book book) async {
    final provider = context.read<CacheProvider>();
    try {
      final file = await provider.exportBookCache(book);
      if (!mounted) return;
      if (file != null) {
        final shared = await ShareHelper.shareFile(
          file.path,
          context: context,
          text: '缓存导出: ${book.name}',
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

  Future<void> _handleMenuAction(String action) async {
    final provider = context.read<CacheProvider>();

    switch (action) {
      case 'clear_all':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认清理'),
            content: const Text('确定要清理所有缓存吗？此操作不可恢复。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(
                  foregroundColor: AppColorTokens.of(context).error,
                ),
                child: const Text('确定'),
              ),
            ],
          ),
        );

        if (confirmed == true && mounted) {
          final count = await provider.clearAllCache();
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('已清理 $count 个缓存文件')));
          }
        }
        break;

      case 'clear_old':
        final count = await provider.clearOldCache();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(count > 0 ? '已清理 $count 个旧缓存文件' : '没有需要清理的旧缓存'),
            ),
          );
        }
        break;

      case 'export_all':
        {
          try {
            final file = await provider.exportAllBookCaches();
            if (!mounted) break;
            if (file != null) {
              final shared = await ShareHelper.shareFile(
                file.path,
                context: context,
                text: 'Legado 批量缓存导出',
                subject: 'Legado 批量缓存导出',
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

class CacheListView extends StatelessWidget {
  const CacheListView({
    super.key,
    required this.tabController,
    required this.isLoading,
    required this.error,
    required this.statistics,
    required this.books,
    required this.tasks,
    required this.isCacheOverLimit,
    required this.cacheSizeLimit,
    required this.getBookCacheInfo,
    required this.onRefresh,
    required this.onOpenSettings,
    required this.onMenuAction,
    required this.onSelectBooksToCache,
    required this.onOpenBookCacheDetail,
    required this.onCacheBook,
    required this.onClearBookCache,
    required this.onExportBookCache,
    required this.onClearCompletedTasks,
    required this.onPauseTask,
    required this.onResumeTask,
    required this.onCancelTask,
    required this.onDeleteTask,
    this.onRetryTask,
  });

  final TabController tabController;
  final bool isLoading;
  final String? error;
  final CacheStatistics? statistics;
  final List<Book> books;
  final List<CacheTask> tasks;
  final bool isCacheOverLimit;
  final int cacheSizeLimit;
  final BookCacheInfo? Function(String bookUrl) getBookCacheInfo;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSettings;
  final ValueChanged<String> onMenuAction;
  final VoidCallback onSelectBooksToCache;
  final ValueChanged<Book> onOpenBookCacheDetail;
  final ValueChanged<Book> onCacheBook;
  final ValueChanged<Book> onClearBookCache;
  final ValueChanged<Book> onExportBookCache;
  final VoidCallback onClearCompletedTasks;
  final ValueChanged<String> onPauseTask;
  final ValueChanged<String> onResumeTask;
  final ValueChanged<String> onCancelTask;
  final ValueChanged<String> onDeleteTask;
  final ValueChanged<CacheTask>? onRetryTask;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('缓存管理'),
        bottom: TabBar(
          controller: tabController,
          tabs: const [
            Tab(text: '书籍缓存'),
            Tab(text: '缓存任务'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
            tooltip: '刷新',
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: onOpenSettings,
            tooltip: '设置',
          ),
          PopupMenuButton<String>(
            tooltip: '更多缓存操作',
            onSelected: onMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'clear_all',
                child: Row(
                  children: [
                    Icon(Icons.delete_sweep),
                    SizedBox(width: 8),
                    Text('清理所有缓存'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'clear_old',
                child: Row(
                  children: [
                    Icon(Icons.auto_delete),
                    SizedBox(width: 8),
                    Text('清理旧缓存'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'export_all',
                child: Row(
                  children: [
                    Icon(Icons.file_download),
                    SizedBox(width: 8),
                    Text('导出所有缓存'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: TabBarView(
        controller: tabController,
        children: [_buildBookCacheTab(context), _buildTasksTab(context)],
      ),
    );
  }

  Widget _buildBookCacheTab(BuildContext context) {
    if (isLoading && statistics == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (error != null) {
      return IOSEmptyState(
        icon: Icons.error_outline,
        title: '无法加载缓存信息',
        subtitle: error,
        buttonText: '重试',
        onButtonPressed: onRefresh,
      );
    }

    if (statistics == null || books.isEmpty) {
      return IOSEmptyState(
        icon: Icons.inbox_outlined,
        title: '暂无缓存',
        subtitle: '从书架选择在线文本书籍，缓存后可离线阅读。',
        buttonText: '添加缓存',
        onButtonPressed: onSelectBooksToCache,
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CacheStatisticsCard(statistics: statistics!),
          const SizedBox(height: 16),
          if (isCacheOverLimit)
            Card(
              color: AppColorTokens.of(context).warning.withValues(alpha: 0.1),
              child: ListTile(
                leading: Icon(
                  Icons.warning,
                  color: AppColorTokens.of(context).warning,
                ),
                title: const Text('缓存空间已超过限制'),
                subtitle: Text(
                  '当前: ${statistics!.formattedTotalSize} / $cacheSizeLimit MB',
                ),
                trailing: TextButton(
                  onPressed: () => onMenuAction('clear_old'),
                  child: const Text('清理'),
                ),
              ),
            ),
          if (isCacheOverLimit) const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                '已缓存书籍 (${books.length})',
                style: Theme.of(context).textTheme.titleMedium,
              );
              final addButton = TextButton.icon(
                onPressed: onSelectBooksToCache,
                icon: const Icon(Icons.add),
                label: const Text('添加缓存'),
              );

              if (constraints.maxWidth < 380 ||
                  MediaQuery.textScalerOf(context).scale(14) > 21) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: addButton),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 12),
                  addButton,
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          ...books.map((book) {
            final cacheInfo = getBookCacheInfo(book.bookUrl);
            if (cacheInfo == null) return const SizedBox.shrink();

            return BookCacheItem(
              book: book,
              cacheInfo: cacheInfo,
              onTap: () => onOpenBookCacheDetail(book),
              onCache: () => onCacheBook(book),
              onClear: () => onClearBookCache(book),
              onExport: () => onExportBookCache(book),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTasksTab(BuildContext context) {
    final theme = Theme.of(context);
    if (tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.task_outlined,
              size: 32,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('暂无任务', style: theme.textTheme.titleMedium),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (tasks.any((t) => t.isCompleted))
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onClearCompletedTasks,
                icon: const Icon(Icons.clear_all),
                label: const Text('清理已完成的任务'),
              ),
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: tasks.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final task = tasks[index];
              return TaskListItem(
                task: task,
                onPause: () => onPauseTask(task.taskId),
                onResume: () => onResumeTask(task.taskId),
                onCancel: () => onCancelTask(task.taskId),
                onDelete: () => onDeleteTask(task.taskId),
                onRetry:
                    onRetryTask != null &&
                        task.isCompleted &&
                        (task.status == CacheTaskStatus.failed ||
                            task.failedCount > 0) &&
                        task.completedCount < task.chapterIndexes.length
                    ? () => onRetryTask!(task)
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }
}

Future<List<Book>?> showCacheBookPicker(
  BuildContext context,
  List<Book> books,
) {
  final selected = <Book>{};
  return showDialog<List<Book>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('选择要缓存的书籍'),
        content: SizedBox(
          width: 420,
          height: MediaQuery.sizeOf(context).height * .45,
          child: ListView.builder(
            itemCount: books.length,
            itemBuilder: (_, index) {
              final book = books[index];
              return CheckboxListTile(
                title: Text(book.name),
                subtitle: book.author.isEmpty ? null : Text(book.author),
                value: selected.contains(book),
                onChanged: (checked) => update(() {
                  if (checked == true) {
                    selected.add(book);
                  } else {
                    selected.remove(book);
                  }
                }),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(context, selected.toList()),
            child: Text('缓存选中书籍（${selected.length}）'),
          ),
        ],
      ),
    ),
  );
}
