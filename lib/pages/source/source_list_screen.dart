import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/widgets/common/scrollbar_list_wrapper.dart';

/// 书源列表页面
/// iOS 原生风格设计
class SourceListScreen extends StatefulWidget {
  const SourceListScreen({super.key});

  @override
  State<SourceListScreen> createState() => _SourceListScreenState();
}

class _SourceListScreenState extends State<SourceListScreen> {
  // 搜索和筛选状态
  String _searchQuery = '';
  String? _selectedFilter;
  String? _selectedGroup;
  _EvidenceFilter? _evidenceFilter;
  static const _maxTestSources = 5;
  static const _testKeyword = '测试';
  final TextEditingController _searchController = TextEditingController();

  // 滚动控制器
  final ScrollController _scrollController = ScrollController();

  // 选择模式状态
  bool _isSelectionMode = false;
  final Set<String> _selectedSourceUrls = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<BookSourceProvider>().loadSources();
      _loadEvidence();
    });
  }

  Future<void> _loadEvidence() async {
    await SourceEvidence.instance.load();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Consumer<BookSourceProvider>(
        builder: (context, provider, child) {
          return _isSelectionMode
              ? _buildSelectionModeBody(provider, backgroundColor)
              : _buildNormalModeBody(provider, backgroundColor);
        },
      ),
      floatingActionButton: _isSelectionMode
          ? null
          : FloatingActionButton(
              heroTag: 'source_list_fab',
              tooltip: '手写书源',
              onPressed: () => context.goToSourceEdit(),
              backgroundColor: scheme.onSurface,
              foregroundColor: scheme.surface,
              elevation: 0,
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: _isSelectionMode
          ? Consumer<BookSourceProvider>(
              builder: (context, provider, _) => _buildBatchActionBar(provider),
            )
          : null,
    );
  }

  /// 正常模式页面
  Widget _buildNormalModeBody(
    BookSourceProvider provider,
    Color backgroundColor,
  ) {
    return ScrollbarListWrapper(
      controller: _scrollController,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('书源管理'),
            backgroundColor: backgroundColor,
            border: null,
            brightness: Theme.of(context).brightness,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              onPressed: _navigateBackFromSourceList,
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                  onPressed: () => _showMoreOptions(context, provider),
                  child: const Icon(CupertinoIcons.ellipsis_circle, size: 22, semanticLabel: '书源管理操作'),
                ),
              ],
            ),
          ),
          // 统计和筛选栏
          SliverToBoxAdapter(child: _buildStatsAndFilter(provider)),
          // 内容
          _buildContent(provider),
        ],
      ),
    );
  }

  void _navigateBackFromSourceList() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.goHome(mainTabIndex: 3);
  }

  /// 选择模式页面
  Widget _buildSelectionModeBody(
    BookSourceProvider provider,
    Color backgroundColor,
  ) {
    return ScrollbarListWrapper(
      controller: _scrollController,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text('已选择 ${_selectedSourceUrls.length} 项'),
            backgroundColor: backgroundColor,
            border: null,
            brightness: Theme.of(context).brightness,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              onPressed: _exitSelectionMode,
              child: const Text('取消'),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                  onPressed: () => _selectAll(provider),
                  child: const Text('全选'),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                  onPressed: () => _invertSelection(provider),
                  child: const Text('反选'),
                ),
              ],
            ),
          ),
          // 内容
          _buildContent(provider),
        ],
      ),
    );
  }

  /// 统计和筛选栏
  Widget _buildStatsAndFilter(BookSourceProvider provider) {
    final scheme = Theme.of(context).colorScheme;
    final sources = provider.sources;
    final totalCount = sources.length;
    final enabledCount = sources.where((source) => source.enabled).length;
    final disabledCount = totalCount - enabledCount;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        children: [
          CupertinoSearchTextField(
            controller: _searchController,
            placeholder: '搜索名称、URL 或备注',
            onChanged: (value) => setState(() => _searchQuery = value),
          ),
          const SizedBox(height: 8),
          // 统计信息
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      _buildStatChip('全部 $totalCount', null),
                      const SizedBox(width: 8),
                      _buildStatChip('已启用 $enabledCount', 'enabled'),
                      const SizedBox(width: 8),
                      _buildStatChip('已禁用 $disabledCount', 'disabled'),
                      const SizedBox(width: 8),
                      ActionChip(
                        label: const Text('分组'),
                        onPressed: () => _showGroupFilter(context, provider),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _toggleSelectionMode,
                child: Text(
                  _isSelectionMode ? '完成' : '批量',
                  style: TextStyle(color: scheme.onSurface),
                ),
              ),
            ],
          ),
          if (sources.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ActionChip(
                label: Text(_evidenceFilter?.label ?? '证据状态：全部'),
                onPressed: _showEvidenceFilters,
              ),
            ),
          // 分组筛选（如果有选中分组）
          if (_selectedGroup != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InputChip(
                label: Text(
                  '分组: $_selectedGroup',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                deleteButtonTooltipMessage: '清除分组筛选',
                onDeleted: () => setState(() => _selectedGroup = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatChip(String label, String? filter) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _selectedFilter == filter;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor: scheme.onSurface,
      backgroundColor: scheme.surface,
      labelStyle: TextStyle(
        color: selected ? scheme.surface : scheme.onSurfaceVariant,
      ),
      side: BorderSide(
        color: selected ? scheme.onSurface : scheme.outlineVariant,
      ),
      onSelected: (_) => setState(() => _selectedFilter = filter),
    );
  }

  /// 构建内容
  Widget _buildContent(BookSourceProvider provider) {
    if (provider.isLoading) {
      return const SliverFillRemaining(
        child: Center(child: CupertinoActivityIndicator(radius: 14)),
      );
    }

    if (provider.error != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _buildErrorState(provider),
        ),
      );
    }

    final sources = _getFilteredSources(provider);

    if (sources.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _buildEmptyState(hasSources: provider.sources.isNotEmpty),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 80),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final source = sources[index];
          return _buildSourceCard(context, provider, source);
        }, childCount: sources.length),
      ),
    );
  }

  /// 构建书源卡片
  Widget _buildSourceCard(
    BuildContext context,
    BookSourceProvider provider,
    BookSource source,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = _selectedSourceUrls.contains(source.bookSourceUrl);
    final evidence = SourceEvidence.instance.summary(source);
    final canSearch =
        source.enabled && source.searchUrl?.trim().isNotEmpty == true;

    return IOSCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.zero,
      onTap: _isSelectionMode
          ? () => _toggleSelection(source.bookSourceUrl)
          : () => context.goToSourceEdit(source.bookSourceUrl),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            // 选择模式下显示勾选框
            if (_isSelectionMode) ...[
              Semantics(
                checked: isSelected,
                label: '选择${source.bookSourceName}',
                child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: isSelected ? scheme.onSurface : Colors.transparent,
                  border: Border.all(
                    color: isSelected ? scheme.onSurface : scheme.outline,
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: isSelected
                    ? Icon(
                        CupertinoIcons.checkmark,
                        size: 16,
                        color: scheme.surface,
                      )
                    : null,
                ),
              ),
              const SizedBox(width: 12),
            ],
            // 书源图标
            Icon(
              _getSourceIcon(source.bookSourceType),
              color: scheme.onSurfaceVariant,
              size: 20,
            ),
            const SizedBox(width: 12),
            // 书源信息
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          source.bookSourceName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: source.enabled
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (source.exploreUrl?.isNotEmpty == true)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '发现',
                            semanticsLabel: '支持发现',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (_isSelectionMode)
                    Text(evidence.label)
                  else
                    CupertinoButton(
                      minimumSize: const Size(44, 44),
                      padding: EdgeInsets.zero,
                      alignment: AlignmentDirectional.centerStart,
                      onPressed: () => showCupertinoDialog<void>(
                        context: context,
                        builder: (dialogContext) => CupertinoAlertDialog(
                          title: Text(evidence.label),
                          content: Text(evidence.details),
                          actions: [
                            CupertinoDialogAction(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('关闭'),
                            ),
                          ],
                        ),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (canSearch) const TextSpan(text: '配置可搜 · '),
                            TextSpan(
                              text: evidence.label,
                              style: const TextStyle(
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (source.bookSourceGroup?.isNotEmpty == true) ...[
                        Icon(
                          CupertinoIcons.folder,
                          size: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          flex: 1,
                          child: Text(
                            source.bookSourceGroup!,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        flex: 2,
                        child: Text(
                          Uri.tryParse(source.bookSourceUrl)?.host ?? '',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
              ],
            ),
            // 启用开关和更多按钮
            if (!_isSelectionMode) Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
              Semantics(
                label: '启用${source.bookSourceName}',
                child: CupertinoSwitch(
                value: source.enabled,
                activeTrackColor: scheme.onSurface,
                thumbColor: scheme.surface,
                onChanged: (value) {
                  provider.toggleSourceEnabled(source.bookSourceUrl);
                },
                ),
              ),
              CupertinoButton(
                key: ValueKey('source-options-${source.bookSourceUrl}'),
                padding: EdgeInsets.zero,
                onPressed: () => _showSourceOptions(context, provider, source),
                child: Icon(
                  CupertinoIcons.ellipsis,
                  semanticLabel: '${source.bookSourceName}的更多操作',
                  size: 20,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _getSourceIcon(int type) {
    switch (type) {
      case 0:
        return CupertinoIcons.book;
      case 1:
        return CupertinoIcons.music_note;
      case 2:
        return CupertinoIcons.photo;
      case 3:
        return CupertinoIcons.doc;
      default:
        return CupertinoIcons.book;
    }
  }

  /// 空状态
  Widget _buildEmptyState({required bool hasSources}) {
    return AppStatusPanel(
      icon: hasSources ? CupertinoIcons.search : CupertinoIcons.book,
      title: hasSources ? '未找到匹配的书源' : '暂无书源',
    );
  }

  /// 错误状态
  Widget _buildErrorState(BookSourceProvider provider) {
    return AppStatusPanel(
      icon: CupertinoIcons.exclamationmark_circle,
      iconColor: AppColorTokens.of(context).error,
      title: '加载书源失败',
      message: provider.error,
      children: [
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => provider.loadSources(),
          child: const Text('重试'),
        ),
      ],
    );
  }

  /// 批量操作栏
  Widget _buildBatchActionBar(BookSourceProvider provider) {
    final tokens = AppColorTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.secondaryBackground,
        border: Border(top: BorderSide(color: tokens.separator, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            runSpacing: 4,
            children: [
              _buildBatchButton(
                icon: CupertinoIcons.checkmark_circle,
                label: '启用',
                onPressed: _selectedSourceUrls.isNotEmpty
                    ? () => _batchEnableSelected(provider)
                    : null,
              ),
              _buildBatchButton(
                icon: CupertinoIcons.circle,
                label: '禁用',
                onPressed: _selectedSourceUrls.isNotEmpty
                    ? () => _batchDisableSelected(provider)
                    : null,
              ),
              _buildBatchButton(
                icon: CupertinoIcons.search,
                label: '测试（最多 $_maxTestSources 个）',
                onPressed:
                    _selectedSourceUrls.isNotEmpty &&
                        _selectedSourceUrls.length <= _maxTestSources
                    ? () => _runSourceTests(
                        provider,
                        [
                          for (final source in provider.sources)
                            if (_selectedSourceUrls.contains(
                              source.bookSourceUrl,
                            ))
                              source,
                        ],
                        testTypes: const [ValidationType.search],
                      )
                    : null,
              ),
              _buildBatchButton(
                icon: CupertinoIcons.share,
                label: '导出',
                onPressed: _selectedSourceUrls.isNotEmpty
                    ? () => _batchExportSelected(provider)
                    : null,
              ),
              _buildBatchButton(
                icon: CupertinoIcons.trash,
                label: '删除',
                onPressed: _selectedSourceUrls.isNotEmpty
                    ? () => _batchDeleteSelected(provider)
                    : null,
                color: tokens.error,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBatchButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isEnabled = onPressed != null;
    final defaultColor = scheme.onSurface;
    final disabledColor = scheme.onSurface.withValues(alpha: 0.38);
    final activeColor = color ?? defaultColor;

    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: isEnabled ? activeColor : disabledColor),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isEnabled ? activeColor : disabledColor,
            ),
          ),
        ],
      ),
    );
  }

  List<BookSource> _getFilteredSources(BookSourceProvider provider) {
    final sources = provider.searchSources(
      _searchQuery,
      group: _selectedGroup,
      enabled: switch (_selectedFilter) {
        'enabled' => true,
        'disabled' => false,
        _ => null,
      },
    );
    final filter = _evidenceFilter;
    if (filter == null) return sources;
    return sources
        .where(
          (source) =>
              filter.matches(SourceEvidence.instance.summary(source).state),
        )
        .toList();
  }

  void _showEvidenceFilters() {
    showIOSActionSheet<_EvidenceFilter>(
      context: context,
      title: '筛选证据状态',
      message: '搜到、目录可开只代表相应阶段。未验证也包括搜索无命中。',
      actions: [
        for (final filter in _EvidenceFilter.values)
          IOSActionSheetAction(label: filter.label, value: filter),
      ],
    ).then((value) {
      if (mounted && value != null) {
        setState(
          () => _evidenceFilter = value == _EvidenceFilter.all ? null : value,
        );
      }
    });
  }

  // 显示更多选项
  void _showMoreOptions(BuildContext context, BookSourceProvider provider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              context.goToRuleSubscription();
            },
            child: const Text('规则订阅'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              context.goToSourceImportExport();
            },
            child: const Text('导入/导出'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _showGroupFilter(context, provider);
            },
            child: const Text('按分组筛选'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              context.goToSourceValidation();
            },
            child: const Text('高级验证（分步检查规则）'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  // 显示分组筛选
  void _showGroupFilter(BuildContext context, BookSourceProvider provider) {
    final groups = provider.getAllGroups();
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('按分组筛选'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              setState(() => _selectedGroup = null);
              Navigator.pop(context);
            },
            child: Text(
              '全部',
              style: TextStyle(
                fontWeight: _selectedGroup == null
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
          ),
          ...groups.map(
            (group) => CupertinoActionSheetAction(
              onPressed: () {
                setState(() => _selectedGroup = group);
                Navigator.pop(context);
              },
              child: Text(
                group,
                style: TextStyle(
                  fontWeight: _selectedGroup == group
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  // 显示书源选项
  void _showSourceOptions(
    BuildContext context,
    BookSourceProvider provider,
    BookSource source,
  ) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final mediaQuery = MediaQuery.of(context);
        final availableHeight =
            mediaQuery.size.height -
            mediaQuery.padding.top -
            mediaQuery.padding.bottom;
        final sheetHeight = (availableHeight * 0.72).clamp(300.0, 480.0);
        final tokens = AppColorTokens.of(context);

        return SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: sheetHeight,
              margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              decoration: BoxDecoration(
                color: tokens.tertiaryBackground,
                borderRadius: BorderRadius.circular(14),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Text(
                      source.bookSourceName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: tokens.subtitleText,
                      ),
                    ),
                  ),
                  Divider(height: 0.5, color: tokens.separator),
                  Expanded(
                    child: ListView(
                      key: ValueKey(
                        'source-options-list-${source.bookSourceUrl}',
                      ),
                      padding: EdgeInsets.zero,
                      children: [
                        if (SourceCredentialStore.canLogin(source))
                          _buildSourceOptionButton(
                            key: ValueKey(
                              'source-option-login-${source.bookSourceUrl}',
                            ),
                            label: '登录设置',
                            onPressed: () {
                              Navigator.pop(context);
                              _loginSource(context, source);
                            },
                          ),
                        _buildSourceOptionButton(
                          key: ValueKey(
                            'source-option-debug-${source.bookSourceUrl}',
                          ),
                          label: '调试',
                          onPressed: () {
                            Navigator.pop(context);
                            context.goToSourceDebug(source);
                          },
                        ),
                        _buildSourceOptionButton(
                          key: ValueKey(
                            'source-option-validate-${source.bookSourceUrl}',
                          ),
                          label: '验证',
                          onPressed: () {
                            Navigator.pop(context);
                            context.goToSourceValidation([source]);
                          },
                        ),
                        _buildSourceOptionButton(
                          key: ValueKey(
                            'source-option-test-${source.bookSourceUrl}',
                          ),
                          label: '测试',
                          onPressed: () {
                            Navigator.pop(context);
                            _confirmSourceTest(provider, source);
                          },
                        ),
                        _buildSourceOptionButton(
                          key: ValueKey(
                            'source-option-share-${source.bookSourceUrl}',
                          ),
                          label: '分享',
                          onPressed: () {
                            Navigator.pop(context);
                            _shareSource(provider, source);
                          },
                        ),
                        _buildSourceOptionButton(
                          key: ValueKey(
                            'source-option-delete-${source.bookSourceUrl}',
                          ),
                          label: '删除',
                          isDestructive: true,
                          onPressed: () {
                            Navigator.pop(context);
                            _deleteSource(provider, source.bookSourceUrl);
                          },
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 0.5, color: tokens.separator),
                  _buildSourceOptionButton(
                    key: ValueKey(
                      'source-option-cancel-${source.bookSourceUrl}',
                    ),
                    label: '取消',
                    isBold: true,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSourceOptionButton({
    required Key key,
    required String label,
    required VoidCallback onPressed,
    bool isDestructive = false,
    bool isBold = false,
  }) {
    final tokens = AppColorTokens.of(context);
    return CupertinoButton(
      key: key,
      minimumSize: const Size(0, 48),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: SizedBox(
        height: 48,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 20,
              fontWeight: isBold ? FontWeight.w600 : FontWeight.w400,
              color: isDestructive
                  ? tokens.destructive
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  // 选择模式方法
  void _toggleSelectionMode() {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      if (!_isSelectionMode) {
        _selectedSourceUrls.clear();
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedSourceUrls.clear();
    });
  }

  void _toggleSelection(String sourceUrl) {
    setState(() {
      if (_selectedSourceUrls.contains(sourceUrl)) {
        _selectedSourceUrls.remove(sourceUrl);
      } else {
        _selectedSourceUrls.add(sourceUrl);
      }
    });
  }

  void _selectAll(BookSourceProvider provider) {
    setState(() {
      _selectedSourceUrls.clear();
      _selectedSourceUrls.addAll(
        _getFilteredSources(provider).map((s) => s.bookSourceUrl),
      );
    });
  }

  void _invertSelection(BookSourceProvider provider) {
    final allUrls = _getFilteredSources(
      provider,
    ).map((s) => s.bookSourceUrl).toSet();
    setState(() {
      final newSelection = allUrls.difference(_selectedSourceUrls);
      _selectedSourceUrls.clear();
      _selectedSourceUrls.addAll(newSelection);
    });
  }

  // 批量操作
  Future<void> _batchEnableSelected(BookSourceProvider provider) async {
    for (final url in _selectedSourceUrls) {
      final source = provider.sources.firstWhere((s) => s.bookSourceUrl == url);
      if (!source.enabled) {
        await provider.toggleSourceEnabled(url);
      }
    }
    _exitSelectionMode();
    if (mounted) _showToast('已启用选中的书源');
  }

  Future<void> _batchDisableSelected(BookSourceProvider provider) async {
    for (final url in _selectedSourceUrls) {
      final source = provider.sources.firstWhere((s) => s.bookSourceUrl == url);
      if (source.enabled) {
        await provider.toggleSourceEnabled(url);
      }
    }
    _exitSelectionMode();
    if (mounted) _showToast('已禁用选中的书源');
  }

  Future<void> _batchDeleteSelected(BookSourceProvider provider) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除选中的 ${_selectedSourceUrls.length} 个书源吗？此操作不可撤销。'),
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
      for (final url in _selectedSourceUrls) {
        await provider.removeSource(url);
      }
      _exitSelectionMode();
      if (mounted) _showToast('已删除选中的书源');
    }
  }

  Future<void> _batchExportSelected(BookSourceProvider provider) async {
    try {
      final selectedUrls = Set<String>.from(_selectedSourceUrls);
      final selectedSources = provider.sources
          .where((source) => selectedUrls.contains(source.bookSourceUrl))
          .toList(growable: false);

      await provider.exportSources('json', sources: selectedSources);
      _exitSelectionMode();
      if (mounted) _showToast('已导出 ${selectedSources.length} 个书源');
    } catch (e) {
      if (mounted) _showToast('导出失败: $e');
    }
  }

  Future<void> _confirmSourceTest(
    BookSourceProvider provider,
    BookSource source,
  ) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('测试 1 个书源'),
        content: Text(
          '测试词：$_testKeyword\n'
          '检查此书源配置的各个阶段。\n'
          '${source.bookSourceName} · ${Uri.tryParse(source.bookSourceUrl)?.host ?? ''}',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('开始测试'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _runSourceTests(provider, [source]);
    }
  }

  Future<void> _runSourceTests(
    BookSourceProvider provider,
    List<BookSource> sources, {
    List<ValidationType> testTypes = const [],
  }) async {
    if (sources.isEmpty) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (_) => _SourceTestDialog(
        sources: sources,
        provider: provider,
        config: ValidationConfig(
          testKeyword: _testKeyword,
          testTypes: testTypes,
        ),
      ),
    );
    if (mounted) await _loadEvidence();
  }

  Future<void> _shareSource(
    BookSourceProvider provider,
    BookSource source,
  ) async {
    try {
      await provider.shareSources([source]);
    } catch (e) {
      if (mounted) _showToast('分享失败: $e');
    }
  }

  /// 打开书源登录页面
  Future<void> _loginSource(BuildContext context, BookSource source) async {
    if (source.loginUrl?.trim().isNotEmpty != true) {
      // 显示对话框询问是否跳转编辑页面
      final shouldEdit = await showCupertinoDialog<bool>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('未配置登录地址'),
          content: const Text('该书源尚未配置登录地址，是否前往编辑页面添加？'),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('去配置'),
            ),
          ],
        ),
      );

      if (shouldEdit == true && mounted) {
        this.context.goToSourceEdit(source.bookSourceUrl);
      }
      return;
    }

    if (!this.context.mounted) return;
    await LoginButtonWidget.manage(this.context, source);
  }

  void _deleteSource(BookSourceProvider provider, String sourceUrl) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除书源'),
        content: const Text('确定要删除这个书源吗？此操作不可撤销。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              provider.removeSource(sourceUrl);
              _showToast('书源已删除');
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  /// 显示提示
  void _showToast(String message) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (dialogContext.mounted && Navigator.of(dialogContext).canPop()) {
            Navigator.of(dialogContext).pop();
          }
        });
        return Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                decoration: TextDecoration.none,
                fontWeight: FontWeight.normal,
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _EvidenceFilter {
  all('全部证据状态'),
  unverified('未验证'),
  discovery('搜到 / 目录可开'),
  readable('最近读通'),
  attention('待检查 / 需登录');

  const _EvidenceFilter(this.label);
  final String label;

  bool matches(String state) => switch (this) {
    all => true,
    unverified => state == '未验证',
    discovery => state == '搜到' || state == '目录可开',
    readable => state == '最近读通',
    attention => state == '待检查' || state == '需登录',
  };
}

class _SourceTestDialog extends StatefulWidget {
  const _SourceTestDialog({
    required this.sources,
    required this.provider,
    required this.config,
  });

  final List<BookSource> sources;
  final BookSourceProvider provider;
  final ValidationConfig config;

  @override
  State<_SourceTestDialog> createState() => _SourceTestDialogState();
}

class _SourceTestDialogState extends State<_SourceTestDialog> {
  CancelToken? _activeTest;
  final _statuses = <(String, String)>[];
  bool _cancelled = false;

  bool get _done => _cancelled || _statuses.length == widget.sources.length;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    for (final source in widget.sources) {
      final token = _activeTest = CancelToken();
      String status;
      try {
        final result = await widget.provider.testSource(
          source.bookSourceUrl,
          config: widget.config,
          cancelToken: token,
        );
        status = result.status;
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) return;
        status = '请求失败';
      }
      if (!mounted || token.isCancelled) return;
      _activeTest = null;
      setState(() => _statuses.add((source.bookSourceName, status)));
    }
  }

  @override
  void dispose() {
    _activeTest?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: Text(
        _cancelled
            ? '测试已取消'
            : _done
            ? '测试结果'
            : '正在测试',
      ),
      content: Column(
        children: [
          Text('已完成 ${_statuses.length} / ${widget.sources.length}'),
          if (!_done) Text(widget.sources[_statuses.length].bookSourceName),
          for (final (source, status) in _statuses) ...[
            Text(source),
            Text(status),
          ],
        ],
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: _done
              ? () => Navigator.pop(context)
              : () {
                  _activeTest?.cancel();
                  setState(() => _cancelled = true);
                },
          child: Text(_done ? '关闭' : '取消测试'),
        ),
      ],
    );
  }
}
