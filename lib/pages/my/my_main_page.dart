import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/pages/my/all_reading_stats_page.dart';
import 'package:legado_ios/pages/purchase/reading_presets_page.dart';

/// 我的页面
/// iOS 原生风格设计
class MyMainPage extends StatelessWidget {
  const MyMainPage({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格大标题导航栏
          CupertinoSliverNavigationBar(
            automaticallyImplyLeading: false,
            transitionBetweenRoutes: false,
            largeTitle: const Text('我的'),
            backgroundColor: backgroundColor,
            border: null,
            trailing: IconButton(
              tooltip: '帮助',
              onPressed: () => _showHelp(context),
              icon: const Icon(CupertinoIcons.question_circle, size: 22),
            ),
          ),
          // 内容
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      _buildReadingSection(context),
                      const SizedBox(height: 8),
                      // 备份与同步
                      _buildSyncSection(context),
                      const SizedBox(height: 8),
                      // 设置
                      _buildSettingsSection(context),
                      const SizedBox(height: 8),
                      _buildResourceSection(context),
                      const SizedBox(height: 8),
                      _buildWebServiceSection(context),
                      const SizedBox(height: 8),
                      // 关于
                      _buildAboutSection(context),
                      // 底部 padding，避免内容被底部导航栏遮挡
                      SizedBox(
                        height:
                            kBottomNavigationBarHeight +
                            MediaQuery.of(context).padding.bottom +
                            16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebServiceSection(BuildContext context) {
    return Consumer<WebServiceProvider>(
      builder: (context, webService, child) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final isRunning = webService.isRunning;

        return IOSGroupedList(
          header: 'Web 服务',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: _buildIcon(context, CupertinoIcons.wifi),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isRunning ? '服务运行中' : '默认仅本机可访问',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (webService.isLoading)
                    Semantics(
                      label: '正在切换 Web 服务',
                      child: const CupertinoActivityIndicator(),
                    )
                  else
                    Semantics(
                      label: 'Web 服务',
                      child: CupertinoSwitch(
                        value: isRunning,
                        activeTrackColor: scheme.primary,
                        thumbColor: scheme.onPrimary,
                        inactiveTrackColor: scheme.outline,
                        inactiveThumbColor: scheme.surface,
                        onChanged: (value) async {
                          await webService.toggleServer(
                            port: context
                                .read<SettingsProvider>()
                                .webService
                                .webPort,
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (isRunning)
              IOSListTile(
                leading: _buildIcon(context, CupertinoIcons.doc_on_clipboard),
                title: '复制服务地址',
                subtitle: webService.fullAddress,
                showChevron: false,
                onTap: () {
                  Clipboard.setData(
                    ClipboardData(text: webService.fullAddress),
                  );
                  _showCopiedToast(context);
                },
              ),
            IOSListTile(
              leading: _buildIcon(context, CupertinoIcons.gear),
              title: '打开 Web 服务设置',
              onTap: () => context.goToWebServiceSettings(),
            ),
            if (webService.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    webService.error!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildReadingSection(BuildContext context) {
    return IOSGroupedList(
      header: '我的阅读',
      children: [
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.bookmark),
          title: '全部书签',

          onTap: () => context.goToBookmark(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.chart_bar_fill),
          title: '阅读统计',

          onTap: () {
            Navigator.of(context).push(
              CupertinoPageRoute(
                builder: (context) => const AllReadingStatsPage(),
              ),
            );
          },
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.textformat_size),
          title: '阅读排版预设',
          subtitle: '预览排版、管理预设与恢复购买',
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(
              builder: (_) => const ReadingPresetsPage(),
            ),
          ),
        ),
      ],
    );
  }

  /// 资源管理区块
  Widget _buildResourceSection(BuildContext context) {
    return IOSGroupedList(
      header: '来源与进阶工具',
      children: [
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.book),
          title: '书源管理',

          onTap: () => context.goToSourceList(),
        ),
        IOSListTile(
          leading: _buildIcon(
            context,
            CupertinoIcons.antenna_radiowaves_left_right,
          ),
          title: '订阅源管理',
          subtitle: '管理 RSS 订阅与分组',
          onTap: () => context.goToRssSourceManagement(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.arrow_swap),
          title: '替换规则',
          subtitle: '内容替换和净化规则',
          onTap: () => context.goToReplaceRuleManagement(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.wand_stars),
          title: 'AI 书源分析',
          subtitle: '使用 AI 智能生成书源',
          onTap: () => context.goToAiSourceAnalysis(),
        ),
      ],
    );
  }

  /// 备份与同步区块
  Widget _buildSyncSection(BuildContext context) {
    return IOSGroupedList(
      header: '数据管理',
      children: [
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.tray_arrow_down),
          title: '备份与恢复',
          subtitle: '数据库快照、换机归档与数据导出',
          onTap: () => context.goToSettingsBackup(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.arrow_down_circle),
          title: '离线缓存',
          subtitle: '查看可读章节和下载任务',
          onTap: () => context.goToCacheList(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.cloud),
          title: 'WebDAV 设置',
          subtitle: '同步进度、书签、批注与阅读配置',
          onTap: () => context.goToSettingsSync(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.folder),
          title: '文件管理',

          onTap: () => context.goToFileManagement(),
        ),
      ],
    );
  }

  /// 设置区块
  Widget _buildSettingsSection(BuildContext context) {
    return IOSGroupedList(
      header: '设置',
      children: [
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.textformat),
          title: '阅读偏好',
          subtitle: '排版、翻页与阅读操作',
          onTap: () => context.goToSettingsReading(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.paintbrush),
          title: '主题设置',
          subtitle: '界面主题和配色',
          onTap: () => context.goToSettingsTheme(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.gear),
          title: '应用设置',
          onTap: () => context.goToSettings(),
        ),
      ],
    );
  }

  /// 关于区块
  Widget _buildAboutSection(BuildContext context) {
    return IOSGroupedList(
      children: [
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.lock_shield),
          title: '隐私与安全',
          onTap: () => context.goToPrivacySettings(),
        ),
        IOSListTile(
          leading: _buildIcon(context, CupertinoIcons.info),
          title: '关于',
          subtitle: '版本信息和许可',
          onTap: () => context.goToAbout(),
        ),
      ],
    );
  }

  Widget _buildIcon(BuildContext context, IconData icon) {
    return SizedBox.square(
      dimension: 24,
      child: Icon(
        icon,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  /// 显示复制提示
  void _showCopiedToast(BuildContext context) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        Future.delayed(const Duration(seconds: 1), () {
          if (dialogContext.mounted && Navigator.of(dialogContext).canPop()) {
            Navigator.of(dialogContext).pop();
          }
        });
        final theme = Theme.of(dialogContext);
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    '已复制到剪贴板',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onInverseSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 显示帮助
  void _showHelp(BuildContext context) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('帮助'),
        content: const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            '欢迎使用阅读！\n\n'
            '主要功能:\n'
            '• 书源管理: 添加和管理书源\n'
            '• 书籍阅读: 支持多种格式\n'
            '• WebDAV 同步：阅读进度、书签、批注和配置\n'
            '• 替换规则: 净化内容\n'
            '• 主题定制: 个性化界面\n\n'
            '换机时请使用「备份与恢复」中的换机归档。',
            textAlign: TextAlign.left,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
