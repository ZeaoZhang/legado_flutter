import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/pages/settings/siri_shortcuts_settings_page.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/services/siri_shortcut_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 设置主页面
/// iOS 原生风格设计
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('设置'),
            backgroundColor: backgroundColor,
            border: null,
            leading: IconButton(
              tooltip: '返回',
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                }
              },
              icon: const Icon(CupertinoIcons.back),
            ),
          ),
          // 内容
          SettingsContentSliver(
            child: Column(
              children: [
                const SizedBox(height: 16),
                // 个性化
                IOSGroupedList(
                  header: '个性化',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.book),
                      title: '阅读设置',
                      subtitle: '文本显示、翻页方式、亮度调节',
                      onTap: () => context.goToSettingsReading(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.slider_horizontal_3,
                      ),
                      title: '通用设置',
                      subtitle: '书架显示、功能开关、性能配置',
                      onTap: () => context.goToSettingsGeneral(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.paintbrush),
                      title: '主题与外观',
                      subtitle: '明暗模式、主题颜色、字体排版',
                      onTap: () => context.goToSettingsTheme(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 网络与同步
                IOSGroupedList(
                  header: '网络与同步',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.globe),
                      title: '网络设置',
                      subtitle: '超时时间、网络诊断、WebView 策略',
                      onTap: () => context.goToSettingsNetwork(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.wifi),
                      title: 'Web 服务',
                      subtitle: '浏览器访问书架、阅读、书源和 RSS 管理',
                      onTap: () => context.goToWebServiceSettings(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.shield),
                      title: '代理设置',
                      subtitle: 'HTTP/HTTPS/SOCKS5 代理配置',
                      onTap: () => context.goToProxySettings(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.cloud),
                      title: '云同步',
                      subtitle: 'WebDAV 云端同步',
                      onTap: () => context.goToSettingsSync(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 数据管理
                IOSGroupedList(
                  header: '数据管理',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.folder),
                      title: '存储与缓存',
                      subtitle: '本地目录、缓存管理、数据库维护',
                      onTap: () => context.goToSettingsStorage(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.arrow_counterclockwise,
                      ),
                      title: '备份与恢复',
                      subtitle: '数据备份、恢复、导入导出',
                      onTap: () => context.goToSettingsBackup(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.square_arrow_up,
                      ),
                      title: '导出/导入设置',
                      subtitle: '导出或导入阅读、主题等偏好设置',
                      onTap: () => context.goToSettingsExportImport(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.textformat),
                      title: '替换规则',
                      subtitle: '阅读内容替换、规则管理和导入导出',
                      onTap: () => context.goToReplaceRulesSettings(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 高级与系统
                IOSGroupedList(
                  header: '高级与系统',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.arrow_down_circle,
                      ),
                      title: '预下载设置',
                      subtitle: '章节预下载数量、时机配置',
                      onTap: () => context.goToPreloadSettings(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.chart_bar),
                      title: '书源监控',
                      subtitle: '书源健康状态、成功率统计',
                      onTap: () => context.goToSourceMonitor(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.gear_alt),
                      title: '高级设置',
                      subtitle: '日志记录、调试模式、开发者选项',
                      onTap: () => context.goToSettingsAdvanced(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.lock_shield),
                      title: '隐私与安全',
                      subtitle: '隐私保护、数据安全设置',
                      onTap: () => context.goToPrivacySettings(),
                    ),
                    if (SiriShortcutService.isSupported)
                      IOSListTile(
                        leading: const SettingRowIcon(CupertinoIcons.mic),
                        title: 'Siri 快捷指令',
                        subtitle: '添加或编辑 Siri 快捷指令',
                        onTap: () => Navigator.of(context).push<void>(
                          CupertinoPageRoute<void>(
                            builder: (_) => const SiriShortcutsSettingsPage(),
                          ),
                        ),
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
