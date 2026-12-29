import 'package:flutter/material.dart';

/// 缓存管理和设置共用操作范围、确认提示和实际清理结果。
Future<void> confirmCacheCleanup(
  BuildContext context, {
  required Future<int> Function() clear,
  required String? Function()? readError,
  int? olderThanDays,
  String? bookName,
}) async {
  final message = switch ((bookName, olderThanDays)) {
    (final String name, _) => '确定要清理《$name》的所有缓存吗？',
    (_, final int days) => '将删除 $days 天前的章节缓存，确定继续吗？',
    _ => '确定要清理所有缓存吗？此操作不可恢复。',
  };
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('确认清理'),
      scrollable: true,
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(dialog).colorScheme.error,
          ),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final count = await clear();
  if (!context.mounted) return;
  final empty = olderThanDays == null ? '暂无缓存文件' : '没有需要清理的旧缓存';
  final result = readError?.call() ?? (count > 0 ? '已清理 $count 个缓存文件' : empty);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
}
