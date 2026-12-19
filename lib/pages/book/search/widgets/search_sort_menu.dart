import 'package:flutter/material.dart';
import 'package:legado_ios/providers/book_search_provider.dart';

/// 搜索排序菜单组件
class SearchSortMenu extends StatelessWidget {
  final SortType currentSortType;
  final bool hasUpdateTime;
  final Function(SortType) onSortTypeChanged;

  const SearchSortMenu({
    super.key,
    required this.currentSortType,
    required this.hasUpdateTime,
    required this.onSortTypeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<SortType>(
      initialValue: currentSortType,
      padding: const EdgeInsets.all(12),
      icon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sort, size: 20),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              _getSortTypeLabel(currentSortType),
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
        ],
      ),
      tooltip: '排序方式',
      onSelected: onSortTypeChanged,
      itemBuilder: (context) => [
        _buildMenuItem(
          context,
          SortType.defaultOrder,
          '默认排序',
          Icons.auto_awesome,
          '先看匹配度，再看本书近期正文和目录记录',
        ),
        _buildMenuItem(
          context,
          SortType.byName,
          '按书名',
          Icons.sort_by_alpha,
          '按书名字母顺序排序',
        ),
        _buildMenuItem(
          context,
          SortType.byAuthor,
          '按作者',
          Icons.person,
          '按作者名字排序',
        ),
        _buildMenuItem(
          context,
          SortType.bySource,
          '按书源',
          Icons.source,
          '按书源名称排序',
        ),
        _buildMenuItem(
          context,
          SortType.byLatest,
          '按最近更新',
          Icons.new_releases,
          hasUpdateTime ? '有更新时间的结果优先' : '当前结果没有更新时间',
        ),
      ],
    );
  }

  /// 构建菜单项
  PopupMenuItem<SortType> _buildMenuItem(
    BuildContext context,
    SortType type,
    String title,
    IconData icon,
    String subtitle,
  ) {
    final isSelected = currentSortType == type;

    return PopupMenuItem<SortType>(
      value: type,
      enabled: type != SortType.byLatest || hasUpdateTime,
      child: Row(
        children: [
          // 选中图标
          SizedBox(
            width: 24,
            child: isSelected
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  )
                : null,
          ),
          const SizedBox(width: 8),
          // 排序图标
          Icon(
            icon,
            size: 20,
            color: isSelected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurface,
          ),
          const SizedBox(width: 12),
          // 标题和说明
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isSelected
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurface,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 获取排序类型标签
  String _getSortTypeLabel(SortType type) {
    switch (type) {
      case SortType.byName:
        return '书名';
      case SortType.byAuthor:
        return '作者';
      case SortType.bySource:
        return '书源';
      case SortType.byLatest:
        return '最近更新';
      case SortType.defaultOrder:
        return '默认';
    }
  }
}
