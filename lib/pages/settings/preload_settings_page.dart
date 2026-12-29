import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/preload_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class PreloadSettingsPage extends StatelessWidget {
  const PreloadSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PreloadProvider>();
    final config = provider.config;

    Future<void> save(Future<bool> result) async {
      if (await result || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('预加载设置未保存，请重试')));
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '预加载设置'),
          SettingsContentSliver(
            child: AbsorbPointer(
              absorbing: provider.isLoading,
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  SettingSection(
                    title: '章节预加载',
                    children: [
                      SettingSwitch(
                        title: '启用预加载',
                        subtitle: '阅读时提前下载后续章节',
                        leading: const SettingRowIcon(
                          CupertinoIcons.arrow_down_circle,
                        ),
                        value: config.enabled,
                        onChanged: (value) => save(
                          value ? provider.enable() : provider.disable(),
                        ),
                      ),
                      if (config.enabled) ...[
                        SettingNumberTile(
                          title: '预加载章节数',
                          icon: CupertinoIcons.book,
                          value: config.chapterCount,
                          min: 1,
                          max: 20,
                          unit: '章',
                          onChanged: (value) =>
                              save(provider.setChapterCount(value)),
                        ),
                        SettingDropdown<PreloadStrategy>(
                          title: '预加载策略',
                          leading: const SettingRowIcon(
                            CupertinoIcons.lightbulb,
                          ),
                          value: config.strategy,
                          items: const [
                            DropdownMenuItem(
                              value: PreloadStrategy.sequential,
                              child: Text('按章节顺序'),
                            ),
                            DropdownMenuItem(
                              value: PreloadStrategy.smart,
                              child: Text('按阅读速度'),
                            ),
                            DropdownMenuItem(
                              value: PreloadStrategy.aggressive,
                              child: Text('双倍章节'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              save(provider.setStrategy(value));
                            }
                          },
                        ),
                        SettingNumberTile(
                          title: '最大并发下载数',
                          icon: CupertinoIcons.arrow_right_arrow_left,
                          value: config.maxConcurrentDownloads,
                          min: 1,
                          max: 5,
                          unit: '个',
                          onChanged: (value) =>
                              save(provider.setMaxConcurrentDownloads(value)),
                        ),
                      ],
                    ],
                  ),
                  if (config.enabled) ...[
                    const SizedBox(height: 16),
                    SettingSection(
                      title: '网络与电量',
                      children: [
                        SettingSwitch(
                          title: '仅在 Wi-Fi 下预加载',
                          leading: const SettingRowIcon(CupertinoIcons.wifi),
                          value: config.wifiOnly,
                          onChanged: (value) =>
                              save(provider.setWifiOnly(value)),
                        ),
                        SettingSwitch(
                          title: '低电量时暂停',
                          leading: const SettingRowIcon(
                            CupertinoIcons.battery_25,
                          ),
                          value: config.pauseOnLowBattery,
                          onChanged: (value) =>
                              save(provider.setPauseOnLowBattery(value)),
                        ),
                        if (config.pauseOnLowBattery)
                          SettingNumberTile(
                            title: '低电量阈值',
                            icon: CupertinoIcons.bolt,
                            value: config.lowBatteryThreshold,
                            min: 10,
                            max: 50,
                            unit: '%',
                            valueLabel: '${config.lowBatteryThreshold}%',
                            onChanged: (value) =>
                                save(provider.setLowBatteryThreshold(value)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SettingSection(
                      title: '图片与空闲预加载',
                      children: [
                        SettingSwitch(
                          title: '预加载图片',
                          leading: const SettingRowIcon(CupertinoIcons.photo),
                          value: config.preloadImages,
                          onChanged: (value) =>
                              save(provider.setPreloadImages(value)),
                        ),
                        if (config.preloadImages)
                          SettingNumberTile(
                            title: '每章图片上限',
                            icon: CupertinoIcons.photo_on_rectangle,
                            value: config.imageCount,
                            min: 5,
                            max: 50,
                            unit: '张',
                            onChanged: (value) =>
                                save(provider.setImageCount(value)),
                          ),
                        SettingSwitch(
                          title: '空闲时预加载',
                          subtitle: '阅读停顿时继续预加载后续章节',
                          leading: const SettingRowIcon(CupertinoIcons.clock),
                          value: config.enableIdlePreload,
                          onChanged: (value) =>
                              save(provider.setEnableIdlePreload(value)),
                        ),
                        if (config.enableIdlePreload)
                          SettingNumberTile(
                            title: '空闲等待时间',
                            icon: CupertinoIcons.timer,
                            value: config.idleDelaySeconds,
                            min: 1,
                            max: 10,
                            unit: '秒',
                            onChanged: (value) =>
                                save(provider.setIdleDelay(value)),
                          ),
                      ],
                    ),
                  ],
                  if (provider.statistics.totalTasks > 0) ...[
                    const SizedBox(height: 16),
                    SettingSection(
                      title: '预加载统计',
                      children: [_buildStatisticsContent(context, provider)],
                    ),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatisticsContent(
    BuildContext context,
    PreloadProvider provider,
  ) {
    final stats = provider.statistics;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          _buildStatRow(context, '总任务数', stats.totalTasks.toString()),
          _buildStatRow(context, '已完成', stats.completedTasks.toString()),
          _buildStatRow(context, '失败', stats.failedTasks.toString()),
          _buildStatRow(context, '进行中', stats.inProgressTasks.toString()),
          _buildStatRow(context, '等待中', stats.pendingTasks.toString()),
          const Divider(height: 24),
          _buildStatRow(
            context,
            '成功率',
            '${(stats.successRate * 100).toStringAsFixed(1)}%',
          ),
          _buildStatRow(context, '正文大小', provider.getFormattedMemoryUsage()),
          if (stats.totalImages > 0)
            _buildStatRow(
              context,
              '已缓存图片',
              '${stats.downloadedImages} / ${stats.totalImages}',
            ),
          _buildStatRow(
            context,
            '平均耗时',
            '${(stats.averageDurationMs / 1000).toStringAsFixed(1)}s',
          ),
        ],
      ),
    );
  }

  Widget _buildStatRow(BuildContext context, String label, String value) {
    final tokens = AppColorTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: tokens.systemGray)),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
