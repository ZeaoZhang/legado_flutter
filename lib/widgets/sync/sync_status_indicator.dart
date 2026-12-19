import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/providers/webdav_sync_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Widget that displays the current sync status
class SyncStatusIndicator extends StatelessWidget {
  const SyncStatusIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<WebDavSyncProvider>(
      builder: (context, provider, child) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final Widget statusText = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _getStatusTitle(provider),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _getStatusSubtitle(provider),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    );

                    if (constraints.maxWidth < 340 || textScale > 1.15) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildStatusIcon(provider),
                          const SizedBox(height: 12),
                          statusText,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        _buildStatusIcon(provider),
                        const SizedBox(width: 12),
                        Expanded(child: statusText),
                      ],
                    );
                  },
                ),
                if (provider.isSyncing && provider.syncProgress != null) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: provider.syncProgress),
                  const SizedBox(height: 4),
                  Text(
                    provider.syncMessage ?? '同步中...',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatusIcon(WebDavSyncProvider provider) {
    return Builder(
      builder: (context) {
        final primaryColor = Theme.of(context).colorScheme.primary;
        final colorTokens = AppColorTokens.of(context);
        IconData iconData;
        Color iconColor;

        if (provider.isSyncing) {
          iconData = Icons.sync;
          iconColor = primaryColor;
        } else if (provider.hasPendingConflicts) {
          iconData = Icons.warning;
          iconColor = colorTokens.warning;
        } else if (provider.lastSyncSuccess) {
          iconData = Icons.check_circle;
          iconColor = colorTokens.success;
        } else {
          iconData = Icons.cloud_off;
          iconColor = Colors.grey;
        }

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(iconData, size: 32, color: iconColor),
        );
      },
    );
  }

  String _getStatusTitle(WebDavSyncProvider provider) {
    if (provider.isSyncing) {
      return '正在同步';
    } else if (provider.hasPendingConflicts) {
      return '有待解决的冲突';
    } else if (provider.lastSyncSuccess) {
      return '同步正常';
    } else {
      return '未同步';
    }
  }

  String _getStatusSubtitle(WebDavSyncProvider provider) {
    if (provider.isSyncing) {
      return '请稍候...';
    } else if (provider.hasPendingConflicts) {
      return '${provider.pendingConflicts.length} 个冲突需要解决';
    } else if (provider.lastSyncTime != null) {
      return '上次同步: ${_formatTime(provider.lastSyncTime!)}';
    } else {
      return '从未同步';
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
}
