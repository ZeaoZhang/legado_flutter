import 'package:flutter/material.dart';
import 'package:legado_ios/models/bookmark.dart';

/// 快速添加书签对话框
class BookmarkAddDialog extends StatefulWidget {
  final Bookmark bookmark;

  const BookmarkAddDialog({super.key, required this.bookmark});

  @override
  State<BookmarkAddDialog> createState() => _BookmarkAddDialogState();

  /// 显示添加书签对话框
  static Future<Bookmark?> show(BuildContext context, Bookmark bookmark) {
    return showDialog<Bookmark>(
      context: context,
      builder: (context) => BookmarkAddDialog(bookmark: bookmark),
    );
  }
}

class _BookmarkAddDialogState extends State<BookmarkAddDialog> {
  late TextEditingController _contentController;

  @override
  void initState() {
    super.initState();
    _contentController = TextEditingController();
  }

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  /// 添加书签
  void _addBookmark() {
    final newBookmark = widget.bookmark.copyWith(
      content: _contentController.text.trim(),
      // 如果支持颜色标记，可以在这里添加
    );

    Navigator.pop(context, newBookmark);
  }

  /// 构建章节信息
  Widget _buildChapterInfo() {
    final colors = Theme.of(context).colorScheme;
    final primaryColor = colors.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.book, size: 20, color: primaryColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '第${widget.bookmark.chapterIndex + 1}章：${widget.bookmark.chapterName}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.location_on, size: 20, color: Colors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '位置：第 ${widget.bookmark.chapterPos} 字符',
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
        if (widget.bookmark.bookText.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              widget.bookmark.getDisplayText(100),
              style: TextStyle(
                fontSize: 13,
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }

  /// 构建备注输入框
  Widget _buildContentInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '备注（可选）',
          style: TextStyle(
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _contentController,
          minLines: 3,
          maxLines: 6,
          maxLength: 200,
          decoration: const InputDecoration(
            hintText: '在这里添加备注...',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.all(12),
            counterText: '',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加书签'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildChapterInfo(),
            const SizedBox(height: 16),
            _buildContentInput(),
            // const SizedBox(height: 16),
            // _buildColorPicker(), // 可选：如果需要颜色标记功能
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(onPressed: _addBookmark, child: const Text('添加')),
      ],
    );
  }
}
