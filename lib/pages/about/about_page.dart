import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/services/update/app_update_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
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
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadAppInfo();
  }

  Future<void> _loadAppInfo() async {
    final info = await _updateService.getCurrentAppInfo();
    if (mounted) {
      setState(() {
        _appInfo = info;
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
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('关于'),
            backgroundColor: backgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                }
              },
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
          ),
          // App 信息头部
          SliverToBoxAdapter(child: _buildAppInfoHeader()),
          // 内容
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: 24),
                // 检查更新
                SettingSection(
                  title: '版本',
                  children: [
                    SettingActionTile(
                      title: isStoreRelease ? '前往 App Store 更新' : '检查更新',
                      subtitle: isStoreRelease
                          ? '由 App Store 管理更新'
                          : '查看是否有新版本可用',
                      leading: _buildIcon(
                        CupertinoIcons.arrow_down_circle,
                        tokens.primary,
                      ),
                      trailing: _checkingUpdate
                          ? const CupertinoActivityIndicator()
                          : null,
                      onTap: _checkingUpdate ? null : _checkForUpdates,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                // 项目信息
                SettingSection(
                  title: '项目信息',
                  children: [
                    SettingActionTile(
                      title: '开源协议',
                      subtitle: '查看应用使用的开源协议',
                      leading: _buildIcon(
                        CupertinoIcons.doc_text,
                        tokens.warning,
                      ),
                      onTap: () => context.goToLicenses(),
                    ),
                    SettingActionTile(
                      title: '上游贡献者',
                      subtitle: '查看上游阅读 Legado 贡献者',
                      leading: _buildIcon(
                        CupertinoIcons.person_2,
                        tokens.success,
                      ),
                      onTap: () => context.goToContributors(),
                    ),
                    SettingActionTile(
                      title: '上游更新日志',
                      subtitle: '查看上游阅读 Legado 版本历史',
                      leading: _buildIcon(
                        CupertinoIcons.clock,
                        const Color(0xFFAF52DE),
                      ),
                      onTap: () => context.goToChangelog(),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _buildReleaseLinks(tokens),
                const SizedBox(height: 24),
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
    final tokens = AppColorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          // App 图标
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: tokens.primary,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: tokens.primary.withValues(alpha: 0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: const Icon(
              CupertinoIcons.book,
              size: 48,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          // App 名称
          Text(
            _appInfo?.appName ?? 'Legado iOS',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          // 版本号
          Text(
            '版本 ${_appInfo?.version ?? '1.0.0'} (${_appInfo?.buildNumber ?? '1'})',
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          // 描述
          Text(
            isStoreRelease ? 'App Store 发行' : '非商店发行',
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReleaseLinks(AppColorTokens tokens) {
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
          leading: _buildIcon(CupertinoIcons.bubble_left, tokens.primary),
          onTap: supportUri == null
              ? null
              : () => _launchUrl(supportUri.toString()),
        ),
        SettingActionTile(
          title: '隐私与安全',
          subtitle: '查看联网说明与隐私政策',
          leading: _buildIcon(CupertinoIcons.shield, tokens.primary),
          onTap: () => context.pushNamed('settingsPrivacy'),
        ),
        SettingActionTile(
          title: '上游开源项目（致谢）',
          subtitle: '阅读 Legado · 与本 iOS 发行独立',
          leading: _buildIcon(CupertinoIcons.link, tokens.systemGray),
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
          Text(
            'Released under GPL-3.0 License',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIcon(IconData icon, Color color) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(icon, color: Colors.white, size: 18),
    );
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
