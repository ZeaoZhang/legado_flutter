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
            largeTitle: const Text('应用设置'),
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
                IOSGroupedList(
                  header: '通用与网络',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.slider_horizontal_3,
                      ),
                      title: '通用设置',
                      onTap: () => context.goToSettingsGeneral(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.globe),
                      title: '网络设置',
                      onTap: () => context.goToSettingsNetwork(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.shield),
                      title: '代理设置',
                      onTap: () => context.goToProxySettings(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                IOSGroupedList(
                  header: '数据管理',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.folder),
                      title: '存储与缓存',
                      onTap: () => context.goToSettingsStorage(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.square_arrow_up,
                      ),
                      title: '导出/导入设置',
                      onTap: () => context.goToSettingsExportImport(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                IOSGroupedList(
                  header: '高级与系统',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(
                        CupertinoIcons.arrow_down_circle,
                      ),
                      title: '预下载设置',
                      onTap: () => context.goToPreloadSettings(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.chart_bar),
                      title: '书源监控',
                      onTap: () => context.goToSourceMonitor(),
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.gear_alt),
                      title: '高级设置',
                      onTap: () => context.goToSettingsAdvanced(),
                    ),
                    if (SiriShortcutService.isSupported)
                      IOSListTile(
                        leading: const SettingRowIcon(CupertinoIcons.mic),
                        title: 'Siri 快捷指令',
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
