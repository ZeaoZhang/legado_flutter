import 'package:flutter/material.dart';

/// 漫画页码指示器
class MangaPageIndicator extends StatelessWidget {
  const MangaPageIndicator({
    required this.currentPage,
    required this.totalPages,
    required this.chapterName,
    required this.currentChapter,
    required this.totalChapters,
    required this.showChapterName,
    required this.showProgressRatio,
    super.key,
  });

  final int currentPage;
  final int totalPages;
  final String chapterName;
  final int currentChapter;
  final int totalChapters;
  final bool showChapterName;
  final bool showProgressRatio;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        _buildIndicatorText(),
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
    );
  }

  String _buildIndicatorText() {
    final StringBuffer buffer = StringBuffer();

    if (showChapterName) {
      buffer.write(chapterName);
      buffer.write(' ');
    }

    // 页码信息
    buffer.write('${currentPage + 1}/$totalPages');
    buffer.write(' ');

    // 章节信息
    buffer.write('${currentChapter + 1}/$totalChapters');

    if (showProgressRatio) {
      buffer.write(' ');
      buffer.write(_calculateProgress());
    }

    return buffer.toString();
  }

  String _calculateProgress() {
    if (totalChapters == 0 || totalPages == 0) {
      return '0.0%';
    }

    final double progress =
        (currentChapter / totalChapters) +
        (1.0 / totalChapters * (currentPage + 1) / totalPages);

    final String percentStr = (progress * 100).toStringAsFixed(1);
    return '$percentStr%';
  }
}
