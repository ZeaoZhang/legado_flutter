import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';

class GeneralSettingsPage extends StatelessWidget {
  const GeneralSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final general = settings.general;
    final source = settings.source;
    final shelf = context.watch<BookshelfProvider>();
    final maxConcurrent = source.maxSearchConcurrent.clamp(1, 9);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '通用设置'),
          SettingsContentSliver(
            child: Column(
              children: [
                const SizedBox(height: 16),
                SettingSection(
                  title: '书架与目录',
                  children: [
                    SettingDropdown<String>(
                      title: '书架布局',
                      leading: const SettingRowIcon(
                        CupertinoIcons.square_grid_2x2,
                      ),
                      value: shelf.viewMode,
                      items: const [
                        DropdownMenuItem(value: 'grid', child: Text('网格')),
                        DropdownMenuItem(value: 'list', child: Text('列表')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          saveSetting(
                            context,
                            shelf.setViewMode(value),
                            label: '书架布局',
                          );
                        }
                      },
                    ),
                    SettingDropdown<String>(
                      title: '书籍排序',
                      leading: const SettingRowIcon(CupertinoIcons.sort_down),
                      value: shelf.sortType,
                      items: [
                        for (final sort in BookshelfSort.values)
                          DropdownMenuItem(
                            value: sort.name,
                            child: Text(sort.label),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          saveSetting(
                            context,
                            shelf.sortBooks(value),
                            label: '书籍排序',
                          );
                        }
                      },
                    ),
                    SettingSwitch(
                      title: '显示未读标记',
                      leading: const SettingRowIcon(CupertinoIcons.tag),
                      value: general.showUnread,
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateGeneralResult(
                          (latest) => latest.copyWith(showUnread: value),
                        ),
                      ),
                    ),
                    SettingSwitch(
                      title: '常显书架滚动条',
                      leading: const SettingRowIcon(
                        CupertinoIcons.arrow_up_arrow_down,
                      ),
                      value: general.showBookshelfFastScroller,
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateGeneralResult(
                          (latest) =>
                              latest.copyWith(showBookshelfFastScroller: value),
                        ),
                      ),
                    ),
                    SettingDropdown<int>(
                      title: '目录简繁转换',
                      leading: const SettingRowIcon(CupertinoIcons.textformat),
                      value: general.chineseConverterType,
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('不转换')),
                        DropdownMenuItem(value: 1, child: Text('转简体')),
                        DropdownMenuItem(value: 2, child: Text('转繁体')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          saveSettingResult(
                            context,
                            settings.updateGeneralResult(
                              (latest) =>
                                  latest.copyWith(chineseConverterType: value),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SettingSection(
                  title: '搜索与换源',
                  children: [
                    SettingNumberTile(
                      title: '搜索并发书源数',
                      icon: CupertinoIcons.search,
                      value: source.searchBatchSize.clamp(1, maxConcurrent),
                      min: 1,
                      max: maxConcurrent,
                      unit: '个',
                      description: '同时请求的书源数量。网络不稳定时可适当调低。',
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateSourceResult(
                          (latest) => latest.copyWith(searchBatchSize: value),
                        ),
                      ),
                    ),
                    SettingNumberTile(
                      title: '搜索超时时间',
                      icon: CupertinoIcons.timer,
                      value: source.searchTimeout,
                      min: 5,
                      max: 60,
                      unit: '秒',
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateSourceResult(
                          (latest) => latest.copyWith(searchTimeout: value),
                        ),
                      ),
                    ),
                    SettingNumberTile(
                      title: '换源超时时间',
                      icon: CupertinoIcons.clock,
                      value: source.changeSourceTimeout,
                      min: 5,
                      max: 60,
                      unit: '秒',
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateSourceResult(
                          (latest) =>
                              latest.copyWith(changeSourceTimeout: value),
                        ),
                      ),
                    ),
                    SettingNumberTile(
                      title: '单源最大返回数',
                      icon: CupertinoIcons.list_number,
                      value: source.maxBooksPerSource,
                      min: 0,
                      max: 100,
                      unit: '本',
                      valueLabel: source.maxBooksPerSource == 0 ? '不限' : null,
                      description: '单个书源最多返回的书籍数。设为 0 时不限制。',
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateSourceResult(
                          (latest) => latest.copyWith(maxBooksPerSource: value),
                        ),
                      ),
                    ),
                    SettingNumberTile(
                      title: '每批命中书源数',
                      icon: CupertinoIcons.list_bullet,
                      value: source.searchResultBatchSize,
                      min: 1,
                      max: 50,
                      unit: '个',
                      description: '搜索或换源时，找到这么多有结果的书源后暂停。已发出的请求仍会完成。',
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateSourceResult(
                          (latest) =>
                              latest.copyWith(searchResultBatchSize: value),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SettingSection(
                  title: '规则订阅',
                  children: [
                    SettingSwitch(
                      title: '自动更新订阅规则',
                      leading: const SettingRowIcon(
                        CupertinoIcons.cloud_download,
                      ),
                      value: general.autoUpdateSubscription,
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updateGeneralResult(
                          (latest) =>
                              latest.copyWith(autoUpdateSubscription: value),
                        ),
                      ),
                    ),
                    if (general.autoUpdateSubscription)
                      SettingNumberTile(
                        title: '更新间隔',
                        icon: CupertinoIcons.timer,
                        value: general.subscriptionUpdateInterval,
                        min: 15,
                        max: 1440,
                        unit: '分钟',
                        onChanged: (value) => saveSettingResult(
                          context,
                          settings.updateGeneralResult(
                            (latest) => latest.copyWith(
                              subscriptionUpdateInterval: value,
                            ),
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
