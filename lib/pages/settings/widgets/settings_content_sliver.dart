import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_navigation_back_button.dart';

/// 原生返回手势和返回按钮都走当前路由的退出检查。
CupertinoSliverNavigationBar settingsNavigationBar(
  BuildContext context,
  String title, {
  VoidCallback? onBack,
  Widget? trailing,
}) {
  return CupertinoSliverNavigationBar(
    largeTitle: Text(title),
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    border: null,
    automaticallyImplyLeading: false,
    leading: onBack == null
        ? iosNavigationBackButton(context)
        : CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size.square(44),
            onPressed: onBack,
            child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
          ),
    trailing: trailing,
  );
}

/// Keeps settings groups readable on wide screens without narrowing the nav bar.
class SettingsContentSliver extends SliverToBoxAdapter {
  SettingsContentSliver({super.key, required Widget child})
    : super(
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      );
}

