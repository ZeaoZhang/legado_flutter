import 'package:flutter/material.dart';

/// 字体预览文本组件
class FontPreviewText extends StatelessWidget {
  const FontPreviewText({
    super.key,
    required this.fontFamily,
    this.previewText,
    this.fontSize = 16,
    this.maxLines,
  });

  /// 字体族名
  final String fontFamily;

  /// 预览文本（为null时使用默认预览文本）
  final String? previewText;

  /// 字体大小
  final double fontSize;

  /// 最大行数
  final int? maxLines;

  /// 默认预览文本
  static const Map<String, String> defaultPreviewTexts = <String, String>{
    'zh': '永字八法\n横竖撇捺点折钩提\n一二三四五六七八九十',
    'en':
        'The quick brown fox jumps over the lazy dog\n'
        'ABCDEFGHIJKLMNOPQRSTUVWXYZ\n'
        'abcdefghijklmnopqrstuvwxyz\n'
        '0123456789',
    'mixed':
        '永字八法 The Quick Brown Fox\n'
        '横竖撇捺 ABCDEFGHIJKLM\n'
        '一二三四五 0123456789',
    'numbers': '0123456789',
    'punctuation':
        ',.;:!?()[]{}""'
        '—-',
  };

  @override
  Widget build(BuildContext context) {
    final String text = previewText ?? defaultPreviewTexts['zh']!;

    return Text(
      text,
      style: TextStyle(fontFamily: fontFamily, fontSize: fontSize, height: 1.5),
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.ellipsis : null,
    );
  }
}

/// 多语言字体预览组件
class MultiLanguagePreview extends StatelessWidget {
  const MultiLanguagePreview({
    super.key,
    required this.fontFamily,
    this.fontSize = 16,
  });

  /// 字体族名
  final String fontFamily;

  /// 字体大小
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // 中文预览
        _buildSection(
          context,
          '中文',
          FontPreviewText.defaultPreviewTexts['zh']!,
        ),
        const SizedBox(height: 16),

        // 英文预览
        _buildSection(
          context,
          'English',
          FontPreviewText.defaultPreviewTexts['en']!,
        ),
        const SizedBox(height: 16),

        // 混合预览
        _buildSection(
          context,
          '混合 Mixed',
          FontPreviewText.defaultPreviewTexts['mixed']!,
        ),
      ],
    );
  }

  /// 构建预览区块
  Widget _buildSection(BuildContext context, String title, String text) {
    final ThemeData theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.primaryColor,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.dividerColor),
          ),
          child: FontPreviewText(
            fontFamily: fontFamily,
            previewText: text,
            fontSize: fontSize,
          ),
        ),
      ],
    );
  }
}

/// 字体大小预览组件
class FontSizePreview extends StatelessWidget {
  const FontSizePreview({
    super.key,
    required this.fontFamily,
    this.previewText,
  });

  /// 字体族名
  final String fontFamily;

  /// 预览文本
  final String? previewText;

  /// 预览的字体大小列表
  static const List<double> fontSizes = <double>[
    12,
    14,
    16,
    18,
    20,
    24,
    28,
    32,
  ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String text = previewText ?? '永字八法 The Quick Brown Fox';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: fontSizes.map((double size) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool useCompactLayout = constraints.maxWidth < 280;
              final sizeLabel = Text(
                '${size.toInt()}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.textTheme.bodySmall?.color?.withValues(
                    alpha: 0.6,
                  ),
                ),
              );
              final preview = FontPreviewText(
                fontFamily: fontFamily,
                previewText: text,
                fontSize: size,
                maxLines: useCompactLayout ? 2 : 1,
              );

              if (useCompactLayout) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    sizeLabel,
                    const SizedBox(height: 6),
                    preview,
                  ],
                );
              }

              return Row(
                children: <Widget>[
                  // 字体大小标签
                  SizedBox(width: 48, child: sizeLabel),
                  const SizedBox(width: 12),

                  // 预览文本
                  Expanded(child: preview),
                ],
              );
            },
          ),
        );
      }).toList(),
    );
  }
}
