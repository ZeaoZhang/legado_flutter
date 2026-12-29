import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/services/update/app_update_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';

/// 关于页面
/// iOS 原生风格设计
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  final AppUpdateService _updateService = AppUpdateService();
  AppInfo? _appInfo;
  bool _loadingInfo = true;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadAppInfo();
  }

  Future<void> _loadAppInfo() async {
    AppInfo? info;
    try {
      info = await _updateService.getCurrentAppInfo();
    } catch (_) {
      // 当前平台无法提供安装包信息时，保留其他入口。
    }
    if (mounted) {
      setState(() {
        _appInfo = info;
        _loadingInfo = false;
      });
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    if (isStoreRelease) {
      try {
        await _updateService.openStorePage();
      } on AppUpdateException catch (e) {
        if (mounted) _showToast('无法查看商店更新：${e.message}');
      } catch (_) {
        if (mounted) _showToast('无法查看商店更新');
      }
      return;
    }

    setState(() {
      _checkingUpdate = true;
    });

    try {
      final updateInfo = await _updateService.checkForUpdates();

      if (!mounted) return;

      if (updateInfo != null && updateInfo.hasUpdate) {
        _showUpdateDialog(updateInfo);
      } else {
        _showNoUpdateDialog();
      }
    } catch (e) {
      if (!mounted) return;
      _showToast('检查更新失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _checkingUpdate = false;
        });
      }
    }
  }

  void _showUpdateDialog(AppUpdateInfo updateInfo) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('发现新版本'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.5,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('当前版本: ${updateInfo.currentVersion}'),
                  Text('最新版本: ${updateInfo.latestVersion}'),
                  const SizedBox(height: 12),
                  const Text(
                    '更新内容:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(updateInfo.releaseNotes),
                ],
              ),
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              Navigator.pop(context);
              final url = updateInfo.downloadUrl;
              if (url == null) return;
              try {
                await _updateService.openDownloadPage(url);
              } catch (_) {
                if (mounted) _showToast('无法打开下载链接');
              }
            },
            child: const Text('立即更新'),
          ),
        ],
      ),
    );
  }

  void _showNoUpdateDialog() {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('已是最新版本'),
        content: const Text('您当前使用的已经是最新版本'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchUrl(String urlString) async {
    try {
      final url = Uri.parse(urlString);
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The platform can throw instead of returning false.
    }
    if (mounted) _showToast('无法打开链接');
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '关于'),
          // App 信息头部
          SliverToBoxAdapter(child: _buildAppInfoHeader()),
          // 内容
          SettingsContentSliver(
            child: Column(
              children: [
                const SizedBox(height: 16),
                // 检查更新
                SettingSection(
                  title: '版本',
                  children: [
                    SettingActionTile(
                      title: isStoreRelease ? '前往 App Store 更新' : '检查更新',
                      subtitle: isStoreRelease
                          ? '由 App Store 管理更新'
                          : '查看是否有新版本可用',
                      leading: const SettingRowIcon(
                        CupertinoIcons.arrow_down_circle,
                      ),
                      trailing: _checkingUpdate
                          ? const CupertinoActivityIndicator()
                          : null,
                      showChevron: isStoreRelease,
                      onTap: _checkingUpdate ? null : _checkForUpdates,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 项目信息
                SettingSection(
                  title: '项目信息',
                  children: [
                    SettingActionTile(
                      title: '开源协议',
                      subtitle: '查看应用使用的开源协议',
                      leading: const SettingRowIcon(CupertinoIcons.doc_text),
                      onTap: () => context.goToLicenses(),
                    ),
                    SettingActionTile(
                      title: '上游贡献者',
                      subtitle: '查看上游阅读 Legado 贡献者',
                      leading: const SettingRowIcon(CupertinoIcons.person_2),
                      onTap: () => context.goToContributors(),
                    ),
                    SettingActionTile(
                      title: '上游更新日志',
                      subtitle: '查看上游阅读 Legado 版本历史',
                      leading: const SettingRowIcon(CupertinoIcons.clock),
                      onTap: () => context.goToChangelog(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildReleaseLinks(),
                const SizedBox(height: 16),
                // 版权信息
                _buildCopyright(),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppInfoHeader() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = _appInfo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(CupertinoIcons.book, size: 40, color: scheme.onPrimary),
          ),
          const SizedBox(height: 16),
          Text(
            info?.appName ?? 'Legado iOS',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          if (_loadingInfo)
            const CupertinoActivityIndicator()
          else
            Text(
              info == null
                  ? '无法获取版本信息'
                  : '版本 ${info.version} (${info.buildNumber})',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          const SizedBox(height: 4),
          Text(
            isStoreRelease ? 'App Store 发行' : '非商店发行',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReleaseLinks() {
    final supportUri = isStoreRelease
        ? storeReleaseMaterials.supportUri
        : Uri.https(
            'github.com',
            '/${AppUpdateService.defaultGithubRepository}/issues',
          );
    return SettingSection(
      title: '发行与支持',
      children: [
        SettingActionTile(
          title: '技术支持',
          subtitle: supportUri == null ? '尚未配置支持地址' : '联系当前发行项目',
          leading: const SettingRowIcon(CupertinoIcons.bubble_left),
          onTap: supportUri == null
              ? null
              : () => _launchUrl(supportUri.toString()),
        ),
        SettingActionTile(
          title: '隐私与安全',
          subtitle: '查看联网说明与隐私政策',
          leading: const SettingRowIcon(CupertinoIcons.shield),
          onTap: () => context.pushNamed('settingsPrivacy'),
        ),
        SettingActionTile(
          title: '上游开源项目（致谢）',
          subtitle: '阅读 Legado · 与本 iOS 发行独立',
          leading: const SettingRowIcon(CupertinoIcons.link),
          onTap: () => _launchUrl('https://github.com/gedoor/legado'),
        ),
      ],
    );
  }

  Widget _buildCopyright() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          Text(
            isStoreRelease
                ? '发行方：${storeReleaseMaterials.publisher.trim().isEmpty ? '未配置' : storeReleaseMaterials.publisher.trim()}'
                : 'Legado iOS 社区发行',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          if (_appInfo case final info?) ...[
            SelectableText(
              info.packageName,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            'Released under GPL-3.0 License',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
