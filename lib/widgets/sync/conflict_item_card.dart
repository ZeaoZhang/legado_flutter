import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';

/// Widget that displays a conflict item
class ConflictItemCard extends StatelessWidget {
  final SyncConflict conflict;
  final VoidCallback? onResolve;

  const ConflictItemCard({super.key, required this.conflict, this.onResolve});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ExpansionTile(
        leading: const Icon(Icons.error_outline, color: Colors.orange),
        title: Text(
          _getFileName(conflict.remotePath),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          conflict.description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildVersionInfo(
                  '本地版本',
                  conflict.localHash,
                  conflict.localModified,
                  conflict.localSize,
                ),
                const SizedBox(height: 8),
                const Divider(),
                const SizedBox(height: 8),
                _buildVersionInfo(
                  '远程版本',
                  conflict.remoteHash,
                  conflict.remoteModified,
                  conflict.remoteSize,
                ),
                const SizedBox(height: 16),
                _buildResolutionButtons(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVersionInfo(
    String label,
    String? hash,
    DateTime? modified,
    int? size,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 4),
        if (hash != null)
          Text(
            'Hash: ${hash.substring(0, 8)}...',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          ),
        if (modified != null)
          Text(
            '修改时间: ${DateFormat('yyyy-MM-dd HH:mm:ss').format(modified)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        if (size != null)
          Text(
            '大小: ${_formatFileSize(size)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
      ],
    );
  }

  Widget _buildResolutionButtons(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: () =>
              _showResolutionDialog(context, ConflictResolution.useLocal),
          icon: const Icon(Icons.phone_android, size: 16),
          label: const Text('使用本地'),
        ),
        ElevatedButton.icon(
          onPressed: () =>
              _showResolutionDialog(context, ConflictResolution.useRemote),
          icon: const Icon(Icons.cloud, size: 16),
          label: const Text('使用远程'),
        ),
        ElevatedButton.icon(
          onPressed: () =>
              _showResolutionDialog(context, ConflictResolution.keepBoth),
          icon: const Icon(Icons.content_copy, size: 16),
          label: const Text('保留两者'),
        ),
        ElevatedButton.icon(
          onPressed: () =>
              _showResolutionDialog(context, ConflictResolution.useNewer),
          icon: const Icon(Icons.access_time, size: 16),
          label: const Text('使用最新'),
        ),
      ],
    );
  }

  Future<void> _showResolutionDialog(
    BuildContext context,
    ConflictResolution resolution,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text(
          '确认解决方案',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        content: Text(
          '确定使用 "${resolution.displayName}" 解决此冲突吗？',
          textAlign: TextAlign.center,
        ),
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

    if (confirmed == true) {
      onResolve?.call();
    }
  }

  String _getFileName(String path) {
    return path.split('/').last;
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
