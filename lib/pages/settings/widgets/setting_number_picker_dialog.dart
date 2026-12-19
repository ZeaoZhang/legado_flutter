import 'package:flutter/material.dart';

/// Number picker dialog for numeric settings
class SettingNumberPickerDialog extends StatefulWidget {
  final String title;
  final int initialValue;
  final int minValue;
  final int maxValue;
  final String? unit;
  final String? description;

  const SettingNumberPickerDialog({
    super.key,
    required this.title,
    required this.initialValue,
    required this.minValue,
    required this.maxValue,
    this.unit,
    this.description,
  });

  @override
  State<SettingNumberPickerDialog> createState() =>
      _SettingNumberPickerDialogState();

  /// Show the dialog and return selected value
  static Future<int?> show(
    BuildContext context, {
    required String title,
    required int initialValue,
    required int minValue,
    required int maxValue,
    String? unit,
    String? description,
  }) {
    return showDialog<int>(
      context: context,
      builder: (context) => SettingNumberPickerDialog(
        title: title,
        initialValue: initialValue,
        minValue: minValue,
        maxValue: maxValue,
        unit: unit,
        description: description,
      ),
    );
  }
}

class _SettingNumberPickerDialogState extends State<SettingNumberPickerDialog> {
  int? get _currentValue {
    final value = int.tryParse(_controller.text);
    if (value == null || value < widget.minValue || value > widget.maxValue) {
      return null;
    }
    return value;
  }

  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(14) / 14;
    final value = _currentValue;
    Widget stepButton(int delta) {
      final next = value == null ? null : value + delta;
      return IconButton(
        tooltip: '${delta > 0 ? '增加' : '减少'}${widget.title}',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: Icon(
          delta > 0 ? Icons.add_circle_outline : Icons.remove_circle_outline,
        ),
        iconSize: 32,
        onPressed:
            next == null || next < widget.minValue || next > widget.maxValue
            ? null
            : () => setState(() => _controller.text = '$next'),
      );
    }

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      title: Text(widget.title),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.description != null) ...[
              Text(
                widget.description!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
            ],
            Builder(
              builder: (context) {
                final compact =
                    MediaQuery.sizeOf(context).width < 360 ||
                    textScaleFactor > 1.15;
                final field = Semantics(
                  label: widget.title,
                  child: TextField(
                    controller: _controller,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      final selected = _currentValue;
                      if (selected != null) Navigator.of(context).pop(selected);
                    },
                  ),
                );
                return Column(
                  children: [
                    if (compact) ...[field, const SizedBox(height: 12)],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        stepButton(-1),
                        const SizedBox(width: 16),
                        if (!compact) ...[
                          Expanded(child: field),
                          const SizedBox(width: 16),
                        ],
                        stepButton(1),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Text(
              '${value == null ? '请输入范围内的整数' : '范围'}: ${widget.minValue} - ${widget.maxValue}${widget.unit ?? ""}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: value == null
              ? null
              : () => Navigator.of(context).pop(value),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
