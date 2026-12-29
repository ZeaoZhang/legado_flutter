import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 文本值在弹窗中编辑，返回或取消时保留原值。
class SettingTextField extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final String? hint;
  final TextInputType? keyboardType;
  final int? maxLines;
  final String? Function(String?)? validator;

  const SettingTextField({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.hint,
    this.keyboardType,
    this.maxLines = 1,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return IOSListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      onTap: enabled ? () => _edit(context) : null,
    );
  }

  Future<void> _edit(BuildContext context) async {
    final field = GlobalKey<FormFieldState<String>>();
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void save() {
          final state = field.currentState;
          if (state != null && state.validate()) {
            Navigator.of(dialog).pop(state.value);
          }
        }

        return AlertDialog(
          scrollable: true,
          title: Text(title),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          content: SizedBox(
            width: 420,
            child: TextFormField(
              key: field,
              initialValue: value,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: keyboardType,
              textInputAction: TextInputAction.done,
              maxLines: maxLines,
              validator: validator,
              decoration: InputDecoration(
                hintText: hint,
                errorMaxLines: 3,
                border: const OutlineInputBorder(),
              ),
              onFieldSubmitted: (_) => save(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('取消'),
            ),
            FilledButton(onPressed: save, child: const Text('保存')),
          ],
        );
      },
    );
    if (context.mounted && result != null && result != value) {
      onChanged(result);
    }
  }
}
