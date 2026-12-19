import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 缓存设置页面
class CacheSettingsPage extends StatelessWidget {
  const CacheSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('缓存设置')),
      body: Consumer<CacheProvider>(
        builder: (context, provider, child) {
          return CacheSettingsView(
            maxConcurrent: provider.maxConcurrent,
            autoCleanEnabled: provider.autoCleanEnabled,
            autoClearDays: provider.autoClearDays,
            cacheSizeLimit: provider.cacheSizeLimit,
            statistics: provider.statistics,
            cacheUsagePercentage: provider.cacheUsagePercentage,
            isCacheOverLimit: provider.isCacheOverLimit,
            onMaxConcurrentChanged: provider.setMaxConcurrent,
            onAutoCleanEnabledChanged: provider.setAutoCleanEnabled,
            onAutoClearDaysChanged: provider.setAutoClearDays,
            onCacheSizeLimitChanged: provider.setCacheSizeLimit,
            onClearAllCache: provider.clearAllCache,
            onClearOldCache: provider.clearOldCache,
          );
        },
      ),
    );
  }
}

class CacheSettingsView extends StatelessWidget {
  const CacheSettingsView({
    super.key,
    required this.maxConcurrent,
    required this.autoCleanEnabled,
    required this.autoClearDays,
    required this.cacheSizeLimit,
    required this.statistics,
    required this.cacheUsagePercentage,
    required this.isCacheOverLimit,
    required this.onMaxConcurrentChanged,
    required this.onAutoCleanEnabledChanged,
    required this.onAutoClearDaysChanged,
    required this.onCacheSizeLimitChanged,
    required this.onClearAllCache,
    required this.onClearOldCache,
  });

  final int maxConcurrent;
  final bool autoCleanEnabled;
  final int autoClearDays;
  final int cacheSizeLimit;
  final CacheStatistics? statistics;
  final double cacheUsagePercentage;
  final bool isCacheOverLimit;
  final ValueChanged<int> onMaxConcurrentChanged;
  final ValueChanged<bool> onAutoCleanEnabledChanged;
  final ValueChanged<int> onAutoClearDaysChanged;
  final ValueChanged<int> onCacheSizeLimitChanged;
  final Future<int> Function() onClearAllCache;
  final Future<int> Function() onClearOldCache;

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Future<void> _showConcurrentDialog(BuildContext context) async {
    final result = await showDialog<int>(
      context: context,
      builder: (context) =>
          _ConcurrentSelectorDialog(currentValue: maxConcurrent),
    );

    if (result != null) {
      onMaxConcurrentChanged(result);
    }
  }

  Future<void> _showAutoClearDaysDialog(BuildContext context) async {
    final result = await showDialog<int>(
      context: context,
      builder: (context) => _DaysSelectorDialog(currentValue: autoClearDays),
    );

    if (result != null) {
      onAutoClearDaysChanged(result);
    }
  }

  Future<void> _showSizeLimitDialog(BuildContext context) async {
    final result = await showDialog<int>(
      context: context,
      builder: (context) => _SizeLimitDialog(currentValue: cacheSizeLimit),
    );

    if (result != null) {
      onCacheSizeLimitChanged(result);
    }
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认清理'),
        content: const Text('确定要清理所有缓存吗?此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: AppColorTokens.of(context).error,
            ),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final count = await onClearAllCache();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已清理 $count 个缓存文件')));
      }
    }
  }

  Future<void> _confirmClearOld(BuildContext context) async {
    final count = await onClearOldCache();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(count > 0 ? '已清理 $count 个旧缓存文件' : '没有需要清理的旧缓存')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        _buildSectionHeader(context, '下载设置'),
        ListTile(
          title: const Text('最大并发下载数'),
          subtitle: Text('当前: $maxConcurrent 个'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showConcurrentDialog(context),
        ),

        const Divider(),

        _buildSectionHeader(context, '自动清理'),
        SwitchListTile(
          title: const Text('启用自动清理'),
          subtitle: const Text('定期清理长时间未访问的缓存'),
          value: autoCleanEnabled,
          onChanged: onAutoCleanEnabledChanged,
        ),
        ListTile(
          title: const Text('自动清理天数'),
          subtitle: Text('清理 $autoClearDays 天前的缓存'),
          trailing: const Icon(Icons.chevron_right),
          enabled: autoCleanEnabled,
          onTap: autoCleanEnabled
              ? () => _showAutoClearDaysDialog(context)
              : null,
        ),

        const Divider(),

        _buildSectionHeader(context, '存储限制'),
        ListTile(
          title: const Text('缓存大小限制'),
          subtitle: Text('$cacheSizeLimit MB'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showSizeLimitDialog(context),
        ),
        if (statistics != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    const Text('当前使用'),
                    Text(
                      statistics!.formattedTotalSize,
                      style: TextStyle(
                        color: isCacheOverLimit
                            ? AppColorTokens.of(context).error
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: cacheUsagePercentage / 100,
                  color: isCacheOverLimit
                      ? AppColorTokens.of(context).error
                      : Theme.of(context).colorScheme.primary,
                ),
              ],
            ),
          ),

        const Divider(),

        _buildSectionHeader(context, '清理操作'),
        ListTile(
          leading: const Icon(Icons.delete_sweep),
          title: const Text('清理所有缓存'),
          subtitle: const Text('删除所有已下载的章节缓存'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _confirmClearAll(context),
        ),
        ListTile(
          leading: const Icon(Icons.auto_delete),
          title: const Text('清理旧缓存'),
          subtitle: Text('删除 $autoClearDays 天前的缓存'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _confirmClearOld(context),
        ),

        const Divider(),

        _buildSectionHeader(context, '高级选项'),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('缓存信息'),
          subtitle: statistics != null
              ? Text(
                  '${statistics!.fileCount} 个文件 · ${statistics!.bookCount} 本书',
                )
              : const Text('加载中...'),
        ),
      ],
    );
  }
}

/// 并发数选择对话框
class _ConcurrentSelectorDialog extends StatefulWidget {
  final int currentValue;

  const _ConcurrentSelectorDialog({required this.currentValue});

  @override
  State<_ConcurrentSelectorDialog> createState() =>
      _ConcurrentSelectorDialogState();
}

class _ConcurrentSelectorDialogState extends State<_ConcurrentSelectorDialog> {
  late int _value;

  @override
  void initState() {
    super.initState();
    _value = widget.currentValue;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('最大并发下载数'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('当前值: $_value'),
          Slider(
            value: _value.toDouble(),
            min: ChapterCacheService.minConcurrentDownloads.toDouble(),
            max: ChapterCacheService.maxConcurrentDownloads.toDouble(),
            divisions:
                ChapterCacheService.maxConcurrentDownloads -
                ChapterCacheService.minConcurrentDownloads,
            label: _value.toString(),
            onChanged: (value) => setState(() => _value = value.toInt()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _value),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

/// 天数选择对话框
class _DaysSelectorDialog extends StatefulWidget {
  final int currentValue;

  const _DaysSelectorDialog({required this.currentValue});

  @override
  State<_DaysSelectorDialog> createState() => _DaysSelectorDialogState();
}

class _DaysSelectorDialogState extends State<_DaysSelectorDialog> {
  late int _value;
  final List<int> _presets = [7, 14, 30, 60, 90];

  @override
  void initState() {
    super.initState();
    _value = widget.currentValue;
  }

  @override
  Widget build(BuildContext context) {
    return RadioGroup<int>(
      groupValue: _value,
      onChanged: (value) => setState(() => _value = value!),
      child: AlertDialog(
        title: const Text('自动清理天数'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._presets.map(
              (days) => RadioListTile<int>(title: Text('$days 天'), value: days),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _value),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}

/// 大小限制对话框
class _SizeLimitDialog extends StatefulWidget {
  final int currentValue;

  const _SizeLimitDialog({required this.currentValue});

  @override
  State<_SizeLimitDialog> createState() => _SizeLimitDialogState();
}

class _SizeLimitDialogState extends State<_SizeLimitDialog> {
  late int _value;
  final List<int> _presets = [100, 200, 500, 1000, 2000, 5000];

  @override
  void initState() {
    super.initState();
    _value = widget.currentValue;
  }

  @override
  Widget build(BuildContext context) {
    return RadioGroup<int>(
      groupValue: _value,
      onChanged: (value) => setState(() => _value = value!),
      child: AlertDialog(
        title: const Text('缓存大小限制'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._presets.map(
              (size) =>
                  RadioListTile<int>(title: Text('$size MB'), value: size),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _value),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}
