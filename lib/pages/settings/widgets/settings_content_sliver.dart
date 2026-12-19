import 'package:flutter/widgets.dart';

/// Keeps settings groups readable on wide screens without narrowing the nav bar.
class SettingsContentSliver extends SliverToBoxAdapter {
  SettingsContentSliver({super.key, required Widget child})
    : super(
        child: SafeArea(
          top: false,
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      );
}
