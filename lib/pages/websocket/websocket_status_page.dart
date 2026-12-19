import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/websocket_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/pages/websocket/widgets/connection_status_indicator.dart';
import 'package:legado_ios/pages/websocket/widgets/connected_clients_list.dart';
import 'package:legado_ios/pages/websocket/widgets/message_log_viewer.dart';

/// WebSocket server status and management page
class WebSocketStatusPage extends StatefulWidget {
  const WebSocketStatusPage({super.key});

  @override
  State<WebSocketStatusPage> createState() => _WebSocketStatusPageState();
}

class _WebSocketStatusPageState extends State<WebSocketStatusPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _portController = TextEditingController(
    text: '1123',
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    // Initialize server
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<WebSocketServerProvider>().initialize();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _portController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final useScrollableTabs =
        mediaQuery.size.width < 360 || mediaQuery.textScaler.scale(14) > 15.5;

    return Scaffold(
      appBar: AppBar(
        title: const Text('WebSocket Server'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: useScrollableTabs,
          tabs: const [
            Tab(icon: Icon(Icons.info_outline), text: 'Status'),
            Tab(icon: Icon(Icons.people_outline), text: 'Clients'),
            Tab(icon: Icon(Icons.message_outlined), text: 'Messages'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildStatusTab(), _buildClientsTab(), _buildMessagesTab()],
      ),
    );
  }

  Widget _buildStatusTab() {
    return Consumer<WebSocketServerProvider>(
      builder: (context, provider, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Connection status indicator
              const ConnectionStatusIndicator(),
              const SizedBox(height: 24),

              // Server controls
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Server Controls',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 16),

                      // Port input
                      TextField(
                        controller: _portController,
                        decoration: const InputDecoration(
                          labelText: 'Server Port',
                          hintText: '1123',
                          prefixIcon: Icon(Icons.router),
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        enabled: !provider.isRunning,
                      ),
                      const SizedBox(height: 16),

                      // Start/Stop button
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            if (provider.isRunning) {
                              await provider.stop();
                            } else {
                              final port = int.tryParse(_portController.text);
                              if (port != null && port > 0 && port < 65536) {
                                final success = await provider.start(port);
                                if (!context.mounted) return;
                                if (!success && mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        provider.errorMessage ??
                                            'Failed to start server',
                                      ),
                                      backgroundColor: AppColorTokens.of(
                                        context,
                                      ).error,
                                    ),
                                  );
                                }
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: const Text('Invalid port number'),
                                    backgroundColor: AppColorTokens.of(
                                      context,
                                    ).error,
                                  ),
                                );
                              }
                            }
                          },
                          icon: Icon(
                            provider.isRunning ? Icons.stop : Icons.play_arrow,
                          ),
                          label: Text(
                            provider.isRunning ? 'Stop Server' : 'Start Server',
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: provider.isRunning
                                ? Theme.of(context).colorScheme.errorContainer
                                : Theme.of(context).colorScheme.primaryContainer,
                            foregroundColor: provider.isRunning
                                ? Theme.of(context).colorScheme.onErrorContainer
                                : Theme.of(context).colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Server info
              if (provider.isRunning) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Server Information',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        _buildInfoRow('Port', provider.port.toString()),
                        _buildInfoRow(
                          'Connected Clients',
                          provider.clientCount.toString(),
                        ),
                        _buildInfoRow(
                          'Status',
                          provider.isRunning ? 'Running' : 'Stopped',
                          valueColor: provider.isRunning
                              ? AppColorTokens.of(context).success
                              : AppColorTokens.of(context).error,
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              // Error message
              if (provider.hasError) ...[
                const SizedBox(height: 16),
                Card(
                  color: AppColorTokens.of(
                    context,
                  ).error.withValues(alpha: 0.1),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final errorIcon = Icon(
                          Icons.error_outline,
                          color: AppColorTokens.of(context).error,
                        );
                        final errorText = Text(
                          provider.errorMessage!,
                          style: TextStyle(
                            color: AppColorTokens.of(context).error,
                          ),
                        );
                        final closeButton = IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Dismiss error',
                          onPressed: provider.clearError,
                        );

                        if (constraints.maxWidth < 320) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: errorIcon,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(child: errorText),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: closeButton,
                              ),
                            ],
                          );
                        }

                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: errorIcon,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: errorText),
                            const SizedBox(width: 8),
                            closeButton,
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildClientsTab() {
    return const ConnectedClientsList();
  }

  Widget _buildMessagesTab() {
    return const MessageLogViewer();
  }

  Widget _buildInfoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final useVerticalLayout =
              constraints.maxWidth < 260 ||
              (constraints.maxWidth < 320 && textScale > 1.15);
          final labelText = Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 14,
            ),
          );
          final valueText = Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: valueColor,
            ),
          );

          if (useVerticalLayout) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelText, const SizedBox(height: 2), valueText],
            );
          }

          return Row(
            children: [
              Expanded(child: labelText),
              const SizedBox(width: 12),
              Flexible(child: valueText),
            ],
          );
        },
      ),
    );
  }
}
