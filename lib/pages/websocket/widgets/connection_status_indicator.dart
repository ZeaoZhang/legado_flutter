import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/websocket_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Widget to display WebSocket connection status
class ConnectionStatusIndicator extends StatelessWidget {
  const ConnectionStatusIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<WebSocketServerProvider>(
      builder: (context, provider, child) {
        final isRunning = provider.isRunning;
        final clientCount = provider.clientCount;

        return Card(
          color: isRunning
              ? AppColorTokens.of(context).success.withValues(alpha: 0.1)
              : Theme.of(context).colorScheme.surfaceContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Status indicator
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isRunning
                        ? AppColorTokens.of(context).success
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),

                // Status text
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isRunning ? 'Server Running' : 'Server Stopped',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (isRunning) ...[
                        const SizedBox(height: 4),
                        Text(
                          '$clientCount client${clientCount != 1 ? 's' : ''} connected',
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Port indicator
                if (isRunning)
                  Chip(
                    label: Text('Port ${provider.port}'),
                    avatar: const Icon(Icons.router, size: 16),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
