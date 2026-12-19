import 'package:flutter/material.dart';
import 'package:legado_ios/pages/rss/widgets/rss_inline_video_player.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// A clear choice between a direct media file and an external playback page.
class RssVideoPlayerOption extends StatelessWidget {
  const RssVideoPlayerOption({
    super.key,
    required this.htmlContent,
    required this.onPlayNative,
    required this.onPlayInWebView,
    this.mediaItems,
    this.onOpenMediaPage,
    this.baseUrl,
    this.articleUrl,
    this.supportsNativePlayback = true,
    this.showOriginalAction = true,
    this.posterUrl,
    this.headersForMedia,
    this.darkReading,
  });

  final String htmlContent;
  final String? baseUrl;
  final String? articleUrl;
  final VoidCallback onPlayNative;
  final VoidCallback onPlayInWebView;
  final ValueChanged<Uri>? onOpenMediaPage;
  final bool supportsNativePlayback;
  final bool showOriginalAction;
  final String? posterUrl;
  final RssMediaHeaders? headersForMedia;
  final List<RssMediaItem>? mediaItems;
  final bool? darkReading;

  @override
  Widget build(BuildContext context) {
    final extractor = RssVideoExtractor();
    final items =
        mediaItems ??
        extractor.extractMedia(
          htmlContent,
          baseUrl: baseUrl,
          articleUrl: articleUrl,
        );
    final media = extractor.pickPreferredMedia(items);
    if (media == null) return const SizedBox.shrink();

    final native = supportsNativePlayback && media.isNativePlayable;
    final audio = media.kind == RssMediaKind.audio;
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);
    final article = normalizeRssMediaHttpUrl(articleUrl, baseUrl: baseUrl);
    final articleVideo = extractor
        .extractMedia('', articleUrl: article?.toString())
        .firstOrNull;
    final externalPage = native && article != null
        ? article
        : (articleVideo?.sourceType == media.sourceType && article != null
              ? article
              : Uri.parse(media.url));
    final external = rssBilibiliWatchPage(externalPage);
    final platform = switch (media.sourceType) {
      VideoSourceType.youtube => 'YouTube',
      VideoSourceType.bilibili => '哔哩哔哩',
      VideoSourceType.vimeo => 'Vimeo',
      VideoSourceType.dailymotion => 'Dailymotion',
      _ => null,
    };
    final title = platform != null ? '$platform 视频' : (audio ? '音频' : '视频');
    final description = native
        ? (items.length == 1 ? '可在应用内尝试播放' : '含 ${items.length} 个媒体项')
        : (platform != null ? '前往平台播放，登录与地区限制仍以平台为准。' : '使用浏览器打开播放。');

    void openPlaybackPage() {
      if (onOpenMediaPage != null) {
        onOpenMediaPage!(external);
      } else {
        onPlayInWebView();
      }
    }

    if (!audio) {
      final poster = normalizeRssMediaHttpUrl(posterUrl, baseUrl: baseUrl);
      if (native) {
        final videos = <RssMediaItem>[
          media,
          ...items.where(
            (item) =>
                item.url != media.url &&
                item.kind == RssMediaKind.video &&
                item.isNativePlayable,
          ),
        ];
        return RssInlineVideoPlayer(
          key: ValueKey((articleUrl, media.url)),
          videos: videos,
          poster: poster,
          headersForMedia: headersForMedia,
          onOpenExternal: openPlaybackPage,
          showOriginalAction: article != null && showOriginalAction,
        );
      }
      if (media.sourceType == VideoSourceType.bilibili) {
        return _RssBilibiliUnavailableWindow(
          poster: poster,
          darkReading: darkReading ?? theme.brightness == Brightness.dark,
          onOpen: openPlaybackPage,
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                key: const ValueKey('rss-external-video-window'),
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RssVideoPoster(poster: poster),
                    Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(8),
                        child: RssVideoWindowAction(
                          label: platform == null ? '浏览器打开' : '前往 $platform',
                          icon: Icons.open_in_new_rounded,
                          onPressed: openPlaybackPage,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(description, style: theme.textTheme.bodySmall),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                audio ? Icons.headphones_rounded : Icons.ondemand_video_rounded,
                size: 24,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 3),
                    Text(description, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (native)
                FilledButton.icon(
                  onPressed: onPlayNative,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('应用内播放'),
                ),
              if (native && article != null && showOriginalAction)
                TextButton.icon(
                  onPressed: openPlaybackPage,
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text('打开原文'),
                ),
              if (!native)
                FilledButton.icon(
                  onPressed: openPlaybackPage,
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(platform == null ? '浏览器打开' : '前往 $platform'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The feed has a Bilibili page but no video the Legado player can open.
/// Keep actions below the cover so large text never hides the only exit.
class _RssBilibiliUnavailableWindow extends StatelessWidget {
  const _RssBilibiliUnavailableWindow({
    required this.poster,
    required this.darkReading,
    required this.onOpen,
  });

  final Uri? poster;
  final bool darkReading;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              key: const ValueKey('rss-external-video-window'),
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RssVideoPoster(poster: poster),
                  if (poster == null)
                    const Center(
                      child: Icon(
                        Icons.movie_outlined,
                        color: Colors.white54,
                        size: 30,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '订阅未提供可在应用内播放的视频',
            style: theme.textTheme.bodySmall?.copyWith(
              color: darkReading
                  ? const Color(0xFFB7BEC9)
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          TextButton.icon(
            onPressed: onOpen,
            style: TextButton.styleFrom(
              foregroundColor: darkReading ? const Color(0xFF89C2FF) : null,
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('前往哔哩哔哩'),
          ),
        ],
      ),
    );
  }
}
