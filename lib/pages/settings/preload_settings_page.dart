import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/preload_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_picker_dialog.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 预加载设置页面
/// iOS 原生风格设计
class PreloadSettingsPage extends StatelessWidget {
  const PreloadSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('预加载设置'),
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
            child: Consumer<PreloadProvider>(
              builder: (context, provider, child) {
                if (provider.isLoading) {
                  return const Padding(
                    padding: EdgeInsets.all(64),
                    child: Center(
                      child: CupertinoActivityIndicator(radius: 14),
                    ),
                  );
                }

                final config = provider.config;

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 启用开关
                    SettingSection(
                      title: '预加载开关',
                      children: [
                        SettingSwitch(
                          title: '启用预加载',
                          subtitle: '自动预加载后续章节内容',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_down_circle,
                          ),
                          value: config.enabled,
                          onChanged: (value) async {
                            if (value) {
                              await provider.enable();
                            } else {
                              await provider.disable();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 基本设置
                    SettingSection(
                      title: '基本设置',
                      children: [
                        SettingActionTile(
                          title: '预加载章节数',
                          subtitle: '当前: ${config.chapterCount} 章',
                          leading: const SettingRowIcon(CupertinoIcons.book),
                          onTap: () =>
                              _showChapterCountDialog(context, provider),
                        ),
                        SettingActionTile(
                          title: '预加载策略',
                          subtitle: _getStrategyName(config.strategy),
                          leading: const SettingRowIcon(
                            CupertinoIcons.lightbulb,
                          ),
                          onTap: () => _showStrategyDialog(context, provider),
                        ),
                        SettingActionTile(
                          title: '最大并发下载数',
                          subtitle: '当前: ${config.maxConcurrentDownloads}',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_right_arrow_left,
                          ),
                          onTap: () =>
                              _showConcurrentDownloadsDialog(context, provider),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 网络设置
                    SettingSection(
                      title: '网络设置',
                      children: [
                        SettingSwitch(
                          title: '仅WiFi预加载',
                          subtitle: '仅在WiFi网络下进行预加载',
                          leading: const SettingRowIcon(CupertinoIcons.wifi),
                          value: config.wifiOnly,
                          onChanged: (value) => provider.setWifiOnly(value),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 电池设置
                    SettingSection(
                      title: '电池设置',
                      children: [
                        SettingSwitch(
                          title: '低电量暂停',
                          subtitle: '电量低于阈值时暂停预加载',
                          leading: const SettingRowIcon(
                            CupertinoIcons.battery_25,
                          ),
                          value: config.pauseOnLowBattery,
                          onChanged: (value) =>
                              provider.setPauseOnLowBattery(value),
                        ),
                        if (config.pauseOnLowBattery)
                          SettingActionTile(
                            title: '低电量阈值',
                            subtitle: '当前: ${config.lowBatteryThreshold}%',
                            leading: const SettingRowIcon(CupertinoIcons.bolt),
                            onTap: () =>
                                _showBatteryThresholdDialog(context, provider),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 图片设置
                    SettingSection(
                      title: '图片设置',
                      children: [
                        SettingSwitch(
                          title: '预加载图片',
                          subtitle: '同时预加载章节中的图片',
                          leading: const SettingRowIcon(CupertinoIcons.photo),
                          value: config.preloadImages,
                          onChanged: (value) =>
                              provider.setPreloadImages(value),
                        ),
                        if (config.preloadImages)
                          SettingActionTile(
                            title: '每章预加载图片数',
                            subtitle: '当前: ${config.imageCount} 张',
                            leading: const SettingRowIcon(
                              CupertinoIcons.photo_on_rectangle,
                            ),
                            onTap: () =>
                                _showImageCountDialog(context, provider),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 高级设置
                    SettingSection(
                      title: '高级设置',
                      children: [
                        SettingActionTile(
                          title: '内存限制',
                          subtitle: '当前: ${config.memoryLimitMB} MB',
                          leading: const SettingRowIcon(
                            CupertinoIcons.tray_full,
                          ),
                          onTap: () =>
                              _showMemoryLimitDialog(context, provider),
                        ),
                        SettingSwitch(
                          title: '空闲时预加载',
                          subtitle: '阅读停顿时自动预加载更多章节',
                          leading: const SettingRowIcon(CupertinoIcons.clock),
                          value: config.enableIdlePreload,
                          onChanged: (value) =>
                              provider.setEnableIdlePreload(value),
                        ),
                        if (config.enableIdlePreload)
                          SettingActionTile(
                            title: '空闲延迟时间',
                            subtitle: '当前: ${config.idleDelaySeconds} 秒',
                            leading: const SettingRowIcon(CupertinoIcons.timer),
                            onTap: () =>
                                _showIdleDelayDialog(context, provider),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 统计信息
                    SettingSection(
                      title: '统计信息',
                      children: [_buildStatisticsContent(context, provider)],
                    ),
                    const SizedBox(height: 32),
                  ],
                );
              },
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
          _buildStatRow(context, '总大小', provider.getFormattedMemoryUsage()),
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
            child: Text(
              label,
              style: TextStyle(color: tokens.systemGray),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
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

  String _getStrategyName(PreloadStrategy strategy) {
    switch (strategy) {
      case PreloadStrategy.sequential:
        return '顺序预加载';
      case PreloadStrategy.smart:
        return '智能预加载';
      case PreloadStrategy.aggressive:
        return '激进预加载';
    }
  }

  Future<void> _showChapterCountDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final result = await SettingNumberPickerDialog.show(
      context,
      title: '预加载章节数',
      initialValue: provider.config.chapterCount,
      minValue: 1,
      maxValue: 20,
      unit: '章',
    );

    if (result != null) {
      await provider.setChapterCount(result);
    }
  }

  Future<void> _showStrategyDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final tokens = AppColorTokens.of(context);
    final result = await showCupertinoModalPopup<PreloadStrategy>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('选择预加载策略'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context, PreloadStrategy.sequential),
            child: Column(
              children: [
                const Text('顺序预加载'),
                Text(
                  '按章节顺序预加载下N章',
                  style: TextStyle(fontSize: 12, color: tokens.systemGray),
                ),
              ],
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context, PreloadStrategy.smart),
            child: Column(
              children: [
                const Text('智能预加载'),
                Text(
                  '基于阅读速度智能调整',
                  style: TextStyle(fontSize: 12, color: tokens.systemGray),
                ),
              ],
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context, PreloadStrategy.aggressive),
            child: Column(
              children: [
                const Text('激进预加载'),
                Text(
                  '更激进地预加载更多章节',
                  style: TextStyle(fontSize: 12, color: tokens.systemGray),
                ),
              ],
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );

    if (result != null) {
      await provider.setStrategy(result);
    }
  }

  Future<void> _showConcurrentDownloadsDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final result = await SettingNumberPickerDialog.show(
      context,
      title: '最大并发下载数',
      initialValue: provider.config.maxConcurrentDownloads,
      minValue: 1,
      maxValue: 5,
    );

    if (result != null) {
      await provider.setMaxConcurrentDownloads(result);
    }
  }

  Future<void> _showBatteryThresholdDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final result = await SettingNumberPickerDialog.show(
      context,
      title: '低电量阈值',
      initialValue: provider.config.lowBatteryThreshold,
      minValue: 10,
      maxValue: 50,
      unit: '%',
    );

    if (result != null) {
      await provider.setLowBatteryThreshold(result);
    }
  }

  Future<void> _showImageCountDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final result = await SettingNumberPickerDialog.show(
      context,
      title: '每章预加载图片数',
      initialValue: provider.config.imageCount,
      minValue: 5,
      maxValue: 50,
      unit: '张',
    );

    if (result != null) {
      await provider.setImageCount(result);
    }
  }

  Future<void> _showMemoryLimitDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final result = await SettingNumberPickerDialog.show(
      context,
      title: '内存限制',
      initialValue: provider.config.memoryLimitMB,
      minValue: 50,
      maxValue: 500,
      unit: 'MB',
    );

    if (result != null) {
      await provider.setMemoryLimit(result);
    }
  }

  Future<void> _showIdleDelayDialog(
    BuildContext context,
    PreloadProvider provider,
  ) async {
    final result = await SettingNumberPickerDialog.show(
      context,
      title: '空闲延迟时间',
      initialValue: provider.config.idleDelaySeconds,
      minValue: 1,
      maxValue: 10,
      unit: '秒',
    );

    if (result != null) {
      await provider.setIdleDelay(result);
    }
  }
}
