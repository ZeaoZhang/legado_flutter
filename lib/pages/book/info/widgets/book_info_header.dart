import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/book/info/widgets/book_info_metadata.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';

/// The book jacket and identity are the only elements given hero weight.
class BookInfoHeader extends StatelessWidget {
  const BookInfoHeader({
    super.key,
    required this.book,
    this.onCoverTap,
    this.onCoverLongPress,
  });

  final Book book;
  final VoidCallback? onCoverTap;
  final VoidCallback? onCoverLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final coverUrl = book.customCoverUrl ?? book.coverUrl;
    final category = BookInfoMetadata.displayKindOrNull(book.kind);
    final wordCount = book.wordCount?.trim();
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledTitle = MediaQuery.textScalerOf(context).scale(28);
        final largeType = scaledTitle > 40;
        final stacked = constraints.maxWidth < 250 || scaledTitle > 62;
        final coverWidth = stacked
            ? 86.0
            : largeType
            ? 68.0
            : constraints.maxWidth < 320
            ? 94.0
            : 116.0;
        final cover = Semantics(
          button: onCoverTap != null || onCoverLongPress != null,
          label: '封面',
          child: GestureDetector(
            onTap: onCoverTap,
            onLongPress: onCoverLongPress,
            child: Hero(
              tag: 'book_cover_${book.bookUrl}',
              child: CoverImageView(
                coverUrl: coverUrl,
                bookName: book.name,
                width: coverWidth,
                aspectRatio: 2 / 3,
                borderRadius: 7,
                decodeToConstraints: true,
              ),
            ),
          ),
        );

        final identity = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (category != null || book.origin == 'local') ...[
              Text(
                category ?? '本地导入',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 5),
            ],
            Semantics(
              header: true,
              child: Text(
                book.name,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: largeType && !stacked
                      ? (constraints.maxWidth < 320 ? 23 : 26)
                      : null,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                  height: 1.18,
                ),
              ),
            ),
            if (book.author.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                book.author,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (book.totalChapterNum > 0 ||
                (wordCount?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 13),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (book.totalChapterNum > 0)
                    Text('${book.totalChapterNum} 章'),
                  if (wordCount?.isNotEmpty == true) Text(wordCount!),
                ],
              ),
            ],
          ],
        );

        return stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [cover, const SizedBox(height: 14), identity],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  cover,
                  SizedBox(width: largeType ? 14 : 20),
                  Expanded(child: identity),
                ],
              );
      },
    );
  }
}
