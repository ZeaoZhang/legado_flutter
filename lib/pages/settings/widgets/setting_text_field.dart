import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Text field setting widget
class SettingTextField extends StatefulWidget {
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
  State<SettingTextField> createState() => _SettingTextFieldState();
}

class _SettingTextFieldState extends State<SettingTextField> {
  late TextEditingController _controller;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(SettingTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && !_isEditing) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onEditingComplete() {
    setState(() {
      _isEditing = false;
    });
    widget.onChanged(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = AppColorTokens.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (widget.leading != null) ...[
                SizedBox(width: 28, child: Center(child: widget.leading)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: widget.enabled
                            ? null
                            : colorScheme.onSurface.withValues(alpha: 0.38),
                      ),
                    ),
                    if (widget.subtitle != null)
                      Text(
                        widget.subtitle!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: widget.enabled
                              ? tokens.subtitleText
                              : colorScheme.onSurface.withValues(alpha: 0.38),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: widget.title,
            child: TextField(
              controller: _controller,
              enabled: widget.enabled,
              keyboardType: widget.keyboardType,
              maxLines: widget.maxLines,
              decoration: InputDecoration(
                hintText: widget.hint,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              onChanged: (value) {
                setState(() {
                  _isEditing = true;
                });
              },
              onSubmitted: (value) => _onEditingComplete(),
            ),
          ),
        ],
      ),
    );
  }
}
