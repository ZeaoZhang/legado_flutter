import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// iOS 风格下拉选择设置项
class SettingDropdown<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final bool enabled;

  const SettingDropdown({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    required this.items,
    this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final selectableItemCount = items.where((item) => item.enabled).length;
    final canOpenPicker =
        enabled && onChanged != null && selectableItemCount > 1;

    // 找到当前选中项的文本
    String? selectedText;
    for (final item in items) {
      if (item.value == value) {
        final child = item.child;
        if (child is Text) {
          selectedText = child.data;
        }
        break;
      }
    }

    return IOSListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: selectedText == null || selectedText.isEmpty
          ? null
          : Text(
              selectedText,
              textAlign: TextAlign.end,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: tokens.subtitleText),
            ),
      onTap: canOpenPicker ? () => _showPicker(context) : null,
    );
  }

  void _showPicker(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showCupertinoModalPopup<T>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(title, textAlign: TextAlign.center),
        actions: items.where((item) => item.enabled).map((item) {
          final isSelected = item.value == value;
          String? itemText;
          if (item.child is Text) {
            itemText = (item.child as Text).data;
          }

          return CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              onChanged?.call(item.value);
            },
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (isSelected)
                  Icon(
                    CupertinoIcons.checkmark,
                    size: 18,
                    color: tokens.primary,
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.62,
                  ),
                  child: Text(
                    itemText ?? '',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected
                          ? tokens.primary
                          : (isDark ? Colors.white : Colors.black),
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }
}
