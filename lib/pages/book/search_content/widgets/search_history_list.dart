import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 搜索历史列表
class SearchHistoryList extends StatelessWidget {
  final List<String> history;
  final Function(String) onHistoryTap;
  final Function(String) onHistoryDelete;
  final VoidCallback onClearAll;

  const SearchHistoryList({
    super.key,
    required this.history,
    required this.onHistoryTap,
    required this.onHistoryDelete,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) {
      return const IOSEmptyState(
        icon: Icons.history,
        title: '暂无搜索历史',
        subtitle: '输入关键词搜索书籍内容',
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('搜索历史', style: Theme.of(context).textTheme.titleMedium),
              TextButton.icon(
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      scrollable: true,
                      title: const Text('清空书内搜索历史？'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('清空'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true && context.mounted) onClearAll();
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('清空'),
              ),
            ],
          ),
        ),
        for (final keyword in history) _buildHistoryItem(context, keyword),
      ],
    );
  }

  /// 历史项
  Widget _buildHistoryItem(BuildContext context, String keyword) {
    final theme = Theme.of(context);

    return Dismissible(
      key: Key(keyword),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        color: theme.colorScheme.error,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (direction) {
        onHistoryDelete(keyword);
      },
      child: ListTile(
        leading: Icon(Icons.schedule, color: theme.hintColor),
        title: Text(keyword, style: const TextStyle(fontSize: 15)),
        trailing: IconButton(
          tooltip: '删除搜索记录：$keyword',
          icon: const Icon(Icons.close),
          onPressed: () => onHistoryDelete(keyword),
        ),
        onTap: () => onHistoryTap(keyword),
      ),
    );
  }
}
