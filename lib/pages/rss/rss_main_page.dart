import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/pages/rss/widgets/rss_action_sheet.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/pages/rss/widgets/rss_home_smart_entries.dart';
import 'package:legado_ios/pages/rss/widgets/rss_feed_subscription_sheet.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/scrollbar_list_wrapper.dart';
import 'package:legado_ios/widgets/common/selection_sliver_bar.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/utils/utils.dart';
import 'package:legado_ios/ui/utils/haptic_utils.dart';

/// RSS主页面
/// 显示已启用的RSS订阅源列表，点击进入文章列表
/// 参考 Reeder/NetNewsWire 设计风格
class RssMainPage extends StatefulWidget {
  const RssMainPage({super.key});

  @override
  State<RssMainPage> createState() => _RssMainPageState();
}

class _RssMainPageState extends State<RssMainPage> {
  static const _lastSourceKey = 'rss.home.lastSourceUrl';
  String? _lastSourceUrl;
  String? _selectedGroup;

  // 多选模式状态
  bool _isSelecting = false;
  final Set<String> _selectedSources = {};

  // 滚动控制器
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _restoreLastSource();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<RSSManagementProvider>().initialize();
    });
  }

  Future<void> _restoreLastSource() async {
    final prefs = await SharedPreferences.getInstance();
    final url = prefs.getString(_lastSourceKey);
    if (mounted && _lastSourceUrl == null && url != null) {
      setState(() => _lastSourceUrl = url);
    }
  }

  Future<void> _rememberSource(RssSource source) async {
    if (_lastSourceUrl == source.sourceUrl) return;
    setState(() => _lastSourceUrl = source.sourceUrl);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastSourceKey, source.sourceUrl);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Consumer<RSSManagementProvider>(
        builder: (context, provider, child) {
          return ScrollbarListWrapper(
            controller: _scrollController,
            child: CustomScrollView(
              key: const PageStorageKey('rss-subscription-home'),
              controller: _scrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // iOS 风格大标题导航栏（根据多选模式显示不同内容）
                _isSelecting
                    ? _buildSelectionAppBar(context, provider)
                    : CupertinoSliverNavigationBar(
                        automaticallyImplyLeading: false,
                        transitionBetweenRoutes: false,
                        largeTitle: const Text('订阅'),
                        backgroundColor: backgroundColor,
                        border: null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '搜索订阅文章',
                              onPressed: () => context.goToRssGlobalSearch(),
                              icon: const Icon(CupertinoIcons.search, size: 22),
                            ),
                            Tooltip(
                              message: '更多',
                              excludeFromSemantics: true,
                              child: IconButton(
                                onPressed: () =>
                                    _showHomeMenu(context, provider),
                                icon: const Icon(
                                  CupertinoIcons.ellipsis_circle,
                                  size: 22,
                                  semanticLabel: '更多',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                // 下拉刷新（多选模式下禁用）
                if (!_isSelecting)
                  CupertinoSliverRefreshControl(
                    onRefresh: () async {
                      HapticUtils.light();
                      await provider.refresh();
                      if (provider.error == null) {
                        await provider.refreshAllEnabledSources();
                      }
                    },
                  ),

                // 主内容
                if (provider.isLoading && provider.totalSources == 0)
                  const SliverFillRemaining(
                    child: Center(child: CupertinoActivityIndicator()),
                  )
                else if (provider.error != null && provider.totalSources == 0)
                  SliverFillRemaining(child: _buildErrorState(provider))
                else
                  _buildHomeContent(provider),
              ],
            ),
          );
        },
      ),
      // 多选模式下显示底部工具栏
      bottomNavigationBar: _isSelecting
          ? _buildSelectionBottomBar(context)
          : null,
    );
  }

  /// 构建多选模式导航栏
  Widget _buildSelectionAppBar(
    BuildContext context,
    RSSManagementProvider provider,
  ) {
    final enabledSources = provider.rssSources
        .where((s) => s.enabled)
        .where((s) => _matchesFilter(s))
        .toList();

    final allSelected = enabledSources.every(
      (s) => _selectedSources.contains(s.sourceUrl),
    );
    return SelectionSliverBar(
      count: _selectedSources.length,
      allSelected: allSelected,
      onCancel: _exitSelectionMode,
      onToggleAll: () => setState(() {
        _selectedSources.clear();
        if (!allSelected) {
          _selectedSources.addAll(enabledSources.map((s) => s.sourceUrl));
        }
      }),
    );
  }

  Widget _buildHomeContent(RSSManagementProvider provider) {
    final enabledSources = provider.enabledRssSources
        .where(_matchesFilter)
        .toList();

    final status = provider.refreshAllMessage ?? provider.error;
    final children = <Widget>[
      if (!_isSelecting)
        RssHomeSmartEntries(
          allCount: provider.allArticleCount,
          unreadCount: provider.unreadArticleCount,
          starredCount: provider.starredArticleCount,
          onAllTap: () =>
              context.goToRssArticleListScope(const RssArticleListScope.all()),
          onUnreadTap: () => context.goToRssArticleListScope(
            const RssArticleListScope.unread(),
          ),
          onStarredTap: () => context.goToRssArticleListScope(
            const RssArticleListScope.starred(),
          ),
        ),
    ];

    if (status != null || provider.isRefreshingAll) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Semantics(
            liveRegion: true,
            child: Text(
              provider.isRefreshingAll ? '正在刷新订阅…' : status!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      );
    }

    if (enabledSources.isEmpty) {
      children.add(_buildEmptyState(provider));
    } else {
      children.addAll(_buildGroupedSourceSections(enabledSources, provider));
    }
    children.add(
      SizedBox(
        height:
            kBottomNavigationBarHeight +
            MediaQuery.of(context).padding.bottom +
            16,
      ),
    );

    return SliverList(delegate: SliverChildListDelegate(children));
  }

  List<Widget> _buildGroupedSourceSections(
    List<RssSource> sources,
    RSSManagementProvider provider,
  ) {
    final groups = <String, List<RssSource>>{};
    String? firstGroup;
    for (final source in sources) {
      final names = source.groupList;
      final sourceGroups = names.isEmpty ? const ['其他'] : names;
      for (final group in sourceGroups) {
        final rows = groups.putIfAbsent(group, () => <RssSource>[]);
        if (source.sourceUrl == _lastSourceUrl && firstGroup == null) {
          firstGroup = group;
          rows.insert(0, source);
        } else {
          rows.add(source);
        }
      }
    }

    final groupNames = groups.keys.toList()..sort();
    if (firstGroup != null && groupNames.first != firstGroup) {
      groupNames.remove(firstGroup);
      groupNames.insert(0, firstGroup);
    }
    return [
      for (final group in groupNames)
        IOSGroupedList(
          header: group,
          children: [
            for (final source in groups[group]!)
              _buildSourceRow(context, source, provider),
          ],
        ),
    ];
  }

  Widget _buildSourceRow(
    BuildContext context,
    RssSource source,
    RSSManagementProvider provider,
  ) {
    final theme = Theme.of(context);
    final fallback = Icon(
      CupertinoIcons.news,
      size: 20,
      color: theme.colorScheme.onSurfaceVariant,
    );

    final selected = _selectedSources.contains(source.sourceUrl);
    return Semantics(
      button: true,
      selected: _isSelecting ? selected : null,
      child: InkWell(
        onTap: () {
          if (!_isSelecting) return _openSource(context, source);
          setState(() {
            if (selected) {
              _selectedSources.remove(source.sourceUrl);
            } else {
              _selectedSources.add(source.sourceUrl);
            }
          });
        },
        onLongPress: _isSelecting
            ? null
            : () => _showSourceOptions(context, source),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 28,
                  child: source.sourceIcon.isEmpty
                      ? fallback
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: CachedNetworkImage(
                            imageUrl: source.sourceIcon,
                            fit: BoxFit.cover,
                            placeholder: (context, url) => fallback,
                            errorWidget: (context, url, error) => fallback,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    source.sourceName,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (!_isSelecting &&
                    provider.sourceRefreshFailed(source.sourceUrl))
                  IconButton(
                    tooltip: '${source.sourceName}刷新失败，重试',
                    onPressed: provider.isRefreshingAll
                        ? null
                        : () => provider.retrySourceRefresh(source),
                    icon: Icon(
                      CupertinoIcons.exclamationmark_triangle,
                      color: theme.colorScheme.error,
                    ),
                  ),
                if (_isSelecting)
                  Icon(
                    selected
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  )
                else
                  IconButton(
                    tooltip: '${source.sourceName}的更多操作',
                    onPressed: () => _showSourceOptions(context, source),
                    icon: const Icon(CupertinoIcons.ellipsis_circle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showHomeMenu(
    BuildContext context,
    RSSManagementProvider provider,
  ) async {
    final action = await showRssActionSheet<String>(
      context,
      title: 'RSS 订阅',
      children: [
        const RssSheetAction(
          value: 'add',
          label: '添加订阅',
          icon: Icons.add_rounded,
        ),
        const RssSheetAction(
          value: 'manage',
          label: '订阅管理',
          icon: Icons.tune_rounded,
        ),
        RssSheetAction(
          value: 'refresh',
          label: provider.isRefreshingAll ? '刷新中…' : '刷新全部',
          icon: Icons.refresh_rounded,
          enabled: !provider.isRefreshingAll,
        ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case 'add':
        _showQuickAddDialog(context);
      case 'manage':
        context.goToRssSourceManagement();
      case 'refresh':
        if (!provider.isRefreshingAll) provider.refreshAllEnabledSources();
    }
  }

  /// 判断源是否匹配筛选条件
  bool _matchesFilter(RssSource source) {
    if (_selectedGroup != null && _selectedGroup!.isNotEmpty) {
      if (!source.groupList.contains(_selectedGroup)) {
        return false;
      }
    }

    return true;
  }

  /// 打开订阅源
  void _openSource(BuildContext context, RssSource source) {
    _rememberSource(source);
    context.goToRssSplitView(source);
  }

  /// 显示源选项菜单
  Future<void> _showSourceOptions(
    BuildContext context,
    RssSource source,
  ) async {
    final action = await showRssActionSheet<String>(
      context,
      title: source.sourceName,
      children: const [
        RssSheetAction(
          value: 'open',
          label: '查看文章',
          icon: Icons.article_outlined,
        ),
        RssSheetAction(
          value: 'search',
          label: '搜索文章',
          icon: Icons.search_rounded,
        ),
        RssSheetAction(
          value: 'edit',
          label: '编辑订阅源',
          icon: Icons.edit_outlined,
        ),
        RssSheetAction(
          value: 'select',
          label: '选择',
          icon: Icons.check_circle_outline,
        ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case 'open':
        _openSource(context, source);
      case 'search':
        _searchInSource(context, source);
      case 'edit':
        context.pushToRssSourceEdit(source);
      case 'select':
        setState(() {
          _isSelecting = true;
          _selectedSources.add(source.sourceUrl);
        });
    }
  }

  /// 在源内搜索
  void _searchInSource(BuildContext context, RssSource source) {
    context.goToRssArticleSearch(source);
  }

  /// 构建空状态
  Widget _buildEmptyState(RSSManagementProvider provider) => AppStatusPanel(
    icon: CupertinoIcons.news,
    title: _selectedGroup != null
        ? '该分组暂无订阅源'
        : provider.totalSources == 0
        ? '暂无订阅'
        : '暂无启用的订阅',
    message: _selectedGroup != null
        ? '切换分组，或在订阅管理中调整分组。'
        : provider.totalSources == 0
        ? '轻点右上角的「更多」添加订阅。'
        : '在「更多 → 订阅管理」中启用订阅源。',
  );

  Widget _buildErrorState(RSSManagementProvider provider) {
    return AppStatusPanel(
      icon: CupertinoIcons.exclamationmark_triangle,
      title: '加载失败',
      message: provider.error ?? '未知错误',
      children: [
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => provider.refresh(),
          child: const Text('重试'),
        ),
      ],
    );
  }

  Future<void> _showQuickAddDialog(BuildContext context) async {
    final provider = context.read<RSSManagementProvider>();
    final result = await RssFeedSubscriptionSheet.show(context, provider);
    if (!context.mounted || result == null) return;
    switch (result.action) {
      case RssFeedSheetAction.open:
        _rememberSource(result.source!);
        context.goToRssArticleListScope(
          RssArticleListScope.source(result.source!),
        );
      case RssFeedSheetAction.import:
        context.goToRssSourceManagement(importSources: true);
      case RssFeedSheetAction.manual:
        final saved = await context.pushToRssSourceEdit();
        if (context.mounted && saved != null) await provider.refresh();
    }
  }

  // ==================== 多选模式相关方法 ====================

  /// 退出多选模式
  void _exitSelectionMode() {
    setState(() {
      _isSelecting = false;
      _selectedSources.clear();
    });
  }

  /// 构建多选模式底部工具栏
  Widget _buildSelectionBottomBar(BuildContext context) {
    final hasSelection = _selectedSources.isNotEmpty;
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
        children: [
          _buildBottomBarButton(
            context,
            icon: CupertinoIcons.tag,
            label: '分组',
            enabled: hasSelection,
            onTap: hasSelection
                ? () => _showGroupSelectionDialog(context)
                : null,
          ),
          _buildBottomBarButton(
            context,
            icon: CupertinoIcons.trash,
            label: '删除',
            color: tokens.error,
            enabled: hasSelection,
            onTap: hasSelection
                ? () => _confirmDeleteSelectedSources(context)
                : null,
          ),
        ],
      ),
    );
  }

  /// 构建底部工具栏按钮
  Widget _buildBottomBarButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    Color? color,
    bool enabled = true,
  }) {
    final tokens = AppColorTokens.of(context);
    final buttonColor = enabled
        ? (color ?? tokens.primary)
        : tokens.systemGray3;

    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      onPressed: enabled ? onTap : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: buttonColor),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, color: buttonColor)),
        ],
      ),
    );
  }

  /// 显示分组选择对话框
  Future<void> _showGroupSelectionDialog(BuildContext context) async {
    final provider = context.read<RSSManagementProvider>();
    final groups = provider.availableGroups;
    // 使用特殊标记值表示需要新建分组
    const newGroupMarker = '__NEW_GROUP__';

    final value = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('将选中的 ${_selectedSources.length} 个订阅源添加到分组'),
        actions: [
          // 现有分组
          ...groups.map(
            (group) => CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, group),
              child: Text(group),
            ),
          ),
          // 新建分组 - 返回特殊标记
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, newGroupMarker),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.add, size: 20),
                SizedBox(width: 8),
                Text('新建分组'),
              ],
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );

    if (!mounted || value == null) return;

    // 处理新建分组，使用 this.context（mounted 已检查）
    if (value == newGroupMarker) {
      final newGroup = await _showNewGroupDialog(this.context);
      if (!mounted) return;
      if (newGroup != null && newGroup.isNotEmpty) {
        await _addGroupToSelectedSources(this.context, newGroup);
      }
    } else {
      await _addGroupToSelectedSources(this.context, value);
    }
  }

  /// 显示新建分组对话框
  Future<String?> _showNewGroupDialog(BuildContext context) async {
    final controller = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('新建分组'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CupertinoTextField(
            controller: controller,
            placeholder: '输入分组名称',
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            autofocus: true,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  /// 将选中的订阅源添加到分组
  Future<void> _addGroupToSelectedSources(
    BuildContext context,
    String groupName,
  ) async {
    if (!mounted) return;
    final provider = context.read<RSSManagementProvider>();
    // 在 await 之前捕获 ScaffoldMessenger
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    try {
      // 遍历选中的源，更新分组
      for (final sourceUrl in _selectedSources) {
        final source = provider.rssSources.firstWhere(
          (s) => s.sourceUrl == sourceUrl,
          orElse: () => throw Exception('订阅源不存在'),
        );

        // 添加分组到源的分组列表
        final currentGroups = source.groupList;
        if (!currentGroups.contains(groupName)) {
          final newGroups = [...currentGroups, groupName];
          final updatedSource = source.copyWith(
            sourceGroup: newGroups.join(','),
          );
          await provider.updateRssSource(source, updatedSource);
        }
      }

      if (!mounted) return;
      _showToastWithMessenger(scaffoldMessenger, '已添加到分组「$groupName」');
      _exitSelectionMode();
    } catch (e) {
      if (!mounted) return;
      _showToastWithMessenger(scaffoldMessenger, '操作失败: $e');
    }
  }

  /// 确认删除选中的订阅源
  Future<void> _confirmDeleteSelectedSources(BuildContext context) async {
    final count = _selectedSources.length;
    // 在 await 前捕获 ScaffoldMessenger 和 provider
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final provider = context.read<RSSManagementProvider>();

    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除选中的 $count 个订阅源吗？'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    try {
      // 逐个删除选中的源
      int successCount = 0;
      int failureCount = 0;

      for (final sourceUrl in _selectedSources.toList()) {
        try {
          await provider.deleteRssSource(sourceUrl);
          successCount++;
        } catch (e) {
          failureCount++;
        }
      }

      if (!mounted) return;

      if (failureCount > 0) {
        _showToastWithMessenger(
          scaffoldMessenger,
          '删除完成: 成功 $successCount, 失败 $failureCount',
        );
      } else {
        _showToastWithMessenger(scaffoldMessenger, '已删除 $successCount 个订阅源');
      }

      _exitSelectionMode();
    } catch (e) {
      if (!mounted) return;
      _showToastWithMessenger(scaffoldMessenger, '删除失败: $e');
    }
  }

  /// 使用预先捕获的 ScaffoldMessenger 显示 Toast
  void _showToastWithMessenger(
    ScaffoldMessengerState messenger,
    String message,
  ) {
    messenger.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }
}
