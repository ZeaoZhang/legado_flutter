import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Conflict type
enum ConflictType {
  duplicate, // Source with same URL already exists
  nameConflict, // Source with same name but different URL
}

/// Conflict action
enum ConflictAction {
  skip, // Skip this source
  replace, // Replace existing source
  merge, // Merge with existing source
  keepBoth, // Keep both sources (rename new one)
}

/// Conflict item
class ConflictItem {
  final BookSource newSource;
  final BookSource? existingSource;
  final ConflictType type;
  ConflictAction action;

  ConflictItem({
    required this.newSource,
    this.existingSource,
    required this.type,
    this.action = ConflictAction.skip,
  });
}

/// Conflict resolution dialog
class ConflictResolutionDialog extends StatefulWidget {
  final List<ConflictItem> conflicts;

  const ConflictResolutionDialog({super.key, required this.conflicts});

  @override
  State<ConflictResolutionDialog> createState() =>
      _ConflictResolutionDialogState();
}

class _ConflictResolutionDialogState extends State<ConflictResolutionDialog> {
  late List<ConflictItem> _conflicts;
  ConflictAction? _batchAction;

  @override
  void initState() {
    super.initState();
    _conflicts = widget.conflicts;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: ResponsiveUtils.resolvePanelHeight(
            context,
            factor: 0.8,
            minHeight: 380,
            maxHeight: 700,
          ),
        ),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
                border: Border(
                  bottom: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: AppColorTokens.of(context).warning,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '书源冲突',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '发现重复的书源，请选择如何处理',
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '取消冲突处理',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(null),
                  ),
                ],
              ),
            ),

            // Batch action
            Container(
              padding: const EdgeInsets.all(16),
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '批量操作',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildBatchActionButton(
                          '全部跳过',
                          ConflictAction.skip,
                          Icons.skip_next,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildBatchActionButton(
                          '全部替换',
                          ConflictAction.replace,
                          Icons.sync,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildBatchActionButton(
                          '全部合并',
                          ConflictAction.merge,
                          Icons.merge,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Conflict list
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _conflicts.length,
                itemBuilder: (context, index) {
                  return _buildConflictItem(_conflicts[index], index);
                },
              ),
            ),

            // Action buttons
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(null),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(_conflicts),
                    child: const Text('确定'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchActionButton(
    String label,
    ConflictAction action,
    IconData icon,
  ) {
    final isSelected = _batchAction == action;

    return OutlinedButton.icon(
      onPressed: () {
        setState(() {
          _batchAction = action;
          for (final conflict in _conflicts) {
            conflict.action = action;
          }
        });
      },
      icon: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        backgroundColor: isSelected
            ? Theme.of(context).primaryColor.withValues(alpha: 0.1)
            : null,
        side: BorderSide(
          color: isSelected
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    );
  }

  Widget _buildConflictItem(ConflictItem conflict, int index) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Conflict info
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _getConflictTypeColor(
                      conflict.type,
                    ).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    _getConflictTypeLabel(conflict.type),
                    style: TextStyle(
                      fontSize: 12,
                      color: _getConflictTypeColor(conflict.type),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '书源 ${index + 1}/${_conflicts.length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // New source info
            Builder(
              builder: (context) {
                final colorTokens = AppColorTokens.of(context);
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorTokens.successLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorTokens.success.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.new_releases,
                            size: 16,
                            color: colorTokens.success,
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            '新书源',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _buildSourceInfo(conflict.newSource),
                    ],
                  ),
                );
              },
            ),

            if (conflict.existingSource != null) ...[
              const SizedBox(height: 8),
              const Center(
                child: Icon(Icons.compare_arrows, color: Colors.grey),
              ),
              const SizedBox(height: 8),

              // Existing source info
              Builder(
                builder: (context) {
                  final colorTokens = AppColorTokens.of(context);
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorTokens.warningLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: colorTokens.warning.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.source,
                              size: 16,
                              color: colorTokens.warning,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              '现有书源',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _buildSourceInfo(conflict.existingSource!),
                      ],
                    ),
                  );
                },
              ),
            ],

            const SizedBox(height: 16),

            // Action selection
            const Text(
              '处理方式:',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildActionChip(
                  conflict,
                  '跳过',
                  ConflictAction.skip,
                  Icons.skip_next,
                ),
                _buildActionChip(
                  conflict,
                  '替换',
                  ConflictAction.replace,
                  Icons.sync,
                ),
                _buildActionChip(
                  conflict,
                  '合并',
                  ConflictAction.merge,
                  Icons.merge,
                ),
                if (conflict.type == ConflictType.nameConflict)
                  _buildActionChip(
                    conflict,
                    '保留两者',
                    ConflictAction.keepBoth,
                    Icons.content_copy,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceInfo(BookSource source) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInfoRow('名称', source.bookSourceName),
        _buildInfoRow('URL', source.bookSourceUrl),
        if (source.bookSourceGroup?.isNotEmpty == true)
          _buildInfoRow('分组', source.bookSourceGroup!),
        if (source.bookSourceComment?.isNotEmpty == true)
          _buildInfoRow('说明', source.bookSourceComment!),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 50,
            child: Text(
              '$label:',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionChip(
    ConflictItem conflict,
    String label,
    ConflictAction action,
    IconData icon,
  ) {
    final isSelected = conflict.action == action;

    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 16), const SizedBox(width: 4), Text(label)],
      ),
      selected: isSelected,
      onSelected: (selected) {
        setState(() {
          conflict.action = action;
        });
      },
    );
  }

  String _getConflictTypeLabel(ConflictType type) {
    switch (type) {
      case ConflictType.duplicate:
        return '重复URL';
      case ConflictType.nameConflict:
        return '名称冲突';
    }
  }

  Color _getConflictTypeColor(ConflictType type) {
    switch (type) {
      case ConflictType.duplicate:
        return AppColorTokens.of(context).warning;
      case ConflictType.nameConflict:
        return Theme.of(context).colorScheme.primary;
    }
  }
}

/// Helper function to show conflict resolution dialog
Future<List<ConflictItem>?> showConflictResolutionDialog(
  BuildContext context,
  List<ConflictItem> conflicts,
) {
  return showDialog<List<ConflictItem>>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ConflictResolutionDialog(conflicts: conflicts),
  );
}
