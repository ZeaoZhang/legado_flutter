import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/browser/console_message.dart';
import 'package:legado_ios/providers/browser_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// JavaScript控制台查看器
class ConsoleViewer extends StatefulWidget {
  /// 构造函数
  const ConsoleViewer({super.key, required this.scrollController});

  /// 滚动控制器
  final ScrollController scrollController;

  @override
  State<ConsoleViewer> createState() => _ConsoleViewerState();
}

class _ConsoleViewerState extends State<ConsoleViewer> {
  final TextEditingController _jsController = TextEditingController();
  String _filterLevel = 'all';

  @override
  void dispose() {
    _jsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        final List<ConsoleMessage> filteredMessages = _filterMessages(
          provider.consoleMessages,
        );

        return Column(
          children: <Widget>[
            // 工具栏
            _buildToolbar(provider),

            const Divider(height: 1.0),

            // 消息列表
            Expanded(
              child: filteredMessages.isEmpty
                  ? const Center(child: Text('暂无控制台消息'))
                  : ListView.builder(
                      controller: widget.scrollController,
                      itemCount: filteredMessages.length,
                      itemBuilder: (BuildContext context, int index) {
                        return _buildMessageItem(
                          filteredMessages[index],
                          index,
                        );
                      },
                    ),
            ),

            const Divider(height: 1.0),

            // JavaScript输入框
            _buildJsInput(provider),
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
          final useCompactLayout =
              constraints.maxWidth < 320 ||
              MediaQuery.textScalerOf(context).scale(14) > 15.5;
          final filter = DropdownButton<String>(
            value: _filterLevel,
            items: const <DropdownMenuItem<String>>[
              DropdownMenuItem<String>(value: 'all', child: Text('全部')),
              DropdownMenuItem<String>(value: 'log', child: Text('日志')),
              DropdownMenuItem<String>(value: 'warning', child: Text('警告')),
              DropdownMenuItem<String>(value: 'error', child: Text('错误')),
              DropdownMenuItem<String>(value: 'debug', child: Text('调试')),
            ],
            onChanged: (String? value) {
              if (value != null) {
                setState(() {
                  _filterLevel = value;
                });
              }
            },
            isDense: true,
          );
          final count = Text(
            '${provider.consoleMessages.length} 条消息',
            style: TextStyle(
              fontSize: 12.0,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
          final clearButton = IconButton(
            icon: const Icon(Icons.delete_outline),
            iconSize: 20.0,
            onPressed: () {
              provider.clearConsoleMessages();
            },
            tooltip: '清除消息',
          );

          if (useCompactLayout) {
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

  Widget _buildMessageItem(ConsoleMessage message, int index) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colorTokens = AppColorTokens.of(context);
    Color levelColor;
    switch (message.level) {
      case ConsoleMessageLevel.error:
        levelColor = colorTokens.error;
        break;
      case ConsoleMessageLevel.warning:
        levelColor = colorTokens.warning;
        break;
      case ConsoleMessageLevel.debug:
        levelColor = primaryColor;
        break;
      default:
        levelColor = Colors.grey;
    }

    return InkWell(
      onTap: () => _showMessageDetail(message),
      onLongPress: () => _copyMessage(message),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: index.isEven
              ? Colors.transparent
              : Colors.grey.withValues(alpha: 0.05),
          border: Border(left: BorderSide(color: levelColor, width: 3.0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 消息头
            LayoutBuilder(
              builder: (context, constraints) {
                final levelInfo = Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      message.levelIcon,
                      style: const TextStyle(fontSize: 14.0),
                    ),
                    Text(
                      message.levelLabel,
                      style: TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ],
                );
                final timeInfo = Text(
                  _formatTime(message.timestamp),
                  style: TextStyle(
                    fontSize: 12.0,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                );

                if (constraints.maxWidth < 280) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      levelInfo,
                      const SizedBox(height: 6.0),
                      timeInfo,
                    ],
                  );
                }

                return Row(
                  children: <Widget>[
                    Expanded(child: levelInfo),
                    const SizedBox(width: 8.0),
                    Flexible(child: timeInfo),
                  ],
                );
              },
            ),
            const SizedBox(height: 4.0),

            // 消息内容
            Text(
              message.message,
              style: const TextStyle(fontSize: 13.0, fontFamily: 'monospace'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),

            // 来源信息
            if (message.sourceUrl != null)
              Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Text(
                  'at ${message.sourceUrl}'
                  '${message.lineNumber != null ? ':${message.lineNumber}' : ''}',
                  style: TextStyle(
                    fontSize: 12.0,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildJsInput(BrowserProvider provider) {
    return Container(
      padding: const EdgeInsets.all(8.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useCompactLayout =
              constraints.maxWidth < 320 ||
              MediaQuery.textScalerOf(context).scale(14) > 15.5;
          final inputField = TextField(
            controller: _jsController,
            decoration: const InputDecoration(
              hintText: '输入JavaScript代码...',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 8.0,
              ),
              isDense: true,
            ),
            maxLines: 1,
            style: const TextStyle(fontSize: 13.0, fontFamily: 'monospace'),
          );
          final executeButton = ElevatedButton(
            onPressed: () async {
              final String script = _jsController.text.trim();
              if (script.isEmpty) return;

              final String? result = await provider.executeJavaScript(script);
              if (mounted) {
                _showJsResult(script, result);
              }
            },
            child: const Text('执行'),
          );

          if (useCompactLayout) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                inputField,
                const SizedBox(height: 8.0),
                Align(alignment: Alignment.centerRight, child: executeButton),
              ],
            );
          }

          return Row(
            children: <Widget>[
              Expanded(child: inputField),
              const SizedBox(width: 8.0),
              executeButton,
            ],
          );
        },
      ),
    );
  }

  List<ConsoleMessage> _filterMessages(List<ConsoleMessage> messages) {
    if (_filterLevel == 'all') return messages;

    return messages.where((ConsoleMessage message) {
      switch (_filterLevel) {
        case 'log':
          return message.level == ConsoleMessageLevel.log;
        case 'warning':
          return message.level == ConsoleMessageLevel.warning;
        case 'error':
          return message.level == ConsoleMessageLevel.error;
        case 'debug':
          return message.level == ConsoleMessageLevel.debug;
        default:
          return true;
      }
    }).toList();
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
  }

  void _showMessageDetail(ConsoleMessage message) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 260) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(message.levelIcon),
                    const SizedBox(height: 8.0),
                    Text(message.levelLabel),
                  ],
                );
              }

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(message.levelIcon),
                  const SizedBox(width: 8.0),
                  Flexible(child: Text(message.levelLabel)),
                ],
              );
            },
          ),
          content: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '时间: ${_formatTime(message.timestamp)}',
                    style: TextStyle(
                      fontSize: 12.0,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (message.sourceUrl != null) ...<Widget>[
                    const SizedBox(height: 4.0),
                    Text(
                      '来源: ${message.sourceUrl}'
                      '${message.lineNumber != null ? ':${message.lineNumber}' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const Divider(),
                  SelectableText(
                    message.message,
                    style: const TextStyle(
                      fontSize: 13.0,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: message.message));
                Navigator.of(context).pop();
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
              },
              child: const Text('复制'),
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

  void _copyMessage(ConsoleMessage message) {
    Clipboard.setData(ClipboardData(text: message.message));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
  }

  void _showJsResult(String script, String? result) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: const Text('执行结果'),
          content: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Text(
                    '脚本:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SelectableText(
                    script,
                    style: const TextStyle(
                      fontSize: 12.0,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const Divider(),
                  const Text(
                    '结果:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SelectableText(
                    result ?? '(无返回值)',
                    style: const TextStyle(
                      fontSize: 12.0,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }
}
