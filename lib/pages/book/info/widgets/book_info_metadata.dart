import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/book/info/widgets/book_info_section.dart';

class BookInfoMetadata extends StatelessWidget {
  const BookInfoMetadata({super.key, required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final local = book.origin == 'local';
    final chapter = book.latestChapterTitle?.trim();
    final tag = book.customTag?.trim();
    final items = <(String, String)>[
      if (chapter?.isNotEmpty == true) ('最新章节', chapter!),
      if (chapter?.isNotEmpty == true && book.latestChapterTime > 0)
        ('更新日期', _date(book.latestChapterTime)),
      ('来源', local ? '本地导入' : '在线书籍'),
      if (!local) ('检查更新', book.canUpdate ? '已开启' : '已关闭'),
      if (tag?.isNotEmpty == true) ('自定义标签', tag!),
    ];
    return BookInfoSection(
      title: '书籍信息',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelWidth =
              MediaQuery.textScalerOf(context).scale(14) * 5 + 16;
          final stacked = constraints.maxWidth - labelWidth < 125;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (label, value) in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: _labelStyle(theme)),
                            const SizedBox(height: 4),
                            Text(value, style: theme.textTheme.bodyMedium),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: labelWidth,
                              child: Text(label, style: _labelStyle(theme)),
                            ),
                            Expanded(
                              child: Text(
                                value,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                ),
            ],
          );
        },
      ),
    );
  }

  TextStyle? _labelStyle(ThemeData theme) => theme.textTheme.bodyMedium
      ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

  String _date(int millis) {
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final date = '${time.month} 月 ${time.day} 日';
    return time.year == DateTime.now().year ? date : '${time.year} 年 $date';
  }

  static String? displayKindOrNull(String? kind) {
    final normalized = kind
        ?.replaceAll(RegExp(r'[\r\n\u2028\u2029]+'), ' ')
        .trim();
    if (normalized == null || normalized.isEmpty) return null;

    // Some sources expose an internal category/id field as a bare number.
    if (RegExp(r'^\d{6,}$').hasMatch(normalized)) return null;
    return normalized;
  }
}
