import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';

/// A discovery source and its category availability.
class ExploreSourceItem extends StatelessWidget {
  const ExploreSourceItem({
    super.key,
    required this.source,
    required this.status,
    required this.onTap,
  });

  final BookSource source;
  final String status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final metadataStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurface,
    );
    final group = source.bookSourceGroup;
    final icon = switch (source.bookSourceType) {
      1 => CupertinoIcons.music_note,
      2 => CupertinoIcons.photo,
      3 => CupertinoIcons.doc,
      _ => CupertinoIcons.book,
    };

    return Semantics(
      container: true,
      button: true,
      label: source.bookSourceName,
      value: [status, ?group].where((value) => value.isNotEmpty).join('，'),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: colors.outlineVariant, width: 0.5),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: colors.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          source.bookSourceName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        if (status.isNotEmpty)
                          Text(
                            status,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: metadataStyle,
                          ),
                        if (group != null && group.isNotEmpty)
                          Text(
                            group,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: metadataStyle,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
