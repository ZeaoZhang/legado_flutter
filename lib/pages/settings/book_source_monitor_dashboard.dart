import 'package:flutter/cupertino.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 书源监控面板
/// iOS 原生风格设计
///
/// 显示：
/// 1. 总体统计（成功率、响应时间等）
/// 2. 书源健康度排名
/// 3. 错误类型分布
/// 4. 技术指标（WebView 使用率、Cloudflare 触发率等）
class BookSourceMonitorDashboard extends StatefulWidget {
  const BookSourceMonitorDashboard({super.key});

  @override
  State<BookSourceMonitorDashboard> createState() =>
      _BookSourceMonitorDashboardState();
}

class _BookSourceMonitorDashboardState
    extends State<BookSourceMonitorDashboard> {
  final _fetchService = EnhancedBookSourceFetchService.instance;
  AnalyticsReport? _report;
  Map<String, dynamic>? _healthSummary;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    await _fetchService.initialize();
    if (!mounted) return;
    setState(() {
      _report = _fetchService.generateReport(period: const Duration(days: 7));
      _healthSummary = _fetchService.getHealthSummary();
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(
            context,
            '书源监控',
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _loadData,
              child: const Icon(
                CupertinoIcons.refresh,
                semanticLabel: '刷新书源监控',
              ),
            ),
          ),
          // 内容
          if (_isLoading)
            const SliverFillRemaining(
              child: Center(child: CupertinoActivityIndicator(radius: 14)),
            )
          else if ((_report?.totalRequests ?? 0) == 0 &&
              (_report?.cacheLookups ?? 0) == 0 &&
              (_healthSummary?['total'] ?? 0) == 0)
            const SliverFillRemaining(
              child: AppStatusPanel(
                icon: CupertinoIcons.chart_bar,
                title: '暂无请求记录',
                message: '搜索或阅读后，可查看最近 7 天的书源请求。',
              ),
            )
          else
            SettingsContentSliver(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  // 总体统计
                  _buildOverviewSection(tokens),
                  const SizedBox(height: 16),
                  // 书源健康度
                  _buildHealthSection(tokens),
                  const SizedBox(height: 16),
                  // 技术指标
                  _buildTechnicalSection(tokens),
                  const SizedBox(height: 16),
                  // 失败分析
                  _buildErrorSection(tokens),
                  const SizedBox(height: 16),
                  // 操作
                  _buildActionSection(tokens),
                  const SizedBox(height: 32),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOverviewSection(AppColorTokens tokens) {
    if (_report == null) return const SizedBox();

    return SettingSection(
      title: '最近 7 天',
      children: [
        _buildStatTile(
          '总请求数',
          '${_report!.totalRequests}',
          CupertinoIcons.number,
          tokens.primary,
        ),
        _buildStatTile(
          '成功率',
          '${(_report!.successRate * 100).toStringAsFixed(1)}%',
          CupertinoIcons.checkmark_circle,
          _getSuccessRateColor(_report!.successRate, tokens),
        ),
        _buildStatTile(
          '平均响应时间',
          '${_report!.avgResponseTime.toStringAsFixed(0)}ms',
          CupertinoIcons.speedometer,
          tokens.warning,
        ),
      ],
    );
  }

  Widget _buildHealthSection(AppColorTokens tokens) {
    if (_healthSummary == null) return const SizedBox();

    return SettingSection(
      title: '书源健康度（累计）',
      children: [
        _buildStatTile(
          '已监控书源',
          '${_healthSummary!['total']}',
          CupertinoIcons.book,
          tokens.primary,
        ),
        _buildStatTile(
          '健康书源',
          '${_healthSummary!['healthy']}',
          CupertinoIcons.heart_fill,
          tokens.success,
        ),
        _buildStatTile(
          '不健康书源',
          '${_healthSummary!['unhealthy']}',
          CupertinoIcons.exclamationmark_triangle,
          tokens.warning,
        ),
        _buildStatTile(
          '已禁用书源',
          '${_healthSummary!['disabled']}',
          CupertinoIcons.nosign,
          tokens.error,
        ),
        _buildStatTile(
          '总体成功率',
          '${((_healthSummary!['overallSuccessRate'] ?? 0) * 100).toStringAsFixed(1)}%',
          CupertinoIcons.chart_bar,
          _getSuccessRateColor(
            _healthSummary!['overallSuccessRate'] ?? 0,
            tokens,
          ),
        ),
      ],
    );
  }

  Widget _buildTechnicalSection(AppColorTokens tokens) {
    if (_report == null) return const SizedBox();

    return SettingSection(
      title: '技术指标',
      children: [
        _buildStatTile(
          'Cloudflare 触发率',
          '${(_report!.cloudflareRate * 100).toStringAsFixed(1)}%',
          CupertinoIcons.shield,
          tokens.subtitleText,
        ),
        _buildStatTile(
          'WebView 使用率',
          '${(_report!.webViewUsageRate * 100).toStringAsFixed(1)}%',
          CupertinoIcons.globe,
          tokens.primary,
        ),
        _buildStatTile(
          '代理使用率',
          '${(_report!.proxyUsageRate * 100).toStringAsFixed(1)}%',
          CupertinoIcons.lock,
          tokens.warning,
        ),
        _buildStatTile(
          '章节缓存命中率',
          _report!.cacheLookups > 0
              ? '${(_report!.cacheHitRate * 100).toStringAsFixed(1)}%'
              : '暂无数据',
          CupertinoIcons.arrow_2_circlepath,
          tokens.success,
        ),
      ],
    );
  }

  Widget _buildErrorSection(AppColorTokens tokens) {
    if (_report == null) return const SizedBox();

    return SettingSection(
      title: '失败分析',
      children: [
        // 失败最多的书源
        if (_report!.topFailingSources.isNotEmpty)
          SettingActionTile(
            leading: SettingRowIcon(
              CupertinoIcons.exclamationmark_circle,
              color: tokens.error,
            ),
            title: '失败最多的书源',
            subtitle: _report!.topFailingSources.take(5).join('、'),
          ),
        // 错误类型分布
        if (_report!.errorTypeDistribution.isNotEmpty)
          SettingActionTile(
            leading: const SettingRowIcon(CupertinoIcons.doc_text),
            title: '错误类型分布',
            subtitle: _report!.errorTypeDistribution.entries
                .map((e) => '${e.key}: ${e.value}次')
                .join('、'),
          ),
        if (_report!.topFailingSources.isEmpty &&
            _report!.errorTypeDistribution.isEmpty)
          SettingActionTile(
            leading: SettingRowIcon(
              CupertinoIcons.checkmark_seal,
              color: tokens.success,
            ),
            title: '暂无失败记录',
            subtitle: '最近 7 天未记录到失败请求',
          ),
      ],
    );
  }

  Widget _buildActionSection(AppColorTokens tokens) {
    return SettingSection(
      title: '操作',
      children: [
        SettingActionTile(
          title: '查看详细报告',
          subtitle: '查看完整的统计报告',
          leading: const SettingRowIcon(CupertinoIcons.doc_chart),
          onTap: _showDetailedReport,
        ),
        SettingActionTile(
          title: '书源健康度排名',
          subtitle: '按健康度查看前 20 个书源',
          leading: const SettingRowIcon(CupertinoIcons.list_number),
          onTap: _showHealthRanking,
        ),
        SettingActionTile(
          title: '重置所有统计',
          showChevron: false,
          subtitle: '清除所有监控数据',
          leading: SettingRowIcon(CupertinoIcons.trash, color: tokens.warning),
          onTap: _resetAllStats,
        ),
      ],
    );
  }

  Widget _buildStatTile(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return IOSListTile(
      leading: SettingRowIcon(icon, color: color),
      title: title,
      trailing: Text(
        value,
        style: TextStyle(color: AppColorTokens.of(context).subtitleText),
      ),
    );
  }

  Color _getSuccessRateColor(double rate, AppColorTokens tokens) {
    if (rate >= 0.9) return tokens.success;
    if (rate >= 0.7) return tokens.warning;
    return tokens.error;
  }

  Widget _buildSheetHeader(String title) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final titleWidget = Text(
            title,
            maxLines: constraints.maxWidth < 320 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          );
          final closeButton = CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          );

          if (constraints.maxWidth < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleWidget,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: closeButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: titleWidget),
              const SizedBox(width: 12),
              closeButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildRankingInfoChip(String label, AppColorTokens tokens) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.systemGray5,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, color: tokens.systemGray),
      ),
    );
  }

  Widget _buildHealthLevelBadge(String level, AppColorTokens tokens) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: _getHealthLevelColor(level, tokens),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(level, style: const TextStyle(fontSize: 12)),
    );
  }

  void _showDetailedReport() {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.7,
          minHeight: 340,
          maxHeight: 620,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: backgroundColor,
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
                    color: isDark ? Colors.white24 : Colors.black26,
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
                // 标题栏
                _buildSheetHeader('详细统计报告'),
                const Divider(height: 1),
                // 内容
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _report.toString(),
                      style: const TextStyle(fontSize: 14),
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

  void _showHealthRanking() {
    final healthMonitor = _fetchService.healthMonitor;
    final topSources = healthMonitor.getTopSources(20);
    final tokens = AppColorTokens.of(context);
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.7,
          minHeight: 340,
          maxHeight: 620,
        );
        return Container(
          height: panelHeight,
          decoration: BoxDecoration(
            color: backgroundColor,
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
                    color: isDark ? Colors.white24 : Colors.black26,
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
                // 标题栏
                _buildSheetHeader('书源健康度排名（Top 20）'),
                const Divider(height: 1),
                // 列表
                Expanded(
                  child: ListView.separated(
                    itemCount: topSources.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final health = topSources[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final levelBadge = _buildHealthLevelBadge(
                              health.healthLevel,
                              tokens,
                            );
                            final infoChips = Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _buildRankingInfoChip(
                                  '成功率 ${(health.successRate * 100).toStringAsFixed(1)}%',
                                  tokens,
                                ),
                                _buildRankingInfoChip(
                                  '响应 ${health.avgResponseTime.toStringAsFixed(0)}ms',
                                  tokens,
                                ),
                                if (constraints.maxWidth < 360) levelBadge,
                              ],
                            );

                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // 排名
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: index < 3
                                        ? const Color(0xFFFFD700)
                                        : (isDark
                                              ? Colors.white24
                                              : Colors.black12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Text(
                                      '${index + 1}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: index < 3
                                            ? Colors.white
                                            : (isDark
                                                  ? Colors.white
                                                  : Colors.black87),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        health.sourceName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      infoChips,
                                    ],
                                  ),
                                ),
                                if (constraints.maxWidth >= 360) ...[
                                  const SizedBox(width: 12),
                                  levelBadge,
                                ],
                              ],
                            );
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

  Color _getHealthLevelColor(String level, AppColorTokens tokens) {
    switch (level) {
      case '优秀':
        return tokens.success.withValues(alpha: 0.2);
      case '良好':
        return tokens.primary.withValues(alpha: 0.2);
      case '一般':
        return const Color(0xFFFFCC00).withValues(alpha: 0.2);
      case '较差':
        return tokens.warning.withValues(alpha: 0.2);
      case '极差':
        return tokens.error.withValues(alpha: 0.2);
      default:
        return tokens.systemGray.withValues(alpha: 0.2);
    }
  }

  Future<void> _resetAllStats() async {
    final confirm = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('确认重置'),
        content: const Text('确定要重置所有统计数据吗？此操作不可恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('重置'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      try {
        await _fetchService.resetAll();
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('部分统计未能清除，请重试')));
        await _loadData();
        return;
      }
      if (!mounted) return;
      await _loadData();

      if (mounted) {
        // 使用 iOS 风格提示
        showCupertinoDialog(
          context: context,
          builder: (context) => CupertinoAlertDialog(
            title: const Text('完成'),
            content: const Text('所有统计已重置'),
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
  }
}
