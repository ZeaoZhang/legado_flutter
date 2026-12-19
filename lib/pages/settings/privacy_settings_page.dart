import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 隐私设置页面
/// iOS 原生风格设计
class PrivacySettingsPage extends StatelessWidget {
  const PrivacySettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final policyUri = storeReleaseMaterials.privacyPolicyUri;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('隐私与安全'),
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
          // 内容
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: 16),

                // 隐私说明
                SettingSection(
                  title: '隐私说明',
                  children: [
                    const _PrivacyDetail(
                      title: '数据存储与账号',
                      detail:
                          '书架、阅读记录和设置主要保存在设备上；导出或启用同步后，相关数据也会保存到您选择的位置。应用不要求注册；书源登录和第三方服务的凭据用于您配置的服务。',
                    ),
                    const _PrivacyDetail(
                      title: '网络请求',
                      detail:
                          '在线阅读、书源搜索、RSS 刷新、封面和远程导入等会访问相应站点。站点可收到 IP 地址、请求内容及适用的 Cookie 或请求头。',
                    ),
                    const _PrivacyDetail(
                      title: 'WebDAV 同步',
                      detail:
                          '启用后，按设置与您指定的服务器交换数据，例如阅读进度、书签、批注和阅读配置，并使用配置的认证信息。',
                    ),
                    const _PrivacyDetail(
                      title: 'Web 服务',
                      detail: '启用后，连接到该服务的客户端可按服务设置访问应用数据或调用功能。请仅在可信网络上启用。',
                    ),
                    const _PrivacyDetail(
                      title: 'AI 书源生成',
                      detail:
                          '在应用内每次生成前会显示接收方和数据，并要求确认。确认后，您配置的 AI 服务可能收到网站 URL、网页内容或片段、测试关键词、提示和验证结果；API Key 用于认证，数据处理遵循该服务的政策。',
                    ),
                    const _PrivacyDetail(
                      title: '版本更新与外部链接',
                      detail: isStoreRelease
                          ? '更新由 App Store 管理。打开商店、支持或政策链接会访问相应的外部服务；查看上游贡献者或日志会访问 GitHub。'
                          : '手动检查更新、查看上游贡献者或日志会访问 GitHub。打开下载、支持或其他链接会访问相应的外部服务。',
                    ),
                    if (isStoreRelease || policyUri != null)
                      IOSListTile(
                        title: '发行方隐私政策',
                        leading: const SettingRowIcon(CupertinoIcons.shield),
                        subtitle: policyUri == null ? '尚未配置政策地址' : '在浏览器中打开',
                        showChevron: policyUri != null,
                        onTap: policyUri == null
                            ? null
                            : () async {
                                try {
                                  if (await launchUrl(
                                    policyUri,
                                    mode: LaunchMode.externalApplication,
                                  )) {
                                    return;
                                  }
                                } catch (_) {
                                  // The platform can throw instead of returning false.
                                }
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('无法打开隐私政策')),
                                  );
                                }
                              },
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
}

class _PrivacyDetail extends StatelessWidget {
  const _PrivacyDetail({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 4),
          Text(detail, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
