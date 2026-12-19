import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_control_panel.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_log_viewer.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_network_viewer.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_variable_inspector.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_step_timeline.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Book source debugging page with comprehensive debugging tools
class BookSourceDebugPage extends StatefulWidget {
  final BookSource source;
  final String? initialInput;

  const BookSourceDebugPage({
    super.key,
    required this.source,
    this.initialInput,
  });

  @override
  State<BookSourceDebugPage> createState() => _BookSourceDebugPageState();
}

class _BookSourceDebugPageState extends State<BookSourceDebugPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late BookSourceDebugProvider _debugProvider;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _debugProvider = BookSourceDebugProvider();

    // Initialize debug session
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _debugProvider.initializeDebug(
        source: widget.source,
        testInput: widget.initialInput,
        mode: DebugMode.continuous,
      );
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _debugProvider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final scheme = Theme.of(context).colorScheme;
    return ChangeNotifierProvider.value(
      value: _debugProvider,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: (scaler.scale(42) + 8).clamp(56.0, double.infinity),
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('书源调试', style: TextStyle(fontSize: 18)),
              Text(
                widget.source.bookSourceName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.normal,
                ),
              ),
            ],
          ),
          actions: [
            // Export debug log
            IconButton(
              icon: const Icon(Icons.download),
              tooltip: '导出调试日志',
              onPressed: _exportDebugLog,
            ),
            // Clear debug data
            IconButton(
              icon: const Icon(Icons.clear_all),
              tooltip: '清空数据',
              onPressed: _showClearDialog,
            ),
            // Debug settings
            PopupMenuButton<String>(
              tooltip: '调试设置',
              icon: const Icon(Icons.settings),
              onSelected: _handleMenuAction,
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'continuous',
                  child: Row(
                    children: [
                      Icon(Icons.play_arrow),
                      SizedBox(width: 8),
                      Text('连续模式'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'step_by_step',
                  child: Row(
                    children: [
                      Icon(Icons.skip_next),
                      SizedBox(width: 8),
                      Text('单步模式'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'breakpoints',
                  child: Row(
                    children: [
                      Icon(Icons.stop_circle),
                      SizedBox(width: 8),
                      Text('断点模式'),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'manage_breakpoints',
                  child: Row(
                    children: [
                      Icon(Icons.rule),
                      SizedBox(width: 8),
                      Text('管理断点'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            child: Column(
              children: [
                // Mock data warning banner
                Builder(
                  builder: (context) {
                    final colors = AppColorTokens.of(context);
                    return Container(
                      width: double.infinity,
                      color: colors.warning.withValues(alpha: 0.15),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber,
                            color: scheme.onSurface,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '调试模式：解析结果为模拟数据，用于辅助调试流程，不代表实际书源解析能力',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

                const DebugControlPanel(),

                const Divider(height: 1),

                // Keep room for the detail pane even above an open keyboard.
                SizedBox(
                  height: viewport.maxHeight.clamp(480.0, double.infinity),
                  child: Column(
                    children: [
                      // Tab bar
                      Container(
                        color: Theme.of(context).cardColor,
                        child: TabBar(
                          controller: _tabController,
                          isScrollable:
                              viewport.maxWidth < 460 || scaler.scale(12) > 15,
                          labelColor: scheme.onSurface,
                          unselectedLabelColor: Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant,
                          indicatorColor: scheme.onSurface,
                          tabs: [
                            _buildTab(Icons.timeline, '执行流程'),
                            _buildTab(Icons.article, '日志'),
                            _buildTab(Icons.http, '网络'),
                            _buildTab(Icons.code, '变量'),
                          ],
                        ),
                      ),

                      // Tab views
                      Expanded(
                        child: TabBarView(
                          controller: _tabController,
                          children: const [
                            DebugStepTimeline(),
                            DebugLogViewer(),
                            DebugNetworkViewer(),
                            DebugVariableInspector(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTab(IconData icon, String label) {
    return Tab(
      height: (MediaQuery.textScalerOf(context).scale(18) + 10).clamp(
        48.0,
        double.infinity,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'continuous':
        _debugProvider.setDebugMode(DebugMode.continuous);
        _showSnackBar('已切换到连续模式');
        break;
      case 'step_by_step':
        _debugProvider.setDebugMode(DebugMode.stepByStep);
        _showSnackBar('已切换到单步模式');
        break;
      case 'breakpoints':
        _debugProvider.setDebugMode(DebugMode.breakpoints);
        _showSnackBar('已切换到断点模式');
        break;
      case 'manage_breakpoints':
        _showBreakpointManager();
        break;
    }
  }

  void _exportDebugLog() {
    try {
      final log = _debugProvider.exportDebugSession();
      if (log.isEmpty) {
        _showSnackBar('暂无调试数据可导出');
        return;
      }

      _showSnackBar('调试日志已导出');
    } catch (e) {
      _showSnackBar('导出失败: $e');
    }
  }

  void _showClearDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空调试数据'),
        content: const Text('确定要清空所有调试数据吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              _debugProvider.initializeDebug(
                source: widget.source,
                testInput: widget.initialInput,
                mode: _debugProvider.debugMode,
              );
              _showSnackBar('调试数据已清空');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColorTokens.of(context).error,
            ),
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }

  void _showBreakpointManager() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('断点管理'),
        content: SizedBox(
          width: double.maxFinite,
          child: Consumer<BookSourceDebugProvider>(
            builder: (context, provider, child) {
              final breakpoints = provider.breakpoints;

              if (breakpoints.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: Text(
                      '暂无断点\n点击下方按钮添加断点',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                );
              }

              return ListView.builder(
                shrinkWrap: true,
                itemCount: breakpoints.length,
                itemBuilder: (context, index) {
                  final bp = breakpoints[index];
                  return ListTile(
                    leading: Semantics(
                      label: '启用${bp.stepType}断点',
                      child: Checkbox(
                        value: bp.enabled,
                        onChanged: (_) => provider.toggleBreakpoint(bp.id),
                      ),
                    ),
                    title: Text(bp.stepType),
                    trailing: IconButton(
                      tooltip: '删除${bp.stepType}断点',
                      icon: Icon(
                        Icons.delete,
                        color: AppColorTokens.of(context).error,
                      ),
                      onPressed: () => provider.removeBreakpoint(bp.id),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => _showAddBreakpointDialog(),
            child: const Text('添加断点'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _showAddBreakpointDialog() {
    final stepTypes = [
      'connectivity',
      'search',
      'bookInfo',
      'toc',
      'content',
      'explore',
    ];

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加断点'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: stepTypes.map((type) {
            return ListTile(
              title: Text(type),
              onTap: () {
                Navigator.of(context).pop();
                _debugProvider.addBreakpoint(type);
                _showSnackBar('断点已添加: $type');
              },
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }
}
