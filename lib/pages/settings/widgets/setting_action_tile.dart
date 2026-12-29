import 'package:flutter/cupertino.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// iOS 风格操作设置项
/// 用于导航到子页面或触发操作
class SettingActionTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final Color? iconColor;
  final bool showChevron;

  const SettingActionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.iconColor,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    return IOSListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      showChevron: showChevron && trailing == null,
      trailing: trailing,
      onTap: enabled ? onTap : null,
    );
  }
}
