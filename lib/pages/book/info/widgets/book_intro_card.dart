import 'package:flutter/material.dart';

import 'package:legado_ios/pages/book/info/widgets/book_info_section.dart';

class BookIntroCard extends StatefulWidget {
  final String? intro;
  final int maxLines;

  const BookIntroCard({super.key, this.intro, this.maxLines = 4});

  @override
  State<BookIntroCard> createState() => _BookIntroCardState();
}

class _BookIntroCardState extends State<BookIntroCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final intro = widget.intro?.trim();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = DefaultTextStyle.of(context).style.merge(
      theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant,
        height: 1.65,
      ),
    );

    return BookInfoSection(
      title: '简介',
      child: intro == null || intro.isEmpty
          ? Text('暂无简介', style: style)
          : LayoutBuilder(
              builder: (context, constraints) {
                final painter = TextPainter(
                  text: TextSpan(text: intro, style: style),
                  maxLines: widget.maxLines,
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  locale: Localizations.maybeLocaleOf(context),
                  ellipsis: '…',
                )..layout(maxWidth: constraints.maxWidth);
                final needsExpansion = painter.didExceedMaxLines;
                painter.dispose();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedCrossFade(
                      firstChild: Text(
                        intro,
                        style: style,
                        maxLines: widget.maxLines,
                        overflow: TextOverflow.ellipsis,
                      ),
                      secondChild: Text(intro, style: style),
                      alignment: AlignmentDirectional.topStart,
                      crossFadeState: _isExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 200),
                    ),
                    if (needsExpansion)
                      TextButton(
                        onPressed: () =>
                            setState(() => _isExpanded = !_isExpanded),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.onSurface,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: Text(_isExpanded ? '收起' : '展开全文')),
                            const SizedBox(width: 4),
                            Icon(
                              _isExpanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 18,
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
}
