import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/services/settings/config_export_import_service.dart';
import 'package:legado_ios/services/subscription/subscription_auto_update_service.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

class SettingsExportImportPage extends StatefulWidget {
  const SettingsExportImportPage({super.key});

  @override
  State<SettingsExportImportPage> createState() =>
      _SettingsExportImportPageState();
}

class _SettingsExportImportPageState extends State<SettingsExportImportPage> {
  bool _isExporting = false;
  bool _isImporting = false;
  String? _statusMessage;

  void _showStatus(String message) {
    if (!mounted) return;
    setState(() => _statusMessage = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('导出/导入设置'),
            backgroundColor: backgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: 16),
                SettingSection(
                  title: '设置文件',
                  children: [
                    SettingActionTile(
                      title: '导出设置',
                      subtitle: '将应用偏好设置导出为 JSON 文件',
                      leading: _isExporting
                          ? const SizedBox(
                              width: 30,
                              height: 30,
                              child: CupertinoActivityIndicator(),
                            )
                          : const SettingRowIcon(
                              CupertinoIcons.square_arrow_up,
                            ),
                      onTap: _isExporting ? null : _exportSettings,
                    ),
                    SettingActionTile(
                      title: '导入设置',
                      subtitle: '从设置文件恢复其中包含的设置项',
                      leading: _isImporting
                          ? const SizedBox(
                              width: 30,
                              height: 30,
                              child: CupertinoActivityIndicator(),
                            )
                          : const SettingRowIcon(
                              CupertinoIcons.tray_arrow_down,
                            ),
                      onTap: _isImporting ? null : _importSettings,
                    ),
                  ],
                ),
                if (_statusMessage != null) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _statusMessage!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SettingSection(
                  title: '说明',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.info_circle),
                      title: '导出内容',
                      subtitle:
                          '设置文件包含通用、阅读、界面、备份、网络、缓存、性能、隐私和 Web 服务偏好；'
                          '不包含主题配色与自定义主题、书籍数据、阅读进度、购买记录、书源或 RSS 规则。',
                      showChevron: false,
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

  Future<void> _exportSettings() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final settingsProvider = context.read<SettingsProvider>();
      final outcome = await settingsProvider.exportSettings(context: context);
      if (!mounted) return;
      switch (outcome) {
        case SettingsExportOutcome.shared:
          _showStatus('设置已导出并分享');
          break;
        case SettingsExportOutcome.cancelled:
          _showStatus('设置文件已生成，已取消分享');
          break;
        case SettingsExportOutcome.shareFailed:
          _showStatus('设置文件已生成，但分享失败或系统未返回结果');
          break;
        case SettingsExportOutcome.failed:
          _showStatus('导出失败，未生成设置文件');
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _importSettings() async {
    if (_isImporting) return;
    setState(() => _isImporting = true);
    try {
      FilePickerResult? picked;
      try {
        picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
      } catch (e) {
        _showStatus('无法打开文件选择器：$e');
        return;
      }
      if (!mounted) return;
      if (picked == null || picked.files.isEmpty) {
        _showStatus('未选择设置文件，当前设置未变更');
        return;
      }
      final path = picked.files.single.path;
      if (path == null) {
        _showStatus('无法读取所选设置文件，当前设置未变更');
        return;
      }
      final settingsProvider = context.read<SettingsProvider>();
      final document = await settingsProvider.readSettingsFile(path);
      if (!mounted) return;
      if (document == null) {
        _showStatus('设置文件无效或已损坏，当前设置未变更');
        return;
      }
      final confirmed = await SettingConfirmDialog.show(
        context,
        title: '确认导入设置',
        content:
            '将导入文件中包含的受支持设置项，未包含的设置项保持当前值。'
            '不会恢复主题配色、书籍、阅读进度、购买记录、书源或 RSS 规则。'
            '网络、日志和订阅自动更新立即应用；Web 服务自动启动与端口将在下次启动应用时生效。',
        confirmText: '导入',
      );
      if (!mounted) return;
      if (!confirmed) {
        _showStatus('已取消导入，当前设置未变更');
        return;
      }
      final success = await settingsProvider.importConfig(document);
      if (!mounted) return;
      if (success) {
        try {
          final autoUpdateService =
              context.read<SubscriptionAutoUpdateService>();
          final general = settingsProvider.general;
          if (general.autoUpdateSubscription) {
            autoUpdateService.start(
              checkInterval: general.subscriptionUpdateInterval,
            );
          } else {
            autoUpdateService.stop();
          }
        } catch (_) {
          // 服务可能未注册（例如独立页面测试）。
        }
      }
      _showStatus(
        success
            ? '设置导入成功'
            : settingsProvider.lastSaveMayHaveChanged
            ? '设置导入失败，部分设置可能已变更，请重启应用后检查'
            : '设置导入失败，当前设置未变更',
      );
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }
}
