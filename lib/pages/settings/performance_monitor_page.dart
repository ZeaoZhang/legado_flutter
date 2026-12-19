import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 性能监控页面
class PerformanceMonitorPage extends StatelessWidget {
  const PerformanceMonitorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('性能监控'),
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
                  title: '资源概览',
                  children: [
                    _buildMetricTile(
                      context,
                      title: '内存使用',
                      value: '156 MB / 512 MB',
                      progress: 0.30,
                      icon: CupertinoIcons.tray_full,
                      color: tokens.primary,
                    ),
                    _buildMetricTile(
                      context,
                      title: 'CPU 使用',
                      value: '12%',
                      progress: 0.12,
                      icon: CupertinoIcons.speedometer,
                      color: tokens.warning,
                    ),
                    _buildMetricTile(
                      context,
                      title: '网络使用',
                      value: '2.3 MB/s',
                      progress: 0.05,
                      icon: CupertinoIcons.wifi,
                      color: tokens.success,
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.chart_bar),
                      title: '帧率',
                      subtitle: '58 FPS',
                      showChevron: false,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                SettingSection(
                  title: '说明',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.info_circle),
                      title: '调试数据',
                      subtitle: '性能监控入口保留现有静态指标展示，不改变采集逻辑。',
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

  Widget _buildMetricTile(
    BuildContext context, {
    required String title,
    required String value,
    required double progress,
    required IconData icon,
    required Color color,
  }) {
    final tokens = AppColorTokens.of(context);

    return IOSListTile(
      leading: SettingRowIcon(icon),
      title: title,
      subtitle: value,
      trailing: SizedBox(
        width: 92,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            backgroundColor: tokens.systemGray5,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ),
      showChevron: false,
    );
  }
}
