import 'package:flutter/material.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/settings/config_export_import_service.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_tile.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Configuration management page
/// Handles import, export, sharing, and reset of settings
class ConfigManagementPage extends StatefulWidget {
  const ConfigManagementPage({super.key});

  @override
  State<ConfigManagementPage> createState() => _ConfigManagementPageState();
}

class _ConfigManagementPageState extends State<ConfigManagementPage> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('配置管理')),
      body: Consumer<SettingsProvider>(
        builder: (context, settingsProvider, child) {
          return ListView(
            children: [
              SettingSection(
                title: '导出配置',
                subtitle: '将当前配置导出分享',
                children: [
                  SettingTile(
                    title: '导出到文件',
                    subtitle: '将配置保存为JSON文件',
                    leading: const SettingRowIcon(Icons.file_download),
                    onTap: () => _exportToFile(context, settingsProvider),
                  ),
                  SettingTile(
                    title: '生成二维码',
                    subtitle: '生成配置二维码供其他设备扫描',
                    leading: const SettingRowIcon(Icons.qr_code),
                    onTap: () => _showQRCode(context, settingsProvider),
                  ),
                  SettingTile(
                    title: '分享配置',
                    subtitle: '通过系统分享功能分享配置',
                    leading: const SettingRowIcon(Icons.share),
                    onTap: () => _shareConfig(context, settingsProvider),
                  ),
                  SettingTile(
                    title: '复制到剪贴板',
                    subtitle: '将配置JSON复制到剪贴板',
                    leading: const SettingRowIcon(Icons.copy),
                    onTap: () => _copyToClipboard(context, settingsProvider),
                  ),
                ],
              ),
              SettingSection(
                title: '导入配置',
                subtitle: '从文件或二维码导入配置',
                children: [
                  SettingTile(
                    title: '从文件导入',
                    subtitle: '选择JSON配置文件导入',
                    leading: const SettingRowIcon(Icons.file_upload),
                    onTap: () => _importFromFile(context, settingsProvider),
                  ),
                  SettingTile(
                    title: '扫描二维码',
                    subtitle: '扫描配置二维码导入',
                    leading: const SettingRowIcon(Icons.qr_code_scanner),
                    onTap: () => _scanQRCode(context, settingsProvider),
                  ),
                  SettingTile(
                    title: '从剪贴板导入',
                    subtitle: '从剪贴板读取配置JSON',
                    leading: const SettingRowIcon(Icons.paste),
                    onTap: () =>
                        _importFromClipboard(context, settingsProvider),
                  ),
                ],
              ),
              SettingSection(
                title: '重置配置',
                subtitle: '将配置恢复为默认值',
                children: [
                  SettingTile(
                    title: '重置所有设置',
                    subtitle: '将所有设置恢复为默认值',
                    leading: SettingRowIcon(
                      Icons.restart_alt,
                      color: colorScheme.error,
                    ),
                    onTap: () => _resetAll(context, settingsProvider),
                  ),
                  SettingTile(
                    title: '重置通用设置',
                    subtitle: '仅重置通用设置',
                    leading: SettingRowIcon(
                      Icons.settings_backup_restore,
                      color: colorScheme.error,
                    ),
                    onTap: () => _resetSection(
                      context,
                      settingsProvider,
                      'general',
                      '通用设置',
                    ),
                  ),
                  SettingTile(
                    title: '重置阅读设置',
                    subtitle: '仅重置阅读设置',
                    leading: SettingRowIcon(
                      Icons.settings_backup_restore,
                      color: colorScheme.error,
                    ),
                    onTap: () => _resetSection(
                      context,
                      settingsProvider,
                      'reading',
                      '阅读设置',
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '配置信息',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _buildInfoRow(
                          '配置版本',
                          settingsProvider.config.configVersion ?? 'N/A',
                        ),
                        const SizedBox(height: 8),
                        _buildInfoRow(
                          '最后修改',
                          settingsProvider.config.lastModified != null
                              ? _formatDateTime(
                                  settingsProvider.config.lastModified!,
                                )
                              : 'N/A',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  String _formatDateTime(DateTime dateTime) {
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  void _showExportOutcome(
    BuildContext context,
    SettingsExportOutcome outcome,
  ) {
    final message = switch (outcome) {
      SettingsExportOutcome.shared => '配置导出成功',
      SettingsExportOutcome.cancelled => '设置文件已生成，已取消分享',
      SettingsExportOutcome.shareFailed => '设置文件已生成，但分享失败或系统未返回结果',
      SettingsExportOutcome.failed => '配置导出失败，未生成设置文件',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: switch (outcome) {
          SettingsExportOutcome.shared => AppColorTokens.of(context).success,
          SettingsExportOutcome.cancelled =>
            AppColorTokens.of(context).warning,
          SettingsExportOutcome.shareFailed ||
          SettingsExportOutcome.failed => AppColorTokens.of(context).error,
        },
      ),
    );
  }

  Future<void> _exportToFile(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final outcome = await provider.exportSettings(context: context);
    if (!context.mounted) return;
    _showExportOutcome(context, outcome);
  }

  Future<void> _showQRCode(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final qrData = provider.generateQRData();
    final qrSize = (MediaQuery.sizeOf(context).shortestSide * 0.6).clamp(
      180.0,
      280.0,
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('配置二维码'),
        content: SizedBox(
          width: qrSize,
          height: qrSize,
          child: QrImageView(
            data: qrData,
            version: QrVersions.auto,
            size: qrSize,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _shareConfig(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final outcome = await provider.exportSettings(context: context);
    if (!context.mounted) return;
    _showExportOutcome(context, outcome);
  }

  Future<void> _copyToClipboard(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final configJson = provider.generateQRData();
    await Clipboard.setData(ClipboardData(text: configJson));

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('配置已复制到剪贴板'),
        backgroundColor: AppColorTokens.of(context).success,
      ),
    );
  }

  Future<void> _importFromFile(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        allowMultiple: false,
      );

      if (result == null ||
          result.files.isEmpty ||
          result.files.single.path == null) {
        return;
      }

      final file = File(result.files.single.path!);
      final fileText = await file.readAsString();
      if (!context.mounted) return;

      final success = await provider.importConfig(fileText);
      if (!context.mounted) return;

      final failureText = provider.lastSaveMayHaveChanged
          ? '配置导入失败，部分设置可能已变更，请重启应用后检查'
          : provider.error == 'Invalid configuration format'
          ? '配置格式错误'
          : '配置导入失败，当前设置未变更';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? '配置导入成功' : failureText),
          backgroundColor: success
              ? AppColorTokens.of(context).success
              : AppColorTokens.of(context).error,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('导入失败: $e'),
          backgroundColor: AppColorTokens.of(context).error,
        ),
      );
    }
  }

  Future<void> _scanQRCode(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final data = await context.pushToConfigQrScanner();
    if (data == null || !context.mounted) return;

    final success = await provider.importFromQR(data);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(success ? '配置导入成功' : '配置导入失败'),
        backgroundColor: success
            ? AppColorTokens.of(context).success
            : AppColorTokens.of(context).error,
      ),
    );
  }

  Future<void> _importFromClipboard(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData == null || clipboardData.text == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('剪贴板为空'),
          backgroundColor: AppColorTokens.of(context).warning,
        ),
      );
      return;
    }

    final success = await provider.importConfig(clipboardData.text!);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(success ? '配置导入成功' : '配置格式错误'),
        backgroundColor: success
            ? AppColorTokens.of(context).success
            : AppColorTokens.of(context).error,
      ),
    );
  }

  Future<void> _resetAll(
    BuildContext context,
    SettingsProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重置所有设置'),
        content: const Text('确定要将所有设置恢复为默认值吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('重置'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final success = await provider.resetAll();
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? '所有设置已重置' : '重置失败'),
          backgroundColor: success
              ? AppColorTokens.of(context).success
              : AppColorTokens.of(context).error,
        ),
      );
    }
  }

  Future<void> _resetSection(
    BuildContext context,
    SettingsProvider provider,
    String section,
    String sectionName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('重置$sectionName'),
        content: Text('确定要将$sectionName恢复为默认值吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('重置'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final success = await provider.resetSection(section);
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? '$sectionName已重置' : '重置失败'),
          backgroundColor: success
              ? AppColorTokens.of(context).success
              : AppColorTokens.of(context).error,
        ),
      );
    }
  }
}
