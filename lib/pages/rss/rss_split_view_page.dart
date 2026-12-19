import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/pages/rss/rss_articles_page.dart';
import 'package:legado_ios/pages/rss/widgets/reader_settings_panel.dart';
import 'package:legado_ios/pages/rss/widgets/rss_action_sheet.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_list_pane.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/responsive_layout.dart';

/// RSS 双栏视图页面（响应式）
class RssSplitViewPage extends StatefulWidget {
  const RssSplitViewPage({
    super.key,
    required this.source,
    this.refreshInvoker,
    this.repository,
  });

  final RssSource source;
  final Future<RssRefreshTask> Function(String sourceUrl, {bool force})?
  refreshInvoker;
  final RssRepository? repository;

  @override
  State<RssSplitViewPage> createState() => _RssSplitViewPageState();
}

class _RssSplitViewPageState extends State<RssSplitViewPage> {
  static const double _wideBreakpoint = 840.0;
  static const double _defaultLeftPanelRatio = 0.35;
  static const double _minLeftPanelWidth = 280.0;
  static const double _minRightPanelWidth = 520.0;
  RssArticle? _selectedArticle;
  late RssSource _source = widget.source;

  void _sourceEdited(RssSource source) {
    if (!mounted) return;
    setState(() {
      _source = source;
      _selectedArticle = null;
    });
  }

  @override
  void didUpdateWidget(covariant RssSplitViewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source) {
      _source = widget.source;
      _selectedArticle = null;
    }
  }

  /// 左侧面板宽度比例（0.0 ~ 1.0）
  double _leftPanelRatio = _defaultLeftPanelRatio;

  /// 最小/最大比例约束
  static const double _minRatio = 0.20;
  static const double _maxRatio = 0.60;

  /// 分割线宽度
  static const double _dividerWidth = 8.0;

  /// 是否正在拖拽
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    return ResponsiveLayout(
      breakpoint: _wideBreakpoint,
      // Each saved revision owns a fresh provider. In-flight reads for the
      // previous revision cannot mask a rename, even when the URL is unchanged.
      narrowLayout: RssArticlesPage(
        key: ObjectKey(_source),
        source: _source,
        onSourceEdited: _sourceEdited,
        refreshInvoker: widget.refreshInvoker,
        repository: widget.repository,
      ),
      wideLayout: _buildWideLayout(),
    );
  }

  Widget _buildWideLayout() {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            final ratioBounds = _ratioBounds(totalWidth);
            final leftWidth = (totalWidth * _leftPanelRatio).clamp(
              totalWidth * ratioBounds.$1,
              totalWidth * ratioBounds.$2,
            );
            final rightWidth = totalWidth - leftWidth - _dividerWidth;

            return Row(
              children: [
                // 左侧：文章列表
                SizedBox(
                  key: const ValueKey('rss-split-left-pane'),
                  width: leftWidth,
                  child: RssArticleListPane(
                    key: ObjectKey(_source),
                    scope: RssArticleListScope.source(_source),
                    onSourceEdited: _sourceEdited,
                    refreshInvoker: widget.refreshInvoker,
                    repository: widget.repository,
                    selectedArticle: _selectedArticle,
                    embedded: true,
                    autoSelectFirstArticle: false,
                    onArticleSelected: (article) {
                      setState(() => _selectedArticle = article);
                    },
                  ),
                ),
                // 可拖拽分割线
                _buildDraggableDivider(totalWidth),
                // 右侧：阅读内容（带滚动条）
                SizedBox(
                  width: rightWidth,
                  child: _selectedArticle == null
                      ? const _EmptyDetailPane()
                      : _RightContentPane(
                          key: ValueKey(_selectedArticle!.link),
                          article: _selectedArticle!,
                          source: _source,
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 构建可拖拽的分割线
  Widget _buildDraggableDivider(double totalWidth) {
    final dividerColor = _isDragging
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).dividerColor;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        key: const ValueKey('rss-split-divider'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          setState(() => _isDragging = true);
        },
        onHorizontalDragUpdate: (details) {
          final ratioBounds = _ratioBounds(totalWidth);
          setState(() {
            final newRatio = _leftPanelRatio + (details.delta.dx / totalWidth);
            _leftPanelRatio = newRatio.clamp(ratioBounds.$1, ratioBounds.$2);
          });
        },
        onHorizontalDragEnd: (_) {
          setState(() => _isDragging = false);
        },
        onDoubleTap: () {
          // 双击恢复默认比例
          setState(() => _leftPanelRatio = _defaultLeftPanelRatio);
        },
        child: Container(
          width: _dividerWidth,
          color: Colors.transparent,
          child: Center(child: Container(width: 1, color: dividerColor)),
        ),
      ),
    );
  }

  (double, double) _ratioBounds(double totalWidth) {
    final minRatio = (totalWidth <= 0)
        ? _minRatio
        : (_minLeftPanelWidth / totalWidth).clamp(_minRatio, _maxRatio);
    final maxRatio = (totalWidth <= 0)
        ? _maxRatio
        : ((totalWidth - _dividerWidth - _minRightPanelWidth) / totalWidth)
              .clamp(_minRatio, _maxRatio);

    if (maxRatio < minRatio) {
      return (minRatio, minRatio);
    }
    return (minRatio, maxRatio);
  }
}

enum _DetailPaneMenuAction {
  openInBrowser('浏览器打开', Icons.open_in_new_rounded),
  readerSettings('阅读设置', Icons.text_fields_rounded);

  final String label;
  final IconData icon;
  const _DetailPaneMenuAction(this.label, this.icon);
}

/// 右侧内容面板
class _RightContentPane extends StatefulWidget {
  const _RightContentPane({
    super.key,
    required this.article,
    required this.source,
  });

  final RssArticle article;
  final RssSource source;

  @override
  State<_RightContentPane> createState() => _RightContentPaneState();
}

class _RightContentPaneState extends State<_RightContentPane> {
  static const double _headerActionExtent = 48;
  // Five touch targets, horizontal padding and the enclosing border.
  static const double _fullHeaderWidth = 5 * _headerActionExtent + 10;
  final GlobalKey<RssArticleReaderContentState> _contentKey = GlobalKey();
  bool _isStarred = false;
  bool _isLoadingStarState = true;
  bool _isUpdatingStar = false;

  @override
  void initState() {
    super.initState();
    _loadStarredState();
  }

  Future<void> _loadStarredState() async {
    try {
      final starProvider = context.read<RssStarProvider>();
      final isStarred = await starProvider.isStarred(
        widget.article.origin,
        widget.article.link,
      );
      if (!mounted) return;
      setState(() {
        _isStarred = isStarred;
        _isLoadingStarState = false;
      });
    } catch (e) {
      AppLogger.instance.error('[RssSplitView] 读取右侧收藏状态失败', e);
      if (!mounted) return;
      setState(() => _isLoadingStarState = false);
    }
  }

  Future<void> _toggleStar() async {
    if (_isUpdatingStar) return;
    setState(() => _isUpdatingStar = true);
    try {
      final starProvider = context.read<RssStarProvider>();
      final newState = await starProvider.toggleStar(widget.article);
      if (!mounted) return;
      setState(() {
        _isStarred = newState;
        _isUpdatingStar = false;
      });
      _showFeedback(newState ? '已添加到收藏' : '已取消收藏');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingStar = false);
      _showFeedback('操作失败: $e');
    }
  }

  void _showFeedback(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  Widget _buildHeaderActionButton({
    required String tooltip,
    required IconData icon,
    VoidCallback? onPressed,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      color: color,
      iconSize: 20,
      visualDensity: VisualDensity.standard,
      constraints: const BoxConstraints(
        minWidth: _headerActionExtent,
        minHeight: _headerActionExtent,
      ),
      padding: EdgeInsets.zero,
      splashRadius: 18,
    );
  }

  void _handleDetailMenuAction(_DetailPaneMenuAction action) {
    switch (action) {
      case _DetailPaneMenuAction.openInBrowser:
        _contentKey.currentState?.openInExternalBrowser();
        break;
      case _DetailPaneMenuAction.readerSettings:
        showReaderSettingsPanel(context);
        break;
    }
  }

  Widget _buildHeaderActions(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColorTokens.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _fullHeaderWidth),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < _fullHeaderWidth;
          final backgroundColor = theme.brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.06)
              : const Color(0xFFF5F7FA);
          final borderColor = compact
              ? theme.dividerColor.withValues(alpha: 0.55)
              : tokens.primary.withValues(alpha: 0.10);

          return DecoratedBox(
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isLoadingStarState)
                    const SizedBox(
                      width: _headerActionExtent,
                      height: _headerActionExtent,
                      child: Center(
                        child: CupertinoActivityIndicator(radius: 8),
                      ),
                    )
                  else
                    _buildHeaderActionButton(
                      tooltip: _isStarred ? '取消收藏' : '收藏',
                      onPressed: _isUpdatingStar ? null : _toggleStar,
                      icon: _isStarred
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: _isStarred
                          ? theme.colorScheme.primary
                          : theme.iconTheme.color,
                    ),
                  _buildHeaderActionButton(
                    tooltip: '重新提取正文',
                    onPressed: () =>
                        _contentKey.currentState?.retryContentExtraction(),
                    icon: Icons.refresh_rounded,
                  ),
                  _buildHeaderActionButton(
                    tooltip: '网页查看',
                    onPressed: () =>
                        _contentKey.currentState?.switchToWebViewMode(),
                    icon: Icons.public_rounded,
                  ),
                  if (!compact) ...[
                    _buildHeaderActionButton(
                      tooltip: '浏览器打开',
                      onPressed: () =>
                          _contentKey.currentState?.openInExternalBrowser(),
                      icon: Icons.open_in_new_rounded,
                    ),
                    _buildHeaderActionButton(
                      tooltip: '阅读设置',
                      onPressed: () => showReaderSettingsPanel(context),
                      icon: Icons.text_fields_rounded,
                    ),
                  ] else
                    PopupMenuButton<_DetailPaneMenuAction>(
                      tooltip: '更多操作',
                      icon: const Icon(Icons.more_horiz_rounded),
                      position: PopupMenuPosition.under,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      onSelected: _handleDetailMenuAction,
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      constraints: const BoxConstraints(
                        minWidth: _headerActionExtent,
                        minHeight: _headerActionExtent,
                      ),
                      splashRadius: 18,
                      itemBuilder: (context) => _DetailPaneMenuAction.values
                          .map(
                            (action) => PopupMenuItem<_DetailPaneMenuAction>(
                              value: action,
                              child: RssMenuLabel(action.icon, action.label),
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RssArticleReaderContent(
      key: _contentKey,
      article: widget.article,
      source: widget.source,
      showAppBar: false,
      headerTrailing: _buildHeaderActions(context),
    );
  }
}

/// 右侧空状态面板
class _EmptyDetailPane extends StatelessWidget {
  const _EmptyDetailPane();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.article_outlined, size: 72, color: scheme.outline),
          const SizedBox(height: 16),
          Text(
            '选择一篇文章开始阅读',
            style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
