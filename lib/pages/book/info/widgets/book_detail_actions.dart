import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Keeps passive shelf/reading state distinct from the actions on this book.
class BookDetailActions extends StatelessWidget {
  const BookDetailActions({
    super.key,
    required this.showShelf,
    required this.isOnShelf,
    this.readingPosition,
    this.compactReadingPosition,
    this.onAddToShelf,
    this.onChangeSource,
  });

  final bool showShelf;
  final bool isOnShelf;
  final String? readingPosition;
  final String? compactReadingPosition;
  final VoidCallback? onAddToShelf;
  final VoidCallback? onChangeSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
    const targetSize = Size(44, 44);

    final source = onChangeSource == null
        ? null
        : OutlinedButton.icon(
            key: const ValueKey('book-info-change-source'),
            onPressed: onChangeSource,
            icon: const Icon(CupertinoIcons.arrow_2_squarepath, size: 17),
            label: const Text('换源'),
            style: OutlinedButton.styleFrom(
              shape: shape,
              padding: padding,
              minimumSize: targetSize,
              tapTargetSize: MaterialTapTargetSize.padded,
              foregroundColor: colors.onSurface,
              side: BorderSide(
                color: Color.lerp(colors.outlineVariant, colors.outline, .45)!,
              ),
            ),
          );

    if (!showShelf) {
      return source == null
          ? const SizedBox.shrink()
          : Align(alignment: AlignmentDirectional.centerEnd, child: source);
    }

    if (!isOnShelf) {
      return OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        spacing: 12,
        overflowSpacing: 6,
        children: [
          TextButton.icon(
            key: const ValueKey('book-info-add-to-shelf'),
            onPressed: onAddToShelf,
            icon: const Icon(CupertinoIcons.plus, size: 17),
            label: const Text('加入书架'),
            style: TextButton.styleFrom(
              shape: shape,
              padding: padding,
              minimumSize: targetSize,
              tapTargetSize: MaterialTapTargetSize.padded,
              foregroundColor: colors.onSurface,
              backgroundColor: colors.surfaceContainerHigh,
            ),
          ),
          ?source,
        ],
      );
    }

    final status = _ShelfReadingStatus(
      readingPosition: readingPosition,
      compactReadingPosition: compactReadingPosition,
    );
    if (source == null) return status;

    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledBody = MediaQuery.textScalerOf(context).scale(14);
        if (constraints.maxWidth < scaledBody * 6 + 68) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              status,
              const SizedBox(height: 8),
              Align(alignment: AlignmentDirectional.centerEnd, child: source),
            ],
          );
        }
        return Row(
          crossAxisAlignment: scaledBody > 22
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Expanded(child: status),
            const SizedBox(width: 12),
            source,
          ],
        );
      },
    );
  }
}

class _ShelfReadingStatus extends StatelessWidget {
  const _ShelfReadingStatus({
    required this.readingPosition,
    required this.compactReadingPosition,
  });

  final String? readingPosition;
  final String? compactReadingPosition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = colors.onSurfaceVariant;
    final position = readingPosition;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(CupertinoIcons.checkmark, size: 13, color: muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '已在书架',
                style: theme.textTheme.labelMedium?.copyWith(color: muted),
              ),
            ),
          ],
        ),
        if (position != null) ...[
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final scaledBody = MediaQuery.textScalerOf(context).scale(14);
              final shortLabel = compactReadingPosition;
              final useShortLabel =
                  shortLabel != null &&
                  scaledBody > 22 &&
                  constraints.maxWidth < scaledBody * 11;
              return Text(
                useShortLabel ? shortLabel : position,
                key: const ValueKey('book-info-reading-position'),
                semanticsLabel: useShortLabel ? position : null,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                  height: 1.35,
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
