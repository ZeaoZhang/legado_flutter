import 'package:flutter/material.dart';
import 'package:legado_ios/providers/toc_provider.dart';
import 'package:legado_ios/utils/date_utils.dart' as app_date_utils;

/// 目录筛选工具栏
/// 提供排序、筛选、缓存信息展示等功能
class TocFilterBar extends StatelessWidget {
  final TocProvider provider;
  final VoidCallback onSortToggle;
  final Function(FilterType) onFilterChanged;

  const TocFilterBar({
    super.key,
    required this.provider,
    required this.onSortToggle,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant, width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sortButton = _buildSortButton(context);
          final filterButton = _buildFilterButton(context);
          final cacheInfo = _buildCacheInfo(context);
          final hasCacheInfo = provider.totalChapterCount > 0;

          if (constraints.maxWidth < 360 || MediaQuery.textScalerOf(context).scale(14) > 20) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [sortButton, filterButton],
                ),
                if (hasCacheInfo) ...[
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerRight, child: cacheInfo),
                ],
              ],
            );
          }

          return Row(
            children: [
              sortButton,
              const SizedBox(width: 12),
              filterButton,
              const SizedBox(width: 12),
              Expanded(child: cacheInfo),
            ],
          );
        },
      ),
    );
  }

  /// 构建排序按钮
  Widget _buildSortButton(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return OutlinedButton.icon(
      onPressed: onSortToggle,
      icon: Icon(
        provider.isReversed ? Icons.arrow_downward : Icons.arrow_upward,
        size: 16,
      ),
      label: Text(
        provider.isReversed ? '倒序' : '正序',
        style: theme.textTheme.bodySmall,
      ),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: const Size(44, 44),
        side: BorderSide(color: colorScheme.outline),
      ),
    );
  }

  /// 构建筛选按钮
  Widget _buildFilterButton(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    String filterText = '全部';
    IconData filterIcon = Icons.filter_list;

    switch (provider.filterType) {
      case FilterType.all:
        filterText = '全部';
        filterIcon = Icons.filter_list;
        break;
      case FilterType.cached:
        filterText = '已缓存';
        filterIcon = Icons.cloud_done;
        break;
      case FilterType.uncached:
        filterText = '未缓存';
        filterIcon = Icons.cloud_download_outlined;
        break;
    }

    return PopupMenuButton<FilterType>(
      tooltip: '筛选章节：$filterText',
      onSelected: onFilterChanged,
      itemBuilder: (context) => [
        _buildFilterMenuItem(context, FilterType.all, '全部', Icons.filter_list),
        _buildFilterMenuItem(
          context,
          FilterType.cached,
          '已缓存',
          Icons.cloud_done,
        ),
        _buildFilterMenuItem(
          context,
          FilterType.uncached,
          '未缓存',
          Icons.cloud_download_outlined,
        ),
      ],
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: colorScheme.outline),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(filterIcon, size: 16, color: colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(child: Text(filterText, style: theme.textTheme.bodySmall)),
          ],
        ),
      ),
    );
  }

  /// 构建筛选菜单项
  PopupMenuItem<FilterType> _buildFilterMenuItem(
    BuildContext context,
    FilterType filterType,
    String text,
    IconData icon,
  ) {
    final isSelected = provider.filterType == filterType;
    final colorScheme = Theme.of(context).colorScheme;

    return PopupMenuItem<FilterType>(
      value: filterType,
      child: Row(
        children: [
          Icon(icon, size: 18, color: isSelected ? colorScheme.primary : null),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: isSelected ? colorScheme.primary : null,
                fontWeight: isSelected ? FontWeight.bold : null,
              ),
            ),
          ),
          if (isSelected) ...[
            const SizedBox(width: 8),
            Icon(Icons.check, size: 18, color: colorScheme.primary),
          ],
        ],
      ),
    );
  }

  /// 构建缓存信息
  Widget _buildCacheInfo(BuildContext context) {
    final theme = Theme.of(context);
    final totalCount = provider.totalChapterCount;
    final cachedCount = provider.cachedChapterCount;
    final cacheSize = provider.totalCacheSize;

    if (totalCount == 0) {
      return const SizedBox.shrink();
    }

    final percentage = (cachedCount / totalCount * 100).toStringAsFixed(0);
    final sizeStr = app_date_utils.formatFileSize(cacheSize);

    return Text(
      '已缓存: $cachedCount/$totalCount ($percentage%) · $sizeStr',
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      textAlign: TextAlign.right,
    );
  }
}
