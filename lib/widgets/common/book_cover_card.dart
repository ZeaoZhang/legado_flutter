import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/constants/book_card_style.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';

/// A cover with optional editorial metadata and selection state.
class BookCoverCard extends StatelessWidget {
  const BookCoverCard({
    super.key,
    this.coverUrl,
    required this.title,
    this.author,
    this.latestChapter,
    this.readingPosition,
    this.readProgress,
    this.hasUpdate = false,
    this.unreadCount,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.width,
    this.height,
    this.showInfo = true,
    this.style = BookCoverStyle.standard,
  });

  final String? coverUrl;
  final String title;
  final String? author;
  final String? latestChapter;
  final String? readingPosition;
  final double? readProgress;
  final bool hasUpdate;
  final int? unreadCount;
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double? width;
  final double? height;
  final bool showInfo;
  final BookCoverStyle style;

  static int _statusLines(TextScaler scaler) => scaler.scale(12) > 16 ? 2 : 1;

  /// Keep the cover geometry independent of the scaled metadata lines.
  static SliverGridDelegate gridDelegate(
    BuildContext context,
    double width, {
    bool reserveStatus = false,
  }) {
    final wide = width >= 600;
    final gap = wide ? 24.0 : 16.0;
    final scaler = MediaQuery.textScalerOf(context);
    // Leave room for the title and reading position as text gets larger.
    final minimumTileWidth = scaler.scale(92).clamp(wide ? 128.0 : 92.0, 132.0);
    final columns = ((width + gap) / (minimumTileWidth + gap))
        .floor()
        .clamp(1, 12)
        .toInt();
    final tileWidth = (width - (columns - 1) * gap) / columns;
    final textTheme = Theme.of(context).textTheme;
    double lineHeight(TextStyle? style, double fallback) =>
        scaler.scale(style?.fontSize ?? fallback) * (style?.height ?? 1.4);
    final metadataHeight = lineHeight(textTheme.bodySmall, 12);
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: gap,
      mainAxisSpacing: 16,
      mainAxisExtent:
          tileWidth / BookCardStyle.gridCoverAspectRatio +
          12 +
          2 * lineHeight(textTheme.titleSmall, 14) +
          metadataHeight +
          (reserveStatus
              ? metadataHeight.clamp(16.0, double.infinity) *
                    _statusLines(scaler)
              : 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status =
        readingPosition ??
        ((unreadCount ?? 0) > 0 ? '未读 $unreadCount 章' : null);
    final inlineUpdate = hasUpdate && status != null && selected == null;
    final hasAuthor = author != null && author!.isNotEmpty;
    final cover = ExcludeSemantics(
      excluding: showInfo,
      child: CoverImageView(
        coverUrl: coverUrl,
        bookName: title,
        decodeToConstraints: true,
      ),
    );
    final image = readProgress != null && style == BookCoverStyle.withProgress
        ? Stack(
            fit: StackFit.expand,
            children: [
              cover,
              Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(value: readProgress),
              ),
            ],
          )
        : cover;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (height != null)
          SizedBox(height: height, child: image)
        else
          AspectRatio(
            aspectRatio: BookCardStyle.gridCoverAspectRatio,
            child: image,
          ),
        if (showInfo) ...[
          const SizedBox(height: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (hasAuthor || inlineUpdate)
            Row(
              children: [
                if (hasAuthor) Flexible(child: _BookMetadata(author!)),
                if (inlineUpdate) ...[
                  if (hasAuthor) const SizedBox(width: 4),
                  const _BookMetadata('有更新', isStatus: true),
                ],
              ],
            ),
          if (selected != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _SelectionMark(selected!, size: 16),
            )
          else if (status != null)
            _BookMetadata(
              status,
              isStatus: true,
              maxLines: _statusLines(MediaQuery.textScalerOf(context)),
            )
          else if (hasUpdate)
            const _BookMetadata('有更新', isStatus: true)
          else if (latestChapter != null && latestChapter!.isNotEmpty)
            _BookMetadata(latestChapter!),
        ],
      ],
    );
    final tile = LayoutBuilder(
      builder: (context, constraints) {
        return SizedBox(
          width:
              width ??
              (constraints.hasBoundedWidth ? null : BookCardStyle.coverWidth),
          child: content,
        );
      },
    );
    if (onTap == null && onLongPress == null) return tile;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: tile),
    );
  }
}

enum BookCoverStyle { standard, withProgress, compact }

class BookListTile extends StatelessWidget {
  const BookListTile({
    super.key,
    this.coverUrl,
    required this.title,
    this.author,
    this.latestChapter,
    this.lastReadInfo,
    this.unreadCount = 0,
    this.hasUpdate = false,
    this.selected,
    this.onTap,
    this.onLongPress,
  });

  final String? coverUrl;
  final String title;
  final String? author;
  final String? latestChapter;
  final String? lastReadInfo;
  final int unreadCount;
  final bool hasUpdate;
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outlineVariant,
                width: 0.5,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: CoverImageView(
                    coverUrl: coverUrl,
                    bookName: title,
                    decodeToConstraints: true,
                    width: 52,
                    aspectRatio: BookCardStyle.gridCoverAspectRatio,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (author != null && author!.isNotEmpty)
                            _BookMetadata(author!),
                          if (unreadCount > 0)
                            _BookMetadata('未读 $unreadCount 章'),
                          if (hasUpdate)
                            const _BookMetadata('有更新', isStatus: true),
                        ],
                      ),
                      if (lastReadInfo != null && lastReadInfo!.isNotEmpty)
                        _BookMetadata(
                          lastReadInfo!,
                          isStatus: true,
                          maxLines: 2,
                        ),
                      if (latestChapter != null && latestChapter!.isNotEmpty)
                        _BookMetadata(latestChapter!, maxLines: 2),
                    ],
                  ),
                ),
                if (selected != null) ...[
                  const SizedBox(width: 12),
                  _SelectionMark(selected!, size: 20),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionMark extends StatelessWidget {
  const _SelectionMark(this.selected, {required this.size});

  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Icon(
      selected ? CupertinoIcons.checkmark : CupertinoIcons.circle,
      size: size,
      color: selected ? colors.primary : colors.onSurfaceVariant,
    );
  }
}

class _BookMetadata extends StatelessWidget {
  const _BookMetadata(this.text, {this.isStatus = false, this.maxLines = 1});

  final String text;
  final bool isStatus;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: isStatus
            ? theme.colorScheme.onSurface
            : theme.colorScheme.onSurfaceVariant,
        fontWeight: isStatus ? FontWeight.w600 : null,
      ),
    );
  }
}
