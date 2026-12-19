import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/websocket_provider.dart';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Widget to display WebSocket message logs
class MessageLogViewer extends StatelessWidget {
  const MessageLogViewer({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<WebSocketServerProvider>(
      builder: (context, provider, child) {
        final messages = provider.recentMessages;

        return Column(
          children: [
            // Header with clear button
            Container(
              padding: const EdgeInsets.all(8),
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final title = Text(
                    'Recent Messages (${messages.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  );
                  final clearButton = messages.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear_all),
                          onPressed: provider.clearRecentMessages,
                          tooltip: 'Clear messages',
                        );

                  if (clearButton == null) {
                    return title;
                  }

                  if (constraints.maxWidth < 300) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: clearButton,
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: title),
                      const SizedBox(width: 8),
                      clearButton,
                    ],
                  );
                },
              ),
            ),

            // Messages list
            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.message_outlined,
                            size: 64,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No messages yet',
                            style: TextStyle(
                              fontSize: 16,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: messages.length,
                      padding: const EdgeInsets.all(8),
                      itemBuilder: (context, index) {
                        final message = messages[index];
                        return _MessageTile(message: message);
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _MessageTile extends StatelessWidget {
  final WebSocketMessage message;

  const _MessageTile({required this.message});

  @override
  Widget build(BuildContext context) {
    final time = DateTime.fromMillisecondsSinceEpoch(message.timestamp);
    final timeString =
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ExpansionTile(
        leading: _getMessageIcon(context, message.type),
        title: LayoutBuilder(
          builder: (context, constraints) {
            final typeText = Text(
              message.type,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            );
            final clientChip = message.clientId != null
                ? Chip(
                    label: Text(
                      message.clientId!.substring(0, 8),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                      semanticsLabel: 'Client: ${message.clientId}',
                    ),
                    padding: EdgeInsets.zero,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  )
                : null;

            if (clientChip == null) {
              return typeText;
            }

            if (constraints.maxWidth <
                240 * MediaQuery.textScalerOf(context).scale(11) / 11) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [typeText, const SizedBox(height: 6), clientChip],
              );
            }

            return Row(
              children: [
                Expanded(child: typeText),
                const SizedBox(width: 8),
                clientChip,
              ],
            );
          },
        ),
        subtitle: Text(
          timeString,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          if (message.data != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Data:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Text(
                      _formatData(message.data!),
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _getMessageIcon(BuildContext context, String type) {
    IconData icon;
    Color color;
    final primaryColor = Theme.of(context).colorScheme.primary;

    if (type.startsWith('sync:')) {
      icon = Icons.sync;
      color = primaryColor;
    } else if (type.startsWith('notify:')) {
      icon = Icons.notifications;
      color = AppColorTokens.of(context).warning;
    } else if (type.startsWith('control:')) {
      icon = Icons.settings_remote;
      color = Colors.purple;
    } else if (type == 'error') {
      icon = Icons.error_outline;
      color = AppColorTokens.of(context).error;
    } else {
      icon = Icons.message;
      color = Theme.of(context).colorScheme.onSurfaceVariant;
    }

    return CircleAvatar(
      backgroundColor: color,
      radius: 16,
      child: Icon(icon, color: Colors.white, size: 16),
    );
  }

  String _formatData(Map<String, dynamic> data) {
    final buffer = StringBuffer();
    data.forEach((key, value) {
      buffer.writeln('$key: $value');
    });
    return buffer.toString().trim();
  }
}
