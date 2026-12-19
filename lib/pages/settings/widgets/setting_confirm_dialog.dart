import 'package:flutter/cupertino.dart';

/// iOS 风格确认对话框
/// 用于危险操作的确认
class SettingConfirmDialog extends StatelessWidget {
  final String title;
  final String content;
  final String? confirmText;
  final String? cancelText;
  final bool isDangerous;

  const SettingConfirmDialog({
    super.key,
    required this.title,
    required this.content,
    this.confirmText,
    this.cancelText,
    this.isDangerous = false,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(content),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelText ?? '取消'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: isDangerous,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmText ?? '确定'),
        ),
      ],
    );
  }

  /// 显示确认对话框
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String content,
    String? confirmText,
    String? cancelText,
    bool isDangerous = false,
  }) async {
    final result = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => SettingConfirmDialog(
        title: title,
        content: content,
        confirmText: confirmText,
        cancelText: cancelText,
        isDangerous: isDangerous,
      ),
    );
    return result ?? false;
  }
}
