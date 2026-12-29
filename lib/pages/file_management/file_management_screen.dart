import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/services/cache/cache_optimizer.dart';
import 'package:legado_ios/services/file/backup_recovery_service.dart';
import 'package:legado_ios/services/file/storage_manager.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

class FileManagementScreen extends StatefulWidget {
  const FileManagementScreen({super.key});

  @override
  State<FileManagementScreen> createState() => _FileManagementScreenState();
}

class _FileManagementScreenState extends State<FileManagementScreen> {
  final _storage = StorageManager();
  final _backups = BackupRecoveryService();
  StorageUsage? _usage;
  bool _loading = true;
  String? _operation;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_loading) setState(() => _loading = true);
    final usage = await _storage.getStorageUsage();
    await _backups.historyLoaded;
    if (!mounted) return;
    setState(() {
      _usage = usage;
      _loading = false;
    });
  }

  Future<void> _open(String path) async {
    await context.push<void>(path);
    if (mounted) await _load();
  }

  Future<void> _run(String action, Future<bool> Function() operation) async {
    if (_operation != null) return;
    setState(() => _operation = action);
    var success = false;
    try {
      success = await operation();
    } catch (_) {
      success = false;
    } finally {
      if (mounted) {
        setState(() => _operation = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(success ? '$action完成' : '$action失败，请重试')),
        );
        await _load();
      }
    }
  }

  Future<void> _manageBackup(BackupItem item) async {
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (dialog) => CupertinoActionSheet(
        title: Text(DateFormat('yyyy-MM-dd HH:mm:ss').format(item.createTime)),
        message: Text(item.name),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(dialog, '恢复'),
            child: const Text('恢复'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(dialog, '删除'),
            child: const Text('删除'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
      ),
    );
    if (action == null || !mounted) return;

    final restore = action == '恢复';
    if (!restore &&
        _backups.backupHistory.any(
          (entry) => entry.metadata['baseBackup'] == item.id,
        )) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('仍有增量备份依赖此副本，暂不能删除')));
      return;
    }
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '$action文件备份？',
      content: restore
          ? '将从「${item.name}」补回缺失的书籍和书源文件，已有文件会保留。'
          : '删除「${item.name}」后无法恢复。',
      confirmText: action,
      isDangerous: true,
    );
    if (confirmed && mounted) {
      await _run(
        '$action文件备份',
        () => restore
            ? _backups.restoreBackup(item.id)
            : _backups.deleteBackup(item.id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    final history = _backups.backupHistory.toList()
      ..sort((a, b) => b.createTime.compareTo(a.createTime));
    final busy = _operation != null;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            settingsNavigationBar(
              context,
              '文件管理',
              trailing: _loading || busy
                  ? const CupertinoActivityIndicator()
                  : CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: _load,
                      child: const Icon(
                        CupertinoIcons.refresh,
                        semanticLabel: '刷新文件信息',
                      ),
                    ),
            ),
            SettingsContentSliver(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  if (busy)
                    Semantics(liveRegion: true, child: Text('正在$_operation…')),
                  if (usage != null) ...[
                    _StorageBreakdown(usage: usage),
                    const SizedBox(height: 16),
                  ],
                  SettingSection(
                    title: '存储管理',
                    children: [
                      SettingActionTile(
                        leading: const SettingRowIcon(CupertinoIcons.tray_2),
                        title: '存储与缓存',
                        subtitle: '查看下载任务，管理和清理章节缓存',
                        onTap: busy
                            ? null
                            : () => _open(AppRouter.settingsStorage),
                      ),
                      SettingActionTile(
                        leading: const SettingRowIcon(CupertinoIcons.folder),
                        title: '优化存储',
                        subtitle: '整理缓存并清理空目录',
                        showChevron: false,
                        onTap: busy
                            ? null
                            : () => _run('优化存储', () async {
                                final optimized = await _storage
                                    .optimizeStorage();
                                if (optimized) {
                                  await CacheOptimizer().optimize();
                                }
                                return optimized;
                              }),
                      ),
                      if (usage?.needsCleanup ?? false)
                        SettingActionTile(
                          leading: const SettingRowIcon(CupertinoIcons.clear),
                          title: '清理存储空间',
                          showChevron: false,
                          onTap: busy
                              ? null
                              : () async {
                                  final confirmed =
                                      await SettingConfirmDialog.show(
                                        context,
                                        title: '清理存储空间？',
                                        content: '将按存储策略清理过期缓存、临时文件和旧访问记录。',
                                        confirmText: '清理',
                                        isDangerous: true,
                                      );
                                  if (confirmed && mounted) {
                                    await _run(
                                      '清理存储空间',
                                      () => _storage.performCleanup(),
                                    );
                                  }
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SettingSection(
                    title: '书库迁移',
                    children: [
                      SettingActionTile(
                        title: '备份与恢复',
                        subtitle: '导出或导入包含书库和设置的 .legado 文件',
                        leading: const SettingRowIcon(
                          CupertinoIcons.tray_arrow_down,
                        ),
                        onTap: busy
                            ? null
                            : () => _open(AppRouter.settingsBackup),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SettingSection(
                    title: '本机文件备份',
                    subtitle: '仅备份本机的书籍和书源文件。恢复时只补回缺失的文件。',
                    children: [
                      SettingActionTile(
                        title: '创建完整备份',
                        leading: const SettingRowIcon(
                          CupertinoIcons.archivebox,
                        ),
                        showChevron: false,
                        onTap: _loading || busy
                            ? null
                            : () => _run(
                                '完整备份',
                                () async =>
                                    await _backups.createFullBackup() != null,
                              ),
                      ),
                      if (history.any((item) => item.type == BackupType.full))
                        SettingActionTile(
                          title: '创建增量备份',
                          leading: const SettingRowIcon(
                            CupertinoIcons.plus_square,
                          ),
                          showChevron: false,
                          onTap: _loading || busy
                              ? null
                              : () => _run(
                                  '增量备份',
                                  () async =>
                                      await _backups
                                          .createIncrementalBackup() !=
                                      null,
                                ),
                        ),
                    ],
                  ),
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    SettingSection(
                      title: '文件备份记录',
                      children: [
                        for (final item in history)
                          SettingActionTile(
                            title: switch (item.type) {
                              BackupType.full => '完整备份',
                              BackupType.incremental => '增量备份',
                              BackupType.differential => '差异备份',
                            },
                            subtitle:
                                '${DateFormat('yyyy-MM-dd HH:mm').format(item.createTime)} · ${item.formattedSize}',
                            leading: const SettingRowIcon(CupertinoIcons.doc),
                            onTap: busy ? null : () => _manageBackup(item),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StorageBreakdown extends StatelessWidget {
  const _StorageBreakdown({required this.usage});
  final StorageUsage usage;

  @override
  Widget build(BuildContext context) {
    final groups = [
      ('书籍文件', CupertinoIcons.book, usage.booksBytes),
      ('文件缓存', CupertinoIcons.tray, usage.cacheBytes),
      ('文件备份', CupertinoIcons.archivebox, usage.backupBytes),
      ('其他文件', CupertinoIcons.doc, usage.otherBytes < 0 ? 0 : usage.otherBytes),
    ];
    // 占比只使用应用目录的实测大小，设备总容量不是分母。
    final total = groups.fold<int>(0, (sum, item) => sum + item.$3);
    return SettingSection(
      title: '本地文件 · ${usage.formatBytes(total)}',
      subtitle: '仅统计本机文件目录。离线章节用量请查看「存储与缓存」。',
      children: [
        if (total == 0)
          const IOSListTile(
            title: '暂无本地文件',
            leading: SettingRowIcon(CupertinoIcons.folder),
          ),
        for (final (label, icon, bytes) in groups)
          if (bytes > 0)
            IOSListTile(
              title: label,
              leading: SettingRowIcon(icon),
              trailing: Text(usage.formatBytes(bytes)),
            ),
      ],
    );
  }
}
