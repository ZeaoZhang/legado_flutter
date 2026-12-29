import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/pages/book/cache/widgets/cache_cleanup_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/services/cache/cache_management_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 缓存设置页面
class CacheSettingsPage extends StatelessWidget {
  const CacheSettingsPage({super.key, this.showCacheManager = false});

  /// 从缓存管理进入时，不再提供返回同一列表的新路由。
  final bool showCacheManager;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Consumer<CacheProvider>(
        builder: (context, provider, child) {
          return CacheSettingsView(
            maxConcurrent: provider.maxConcurrent,
            error: provider.error,
            onRetry: provider.refresh,
            onManageCache: showCacheManager ? context.goToCacheList : null,
            readError: () => provider.error,
            autoCleanEnabled: provider.autoCleanEnabled,
            autoClearDays: provider.autoClearDays,
            cacheSizeLimit: provider.cacheSizeLimit,
            statistics: provider.statistics,
            cacheUsagePercentage: provider.cacheUsagePercentage,
            isCacheOverLimit: provider.isCacheOverLimit,
            onMaxConcurrentChanged: (value) => saveSetting(
              context,
              provider.setMaxConcurrent(value),
              label: '缓存设置',
            ),
            onAutoCleanEnabledChanged: (value) => saveSetting(
              context,
              provider.setAutoCleanEnabled(value),
              label: '缓存设置',
            ),
            onAutoClearDaysChanged: (value) => saveSetting(
              context,
              provider.setAutoClearDays(value),
              label: '缓存设置',
            ),
            onCacheSizeLimitChanged: (value) => saveSetting(
              context,
              provider.setCacheSizeLimit(value),
              label: '缓存设置',
            ),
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
    this.error,
    this.onRetry,
    this.onManageCache,
    this.readError,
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
  final String? error;
  final VoidCallback? onRetry;
  final VoidCallback? onManageCache;
  final String? Function()? readError;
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
  final Future<int> Function(int days) onClearOldCache;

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

  @override
  Widget build(BuildContext context) {
    final stats = statistics;
    final scheme = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        settingsNavigationBar(context, '存储与缓存'),
        SettingsContentSliver(
          child: Column(
            children: [
              const SizedBox(height: 16),
              SettingSection(
                title: '离线缓存',
                children: [
                  if (error != null)
                    SettingActionTile(
                      title: '重新加载缓存信息',
                      subtitle: error,
                      leading: SettingRowIcon(
                        CupertinoIcons.refresh,
                        color: scheme.error,
                      ),
                      showChevron: false,
                      onTap: onRetry,
                    ),
                  if (stats != null) ...[
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.folder),
                      title: '已用空间',
                      subtitle:
                          '共 ${stats.bookCount} 本书 · ${stats.fileCount} 个文件',
                      trailing: Text(
                        stats.formattedTotalSize,
                        style: TextStyle(
                          color: isCacheOverLimit
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 40,
                        bottom: 8,
                      ),
                      child: LinearProgressIndicator(
                        semanticsLabel: '缓存空间使用比例',
                        value: cacheUsagePercentage / 100,
                        color: isCacheOverLimit ? scheme.error : scheme.primary,
                      ),
                    ),
                  ] else if (error == null)
                    const IOSListTile(
                      leading: CupertinoActivityIndicator(),
                      title: '正在计算缓存大小…',
                    ),
                  if (onManageCache != null)
                    SettingActionTile(
                      title: '缓存管理',
                      subtitle: '查看已下载的书籍和缓存任务',
                      leading: const SettingRowIcon(CupertinoIcons.tray_2),
                      onTap: onManageCache,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SettingSection(
                title: '下载设置',
                children: [
                  IOSListTile(
                    title: '最大并发下载数',
                    leading: const SettingRowIcon(
                      CupertinoIcons.arrow_down_circle,
                    ),
                    trailing: Text('$maxConcurrent 个'),
                    onTap: () => _showConcurrentDialog(context),
                  ),
                  IOSListTile(
                    title: '缓存大小提醒',
                    leading: const SettingRowIcon(CupertinoIcons.bell),
                    trailing: Text('$cacheSizeLimit MB'),
                    onTap: () => _showSizeLimitDialog(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SettingSection(
                title: '缓存清理',
                children: [
                  SettingSwitch(
                    title: '自动清理旧缓存',
                    subtitle: '启动时删除超过 $autoClearDays 天未访问的章节缓存',
                    leading: const SettingRowIcon(CupertinoIcons.timer),
                    value: autoCleanEnabled,
                    onChanged: onAutoCleanEnabledChanged,
                  ),
                  IOSListTile(
                    title: '旧缓存保留天数',
                    leading: const SettingRowIcon(CupertinoIcons.calendar),
                    trailing: Text('$autoClearDays 天'),
                    onTap: () => _showAutoClearDaysDialog(context),
                  ),
                  SettingActionTile(
                    title: '清理旧缓存',
                    subtitle: '删除 $autoClearDays 天前的章节缓存',
                    leading: const SettingRowIcon(CupertinoIcons.clock),
                    showChevron: false,
                    onTap: () => confirmCacheCleanup(
                      context,
                      clear: () => onClearOldCache(autoClearDays),
                      readError: readError,
                      olderThanDays: autoClearDays,
                    ),
                  ),
                  IOSListTile(
                    title: '清理所有缓存',
                    titleColor: scheme.error,
                    leading: SettingRowIcon(
                      CupertinoIcons.trash,
                      color: scheme.error,
                    ),
                    showChevron: false,
                    onTap: () => confirmCacheCleanup(
                      context,
                      clear: onClearAllCache,
                      readError: readError,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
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
        title: const Text('旧缓存保留天数'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...CacheManagementService.retentionDays.map(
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
        title: const Text('缓存大小提醒'),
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
