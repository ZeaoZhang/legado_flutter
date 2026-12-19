import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/ui/theme/app_radius.dart';
import 'package:legado_ios/ui/theme/app_spacing.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class RssArticleTile extends StatelessWidget {
  const RssArticleTile.balanced({
    super.key,
    required this.article,
    required this.onTap,
    this.sourceName,
    this.trailing,
    this.isStarred = false,
    this.imageHeaders,
    this.deferImageLoading = false,
  }) : density = RssArticleTileDensity.balanced;

  const RssArticleTile.compact({
    super.key,
    required this.article,
    required this.onTap,
    this.sourceName,
    this.trailing,
    this.isStarred = false,
    this.imageHeaders,
    this.deferImageLoading = false,
  }) : density = RssArticleTileDensity.compact;

  final RssArticle article;
  final VoidCallback onTap;
  final String? sourceName;
  final Widget? trailing;
  final bool isStarred;
  final Map<String, String>? imageHeaders;
  final bool deferImageLoading;
  final RssArticleTileDensity density;

  @override
  Widget build(BuildContext context) {
    final isCompact = density == RssArticleTileDensity.compact;
    final metadata = _metadataText();
    final summary = isCompact ? '' : _plainText(article.description).trim();
    final semanticsLabel = <String>[
      article.title,
      if (!article.read) '未读',
      if (isStarred) '已收藏',
      if (metadata.isNotEmpty) metadata,
      if (summary.isNotEmpty) summary,
    ].join('，');

    return MergeSemantics(
      child: Semantics(
        button: true,
        label: semanticsLabel,
        child: Material(
          color: Colors.transparent,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: FocusableActionDetector(
              autofocus: false,
              shortcuts: const <ShortcutActivator, Intent>{
                SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
                SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
              },
              actions: <Type, Action<Intent>>{
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    onTap();
                    return null;
                  },
                ),
              },
              child: InkWell(
                onTap: onTap,
                borderRadius: AppRadius.smRadius,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: isCompact ? 12 : 16,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final thumbnail =
                            !isCompact &&
                                article.image?.trim().isNotEmpty == true
                            ? _Thumbnail(
                                article: article,
                                headers: imageHeaders,
                                defer: deferImageLoading,
                              )
                            : null;
                        // Reserve space for the headline before placing an image beside it.
                        final stackThumbnail =
                            constraints.maxWidth <
                            MediaQuery.textScalerOf(context).scale(16) * 16;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _UnreadMarker(read: article.read),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: ExcludeSemantics(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _TextBlock(
                                      article: article,
                                      metadata: metadata,
                                      summary: summary,
                                      isCompact: isCompact,
                                      isStarred: isStarred,
                                    ),
                                    if (thumbnail != null &&
                                        stackThumbnail) ...[
                                      const SizedBox(height: AppSpacing.sm),
                                      thumbnail,
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            if (thumbnail != null && !stackThumbnail) ...[
                              const SizedBox(width: 12),
                              ExcludeSemantics(child: thumbnail),
                            ],
                            if (trailing != null) ...[
                              const SizedBox(width: AppSpacing.xs),
                              trailing!,
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _metadataText() {
    final parts = <String>[];
    if (sourceName?.trim().isNotEmpty == true) parts.add(sourceName!.trim());
    final time = _formatRelativeTime(article.pubDate);
    if (time.isNotEmpty) parts.add(time);
    return parts.join(' · ');
  }
}

enum RssArticleTileDensity { balanced, compact }

class _UnreadMarker extends StatelessWidget {
  const _UnreadMarker({required this.read});

  final bool read;

  @override
  Widget build(BuildContext context) {
    if (read) return const SizedBox(width: 8, height: 8);
    final tokens = AppColorTokens.of(context);
    return Container(
      key: const ValueKey('rss-article-unread-indicator'),
      width: 8,
      height: 8,
      margin: const EdgeInsets.only(top: 7),
      decoration: BoxDecoration(color: tokens.primary, shape: BoxShape.circle),
    );
  }
}

class _TextBlock extends StatelessWidget {
  const _TextBlock({
    required this.article,
    required this.metadata,
    required this.summary,
    required this.isCompact,
    required this.isStarred,
  });

  final RssArticle article;
  final String metadata;
  final String summary;
  final bool isCompact;
  final bool isStarred;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Text(
                article.title,
                maxLines: isCompact ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: article.read ? FontWeight.w400 : FontWeight.w600,
                ),
              ),
            ),
            if (isStarred) ...<Widget>[
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.star_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
        if (metadata.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            metadata,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (summary.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.article, this.headers, required this.defer});

  final RssArticle article;
  final Map<String, String>? headers;
  final bool defer;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    if (defer) {
      return _ThumbnailPlaceholder(color: tokens.systemGray5);
    }

    return ClipRRect(
      borderRadius: AppRadius.smRadius,
      child: CachedNetworkImage(
        imageUrl: article.image!.trim(),
        httpHeaders: headers,
        width: 88,
        height: 64,
        fit: BoxFit.cover,
        placeholder: (context, url) =>
            _ThumbnailPlaceholder(color: tokens.systemGray5),
        errorWidget: (context, url, error) =>
            _ThumbnailPlaceholder(color: tokens.systemGray5),
      ),
    );
  }
}

class _ThumbnailPlaceholder extends StatelessWidget {
  const _ThumbnailPlaceholder({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 88,
      height: 64,
      decoration: BoxDecoration(color: color, borderRadius: AppRadius.smRadius),
    );
  }
}

String _plainText(String? html) {
  if (html == null || html.isEmpty) return '';
  return html
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();
}

String _formatRelativeTime(String? pubDate) {
  if (pubDate == null || pubDate.trim().isEmpty) return '';
  final parsed = DateTime.tryParse(pubDate.trim());
  if (parsed == null) return pubDate.trim();
  final now = DateTime.now();
  final diff = now.difference(parsed);
  if (diff.inDays >= 365) {
    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  }
  if (diff.inDays >= 1) return '${diff.inDays}天前';
  if (diff.inHours >= 1) return '${diff.inHours}小时前';
  if (diff.inMinutes >= 1) return '${diff.inMinutes}分钟前';
  return '刚刚';
}
