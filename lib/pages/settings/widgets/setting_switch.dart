import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// iOS 风格开关设置项
class SettingSwitch extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  const SettingSwitch({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IOSListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: ExcludeSemantics(
        child: ExcludeFocus(
          child: CupertinoSwitch(
            value: value,
            activeTrackColor: scheme.primary,
            thumbColor: scheme.onPrimary,
            onLabelColor: scheme.onPrimary,
            inactiveThumbColor: scheme.onSurfaceVariant,
            onChanged: enabled ? onChanged : null,
          ),
        ),
      ),
      toggled: value,
      showChevron: false,
      onTap: enabled ? () => onChanged(!value) : null,
    );
  }
}
