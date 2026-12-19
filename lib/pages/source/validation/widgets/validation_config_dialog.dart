import 'package:flutter/material.dart';

class ValidationConfigDialog extends StatefulWidget {
  final int initialConcurrency;
  final bool initialAutoDisable;
  final int initialThreshold;
  final Function(int concurrency, bool autoDisable, int threshold) onSave;

  const ValidationConfigDialog({
    super.key,
    required this.initialConcurrency,
    required this.initialAutoDisable,
    required this.initialThreshold,
    required this.onSave,
  });

  @override
  State<ValidationConfigDialog> createState() => _ValidationConfigDialogState();
}

class _ValidationConfigDialogState extends State<ValidationConfigDialog> {
  late int _concurrency;
  late bool _autoDisable;
  late int _threshold;

  @override
  void initState() {
    super.initState();
    _concurrency = widget.initialConcurrency;
    _autoDisable = widget.initialAutoDisable;
    _threshold = widget.initialThreshold;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('验证设置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '并发数',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '同时验证的书源数量。数值越大速度越快,但可能影响稳定性。',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: _concurrency.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    label: _concurrency.toString(),
                    onChanged: (value) {
                      setState(() {
                        _concurrency = value.toInt();
                      });
                    },
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    _concurrency.toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '自动禁用失败书源',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '验证失败次数超过阈值时自动禁用书源',
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  label: '自动禁用失败书源',
                  child: Switch(
                    value: _autoDisable,
                    onChanged: (value) {
                      setState(() {
                        _autoDisable = value;
                      });
                    },
                  ),
                ),
              ],
            ),
            if (_autoDisable) ...[
              const SizedBox(height: 16),
              const Text(
                '失败阈值',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                '连续失败多少次后自动禁用书源',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: _threshold.toDouble(),
                      min: 1,
                      max: 10,
                      divisions: 9,
                      label: _threshold.toString(),
                      onChanged: (value) {
                        setState(() {
                          _threshold = value.toInt();
                        });
                      },
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      _threshold.toString(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final primaryColor = Theme.of(context).colorScheme.primary;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 20, color: primaryColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '建议并发数设置为 3-5,失败阈值设置为 2-3',
                          style: TextStyle(fontSize: 12, color: primaryColor),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () {
            widget.onSave(_concurrency, _autoDisable, _threshold);
            Navigator.of(context).pop();
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}
