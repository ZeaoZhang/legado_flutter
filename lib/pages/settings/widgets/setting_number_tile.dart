import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_picker_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 只在确认后写入，避免拖动时连续持久化整个配置。
class SettingNumberTile extends StatelessWidget {
  const SettingNumberTile({
    super.key,
    required this.title,
    required this.icon,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.unit = '',
    this.valueLabel,
    this.description,
  });

  final String title;
  final IconData icon;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String unit;
  final String? valueLabel;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return IOSListTile(
      leading: SettingRowIcon(icon),
      title: title,
      trailing: Text(
        valueLabel ?? (unit.isEmpty ? '$value' : '$value $unit'),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: () async {
        final result = await SettingNumberPickerDialog.show(
          context,
          title: title,
          initialValue: value,
          minValue: min,
          maxValue: max,
          unit: unit,
          description: description,
        );
        if (context.mounted && result != null && result != value) {
          onChanged(result);
        }
      },
    );
  }
}
