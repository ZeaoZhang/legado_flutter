import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/book_info_provider.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';

import 'package:legado_ios/pages/book/info/widgets/book_info_section.dart';

class BookSourceInfo extends StatelessWidget {
  final Book book;
  final BookSource? bookSource;

  const BookSourceInfo({super.key, required this.book, this.bookSource});

  @override
  Widget build(BuildContext context) {
    if (book.origin == 'local') return const SizedBox.shrink();
    return BookInfoSection(
      title: '书源信息',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoSection(context),
          if (bookSource != null && SourceCredentialStore.canLogin(bookSource!))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: LoginButtonWidget(
                bookSource: bookSource!,
                onLoginSuccess: () => context
                    .read<BookInfoProvider>()
                    .retryLoginBlockedRequest(bookSource!.bookSourceUrl),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfoSection(BuildContext context) {
    final items = <_InfoItem>[];

    // 书源名称
    items.add(
      _InfoItem(
        icon: CupertinoIcons.globe,
        label: '书源名称',
        value: bookSource?.bookSourceName ?? book.originName,
      ),
    );

    // 书源地址
    items.add(
      _InfoItem(
        icon: CupertinoIcons.link,
        label: '书源地址',
        value: book.origin,
        canCopy: true,
      ),
    );

    // 书籍地址
    items.add(
      _InfoItem(
        icon: CupertinoIcons.book,
        label: '书籍地址',
        value: book.bookUrl,
        canCopy: true,
      ),
    );

    // 最后检查时间
    if (book.lastCheckTime > 0) {
      items.add(
        _InfoItem(
          icon: CupertinoIcons.clock,
          label: '最后检查',
          value: _formatCheckTime(book.lastCheckTime),
        ),
      );
    }

    // 新章节数量
    if (book.lastCheckCount > 0) {
      items.add(
        _InfoItem(
          icon: CupertinoIcons.sparkles,
          label: '新章节',
          value: '${book.lastCheckCount} 章',
          isHighlight: true,
        ),
      );
    }

    // 书源权重
    if (bookSource != null && bookSource!.weight > 0) {
      items.add(
        _InfoItem(
          icon: CupertinoIcons.star_fill,
          label: '书源权重',
          value: '${bookSource!.weight}',
        ),
      );
    }

    return Column(
      children: items.asMap().entries.map((entry) {
        final index = entry.key;
        final item = entry.value;
        final isLast = index == items.length - 1;

        return _buildInfoRow(context, item, showDivider: !isLast);
      }).toList(),
    );
  }

  Widget _buildInfoRow(
    BuildContext context,
    _InfoItem item, {
    required bool showDivider,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(item.icon, size: 16, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.value,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: item.isHighlight ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ),
            ),
            if (item.canCopy) ...[
              const SizedBox(width: 8),
              Icon(
                CupertinoIcons.doc_on_doc,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.canCopy)
          Semantics(
            button: true,
            hint: '复制到剪贴板',
            child: InkWell(
              onTap: () => _copyToClipboard(context, item.value),
              child: content,
            ),
          )
        else
          content,
        if (showDivider) Divider(height: 1, color: colors.outlineVariant),
      ],
    );
  }

  /// 复制到剪贴板
  void _copyToClipboard(BuildContext context, String text) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: text));

    // 使用 iOS 风格提示
    showCupertinoModalPopup(
      context: context,
      builder: (context) => SafeArea(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: CupertinoColors.systemGrey6.resolveFrom(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Icon(
                  CupertinoIcons.checkmark_circle_fill,
                  size: 20,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                Text(
                  '已复制到剪贴板',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    color: CupertinoColors.label.resolveFrom(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // 自动关闭
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    });
  }

  /// 格式化检查时间
  String _formatCheckTime(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inMinutes < 1) {
      return '刚刚';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}分钟前';
    } else if (difference.inDays < 1) {
      return '${difference.inHours}小时前';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}天前';
    } else {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
  }
}

/// 信息项模型
class _InfoItem {
  final IconData icon;
  final String label;
  final String value;
  final bool canCopy;
  final bool isHighlight;

  _InfoItem({
    required this.icon,
    required this.label,
    required this.value,
    this.canCopy = false,
    this.isHighlight = false,
  });
}
