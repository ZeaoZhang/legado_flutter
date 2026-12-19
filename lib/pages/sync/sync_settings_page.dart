import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/providers/webdav_sync_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Page for configuring WebDAV sync settings
class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({super.key});

  @override
  State<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends State<SyncSettingsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('同步设置')),
      body: Consumer<WebDavSyncProvider>(
        builder: (context, provider, child) {
          return ListView(
            children: [
              _buildAutoSyncSection(provider),
              const Divider(),
              _buildConflictResolutionSection(provider),
              const Divider(),
              _buildNetworkSection(provider),
              const Divider(),
              _buildAdvancedSection(provider),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAutoSyncSection(WebDavSyncProvider provider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '自动同步',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        SwitchListTile(
          title: const Text('启用自动同步'),
          subtitle: const Text('应用在前台时按间隔同步，返回前台时补跑到期任务'),
          value: provider.isAutoSyncEnabled,
          onChanged: (value) async {
            await provider.setAutoSyncEnabled(value);
          },
        ),
        if (provider.isAutoSyncEnabled) ...[
          ListTile(
            title: const Text('同步间隔'),
            subtitle: Text('每 ${provider.autoSyncInterval} 分钟'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showIntervalPicker(provider),
          ),
          ListTile(
            title: const Text('上次自动同步'),
            subtitle: Text(
              provider.lastAutoSync != null
                  ? _formatDateTime(provider.lastAutoSync!)
                  : '从未同步',
            ),
          ),
        ],
        SwitchListTile(
          title: const Text('自动备份'),
          subtitle: const Text('同步时自动备份数据'),
          value: provider.isAutoBackupEnabled,
          onChanged: (value) async {
            await provider.setAutoBackupEnabled(value);
          },
        ),
      ],
    );
  }

  Widget _buildConflictResolutionSection(WebDavSyncProvider provider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '冲突解决',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        ListTile(
          title: const Text('默认解决策略'),
          subtitle: Text(provider.defaultConflictResolution.displayName),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showConflictResolutionPicker(provider),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '当检测到冲突时,默认使用此策略解决',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNetworkSection(WebDavSyncProvider provider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '网络设置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        SwitchListTile(
          title: const Text('仅在 Wi‑Fi 下自动同步'),
          subtitle: const Text('手动同步不受此限制'),
          value: provider.syncOnlyOnWifi,
          onChanged: (value) async {
            await provider.setSyncOnlyOnWifi(value);
          },
        ),
      ],
    );
  }

  Widget _buildAdvancedSection(WebDavSyncProvider provider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '高级设置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        ListTile(
          title: const Text('清除同步缓存'),
          subtitle: const Text('清除本地同步元数据缓存'),
          trailing: const Icon(Icons.delete_outline),
          onTap: () => _confirmClearCache(provider),
        ),
        ListTile(
          title: const Text('清除旧日志'),
          subtitle: const Text('删除超过 30 天的同步日志'),
          trailing: const Icon(Icons.delete_sweep),
          onTap: () => _confirmClearOldLogs(provider),
        ),
        ListTile(
          title: const Text('测试连接'),
          subtitle: const Text('测试 WebDAV 服务器连接'),
          trailing: const Icon(Icons.wifi_tethering),
          onTap: () => _testConnection(provider),
        ),
      ],
    );
  }

  Future<void> _showIntervalPicker(WebDavSyncProvider provider) async {
    final intervals = [5, 10, 15, 30, 60, 120, 240, 360, 720, 1440];

    final selected = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('选择同步间隔'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消'))],
        content: SizedBox(
          width: double.maxFinite,
          child: RadioGroup<int>(
            groupValue: provider.autoSyncInterval,
            onChanged: (value) => Navigator.pop(context, value),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: intervals.length,
              itemBuilder: (context, index) {
                final interval = intervals[index];
                final displayText = interval < 60
                    ? '$interval 分钟'
                    : '${interval ~/ 60} 小时';

                return RadioListTile<int>(
                  title: Text(displayText),
                  value: interval,
                );
              },
            ),
          ),
        ),
      ),
    );
    if (selected != null && mounted) await provider.setAutoSyncInterval(selected);
  }

  Future<void> _showConflictResolutionPicker(
    WebDavSyncProvider provider,
  ) async {
    final selected = await showDialog<ConflictResolution>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('选择冲突解决策略'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消'))],
        content: SizedBox(
          width: double.maxFinite,
          child: RadioGroup<ConflictResolution>(
            groupValue: provider.defaultConflictResolution,
            onChanged: (value) => Navigator.pop(context, value),
            child: ListView(
              shrinkWrap: true,
              children:
                  {
                    ConflictResolution.useLocal,
                    ConflictResolution.useRemote,
                    ConflictResolution.merge,
                    provider.defaultConflictResolution,
                  }.map((resolution) {
                    return RadioListTile<ConflictResolution>(
                      title: Text(resolution.displayName),
                      value: resolution,
                    );
                  }).toList(),
            ),
          ),
        ),
      ),
    );
    if (selected != null && mounted) await provider.setDefaultConflictResolution(selected);
  }

  Future<void> _confirmClearCache(WebDavSyncProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除缓存'),
        content: const Text('确定要清除同步缓存吗？这将导致下次同步时重新计算所有文件。'),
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
      await provider.clearCache();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('缓存已清除')));
      }
    }
  }

  Future<void> _confirmClearOldLogs(WebDavSyncProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除旧日志'),
        content: const Text('确定要清除超过 30 天的同步日志吗？'),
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
      await provider.clearLogs(daysToKeep: 30);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('旧日志已清除')));
      }
    }
  }

  Future<void> _testConnection(WebDavSyncProvider provider) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    );

    try {
      final success = await provider.testConnection();

      if (mounted) {
        Navigator.pop(context);
        final colorTokens = AppColorTokens.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? '连接成功' : '连接失败'),
            backgroundColor: success ? colorTokens.success : colorTokens.error,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        final colorTokens = AppColorTokens.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('连接错误: $e'),
            backgroundColor: colorTokens.error,
          ),
        );
      }
    }
  }

  String _formatDateTime(DateTime dateTime) {
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    if (diff.inMinutes < 1) {
      return '刚刚';
    } else if (diff.inHours < 1) {
      return '${diff.inMinutes}分钟前';
    } else if (diff.inDays < 1) {
      return '${diff.inHours}小时前';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}天前';
    } else {
      return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')}';
    }
  }
}
