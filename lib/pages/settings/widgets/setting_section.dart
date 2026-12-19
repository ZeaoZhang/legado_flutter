import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// iOS 风格设置分组
/// 用于将相关设置项分组显示
class SettingSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  final EdgeInsetsGeometry? padding;
  final List<Widget> children;

  const SettingSection({
    super.key,
    required this.title,
    this.subtitle,
    this.padding,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return IOSGroupedList(
      header: title,
      footer: subtitle,
      margin: padding,
      children: children,
    );
  }
}
