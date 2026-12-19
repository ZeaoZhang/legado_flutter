import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:timeago/timeago.dart' as timeago;

import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class SyncLogPage extends StatelessWidget {
  const SyncLogPage({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SyncProvider>();
    final logs = provider.recentLogs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('同步日志'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep),
            tooltip: '清除日志',
            onPressed: logs.isEmpty ? null : () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('清除同步日志？'),
                  content: const Text('将删除本机同步日志，此操作不可恢复。'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                    TextButton(onPressed: () => Navigator.pop(context, true), style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error), child: const Text('清除')),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return;
              await provider.clearLogs();
              if (!context.mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('日志已清除')));
            },
          ),
        ],
      ),
      body: logs.isEmpty
          ? const Center(child: Text('暂无同步日志'))
          : ListView.builder(
              itemCount: logs.length,
              itemBuilder: (context, index) {
                final log = logs[index];
                return Card(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          log.message ?? '无详细信息',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '状态: ${log.status == SyncLogStatus.success
                              ? '成功'
                              : log.status == SyncLogStatus.failed
                              ? '失败'
                              : log.status.name}',
                          style: TextStyle(
                            color: log.status == SyncLogStatus.success
                                ? AppColorTokens.of(context).success
                                : log.status == SyncLogStatus.failed
                                ? AppColorTokens.of(context).error
                                : Theme.of(context).colorScheme.outline,
                          ),
                        ),
                        if (log.error != null)
                          Text(
                            '错误: ${log.error}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppColorTokens.of(context).error,
                                ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          '时间: ${timeago.format(log.timestamp, locale: 'zh')}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '耗时: ${log.durationFormatted}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
