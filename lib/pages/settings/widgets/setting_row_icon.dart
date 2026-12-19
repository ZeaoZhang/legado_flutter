import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// A quiet leading glyph; reserve [color] for meaningful feedback.
class SettingRowIcon extends StatelessWidget {
  const SettingRowIcon(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: 20,
      color: color ?? AppColorTokens.of(context).subtitleText,
    );
  }
}
