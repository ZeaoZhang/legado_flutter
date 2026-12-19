import 'package:flutter/material.dart';

/// Called after a dirty form prevented a back navigation.
Future<void> confirmDiscardAndPop(BuildContext context, String message) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('放弃修改？'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('继续编辑'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          child: const Text('放弃修改'),
        ),
      ],
    ),
  );
  if (discard == true &&
      context.mounted &&
      ModalRoute.isCurrentOf(context) == true) {
    Navigator.of(context).pop();
  }
}
