import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/browser/network_request.dart';
import 'package:legado_ios/providers/browser_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 网络请求日志查看器
class NetworkLogger extends StatefulWidget {
  /// 构造函数
  const NetworkLogger({super.key, required this.scrollController});

  /// 滚动控制器
  final ScrollController scrollController;

  @override
  State<NetworkLogger> createState() => _NetworkLoggerState();
}

class _NetworkLoggerState extends State<NetworkLogger> {
  String _filterStatus = 'all';

  @override
  Widget build(BuildContext context) {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        final List<NetworkRequest> filteredRequests = _filterRequests(
          provider.networkRequests,
        );

        return Column(
          children: <Widget>[
            // 工具栏
            _buildToolbar(provider),

            const Divider(height: 1.0),

            // 请求列表
            Expanded(
              child: filteredRequests.isEmpty
                  ? const Center(child: Text('暂无网络请求记录'))
                  : ListView.builder(
                      controller: widget.scrollController,
                      itemCount: filteredRequests.length,
                      itemBuilder: (BuildContext context, int index) {
                        return _buildRequestItem(
                          filteredRequests[index],
                          index,
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(BrowserProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final filter = DropdownButton<String>(
            value: _filterStatus,
            items: const <DropdownMenuItem<String>>[
              DropdownMenuItem<String>(value: 'all', child: Text('全部')),
              DropdownMenuItem<String>(value: 'success', child: Text('成功')),
              DropdownMenuItem<String>(value: 'failed', child: Text('失败')),
              DropdownMenuItem<String>(value: 'pending', child: Text('进行中')),
            ],
            onChanged: (String? value) {
              if (value != null) {
                setState(() {
                  _filterStatus = value;
                });
              }
            },
            isDense: true,
          );
          final count = Text(
            '${provider.networkRequests.length} 个请求',
            style: Theme.of(context).textTheme.bodySmall,
          );
          final clearButton = IconButton(
            icon: const Icon(Icons.delete_outline),
            iconSize: 20.0,
            onPressed: () {
              provider.clearNetworkRequests();
            },
            tooltip: '清除记录',
          );

          if (constraints.maxWidth < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                filter,
                Row(
                  children: <Widget>[
                    Expanded(child: count),
                    clearButton,
                  ],
                ),
              ],
            );
          }

          return Row(
            children: <Widget>[
              filter,
              const SizedBox(width: 8.0),
              count,
              const Spacer(),
              clearButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildRequestItem(NetworkRequest request, int index) {
    Color statusColor;
    IconData statusIcon;

    final colorTokens = AppColorTokens.of(context);
    if (request.error != null) {
      statusColor = colorTokens.error;
      statusIcon = Icons.error;
    } else if (request.statusCode == null) {
      statusColor = Colors.grey;
      statusIcon = Icons.pending;
    } else if (request.isSuccess) {
      statusColor = colorTokens.success;
      statusIcon = Icons.check_circle;
    } else {
      statusColor = colorTokens.warning;
      statusIcon = Icons.warning;
    }

    return InkWell(
      onTap: () => _showRequestDetail(request),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: index.isEven
              ? Colors.transparent
              : Colors.grey.withValues(alpha: 0.05),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 请求头
            LayoutBuilder(
              builder: (context, constraints) {
                final methodChip = Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6.0,
                    vertical: 2.0,
                  ),
                  decoration: BoxDecoration(
                    color: _getMethodColor(
                      request.method,
                    ).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4.0),
                  ),
                  child: Text(
                    request.method,
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                );
                final statusChip = request.statusCode != null
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.0,
                          vertical: 2.0,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4.0),
                        ),
                        child: Text(
                          '${request.statusCode}',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      )
                    : null;
                final timeInfo = Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (request.duration != null)
                      Text(
                        '${request.duration}ms',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    Text(
                      _formatTime(request.timestamp),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );

                if (constraints.maxWidth < 320) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Icon(statusIcon, size: 16.0, color: statusColor),
                          methodChip,
                          ?statusChip,
                        ],
                      ),
                      const SizedBox(height: 6),
                      timeInfo,
                    ],
                  );
                }

                return Row(
                  children: <Widget>[
                    Icon(statusIcon, size: 16.0, color: statusColor),
                    const SizedBox(width: 4.0),
                    methodChip,
                    if (statusChip != null) ...[
                      const SizedBox(width: 8.0),
                      statusChip,
                    ],
                    const Spacer(),
                    Flexible(child: timeInfo),
                  ],
                );
              },
            ),
            const SizedBox(height: 4.0),

            // URL
            Text(
              request.url,
              style: const TextStyle(fontSize: 12.0),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),

            // 错误信息
            if (request.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Text(
                  'Error: ${request.error}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<NetworkRequest> _filterRequests(List<NetworkRequest> requests) {
    if (_filterStatus == 'all') return requests;

    return requests.where((NetworkRequest request) {
      switch (_filterStatus) {
        case 'success':
          return request.isSuccess;
        case 'failed':
          return request.isFailed;
        case 'pending':
          return request.statusCode == null && request.error == null;
        default:
          return true;
      }
    }).toList();
  }

  Color _getMethodColor(String method) {
    final colorTokens = AppColorTokens.of(context);
    final primaryColor = Theme.of(context).colorScheme.primary;
    switch (method.toUpperCase()) {
      case 'GET':
        return primaryColor;
      case 'POST':
        return colorTokens.success;
      case 'PUT':
        return colorTokens.warning;
      case 'DELETE':
        return colorTokens.error;
      case 'PATCH':
        return colorTokens.info;
      default:
        return Colors.grey;
    }
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
  }

  void _showRequestDetail(NetworkRequest request) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: Text('${request.method} 请求'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _buildDetailSection('URL', request.url),
                _buildDetailSection(
                  '状态',
                  request.statusCode?.toString() ?? '进行中',
                ),
                if (request.duration != null)
                  _buildDetailSection('耗时', '${request.duration}ms'),
                if (request.error != null)
                  _buildDetailSection('错误', request.error!),
                if (request.requestHeaders != null &&
                    request.requestHeaders!.isNotEmpty)
                  _buildDetailSection(
                    '请求头',
                    request.requestHeaders!.entries
                        .map(
                          (MapEntry<String, String> e) =>
                              '${e.key}: ${e.value}',
                        )
                        .join('\n'),
                  ),
                if (request.requestBody != null)
                  _buildDetailSection('请求体', request.requestBody!),
                if (request.responseHeaders != null &&
                    request.responseHeaders!.isNotEmpty)
                  _buildDetailSection(
                    '响应头',
                    request.responseHeaders!.entries
                        .map(
                          (MapEntry<String, String> e) =>
                              '${e.key}: ${e.value}',
                        )
                        .join('\n'),
                  ),
                if (request.responseBody != null)
                  _buildDetailSection('响应体', request.responseBody!),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: request.url));
                Navigator.of(context).pop();
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('URL已复制到剪贴板')));
              },
              child: const Text('复制URL'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDetailSection(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$title:',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.0),
          ),
          const SizedBox(height: 4.0),
          SelectableText(
            content,
            style: const TextStyle(fontSize: 11.0, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}
