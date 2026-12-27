import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'dart:async';

import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/services/cookie/cookie_warmup_service.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/providers/explore_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/pages/book/explore/explore_result_page.dart';
import 'package:legado_ios/utils/share_helper.dart';

/// 书源发现页面
/// 显示单个书源的所有发现规则（标签形式）
class ExploreSourcePage extends StatefulWidget {
  final BookSource source;

  const ExploreSourcePage({super.key, required this.source});

  @override
  State<ExploreSourcePage> createState() => _ExploreSourcePageState();
}

class _ExploreSourcePageState extends State<ExploreSourcePage>
    with TickerProviderStateMixin {
  TabController? _tabController;
  List<ExploreKind> _rules = [];
  bool _isLoadingRules = true;
  String? _rulesLoadError;

  /// 发现列表页为了性能会按需加载“轻量字段投影”的 BookSource（不含 rule_* 大字段）。
  /// 进入书源发现页时，这里再按 URL 从数据库加载完整书源，确保后续解析/请求可用。
  BookSource? _fullSource;

  /// 缓存 ExploreProvider 引用，避免在 dispose 中使用 context.read
  ExploreProvider? _exploreProvider;

  BookSource get _effectiveSource => _fullSource ?? widget.source;

  @override
  void initState() {
    super.initState();
    _loadRulesAsync();
    // 预热规则中可能需要的 Cookie，但不在后台发现请求期间打断用户。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _warmupExploreCookies();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 在 didChangeDependencies 中缓存 Provider 引用，这是安全的时机
    _exploreProvider ??= context.read<ExploreProvider>();
  }

  /// 异步加载规则（支持 JS 动态生成）
  Future<void> _loadRulesAsync() async {
    // 保存旧的 controller 引用，用于后续安全 dispose
    final oldController = _tabController;

    setState(() {
      _isLoadingRules = true;
      _rulesLoadError = null;
      // 在加载期间，先将 controller 设为 null，避免 build 时使用已 disposed 的 controller
      _tabController = null;
    });

    final exploreProvider = context.read<ExploreProvider>();
    try {
      // 先同步读取依赖，避免跨 async gap 使用 BuildContext（lint: use_build_context_synchronously）
      final repo = context.read<BookSourceRepository>();
      final exploreService = context.read<BookSourceExploreService>();

      // 先从数据库加载完整书源（避免列表页传入的 BookSource 缺少 rule_* 字段）
      final loaded = await repo.getBookSourceByUrl(widget.source.bookSourceUrl);
      _fullSource = loaded ?? widget.source;

      _rules = await exploreService.getExploreKindsAsync(_effectiveSource);

      if (mounted) {
        exploreProvider.updateExploreKindCount(_effectiveSource, _rules.length);
      }

      if (_rules.isNotEmpty && mounted) {
        // 创建新的 controller
        _tabController = TabController(length: _rules.length, vsync: this)
          ..addListener(_onCategoryChanged);
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error('[ExploreSourcePage] 加载规则失败', e, stackTrace);
      if (mounted) {
        const message = '无法加载分类，请重试。';
        _rulesLoadError = message;
        exploreProvider.rememberCategoryLoadError(_effectiveSource, message);
      }
    } finally {
      // 安全地 dispose 旧的 controller（在创建新的之后）
      oldController?.dispose();

      if (mounted) {
        setState(() {
          _isLoadingRules = false;
        });
      }
    }
  }

  void _onCategoryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshCurrentCategory() async {
    if (!mounted) return;
    if (_rules.isEmpty || _tabController == null) {
      await _loadRulesAsync();
      return;
    }
    final rule = _rules[_tabController!.index];
    final provider = context.read<ExploreProvider>();
    if (provider.currentSource == _effectiveSource &&
        provider.currentRule == rule) {
      await provider.refresh();
    } else {
      await provider.selectSource(_effectiveSource);
      await provider.selectRule(rule);
    }
  }

  void _warmupExploreCookies() {
    final exploreUrl = _effectiveSource.exploreUrl;
    if (exploreUrl == null || exploreUrl.isEmpty) return;
    unawaited(CookieWarmupService.instance.warmupFromText(exploreUrl));
  }

  @override
  void dispose() {
    // 取消所有进行中的发现请求，避免页面退出后继续加载
    // 使用缓存的 Provider 引用，避免在 dispose 中使用 context.read
    // silent: true 避免在 dispose 期间调用 notifyListeners() 导致报错
    _exploreProvider?.cancelAllRequests(silent: true);
    _tabController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ExploreProvider>(
      builder: (context, provider, child) {
        // 认证失败留在发现结果页展示，不打断后台搜索弹出登录对话框。
        return Scaffold(
          appBar: AppBar(
            title: Text(_effectiveSource.bookSourceName),
            actions: [
              if (SourceCredentialStore.canLogin(_effectiveSource))
                LoginButtonWidget(
                  bookSource: _effectiveSource,
                  compact: true,
                  onLoginSuccess: _refreshCurrentCategory,
                ),
              IconButton(
                tooltip: '分享书源',
                icon: const Icon(Icons.share),
                onPressed: _shareSource,
              ),
              IconButton(
                tooltip: '书源信息',
                icon: const Icon(Icons.info_outline),
                onPressed: _showSourceInfo,
              ),
              PopupMenuButton<_ExploreSourceMenuAction>(
                tooltip: '更多操作',
                enabled: !_isLoadingRules,
                onSelected: (action) async {
                  final exploreProvider = context.read<ExploreProvider>();
                  final messenger = ScaffoldMessenger.of(context);
                  switch (action) {
                    case _ExploreSourceMenuAction.refreshExploreKindsCache:
                      await exploreProvider.clearExploreKindCountCache(
                        _effectiveSource,
                      );
                      if (!mounted) return;
                      await _loadRulesAsync();
                      if (!mounted || _rulesLoadError != null) return;
                      messenger.showSnackBar(
                        const SnackBar(content: Text('已刷新分类缓存')),
                      );
                      break;
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: _ExploreSourceMenuAction.refreshExploreKindsCache,
                    child: Text('刷新分类缓存'),
                  ),
                ],
              ),
            ],
            bottom: _rules.isEmpty || _tabController == null
                ? null
                : TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tabs: _rules.map((rule) {
                      return Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              rule.isGridStyle ? Icons.grid_view : Icons.list,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(rule.title),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
          body: _buildBody(),
        );
      },
    );
  }

  /// 构建页面主体
  Widget _buildBody() {
    // 加载中
    if (_isLoadingRules) {
      return const Center(child: CircularProgressIndicator());
    }

    // 加载出错
    if (_rulesLoadError != null) {
      return _buildErrorView(_rulesLoadError!);
    }

    // 空规则
    if (_rules.isEmpty) {
      return _buildEmptyView();
    }

    // 正常显示
    return _buildTabBarView();
  }

  /// 构建错误视图（紧凑版）
  Widget _buildErrorView(String error) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 32, color: color),
            const SizedBox(height: 12),
            Text(
              '加载发现规则失败',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              error,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _loadRulesAsync,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建标签页视图
  Widget _buildTabBarView() {
    if (_tabController == null) {
      return _buildEmptyView();
    }
    return TabBarView(
      controller: _tabController,
      children: [
        for (var i = 0; i < _rules.length; i++)
          ExploreResultPage(
            key: ValueKey((i, _rules[i])),
            source: _effectiveSource,
            rule: _rules[i],
            isActive: i == _tabController!.index,
          ),
      ],
    );
  }

  /// 构建空视图
  Widget _buildEmptyView() {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
          const SizedBox(height: 16),
          Text('暂无分类', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            '该书源暂未提供可浏览的分类',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// 分享书源
  Future<void> _shareSource() async {
    try {
      await ShareHelper.shareText(
        '${_effectiveSource.bookSourceName}\n${_effectiveSource.bookSourceUrl}',
        context: context,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('分享书源失败')));
    }
  }

  /// 显示书源信息
  void _showSourceInfo() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_effectiveSource.bookSourceName),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildInfoRow('URL', _effectiveSource.bookSourceUrl),
              if (_effectiveSource.bookSourceGroup != null)
                _buildInfoRow('分组', _effectiveSource.bookSourceGroup!),
              _buildInfoRow('发现规则数', _rules.length.toString()),
              _buildInfoRow('权重', _effectiveSource.weight.toString()),
              if (_effectiveSource.bookSourceComment != null &&
                  _effectiveSource.bookSourceComment!.isNotEmpty)
                _buildInfoRow('说明', _effectiveSource.bookSourceComment!),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelWidget = Text(
            '$label:',
            style: const TextStyle(fontWeight: FontWeight.bold),
          );
          final valueWidget = Text(value);

          if (constraints.maxWidth < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelWidget, const SizedBox(height: 2), valueWidget],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 80, child: labelWidget),
              Expanded(child: valueWidget),
            ],
          );
        },
      ),
    );
  }
}

enum _ExploreSourceMenuAction { refreshExploreKindsCache }
