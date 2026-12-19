import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:file_picker/file_picker.dart';

import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/backup/transfer_archive.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 备份设置页面
/// iOS 原生风格设计
class BackupSettingsPage extends StatefulWidget {
  const BackupSettingsPage({super.key});

  @override
  State<BackupSettingsPage> createState() => _BackupSettingsPageState();
}

class _BackupSettingsPageState extends State<BackupSettingsPage> {
  final BackupService _backupService = BackupService();
  late final ConfigRepository _configRepo;

  bool _isLoading = false;
  String? _statusMessage;
  List<Map<String, dynamic>> _backupFiles = [];

  // 自动备份设置
  bool _autoBackupEnabled = false;
  int _autoBackupInterval = 24; // 小时
  int _maxBackupCount = 5;

  @override
  void initState() {
    super.initState();
    _initConfigRepo();
  }

  Future<void> _initConfigRepo() async {
    final dbService = context.read<DatabaseService>();
    _configRepo = ConfigRepository(databaseService: dbService);
    await _loadSettings();
    await _loadBackupFiles();
  }

  Future<void> _loadSettings() async {
    try {
      final autoBackup = await _configRepo.isAutoBackupEnabled();
      final interval = await _configRepo.getIntOrDefault(
        'auto_backup_interval',
        24,
      );
      final maxCount = await _configRepo.getIntOrDefault('max_backup_count', 5);
      if (!mounted) return;

      setState(() {
        _autoBackupEnabled = autoBackup;
        _autoBackupInterval = interval;
        _maxBackupCount = maxCount;
      });
    } catch (e) {
      AppLogger.instance.error('加载备份设置失败', e);
    }
  }

  Future<void> _saveAutoBackupEnabled(bool enabled) async {
    try {
      await _configRepo.setAutoBackup(enabled);
      if (!mounted) return;
      setState(() {
        _autoBackupEnabled = enabled;
      });
    } catch (e) {
      AppLogger.instance.error('保存自动备份设置失败', e);
    }
  }

  Future<void> _saveAutoBackupInterval(int hours) async {
    try {
      await _configRepo.setInt('auto_backup_interval', hours);
      if (!mounted) return;
      setState(() {
        _autoBackupInterval = hours;
      });
    } catch (e) {
      AppLogger.instance.error('保存备份间隔设置失败', e);
    }
  }

  Future<void> _saveMaxBackupCount(int count) async {
    try {
      await _configRepo.setInt('max_backup_count', count);
      if (!mounted) return;
      setState(() {
        _maxBackupCount = count;
      });
    } catch (e) {
      AppLogger.instance.error('保存备份数量设置失败', e);
    }
  }

  Future<void> _loadBackupFiles() async {
    try {
      final backupDir = await _backupService.backupDirectory();
      final transferDir = p.join(
        (await getApplicationDocumentsDirectory()).path,
        'backups',
      );
      final files = await _backupService.getBackupFiles(backupDir);
      if (!p.equals(backupDir, transferDir)) {
        files.addAll(
          (await _backupService.getBackupFiles(transferDir)).where(
            (file) => file.path.endsWith('.${TransferArchive.extension}'),
          ),
        );
      }
      final backupInfos = <Map<String, dynamic>>[];

      for (final file in files) {
        try {
          final info = await _backupService.getBackupInfo(file.path);
          backupInfos.add(info);
        } catch (e) {
          AppLogger.instance.error('加载备份信息失败: ${file.path}', e);
        }
      }
      if (!mounted) return;

      setState(() {
        _backupFiles = backupInfos;
      });
    } catch (e) {
      AppLogger.instance.error('加载备份文件列表失败', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BackupSettingsView(
      isLoading: _isLoading,
      statusMessage: _statusMessage,
      backupFiles: _backupFiles,
      autoBackupEnabled: _autoBackupEnabled,
      autoBackupInterval: _autoBackupInterval,
      maxBackupCount: _maxBackupCount,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        }
      },
      onRefresh: _loadBackupFiles,
      onCreateBackup: _createBackup,
      onCreateTransfer: _createTransfer,
      onRestoreFromFile: _restoreFromFile,
      onExportData: _exportData,
      onImportData: _importData,
      onAutoBackupEnabledChanged: _saveAutoBackupEnabled,
      onAutoBackupIntervalChanged: _saveAutoBackupInterval,
      onMaxBackupCountChanged: _saveMaxBackupCount,
      onRestoreBackup: (backup) {
        _restoreBackup(backup);
      },
      onShareBackup: (backup) {
        _shareBackup(backup);
      },
      onDeleteBackup: (backup) {
        _deleteBackup(backup);
      },
      onCleanOldBackups: _cleanOldBackups,
    );
  }

  // ============ 操作方法 ============

  Future<void> _createBackup() async {
    setState(() {
      _isLoading = true;
      _statusMessage = '正在创建备份...';
    });

    try {
      final backupDir = await _backupService.backupDirectory();
      final backupPath = await _backupService.createAutoBackup(backupDir);
      if (!mounted) return;

      setState(() {
        _statusMessage = '备份创建成功';
      });

      await _loadBackupFiles();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('备份已保存: ${backupPath.split('/').last}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = '备份失败: $e';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _createTransfer() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _statusMessage = '正在创建换机归档…';
    });
    try {
      final dir = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final name = 'legado_transfer_$stamp.${TransferArchive.extension}';
      await _backupService.transferArchive.create(
        p.join(dir.path, 'backups', name),
      );
      if (mounted) {
        setState(
          () => _statusMessage = '换机归档已保存：在「文件」App 的 Legado/backups 中找到 $name',
        );
      }
      await _loadBackupFiles();
    } catch (e) {
      if (mounted) {
        setState(
          () => _statusMessage = e is FormatException ? e.message : '创建换机归档失败',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _restoreFromFile() =>
      _pickBackup([TransferArchive.extension, 'db', 'json']);

  Future<void> _pickBackup(List<String> extensions) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: extensions.contains(TransferArchive.extension)
            ? FileType.any
            : FileType.custom,
        allowedExtensions: extensions.contains(TransferArchive.extension)
            ? null
            : extensions,
      );
      final path = result?.files.single.path;
      if (path != null &&
          !extensions.contains(
            p.extension(path).toLowerCase().replaceFirst('.', ''),
          )) {
        if (mounted) setState(() => _statusMessage = '请选择支持的备份文件');
        return;
      }
      if (!mounted || path == null) return;
      await _confirmRestore(path);
    } catch (e) {
      if (mounted) setState(() => _statusMessage = '无法打开备份文件：$e');
    }
  }

  Future<void> _exportData() async {
    setState(() {
      _isLoading = true;
      _statusMessage = '正在导出数据...';
    });

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final exportPath = '${appDir.path}/exports/legado_export_$timestamp.json';

      await _backupService.exportToJsonFile(exportPath);
      if (!mounted) return;
      final outcome = await ShareHelper.shareFileOutcome(
        exportPath,
        context: context,
        subject: 'Legado 数据导出',
        reportFailure: false,
      );
      if (!mounted) return;

      setState(() {
        _statusMessage = switch (outcome) {
          ShareOutcome.success => '导出成功',
          ShareOutcome.dismissed => '导出文件已生成，已取消分享',
          ShareOutcome.failed => '导出文件已生成，但分享失败',
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = '导出失败: $e';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _importData() => _pickBackup(['json']);

  Future<void> _restoreBackup(Map<String, dynamic> backup) =>
      _confirmRestore(backup['path'] as String);

  Future<void> _confirmRestore(String path) async {
    if (_isLoading) return;
    final json = path.endsWith('.json');
    final transfer = path.toLowerCase().endsWith(
      '.${TransferArchive.extension}',
    );
    final action = json ? '导入' : '恢复';
    setState(() {
      _isLoading = true;
      _statusMessage = '正在检查备份…';
    });
    PreparedTransferArchive? prepared;
    try {
      if (transfer) {
        prepared = await _backupService.transferArchive.prepare(path);
      }
      final valid = transfer || await _backupService.validateBackupFile(path);
      if (!mounted) return;
      if (!valid) {
        setState(() => _statusMessage = '备份文件损坏或版本不兼容，当前数据未变更');
        return;
      }
      setState(() => _statusMessage = null);
      final preview = prepared;
      final bool confirmed;
      if (preview != null) {
        confirmed = await showTransferRestoreConfirmation(
          context,
          books: preview.books,
          originals: preview.originals,
          covers: preview.covers,
          bytes: preview.bytes,
          missingSourceCount: preview.missingSourceCount,
          booksWithMissingSources: preview.booksWithMissingSources,
        );
      } else {
        confirmed = await SettingConfirmDialog.show(
          context,
          title: '确认$action',
          content: json
              ? 'JSON 数据将与现有记录合并，同名记录可能被覆盖。导入前将自动备份当前数据库。'
              : '将用快照替换当前数据库，不会恢复本地书籍文件。恢复前将自动备份当前数据库。',
          confirmText: action,
          isDangerous: true,
        );
      }
      if (!confirmed || !mounted) return;
      setState(() => _statusMessage = '正在$action…');
      final books = context.read<BookshelfProvider?>();
      final groups = context.read<BookGroupProvider?>();
      final dir = await _backupService.backupDirectory();
      await _backupService.createAutoBackup(dir);
      if (preview != null) {
        await preview.restore();
      } else if (json) {
        await _backupService.importFromJsonFile(path);
      } else {
        await _backupService.restoreDatabase(path);
      }
      await groups?.loadGroups();
      await books?.loadBooks();
      if (!mounted) return;
      await _loadSettings();
      if (mounted) setState(() => _statusMessage = '$action成功');
    } catch (e) {
      if (mounted) {
        setState(
          () => _statusMessage = transfer
              ? (e is FormatException ? e.message : '无法恢复换机归档')
              : '$action失败：$e',
        );
      }
    } finally {
      try {
        await prepared?.dispose();
      } catch (_) {
        AppLogger.instance.warning('无法清理换机归档预览');
      }
      if (mounted) await _loadBackupFiles();
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _deleteBackup(Map<String, dynamic> backup) async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '删除备份',
      content: '确定要删除备份 "${backup['name']}" 吗？',
      confirmText: '删除',
      isDangerous: true,
    );

    if (confirmed) {
      try {
        await _backupService.deleteBackupFile(backup['path'] as String);
        await _loadBackupFiles();

        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('备份已删除')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('删除失败: $e')));
        }
      }
    }
  }

  Future<void> _shareBackup(Map<String, dynamic> backup) async {
    try {
      if (!mounted) return;
      await ShareHelper.shareFile(
        backup['path'] as String,
        context: context,
        subject: 'Legado 备份文件',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('分享失败: $e')));
      }
    }
  }

  Future<void> _cleanOldBackups() async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '清理旧备份',
      content: '将保留最近 $_maxBackupCount 个 DB / JSON 备份，删除其余旧备份；换机归档不受影响。',
      confirmText: '清理',
    );

    if (confirmed) {
      try {
        final backupDir = await _backupService.backupDirectory();
        final count = await _backupService.cleanOldBackups(
          backupDir,
          keepCount: _maxBackupCount,
        );

        await _loadBackupFiles();

        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('已清理 $count 个旧备份')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('清理失败: $e')));
        }
      }
    }
  }
}

@visibleForTesting
class BackupSettingsView extends StatelessWidget {
  const BackupSettingsView({
    super.key,
    required this.isLoading,
    required this.statusMessage,
    required this.backupFiles,
    required this.autoBackupEnabled,
    required this.autoBackupInterval,
    required this.maxBackupCount,
    required this.onRefresh,
    required this.onCreateBackup,
    required this.onRestoreFromFile,
    required this.onExportData,
    required this.onImportData,
    required this.onAutoBackupEnabledChanged,
    required this.onAutoBackupIntervalChanged,
    required this.onMaxBackupCountChanged,
    required this.onRestoreBackup,
    required this.onShareBackup,
    required this.onDeleteBackup,
    required this.onCleanOldBackups,
    this.onBack,
    this.onCreateTransfer,
  });

  final bool isLoading;
  final String? statusMessage;
  final List<Map<String, dynamic>> backupFiles;
  final bool autoBackupEnabled;
  final int autoBackupInterval;
  final int maxBackupCount;
  final VoidCallback? onBack;
  final VoidCallback onRefresh;
  final VoidCallback onCreateBackup;
  final VoidCallback? onCreateTransfer;
  final VoidCallback onRestoreFromFile;
  final VoidCallback onExportData;
  final VoidCallback onImportData;
  final ValueChanged<bool> onAutoBackupEnabledChanged;
  final ValueChanged<int> onAutoBackupIntervalChanged;
  final ValueChanged<int> onMaxBackupCountChanged;
  final ValueChanged<Map<String, dynamic>> onRestoreBackup;
  final ValueChanged<Map<String, dynamic>> onShareBackup;
  final ValueChanged<Map<String, dynamic>> onDeleteBackup;
  final VoidCallback onCleanOldBackups;

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('备份与恢复'),
            backgroundColor: backgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: onBack,
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: onRefresh,
              child: const Icon(CupertinoIcons.refresh, semanticLabel: '刷新备份'),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: 16),
                if (statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: IOSCard(
                      margin: EdgeInsets.zero,
                      child: Row(
                        children: [
                          if (isLoading)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CupertinoActivityIndicator(),
                            )
                          else
                            Icon(
                              CupertinoIcons.info_circle,
                              color: tokens.primary,
                            ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(statusMessage!)),
                        ],
                      ),
                    ),
                  ),
                if (statusMessage != null) const SizedBox(height: 16),
                SettingSection(
                  title: '快捷操作',
                  children: [
                    if (onCreateTransfer != null)
                      SettingActionTile(
                        title: '创建换机归档',
                        subtitle: '包含原书、封面和阅读记录，仅保存到本机文件',
                        leading: const SettingRowIcon(
                          CupertinoIcons.archivebox,
                        ),
                        onTap: isLoading ? null : onCreateTransfer,
                      ),
                    SettingActionTile(
                      title: '立即备份',
                      subtitle: '创建数据库快照，不含本地书籍文件',
                      leading: const SettingRowIcon(
                        CupertinoIcons.arrow_up_doc,
                      ),
                      onTap: isLoading ? null : onCreateBackup,
                    ),
                    SettingActionTile(
                      title: '从文件恢复',
                      subtitle: '预览换机归档，或恢复旧版 DB / JSON 备份',
                      leading: SettingRowIcon(
                        CupertinoIcons.arrow_down_doc,
                        color: tokens.warning,
                      ),
                      onTap: isLoading ? null : onRestoreFromFile,
                    ),
                    SettingActionTile(
                      title: '导出数据',
                      subtitle: '分享书架、分组、来源与配置（JSON）',
                      leading: const SettingRowIcon(CupertinoIcons.share),
                      onTap: isLoading ? null : onExportData,
                    ),
                    SettingActionTile(
                      title: '导入数据',
                      subtitle: '从JSON文件导入数据',
                      leading: const SettingRowIcon(
                        CupertinoIcons.tray_arrow_down,
                      ),
                      onTap: isLoading ? null : onImportData,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                SettingSection(
                  title: '自动备份',
                  children: [
                    SettingSwitch(
                      title: '启用自动备份',
                      subtitle: '应用切换前后台时检查备份间隔',
                      leading: const SettingRowIcon(CupertinoIcons.clock),
                      value: autoBackupEnabled,
                      onChanged: onAutoBackupEnabledChanged,
                    ),
                    if (autoBackupEnabled) ...[
                      SettingDropdown<int>(
                        title: '备份间隔',
                        subtitle: '每 $autoBackupInterval 小时',
                        leading: const SettingRowIcon(CupertinoIcons.timer),
                        value: autoBackupInterval,
                        items: const [
                          DropdownMenuItem(value: 6, child: Text('6 小时')),
                          DropdownMenuItem(value: 12, child: Text('12 小时')),
                          DropdownMenuItem(value: 24, child: Text('24 小时')),
                          DropdownMenuItem(value: 48, child: Text('48 小时')),
                          DropdownMenuItem(value: 72, child: Text('72 小时')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            onAutoBackupIntervalChanged(value);
                          }
                        },
                      ),
                      SettingDropdown<int>(
                        title: '保留备份数量',
                        subtitle: '最多保留 $maxBackupCount 个备份',
                        leading: const SettingRowIcon(CupertinoIcons.tray_2),
                        value: maxBackupCount,
                        items: const [
                          DropdownMenuItem(value: 3, child: Text('3 个')),
                          DropdownMenuItem(value: 5, child: Text('5 个')),
                          DropdownMenuItem(value: 10, child: Text('10 个')),
                          DropdownMenuItem(value: 20, child: Text('20 个')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            onMaxBackupCountChanged(value);
                          }
                        },
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 24),
                SettingSection(
                  title: '本地备份 (${backupFiles.length})',
                  children: [
                    if (backupFiles.isEmpty)
                      IOSListTile(
                        leading: const SettingRowIcon(CupertinoIcons.folder),
                        title: '暂无备份文件',
                        showChevron: false,
                      )
                    else
                      ...backupFiles.map((backup) {
                        final type = backup['type'] as String?;
                        final isJson = type == 'json';
                        return SettingActionTile(
                          title: backup['name'] as String? ?? '未知备份',
                          subtitle:
                              '${backup['size_mb'] ?? '?'} MB · ${_formatBackupDate(backup['modified'] as int?)}',
                          leading: SettingRowIcon(
                            isJson
                                ? CupertinoIcons.doc_text
                                : CupertinoIcons.tray,
                          ),
                          onTap: isLoading
                              ? null
                              : () => _showBackupOptions(context, backup),
                        );
                      }),
                    if (backupFiles.length > 1)
                      SettingActionTile(
                        title: '清理旧备份',
                        subtitle: '保留最新的 $maxBackupCount 个备份',
                        leading: SettingRowIcon(
                          CupertinoIcons.trash,
                          color: tokens.error,
                        ),
                        onTap: isLoading ? null : onCleanOldBackups,
                      ),
                  ],
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showBackupOptions(BuildContext context, Map<String, dynamic> backup) {
    showIOSActionSheet(
      context: context,
      title: backup['name'] as String? ?? '备份操作',
      actions: [
        IOSActionSheetAction(
          label: '恢复此备份',
          value: 'restore',
          icon: CupertinoIcons.arrow_counterclockwise,
        ),
        if (backup['type'] != 'transfer')
          IOSActionSheetAction(
            label: '分享备份文件',
            value: 'share',
            icon: CupertinoIcons.share,
          ),
        IOSActionSheetAction(
          label: '删除此备份',
          value: 'delete',
          icon: CupertinoIcons.delete,
          isDestructive: true,
        ),
      ],
    ).then((value) {
      if (value == 'restore') {
        onRestoreBackup(backup);
      } else if (value == 'share') {
        onShareBackup(backup);
      } else if (value == 'delete') {
        onDeleteBackup(backup);
      }
    });
  }
}

@visibleForTesting
Future<bool> showTransferRestoreConfirmation(
  BuildContext context, {
  required int books,
  required int originals,
  required int covers,
  required int bytes,
  required int missingSourceCount,
  required int booksWithMissingSources,
}) {
  final sourceWarning = missingSourceCount == 0
      ? ''
      : '\n\n本机缺少 $missingSourceCount 个书源，可能影响 $booksWithMissingSources 本在线书籍阅读。'
            '归档不包含书源规则或登录凭据。请前往「我的 → 书源管理 → … → 导入/导出」导入原书源，必要时重新登录。';
  return SettingConfirmDialog.show(
    context,
    title: '换机归档预览',
    content:
        '$books 本书 · $originals 份原书 · $covers 张封面\n'
        '${(bytes / 1048576).toStringAsFixed(2)} MB\n\n'
        '将替换本机书库记录（包括目录、进度、书签和批注），保留本机配置、来源及已有原书文件。'
        '同名文件不会被覆盖，恢复前会自动创建数据库快照。$sourceWarning',
    confirmText: '恢复书库',
    isDangerous: true,
  );
}

String _formatBackupDate(int? timestamp) {
  if (timestamp == null) return '未知时间';
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
      '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}
