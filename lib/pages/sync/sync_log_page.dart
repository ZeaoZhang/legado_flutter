import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';

import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/providers/webdav_sync_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Page for viewing synchronization logs
class SyncLogPage extends StatefulWidget {
  const SyncLogPage({super.key});

  @override
  State<SyncLogPage> createState() => _SyncLogPageState();
}

class _SyncLogPageState extends State<SyncLogPage> {
  SyncOperation? _filterOperation;
  SyncLogStatus? _filterStatus;
  DateTime? _filterStartDate;
  DateTime? _filterEndDate;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('同步日志'),
        actions: [
          IconButton(
            icon: const Icon(Icons.filter_list),
            tooltip: '筛选日志',
            onPressed: _showFilterDialog,
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: '清除日志',
            onPressed: _confirmClearLogs,
          ),
        ],
      ),
      body: Consumer<WebDavSyncProvider>(
        builder: (context, provider, child) {
          final logs = _getFilteredLogs(provider.allLogs);

          if (logs.isEmpty) {
            return const Center(child: Text('暂无日志记录'));
          }

          return ListView.builder(
            itemCount: logs.length,
            itemBuilder: (context, index) {
              final log = logs[index];
              return _buildLogItem(log);
            },
          );
        },
      ),
    );
  }

  Widget _buildLogItem(SyncLogEntry log) {
    return Builder(
      builder: (context) {
        final statusColor = _getStatusColor(log.status, context);
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: ExpansionTile(
            leading: Icon(_getStatusIcon(log.status), color: statusColor),
            title: LayoutBuilder(
              builder: (context, constraints) {
                final operationText = Text(
                  log.operation.name,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                );
                final statusBadge = Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    log.status.name,
                    style: TextStyle(fontSize: 12, color: statusColor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );

                if (constraints.maxWidth < 260 ||
                    MediaQuery.textScalerOf(context).scale(14) > 21) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      operationText,
                      const SizedBox(height: 6),
                      statusBadge,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: operationText),
                    const SizedBox(width: 8),
                    statusBadge,
                  ],
                );
              },
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (log.filePath != null)
                  Text(
                    log.filePath!,
                    style: const TextStyle(fontSize: 12),
                  ),
                Text(
                  _formatDateTime(log.timestamp),
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildDetailRow('方向', log.direction.name),
                    _buildDetailRow('策略', log.strategy.name),
                    if (log.fileSize != null)
                      _buildDetailRow('文件大小', log.fileSizeFormatted),
                    if (log.durationMs != null)
                      _buildDetailRow('耗时', log.durationFormatted),
                    if (log.filesCount != null)
                      _buildDetailRow('文件数', log.filesCount.toString()),
                    if (log.conflictsCount != null && log.conflictsCount! > 0)
                      _buildDetailRow(
                        '冲突数',
                        log.conflictsCount.toString(),
                        valueColor: AppColorTokens.of(context).warning,
                      ),
                    if (log.message != null) ...[
                      const SizedBox(height: 8),
                      const Text(
                        '消息:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(log.message!),
                    ],
                    if (log.error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        '错误:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColorTokens.of(context).error,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        log.error!,
                        style: TextStyle(
                          color: AppColorTokens.of(context).error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelText = Text(label);
          final valueText = Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: FontWeight.bold, color: valueColor),
          );

          if (constraints.maxWidth < 260) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelText, const SizedBox(height: 2), valueText],
            );
          }

          return Row(
            children: [
              Expanded(child: labelText),
              const SizedBox(width: 12),
              Flexible(child: valueText),
            ],
          );
        },
      ),
    );
  }

  IconData _getStatusIcon(SyncLogStatus status) {
    switch (status) {
      case SyncLogStatus.success:
        return Icons.check_circle;
      case SyncLogStatus.failed:
        return Icons.error;
      case SyncLogStatus.inProgress:
      case SyncLogStatus.started:
        return Icons.sync;
      case SyncLogStatus.cancelled:
        return Icons.cancel;
      case SyncLogStatus.partial:
        return Icons.warning;
    }
  }

  Color _getStatusColor(SyncLogStatus status, [BuildContext? ctx]) {
    switch (status) {
      case SyncLogStatus.success:
        return ctx != null ? AppColorTokens.of(ctx).success : Colors.green;
      case SyncLogStatus.failed:
        return ctx != null ? AppColorTokens.of(ctx).error : Colors.red;
      case SyncLogStatus.inProgress:
      case SyncLogStatus.started:
        return ctx != null ? Theme.of(ctx).colorScheme.primary : Colors.blue;
      case SyncLogStatus.cancelled:
        return Colors.grey;
      case SyncLogStatus.partial:
        return ctx != null ? AppColorTokens.of(ctx).warning : Colors.orange;
    }
  }

  String _formatDateTime(DateTime dateTime) {
    return DateFormat('yyyy-MM-dd HH:mm:ss').format(dateTime);
  }

  List<SyncLogEntry> _getFilteredLogs(List<SyncLogEntry> logs) {
    var filtered = logs;

    if (_filterOperation != null) {
      filtered = filtered
          .where((log) => log.operation == _filterOperation)
          .toList();
    }

    if (_filterStatus != null) {
      filtered = filtered.where((log) => log.status == _filterStatus).toList();
    }

    if (_filterStartDate != null) {
      filtered = filtered
          .where((log) => log.timestamp.isAfter(_filterStartDate!))
          .toList();
    }

    if (_filterEndDate != null) {
      filtered = filtered
          .where((log) => log.timestamp.isBefore(_filterEndDate!))
          .toList();
    }

    return filtered;
  }

  Future<void> _showFilterDialog() async {
    var operation = _filterOperation;
    var status = _filterStatus;
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('筛选日志'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<SyncOperation?>(
                initialValue: operation,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '操作类型'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('全部')),
                  ...SyncOperation.values.map(
                    (op) => DropdownMenuItem(value: op, child: Text(op.name)),
                  ),
                ],
                onChanged: (value) {
                  operation = value;
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<SyncLogStatus?>(
                initialValue: status,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '状态'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('全部')),
                  ...SyncLogStatus.values.map(
                    (status) => DropdownMenuItem(
                      value: status,
                      child: Text(status.name),
                    ),
                  ),
                ],
                onChanged: (value) {
                  status = value;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(
            onPressed: () {
              setState(() {
                _filterOperation = null;
                _filterStatus = null;
                _filterStartDate = null;
                _filterEndDate = null;
              });
              Navigator.pop(context);
            },
            child: const Text('重置'),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _filterOperation = operation;
                _filterStatus = status;
              });
              Navigator.pop(context);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClearLogs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('清除日志'),
        content: const Text('确定要清除所有同步日志吗？此操作不可撤销。'),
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

    if (confirmed == true && mounted) {
      final provider = context.read<WebDavSyncProvider>();
      await provider.clearLogs();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('日志已清除')));
      }
    }
  }
}
