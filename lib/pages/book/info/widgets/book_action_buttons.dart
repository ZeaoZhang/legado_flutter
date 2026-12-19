import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Prominent reading action plus quiet, wrapping book actions. The detail page
/// puts the reading button in its own safe-area dock.
class BookActionButtons extends StatelessWidget {
  const BookActionButtons({
    super.key,
    this.onRead,
    this.onToggleBookshelf,
    this.onChangeSource,
    this.onChangeCover,
    this.isInBookshelf = false,
    this.hasReadProgress = false,
    this.primaryLabel,
    this.primaryIcon,
    this.showPrimaryAction = true,
    this.showBookshelfAction = true,
  });

  final VoidCallback? onRead;
  final VoidCallback? onToggleBookshelf;
  final VoidCallback? onChangeSource;
  final VoidCallback? onChangeCover;
  final bool isInBookshelf;
  final bool hasReadProgress;
  final String? primaryLabel;
  final IconData? primaryIcon;
  final bool showPrimaryAction;
  final bool showBookshelfAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final secondaryStyle = TextButton.styleFrom(
      foregroundColor: colors.onSurface,
      minimumSize: const Size(44, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    );

    Widget label(IconData icon, String text, {bool centered = false}) => Row(
      mainAxisAlignment: centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      mainAxisSize: centered ? MainAxisSize.max : MainAxisSize.min,
      children: [
        Icon(icon, size: 17),
        const SizedBox(width: 7),
        Flexible(child: Text(text, textAlign: TextAlign.start)),
      ],
    );

    final secondary = [
      if (showBookshelfAction)
        TextButton(
          onPressed: onToggleBookshelf,
          style: secondaryStyle,
          child: label(
            isInBookshelf
                ? CupertinoIcons.bookmark_fill
                : CupertinoIcons.bookmark,
            isInBookshelf ? '移除书架' : '加入书架',
          ),
        ),
      if (onChangeSource != null)
        TextButton(
          onPressed: onChangeSource,
          style: secondaryStyle,
          child: label(CupertinoIcons.arrow_2_squarepath, '换源'),
        ),
      if (onChangeCover != null)
        TextButton(
          onPressed: onChangeCover,
          style: secondaryStyle,
          child: label(CupertinoIcons.photo, '换封面'),
        ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showPrimaryAction)
          FilledButton(
            key: const ValueKey('book-info-primary-action'),
            onPressed: onRead,
            style: FilledButton.styleFrom(
              backgroundColor: colors.onSurface,
              foregroundColor: colors.surface,
              elevation: 0,
              minimumSize: const Size(48, 50),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: label(
              primaryIcon ??
                  (hasReadProgress
                      ? CupertinoIcons.book_fill
                      : CupertinoIcons.book),
              primaryLabel ?? (hasReadProgress ? '继续阅读' : '开始阅读'),
              centered: true,
            ),
          ),
        if (secondary.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 2, children: secondary),
      ],
    );
  }
}
