import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// iOS 风格滑块设置项
class SettingSlider extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? valueLabel;
  final ValueChanged<double> onChanged;
  final bool enabled;
  final String Function(double)? labelBuilder;

  const SettingSlider({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.valueLabel,
    required this.onChanged,
    this.enabled = true,
    this.labelBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = AppColorTokens.of(context);
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(15) / 15;
    final displayValue = labelBuilder != null
        ? labelBuilder!(value)
        : valueLabel ?? value.toStringAsFixed(divisions != null ? 0 : 1);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 320 || textScaleFactor > 1.15;
              final labelSection = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.bodyLarge?.copyWith(
                      color: enabled ? null : tokens.systemGray2,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: textTheme.bodyMedium?.copyWith(
                        color: enabled
                            ? tokens.subtitleText
                            : tokens.systemGray3,
                      ),
                    ),
                  ],
                ],
              );
              final valueText = Text(
                displayValue,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: tokens.primary,
                ),
              );

              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (leading != null) ...[
                          SizedBox(width: 28, child: Center(child: leading)),
                          const SizedBox(width: 12),
                        ],
                        Expanded(child: labelSection),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: leading == null ? 0 : 40,
                      ),
                      child: valueText,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  if (leading != null) ...[
                    SizedBox(width: 28, child: Center(child: leading)),
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: labelSection),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.4,
                    ),
                    child: valueText,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: Semantics(
              label: title,
              child: CupertinoSlider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
