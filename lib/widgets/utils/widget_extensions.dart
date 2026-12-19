import 'package:flutter/material.dart';

/// Extension methods for Widget to add common modifiers
extension WidgetExtensions on Widget {
  /// Wrap widget with Padding
  Widget padding(EdgeInsetsGeometry padding) {
    return Padding(padding: padding, child: this);
  }

  /// Wrap widget with symmetric padding
  Widget paddingSymmetric({double horizontal = 0, double vertical = 0}) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
      child: this,
    );
  }

  /// Wrap widget with padding on all sides
  Widget paddingAll(double value) {
    return Padding(padding: EdgeInsets.all(value), child: this);
  }

  /// Wrap widget with padding only on specific sides
  Widget paddingOnly({
    double left = 0,
    double top = 0,
    double right = 0,
    double bottom = 0,
  }) {
    return Padding(
      padding: EdgeInsets.only(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
      ),
      child: this,
    );
  }

  /// Wrap widget with Center
  Widget center() {
    return Center(child: this);
  }

  /// Wrap widget with Align
  Widget align(Alignment alignment) {
    return Align(alignment: alignment, child: this);
  }

  /// Wrap widget with Expanded
  Widget expanded({int flex = 1}) {
    return Expanded(flex: flex, child: this);
  }

  /// Wrap widget with Flexible
  Widget flexible({int flex = 1, FlexFit fit = FlexFit.loose}) {
    return Flexible(flex: flex, fit: fit, child: this);
  }

  /// Wrap widget with SizedBox for fixed size
  Widget sized({double? width, double? height}) {
    return SizedBox(width: width, height: height, child: this);
  }

  /// Wrap widget with ConstrainedBox
  Widget constrained({
    double? maxWidth,
    double? maxHeight,
    double? minWidth,
    double? minHeight,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth ?? double.infinity,
        maxHeight: maxHeight ?? double.infinity,
        minWidth: minWidth ?? 0,
        minHeight: minHeight ?? 0,
      ),
      child: this,
    );
  }

  /// Wrap widget with GestureDetector
  Widget onTap(VoidCallback? onTap, {VoidCallback? onLongPress}) {
    return GestureDetector(onTap: onTap, onLongPress: onLongPress, child: this);
  }

  /// Wrap widget with InkWell
  Widget inkWell({
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    BorderRadius? borderRadius,
  }) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: borderRadius,
      child: this,
    );
  }

  /// Wrap widget with Card
  Widget card({
    EdgeInsetsGeometry? margin,
    EdgeInsetsGeometry? padding,
    double? elevation,
    Color? color,
  }) {
    Widget content = this;
    if (padding != null) {
      content = Padding(padding: padding, child: content);
    }

    return Card(
      margin: margin,
      elevation: elevation,
      color: color,
      child: content,
    );
  }

  /// Wrap widget with Container
  Widget container({
    EdgeInsetsGeometry? padding,
    EdgeInsetsGeometry? margin,
    Color? color,
    Decoration? decoration,
    double? width,
    double? height,
    AlignmentGeometry? alignment,
  }) {
    return Container(
      padding: padding,
      margin: margin,
      color: decoration == null ? color : null,
      decoration: decoration,
      width: width,
      height: height,
      alignment: alignment,
      child: this,
    );
  }

  /// Wrap widget with ClipRRect
  Widget clipRRect({BorderRadius? borderRadius, double? radius}) {
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.circular(radius ?? 8),
      child: this,
    );
  }

  /// Wrap widget with Opacity
  Widget opacity(double opacity) {
    return Opacity(opacity: opacity, child: this);
  }

  /// Wrap widget with Visibility
  Widget visible(bool visible, {Widget? replacement}) {
    return Visibility(
      visible: visible,
      replacement: replacement ?? const SizedBox.shrink(),
      child: this,
    );
  }

  /// Wrap widget with IgnorePointer
  Widget ignorePointer({bool ignoring = true}) {
    return IgnorePointer(ignoring: ignoring, child: this);
  }

  /// Wrap widget with AbsorbPointer
  Widget absorbPointer({bool absorbing = true}) {
    return AbsorbPointer(absorbing: absorbing, child: this);
  }

  /// Wrap widget with Transform.scale
  Widget scale(double scale) {
    return Transform.scale(scale: scale, child: this);
  }

  /// Wrap widget with Transform.rotate
  Widget rotate(double angle) {
    return Transform.rotate(angle: angle, child: this);
  }

  /// Wrap widget with Hero
  Widget hero(String tag) {
    return Hero(tag: tag, child: this);
  }

  /// Wrap widget with SafeArea
  Widget safeArea({
    bool top = true,
    bool bottom = true,
    bool left = true,
    bool right = true,
  }) {
    return SafeArea(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      child: this,
    );
  }

  /// Wrap widget with SingleChildScrollView
  Widget scrollable({
    Axis scrollDirection = Axis.vertical,
    EdgeInsetsGeometry? padding,
    ScrollPhysics? physics,
  }) {
    return SingleChildScrollView(
      scrollDirection: scrollDirection,
      padding: padding,
      physics: physics,
      child: this,
    );
  }

  /// Wrap widget with Material
  Widget material({
    Color? color,
    double elevation = 0,
    BorderRadius? borderRadius,
  }) {
    return Material(
      color: color,
      elevation: elevation,
      borderRadius: borderRadius,
      child: this,
    );
  }

  /// Wrap widget with AnimatedSwitcher
  Widget animatedSwitcher({
    Duration duration = const Duration(milliseconds: 300),
    Curve curve = Curves.easeInOut,
  }) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: curve,
      switchOutCurve: curve,
      child: this,
    );
  }

  /// Wrap widget with FadeTransition using AnimatedOpacity
  Widget fadeIn({
    Duration duration = const Duration(milliseconds: 300),
    bool visible = true,
  }) {
    return AnimatedOpacity(
      opacity: visible ? 1.0 : 0.0,
      duration: duration,
      child: this,
    );
  }

  /// Wrap widget with Tooltip
  Widget tooltip(String message) {
    return Tooltip(message: message, child: this);
  }

  /// Wrap widget with Semantics for accessibility
  Widget semantics({
    String? label,
    String? hint,
    bool button = false,
    bool header = false,
  }) {
    return Semantics(
      label: label,
      hint: hint,
      button: button,
      header: header,
      child: this,
    );
  }

  /// Add a badge to the widget
  Widget badge(String text, {Color? backgroundColor, Color? textColor}) {
    return Builder(
      builder: (context) {
        final theme = Theme.of(context);
        final fill = backgroundColor ?? theme.colorScheme.error;
        final foreground = textColor ??
            (backgroundColor == null
                ? theme.colorScheme.onError
                : fill.computeLuminance() > 0.179
                    ? Colors.black
                    : Colors.white);
        return MergeSemantics(
          child: Badge(
            backgroundColor: fill,
            textColor: foreground,
            textStyle: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            label: Text(text),
            child: this,
          ),
        );
      },
    );
  }
}

/// Extension methods for `List<Widget>`
extension WidgetListExtensions on List<Widget> {
  /// Add spacing between widgets
  List<Widget> withSpacing(double spacing) {
    if (isEmpty) return this;

    final List<Widget> spacedList = [];
    for (int i = 0; i < length; i++) {
      spacedList.add(this[i]);
      if (i < length - 1) {
        spacedList.add(SizedBox(width: spacing, height: spacing));
      }
    }
    return spacedList;
  }

  /// Add horizontal spacing between widgets
  List<Widget> withHorizontalSpacing(double spacing) {
    if (isEmpty) return this;

    final List<Widget> spacedList = [];
    for (int i = 0; i < length; i++) {
      spacedList.add(this[i]);
      if (i < length - 1) {
        spacedList.add(SizedBox(width: spacing));
      }
    }
    return spacedList;
  }

  /// Add vertical spacing between widgets
  List<Widget> withVerticalSpacing(double spacing) {
    if (isEmpty) return this;

    final List<Widget> spacedList = [];
    for (int i = 0; i < length; i++) {
      spacedList.add(this[i]);
      if (i < length - 1) {
        spacedList.add(SizedBox(height: spacing));
      }
    }
    return spacedList;
  }

  /// Add dividers between widgets
  List<Widget> withDividers({Color? color, double thickness = 1.0}) {
    if (isEmpty) return this;

    final List<Widget> dividedList = [];
    for (int i = 0; i < length; i++) {
      dividedList.add(this[i]);
      if (i < length - 1) {
        dividedList.add(Divider(color: color, thickness: thickness));
      }
    }
    return dividedList;
  }
}
