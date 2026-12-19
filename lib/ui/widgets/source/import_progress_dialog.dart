import 'package:flutter/material.dart';

/// Import progress dialog with step-by-step feedback
class ImportProgressDialog extends StatelessWidget {
  final String title;
  final List<ImportStep> steps;
  final int currentStep;
  final bool isCompleted;
  final String? errorMessage;
  final VoidCallback? onCancel;
  final VoidCallback? onDone;

  const ImportProgressDialog({
    super.key,
    required this.title,
    required this.steps,
    required this.currentStep,
    this.isCompleted = false,
    this.errorMessage,
    this.onCancel,
    this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title
            Row(
              children: [
                Icon(
                  isCompleted
                      ? Icons.check_circle
                      : errorMessage != null
                      ? Icons.error
                      : Icons.cloud_download,
                  color: isCompleted
                      ? Colors.green
                      : errorMessage != null
                      ? Colors.red
                      : colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // Steps
            ...steps.asMap().entries.map((entry) {
              final index = entry.key;
              final step = entry.value;
              final isActive = index == currentStep && !isCompleted;
              final isDone = index < currentStep || isCompleted;

              return _StepItem(
                step: step,
                isActive: isActive,
                isDone: isDone,
                isLast: index == steps.length - 1,
              );
            }),

            // Error message
            if (errorMessage != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        errorMessage!,
                        style: const TextStyle(color: Colors.red, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),

            // Actions
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!isCompleted && errorMessage == null)
                  TextButton(onPressed: onCancel, child: const Text('取消')),
                if (isCompleted || errorMessage != null)
                  FilledButton(
                    onPressed: onDone ?? () => Navigator.of(context).pop(),
                    child: const Text('完成'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ImportStep {
  final String title;
  final String? description;
  final IconData? icon;

  ImportStep({required this.title, this.description, this.icon});
}

class _StepItem extends StatelessWidget {
  final ImportStep step;
  final bool isActive;
  final bool isDone;
  final bool isLast;

  const _StepItem({
    required this.step,
    required this.isActive,
    required this.isDone,
    required this.isLast,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Step indicator
            Column(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: isDone
                        ? Colors.green
                        : isActive
                        ? colorScheme.primary
                        : colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: isDone
                      ? const Icon(Icons.check, color: Colors.white, size: 18)
                      : isActive
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Icon(
                          step.icon ?? Icons.circle,
                          color: colorScheme.onSurfaceVariant,
                          size: 16,
                        ),
                ),
                if (!isLast)
                  Container(
                    width: 2,
                    height: 32,
                    color: isDone
                        ? Colors.green
                        : colorScheme.surfaceContainerHighest,
                  ),
              ],
            ),

            const SizedBox(width: 16),

            // Step content
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: isActive
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isDone || isActive
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (step.description != null && (isActive || isDone)) ...[
                      const SizedBox(height: 4),
                      Text(
                        step.description!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Conflict resolution dialog
class ConflictResolutionDialog extends StatefulWidget {
  final int conflictCount;
  final ValueChanged<ConflictResolution>? onResolutionSelected;

  const ConflictResolutionDialog({
    super.key,
    required this.conflictCount,
    this.onResolutionSelected,
  });

  @override
  State<ConflictResolutionDialog> createState() =>
      _ConflictResolutionDialogState();
}

class _ConflictResolutionDialogState extends State<ConflictResolutionDialog> {
  ConflictResolution _selectedResolution = ConflictResolution.ask;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('发现冲突'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '发现 ${widget.conflictCount} 个已存在的书源,请选择处理方式:',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          RadioGroup<ConflictResolution>(
            groupValue: _selectedResolution,
            onChanged: (value) {
              if (value != null) {
                setState(() => _selectedResolution = value);
              }
            },
            child: const Column(
              children: [
                RadioListTile<ConflictResolution>(
                  title: Text('询问'),
                  subtitle: Text('每个冲突都询问处理方式'),
                  value: ConflictResolution.ask,
                ),
                RadioListTile<ConflictResolution>(
                  title: Text('跳过'),
                  subtitle: Text('保留现有书源'),
                  value: ConflictResolution.skip,
                ),
                RadioListTile<ConflictResolution>(
                  title: Text('替换'),
                  subtitle: Text('用新书源替换现有书源'),
                  value: ConflictResolution.replace,
                ),
                RadioListTile<ConflictResolution>(
                  title: Text('合并'),
                  subtitle: Text('尝试合并两个书源'),
                  value: ConflictResolution.merge,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            widget.onResolutionSelected?.call(_selectedResolution);
            Navigator.of(context).pop();
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

enum ConflictResolution { ask, skip, replace, merge }
