import 'package:flutter/material.dart';
import 'package:legado_ios/ui/utils/haptic_utils.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/providers/book_search_provider.dart';

/// 搜索进度指示器组件
class SearchProgressIndicator extends StatelessWidget {
  final BookSearchProvider provider;

  const SearchProgressIndicator({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final search = provider;
    final active = search.isSearching || search.isPaused;
    final status = search.isPaused
        ? '已暂停'
        : search.isSearching
        ? '搜索中'
        : '已搜';
    final partial = active && search.hasResults ? ' · 部分结果' : '';
    final login = search.needsLoginSourceCount;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          TextButton(
            key: ValueKey(
              active ? 'book-search-progress-details' : 'book-search-summary',
            ),
            onPressed: () => _showDetails(context),
            child: Text(
              '$status ${search.completedSources}/${search.totalSources}$partial${login > 0 ? ' · $login 需登录' : ''} ›',
            ),
          ),
          if (active)
            TextButton(
              key: const ValueKey('book-search-pause-toggle'),
              onPressed: search.isPaused
                  ? search.resumeSearch
                  : search.totalSources == 0
                  ? null
                  : search.pauseSearch,
              child: Text(search.isPaused ? '继续' : '暂停'),
            )
          else if (search.hasMoreSources)
            TextButton(
              key: const ValueKey('book-search-load-more'),
              onPressed: search.loadMoreSources,
              child: const Text('继续当前页'),
            )
          else if (search.hasMorePages)
            TextButton(
              key: const ValueKey('book-search-next-page'),
              onPressed: search.searchMore,
              child: const Text('下一页'),
            ),
          if (active || search.hasMoreSources || search.hasMorePages)
            TextButton(
              key: const ValueKey('book-search-stop'),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () {
                HapticUtils.medium();
                search.stopSearch();
              },
              child: const Text('停止'),
            ),
        ],
      ),
    );
  }

  void _showDetails(BuildContext context) {
    HapticUtils.selection();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListenableBuilder(
          listenable: provider,
          builder: (_, _) => SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已搜索 ${provider.completedSources}/${provider.totalSources} 个书源 · 找到 ${provider.searchResults.length} 本书',
                ),
                Text(
                  '${provider.failedSourceCount} 个失败 · ${provider.needsLoginSourceCount} 个需要登录',
                ),
                if (provider.resultsMayBeLimited) const Text('结果已达到配置或容量上限'),
                if (provider.sessionNotice case final notice?) Text(notice),
                if (!provider.isSearching &&
                    !provider.isPaused &&
                    !provider.isStopped &&
                    !provider.hasMoreSources &&
                    provider.retryableSourceCount > 0)
                  TextButton(
                    key: const ValueKey('book-search-retry-failed'),
                    onPressed: () {
                      Navigator.pop(sheet);
                      provider.retryFailedSources();
                    },
                    child: const Text('重试失败书源'),
                  ),
                _SourceStatusList(search: provider),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceStatusList extends StatelessWidget {
  const _SourceStatusList({required this.search});

  final BookSearchProvider search;

  @override
  Widget build(BuildContext context) {
    final sourceNames = search.sourceNames;
    final sourceOutcomes = search.sourceOutcomes;
    final sortedEntries = search.sourceStatus.entries.toList()
      ..sort((a, b) {
        // 已完成的排在前面
        if (a.value && !b.value) return -1;
        if (!a.value && b.value) return 1;
        return a.key.compareTo(b.key);
      });

    return Container(
      constraints: const BoxConstraints(maxHeight: 200),
      child: ListView.separated(
        primary: false,
        shrinkWrap: true,
        itemCount: sortedEntries.length,
        separatorBuilder: (context, index) =>
            Divider(height: 1, color: Theme.of(context).dividerColor),
        itemBuilder: (context, index) {
          final entry = sortedEntries[index];
          final sourceUrl = entry.key;
          final sourceName = sourceNames[sourceUrl] ?? sourceUrl;
          final isCompleted = entry.value;
          final outcome = sourceOutcomes[sourceUrl];
          final host = Uri.tryParse(sourceUrl)?.host;
          final statusLabel = switch (outcome) {
            BookSourceSearchOutcomeType.success => '有结果',
            BookSourceSearchOutcomeType.empty => '无结果',
            BookSourceSearchOutcomeType.failed => '失败',
            BookSourceSearchOutcomeType.timedOut => '超时',
            BookSourceSearchOutcomeType.webViewUnavailable => 'WebView 不可用',
            BookSourceSearchOutcomeType.ruleInvalid => '规则无效',
            BookSourceSearchOutcomeType.needsLogin => '需要登录',
            BookSourceSearchOutcomeType.cancelled => '已取消',
            null => isCompleted ? '已完成' : '搜索中',
          };
          final statusColor = switch (outcome) {
            BookSourceSearchOutcomeType.success => Theme.of(
              context,
            ).colorScheme.primary,
            BookSourceSearchOutcomeType.empty => Theme.of(
              context,
            ).colorScheme.onSurfaceVariant,
            BookSourceSearchOutcomeType.needsLogin => Theme.of(
              context,
            ).colorScheme.tertiary,
            BookSourceSearchOutcomeType.cancelled => Theme.of(
              context,
            ).colorScheme.outline,
            BookSourceSearchOutcomeType.failed ||
            BookSourceSearchOutcomeType.timedOut ||
            BookSourceSearchOutcomeType.webViewUnavailable ||
            BookSourceSearchOutcomeType.ruleInvalid => Theme.of(
              context,
            ).colorScheme.error,
            null => Theme.of(context).colorScheme.secondary,
          };
          final leadingIcon = switch (outcome) {
            BookSourceSearchOutcomeType.success => Icons.check_circle,
            BookSourceSearchOutcomeType.empty => Icons.remove_circle_outline,
            BookSourceSearchOutcomeType.needsLogin => Icons.lock_outline,
            BookSourceSearchOutcomeType.cancelled => Icons.cancel_outlined,
            BookSourceSearchOutcomeType.failed ||
            BookSourceSearchOutcomeType.timedOut ||
            BookSourceSearchOutcomeType.webViewUnavailable ||
            BookSourceSearchOutcomeType.ruleInvalid => Icons.error_outline,
            null => Icons.check_circle,
          };

          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(
              width: 20,
              height: 20,
              child: isCompleted
                  ? Icon(leadingIcon, size: 20, color: statusColor)
                  : SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
            ),
            title: Text(
              host == null || host.isEmpty ? sourceName : '$sourceName · $host',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: isCompleted
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            subtitle: Text(
              statusLabel,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: statusColor),
            ),
          );
        },
      ),
    );
  }
}
