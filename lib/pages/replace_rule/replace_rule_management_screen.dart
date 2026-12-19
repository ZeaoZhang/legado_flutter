import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:legado_ios/providers/replace_rule_provider.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 替换规则管理页面
/// iOS 原生风格设计
class ReplaceRuleManagementScreen extends StatefulWidget {
  const ReplaceRuleManagementScreen({super.key});

  @override
  State<ReplaceRuleManagementScreen> createState() =>
      _ReplaceRuleManagementScreenState();
}

class _ReplaceRuleManagementScreenState
    extends State<ReplaceRuleManagementScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ReplaceRuleProvider>().initialize();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Consumer<ReplaceRuleProvider>(
      builder: (context, provider, child) {
        return Scaffold(
          backgroundColor: backgroundColor,
          body: CustomScrollView(
            slivers: [
              // iOS 风格导航栏
              _buildNavigationBar(context, provider, backgroundColor),
              // 统计栏
              if (!provider.isLoading && provider.error == null)
                SliverToBoxAdapter(child: _buildStatsBar(provider, isDark)),
              // 内容
              if (provider.isLoading)
                const SliverFillRemaining(
                  child: Center(child: CupertinoActivityIndicator(radius: 14)),
                )
              else if (provider.error != null)
                SliverFillRemaining(child: _buildErrorWidget(provider, isDark))
              else if (provider.replaceRules.isEmpty)
                SliverFillRemaining(child: _buildEmptyWidget(isDark))
              else
                _buildRulesList(provider, isDark),
            ],
          ),
          // 添加按钮
          floatingActionButton: provider.isSelecting
              ? null
              : Builder(
                  builder: (context) {
                    final scheme = Theme.of(context).colorScheme;
                    return FloatingActionButton(
                      heroTag: 'replace_rule_fab',
                      tooltip: '添加替换规则',
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      onPressed: () => _addReplaceRule(context),
                      child: const Icon(CupertinoIcons.add),
                    );
                  },
                ),
          // 选择模式底部操作栏
          bottomNavigationBar: provider.isSelecting
              ? _buildSelectionBottomBar(provider, isDark)
              : null,
        );
      },
    );
  }

  Widget _buildNavigationBar(
    BuildContext context,
    ReplaceRuleProvider provider,
    Color backgroundColor,
  ) {
    if (provider.isSelecting) {
      return CupertinoSliverNavigationBar(
        largeTitle: Text('已选择 ${provider.selectedCount} 项'),
        backgroundColor: backgroundColor,
        border: null,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => provider.toggleSelection(),
          child: const Icon(CupertinoIcons.xmark, semanticLabel: '取消选择'),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => provider.selectAll(),
              child: const Icon(
                CupertinoIcons.checkmark_square,
                semanticLabel: '全选',
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _showSelectionActionsSheet(provider),
              child: const Icon(
                CupertinoIcons.ellipsis_circle,
                semanticLabel: '批量操作',
              ),
            ),
          ],
        ),
      );
    }

    return CupertinoSliverNavigationBar(
      largeTitle: const Text('替换规则管理'),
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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => _showSearchDialog(provider),
            child: const Icon(CupertinoIcons.search, semanticLabel: '搜索规则'),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => _showFilterDialog(provider),
            child: const Icon(
              CupertinoIcons.line_horizontal_3_decrease,
              semanticLabel: '筛选规则',
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => _showMoreActionsSheet(provider),
            child: const Icon(
              CupertinoIcons.ellipsis_circle,
              semanticLabel: '替换规则操作',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsBar(ReplaceRuleProvider provider, bool isDark) {
    final tokens = AppColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final Widget summaryText = Text(
      '总计: ${provider.totalRules} | 已启用: ${provider.enabledRules}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, color: tokens.systemGray),
    );
    final Widget? selectedGroupChip = provider.selectedGroup == null
        ? null
        : CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => provider.setSelectedGroup(null),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        provider.selectedGroup!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    CupertinoIcons.xmark_circle_fill,
                    semanticLabel: '清除分组筛选',
                    size: 14,
                    color: scheme.onPrimaryContainer,
                  ),
                ],
              ),
            ),
          );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5)),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool stackContent =
              selectedGroupChip != null && constraints.maxWidth < 420;

          if (stackContent) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                summaryText,
                const SizedBox(height: 8),
                selectedGroupChip,
              ],
            );
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: summaryText),
              if (selectedGroupChip != null) ...[
                const SizedBox(width: 8),
                selectedGroupChip,
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildRulesList(ReplaceRuleProvider provider, bool isDark) {
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final rule = provider.replaceRules[index];
        return _buildReplaceRuleItem(rule, provider, index, isDark);
      }, childCount: provider.replaceRules.length),
    );
  }

  Widget _buildReplaceRuleItem(
    ReplaceRule rule,
    ReplaceRuleProvider provider,
    int index,
    bool isDark,
  ) {
    final tokens = AppColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isSelected = provider.selectedRules.contains(rule.id);

    return Slidable(
      key: ValueKey(rule.id),
      endActionPane: ActionPane(
        motion: const ScrollMotion(),
        extentRatio: 0.6,
        children: [
          SlidableAction(
            onPressed: (_) => _testReplaceRule(rule, provider),
            backgroundColor: tokens.success,
            foregroundColor: Colors.black,
            icon: CupertinoIcons.play_arrow_solid,
            label: '测试',
          ),
          SlidableAction(
            onPressed: (_) => _editReplaceRule(rule),
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            icon: CupertinoIcons.pencil,
            label: '编辑',
          ),
          SlidableAction(
            onPressed: (_) => _deleteReplaceRule(rule, provider),
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
            icon: CupertinoIcons.trash,
            label: '删除',
          ),
        ],
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(10),
          border: isSelected
              ? Border.all(color: tokens.primary, width: 2)
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              if (provider.isSelecting) {
                provider.toggleRuleSelection(rule.id);
              } else {
                _editReplaceRule(rule);
              }
            },
            onLongPress: () {
              if (!provider.isSelecting) {
                provider.toggleSelection();
                provider.selectRule(rule.id);
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final bool isCompact =
                      !provider.isSelecting && constraints.maxWidth < 460;

                  final Widget leading = provider.isSelecting
                      ? Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Icon(
                            isSelected
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.circle,
                            semanticLabel: isSelected ? '已选择' : '未选择',
                            color: isSelected
                                ? tokens.primary
                                : tokens.systemGray3,
                            size: 24,
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: _buildIcon(
                            CupertinoIcons.arrow_2_squarepath,
                            rule.isEnabled ? tokens.primary : tokens.systemGray,
                          ),
                        );

                  final Widget info = LayoutBuilder(
                    builder: (context, constraints) {
                      final bool compactInfo =
                          constraints.maxWidth <
                          260 * MediaQuery.textScalerOf(context).scale(11) / 11;
                      final Widget regexChip = Container(
                        margin: compactInfo
                            ? const EdgeInsets.only(top: 6)
                            : const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.warning.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '正则',
                          semanticsLabel: '正则表达式规则',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: scheme.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                      );

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (compactInfo)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rule.name,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                    color: rule.isEnabled
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.onSurface
                                        : tokens.systemGray,
                                    decoration: rule.isEnabled
                                        ? null
                                        : TextDecoration.lineThrough,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (rule.isRegex) regexChip,
                              ],
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    rule.name,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      color: rule.isEnabled
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.onSurface
                                          : tokens.systemGray,
                                      decoration: rule.isEnabled
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (rule.isRegex) regexChip,
                              ],
                            ),
                          const SizedBox(height: 4),
                          Text(
                            '匹配: ${rule.pattern}',
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: tokens.systemGray,
                            ),
                            maxLines: compactInfo ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '替换: ${rule.replacement.isEmpty ? "(空)" : rule.replacement}',
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: tokens.systemGray,
                            ),
                            maxLines: compactInfo ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (rule.ruleGroup != null) ...[
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.systemGray5,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 220,
                                ),
                                child: Text(
                                  rule.ruleGroup!,
                                  maxLines: compactInfo ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: tokens.systemGray,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  );

                  final Widget? trailingSwitch = provider.isSelecting
                      ? null
                      : Semantics(
                          label: '启用${rule.name}',
                          child: CupertinoSwitch(
                            value: rule.isEnabled,
                            activeTrackColor: tokens.success,
                            onChanged: (value) =>
                                provider.enableRule(rule.id, value),
                          ),
                        );

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            leading,
                            Expanded(child: info),
                          ],
                        ),
                        if (trailingSwitch != null) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: trailingSwitch,
                          ),
                        ],
                      ],
                    );
                  }

                  return Row(
                    children: [
                      leading,
                      Expanded(child: info),
                      ?trailingSwitch,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionBottomBar(ReplaceRuleProvider provider, bool isDark) {
    final tokens = AppColorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        border: Border(top: BorderSide(color: tokens.separator, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              _buildBottomBarButton(
                icon: CupertinoIcons.checkmark_circle,
                label: '启用',
                color: tokens.success,
                onTap: () => _enableSelectedRules(provider, true),
              ),
              _buildBottomBarButton(
                icon: CupertinoIcons.xmark_circle,
                label: '禁用',
                color: tokens.warning,
                onTap: () => _enableSelectedRules(provider, false),
              ),
              _buildBottomBarButton(
                icon: CupertinoIcons.tag,
                label: '分组',
                color: tokens.primary,
                onTap: () => _setGroupForSelected(provider),
              ),
              _buildBottomBarButton(
                icon: CupertinoIcons.arrow_up_to_line,
                label: '置顶',
                color: tokens.primary,
                onTap: () => _moveSelectedToTop(provider),
              ),
              _buildBottomBarButton(
                icon: CupertinoIcons.share,
                label: '导出',
                color: tokens.primary,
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
        ),
      ),
    );
  }

  Widget _buildBottomBarButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        onPressed: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 12, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyWidget(bool isDark) {
    final tokens = AppColorTokens.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            CupertinoIcons.arrow_2_squarepath,
            size: 64,
            color: tokens.systemGray3,
          ),
          const SizedBox(height: 16),
          Text(
            '暂无替换规则',
            style: TextStyle(fontSize: 18, color: tokens.systemGray),
          ),
          const SizedBox(height: 8),
          Text(
            '点击右下角 + 添加替换规则',
            style: TextStyle(fontSize: 14, color: tokens.systemGray2),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorWidget(ReplaceRuleProvider provider, bool isDark) {
    final tokens = AppColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 64,
            color: tokens.error.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 16),
          Text(
            '加载失败',
            style: TextStyle(
              fontSize: 18,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            provider.error ?? '未知错误',
            style: TextStyle(fontSize: 14, color: tokens.systemGray),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          CupertinoButton(
            color: scheme.primary,
            foregroundColor: scheme.onPrimary,
            onPressed: () => provider.refresh(),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildIcon(IconData icon, Color color) {
    final background = Color.alphaBlend(
      color,
      AppColorTokens.of(context).cardBackground,
    );
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(
        icon,
        color: background.computeLuminance() > 0.179
            ? Colors.black
            : Colors.white,
        size: 18,
      ),
    );
  }

  /// 统一计算对话框内容最大高度，避免长文本和键盘导致溢出
  double _resolveDialogContentHeight(
    BuildContext context, {
    double factor = 0.42,
    double minHeight = 180,
    double maxHeight = 340,
  }) {
    return ResponsiveUtils.resolvePanelHeight(
      context,
      factor: factor,
      minHeight: minHeight,
      maxHeight: maxHeight,
      verticalMargin: 96,
    );
  }

  // ========== Action Sheets ==========

  void _showMoreActionsSheet(ReplaceRuleProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              provider.toggleSelection();
            },
            child: const Text('批量选择'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _showTestDialog(provider);
            },
            child: const Text('测试规则'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _importReplaceRules(provider);
            },
            child: const Text('导入规则'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _exportReplaceRules(provider);
            },
            child: const Text('导出规则'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              provider.refresh();
            },
            child: const Text('刷新'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  void _showSelectionActionsSheet(ReplaceRuleProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              provider.selectInverse();
            },
            child: const Text('反选'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              provider.selectNone();
            },
            child: const Text('取消选择'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  // ========== Dialogs ==========

  void _showSearchDialog(ReplaceRuleProvider provider) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('搜索替换规则'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CupertinoTextField(
            controller: _searchController,
            placeholder: '输入规则名称、模式或分组',
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            autofocus: true,
            onChanged: (value) => provider.setSearchQuery(value),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              _searchController.clear();
              provider.setSearchQuery('');
              Navigator.pop(context);
            },
            child: const Text('清除'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _showFilterDialog(ReplaceRuleProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('筛选替换规则'),
        message: Column(
          children: [
            // 启用筛选开关
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final Widget filterSwitch = Semantics(
                    label: '仅显示已启用',
                    child: CupertinoSwitch(
                      value: provider.showEnabledOnly,
                      onChanged: (value) {
                        provider.setShowEnabledOnly(value);
                      },
                    ),
                  );

                  if (constraints.maxWidth < 220) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('仅显示已启用'),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: filterSwitch,
                        ),
                      ],
                    );
                  }

                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(child: Text('仅显示已启用')),
                      const SizedBox(width: 8),
                      filterSwitch,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
        actions: [
          // 分组选项
          ...provider.availableGroups.map(
            (group) => CupertinoActionSheetAction(
              onPressed: () {
                provider.setSelectedGroup(group);
                Navigator.pop(context);
              },
              child: Builder(
                builder: (context) {
                  final tokens = AppColorTokens.of(context);
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (provider.selectedGroup == group)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Icon(
                            CupertinoIcons.checkmark,
                            size: 18,
                            color: tokens.primary,
                          ),
                        ),
                      Flexible(
                        child: Text(
                          group,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: provider.selectedGroup == group
                                ? tokens.primary
                                : null,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              provider.clearFilters();
              Navigator.pop(context);
            },
            child: const Text('清除筛选'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ),
    );
  }

  void _showTestDialog(ReplaceRuleProvider provider) {
    final testTextController = TextEditingController();
    ReplaceRule? selectedRule;

    showCupertinoDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final double dialogContentHeight = _resolveDialogContentHeight(
            context,
            factor: 0.4,
            minHeight: 180,
            maxHeight: 320,
          );

          return CupertinoAlertDialog(
            title: const Text('测试替换规则'),
            content: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: dialogContentHeight),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      // 规则选择
                      CupertinoButton(
                        minimumSize: const Size(44, 44),
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          showCupertinoModalPopup(
                            context: context,
                            builder: (popupContext) => CupertinoActionSheet(
                              title: const Text('选择规则'),
                              actions: provider.replaceRules
                                  .map(
                                    (rule) => CupertinoActionSheetAction(
                                      onPressed: () {
                                        setState(() => selectedRule = rule);
                                        Navigator.pop(popupContext);
                                      },
                                      child: Text(
                                        rule.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              cancelButton: CupertinoActionSheetAction(
                                onPressed: () => Navigator.pop(popupContext),
                                child: const Text('取消'),
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: CupertinoColors.systemGrey6.resolveFrom(
                              context,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final ruleText = Text(
                                selectedRule?.name ?? '点击选择规则',
                                maxLines: constraints.maxWidth < 220 ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selectedRule != null
                                      ? CupertinoColors.label
                                      : CupertinoColors.placeholderText,
                                ),
                              );
                              const arrowIcon = Icon(
                                CupertinoIcons.chevron_down,
                                size: 16,
                                color: CupertinoColors.systemGrey,
                              );

                              if (constraints.maxWidth < 220) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ruleText,
                                    const SizedBox(height: 8),
                                    const Align(
                                      alignment: Alignment.centerRight,
                                      child: arrowIcon,
                                    ),
                                  ],
                                );
                              }

                              return Row(
                                children: [
                                  Expanded(child: ruleText),
                                  const SizedBox(width: 8),
                                  arrowIcon,
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      CupertinoTextField(
                        controller: testTextController,
                        placeholder: '输入测试文本',
                        placeholderStyle: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 3,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () {
                  Navigator.pop(dialogContext);
                  if (selectedRule != null &&
                      testTextController.text.isNotEmpty) {
                    _performTest(
                      selectedRule!,
                      testTextController.text,
                      provider,
                    );
                  }
                },
                child: const Text('测试'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _performTest(
    ReplaceRule rule,
    String testText,
    ReplaceRuleProvider provider,
  ) {
    try {
      final resultText = provider.testReplaceRule(rule, testText);
      if (mounted) {
        showCupertinoDialog(
          context: context,
          builder: (context) {
            final double dialogContentHeight = _resolveDialogContentHeight(
              context,
              factor: 0.44,
              minHeight: 200,
              maxHeight: 360,
            );

            return CupertinoAlertDialog(
              title: const Text('测试结果'),
              content: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: dialogContentHeight),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '原文本:',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(testText),
                        const SizedBox(height: 12),
                        const Text(
                          '替换后:',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(resultText),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭'),
                ),
              ],
            );
          },
        );
      }
    } catch (e) {
      if (mounted) {
        _showToast('测试失败: $e');
      }
    }
  }

  // ========== CRUD Operations ==========

  Future<void> _addReplaceRule(BuildContext context) async {
    final result = await context.pushToReplaceRuleEdit(null);

    if (!context.mounted) return;

    if (result == true && mounted) {
      context.read<ReplaceRuleProvider>().refresh();
    }
  }

  Future<void> _editReplaceRule(ReplaceRule rule) async {
    final result = await context.pushToReplaceRuleEdit(rule);

    if (result == true && mounted) {
      context.read<ReplaceRuleProvider>().refresh();
    }
  }

  Future<void> _testReplaceRule(
    ReplaceRule rule,
    ReplaceRuleProvider provider,
  ) async {
    final testTextController = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) {
        final double dialogContentHeight = _resolveDialogContentHeight(
          context,
          factor: 0.42,
          minHeight: 200,
          maxHeight: 340,
        );

        return CupertinoAlertDialog(
          title: Text(
            '测试: ${rule.name}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          content: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: dialogContentHeight),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      '模式: ${rule.pattern}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    SelectableText(
                      '替换: ${rule.replacement}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    Text(
                      '正则: ${rule.isRegex ? "是" : "否"}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    CupertinoTextField(
                      controller: testTextController,
                      placeholder: '输入测试文本',
                      placeholderStyle: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 5,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(context, testTextController.text),
              child: const Text('测试'),
            ),
          ],
        );
      },
    );

    if (result != null && result.isNotEmpty) {
      _performTest(rule, result, provider);
    }
  }

  Future<void> _deleteReplaceRule(
    ReplaceRule rule,
    ReplaceRuleProvider provider,
  ) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除确认'),
        content: Text('确定要删除规则 "${rule.name}" 吗？'),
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
        await provider.deleteReplaceRule(rule.id);
        if (mounted) {
          _showToast('删除成功');
        }
      } catch (e) {
        if (mounted) {
          _showToast('删除失败: $e');
        }
      }
    }
  }

  Future<void> _deleteSelected(ReplaceRuleProvider provider) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('批量删除确认'),
        content: Text('确定要删除选中的 ${provider.selectedCount} 个替换规则吗？'),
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
        await provider.deleteSelectedRules();
        if (mounted) {
          _showToast('删除成功');
        }
      } catch (e) {
        if (mounted) {
          _showToast('删除失败: $e');
        }
      }
    }
  }

  Future<void> _enableSelectedRules(
    ReplaceRuleProvider provider,
    bool enabled,
  ) async {
    try {
      await provider.enableSelectedRules(enabled);
      if (mounted) {
        _showToast(enabled ? '已启用选中的规则' : '已禁用选中的规则');
      }
    } catch (e) {
      if (mounted) {
        _showToast('操作失败: $e');
      }
    }
  }

  Future<void> _setGroupForSelected(ReplaceRuleProvider provider) async {
    final controller = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (dialogContext) {
        final double dialogContentHeight = _resolveDialogContentHeight(
          dialogContext,
          factor: 0.42,
          minHeight: 180,
          maxHeight: 340,
        );

        return CupertinoAlertDialog(
          title: const Text('设置分组'),
          content: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: dialogContentHeight),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    CupertinoTextField(
                      controller: controller,
                      placeholder: '输入分组名称（留空则清除分组）',
                      placeholderStyle: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (provider.availableGroups.isNotEmpty) ...[
                      const Text(
                        '已有分组:',
                        style: TextStyle(
                          fontSize: 12,
                          color: CupertinoColors.systemGrey,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: provider.availableGroups.map((group) {
                          final scheme = Theme.of(context).colorScheme;
                          return CupertinoButton(
                            minimumSize: const Size(44, 44),
                            padding: EdgeInsets.zero,
                            onPressed: () => controller.text = group,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 200,
                                ),
                                child: Text(
                                  group,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('确定'),
            ),
          ],
        );
      },
    );

    if (result != null) {
      try {
        await provider.setGroupForSelected(result.isEmpty ? null : result);
        if (mounted) {
          _showToast(result.isEmpty ? '已清除分组' : '已设置分组: $result');
        }
      } catch (e) {
        if (mounted) {
          _showToast('设置分组失败: $e');
        }
      }
    }
  }

  Future<void> _moveSelectedToTop(ReplaceRuleProvider provider) async {
    try {
      for (final ruleId in provider.selectedRules) {
        await provider.moveRuleToTop(ruleId);
      }
      if (mounted) {
        _showToast('已置顶选中的规则');
      }
    } catch (e) {
      if (mounted) {
        _showToast('置顶失败: $e');
      }
    }
  }

  Future<void> _importReplaceRules(ReplaceRuleProvider provider) async {
    final controller = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) {
        final double dialogContentHeight = _resolveDialogContentHeight(
          context,
          factor: 0.42,
          minHeight: 180,
          maxHeight: 320,
        );

        return CupertinoAlertDialog(
          title: const Text('导入替换规则'),
          content: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: dialogContentHeight),
              child: CupertinoTextField(
                controller: controller,
                placeholder: '粘贴JSON格式的替换规则数据',
                placeholderStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                maxLines: 8,
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('导入'),
            ),
          ],
        );
      },
    );

    if (result != null && result.isNotEmpty) {
      try {
        await provider.importFromJson(result);
        if (mounted) {
          _showToast('导入成功');
        }
      } catch (e) {
        if (mounted) {
          _showToast('导入失败: $e');
        }
      }
    }
  }

  Future<void> _exportReplaceRules(ReplaceRuleProvider provider) async {
    final jsonString = provider.exportReplaceRules();

    await showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text(
          '导出替换规则',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 300),
            child: SingleChildScrollView(
              child: SelectableText(
                jsonString,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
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

  Future<void> _exportSelected(ReplaceRuleProvider provider) async {
    if (provider.selectedCount == 0) {
      _showToast('请先选择要导出的替换规则');
      return;
    }

    final jsonString = provider.exportSelectedRules();

    await showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(
          '导出选中的替换规则 (${provider.selectedCount}个)',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 300),
            child: SingleChildScrollView(
              child: SelectableText(
                jsonString,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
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

  void _showToast(String message) {
    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        Future.delayed(const Duration(seconds: 2), () {
          if (dialogContext.mounted && Navigator.canPop(dialogContext)) {
            Navigator.pop(dialogContext);
          }
        });
        return Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            minimum: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(dialogContext).width - 32,
              ),
              child: Container(
                margin: const EdgeInsets.only(bottom: 76),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.inverseSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  message,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onInverseSurface,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
