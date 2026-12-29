import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/ui/theme/app_spacing.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// iOS 风格通用组件库
/// 提供简洁、优雅的 iOS 原生风格组件

// ============================================================================
// iOS 风格列表组件
// ============================================================================

/// iOS 风格分组列表
class IOSGroupedList extends StatelessWidget {
  final List<Widget> children;
  final String? header;
  final String? footer;
  final EdgeInsetsGeometry? margin;

  const IOSGroupedList({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColorTokens.of(context);

    final textTheme = theme.textTheme;

    return Padding(
      padding: margin ?? const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                header: true,
                child: Text(header!, style: textTheme.titleSmall),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: tokens.separator, width: 0.5),
              ),
            ),
            child: Column(children: children),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                footer!,
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.subtitleText,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// iOS 风格列表项
class IOSListTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final Color? titleColor;
  final bool? toggled;
  final EdgeInsetsGeometry? contentPadding;

  const IOSListTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.titleColor,
    this.toggled,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final defaultTitleColor = theme.colorScheme.onSurface;

    final label = LayoutBuilder(
      builder: (context, constraints) {
        final labelFontSize = textTheme.bodyLarge?.fontSize ?? 16;
        final stacked =
            trailing is Text &&
            constraints.maxWidth < 380 &&
            MediaQuery.textScalerOf(context).scale(labelFontSize) >= 25;
        final detail = trailing is Text
            ? DefaultTextStyle.merge(
                style: textTheme.bodyLarge?.copyWith(
                  color: tokens.subtitleText,
                ),
                child: trailing!,
              )
            : trailing;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leading != null) ...[
              SizedBox(
                width: 28,
                child: Center(child: ExcludeSemantics(child: leading!)),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: textTheme.bodyLarge?.copyWith(
                      color: titleColor ?? defaultTitleColor,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: tokens.subtitleText,
                        ),
                      ),
                    ),
                  if (stacked && detail != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: detail,
                    ),
                ],
              ),
            ),
            if (!stacked && detail != null) ...[
              const SizedBox(width: AppSpacing.sm),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.45,
                ),
                child: detail,
              ),
            ],
            if (showChevron && onTap != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
                child: ExcludeSemantics(
                  child: Icon(
                    CupertinoIcons.chevron_forward,
                    size: 14,
                    color: tokens.chevron,
                  ),
                ),
              ),
          ],
        );
      },
    );

    // 单行开关自带 40 点高的点击区域，和文字、色块行共用 48 点的最小高度。
    final inset = subtitle != null
        ? 12.0
        : toggled != null
        ? 4.0
        : 8.0;
    final body = Padding(
      padding: contentPadding ?? EdgeInsets.symmetric(vertical: inset),
      child: label,
    );
    final row = onTap == null
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: body,
          )
        : CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(48, 48),
            onPressed: onTap,
            child: body,
          );
    if (toggled == null) return row;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: title,
      hint: subtitle,
      toggled: toggled,
      enabled: onTap != null,
      onTap: onTap,
      child: row,
    );
  }
}

// ============================================================================
// iOS 风格搜索框
// ============================================================================

/// iOS 风格搜索框
class IOSSearchBar extends StatelessWidget {
  final TextEditingController? controller;
  final String placeholder;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final bool autofocus;
  final double fontSize;
  final EdgeInsetsGeometry? padding;

  const IOSSearchBar({
    super.key,
    this.controller,
    this.placeholder = '搜索',
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.autofocus = false,
    this.fontSize = 17,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CupertinoSearchTextField(
      controller: controller,
      placeholder: placeholder,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      autofocus: autofocus,
      onSuffixTap: onClear,
      backgroundColor: theme.colorScheme.surfaceContainer,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      itemColor: theme.colorScheme.onSurfaceVariant,
      placeholderStyle: theme.textTheme.bodyLarge?.copyWith(
        fontSize: fontSize,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      style: theme.textTheme.bodyLarge?.copyWith(fontSize: fontSize),
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    );
  }
}

// ============================================================================
// iOS 风格导航栏
// ============================================================================

/// iOS 大标题导航栏
class IOSLargeTitle extends StatelessWidget {
  final String title;
  final List<Widget>? actions;

  const IOSLargeTitle({super.key, required this.title, this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final titleWidget = Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.headlineLarge),
          );

          if (actions == null || actions!.isEmpty) {
            return titleWidget;
          }

          final titleMeasure = TextPainter(
            text: TextSpan(text: title, style: theme.textTheme.headlineLarge),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final titleWidth = titleMeasure.width;
          titleMeasure.dispose();
          final actionWidth = actions!.length * 56.0;
          if (constraints.maxWidth < actionWidth + titleWidth + 12) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleWidget,
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: actions!),
              ],
            );
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleWidget),
              const SizedBox(width: 12),
              Wrap(spacing: 8, runSpacing: 8, children: actions!),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// iOS 风格卡片
// ============================================================================

/// iOS 风格卡片
class IOSCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  const IOSCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.onTap,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final bgColor = theme.cardColor;

    Widget card = Container(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: borderRadius ?? BorderRadius.circular(8),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(16),
        child: child,
      ),
    );

    if (onTap != null) {
      return CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: card,
      );
    }

    return card;
  }
}

// ============================================================================
// iOS 风格按钮
// ============================================================================

/// iOS 风格填充按钮
class IOSFilledButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final IconData? icon;
  final bool isLoading;

  const IOSFilledButton({
    super.key,
    required this.label,
    this.onPressed,
    this.color,
    this.icon,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = color == null
        ? scheme.onPrimary
        : _contrastingInk(color!);
    return CupertinoButton(
      color: color ?? scheme.primary,
      foregroundColor: foreground,
      disabledColor: scheme.surfaceContainerHighest,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      minimumSize: const Size(48, 48),
      onPressed: isLoading ? null : onPressed,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: isLoading
          ? CupertinoActivityIndicator(color: scheme.onSurfaceVariant)
          : Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (icon != null) Icon(icon, size: 18),
                Text(label, textAlign: TextAlign.center),
              ],
            ),
    );
  }
}

/// iOS 风格文字按钮
class IOSTextButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final IconData? icon;

  const IOSTextButton({
    super.key,
    required this.label,
    this.onPressed,
    this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectiveColor = onPressed == null
        ? Theme.of(context).disabledColor
        : color ?? scheme.primary;

    return CupertinoButton(
      onPressed: onPressed,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          if (icon != null) Icon(icon, size: 18, color: effectiveColor),
          Text(
            label,
            style: TextStyle(color: effectiveColor, fontSize: 17),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// iOS 风格指示器
// ============================================================================

/// iOS 风格 Badge
class IOSBadge extends StatelessWidget {
  final String? text;
  final Color? color;
  final bool showDot;

  const IOSBadge({super.key, this.text, this.color, this.showDot = false});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final badgeColor = color ?? tokens.primary;

    if (showDot) {
      return Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: badgeColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text ?? '',
        style: TextStyle(
          color: _contrastingInk(badgeColor),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

Color _contrastingInk(Color background) =>
    background.computeLuminance() > 0.179 ? Colors.black : Colors.white;

// ============================================================================
// iOS 风格空状态
// ============================================================================

/// iOS 风格空状态视图
class IOSEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? buttonText;
  final VoidCallback? onButtonPressed;

  const IOSEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.buttonText,
    this.onButtonPressed,
  });

  @override
  Widget build(BuildContext context) {
    return AppStatusPanel(
      icon: icon,
      title: title,
      message: subtitle,
      children: [
        if (buttonText != null && onButtonPressed != null) ...[
          const SizedBox(height: AppSpacing.lg),
          IOSFilledButton(label: buttonText!, onPressed: onButtonPressed),
        ],
      ],
    );
  }
}

// ============================================================================
// iOS 风格加载指示器
// ============================================================================

/// iOS 风格全屏加载
class IOSLoadingOverlay extends StatelessWidget {
  final String? message;

  const IOSLoadingOverlay({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);

    return Container(
      color: Colors.black26,
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: tokens.tertiaryBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CupertinoActivityIndicator(radius: 14),
              if (message != null) ...[
                const SizedBox(height: 16),
                Text(
                  message!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.subtitleText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// iOS 风格分段控制器
// ============================================================================

/// iOS 风格分段控制器
class IOSSegmentedControl<T extends Object> extends StatelessWidget {
  final Map<T, String> segments;
  final T selectedValue;
  final ValueChanged<T> onValueChanged;

  const IOSSegmentedControl({
    super.key,
    required this.segments,
    required this.selectedValue,
    required this.onValueChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CupertinoSlidingSegmentedControl<T>(
      backgroundColor: scheme.surfaceContainer,
      thumbColor: scheme.surface,
      groupValue: selectedValue,
      onValueChanged: (value) {
        if (value != null) {
          onValueChanged(value);
        }
      },
      children: segments.map(
        (key, value) => MapEntry(
          key,
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              widthFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Text(
                  value,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: key == selectedValue
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: key == selectedValue
                        ? FontWeight.w700
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// iOS 风格底部操作表
// ============================================================================

/// 显示 iOS 风格操作表
Future<T?> showIOSActionSheet<T>({
  required BuildContext context,
  String? title,
  String? message,
  required List<IOSActionSheetAction<T>> actions,
  IOSActionSheetAction<T>? cancelAction,
}) {
  final tokens = AppColorTokens.of(context);

  return showCupertinoModalPopup<T>(
    context: context,
    builder: (context) => CupertinoActionSheet(
      title: title != null ? Text(title) : null,
      message: message != null ? Text(message) : null,
      actions: actions.map((action) {
        return CupertinoActionSheetAction(
          isDestructiveAction: action.isDestructive,
          onPressed: () => Navigator.of(context).pop(action.value),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              if (action.icon != null)
                Icon(
                  action.icon,
                  size: 22,
                  color: action.isDestructive ? tokens.error : tokens.primary,
                ),
              Text(action.label, textAlign: TextAlign.center),
            ],
          ),
        );
      }).toList(),
      cancelButton: cancelAction != null
          ? CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop(cancelAction.value),
              child: Text(cancelAction.label),
            )
          : CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
    ),
  );
}

/// 操作表项
class IOSActionSheetAction<T> {
  final String label;
  final T value;
  final IconData? icon;
  final bool isDestructive;

  const IOSActionSheetAction({
    required this.label,
    required this.value,
    this.icon,
    this.isDestructive = false,
  });
}
