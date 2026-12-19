import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/providers/book_manage_provider.dart';
import 'package:legado_ios/widgets/common/adaptive_dropdown_form_field.dart';

/// 排序筛选对话框
class SortFilterDialog extends StatefulWidget {
  final BookSortType currentSortType;
  final bool currentSortAscending;
  final int? currentGroupId;
  final String? currentOrigin;
  final BookTypeFilter currentTypeFilter;
  final BookStatusFilter currentStatusFilter;
  final List<BookGroup> groups;
  final List<String> origins;

  const SortFilterDialog({
    super.key,
    required this.currentSortType,
    required this.currentSortAscending,
    this.currentGroupId,
    this.currentOrigin,
    required this.currentTypeFilter,
    required this.currentStatusFilter,
    required this.groups,
    required this.origins,
  });

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required BookSortType sortType,
    required bool sortAscending,
    int? groupId,
    String? origin,
    required BookTypeFilter typeFilter,
    required BookStatusFilter statusFilter,
    required List<BookGroup> groups,
    required List<String> origins,
  }) {
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => SortFilterDialog(
        currentSortType: sortType,
        currentSortAscending: sortAscending,
        currentGroupId: groupId,
        currentOrigin: origin,
        currentTypeFilter: typeFilter,
        currentStatusFilter: statusFilter,
        groups: groups,
        origins: origins,
      ),
    );
  }

  @override
  State<SortFilterDialog> createState() => _SortFilterDialogState();
}

class _SortFilterDialogState extends State<SortFilterDialog> {
  late BookSortType _sortType;
  late bool _sortAscending;
  late int? _groupId;
  late String? _origin;
  late BookTypeFilter _typeFilter;
  late BookStatusFilter _statusFilter;

  @override
  void initState() {
    super.initState();
    _sortType = widget.currentSortType;
    _sortAscending = widget.currentSortAscending;
    _groupId = widget.currentGroupId;
    _origin = widget.currentOrigin;
    _typeFilter = widget.currentTypeFilter;
    _statusFilter = widget.currentStatusFilter;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('排序和筛选'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 排序部分
            _buildSectionTitle('排序方式', theme),
            _buildSortOptions(theme),
            const SizedBox(height: 16),

            // 筛选部分
            _buildSectionTitle('筛选条件', theme),
            _buildFilterOptions(theme),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _resetFilters, child: const Text('重置')),
        FilledButton(onPressed: _applyFilters, child: const Text('应用')),
      ],
    );
  }

  Widget _buildSectionTitle(String title, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  /// 构建排序选项
  Widget _buildSortOptions(ThemeData theme) {
    return Column(
      children: [
        // 排序类型选项 - wrapped in RadioGroup
        RadioGroup<BookSortType>(
          groupValue: _sortType,
          onChanged: (value) => setState(() => _sortType = value!),
          child: Column(
            children: [
              _buildRadioOption(title: '按书名', value: BookSortType.byName),
              _buildRadioOption(title: '按作者', value: BookSortType.byAuthor),
              _buildRadioOption(title: '按更新时间', value: BookSortType.byUpdate),
              _buildRadioOption(title: '按添加时间', value: BookSortType.byTimeAdd),
              _buildRadioOption(title: '按最近阅读', value: BookSortType.byTimeRead),
            ],
          ),
        ),

        // 升序/降序切换
        const Divider(),
        SwitchListTile(
          title: const Text('升序排列'),
          subtitle: Text(_sortAscending ? '从小到大/从旧到新' : '从大到小/从新到旧'),
          value: _sortAscending,
          onChanged: (value) => setState(() => _sortAscending = value),
          contentPadding: EdgeInsets.zero,
        ),
      ],
    );
  }

  /// 构建筛选选项
  Widget _buildFilterOptions(ThemeData theme) {
    return Column(
      children: [
        // 分组筛选
        _buildDropdownField(
          label: '分组',
          value: _groupId,
          items: [
            const DropdownMenuItem(value: null, child: Text('全部分组')),
            ...widget.groups.map(
              (group) => DropdownMenuItem(
                value: group.groupId,
                child: Text(group.groupName),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _groupId = value),
        ),
        const SizedBox(height: 12),

        // 书源筛选
        _buildDropdownField(
          label: '书源',
          value: _origin,
          items: [
            const DropdownMenuItem(value: null, child: Text('全部书源')),
            ...widget.origins.map(
              (origin) => DropdownMenuItem(
                value: origin,
                child: Text(origin == 'local' ? '本地' : origin),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _origin = value),
        ),
        const SizedBox(height: 12),

        // 类型筛选
        _buildDropdownField(
          label: '类型',
          value: _typeFilter,
          items: const [
            DropdownMenuItem(value: BookTypeFilter.all, child: Text('全部')),
            DropdownMenuItem(value: BookTypeFilter.local, child: Text('本地')),
            DropdownMenuItem(value: BookTypeFilter.network, child: Text('网络')),
            DropdownMenuItem(value: BookTypeFilter.audio, child: Text('音频')),
          ],
          onChanged: (value) => setState(() => _typeFilter = value!),
        ),
        const SizedBox(height: 12),

        // 状态筛选
        _buildDropdownField(
          label: '状态',
          value: _statusFilter,
          items: const [
            DropdownMenuItem(value: BookStatusFilter.all, child: Text('全部')),
            DropdownMenuItem(
              value: BookStatusFilter.completed,
              child: Text('已完结'),
            ),
            DropdownMenuItem(
              value: BookStatusFilter.serializing,
              child: Text('连载中'),
            ),
          ],
          onChanged: (value) => setState(() => _statusFilter = value!),
        ),
      ],
    );
  }

  /// 构建单选按钮选项
  Widget _buildRadioOption<T>({required String title, required T value}) {
    return RadioListTile<T>(
      title: Text(title),
      value: value,
      contentPadding: EdgeInsets.zero,
      dense: true,
    );
  }

  /// 构建下拉选择字段
  Widget _buildDropdownField<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        AdaptiveDropdownFormField<T>(
          initialValue: value,
          items: items,
          onChanged: onChanged,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            isDense: true,
          ),
        ),
      ],
    );
  }

  /// 重置筛选条件
  void _resetFilters() {
    setState(() {
      _sortType = BookSortType.byTimeRead;
      _sortAscending = false;
      _groupId = null;
      _origin = null;
      _typeFilter = BookTypeFilter.all;
      _statusFilter = BookStatusFilter.all;
    });
  }

  /// 应用筛选
  void _applyFilters() {
    Navigator.pop(context, {
      'sortType': _sortType,
      'sortAscending': _sortAscending,
      'groupId': _groupId,
      'origin': _origin,
      'typeFilter': _typeFilter,
      'statusFilter': _statusFilter,
    });
  }
}
