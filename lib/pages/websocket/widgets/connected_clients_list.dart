import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/websocket_provider.dart';
import 'package:legado_ios/models/websocket/websocket_client_info.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Widget to display list of connected WebSocket clients
class ConnectedClientsList extends StatelessWidget {
  const ConnectedClientsList({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<WebSocketServerProvider>(
      builder: (context, provider, child) {
        final clients = provider.connectedClients;

        if (clients.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.people_outline,
                  size: 64,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  'No clients connected',
                  style: TextStyle(
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          itemCount: clients.length,
          padding: const EdgeInsets.all(8),
          itemBuilder: (context, index) {
            final client = clients[index];
            return _ClientTile(client: client);
          },
        );
      },
    );
  }
}

class _ClientTile extends StatelessWidget {
  final WebSocketClientInfo client;

  const _ClientTile({required this.client});

  @override
  Widget build(BuildContext context) {
    final statusWidgets = <Widget>[
      if (client.deviceType != null)
        Chip(
          label: Text(
            client.deviceType!,
            semanticsLabel: 'Device type: ${client.deviceType}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          padding: EdgeInsets.zero,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      if (client.isAuthenticated)
        Icon(
          Icons.check_circle,
          color: AppColorTokens.of(context).success,
          size: 16,
          semanticLabel: 'Authenticated',
        ),
    ];

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final infoContent = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  client.deviceName ?? 'Unknown Device',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                if (client.ipAddress != null)
                  Text(
                    'IP: ${client.ipAddress}',
                  ),
                Text(
                  'Connected: ${_formatDuration(client.connectionDuration)}',
                ),
                if (client.subscriptions.isNotEmpty)
                  Text(
                    'Channels: ${client.subscriptions.join(', ')}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            );
            final scheme = Theme.of(context).colorScheme;
            final avatar = CircleAvatar(
              backgroundColor: client.isAuthenticated
                  ? AppColorTokens.of(context).success
                  : scheme.secondary,
              foregroundColor: client.isAuthenticated
                  ? Colors.black
                  : scheme.onSecondary,
              child: Icon(
                client.isAuthenticated ? Icons.verified_user : Icons.person,
              ),
            );

            if (constraints.maxWidth <
                360 * MediaQuery.textScalerOf(context).scale(11) / 11) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  avatar,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        infoContent,
                        if (statusWidgets.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: statusWidgets,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                avatar,
                const SizedBox(width: 12),
                Expanded(child: infoContent),
                if (statusWidgets.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: statusWidgets
                        .map(
                          (widget) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: widget,
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatDuration(int seconds) {
    if (seconds < 60) {
      return '${seconds}s';
    } else if (seconds < 3600) {
      return '${(seconds / 60).floor()}m';
    } else {
      final hours = (seconds / 3600).floor();
      final minutes = ((seconds % 3600) / 60).floor();
      return '${hours}h ${minutes}m';
    }
  }
}
