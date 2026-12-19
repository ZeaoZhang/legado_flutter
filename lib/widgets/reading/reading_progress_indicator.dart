import 'package:flutter/material.dart';

/// 阅读进度指示器
class ReadingProgressIndicator extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final int currentChapter;
  final int totalChapters;
  final Color textColor;

  const ReadingProgressIndicator({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.currentChapter,
    required this.totalChapters,
    this.textColor = Colors.black,
  });

  @override
  Widget build(BuildContext context) {
    final safeTotalChapters = totalChapters > 0 ? totalChapters : 1;
    final safeTotalPages = totalPages > 0 ? totalPages : 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 180;
        final valueStyle = TextStyle(
          color: textColor.withValues(alpha: 0.88),
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

        return Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: compact ? 8 : 12,
            runSpacing: 2,
            children: [
              Text('$currentChapter/$safeTotalChapters', style: valueStyle),
              Text('$currentPage/$safeTotalPages', style: valueStyle),
            ],
          ),
        );
      },
    );
  }
}
