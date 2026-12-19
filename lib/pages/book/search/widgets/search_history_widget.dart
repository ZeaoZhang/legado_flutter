import 'package:flutter/material.dart';

/// 搜索历史组件
class SearchHistoryWidget extends StatelessWidget {
  final List<String> history;
  final Function(String) onHistoryTap;
  final Function(String) onHistoryDelete;
  final VoidCallback onClearAll;

  const SearchHistoryWidget({
    super.key,
    required this.history,
    required this.onHistoryTap,
    required this.onHistoryDelete,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('搜索历史', style: theme.textTheme.titleMedium),
              ),
            ),
            TextButton(
              onPressed: onClearAll,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('清空'),
            ),
          ],
        ),
        for (final keyword in history) ...[
          const Divider(height: 1),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => onHistoryTap(keyword),
                  style: TextButton.styleFrom(
                    alignment: AlignmentDirectional.centerStart,
                    foregroundColor: theme.colorScheme.onSurface,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  child: Text(keyword),
                ),
              ),
              IconButton(
                tooltip: '删除搜索记录：$keyword',
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                onPressed: () => onHistoryDelete(keyword),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
