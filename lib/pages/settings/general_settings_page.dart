import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_slider.dart';

/// 通用设置页面
/// iOS 原生风格设计
class GeneralSettingsPage extends StatelessWidget {
  const GeneralSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('通用设置'),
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
          SettingsContentSliver(
            child: Consumer<SettingsProvider>(
              builder: (context, settingsProvider, child) {
                final settings = settingsProvider.general;
                final sourceSettings = settingsProvider.source;

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 书架设置
                    SettingSection(
                      title: '书架设置',
                      children: [
                        SettingSwitch(
                          title: '显示未读标记',
                          subtitle: '在书架上显示未读章节数',
                          leading: const SettingRowIcon(CupertinoIcons.tag),
                          value: settings.showUnread,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) => latest.copyWith(showUnread: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '显示最后更新时间',
                          subtitle: '在书架上显示书籍最后更新时间',
                          leading: const SettingRowIcon(CupertinoIcons.clock),
                          value: settings.showLastUpdateTime,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(showLastUpdateTime: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '显示待更数量',
                          subtitle: '在书架上显示待更新章节数',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_clockwise,
                          ),
                          value: settings.showWaitUpCount,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(showWaitUpCount: value),
                            );
                          },
                        ),
                        SettingDropdown<int>(
                          title: '书架布局',
                          subtitle: '选择书架显示样式',
                          leading: const SettingRowIcon(
                            CupertinoIcons.square_grid_2x2,
                          ),
                          value: settings.bookshelfLayout,
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('网格')),
                            DropdownMenuItem(value: 1, child: Text('列表')),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              settingsProvider.updateGeneral(
                                (latest) =>
                                    latest.copyWith(bookshelfLayout: value),
                              );
                            }
                          },
                        ),
                        SettingDropdown<int>(
                          title: '书籍排序',
                          subtitle: '书架书籍排序方式',
                          leading: const SettingRowIcon(
                            CupertinoIcons.sort_down,
                          ),
                          value: settings.bookshelfSort,
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('手动排序')),
                            DropdownMenuItem(value: 1, child: Text('按名称')),
                            DropdownMenuItem(value: 2, child: Text('按作者')),
                            DropdownMenuItem(value: 3, child: Text('按更新时间')),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              settingsProvider.updateGeneral(
                                (latest) =>
                                    latest.copyWith(bookshelfSort: value),
                              );
                            }
                          },
                        ),
                        SettingSwitch(
                          title: '显示快速滚动条',
                          subtitle: '在书架显示侧边快速滚动条',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_up_arrow_down,
                          ),
                          value: settings.showBookshelfFastScroller,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) => latest.copyWith(
                                showBookshelfFastScroller: value,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 功能开关
                    SettingSection(
                      title: '功能开关',
                      children: [
                        SettingSwitch(
                          title: '显示发现',
                          subtitle: '显示发现页面标签',
                          leading: const SettingRowIcon(CupertinoIcons.compass),
                          value: settings.showDiscovery,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) => latest.copyWith(showDiscovery: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '显示订阅',
                          subtitle: '显示RSS订阅页面标签',
                          leading: const SettingRowIcon(
                            CupertinoIcons.antenna_radiowaves_left_right,
                          ),
                          value: settings.showRSS,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) => latest.copyWith(showRSS: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '自动刷新',
                          subtitle: '自动检查书籍更新',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_clockwise_circle,
                          ),
                          value: settings.autoRefreshBook,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(autoRefreshBook: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '启用阅读记录',
                          subtitle: '记录阅读历史',
                          leading: const SettingRowIcon(CupertinoIcons.time),
                          value: settings.enableReadRecord,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(enableReadRecord: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '订阅自动更新',
                          subtitle: '自动更新规则订阅',
                          leading: const SettingRowIcon(
                            CupertinoIcons.cloud_download,
                          ),
                          value: settings.autoUpdateSubscription,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(autoUpdateSubscription: value),
                            );
                          },
                        ),
                        if (settings.autoUpdateSubscription)
                          SettingSlider(
                            title: '更新间隔',
                            subtitle:
                                '${settings.subscriptionUpdateInterval} 分钟',
                            leading: const SettingRowIcon(CupertinoIcons.timer),
                            value: settings.subscriptionUpdateInterval
                                .toDouble(),
                            min: 15,
                            max: 1440,
                            divisions: 95,
                            onChanged: (value) {
                              final interval = value.toInt();
                              settingsProvider.updateGeneral(
                                (latest) => latest.copyWith(
                                  subscriptionUpdateInterval: interval,
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 性能设置
                    SettingSection(
                      title: '性能设置',
                      children: [
                        SettingSlider(
                          title: '线程数',
                          subtitle: '并发操作使用的线程数',
                          leading: const SettingRowIcon(CupertinoIcons.gauge),
                          value: settings.threadCount.toDouble(),
                          min: 1,
                          max: 32,
                          divisions: 31,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(threadCount: value.toInt()),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '搜索并发书源数',
                          subtitle: '同时请求的书源数量（有效上限 9 个）',
                          leading: const SettingRowIcon(CupertinoIcons.search),
                          value: sourceSettings.searchBatchSize
                              .clamp(1, 9)
                              .toDouble(),
                          min: 1,
                          max: 9,
                          divisions: 8,
                          onChanged: (value) {
                            settingsProvider.updateSource(
                              (latest) => latest.copyWith(
                                searchBatchSize: value.toInt(),
                              ),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '搜索超时时间',
                          subtitle: '单个书源搜索的超时时间（秒）',
                          leading: const SettingRowIcon(CupertinoIcons.timer),
                          value: sourceSettings.searchTimeout.toDouble(),
                          min: 5,
                          max: 60,
                          divisions: 11,
                          onChanged: (value) {
                            settingsProvider.updateSource(
                              (latest) => latest.copyWith(
                                searchTimeout: value.toInt(),
                              ),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '换源超时时间',
                          subtitle: '单个书源搜索的超时时间（秒）',
                          leading: const SettingRowIcon(CupertinoIcons.clock),
                          value: sourceSettings.changeSourceTimeout.toDouble(),
                          min: 5,
                          max: 60,
                          divisions: 11,
                          onChanged: (value) {
                            settingsProvider.updateSource(
                              (latest) => latest.copyWith(
                                changeSourceTimeout: value.toInt(),
                              ),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '单源最大返回数',
                          subtitle: '单个书源结果上限，0 不限制；新安装默认不限',
                          leading: const SettingRowIcon(
                            CupertinoIcons.list_number,
                          ),
                          value: sourceSettings.maxBooksPerSource
                              .clamp(0, 100)
                              .toDouble(),
                          min: 0,
                          max: 100,
                          divisions: 20,
                          onChanged: (value) {
                            settingsProvider.updateSource(
                              (latest) => latest.copyWith(
                                maxBooksPerSource: value.toInt(),
                              ),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '每批命中书源数',
                          subtitle: '达到新增有结果书源数后暂停；在途请求可能略超',
                          leading: const SettingRowIcon(
                            CupertinoIcons.list_bullet,
                          ),
                          value: sourceSettings.searchResultBatchSize
                              .clamp(1, 50)
                              .toDouble(),
                          min: 1,
                          max: 50,
                          divisions: 49,
                          onChanged: (value) {
                            settingsProvider.updateSource(
                              (latest) => latest.copyWith(
                                searchResultBatchSize: value.toInt(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 其他设置
                    SettingSection(
                      title: '其他设置',
                      children: [
                        SettingSwitch(
                          title: '点击标题打开详情',
                          subtitle: '阅读界面点击标题打开书籍详情',
                          leading: const SettingRowIcon(
                            CupertinoIcons.info_circle,
                          ),
                          value: settings.openBookInfoByClickTitle,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) => latest.copyWith(
                                openBookInfoByClickTitle: value,
                              ),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '加入书架提示',
                          subtitle: '加入书架时显示确认提示',
                          leading: const SettingRowIcon(CupertinoIcons.bell),
                          value: settings.showAddToShelfAlert,
                          onChanged: (value) {
                            settingsProvider.updateGeneral(
                              (latest) =>
                                  latest.copyWith(showAddToShelfAlert: value),
                            );
                          },
                        ),
                        SettingDropdown<int>(
                          title: '简繁转换',
                          subtitle: '文本简繁体转换设置',
                          leading: const SettingRowIcon(
                            CupertinoIcons.textformat,
                          ),
                          value: settings.chineseConverterType,
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('不转换')),
                            DropdownMenuItem(value: 1, child: Text('转简体')),
                            DropdownMenuItem(value: 2, child: Text('转繁体')),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              settingsProvider.updateGeneral(
                                (latest) =>
                                    latest.copyWith(chineseConverterType: value),
                              );
                            }
                          },
                        ),
                      ],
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
}
