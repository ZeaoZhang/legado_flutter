import 'package:legado_ios/pages/rss/widgets/rss_action_sheet.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/share_helper.dart';

import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/pages/rss/widgets/rss_feed_subscription_sheet.dart';
import 'package:legado_ios/models/rss_source_preview_item.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/services/rss/opml_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/pages/rss/widgets/rss_import_preview_dialog.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/import_option_card.dart';

/// RSS订阅管理页面
/// iOS 原生风格设计
class RSSManagementScreen extends StatefulWidget {
  const RSSManagementScreen({super.key, this.importOnOpen = false});

  final bool importOnOpen;

  @override
  State<RSSManagementScreen> createState() => _RSSManagementScreenState();
}

class _RSSManagementScreenState extends State<RSSManagementScreen> {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );
  static const String _e2eRssFile = String.fromEnvironment(
    'LEGADO_E2E_RSS_SOURCE_FILE',
  );
  static const String _e2eRssJsonBase64 = String.fromEnvironment(
    'LEGADO_E2E_RSS_SOURCE_JSON_BASE64',
  );

  final TextEditingController _searchController = TextEditingController();
  final OpmlService _opmlService = OpmlService();
  bool _e2eImportScheduled = false;
  bool _isPreparingUrlImport = false;

  RSSManagementProvider get _provider => context.read<RSSManagementProvider>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = _provider;
      if (widget.importOnOpen) {
        _importRssSources(provider);
      }
      provider.initialize();
      _maybeStartE2eImport();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _maybeStartE2eImport() async {
    if (_e2eImportScheduled ||
        !_isE2eMode ||
        (_e2eRssFile.isEmpty && _e2eRssJsonBase64.isEmpty)) {
      return;
    }
    if (_provider.isLoading) {
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) {
          _maybeStartE2eImport();
        }
      });
      return;
    }

    _e2eImportScheduled = true;
    try {
      final content = _e2eRssJsonBase64.isNotEmpty
          ? utf8.decode(base64Decode(_e2eRssJsonBase64))
          : await File(_e2eRssFile).readAsString();
      final previewItems = await _provider.importWithPreview(content);
      if (!mounted || previewItems.isEmpty) {
        return;
      }
      await RssImportPreviewDialog.show(context, previewItems);
      if (mounted) {
        _provider.refresh();
      }
    } catch (_) {
      // Leave the page visible; import failures will be surfaced in follow-up checks.
    }
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Consumer<RSSManagementProvider>(
      builder: (context, provider, child) {
        return Scaffold(
          backgroundColor: backgroundColor,
          body: CustomScrollView(
            slivers: [
              // iOS 风格导航栏
              _buildNavigationBar(provider, backgroundColor),
              if (_isPreparingUrlImport)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CupertinoActivityIndicator(),
                        SizedBox(width: 8),
                        Text('正在下载和解析...'),
                      ],
                    ),
                  ),
                ),
              // 内容
              if (provider.isLoading)
                const SliverFillRemaining(
                  child: Center(child: CupertinoActivityIndicator(radius: 14)),
                )
              else if (provider.error != null)
                SliverFillRemaining(child: _buildErrorWidget(provider))
              else ...[
                // 统计栏
                SliverToBoxAdapter(child: _buildStatsBar(provider)),
                // 列表
                if (provider.rssSources.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildEmptyWidget(provider),
                  )
                else ...[
                  SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final source = provider.rssSources[index];
                      return _buildRssSourceItem(source, provider);
                    }, childCount: provider.rssSources.length),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 80)),
                ],
              ],
            ],
          ),
          floatingActionButton: provider.isSelecting
              ? null
              : Builder(
                  builder: (context) {
                    final scheme = Theme.of(context).colorScheme;
                    return FloatingActionButton(
                      heroTag: 'rss_fab',
                      tooltip: '添加订阅',
                      backgroundColor: scheme.onSurface,
                      foregroundColor: scheme.surface,
                      elevation: 0,
                      onPressed: () => _addRssSource(context),
                      child: const Icon(Icons.add),
                    );
                  },
                ),
          bottomNavigationBar: provider.isSelecting
              ? _buildSelectionBottomBar(provider)
              : null,
        );
      },
    );
  }

  Widget _buildNavigationBar(
    RSSManagementProvider provider,
    Color backgroundColor,
  ) {
    if (provider.isSelecting) {
      return CupertinoSliverNavigationBar(
        largeTitle: Text('已选择 ${provider.selectedCount} 项'),
        backgroundColor: backgroundColor,
        border: null,
        brightness: Theme.of(context).brightness,
        leading: _buildManagementAction(
          icon: CupertinoIcons.xmark,
          label: '退出批量选择',
          onPressed: provider.toggleSelection,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildManagementAction(
              icon: CupertinoIcons.checkmark_square,
              label: '全选',
              onPressed: provider.selectAll,
            ),
            _buildManagementAction(
              icon: CupertinoIcons.ellipsis_circle,
              label: '选择选项',
              onPressed: () => _showSelectionActionSheet(provider),
            ),
          ],
        ),
      );
    }

    return CupertinoSliverNavigationBar(
      largeTitle: const Text('RSS订阅管理'),
      backgroundColor: backgroundColor,
      border: null,
      brightness: Theme.of(context).brightness,
      leading: _buildManagementAction(
        icon: CupertinoIcons.back,
        label: '返回',
        onPressed: _navigateBackFromManagement,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildManagementAction(
            icon: CupertinoIcons.star,
            label: '查看收藏',
            onPressed: () => context.goToRssFavorites(),
          ),
          _buildManagementAction(
            icon: CupertinoIcons.search,
            label: '搜索订阅源',
            onPressed: () => _showSearchDialog(provider),
          ),
          _buildManagementAction(
            icon: CupertinoIcons.ellipsis_circle,
            label: '订阅菜单',
            onPressed: _isPreparingUrlImport
                ? null
                : () => _showMenuActionSheet(provider),
          ),
        ],
      ),
    );
  }

  Widget _buildManagementAction({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        onPressed: onPressed,
        child: Icon(icon, semanticLabel: label),
      ),
    );
  }

  void _navigateBackFromManagement() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.goHome(mainTabIndex: 2);
  }

  Widget _buildStatsBar(RSSManagementProvider provider) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '总计: ${provider.totalSources} | 已启用: ${provider.enabledSources}',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          if (provider.selectedGroup != null)
            InputChip(
              label: Text(
                provider.selectedGroup!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () => provider.setSelectedGroup(null),
              deleteButtonTooltipMessage: '清除分组筛选',
              onDeleted: () => provider.setSelectedGroup(null),
            ),
          if (provider.showEnabledOnly)
            InputChip(
              label: const Text('仅显示已启用'),
              onDeleted: () => provider.setShowEnabledOnly(false),
            ),
        ],
      ),
    );
  }

  Widget _buildRssSourceItem(RssSource source, RSSManagementProvider provider) {
    final tokens = AppColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isSelected = provider.selectedSources.contains(source.sourceUrl);

    return Slidable(
      key: ValueKey(source.sourceUrl),
      endActionPane: ActionPane(
        motion: const ScrollMotion(),
        extentRatio: 0.6,
        children: [
          // 登录选项（始终显示）
          SlidableAction(
            onPressed: (_) => _loginRssSource(source),
            backgroundColor: scheme.surfaceContainerHighest,
            foregroundColor: scheme.onSurface,
            icon: CupertinoIcons.person_crop_circle,
            label: '登录',
          ),
          SlidableAction(
            onPressed: (_) => _editRssSource(source),
            backgroundColor: scheme.onSurface,
            foregroundColor: scheme.surface,
            icon: CupertinoIcons.pencil,
            label: '编辑',
          ),
          SlidableAction(
            onPressed: (_) => _deleteRssSource(source, provider),
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
            icon: CupertinoIcons.trash,
            label: '删除',
          ),
        ],
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              if (provider.isSelecting) {
                provider.toggleSourceSelection(source.sourceUrl);
              } else {
                _editRssSource(source);
              }
            },
            onLongPress: () {
              if (!provider.isSelecting) {
                provider.toggleSelection();
                provider.selectSource(source.sourceUrl);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Row(
                children: [
                  // 选择框或图标
                  if (provider.isSelecting)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Icon(
                        isSelected
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        color: isSelected ? scheme.onSurface : scheme.outline,
                        size: 24,
                        semanticLabel: isSelected ? '已选择' : '未选择',
                      ),
                    )
                  else
                    Container(
                      width: 40,
                      height: 40,
                      margin: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: source.sourceIcon.isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                source.sourceIcon,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Icon(
                                      CupertinoIcons
                                          .antenna_radiowaves_left_right,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                      size: 20,
                                    ),
                              ),
                            )
                          : Icon(
                              CupertinoIcons.antenna_radiowaves_left_right,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              size: 20,
                            ),
                    ),
                  // 内容
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                source.sourceName,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: source.enabled
                                      ? null
                                      : scheme.onSurfaceVariant,
                                  decoration: source.enabled
                                      ? null
                                      : TextDecoration.lineThrough,
                                ),
                              ),
                            ),
                            // 登录标识（如果有 loginUrl）
                            if (source.loginUrl != null &&
                                source.loginUrl!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Icon(
                                  CupertinoIcons.person_crop_circle,
                                  size: 14,
                                  color: tokens.systemGray,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          source.sourceUrl,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (source.groupList.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: source.groupList.map((group) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  group,
                                  semanticsLabel: '分组：$group',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: scheme.onSurface),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // 操作按钮
                  if (!provider.isSelecting) ...[
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => _openRssSource(source),
                      child: Icon(
                        CupertinoIcons.arrow_up_right_square,
                        size: 22,
                        semanticLabel: '打开 ${source.sourceName}',
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    Semantics(
                      label: '启用 ${source.sourceName}',
                      child: CupertinoSwitch(
                        value: source.enabled,
                        onChanged: (value) =>
                            provider.enableSource(source.sourceUrl, value),
                        activeTrackColor: scheme.onSurface,
                        thumbColor: scheme.surface,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionBottomBar(RSSManagementProvider provider) {
    final tokens = AppColorTokens.of(context);
    return Container(
      padding: EdgeInsets.only(
        left: 8,
        right: 8,
        top: 8,
        bottom: MediaQuery.of(context).padding.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: tokens.secondaryBackground,
        border: Border(top: BorderSide(color: tokens.separator, width: 0.5)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        spacing: 4,
        runSpacing: 4,
        children: [
          _buildBottomBarButton(
            icon: CupertinoIcons.checkmark_circle,
            label: '启用',
            onTap: () => _enableSelectedSources(provider, true),
          ),
          _buildBottomBarButton(
            icon: CupertinoIcons.xmark_circle,
            label: '禁用',
            onTap: () => _enableSelectedSources(provider, false),
          ),
          _buildBottomBarButton(
            icon: CupertinoIcons.tag,
            label: '分组',
            onTap: () => _addGroupToSelected(provider),
          ),
          _buildBottomBarButton(
            icon: CupertinoIcons.share,
            label: '导出',
            onTap: () => _exportSelected(provider),
          ),
          _buildBottomBarButton(
            icon: CupertinoIcons.trash,
            label: '删除',
            color: tokens.error,
            onTap: () => _deleteSelected(provider),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBarButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    final buttonColor = color ?? Theme.of(context).colorScheme.onSurface;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      onPressed: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22, color: buttonColor),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 11, color: buttonColor)),
        ],
      ),
    );
  }

  Widget _buildEmptyWidget(RSSManagementProvider provider) {
    final filtered =
        provider.searchQuery.isNotEmpty ||
        provider.selectedGroup != null ||
        provider.showEnabledOnly;
    return Center(
      child: Builder(
        builder: (context) {
          final tokens = AppColorTokens.of(context);
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.antenna_radiowaves_left_right,
                size: 64,
                color: tokens.systemGray3,
              ),
              const SizedBox(height: 16),
              Text(
                filtered ? '未找到匹配的订阅源' : '暂无RSS订阅源',
                style: TextStyle(fontSize: 18, color: tokens.systemGray),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildErrorWidget(RSSManagementProvider provider) {
    final tokens = AppColorTokens.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 64,
            color: tokens.error,
          ),
          const SizedBox(height: 16),
          Text(
            '加载失败',
            style: TextStyle(fontSize: 18, color: tokens.systemGray),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              provider.error ?? '',
              style: TextStyle(fontSize: 14, color: tokens.systemGray),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
          CupertinoButton.filled(
            onPressed: () => provider.refresh(),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  // Action Sheets
  Future<void> _showMenuActionSheet(RSSManagementProvider provider) async {
    final action = await showRssActionSheet<String>(
      context,
      title: '订阅工具',
      children: const [
        RssSheetSection('管理'),
        RssSheetAction(
          value: 'select',
          label: '批量选择',
          icon: Icons.checklist_rounded,
        ),
        RssSheetAction(
          value: 'filter',
          label: '筛选',
          icon: Icons.filter_list_rounded,
        ),
        RssSheetAction(
          value: 'refresh',
          label: '刷新',
          icon: Icons.refresh_rounded,
        ),
        RssSheetAction(
          value: 'schedule',
          label: '自动刷新设置',
          icon: Icons.schedule_rounded,
        ),
        RssSheetSection('导入与备份'),
        RssSheetAction(
          value: 'import',
          label: '导入订阅',
          icon: Icons.file_download_outlined,
        ),
        RssSheetAction(
          value: 'importOpml',
          label: '导入 OPML',
          icon: Icons.file_download_outlined,
        ),
        RssSheetAction(
          value: 'export',
          label: '导出订阅',
          icon: Icons.upload_file_outlined,
        ),
        RssSheetAction(
          value: 'exportOpml',
          label: '导出 OPML',
          icon: Icons.upload_file_outlined,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'select':
        provider.toggleSelection();
      case 'filter':
        _showFilterDialog(provider);
      case 'refresh':
        provider.refresh();
      case 'schedule':
        context.goToRssAutoRefreshSettings();
      case 'import':
        _importRssSources(provider);
      case 'importOpml':
        _importFromOpml();
      case 'export':
        _exportRssSources(provider);
      case 'exportOpml':
        _exportToOpml();
    }
  }

  Future<void> _showSelectionActionSheet(RSSManagementProvider provider) async {
    final action = await showRssActionSheet<String>(
      context,
      title: '批量选择',
      children: const [
        RssSheetAction(
          value: 'invert',
          label: '反选',
          icon: Icons.flip_to_back_rounded,
        ),
        RssSheetAction(
          value: 'clear',
          label: '取消选择',
          icon: Icons.deselect_rounded,
        ),
      ],
    );
    if (!mounted) return;
    if (action == 'invert') provider.selectInverse();
    if (action == 'clear') provider.selectNone();
  }

  void _showSearchDialog(RSSManagementProvider provider) {
    _searchController.text = provider.searchQuery;
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('搜索订阅源'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CupertinoTextField(
            controller: _searchController,
            placeholder: '输入名称、URL或分组',
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            autofocus: true,
            cursorColor: Theme.of(context).colorScheme.onSurface,
            prefix: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Icon(
                CupertinoIcons.search,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => Navigator.pop(context),
            onChanged: (value) => provider.setSearchQuery(value),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            textStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
            ),
            onPressed: () {
              _searchController.clear();
              provider.setSearchQuery('');
              Navigator.pop(context);
            },
            child: const Text('清除'),
          ),
          CupertinoDialogAction(
            textStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
            ),
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _showFilterDialog(RSSManagementProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final tokens = AppColorTokens.of(context);
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.5,
          minHeight: 320,
          maxHeight: 480,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                // 顶部拖动条
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: tokens.systemGray3,
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
                // 标题栏
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          provider.clearFilters();
                          _searchController.clear();
                          Navigator.pop(context);
                        },
                        child: const Text('清除'),
                      ),
                      const Text(
                        '筛选',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(context),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                // 筛选选项
                Expanded(
                  child: ListView(
                    children: [
                      // 仅显示已启用
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('仅显示已启用'),
                            CupertinoSwitch(
                              value: provider.showEnabledOnly,
                              onChanged: (value) =>
                                  provider.setShowEnabledOnly(value),
                              activeTrackColor: tokens.success,
                            ),
                          ],
                        ),
                      ),
                      const Divider(),
                      // 分组筛选
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          '按分组筛选',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: tokens.systemGray,
                          ),
                        ),
                      ),
                      ...provider.availableGroups.map((group) {
                        final isSelected = provider.selectedGroup == group;
                        return CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            provider.setSelectedGroup(
                              isSelected ? null : group,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(child: Text(group)),
                                if (isSelected)
                                  Icon(
                                    CupertinoIcons.checkmark,
                                    color: tokens.primary,
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Navigation & Actions
  Future<void> _addRssSource(BuildContext context) async {
    final provider = context.read<RSSManagementProvider>();
    final result = await RssFeedSubscriptionSheet.show(context, provider);
    if (!context.mounted || result == null) return;
    switch (result.action) {
      case RssFeedSheetAction.open:
        context.goToRssArticleListScope(
          RssArticleListScope.source(result.source!),
        );
      case RssFeedSheetAction.import:
        await _importRssSources(provider);
      case RssFeedSheetAction.manual:
        final saved = await context.pushToRssSourceEdit();
        if (context.mounted && saved != null) await provider.refresh();
    }
  }

  /// 打开RSS源登录页面
  Future<void> _loginRssSource(RssSource source) async {
    if (source.loginUrl == null || source.loginUrl!.isEmpty) {
      // 显示对话框询问是否跳转编辑页面
      final result = await showCupertinoDialog<bool>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('未配置登录地址'),
          content: const Text('该订阅源尚未配置登录地址，是否前往编辑页面添加？'),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('去配置'),
            ),
          ],
        ),
      );

      if (result == true && mounted) {
        _editRssSource(source);
      }
      return;
    }

    final loginResult = await context.pushToSourceLogin(
      loginUrl: source.loginUrl!,
      baseUrl: source.sourceUrl,
      source: SourceLoginFlowHelper.rssLoginSource(source),
    );

    if (loginResult != null && loginResult.hasCredentials && mounted) {
      try {
        final saved = await SourceLoginFlowHelper.persistLoginResult(
          loginResult,
          sourceUrl: source.sourceUrl,
        );
        if (!saved) throw StateError('登录信息保存失败');

        if (mounted) _showMessage('Cookie 已保存，请返回订阅页确认登录状态');
      } catch (e) {
        if (mounted) _showMessage('Cookie保存失败: $e');
      }
    }
  }

  Future<void> _editRssSource(RssSource source) async {
    final result = await context.pushToRssSourceEdit(source);

    if (result != null && mounted) {
      context.read<RSSManagementProvider>().refresh();
    }
  }

  Future<void> _openRssSource(RssSource source) async {
    if (!mounted) return;

    AppLogger.instance.debug('[RSS] 打开RSS源: ${source.sourceName}');
    AppLogger.instance.debug('[RSS] singleUrl标志: ${source.singleUrl}');
    AppLogger.instance.debug('[RSS] sourceUrl: ${source.sourceUrl}');

    AppLogger.instance.debug('[RSS] 导航到RssArticlesPage');
    context.goToRssSplitView(source);
  }

  Future<void> _deleteRssSource(
    RssSource source,
    RSSManagementProvider provider,
  ) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除确认'),
        content: Text('确定要删除 "${source.sourceName}" 吗？'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await provider.deleteRssSource(source.sourceUrl);
        if (mounted) {
          _showMessage('删除成功');
        }
      } catch (e) {
        if (mounted) {
          _showMessage('删除失败: $e');
        }
      }
    }
  }

  Future<void> _deleteSelected(RSSManagementProvider provider) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('批量删除确认'),
        content: Text('确定要删除选中的 ${provider.selectedCount} 个订阅源吗？'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await provider.deleteSelectedSources();
        if (mounted) {
          _showMessage('删除成功');
        }
      } catch (e) {
        if (mounted) {
          _showMessage('删除失败: $e');
        }
      }
    }
  }

  Future<void> _enableSelectedSources(
    RSSManagementProvider provider,
    bool enabled,
  ) async {
    try {
      await provider.enableSelectedSources(enabled);
      if (mounted) {
        _showMessage(enabled ? '已启用选中的订阅源' : '已禁用选中的订阅源');
      }
    } catch (e) {
      if (mounted) {
        _showMessage('操作失败: $e');
      }
    }
  }

  Future<void> _addGroupToSelected(RSSManagementProvider provider) async {
    final controller = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('添加分组'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CupertinoTextField(
            controller: controller,
            placeholder: '输入分组名称',
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      try {
        await provider.addGroupToSelected(result);
        if (mounted) {
          _showMessage('已添加分组: $result');
        }
      } catch (e) {
        if (mounted) {
          _showMessage('添加分组失败: $e');
        }
      }
    }
  }

  Future<void> _importRssSources(RSSManagementProvider provider) async {
    final importMode = await showCupertinoModalPopup<String>(
      context: context,
      builder: (context) => _buildRssImportPanel(),
    );

    if (!mounted || importMode == null) return;

    if (importMode == 'json') {
      await _importFromJson(provider);
    } else if (importMode == 'url') {
      await _importFromUrl(provider);
    } else if (importMode == 'file') {
      await _importFromFile(provider);
    }
  }

  Widget _buildRssImportPanel() {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);
    final panelHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.62,
      minHeight: 360,
      maxHeight: 560,
      verticalMargin: 24,
    );

    return Material(
      color: Colors.transparent,
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 720,
                maxHeight: panelHeight,
              ),
              child: Material(
                color: tokens.cardBackground,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: tokens.separator.withValues(alpha: 0.35),
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 5,
                            decoration: BoxDecoration(
                              color: tokens.separator.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: tokens.info.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.rss_feed_rounded,
                                color: tokens.info,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '导入 RSS 订阅源',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '先预览订阅源，确认后再导入。',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: tokens.subtitleText,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton.filledTonal(
                              onPressed: () => Navigator.pop(context),
                              tooltip: '关闭导入方式选择',
                              icon: const Icon(Icons.close, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ImportOptionCard(
                          icon: CupertinoIcons.doc_on_clipboard,
                          title: '粘贴 JSON',
                          description: '适合直接导入分享文本、备份片段或复制后的 RSS 源配置。',
                          color: tokens.primary,
                          trailingLabel: '预览',
                          onTap: () => Navigator.pop(context, 'json'),
                        ),
                        const SizedBox(height: 12),
                        ImportOptionCard(
                          icon: CupertinoIcons.link,
                          title: '输入 URL',
                          description:
                              '用于社区分享链接、静态 JSON 和聚合配置。普通 RSS 或 Atom 地址建议直接添加订阅。',
                          color: tokens.info,
                          trailingLabel: '预览',
                          onTap: () => Navigator.pop(context, 'url'),
                        ),
                        const SizedBox(height: 12),
                        ImportOptionCard(
                          icon: CupertinoIcons.folder,
                          title: '选择文件',
                          description:
                              '读取本地 JSON 或 TXT 文件，适合离线迁移、同步备份和手工整理后的配置。',
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          trailingLabel: '预览',
                          onTap: () => Navigator.pop(context, 'file'),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.info.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '迁移 OPML 订阅列表，请选择更多菜单中的“导入 OPML”。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.info,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _importFromJson(RSSManagementProvider provider) async {
    final controller = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) {
        final mediaQuery = MediaQuery.of(context);
        final availableHeight =
            mediaQuery.size.height - mediaQuery.padding.vertical - 220;
        final inputHeight = availableHeight > 220
            ? 220.0
            : (availableHeight < 120 ? 120.0 : availableHeight);

        return CupertinoAlertDialog(
          title: const Text('粘贴 JSON'),
          content: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: SizedBox(
              height: inputHeight,
              child: CupertinoTextField(
                controller: controller,
                maxLines: null,
                expands: true,
                placeholder: '粘贴JSON格式的订阅源数据',
                placeholderStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlignVertical: TextAlignVertical.top,
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('下一步'),
            ),
          ],
        );
      },
    );

    if (result != null && result.isNotEmpty) {
      try {
        final previewItems = await provider.importWithPreview(result);

        if (!mounted) return;

        if (previewItems.isEmpty) {
          _showMessage('没有找到有效的订阅源');
          return;
        }

        await RssImportPreviewDialog.show(context, previewItems);

        if (mounted) {
          provider.refresh();
        }
      } catch (e) {
        if (mounted) {
          _showMessage('解析失败: $e');
        }
      }
    }
  }

  Future<void> _importFromUrl(RSSManagementProvider provider) async {
    if (_isPreparingUrlImport) return;
    var url = '';
    var submitted = false;

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) {
        final tokens = AppColorTokens.of(context);
        return CupertinoAlertDialog(
          title: const Text('输入 URL'),
          content: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              children: [
                Text(
                  '支持 Legado 分享链接、WebDAV 静态 JSON、聚合配置等',
                  style: TextStyle(fontSize: 12, color: tokens.systemGray),
                ),
                const SizedBox(height: 8),
                CupertinoTextField(
                  onChanged: (value) => url = value,
                  placeholder: 'https://example.com/rss_sources.json',
                  placeholderStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              onPressed: () {
                if (submitted) return;
                final value = url.trim();
                if (value.isEmpty) {
                  return;
                }
                if (!value.startsWith('http://') &&
                    !value.startsWith('https://')) {
                  return;
                }
                submitted = true;
                Navigator.pop(context, value);
              },
              child: const Text('下一步'),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || _isPreparingUrlImport) return;

    try {
      setState(() => _isPreparingUrlImport = true);
      final List<RssSourcePreviewItem> previewItems;
      try {
        previewItems = await provider.importWithPreview(result);
      } finally {
        if (mounted) setState(() => _isPreparingUrlImport = false);
      }
      if (!mounted) return;

      if (previewItems.isEmpty) {
        _showMessage('没有找到有效的订阅源');
        return;
      }

      await RssImportPreviewDialog.show(context, previewItems);

      if (mounted) {
        provider.refresh();
      }
    } catch (e) {
      if (mounted) {
        _showMessage('解析失败: $e');
      }
    }
  }

  Future<void> _importFromFile(RSSManagementProvider provider) async {
    try {
      final platform = Theme.of(context).platform;
      final isDesktop =
          platform == TargetPlatform.macOS ||
          platform == TargetPlatform.windows ||
          platform == TargetPlatform.linux;

      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'txt'],
        allowMultiple: false,
        withData: !isDesktop,
      );

      if (result == null || result.files.isEmpty) {
        return;
      }

      final selectedFile = result.files.first;
      String? content;
      if (selectedFile.path != null) {
        content = await File(selectedFile.path!).readAsString();
      } else if (selectedFile.bytes != null) {
        content = utf8.decode(selectedFile.bytes!);
      }

      if (content == null || content.trim().isEmpty) {
        _showMessage('文件内容为空或无法读取');
        return;
      }

      final previewItems = await provider.importWithPreview(content);

      if (!mounted) return;

      if (previewItems.isEmpty) {
        _showMessage('没有找到有效的订阅源');
        return;
      }

      await RssImportPreviewDialog.show(context, previewItems);

      if (mounted) {
        provider.refresh();
      }
    } catch (e) {
      if (mounted) {
        _showMessage('解析失败: $e');
      }
    }
  }

  Future<void> _exportRssSources(RSSManagementProvider provider) async {
    final jsonString = provider.exportRssSources();

    await showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final tokens = AppColorTokens.of(context);
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.6,
          minHeight: 320,
          maxHeight: 560,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: tokens.systemGray3,
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '导出RSS订阅源',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(context),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      jsonString,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportSelected(RSSManagementProvider provider) async {
    if (provider.selectedCount == 0) {
      _showMessage('请先选择要导出的订阅源');
      return;
    }

    final jsonString = provider.exportSelectedSources();

    await showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final tokens = AppColorTokens.of(context);
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.6,
          minHeight: 320,
          maxHeight: 560,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: tokens.systemGray3,
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '导出选中的订阅源 (${provider.selectedCount}个)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(context),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      jsonString,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportToOpml() async {
    try {
      final raw = jsonDecode(_provider.exportRssSources());
      final sources = (raw is List)
          ? raw
                .whereType<Map>()
                .map((e) => RssSource.fromJson(e.cast<String, dynamic>()))
                .toList()
          : <RssSource>[];

      if (sources.isEmpty) {
        _showMessage('没有可导出的源');
        return;
      }

      final opmlContent = _opmlService.exportToOpml(sources);

      final directory = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${directory.path}/legado_rss_sources_$timestamp.opml');
      await file.writeAsString(opmlContent);

      if (!mounted) return;
      final shared = await ShareHelper.shareFile(
        file.path,
        context: context,
        subject: 'Legado RSS 订阅列表',
        text: '导出 ${sources.length} 个 RSS 源',
      );
      if (!mounted || !shared) return;

      _showMessage('已导出 ${sources.length} 个源');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RSS] OPML 导出失败', e, stackTrace);
      _showMessage('导出失败: $e');
    }
  }

  Future<void> _importFromOpml() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['opml', 'xml'],
        allowMultiple: false,
      );

      if (result == null || result.files.isEmpty) return;

      final path = result.files.single.path;
      if (path == null) {
        _showMessage('无法读取文件');
        return;
      }

      final file = File(path);
      final content = await file.readAsString();

      if (!_opmlService.isValidOpml(content)) {
        _showMessage('无效的 OPML 文件格式');
        return;
      }

      final sources = _opmlService.importFromOpml(content);

      if (sources.isEmpty) {
        _showMessage('OPML 文件中没有找到有效的 RSS 源');
        return;
      }

      if (!mounted) return;

      final confirmed = await showCupertinoDialog<bool>(
        context: context,
        builder: (context) {
          final tokens = AppColorTokens.of(context);
          return CupertinoAlertDialog(
            title: const Text('确认导入'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('发现 ${sources.length} 个 RSS 源：'),
                const SizedBox(height: 12),
                ...sources
                    .take(5)
                    .map(
                      (s) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• ${s.sourceName}',
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    ),
                if (sources.length > 5)
                  Text(
                    '...以及其他 ${sources.length - 5} 个源',
                    style: TextStyle(color: tokens.systemGray, fontSize: 14),
                  ),
              ],
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('导入'),
              ),
            ],
          );
        },
      );

      if (confirmed != true) return;

      await _provider.importRssSources(sources);

      _showMessage('成功导入 ${sources.length} 个源');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RSS] OPML 导入失败', e, stackTrace);
      _showMessage('导入失败: $e');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}
