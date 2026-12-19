import 'package:flutter/material.dart';
import 'dart:async';

/// Enhanced search bar with filter chips and debounce
class SourceSearchBar extends StatefulWidget {
  final String? initialQuery;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onFilterTap;
  final VoidCallback? onSortTap;
  final String? filterLabel;
  final String? sortLabel;
  final Duration debounceDuration;

  const SourceSearchBar({
    super.key,
    this.initialQuery,
    this.onSearchChanged,
    this.onFilterTap,
    this.onSortTap,
    this.filterLabel,
    this.sortLabel,
    this.debounceDuration = const Duration(milliseconds: 500),
  });

  @override
  State<SourceSearchBar> createState() => _SourceSearchBarState();
}

class _SourceSearchBarState extends State<SourceSearchBar> {
  late TextEditingController _controller;
  Timer? _debounce;
  late bool _hasQuery;

  @override
  void initState() {
    super.initState();
    _hasQuery = widget.initialQuery?.isNotEmpty ?? false;
    _controller = TextEditingController(text: widget.initialQuery)
      ..addListener(_refreshClearButton);
  }

  void _refreshClearButton() {
    final visible = _controller.text.isNotEmpty;
    if (visible != _hasQuery) setState(() => _hasQuery = visible);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(widget.debounceDuration, () {
      widget.onSearchChanged?.call(query);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      color: colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Search field
          TextField(
            controller: _controller,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: '搜索书源名称、URL或注释...',
              prefixIcon: Icon(
                Icons.search,
                color: colorScheme.onSurfaceVariant,
              ),
              suffixIcon: _hasQuery
                  ? IconButton(
                      tooltip: '清空书源搜索',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        Icons.clear,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () {
                        _debounce?.cancel();
                        _controller.clear();
                        widget.onSearchChanged?.call('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
            ),
          ),

          // Filter and sort chips
          if (widget.onFilterTap != null || widget.onSortTap != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (widget.onFilterTap != null)
                  Expanded(
                    child: _ActionChip(
                      icon: Icons.filter_list,
                      label: widget.filterLabel ?? '筛选',
                      onTap: widget.onFilterTap,
                    ),
                  ),
                if (widget.onFilterTap != null && widget.onSortTap != null)
                  const SizedBox(width: 8),
                if (widget.onSortTap != null)
                  Expanded(
                    child: _ActionChip(
                      icon: Icons.sort,
                      label: widget.sortLabel ?? '排序',
                      onTap: widget.onSortTap,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ActionChip({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // 使用 surfaceContainerHighest 确保按钮从背景中突出
    // 边框使用 outlineVariant 保持一致性
    return Material(
      color: colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colorScheme.outlineVariant, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Filter bottom sheet widget
class SourceFilterSheet extends StatelessWidget {
  final String? selectedFilter;
  final ValueChanged<String?>? onFilterSelected;

  const SourceFilterSheet({
    super.key,
    this.selectedFilter,
    this.onFilterSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              '筛选书源',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _FilterOption(
            title: '全部书源',
            isSelected: selectedFilter == null,
            onTap: () {
              onFilterSelected?.call(null);
              Navigator.pop(context);
            },
          ),
          _FilterOption(
            title: '已启用',
            isSelected: selectedFilter == 'enabled',
            onTap: () {
              onFilterSelected?.call('enabled');
              Navigator.pop(context);
            },
          ),
          _FilterOption(
            title: '已禁用',
            isSelected: selectedFilter == 'disabled',
            onTap: () {
              onFilterSelected?.call('disabled');
              Navigator.pop(context);
            },
          ),
          _FilterOption(
            title: '有发现',
            isSelected: selectedFilter == 'has_explore',
            onTap: () {
              onFilterSelected?.call('has_explore');
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}

class _FilterOption extends StatelessWidget {
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterOption({
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      title: Text(title),
      trailing: isSelected
          ? Icon(Icons.check, color: colorScheme.primary)
          : null,
      selected: isSelected,
      onTap: onTap,
    );
  }
}

/// Sort bottom sheet widget
class SourceSortSheet extends StatelessWidget {
  final String? selectedSort;
  final ValueChanged<String?>? onSortSelected;

  const SourceSortSheet({super.key, this.selectedSort, this.onSortSelected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              '排序方式',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _SortOption(
            title: '默认排序',
            isSelected: selectedSort == null,
            onTap: () {
              onSortSelected?.call(null);
              Navigator.pop(context);
            },
          ),
          _SortOption(
            title: '按名称排序',
            isSelected: selectedSort == 'name',
            onTap: () {
              onSortSelected?.call('name');
              Navigator.pop(context);
            },
          ),
          _SortOption(
            title: '按权重排序',
            isSelected: selectedSort == 'weight',
            onTap: () {
              onSortSelected?.call('weight');
              Navigator.pop(context);
            },
          ),
          _SortOption(
            title: '按响应时间',
            isSelected: selectedSort == 'response_time',
            onTap: () {
              onSortSelected?.call('response_time');
              Navigator.pop(context);
            },
          ),
          _SortOption(
            title: '按更新时间',
            isSelected: selectedSort == 'update_time',
            onTap: () {
              onSortSelected?.call('update_time');
              Navigator.pop(context);
            },
          ),
          _SortOption(
            title: '按分组',
            isSelected: selectedSort == 'group',
            onTap: () {
              onSortSelected?.call('group');
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}

class _SortOption extends StatelessWidget {
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  const _SortOption({
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      title: Text(title),
      trailing: isSelected
          ? Icon(Icons.check, color: colorScheme.primary)
          : null,
      selected: isSelected,
      onTap: onTap,
    );
  }
}
