import 'package:flutter/material.dart';

/// A dropdown that collapses into a static field when there is only one
/// selectable option left.
class AdaptiveDropdownFormField<T> extends StatelessWidget {
  final T? initialValue;
  final InputDecoration decoration;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final FormFieldValidator<T>? validator;
  final AutovalidateMode? autovalidateMode;
  final bool isExpanded;
  final bool enabled;
  final String emptyText;
  final String? Function(T? value)? displayTextBuilder;

  const AdaptiveDropdownFormField({
    super.key,
    this.initialValue,
    required this.decoration,
    required this.items,
    this.onChanged,
    this.validator,
    this.autovalidateMode,
    this.isExpanded = false,
    this.enabled = true,
    this.emptyText = '暂无可选项',
    this.displayTextBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final selectableItems = items
        .where((item) => item.enabled)
        .toList(growable: false);
    final canShowDropdown =
        enabled && onChanged != null && selectableItems.length > 1;

    if (canShowDropdown) {
      return DropdownButtonFormField<T>(
        initialValue: initialValue,
        decoration: decoration,
        items: items,
        onChanged: onChanged,
        validator: validator,
        autovalidateMode: autovalidateMode,
        isExpanded: isExpanded,
      );
    }

    final fallbackValue =
        initialValue ??
        (selectableItems.length == 1 ? selectableItems.first.value : null);
    final displayText =
        displayTextBuilder?.call(fallbackValue) ??
        _resolveItemText(
          fallbackValue,
          fallbackText: selectableItems.length == 1
              ? _extractItemText(selectableItems.first)
              : null,
        ) ??
        emptyText;

    return FormField<T>(
      initialValue: fallbackValue,
      validator: validator,
      autovalidateMode: autovalidateMode,
      builder: (state) {
        final theme = Theme.of(context);
        final hasSelectableItems = selectableItems.isNotEmpty;

        return InputDecorator(
          isEmpty: displayText.isEmpty,
          decoration: decoration.copyWith(errorText: state.errorText),
          child: Text(
            displayText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: hasSelectableItems
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      },
    );
  }

  String? _resolveItemText(T? value, {String? fallbackText}) {
    for (final item in items) {
      if (item.value == value) {
        return _extractItemText(item) ?? fallbackText;
      }
    }
    return fallbackText;
  }

  String? _extractItemText(DropdownMenuItem<T> item) {
    final child = item.child;
    if (child is Text) {
      return child.data ?? child.textSpan?.toPlainText();
    }
    return null;
  }
}
