import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Lets the reader compare the TOCs and choose the chapter before migration.
class ChapterAlignmentReview extends StatefulWidget {
  const ChapterAlignmentReview({
    super.key,
    required this.alignment,
    required this.targetSourceName,
  });

  final ChapterAlignment alignment;
  final String targetSourceName;

  @override
  State<ChapterAlignmentReview> createState() => _ChapterAlignmentReviewState();
}

class _ChapterAlignmentReviewState extends State<ChapterAlignmentReview> {
  late int _selected = widget.alignment.suggestedIndex;

  Future<void> _chooseChapter() async {
    final chapters = widget.alignment.chapters;
    final index = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('选择新源章节'),
        content: SizedBox(
          width: 360,
          height: MediaQuery.sizeOf(context).height * 0.45,
          child: ListView.builder(
            itemCount: chapters.length,
            itemBuilder: (context, index) => ListTile(
              selected: index == _selected,
              title: Text('${index + 1} · ${chapters[index].title}'),
              onTap: () => Navigator.pop(context, index),
            ),
          ),
        ),
      ),
    );
    if (mounted && index != null) setState(() => _selected = index);
  }

  @override
  Widget build(BuildContext context) {
    final alignment = widget.alignment;
    final old = alignment.oldBook;
    final chapters = alignment.chapters;
    final changedSelection = _selected != alignment.suggestedIndex;
    final weakSuggestion =
        !changedSelection &&
        (alignment.match == ChapterMatch.sameIndex ||
            alignment.match == ChapterMatch.first);
    String? titleAt(int index) =>
        index < 0 || index >= chapters.length ? null : chapters[index].title;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final oldSource = old.originName.trim().isNotEmpty
        ? old.originName
        : old.origin == 'local'
        ? '本地导入'
        : old.origin;
    final explanation = changedSelection
        ? '已手动选章，将从所选章节开头阅读。'
        : switch (alignment.match) {
            ChapterMatch.title => '已找到同名章节，将从章首阅读。',
            ChapterMatch.sameNumber => '已找到相同章号，将从章首阅读。',
            ChapterMatch.sameIndex => '未匹配章名或章号。请核对目录位置，确认后将从该章开头阅读。',
            ChapterMatch.first => '未匹配阅读位置。请确认是否从目标书源的起始章节开头阅读。',
          };

    return AlertDialog(
      title: const Text('确认换源'),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _chapterContext(
              context,
              '当前书源 · $oldSource',
              old.durChapterIndex,
              alignment.oldTitle ?? '章名未知',
              previous: alignment.previousOldTitle,
              next: alignment.nextOldTitle,
            ),
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _chapterContext(
                  context,
                  '切换到 · ${widget.targetSourceName}',
                  _selected,
                  chapters[_selected].title,
                  previous: titleAt(_selected - 1),
                  next: titleAt(_selected + 1),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              explanation,
              style: theme.textTheme.bodySmall?.copyWith(
                color: weakSuggestion ? colors.error : colors.onSurfaceVariant,
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.only(right: 8),
                ),
                onPressed: _chooseChapter,
                icon: const Icon(CupertinoIcons.list_bullet, size: 17),
                label: const Text('改选章节'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (ModalRoute.of(context)?.isCurrent == true) {
              Navigator.pop(context, _selected);
            }
          },
          child: Text(weakSuggestion ? '确认此位置并切换' : '确认切换'),
        ),
      ],
    );
  }

  Widget _chapterContext(
    BuildContext context,
    String source,
    int index,
    String title, {
    String? previous,
    String? next,
  }) {
    final theme = Theme.of(context);
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(source, style: secondaryStyle),
        const SizedBox(height: 4),
        Text(
          '目录第 ${index + 1} 项 · $title',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (previous != null || next != null) const SizedBox(height: 5),
        if (previous != null)
          Text(
            '上一章 · $previous',
            style: secondaryStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (next != null)
          Text(
            '下一章 · $next',
            style: secondaryStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

/// 章节对齐确认对话框
class ChapterAlignmentDialog extends StatelessWidget {
  final String oldChapterTitle;
  final String newChapterTitle;
  final int oldChapterIndex;
  final int newChapterIndex;
  final double confidence;
  final VoidCallback onConfirm;
  final VoidCallback? onCancel;

  const ChapterAlignmentDialog({
    super.key,
    required this.oldChapterTitle,
    required this.newChapterTitle,
    required this.oldChapterIndex,
    required this.newChapterIndex,
    required this.confidence,
    required this.onConfirm,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.format_align_center, color: colorScheme.primary),
          const SizedBox(width: 8),
          const Text('章节对齐确认'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 说明文本
            Text(
              '系统已自动为您匹配新书源的阅读进度，请确认是否正确：',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.textTheme.bodyMedium?.color?.withValues(
                  alpha: 0.8,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // 当前章节
            _buildChapterInfo(
              context,
              label: '当前章节',
              chapterTitle: oldChapterTitle,
              chapterIndex: oldChapterIndex,
              color: colorScheme.secondary,
            ),

            const SizedBox(height: 16),

            // 对齐指示器
            Center(
              child: Column(
                children: [
                  Icon(
                    Icons.arrow_downward,
                    color: theme.iconTheme.color?.withValues(alpha: 0.4),
                    size: 32,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '对齐',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.textTheme.bodySmall?.color?.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 新章节
            _buildChapterInfo(
              context,
              label: '新书源章节',
              chapterTitle: newChapterTitle,
              chapterIndex: newChapterIndex,
              color: colorScheme.primary,
            ),

            const SizedBox(height: 20),

            // 匹配置信度
            _buildConfidenceIndicator(context),

            const SizedBox(height: 12),

            // 警告提示
            if (confidence < 0.8)
              Builder(
                builder: (context) {
                  final warningColor = AppColorTokens.of(context).warning;
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: warningColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: warningColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: warningColor,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '匹配置信度较低，请手动确认章节是否正确',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: warningColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: onCancel ?? () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.of(context).pop();
            onConfirm();
          },
          child: const Text('确认切换'),
        ),
      ],
    );
  }

  /// 构建章节信息卡片
  Widget _buildChapterInfo(
    BuildContext context, {
    required String label,
    required String chapterTitle,
    required int chapterIndex,
    required Color color,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标签
          Row(
            children: [
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 章节索引
          Text(
            '第 ${chapterIndex + 1} 章',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 4),

          // 章节标题
          Text(
            chapterTitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  /// 构建置信度指示器
  Widget _buildConfidenceIndicator(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final colorTokens = AppColorTokens.of(context);

    // 根据置信度选择颜色
    Color confidenceColor;
    IconData confidenceIcon;
    String confidenceText;

    if (confidence >= 0.9) {
      confidenceColor = colorTokens.success;
      confidenceIcon = Icons.check_circle;
      confidenceText = '高';
    } else if (confidence >= 0.8) {
      confidenceColor = colorScheme.primary;
      confidenceIcon = Icons.check_circle_outline;
      confidenceText = '中';
    } else if (confidence >= 0.7) {
      confidenceColor = colorTokens.warning;
      confidenceIcon = Icons.error_outline;
      confidenceText = '低';
    } else {
      confidenceColor = colorTokens.error;
      confidenceIcon = Icons.cancel_outlined;
      confidenceText = '很低';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: confidenceColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: confidenceColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(confidenceIcon, color: confidenceColor, size: 20),
          const SizedBox(width: 8),
          Text(
            '匹配置信度：',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$confidenceText (${(confidence * 100).toStringAsFixed(1)}%)',
            style: theme.textTheme.bodySmall?.copyWith(
              color: confidenceColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Spacer(),
          // 进度条
          Expanded(
            flex: 2,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: confidence,
                backgroundColor: confidenceColor.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation<Color>(confidenceColor),
                minHeight: 6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 显示对话框的静态方法
  static Future<bool?> show(
    BuildContext context, {
    required String oldChapterTitle,
    required String newChapterTitle,
    required int oldChapterIndex,
    required int newChapterIndex,
    required double confidence,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ChapterAlignmentDialog(
        oldChapterTitle: oldChapterTitle,
        newChapterTitle: newChapterTitle,
        oldChapterIndex: oldChapterIndex,
        newChapterIndex: newChapterIndex,
        confidence: confidence,
        onConfirm: () => Navigator.of(context).pop(true),
        onCancel: () => Navigator.of(context).pop(false),
      ),
    );
  }
}
