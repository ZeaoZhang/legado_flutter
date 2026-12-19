import 'package:flutter/material.dart';

/// 阅读进度条
class ReadingProgressBar extends StatelessWidget {
  final int currentChapter;
  final int totalChapters;
  final int currentPage;
  final int totalPages;
  final Function(int chapterIndex)? onChapterChanged;
  final Function(int pageIndex)? onPageChanged;

  const ReadingProgressBar({
    super.key,
    required this.currentChapter,
    required this.totalChapters,
    required this.currentPage,
    required this.totalPages,
    this.onChapterChanged,
    this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.grey[900],
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildChapterProgress(context),
          const SizedBox(height: 12),
          _buildPageProgress(context),
          const SizedBox(height: 12),
          _buildProgressInfo(),
        ],
      ),
    );
  }

  Widget _buildChapterProgress(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final label = const Text(
              '章节进度',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            );
            final value = Text(
              '${currentChapter + 1}/$totalChapters',
              style: const TextStyle(color: Colors.white70),
            );

            if (constraints.maxWidth < 240) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [label, const SizedBox(height: 4), value],
              );
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [label, value],
            );
          },
        ),
        const SizedBox(height: 8),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: primaryColor,
            inactiveTrackColor: Colors.grey[700],
            thumbColor: primaryColor,
            overlayColor: primaryColor.withValues(alpha: 0.2),
          ),
          child: Slider(
            value: currentChapter.toDouble(),
            min: 0,
            max: (totalChapters - 1).toDouble(),
            divisions: totalChapters > 1 ? totalChapters - 1 : 1,
            onChanged: (value) {
              onChapterChanged?.call(value.round());
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPageProgress(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final label = const Text(
              '页面进度',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            );
            final value = Text(
              '${currentPage + 1}/$totalPages',
              style: const TextStyle(color: Colors.white70),
            );

            if (constraints.maxWidth < 240) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [label, const SizedBox(height: 4), value],
              );
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [label, value],
            );
          },
        ),
        const SizedBox(height: 8),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.green,
            inactiveTrackColor: Colors.grey[700],
            thumbColor: Colors.green,
            overlayColor: Colors.green.withValues(alpha: 0.2),
          ),
          child: Slider(
            value: currentPage.toDouble(),
            min: 0,
            max: (totalPages - 1).toDouble(),
            divisions: totalPages > 1 ? totalPages - 1 : 1,
            onChanged: (value) {
              onPageChanged?.call(value.round());
            },
          ),
        ),
      ],
    );
  }

  Widget _buildProgressInfo() {
    final chapterProgress = totalChapters > 0
        ? (currentChapter + 1) / totalChapters
        : 0.0;
    final pageProgress = totalPages > 0 ? (currentPage + 1) / totalPages : 0.0;

    return Builder(
      builder: (context) {
        final primaryColor = Theme.of(context).colorScheme.primary;
        final items = [
          _buildProgressItem(
            '章节进度',
            '${(chapterProgress * 100).toStringAsFixed(1)}%',
            primaryColor,
          ),
          _buildProgressItem(
            '页面进度',
            '${(pageProgress * 100).toStringAsFixed(1)}%',
            Colors.green,
          ),
          _buildProgressItem('总进度', _calculateOverallProgress(), Colors.orange),
        ];

        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 360) {
              final itemWidth = (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: items
                    .map((item) => SizedBox(width: itemWidth, child: item))
                    .toList(),
              );
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: items.map((item) => Flexible(child: item)).toList(),
            );
          },
        );
      },
    );
  }

  Widget _buildProgressItem(String label, String value, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  String _calculateOverallProgress() {
    if (totalChapters <= 0 || totalPages <= 0) return '0.0%';

    // 简化计算：假设每章页数相等
    final totalPagesEstimate = totalChapters * totalPages;
    final currentPagesEstimate = currentChapter * totalPages + currentPage + 1;
    final overallProgress = currentPagesEstimate / totalPagesEstimate;

    return '${(overallProgress * 100).toStringAsFixed(1)}%';
  }
}
