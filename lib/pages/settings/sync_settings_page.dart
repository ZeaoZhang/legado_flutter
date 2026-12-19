import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/sync/sync_method.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/pages/settings/sync_log_page.dart';
import 'package:legado_ios/pages/settings/webdav_config_page.dart';
import 'package:legado_ios/pages/sync/webdav_sync_page.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 云同步设置页面
/// iOS 原生风格设计
class SyncSettingsPage extends StatelessWidget {
  const SyncSettingsPage({super.key});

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
            largeTitle: const Text('云同步设置'),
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
            child: Consumer<SyncProvider>(
              builder: (context, provider, child) {
                final lastSuccess = provider.lastSuccessfulSyncTime?.toLocal();
                final localizations = MaterialLocalizations.of(context);
                final lastSuccessLabel = lastSuccess == null
                    ? null
                    : '${localizations.formatMediumDate(lastSuccess)} '
                          '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(lastSuccess))}';
                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 同步方式设置
                    SettingSection(
                      title: '同步方式',
                      children: [
                        SettingDropdown<SyncMethod>(
                          title: '同步方式',
                          subtitle: _getSyncMethodDescription(
                            provider.syncMethod,
                          ),
                          leading: const SettingRowIcon(CupertinoIcons.cloud),
                          value: provider.syncMethod,
                          items: SyncMethod.values.map((method) {
                            return DropdownMenuItem(
                              value: method,
                              child: Text(_getSyncMethodName(method)),
                            );
                          }).toList(),
                          onChanged: (value) {
                            if (value != null) {
                              provider.setSyncMethod(value);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // WebDAV 设置（仅在选择 WebDAV 时显示）
                    if (provider.syncMethod == SyncMethod.webdav)
                      SettingSection(
                        title: 'WEBDAV 设置',
                        children: [
                          SettingActionTile(
                            title: 'WebDAV 服务器',
                            subtitle:
                                provider.webDavService.config?.url ?? '未配置',
                            leading: const SettingRowIcon(
                              CupertinoIcons.desktopcomputer,
                            ),
                            onTap: () {
                              Navigator.of(context).push(
                                CupertinoPageRoute(
                                  builder: (_) => const WebDavConfigPage(),
                                ),
                              );
                            },
                          ),
                          SettingActionTile(
                            title: '数据库快照',
                            subtitle: '手动上传或恢复数据库，不合并数据',
                            leading: const SettingRowIcon(
                              CupertinoIcons.archivebox,
                            ),
                            onTap: () => Navigator.of(context).push<void>(
                              CupertinoPageRoute<void>(
                                builder: (_) => const WebDavSyncPage(),
                              ),
                            ),
                          ),
                          SwitchListTile.adaptive(
                            title: const Text('前台自动同步'),
                            value: provider.autoSyncEnabled,
                            onChanged: provider.setAutoSyncEnabled,
                          ),
                          SwitchListTile.adaptive(
                            title: const Text('仅在 Wi‑Fi 下自动同步'),
                            value: provider.syncOnlyOnWifi,
                            onChanged: provider.setSyncOnlyOnWifi,
                          ),
                          SettingDropdown<int>(
                            title: '自动同步间隔',
                            value: provider.autoSyncInterval,
                            items:
                                {5, 15, 30, 60, 120, provider.autoSyncInterval}
                                    .map(
                                      (value) => DropdownMenuItem(
                                        value: value,
                                        child: Text('$value 分钟'),
                                      ),
                                    )
                                    .toList(),
                            onChanged: (value) {
                              if (value != null) {
                                provider.setAutoSyncInterval(value);
                              }
                            },
                          ),
                          SettingDropdown<ConflictResolution>(
                            title: '冲突处理策略',
                            value: provider.defaultConflictResolution,
                            items:
                                {
                                      ConflictResolution.useLocal,
                                      ConflictResolution.useRemote,
                                      ConflictResolution.merge,
                                      provider.defaultConflictResolution,
                                    }
                                    .map(
                                      (value) => DropdownMenuItem(
                                        value: value,
                                        child: Text(value.displayName),
                                      ),
                                    )
                                    .toList(),
                            onChanged: (value) {
                              if (value != null) {
                                provider.setDefaultConflictResolution(value);
                              }
                            },
                          ),
                        ],
                      ),
                    if (provider.syncMethod == SyncMethod.webdav)
                      const SizedBox(height: 24),

                    // 同步操作
                    SettingSection(
                      title: '同步操作',
                      children: [
                        // 同步状态显示
                        if (provider.syncBusy)
                          IOSListTile(
                            leading: const SizedBox(
                              width: 30,
                              height: 30,
                              child: CupertinoActivityIndicator(),
                            ),
                            title: provider.isSyncing ? '同步中...' : '正在结束同步…',
                            subtitle: provider.syncMessage,
                            showChevron: false,
                          )
                        else if (provider.syncMethod == SyncMethod.none)
                          const IOSListTile(
                            title: '同步未启用',
                            subtitle: '请选择同步方式',
                            showChevron: false,
                          )
                        else
                          SettingActionTile(
                            title: provider.hasError ? '重试同步' : '立即同步',
                            subtitle: provider.hasError
                                ? '点击重新同步数据'
                                : provider.syncMessage ?? '点击开始同步数据',
                            leading: const SettingRowIcon(
                              CupertinoIcons.arrow_2_circlepath,
                            ),
                            onTap: provider.hasError
                                ? provider.retryFailedSync
                                : provider.syncNow,
                          ),
                        if (provider.isSyncing)
                          SettingActionTile(
                            title: '取消同步',
                            onTap: provider.cancelSync,
                          ),
                        if (lastSuccessLabel != null)
                          IOSListTile(
                            title: '上次成功同步',
                            subtitle: lastSuccessLabel,
                            showChevron: false,
                          ),
                        for (final entry in provider.stageResults.entries)
                          IOSListTile(
                            title: entry.key,
                            subtitle: switch (entry.value) {
                              final result
                                  when !result.success &&
                                      result.stats != null =>
                                '部分失败 · 已同步 ${result.stats!.totalSynced} 项，冲突 ${result.stats!.totalConflicts} 项',
                              final result when !result.success => '同步失败',
                              final result when result.stats != null =>
                                '已同步 ${result.stats!.totalSynced} 项，冲突 ${result.stats!.totalConflicts} 项',
                              _ => '同步完成',
                            },
                            showChevron: false,
                          ),

                        // 错误信息
                        if (provider.hasError)
                          IOSListTile(
                            leading: SettingRowIcon(
                              CupertinoIcons.exclamationmark_triangle,
                              color: tokens.error,
                            ),
                            title: '同步错误',
                            titleColor: tokens.error,
                            showChevron: false,
                          ),
                        if (provider.error case final error?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(error),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 同步日志
                    SettingSection(
                      title: '同步日志',
                      children: [
                        SettingActionTile(
                          title: '同步日志',
                          subtitle: '查看最近的同步活动',
                          leading: const SettingRowIcon(
                            CupertinoIcons.doc_text,
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              CupertinoPageRoute(
                                builder: (_) => const SyncLogPage(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 同步说明
                    SettingSection(
                      title: '说明',
                      children: [
                        IOSListTile(
                          leading: const SettingRowIcon(
                            CupertinoIcons.info_circle,
                          ),
                          title: '关于云同步',
                          subtitle:
                              '通过 WebDAV 同步阅读进度、书签、批注和阅读配置。'
                              '不包含书架、书源和本地书籍文件。',
                          showChevron: false,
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

  String _getSyncMethodName(SyncMethod method) {
    switch (method) {
      case SyncMethod.none:
        return '关闭';
      case SyncMethod.webdav:
        return 'WebDAV';
    }
  }

  String _getSyncMethodDescription(SyncMethod method) {
    switch (method) {
      case SyncMethod.none:
        return '未启用云同步';
      case SyncMethod.webdav:
        return '使用 WebDAV 协议同步';
    }
  }
}
