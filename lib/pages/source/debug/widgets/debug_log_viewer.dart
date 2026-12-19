import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Log viewer with filtering and search capabilities
class DebugLogViewer extends StatefulWidget {
  const DebugLogViewer({super.key});

  @override
  State<DebugLogViewer> createState() => _DebugLogViewerState();
}

class _DebugLogViewerState extends State<DebugLogViewer> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  bool _autoScroll = true;

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BookSourceDebugProvider>(
      builder: (context, provider, child) {
        // Auto-scroll to bottom when new logs arrive
        if (_autoScroll && provider.filteredLogs.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scrollController.hasClients) {
              _scrollController.animateTo(
                _scrollController.position.maxScrollExtent,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
              );
            }
          });
        }

        return Column(
          children: [
            // Filter and search bar
            _buildFilterBar(provider),

            const Divider(height: 1),

            // Log list
            Expanded(
              child: provider.filteredLogs.isEmpty
                  ? _buildEmptyState()
                  : _buildLogList(provider),
            ),

            // Footer with stats
            _buildFooter(provider),
          ],
        );
      },
    );
  }

  Widget _buildFilterBar(BookSourceDebugProvider provider) {
    return Container(
      padding: const EdgeInsets.all(12),
      color: Theme.of(context).cardColor,
      child: Column(
        children: [
          // Search field
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: '搜索日志内容...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: '清空日志搜索',
                            icon: const Icon(Icons.clear, size: 20),
                            onPressed: () {
                              _searchController.clear();
                              provider.setLogFilter('');
                            },
                          )
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onChanged: (value) {
                    provider.setLogFilter(value);
                  },
                ),
              ),
              const SizedBox(width: 8),
              // Auto-scroll toggle
              IconButton(
                icon: Icon(
                  _autoScroll
                      ? Icons.arrow_downward
                      : Icons.arrow_downward_outlined,
                  color: _autoScroll
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                tooltip: _autoScroll ? '禁用自动滚动' : '启用自动滚动',
                onPressed: () {
                  setState(() {
                    _autoScroll = !_autoScroll;
                  });
                },
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                // Step type filters
                _buildFilterChip(
                  label: '全部',
                  selected: provider.selectedStepType == null,
                  onSelected: (_) => provider.setStepTypeFilter(null),
                ),
                const SizedBox(width: 8),
                ...DebugStepType.values.map(
                  (type) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildFilterChip(
                      label: _getStepTypeLabel(type),
                      selected: provider.selectedStepType == type,
                      onSelected: (_) => provider.setStepTypeFilter(type),
                    ),
                  ),
                ),

                const SizedBox(width: 16),

                // Error filter
                Builder(
                  builder: (context) {
                    final errorColor = AppColorTokens.of(context).error;
                    return FilterChip(
                      label: Text(
                        '仅错误',
                        style: TextStyle(
                          fontSize: 12,
                          color: provider.showOnlyErrors ? errorColor : null,
                        ),
                      ),
                      selected: provider.showOnlyErrors,
                      onSelected: (_) => provider.toggleShowOnlyErrors(),
                      selectedColor: errorColor.withValues(alpha: 0.2),
                      checkmarkColor: errorColor,
                    );
                  },
                ),

                const SizedBox(width: 8),

                // Clear filters
                if (provider.logFilter.isNotEmpty ||
                    provider.selectedStepType != null ||
                    provider.showOnlyErrors)
                  TextButton.icon(
                    onPressed: () {
                      _searchController.clear();
                      provider.clearFilters();
                    },
                    icon: const Icon(Icons.clear, size: 16),
                    label: const Text('清除筛选', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required Function(bool) onSelected,
  }) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: onSelected,
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.article_outlined,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('暂无日志', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '点击"开始调试"按钮开始调试',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogList(BookSourceDebugProvider provider) {
    final logs = provider.filteredLogs;

    return ListView.builder(
      controller: _scrollController,
      itemCount: logs.length,
      itemBuilder: (context, index) {
        final log = logs[index];
        return _buildLogItem(log, index);
      },
    );
  }

  Widget _buildLogItem(DebugLogEntry log, int index) {
    final statusColor = _getStatusColor(log.status);
    final stepTypeColor = _getStepTypeColor(log.stepType);
    final errorColor = AppColorTokens.of(context).error;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: log.error != null
            ? errorColor.withValues(alpha: 0.05)
            : (index.isEven
                  ? Theme.of(context).cardColor
                  : Theme.of(context).cardColor.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: ExpansionTile(
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        leading: Icon(_getStatusIcon(log.status), size: 20, color: statusColor),
        title: LayoutBuilder(
          builder: (context, constraints) {
            final timeText = Text(
              log.formattedTime,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurface,
                fontFamily: 'monospace',
              ),
            );
            final stepBadge = Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: stepTypeColor.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                _getStepTypeLabel(log.stepType),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );
            final messageText = Text(
              log.message,
              style: const TextStyle(fontSize: 13),
              maxLines: constraints.maxWidth < 240 ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            );

            if (constraints.maxWidth <
                280 * MediaQuery.textScalerOf(context).scale(11) / 11) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [timeText, stepBadge],
                  ),
                  const SizedBox(height: 6),
                  messageText,
                ],
              );
            }

            return Row(
              children: [
                Flexible(child: timeText),
                const SizedBox(width: 8),
                stepBadge,
                const SizedBox(width: 8),
                Expanded(child: messageText),
              ],
            );
          },
        ),
        trailing: log.error != null
            ? Icon(Icons.error, color: errorColor, size: 20)
            : null,
        children: [
          // Full message
          if (log.message.length > 50)
            Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(
                log.message,
                style: const TextStyle(fontSize: 13),
              ),
            ),

          // Error details
          if (log.error != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: errorColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: errorColor.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final titleRow = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error, size: 16, color: errorColor),
                          const SizedBox(width: 4),
                          Text(
                            '错误详情:',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: errorColor,
                            ),
                          ),
                        ],
                      );
                      final copyButton = IconButton(
                        icon: const Icon(Icons.copy, size: 16),
                        tooltip: '复制错误信息',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => _copyToClipboard(log.error!),
                      );

                      if (constraints.maxWidth < 260) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleRow,
                            Align(
                              alignment: Alignment.centerRight,
                              child: copyButton,
                            ),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: titleRow),
                          copyButton,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    log.error!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Data details
          if (log.data != null && log.data!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final primaryColor = Theme.of(context).colorScheme.primary;
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '数据详情:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        _formatData(log.data!),
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(BookSourceDebugProvider provider) {
    final totalLogs = provider.logs.length;
    final filteredCount = provider.filteredLogs.length;
    final hasFilter = totalLogs != filteredCount;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final summary = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.list,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  hasFilter
                      ? '显示 $filteredCount / $totalLogs 条日志'
                      : '共 $totalLogs 条日志',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          );
          final exportButton = TextButton.icon(
            onPressed: () => _exportLogs(provider),
            icon: const Icon(Icons.download, size: 16),
            label: const Text('导出', style: TextStyle(fontSize: 12)),
          );

          if (constraints.maxWidth < 300) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                summary,
                const SizedBox(height: 4),
                Align(alignment: Alignment.centerRight, child: exportButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: summary),
              const SizedBox(width: 8),
              exportButton,
            ],
          );
        },
      ),
    );
  }

  Color _getStatusColor(DebugStepStatus status) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colors = AppColorTokens.of(context);
    switch (status) {
      case DebugStepStatus.success:
        return colors.success;
      case DebugStepStatus.failed:
        return colors.error;
      case DebugStepStatus.running:
        return primaryColor;
      case DebugStepStatus.pending:
        return Colors.grey;
      case DebugStepStatus.skipped:
        return colors.warning;
    }
  }

  IconData _getStatusIcon(DebugStepStatus status) {
    switch (status) {
      case DebugStepStatus.success:
        return Icons.check_circle;
      case DebugStepStatus.failed:
        return Icons.error;
      case DebugStepStatus.running:
        return Icons.pending;
      case DebugStepStatus.pending:
        return Icons.radio_button_unchecked;
      case DebugStepStatus.skipped:
        return Icons.skip_next;
    }
  }

  Color _getStepTypeColor(DebugStepType type) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colors = AppColorTokens.of(context);
    switch (type) {
      case DebugStepType.connectivity:
        return Colors.purple;
      case DebugStepType.search:
        return primaryColor;
      case DebugStepType.bookInfo:
        return colors.success;
      case DebugStepType.toc:
        return colors.warning;
      case DebugStepType.content:
        return Colors.teal;
      case DebugStepType.explore:
        return Colors.pink;
    }
  }

  String _getStepTypeLabel(DebugStepType type) {
    switch (type) {
      case DebugStepType.connectivity:
        return '连接';
      case DebugStepType.search:
        return '搜索';
      case DebugStepType.bookInfo:
        return '详情';
      case DebugStepType.toc:
        return '目录';
      case DebugStepType.content:
        return '正文';
      case DebugStepType.explore:
        return '发现';
    }
  }

  String _formatData(Map<String, dynamic> data) {
    final buffer = StringBuffer();
    data.forEach((key, value) {
      buffer.writeln('$key: ${_formatValue(value)}');
    });
    return buffer.toString().trim();
  }

  String _formatValue(dynamic value) {
    if (value == null) return 'null';
    if (value is String && value.length > 100) {
      return '${value.substring(0, 100)}...';
    }
    if (value is List && value.length > 5) {
      return '[${value.take(5).join(', ')}, ... (${value.length} items)]';
    }
    if (value is Map && value.length > 5) {
      return '{... (${value.length} entries)}';
    }
    return value.toString();
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制到剪贴板'), duration: Duration(seconds: 1)),
    );
  }

  void _exportLogs(BookSourceDebugProvider provider) {
    final logs = provider.exportDebugSession();
    _copyToClipboard(logs);
  }
}
