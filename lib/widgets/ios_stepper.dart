import 'package:flutter/cupertino.dart';

/// iOS 风格数值步进器
///
/// 提供 +/- 按钮进行精确数值调整，适用于字号、行高等设置。
/// 遵循 iOS Human Interface Guidelines 设计规范。
///
/// 示例:
/// ```dart
/// IOSStepper(
///   value: 16,
///   min: 12,
///   max: 32,
///   step: 1,
///   label: '字体大小',
///   onChanged: (newValue) => setState(() => fontSize = newValue),
/// )
/// ```
class IOSStepper extends StatelessWidget {
  /// 当前值
  final double value;

  /// 最小值
  final double min;

  /// 最大值
  final double max;

  /// 步进值
  final double step;

  /// 标签文本
  final String? label;

  /// 值格式化函数
  final String Function(double)? valueFormatter;

  /// 值变化回调
  final ValueChanged<double> onChanged;

  /// 是否禁用
  final bool enabled;

  /// 紧凑模式（不显示标签）
  final bool compact;

  const IOSStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 100,
    this.step = 1,
    this.label,
    this.valueFormatter,
    this.enabled = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? CupertinoColors.white : CupertinoColors.black;
    final disabledColor = CupertinoColors.systemGrey;

    final canDecrease = enabled && value > min;
    final canIncrease = enabled && value < max;

    // 格式化显示值
    final displayValue =
        valueFormatter?.call(value) ??
        (value.truncateToDouble() == value
            ? value.toInt().toString()
            : value.toStringAsFixed(1));

    final Widget controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 减少按钮
        CupertinoButton(
          padding: const EdgeInsets.all(8),
          minimumSize: const Size.square(32),
          onPressed: canDecrease ? () => _decrease() : null,
          child: Icon(
            CupertinoIcons.minus_circle,
            color: canDecrease ? CupertinoColors.activeBlue : disabledColor,
            size: 24,
          ),
        ),

        // 数值显示
        Container(
          width: compact ? 40 : 60,
          alignment: Alignment.center,
          child: Text(
            displayValue,
            style: TextStyle(
              color: enabled ? textColor : disabledColor,
              fontSize: 16,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),

        // 增加按钮
        CupertinoButton(
          padding: const EdgeInsets.all(8),
          minimumSize: const Size.square(32),
          onPressed: canIncrease ? () => _increase() : null,
          child: Icon(
            CupertinoIcons.plus_circle,
            color: canIncrease ? CupertinoColors.activeBlue : disabledColor,
            size: 24,
          ),
        ),
      ],
    );

    if (label == null || compact) {
      return controls;
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool stackContent =
            !constraints.hasBoundedWidth || constraints.maxWidth < 220;

        final Widget labelText = Text(
          label!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: enabled ? textColor : disabledColor,
            fontSize: 15,
          ),
        );

        if (stackContent) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              labelText,
              const SizedBox(height: 4),
              Align(alignment: Alignment.centerRight, child: controls),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: labelText),
            const SizedBox(width: 8),
            controls,
          ],
        );
      },
    );
  }

  void _decrease() {
    final newValue = (value - step).clamp(min, max);
    // 处理浮点数精度问题
    final rounded = (newValue * 100).round() / 100;
    onChanged(rounded);
  }

  void _increase() {
    final newValue = (value + step).clamp(min, max);
    final rounded = (newValue * 100).round() / 100;
    onChanged(rounded);
  }
}

/// 字体大小步进器
///
/// 专用于字体大小设置，范围 12-32，步进 1
class FontSizeStepper extends StatelessWidget {
  /// 当前字体大小
  final double value;

  /// 值变化回调
  final ValueChanged<double> onChanged;

  const FontSizeStepper({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return IOSStepper(
      value: value,
      onChanged: onChanged,
      min: 12,
      max: 32,
      step: 1,
      label: '字体大小',
      valueFormatter: (v) => '${v.toInt()}',
    );
  }
}

/// 行高步进器
///
/// 专用于行高设置，范围 1.0-3.0，步进 0.1
class LineHeightStepper extends StatelessWidget {
  /// 当前行高
  final double value;

  /// 值变化回调
  final ValueChanged<double> onChanged;

  const LineHeightStepper({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return IOSStepper(
      value: value,
      onChanged: onChanged,
      min: 1.0,
      max: 3.0,
      step: 0.1,
      label: '行高',
      valueFormatter: (v) => v.toStringAsFixed(1),
    );
  }
}

/// 段间距步进器
///
/// 专用于段间距设置，范围 0-30，步进 2
class ParagraphSpacingStepper extends StatelessWidget {
  /// 当前段间距
  final double value;

  /// 值变化回调
  final ValueChanged<double> onChanged;

  const ParagraphSpacingStepper({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return IOSStepper(
      value: value,
      onChanged: onChanged,
      min: 0,
      max: 30,
      step: 2,
      label: '段间距',
      valueFormatter: (v) => '${v.toInt()}',
    );
  }
}

/// 通用数值步进器（带单位）
///
/// 可自定义标签、单位、范围和步进值
class UnitStepper extends StatelessWidget {
  /// 当前值
  final double value;

  /// 值变化回调
  final ValueChanged<double> onChanged;

  /// 标签文本
  final String label;

  /// 单位文本
  final String unit;

  /// 最小值
  final double min;

  /// 最大值
  final double max;

  /// 步进值
  final double step;

  const UnitStepper({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    required this.unit,
    this.min = 0,
    this.max = 100,
    this.step = 1,
  });

  @override
  Widget build(BuildContext context) {
    return IOSStepper(
      value: value,
      onChanged: onChanged,
      min: min,
      max: max,
      step: step,
      label: label,
      valueFormatter: (v) => '${v.toInt()}$unit',
    );
  }
}

/// 设置页专用的 Stepper 列表项
///
/// 封装了 CupertinoListTile 和 IOSStepper 的组合，
/// 适用于设置页面的数值调整场景。
///
/// 示例:
/// ```dart
/// StepperSettingTile(
///   title: '字体大小',
///   subtitle: '调整阅读器字体大小',
///   value: 16,
///   min: 12,
///   max: 32,
///   step: 1,
///   icon: CupertinoIcons.textformat_size,
///   onChanged: (newValue) => updateFontSize(newValue),
/// )
/// ```
class StepperSettingTile extends StatelessWidget {
  /// 标题
  final String title;

  /// 副标题
  final String? subtitle;

  /// 当前值
  final double value;

  /// 最小值
  final double min;

  /// 最大值
  final double max;

  /// 步进值
  final double step;

  /// 值格式化函数
  final String Function(double)? valueFormatter;

  /// 值变化回调
  final ValueChanged<double> onChanged;

  /// 前置图标
  final IconData? icon;

  const StepperSettingTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 100,
    this.step = 1,
    this.valueFormatter,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoListTile(
      leading: icon != null ? Icon(icon) : null,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle != null
          ? Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis)
          : null,
      trailing: IOSStepper(
        value: value,
        onChanged: onChanged,
        min: min,
        max: max,
        step: step,
        valueFormatter: valueFormatter,
        compact: true,
      ),
    );
  }
}
