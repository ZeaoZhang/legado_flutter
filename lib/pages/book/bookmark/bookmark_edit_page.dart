import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:legado_ios/models/bookmark.dart';

/// 书签编辑页面
class BookmarkEditPage extends StatefulWidget {
  final Bookmark bookmark;

  const BookmarkEditPage({super.key, required this.bookmark});

  @override
  State<BookmarkEditPage> createState() => _BookmarkEditPageState();
}

class _BookmarkEditPageState extends State<BookmarkEditPage> {
  late TextEditingController _contentController;

  @override
  void initState() {
    super.initState();
    _contentController = TextEditingController(text: widget.bookmark.content);
  }

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  /// 保存书签
  void _saveBookmark() {
    final updatedBookmark = widget.bookmark.copyWith(
      content: _contentController.text.trim(),
      // 如果支持颜色标记，可以在这里添加
    );

    Navigator.pop(context, updatedBookmark);
  }

  /// 构建章节信息卡片
  Widget _buildChapterInfoCard() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '章节信息',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            _buildInfoRow(
              Icons.book,
              '章节',
              widget.bookmark.chapterName.trim().isEmpty
                  ? '第 ${widget.bookmark.chapterIndex + 1} 章'
                  : widget.bookmark.chapterName,
            ),
            const SizedBox(height: 8),
            _buildInfoRow(
              Icons.location_on,
              '位置',
              widget.bookmark.chapterPos == 0 ? '章节开头' : '第 ${widget.bookmark.chapterPos + 1} 个字符',
            ),
            const SizedBox(height: 8),
            _buildInfoRow(
              Icons.access_time,
              '创建时间',
              widget.bookmark.formattedTime,
            ),
            if (widget.bookmark.bookText.isNotEmpty) ...[
              const Divider(height: 24),
              Text(
                '内容摘要',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.bookmark.getDisplayText(200),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    color: colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 构建信息行
  Widget _buildInfoRow(IconData icon, String label, String value) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: muted),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 构建备注编辑区域
  Widget _buildNotesSection() {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '备注',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contentController,
              onChanged: (_) => setState(() {}),
              minLines: 5,
              maxLines: 8,
              maxLength: 200,
              decoration: const InputDecoration(
                hintText: '在这里添加备注...',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.all(12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return PopScope(
      canPop: _contentController.text.trim() == widget.bookmark.content.trim(),
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await confirmDiscardAndPop(context, '未保存的书签备注将丢失。');
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('编辑书签'),
          leading: IconButton(
            tooltip: '取消编辑',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          actions: [
            TextButton(
              onPressed: _saveBookmark,
              child: Text(
                '保存',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildChapterInfoCard(),
              _buildNotesSection(),
              // _buildColorPicker(), // 可选：如果需要颜色标记功能
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
