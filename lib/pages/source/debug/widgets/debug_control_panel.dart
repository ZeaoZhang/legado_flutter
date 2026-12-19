import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Control panel for debug operations
class DebugControlPanel extends StatefulWidget {
  const DebugControlPanel({super.key});

  @override
  State<DebugControlPanel> createState() => _DebugControlPanelState();
}

class _DebugControlPanelState extends State<DebugControlPanel> {
  final TextEditingController _inputController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Initialize with current test input
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<BookSourceDebugProvider>();
      _inputController.text = provider.testInput ?? '';
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BookSourceDebugProvider>(
      builder: (context, provider, child) {
        return Container(
          padding: const EdgeInsets.all(16),
          color: Theme.of(context).cardColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Test input field
              LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact =
                      constraints.maxWidth < 420 ||
                      MediaQuery.textScalerOf(context).scale(14) > 15.5;
                  final searchField = TextField(
                    key: const ValueKey('book-source-debug-input'),
                    controller: _inputController,
                    decoration: InputDecoration(
                      labelText: '测试关键词/URL',
                      hintText: '输入搜索关键词或书籍URL',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: _inputController.text.isNotEmpty
                          ? IconButton(
                              tooltip: '清空测试输入',
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _inputController.clear();
                                provider.setTestInput('');
                              },
                            )
                          : null,
                    ),
                    onChanged: (value) {
                      provider.setTestInput(value);
                    },
                    enabled: !provider.isRunning,
                  );
                  final modeSelector = _buildModeSelector(provider);

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchField,
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: modeSelector,
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: searchField),
                      const SizedBox(width: 8),
                      modeSelector,
                    ],
                  );
                },
              ),

              const SizedBox(height: 12),

              // Control buttons
              LayoutBuilder(
                builder: (context, constraints) {
                  final actionButtons = <Widget>[
                    if (provider.canStart || provider.canResume)
                      Builder(
                        builder: (context) {
                          final scheme = Theme.of(context).colorScheme;
                          return ElevatedButton.icon(
                            key: ValueKey(
                              provider.canStart
                                  ? 'book-source-debug-start-button'
                                  : 'book-source-debug-resume-button',
                            ),
                            onPressed: provider.canStart
                                ? () => provider.startDebug()
                                : () => provider.resumeDebug(),
                            icon: const Icon(Icons.play_arrow),
                            label: Text(provider.canStart ? '开始调试' : '继续'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: scheme.primary,
                              foregroundColor: scheme.onPrimary,
                            ),
                          );
                        },
                      ),
                    if (provider.canPause)
                      Builder(
                        builder: (context) {
                          final colors = AppColorTokens.of(context);
                          return ElevatedButton.icon(
                            key: const ValueKey(
                              'book-source-debug-pause-button',
                            ),
                            onPressed: () => provider.pauseDebug(),
                            icon: const Icon(Icons.pause),
                            label: const Text('暂停'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.warning,
                              foregroundColor: Colors.black,
                            ),
                          );
                        },
                      ),
                    if (provider.canStop)
                      Builder(
                        builder: (context) {
                          final colors = AppColorTokens.of(context);
                          return ElevatedButton.icon(
                            key: const ValueKey(
                              'book-source-debug-stop-button',
                            ),
                            onPressed: () => provider.stopDebug(),
                            icon: const Icon(Icons.stop),
                            label: const Text('停止'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.error,
                              foregroundColor: Colors.white,
                            ),
                          );
                        },
                      ),
                    if (provider.canStepNext)
                      Builder(
                        builder: (context) {
                          final primaryColor = Theme.of(
                            context,
                          ).colorScheme.primary;
                          return ElevatedButton.icon(
                            key: const ValueKey(
                              'book-source-debug-next-step-button',
                            ),
                            onPressed: () => provider.stepNext(),
                            icon: const Icon(Icons.skip_next),
                            label: const Text('下一步'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primaryColor,
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.onPrimary,
                            ),
                          );
                        },
                      ),
                  ];
                  final spacedActionButtons = <Widget>[];
                  for (var index = 0; index < actionButtons.length; index++) {
                    spacedActionButtons.add(actionButtons[index]);
                    if (index < actionButtons.length - 1) {
                      spacedActionButtons.add(const SizedBox(width: 8));
                    }
                  }

                  if (constraints.maxWidth < 520) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: actionButtons,
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _buildStatusIndicator(provider),
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      ...spacedActionButtons,
                      const Spacer(),
                      _buildStatusIndicator(provider),
                    ],
                  );
                },
              ),

              // Progress info
              if (provider.isRunning) ...[
                const SizedBox(height: 12),
                _buildProgressInfo(provider),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildModeSelector(BookSourceDebugProvider provider) {
    Widget buildModeItem(IconData icon, String label) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label, overflow: TextOverflow.ellipsis, maxLines: 1),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.textScalerOf(context).scale(56) + 64,
      ),
      child: DropdownButton<DebugMode>(
        itemHeight: (MediaQuery.textScalerOf(context).scale(24) + 8).clamp(
          48.0,
          double.infinity,
        ),
        isExpanded: true,
        value: provider.debugMode,
        onChanged: provider.isRunning
            ? null
            : (mode) {
                if (mode != null) {
                  provider.setDebugMode(mode);
                }
              },
        items: [
          DropdownMenuItem(
            value: DebugMode.continuous,
            child: buildModeItem(Icons.play_arrow, '连续'),
          ),
          DropdownMenuItem(
            value: DebugMode.stepByStep,
            child: buildModeItem(Icons.skip_next, '单步'),
          ),
          DropdownMenuItem(
            value: DebugMode.breakpoints,
            child: buildModeItem(Icons.stop_circle, '断点'),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicator(BookSourceDebugProvider provider) {
    final colors = AppColorTokens.of(context);
    Color statusColor;
    String statusText;
    IconData statusIcon;

    if (provider.isRunning && provider.isPaused) {
      statusColor = colors.warning;
      statusText = '已暂停';
      statusIcon = Icons.pause_circle;
    } else if (provider.isRunning) {
      statusColor = colors.success;
      statusText = '运行中';
      statusIcon = Icons.play_circle;
    } else {
      statusColor = Theme.of(context).colorScheme.onSurfaceVariant;
      statusText = '就绪';
      statusIcon = Icons.fiber_manual_record;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(statusIcon, size: 16, color: statusColor),
          const SizedBox(width: 4),
          Text(
            statusText,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressInfo(BookSourceDebugProvider provider) {
    final currentStep = provider.currentStep;
    final totalSteps = provider.steps.length;
    final successCount = provider.logs
        .where((log) => log.status.name == 'success')
        .length;
    final errorCount = provider.logs
        .where((log) => log.status.name == 'failed')
        .length;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stepWidget = currentStep != null
              ? Row(
                  children: [
                    const Icon(Icons.timeline, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '当前步骤: ${currentStep.description}',
                        style: const TextStyle(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : null;

          final statsWidget = Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Builder(
                builder: (context) {
                  final primaryColor = Theme.of(context).colorScheme.primary;
                  return _buildStatChip('步骤', totalSteps, primaryColor);
                },
              ),
              _buildStatChip(
                '成功',
                successCount,
                AppColorTokens.of(context).success,
              ),
              _buildStatChip(
                '失败',
                errorCount,
                AppColorTokens.of(context).error,
              ),
            ],
          );

          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (stepWidget != null) ...[
                  stepWidget,
                  const SizedBox(height: 8),
                ],
                statsWidget,
              ],
            );
          }

          return Row(
            children: [
              if (stepWidget != null) Expanded(child: stepWidget),
              if (stepWidget != null) const SizedBox(width: 16),
              Flexible(child: statsWidget),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        '$label: $count',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
