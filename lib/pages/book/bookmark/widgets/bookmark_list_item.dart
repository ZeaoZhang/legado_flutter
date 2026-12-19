import 'package:flutter/material.dart';
import 'package:legado_ios/models/bookmark.dart';

/// 书签列表项组件
class BookmarkListItem extends StatelessWidget {
  final Bookmark bookmark;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const BookmarkListItem({
    super.key,
    required this.bookmark,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
    required this.onEdit,
    required this.onDelete,
  });

  /// 获取章节序号的显示文本
  String get _chapterNumber => '${bookmark.chapterIndex + 1}';

  /// 构建章节序号圆圈
  Widget _buildChapterBadge(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return CircleAvatar(
      radius: 20,
      backgroundColor: primaryColor,
      child: Text(
        _chapterNumber,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  /// 构建书签内容
  Widget _buildContent(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 章节标题
          Text(
            '第${bookmark.chapterIndex + 1}章 ${bookmark.chapterName}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),

          // 内容摘要
          if (bookmark.bookText.isNotEmpty)
            Text(
              bookmark.getDisplayText(50),
              style: TextStyle(
                fontSize: 14,
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          const SizedBox(height: 6),

          // 底部信息行
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(bookmark.formattedTime,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
              if (bookmark.hasContent)
                Text('有备注', style: TextStyle(fontSize: 12, color: colors.primary)),
            ],
          ),
        ],
      ),
    );
  }

  /// 构建操作按钮
  Widget _buildActions() {
    if (isSelectionMode) {
      return Checkbox(value: isSelected, onChanged: (_) => onTap());
    }

    return PopupMenuButton<String>(
      tooltip: '书签操作',
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        switch (value) {
          case 'edit':
            onEdit();
            break;
          case 'delete':
            onDelete();
            break;
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'edit',
          child: Row(
            children: [
              Icon(Icons.edit, size: 20),
              SizedBox(width: 8),
              Text('编辑'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete, size: 20, color: Colors.red),
              SizedBox(width: 8),
              Text('删除', style: TextStyle(color: Colors.red)),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: Key(bookmark.time.toString()),
      direction: isSelectionMode
          ? DismissDirection.none
          : DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Colors.red,
        child: const Icon(Icons.delete, color: Colors.white, size: 28),
      ),
      confirmDismiss: (direction) async {
        return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认删除'),
            content: Text('确定要删除书签 "${bookmark.chapterName}" 吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('删除', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        );
      },
      onDismissed: (direction) {
        onDelete();
      },
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        elevation: isSelected ? 4 : 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: isSelected
              ? BorderSide(color: Theme.of(context).primaryColor, width: 2)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildChapterBadge(context),
                const SizedBox(width: 12),
                _buildContent(context),
                _buildActions(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
