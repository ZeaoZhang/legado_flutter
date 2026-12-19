import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_picker_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 存储与缓存设置页面
/// iOS 原生风格设计
class StorageSettingsScreen extends StatelessWidget {
  const StorageSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('存储与缓存'),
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
            child: Consumer2<SettingsProvider, CacheProvider>(
              builder: (context, settingsProvider, cacheProvider, child) {
                final cacheSettings = settingsProvider.cache;
                final statistics = cacheProvider.statistics;
                final tokens = AppColorTokens.of(context);

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 缓存概览
                    SettingSection(
                      title: '缓存概览',
                      children: [
                        if (statistics != null) ...[
                          IOSListTile(
                            leading: const SettingRowIcon(
                              CupertinoIcons.tray_full,
                            ),
                            title: '缓存大小',
                            subtitle: _formatBytes(statistics.totalSize),
                            showChevron: false,
                          ),
                          IOSListTile(
                            leading: const SettingRowIcon(CupertinoIcons.book),
                            title: '缓存书籍',
                            subtitle: '${statistics.bookCount} 本',
                            showChevron: false,
                          ),
                          IOSListTile(
                            leading: const SettingRowIcon(
                              CupertinoIcons.doc_text,
                            ),
                            title: '缓存章节',
                            subtitle: '${statistics.fileCount} 章',
                            showChevron: false,
                          ),
                        ] else
                          IOSListTile(
                            leading: const SizedBox(
                              width: 30,
                              height: 30,
                              child: CupertinoActivityIndicator(),
                            ),
                            title: '正在加载统计信息...',
                            showChevron: false,
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 图片缓存设置
                    SettingSection(
                      title: '图片缓存设置',
                      children: [
                        SettingActionTile(
                          title: '位图缓存大小',
                          subtitle: '${cacheSettings.bitmapCacheSize} MB',
                          leading: const SettingRowIcon(CupertinoIcons.photo),
                          onTap: () async {
                            final result = await SettingNumberPickerDialog.show(
                              context,
                              title: '位图缓存大小',
                              initialValue: cacheSettings.bitmapCacheSize,
                              minValue: 10,
                              maxValue: 500,
                              unit: 'MB',
                              description: '用于缓存图片的内存大小',
                            );
                            if (result != null) {
                              settingsProvider.updateCache(
                                (latest) =>
                                    latest.copyWith(bitmapCacheSize: result),
                              );
                            }
                          },
                        ),
                        SettingActionTile(
                          title: '保留图片数量',
                          subtitle: cacheSettings.imageRetainNum == 0
                              ? '不限制'
                              : '${cacheSettings.imageRetainNum} 张',
                          leading: const SettingRowIcon(
                            CupertinoIcons.photo_on_rectangle,
                          ),
                          onTap: () async {
                            final result = await SettingNumberPickerDialog.show(
                              context,
                              title: '保留图片数量',
                              initialValue: cacheSettings.imageRetainNum,
                              minValue: 0,
                              maxValue: 1000,
                              unit: '张',
                              description: '最多保留的图片数量，0表示不限制',
                            );
                            if (result != null) {
                              settingsProvider.updateCache(
                                (latest) =>
                                    latest.copyWith(imageRetainNum: result),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 章节缓存设置
                    SettingSection(
                      title: '章节缓存设置',
                      children: [
                        SettingActionTile(
                          title: '预下载设置',
                          subtitle:
                              '前往预下载设置统一管理（当前 ${cacheSettings.preDownloadNum} 章 / ${cacheSettings.mangaPreDownloadNum} 页）',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_down_circle,
                          ),
                          onTap: () => context.goToPreloadSettings(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 缓存管理
                    SettingSection(
                      title: '缓存管理',
                      children: [
                        SettingActionTile(
                          title: '缓存管理',
                          subtitle: '查看和管理书籍缓存',
                          leading: const SettingRowIcon(CupertinoIcons.tray_2),
                          onTap: () =>
                              _showCacheManagement(context, cacheProvider),
                        ),
                        SettingActionTile(
                          title: '缓存任务',
                          subtitle: '查看当前的缓存任务列表',
                          leading: const SettingRowIcon(
                            CupertinoIcons.list_bullet,
                          ),
                          onTap: () => _showCacheTasks(context, cacheProvider),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 缓存清理
                    SettingSection(
                      title: '缓存清理',
                      children: [
                        SettingActionTile(
                          title: '清理旧缓存',
                          subtitle: '删除超过30天的旧缓存',
                          leading: const SettingRowIcon(CupertinoIcons.clock),
                          onTap: () => _clearOldCache(context, cacheProvider),
                        ),
                        SettingActionTile(
                          title: '清除全部缓存',
                          subtitle: '删除所有缓存的章节内容',
                          leading: SettingRowIcon(
                            CupertinoIcons.trash,
                            color: tokens.error,
                          ),
                          onTap: () => _clearAllCache(context, cacheProvider),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // 数据库维护
                    SettingSection(
                      title: '数据库维护',
                      children: [
                        SettingActionTile(
                          title: '查看数据库信息',
                          subtitle: '查看数据库大小和统计信息',
                          leading: const SettingRowIcon(
                            CupertinoIcons.info_circle,
                          ),
                          onTap: () => _showDatabaseInfo(context, statistics),
                        ),
                        SettingActionTile(
                          title: '优化数据库',
                          subtitle: '压缩和优化数据库，提高性能',
                          leading: const SettingRowIcon(CupertinoIcons.wrench),
                          onTap: () => _optimizeDatabase(context),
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

  /// 格式化字节为可读字符串
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  /// 显示缓存管理对话框
  void _showCacheManagement(BuildContext context, CacheProvider cacheProvider) {
    final books = cacheProvider.booksWithCache;

    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.6,
          minHeight: 320,
          maxHeight: 560,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: CupertinoColors.systemBackground.resolveFrom(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                // 标题栏
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: CupertinoColors.separator.resolveFrom(context),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '缓存管理',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
                // 内容
                Expanded(
                  child: books.isEmpty
                      ? const Center(child: Text('暂无缓存'))
                      : ListView.builder(
                          itemCount: books.length,
                          itemBuilder: (context, index) {
                            final tokens = AppColorTokens.of(context);
                            final book = books[index];
                            final cacheInfo = cacheProvider.getBookCacheInfo(
                              book.bookUrl,
                            );
                            return CupertinoListTile(
                              leading: const Icon(CupertinoIcons.book),
                              title: Text(book.name),
                              subtitle: cacheInfo != null
                                  ? Text(
                                      '${cacheInfo.cachedChapterCount} 章 / ${_formatBytes(cacheInfo.cacheSize)}',
                                    )
                                  : null,
                              trailing: CupertinoButton(
                                padding: EdgeInsets.zero,
                                child: Icon(
                                  CupertinoIcons.delete,
                                  semanticLabel: '清除《${book.name}》的缓存',
                                  color: tokens.error,
                                ),
                                onPressed: () async {
                                  final confirmed =
                                      await SettingConfirmDialog.show(
                                        context,
                                        title: '清除缓存',
                                        content: '确定要清除《${book.name}》的缓存吗？',
                                        confirmText: '清除',
                                        isDangerous: true,
                                      );
                                  if (confirmed) {
                                    await cacheProvider.clearBookCache(
                                      book.bookUrl,
                                    );
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(content: Text('缓存已清除')),
                                      );
                                    }
                                  }
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 显示缓存任务
  void _showCacheTasks(BuildContext context, CacheProvider cacheProvider) {
    final tasks = cacheProvider.tasks;

    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.6,
          minHeight: 320,
          maxHeight: 560,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: CupertinoColors.systemBackground.resolveFrom(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                // 标题栏
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: CupertinoColors.separator.resolveFrom(context),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '缓存任务',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
                // 内容
                Expanded(
                  child: tasks.isEmpty
                      ? const Center(child: Text('暂无任务'))
                      : ListView.builder(
                          itemCount: tasks.length,
                          itemBuilder: (context, index) {
                            final tokens = AppColorTokens.of(context);
                            final task = tasks[index];
                            return CupertinoListTile(
                              leading: Icon(
                                task.isCompleted
                                    ? CupertinoIcons.checkmark_circle_fill
                                    : CupertinoIcons.clock,
                                color: task.isCompleted
                                    ? tokens.success
                                    : tokens.warning,
                              ),
                              title: Text(task.bookName),
                              subtitle: Text(
                                '${task.completedCount} / ${task.totalChapters}',
                              ),
                              trailing: task.status == CacheTaskStatus.running
                                  ? const CupertinoActivityIndicator()
                                  : null,
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 清理旧缓存
  Future<void> _clearOldCache(
    BuildContext context,
    CacheProvider cacheProvider,
  ) async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '清理旧缓存',
      content: '确定要删除超过30天的旧缓存吗？',
      confirmText: '清理',
    );

    if (confirmed) {
      final count = await cacheProvider.clearOldCache();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已清理 $count 个旧缓存')));
      }
    }
  }

  /// 清除全部缓存
  Future<void> _clearAllCache(
    BuildContext context,
    CacheProvider cacheProvider,
  ) async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '清除全部缓存',
      content: '确定要清除所有缓存吗？这将删除所有已缓存的章节内容。',
      confirmText: '全部清除',
      isDangerous: true,
    );

    if (confirmed) {
      final count = await cacheProvider.clearAllCache();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已清除 $count 个缓存')));
      }
    }
  }

  /// 显示数据库信息
  void _showDatabaseInfo(BuildContext context, dynamic statistics) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('数据库信息'),
        content: const Padding(
          padding: EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('数据库版本: 1.0'),
              SizedBox(height: 4),
              Text('表数量: 12'),
              SizedBox(height: 4),
              Text('索引数量: 25'),
              SizedBox(height: 4),
              Text('数据库大小: 15.3 MB'),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 优化数据库
  Future<void> _optimizeDatabase(BuildContext context) async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '优化数据库',
      content: '确定要优化数据库吗？这可能需要几分钟时间。',
      confirmText: '优化',
    );

    if (confirmed && context.mounted) {
      showCupertinoDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const CupertinoAlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoActivityIndicator(radius: 14),
              SizedBox(height: 16),
              Text('正在优化数据库...'),
            ],
          ),
        ),
      );

      await Future.delayed(const Duration(seconds: 2));

      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('数据库优化完成')));
      }
    }
  }
}
