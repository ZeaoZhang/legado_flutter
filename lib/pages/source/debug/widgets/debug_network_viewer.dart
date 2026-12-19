import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/debug/debug_models.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Network request/response viewer
class DebugNetworkViewer extends StatefulWidget {
  const DebugNetworkViewer({super.key});

  @override
  State<DebugNetworkViewer> createState() => _DebugNetworkViewerState();
}

class _DebugNetworkViewerState extends State<DebugNetworkViewer> {
  NetworkTrace? _selectedTrace;

  @override
  Widget build(BuildContext context) {
    return Consumer<BookSourceDebugProvider>(
      builder: (context, provider, child) {
        final traces = provider.networkTraces;

        if (traces.isEmpty) {
          return _buildEmptyState();
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final detailPane = _selectedTrace != null
                ? _buildTraceDetails(_selectedTrace!)
                : _buildSelectPrompt();
            if (constraints.maxWidth < 720) {
              if (_selectedTrace == null) return _buildTraceList(traces);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    onPressed: () => setState(() => _selectedTrace = null),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('请求列表'),
                  ),
                  Expanded(child: detailPane),
                ],
              );
            }

            final listWidth = (constraints.maxWidth * 0.34)
                .clamp(260.0, 340.0)
                .toDouble();
            return Row(
              children: [
                SizedBox(width: listWidth, child: _buildTraceList(traces)),
                const VerticalDivider(width: 1),
                Expanded(child: detailPane),
              ],
            );
          },
        );
      },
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
              Icons.http,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('暂无网络请求', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '开始调试后将显示网络请求详情',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTraceList(List<NetworkTrace> traces) {
    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.all(12),
          color: Theme.of(context).cardColor,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                '网络请求 (${traces.length})',
                maxLines: constraints.maxWidth < 180 ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              );

              if (constraints.maxWidth < 180) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.http, size: 20),
                    const SizedBox(height: 8),
                    title,
                  ],
                );
              }

              return Row(
                children: [
                  const Icon(Icons.http, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: title),
                ],
              );
            },
          ),
        ),

        const Divider(height: 1),

        // Trace list
        Expanded(
          child: ListView.builder(
            itemCount: traces.length,
            itemBuilder: (context, index) {
              final trace = traces[index];
              final isSelected = _selectedTrace?.id == trace.id;

              return _buildTraceItem(trace, isSelected);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTraceItem(NetworkTrace trace, bool isSelected) {
    final colors = AppColorTokens.of(context);
    final statusColor = trace.isSuccess ? colors.success : colors.error;

    return InkWell(
      onTap: () {
        setState(() {
          _selectedTrace = trace;
        });
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
              : null,
          border: Border(
            left: BorderSide(
              color: isSelected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Method and status
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: _getMethodColor(trace.method).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    trace.method,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                if (trace.statusCode != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${trace.statusCode}',
                      semanticsLabel: '状态码 ${trace.statusCode}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                if (trace.duration != null)
                  Text(
                    '${trace.duration!.inMilliseconds}ms',
                    semanticsLabel: '耗时 ${trace.duration!.inMilliseconds} 毫秒',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),

            const SizedBox(height: 4),

            // URL
            Text(
              trace.url,
              style: const TextStyle(fontSize: 12),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectPrompt() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.touch_app,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              '请选择一个网络请求查看详情',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTraceDetails(NetworkTrace trace) {
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(12),
            color: Theme.of(context).cardColor,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final copyButton = IconButton(
                  icon: const Icon(Icons.copy, size: 20),
                  tooltip: '复制URL',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _copyToClipboard(trace.url),
                );
                final info = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _getMethodColor(
                              trace.method,
                            ).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            trace.method,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (trace.statusCode != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (trace.isSuccess
                                          ? AppColorTokens.of(context).success
                                          : AppColorTokens.of(context).error)
                                      .withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'HTTP ${trace.statusCode}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectableText(
                        trace.url,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                );

                if (constraints.maxWidth < 300) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      info,
                      Align(
                        alignment: Alignment.centerRight,
                        child: copyButton,
                      ),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: info),
                    const SizedBox(width: 8),
                    copyButton,
                  ],
                );
              },
            ),
          ),

          // Tab bar
          Container(
            color: Theme.of(context).cardColor,
            child: LayoutBuilder(
              builder: (context, constraints) => TabBar(
                isScrollable:
                    constraints.maxWidth < 360 ||
                    MediaQuery.textScalerOf(context).scale(14) > 15.5,
                labelColor: Theme.of(context).colorScheme.onSurface,
                unselectedLabelColor: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant,
                indicatorColor: Theme.of(context).colorScheme.onSurface,
                tabs: const [
                  Tab(text: '请求头'),
                  Tab(text: '请求体'),
                  Tab(text: '响应头'),
                  Tab(text: '响应体'),
                ],
              ),
            ),
          ),

          // Tab views
          Expanded(
            child: TabBarView(
              children: [
                _buildHeadersView(trace.requestHeaders, '请求头'),
                _buildBodyView(trace.requestBody, '请求体'),
                _buildHeadersView(trace.responseHeaders ?? {}, '响应头'),
                _buildBodyView(trace.responseBody, '响应体'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadersView(Map<String, dynamic> headers, String label) {
    if (headers.isEmpty) {
      return Center(
        child: Text('无数据', style: Theme.of(context).textTheme.bodyMedium),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: headers.length,
      itemBuilder: (context, index) {
        final key = headers.keys.elementAt(index);
        final value = headers[key];

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final keyText = Text(
                    key,
                    maxLines: constraints.maxWidth < 220 ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  );
                  final copyButton = IconButton(
                    icon: const Icon(Icons.copy, size: 16),
                    tooltip: '复制$label：$key',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => _copyToClipboard('$key: $value'),
                  );

                  if (constraints.maxWidth < 220) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        keyText,
                        Align(
                          alignment: Alignment.centerRight,
                          child: copyButton,
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: keyText),
                      copyButton,
                    ],
                  );
                },
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  value.toString(),
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBodyView(dynamic body, String label) {
    if (body == null) {
      return Center(
        child: Text('无数据', style: Theme.of(context).textTheme.bodyMedium),
      );
    }

    String displayText;
    if (body is String) {
      displayText = body;
    } else {
      displayText = body.toString();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final lengthText = Text(
                  '长度: ${displayText.length} 字符',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                );
                final copyButton = IconButton(
                  icon: const Icon(Icons.copy, size: 16),
                  tooltip: '复制$label',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _copyToClipboard(displayText),
                );

                if (constraints.maxWidth < 220) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      lengthText,
                      Align(
                        alignment: Alignment.centerRight,
                        child: copyButton,
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: lengthText),
                    copyButton,
                  ],
                );
              },
            ),
            const Divider(),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                displayText,
                style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getMethodColor(String method) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colors = AppColorTokens.of(context);
    switch (method.toUpperCase()) {
      case 'GET':
        return primaryColor;
      case 'POST':
        return colors.success;
      case 'PUT':
        return colors.warning;
      case 'DELETE':
        return colors.error;
      case 'PATCH':
        return Colors.purple;
      case 'HEAD':
        return Colors.teal;
      default:
        return Colors.grey;
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制到剪贴板'), duration: Duration(seconds: 1)),
    );
  }
}
