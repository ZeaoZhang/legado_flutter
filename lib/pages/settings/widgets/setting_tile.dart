import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// iOS 风格设置项
/// 基础设置项组件，支持标题、副标题、前置图标、尾部组件
class SettingTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final EdgeInsetsGeometry? contentPadding;

  const SettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    return IOSListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: enabled ? onTap : null,
      contentPadding: contentPadding,
    );
  }
}
