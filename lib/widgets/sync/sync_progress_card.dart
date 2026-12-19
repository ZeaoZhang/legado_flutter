import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/providers/webdav_sync_provider.dart';

/// Widget that displays sync progress
class SyncProgressCard extends StatelessWidget {
  const SyncProgressCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<WebDavSyncProvider>(
      builder: (context, provider, child) {
        if (!provider.isSyncing) {
          return const SizedBox.shrink();
        }

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final title = Text(
                      provider.syncMessage ?? '同步中...',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    );

                    final cancelButton = TextButton(
                      onPressed: () => provider.cancelSync(),
                      child: const Text('取消'),
                    );

                    if (constraints.maxWidth < 320) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: title),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: cancelButton,
                          ),
                        ],
                      );
                    }

                    return Row(
                      children: [
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: title),
                        const SizedBox(width: 8),
                        cancelButton,
                      ],
                    );
                  },
                ),
                if (provider.syncProgress != null) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: provider.syncProgress),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final fileText = Text(
                        provider.currentFile ?? '',
                        style: const TextStyle(fontSize: 12),
                        maxLines: constraints.maxWidth < 240 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      );
                      final progressText = Text(
                        '${((provider.syncProgress ?? 0) * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      );

                      if (constraints.maxWidth < 240) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            fileText,
                            const SizedBox(height: 4),
                            progressText,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: fileText),
                          const SizedBox(width: 12),
                          progressText,
                        ],
                      );
                    },
                  ),
                ],
                if (provider.filesProcessed != null &&
                    provider.totalFiles != null) ...[
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) => Text(
                      '${provider.filesProcessed} / ${provider.totalFiles} 文件',
                      maxLines: constraints.maxWidth < 220 ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
