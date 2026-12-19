import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/webdav_sync_provider.dart';
import 'package:legado_ios/widgets/sync/sync_status_indicator.dart';
import 'package:legado_ios/widgets/sync/sync_progress_card.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Main WebDAV synchronization management page
class WebDavSyncPage extends StatefulWidget {
  const WebDavSyncPage({super.key});

  @override
  State<WebDavSyncPage> createState() => _WebDavSyncPageState();
}

class _WebDavSyncPageState extends State<WebDavSyncPage> {
  bool _snapshotActionActive = false;

  @override
  void initState() {
    super.initState();
    _loadSyncInfo();
  }

  Future<void> _loadSyncInfo() async {
    final provider = context.read<WebDavSyncProvider>();
    await provider.loadStatistics();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('数据库快照'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: '同步日志',
            onPressed: () => context.goToSyncLog(),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: '同步设置',
            onPressed: () => context.goToSyncSettings(),
          ),
        ],
      ),
      body: Consumer<WebDavSyncProvider>(
        builder: (context, provider, child) {
          return RefreshIndicator(
            onRefresh: _loadSyncInfo,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Sync Status
                const SyncStatusIndicator(),
                const SizedBox(height: 16),

                // Quick Actions
                _buildQuickActions(provider),
                const SizedBox(height: 24),

                // Sync Progress
                if (provider.isSyncing) ...[
                  const SyncProgressCard(),
                  const SizedBox(height: 24),
                ],

                // Statistics
                _buildStatistics(provider),
                const SizedBox(height: 24),

                // Recent Activity
                _buildRecentActivity(provider),
                const SizedBox(height: 24),

                // Pending Conflicts
                if (provider.hasPendingConflicts) ...[
                  _buildPendingConflicts(provider),
                  const SizedBox(height: 24),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildQuickActions(WebDavSyncProvider provider) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('快照仅手动传输，不合并数据，也不包含本地书籍文件。'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: provider.isSyncing || _snapshotActionActive
                      ? null
                      : () => _transferSnapshot(upload: true),
                  icon: const Icon(Icons.upload),
                  label: const Text('上传快照'),
                ),
                ElevatedButton.icon(
                  onPressed: provider.isSyncing || _snapshotActionActive
                      ? null
                      : () => _transferSnapshot(upload: false),
                  icon: const Icon(Icons.download),
                  label: const Text('下载并恢复'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatistics(WebDavSyncProvider provider) {
    final stats = provider.statistics;
    if (stats == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '同步统计',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            _buildStatItem('总同步次数', stats.totalSyncs.toString()),
            _buildStatItem('成功', stats.successfulSyncs.toString()),
            _buildStatItem('失败', stats.failedSyncs.toString()),
            _buildStatItem('成功率', stats.successRateFormatted),
            _buildStatItem('总数据量', stats.totalSizeFormatted),
            _buildStatItem('平均耗时', stats.averageDurationFormatted),
            if (stats.totalConflicts > 0)
              Builder(
                builder: (context) => _buildStatItem(
                  '冲突数',
                  stats.totalConflicts.toString(),
                  textColor: AppColorTokens.of(context).warning,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value, {Color? textColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelText = Text(label);
          final valueText = Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: FontWeight.bold, color: textColor),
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

  Widget _buildRecentActivity(WebDavSyncProvider provider) {
    final recentLogs = provider.recentLogs;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final title = const Text(
                  '最近活动',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                );
                final action = TextButton(
                  onPressed: () => context.goToSyncLog(),
                  child: const Text('查看全部'),
                );

                if (constraints.maxWidth < 280) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 6),
                      Align(alignment: Alignment.centerRight, child: action),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 12),
                    action,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            if (recentLogs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: Text('暂无同步记录')),
              )
            else
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: recentLogs.take(5).length,
                itemBuilder: (context, index) {
                  final log = recentLogs[index];
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      _getStatusIcon(log.status),
                      color: _getStatusColor(log.status, context),
                    ),
                    title: Text(
                      log.operation.name,
                      style: const TextStyle(fontSize: 14),
                    ),
                    subtitle: Text(
                      log.filePath ?? '批量操作',
                      style: const TextStyle(fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      _formatTime(log.timestamp),
                      style: const TextStyle(fontSize: 12),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingConflicts(WebDavSyncProvider provider) {
    final conflicts = provider.pendingConflicts;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.warning, color: AppColorTokens.of(context).warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '待解决冲突 (${conflicts.length})',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: conflicts.length,
              itemBuilder: (context, index) {
                final conflict = conflicts[index];
                return ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.error_outline,
                    color: AppColorTokens.of(context).warning,
                  ),
                  title: Text(
                    conflict.remotePath.split('/').last,
                    style: const TextStyle(fontSize: 14),
                  ),
                  subtitle: Text(
                    conflict.description,
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: TextButton(
                    onPressed: () => _resolveConflict(conflict.id),
                    child: const Text('解决'),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  IconData _getStatusIcon(dynamic status) {
    final statusName = status.toString().split('.').last;
    switch (statusName) {
      case 'success':
        return Icons.check_circle;
      case 'failed':
        return Icons.error;
      case 'inProgress':
        return Icons.sync;
      default:
        return Icons.info;
    }
  }

  Color _getStatusColor(dynamic status, [BuildContext? ctx]) {
    final statusName = status.toString().split('.').last;
    if (ctx != null) {
      final colorTokens = AppColorTokens.of(ctx);
      switch (statusName) {
        case 'success':
          return colorTokens.success;
        case 'failed':
          return colorTokens.error;
        case 'inProgress':
          return Theme.of(ctx).colorScheme.primary;
        default:
          return Theme.of(ctx).colorScheme.onSurfaceVariant;
      }
    }
    switch (statusName) {
      case 'success':
        return Colors.green;
      case 'failed':
        return Colors.red;
      case 'inProgress':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inMinutes < 1) {
      return '刚刚';
    } else if (diff.inHours < 1) {
      return '${diff.inMinutes}分钟前';
    } else if (diff.inDays < 1) {
      return '${diff.inHours}小时前';
    } else {
      return '${diff.inDays}天前';
    }
  }

  Future<void> _transferSnapshot({required bool upload}) async {
    final provider = context.read<WebDavSyncProvider>();
    if (_snapshotActionActive || provider.isSyncing) return;
    setState(() => _snapshotActionActive = true);
    var restored = false;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(upload ? '上传数据库快照？' : '下载并恢复数据库快照？'),
          content: Text(
            upload
                ? '将本机数据库快照上传到 WebDAV，覆盖服务器上的数据库快照（如已存在）。不会合并两端数据。'
                : '将从 WebDAV 下载快照并替换本机数据库。本机独有的数据可能丢失，不会合并两端数据。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(upload ? '确认上传并覆盖' : '确认下载并替换'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;

      if (upload) {
        await provider.uploadAllData();
      } else {
        // Keep the app-level providers even if this page is closed mid-transfer.
        final groups = context.read<BookGroupProvider>();
        final books = context.read<BookshelfProvider>();
        await provider.downloadAllData();
        restored = provider.lastSyncSuccess;
        if (restored) {
          await groups.loadGroups();
          await books.loadBooks();
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(provider.syncMessage ?? '同步结束')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(restored ? '数据库已恢复，但刷新失败：$e' : '快照传输失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _snapshotActionActive = false);
    }
  }

  Future<void> _resolveConflict(String conflictId) async {
    // Show conflict resolution dialog
    final resolution = await showDialog<ConflictResolution>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解决冲突'),
        scrollable: true,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        ],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('使用本地版本'),
              onTap: () => Navigator.pop(context, ConflictResolution.useLocal),
            ),
            ListTile(
              title: const Text('使用远程版本'),
              onTap: () => Navigator.pop(context, ConflictResolution.useRemote),
            ),
            ListTile(
              title: const Text('保留两个版本'),
              onTap: () => Navigator.pop(context, ConflictResolution.keepBoth),
            ),
            ListTile(
              title: const Text('使用最新版本'),
              onTap: () => Navigator.pop(context, ConflictResolution.useNewer),
            ),
          ],
        ),
      ),
    );

    if (resolution != null && mounted) {
      final provider = context.read<WebDavSyncProvider>();
      await provider.resolveConflict(conflictId, resolution);
    }
  }
}
