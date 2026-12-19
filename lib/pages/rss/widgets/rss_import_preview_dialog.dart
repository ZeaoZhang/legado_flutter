import 'package:flutter/material.dart';
import 'package:legado_ios/models/rss_source_preview_item.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:provider/provider.dart';

/// RSS 导入预览对话框
///
/// 展示待导入的订阅源列表，支持：
/// - 逐条勾选/全选/反选
/// - 显示"已有"标记
/// - 字段保留选项
class RssImportPreviewDialog extends StatefulWidget {
  /// 预览项列表
  final List<RssSourcePreviewItem> previewItems;

  const RssImportPreviewDialog({super.key, required this.previewItems});

  @override
  State<RssImportPreviewDialog> createState() => _RssImportPreviewDialogState();

  /// 显示对话框
  static Future<void> show(
    BuildContext context,
    List<RssSourcePreviewItem> previewItems,
  ) {
    return showDialog<void>(
      context: context,
      builder: (context) => RssImportPreviewDialog(previewItems: previewItems),
    );
  }
}

class _RssImportPreviewDialogState extends State<RssImportPreviewDialog> {
  late List<RssSourcePreviewItem> _items;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _items = List.from(widget.previewItems);
  }

  // 统计信息
  int get _totalCount => _items.length;
  int get _selectedCount => _items.where((item) => item.selected).length;
  int get _existingCount => _items.where((item) => item.exists).length;
  int get _newCount => _totalCount - _existingCount;

  @override
  Widget build(BuildContext context) {
    final dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.7,
      minHeight: 360,
      maxHeight: 640,
    );

    return AlertDialog(
      title: const Text('导入预览', textAlign: TextAlign.center),
      content: SizedBox(
        width: double.maxFinite,
        height: dialogHeight,
        child: _buildList(),
      ),
      actions: [
        TextButton(
          onPressed: _isImporting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isImporting || _selectedCount == 0
              ? null
              : _handleConfirmImport,
          child: _isImporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('导入 ($_selectedCount)'),
        ),
      ],
    );
  }

  /// 构建摘要信息
  Widget _buildSummary() {
    return Builder(
      builder: (context) {
        final primaryColor = Theme.of(context).colorScheme.primary;
        final colorTokens = AppColorTokens.of(context);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 24,
              runSpacing: 12,
              children: [
                _buildStatItem('总数', _totalCount, primaryColor),
                _buildStatItem('新增', _newCount, colorTokens.success),
                _buildStatItem('已有', _existingCount, colorTokens.warning),
                _buildStatItem('已选', _selectedCount, colorTokens.info),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatItem(String label, int value, Color color) {
    return Column(
      children: [
        Text(
          value.toString(),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  /// 构建工具栏
  Widget _buildToolbar() {
    return Wrap(
      spacing: 8,
      children: [
        FilterChip(
          label: const Text('全选'),
          onSelected: (_) => _selectAll(true),
          selected: _selectedCount == _totalCount,
        ),
        FilterChip(
          label: const Text('全不选'),
          onSelected: (_) => _selectAll(false),
          selected: _selectedCount == 0,
        ),
        FilterChip(
          label: const Text('反选'),
          onSelected: (_) => _invertSelection(),
        ),
        FilterChip(
          label: const Text('仅新源'),
          onSelected: (_) => _selectNewOnly(),
        ),
        FilterChip(
          label: const Text('仅已有'),
          onSelected: (_) => _selectExistingOnly(),
        ),
      ],
    );
  }

  /// 构建列表
  Widget _buildList() {
    return ListView.builder(
      itemCount: 2 + (_items.isEmpty ? 1 : _items.length),
      itemBuilder: (context, index) {
        if (index == 0) return _buildSummary();
        if (index == 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: _buildToolbar(),
          );
        }
        if (_items.isEmpty) {
          return const Center(child: Text('没有可导入的订阅源'));
        }
        return _buildListItem(_items[index - 2], index - 2);
      },
    );
  }

  /// 构建列表项
  Widget _buildListItem(RssSourcePreviewItem item, int index) {
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(14) / 14;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: Checkbox(
          value: item.selected,
          onChanged: (value) => _toggleItemSelection(index),
        ),
        title: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 220 || textScaleFactor > 1.1;
            final titleText = Text(
              item.source.sourceName,
            );
            final badge = item.exists
                ? Builder(
                    builder: (context) {
                      final colorTokens = AppColorTokens.of(context);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorTokens.warningLight,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: colorTokens.warning),
                        ),
                        child: Text(
                          '已有',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorTokens.warning,
                          ),
                        ),
                      );
                    },
                  )
                : null;

            if (compact && badge != null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [titleText, const SizedBox(height: 6), badge],
              );
            }

            return Row(
              children: [
                Expanded(child: titleText),
                if (badge != null) ...[const SizedBox(width: 8), badge],
              ],
            );
          },
        ),
        subtitle: Text(
          item.source.sourceUrl,
          maxLines: textScaleFactor > 1.1 ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        children: [
          if (item.exists) _buildPreserveOptions(item, index),
          Padding(
            padding: const EdgeInsets.all(12),
            child: _buildSourceDetails(item),
          ),
        ],
      ),
    );
  }

  /// 构建保留选项
  Widget _buildPreserveOptions(RssSourcePreviewItem item, int index) {
    final colorTokens = AppColorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: colorTokens.warningLight.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '字段保留策略：',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              _buildPreserveChip(item, index, 'sourceName', '源名称'),
              _buildPreserveChip(item, index, 'sourceGroup', '分组'),
              _buildPreserveChip(item, index, 'enabled', '启用状态'),
              _buildPreserveChip(item, index, 'customOrder', '排序'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPreserveChip(
    RssSourcePreviewItem item,
    int index,
    String fieldName,
    String label,
  ) {
    final preserve = item.preserveFields[fieldName] ?? false;
    final colorTokens = AppColorTokens.of(context);

    return FilterChip(
      label: Text(
        label,
        style: TextStyle(color: preserve ? colorTokens.success : null),
      ),
      selected: preserve,
      onSelected: (value) => _togglePreserveField(index, fieldName),
      selectedColor: colorTokens.successLight,
      checkmarkColor: colorTokens.success,
    );
  }

  /// 构建源详情
  Widget _buildSourceDetails(RssSourcePreviewItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.source.sourceGroup != null)
          _buildDetailRow('分组', item.source.sourceGroup!),
        _buildDetailRow('启用', item.source.enabled ? '是' : '否'),
        _buildDetailRow('排序', item.source.customOrder.toString()),
        if (item.source.sourceComment != null)
          _buildDetailRow('注释', item.source.sourceComment!),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 220;

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$label:', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 12)),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 60,
                child: Text(
                  '$label:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Expanded(
                child: Text(value, style: const TextStyle(fontSize: 12)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================================================
  // 操作方法
  // ==========================================================================

  void _selectAll(bool selected) {
    setState(() {
      _items = _items.map((item) => item.copyWith(selected: selected)).toList();
    });
  }

  void _invertSelection() {
    setState(() {
      _items = _items.map((item) => item.toggleSelected()).toList();
    });
  }

  void _selectNewOnly() {
    setState(() {
      _items = _items
          .map((item) => item.copyWith(selected: !item.exists))
          .toList();
    });
  }

  void _selectExistingOnly() {
    setState(() {
      _items = _items
          .map((item) => item.copyWith(selected: item.exists))
          .toList();
    });
  }

  void _toggleItemSelection(int index) {
    setState(() {
      _items[index] = _items[index].toggleSelected();
    });
  }

  void _togglePreserveField(int index, String fieldName) {
    setState(() {
      _items[index] = _items[index].togglePreserveField(fieldName);
    });
  }

  Future<void> _handleConfirmImport() async {
    setState(() {
      _isImporting = true;
    });

    try {
      final provider = context.read<RSSManagementProvider>();
      final count = await provider.confirmImport(_items);

      if (!mounted) return;

      Navigator.of(context).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('成功导入 $count 个订阅源'),
          backgroundColor: AppColorTokens.of(context).success,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('导入失败: ${e.toString()}'),
          backgroundColor: AppColorTokens.of(context).error,
        ),
      );

      setState(() {
        _isImporting = false;
      });
    }
  }
}
