import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// User-facing media actions never open embedded application or file schemes.
Uri? normalizeRssMediaHttpUrl(String? rawUrl, {String? baseUrl}) {
  final value = rawUrl?.trim() ?? '';
  if (value.isEmpty) return null;
  try {
    final parsed = Uri.parse(value.startsWith('//') ? 'https:$value' : value);
    final uri = parsed.hasScheme
        ? parsed
        : Uri.tryParse(baseUrl ?? '')?.resolveUri(parsed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  } on FormatException {
    return null;
  }
}

/// A Bilibili watch/official player URL is a page, never a media stream.
bool isRssBilibiliVideoPage(Uri uri) {
  final host = uri.host.toLowerCase();
  final path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (path.isEmpty) return false;
  if (host == 'b23.tv') return true;
  if (host == 'player.bilibili.com' && uri.path == '/player.html') return true;
  if (!const {
    'bilibili.com',
    'www.bilibili.com',
    'm.bilibili.com',
  }.contains(host)) {
    return false;
  }
  return (path.length >= 2 && path.first == 'video') ||
      (path.length >= 3 && path.first == 'bangumi' && path[1] == 'play');
}

/// Convert the documented Bilibili player IDs into an official watch page.
/// Keep the supplied URL when we cannot preserve which video/part it targets.
Uri rssBilibiliWatchPage(Uri uri) {
  if (uri.host != 'player.bilibili.com' || uri.path != '/player.html') {
    return uri;
  }
  final query = uri.queryParameters;
  final episodeId = _positiveBilibiliId(query['episodeId']);
  final aid = _positiveBilibiliId(query['aid']);
  final bvid = query['bvid'] ?? '';
  final path = switch ((
    episodeId,
    RegExp(r'^BV[a-zA-Z0-9]{10}$').hasMatch(bvid),
    aid,
  )) {
    (final id?, _, _) => '/bangumi/play/ep$id',
    (_, true, _) => '/video/$bvid',
    (_, _, final id?) => '/video/av$id',
    _ => null,
  };
  if (path == null || (query.containsKey('cid') && episodeId == null)) {
    return uri;
  }
  final parameters = {
    for (final name in ['p', 't']) name: ?_positiveBilibiliId(query[name]),
  };
  return Uri.https(
    'www.bilibili.com',
    path,
    parameters.isEmpty ? null : parameters,
  );
}

String? _positiveBilibiliId(String? raw) =>
    raw != null && RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(raw) ? raw : null;

enum RssMediaKind { video, audio, iframe }

/// 媒体来源类型，用于 UI 提示与播放决策。
enum VideoSourceType {
  direct, // 直接媒体链接
  youtube,
  bilibili,
  vimeo,
  dailymotion,
  unknown,
}

/// 统一的 RSS 媒体项。
class RssMediaItem {
  const RssMediaItem({
    required this.url,
    required this.kind,
    required this.sourceType,
    this.label,
  });

  final String url;
  final RssMediaKind kind;
  final VideoSourceType sourceType;
  final String? label;

  bool get isNativePlayable =>
      kind != RssMediaKind.iframe && sourceType == VideoSourceType.direct;
}

/// 兼容当前调用点的轻量视频结构。
class ExtractedVideo {
  const ExtractedVideo({required this.url, required this.type});

  final String url;
  final VideoSourceType type;
}

/// RSS 内容媒体提取器。
///
/// 统一提取 video/audio/embed 等媒体信息，并兼容旧的视频调用接口。
class RssVideoExtractor {
  List<RssMediaItem> extractMedia(
    String htmlContent, {
    String? baseUrl,
    String? articleUrl,
    bool includeScriptUrls = true,
  }) {
    final media = <RssMediaItem>[];
    final seen = <String>{};
    final document = html_parser.parse(htmlContent);

    void appendMedia(
      String? rawUrl,
      RssMediaKind kind,
      VideoSourceType sourceType, {
      String? label,
      bool treatAsDirect = false,
    }) {
      final normalizedUrl = _normalizeUrl(rawUrl, baseUrl);
      if (normalizedUrl.isEmpty) return;

      final uri = Uri.parse(normalizedUrl);
      final platformPage = _isVideoPage(uri);
      final normalizedKind = platformPage ? RssMediaKind.iframe : kind;
      final normalizedType = platformPage
          ? _inferIframeVideoType(normalizedUrl)
          : (treatAsDirect || _isDirectMediaUrl(normalizedUrl)
                ? VideoSourceType.direct
                : sourceType);
      final key =
          '${normalizedKind.name}|${normalizedType.name}|$normalizedUrl';
      if (!seen.add(key)) return;

      media.add(
        RssMediaItem(
          url: normalizedUrl,
          kind: normalizedKind,
          sourceType: normalizedType,
          label: label,
        ),
      );
    }

    for (final video in document.querySelectorAll('video')) {
      appendMedia(
        video.attributes['src'] ?? video.attributes['data-src'],
        RssMediaKind.video,
        VideoSourceType.direct,
        treatAsDirect: true,
      );

      for (final source in video.querySelectorAll('source')) {
        final sourceSrc =
            source.attributes['src'] ?? source.attributes['data-src'];
        if (!_isVideoSource(source, sourceSrc)) continue;
        appendMedia(
          sourceSrc,
          RssMediaKind.video,
          VideoSourceType.direct,
          label: source.attributes['label'] ?? source.attributes['title'],
          treatAsDirect: true,
        );
      }
    }

    for (final audio in document.querySelectorAll('audio')) {
      appendMedia(
        audio.attributes['src'] ?? audio.attributes['data-src'],
        RssMediaKind.audio,
        VideoSourceType.direct,
        treatAsDirect: true,
      );

      for (final source in audio.querySelectorAll('source')) {
        final sourceSrc =
            source.attributes['src'] ?? source.attributes['data-src'];
        if (!_isAudioSource(source, sourceSrc)) continue;
        appendMedia(
          sourceSrc,
          RssMediaKind.audio,
          VideoSourceType.direct,
          label: source.attributes['label'] ?? source.attributes['title'],
          treatAsDirect: true,
        );
      }
    }

    for (final source in document.querySelectorAll('source')) {
      if (source.parent?.localName == 'video' ||
          source.parent?.localName == 'audio') {
        continue;
      }
      final sourceSrc =
          source.attributes['src'] ?? source.attributes['data-src'];
      if (_isVideoSource(source, sourceSrc)) {
        appendMedia(
          sourceSrc,
          RssMediaKind.video,
          VideoSourceType.direct,
          label: source.attributes['label'] ?? source.attributes['title'],
          treatAsDirect: true,
        );
      } else if (_isAudioSource(source, sourceSrc)) {
        appendMedia(
          sourceSrc,
          RssMediaKind.audio,
          VideoSourceType.direct,
          label: source.attributes['label'] ?? source.attributes['title'],
          treatAsDirect: true,
        );
      }
    }

    for (final iframe in document.querySelectorAll('iframe')) {
      final src = iframe.attributes['src'] ?? iframe.attributes['data-src'];
      final sourceType = _inferIframeVideoType(_normalizeUrl(src, baseUrl));
      if (sourceType == VideoSourceType.unknown &&
          iframe.attributes['data-rss-media-player'] != 'true') {
        continue;
      }
      appendMedia(src, RssMediaKind.iframe, sourceType);
    }

    for (final element in document.querySelectorAll('*')) {
      for (final attributeName in const <String>[
        'data-video',
        'data-video-url',
        'data-play',
        'data-play-url',
        'data-src',
        'data-url',
      ]) {
        final rawValue = element.attributes[attributeName];
        if (rawValue == null || rawValue.trim().isEmpty) continue;

        final mediaInfo = _inferMediaFromUrl(rawValue, baseUrl: baseUrl);
        if (mediaInfo == null) continue;
        appendMedia(
          rawValue,
          mediaInfo.kind,
          mediaInfo.sourceType,
          treatAsDirect: mediaInfo.sourceType == VideoSourceType.direct,
        );
      }
    }

    if (includeScriptUrls) {
      for (final script in document.querySelectorAll('script')) {
        for (final match in _scriptMediaUrls.allMatches(script.text)) {
          final rawUrl = match.group(1);
          final mediaInfo = _inferMediaFromUrl(rawUrl, baseUrl: baseUrl);
          if (mediaInfo == null) continue;
          appendMedia(
            rawUrl,
            mediaInfo.kind,
            mediaInfo.sourceType,
            treatAsDirect: mediaInfo.sourceType == VideoSourceType.direct,
          );
        }
      }
    }

    for (final anchor in document.querySelectorAll('a[href]')) {
      final href = anchor.attributes['href'];
      final mediaInfo = _inferMediaFromUrl(href, baseUrl: baseUrl);
      if (mediaInfo == null) continue;
      appendMedia(
        href,
        mediaInfo.kind,
        mediaInfo.sourceType,
        treatAsDirect: mediaInfo.sourceType == VideoSourceType.direct,
      );
    }

    final articleMedia = _inferMediaFromUrl(articleUrl, baseUrl: baseUrl);
    if (articleMedia != null) {
      appendMedia(articleUrl, articleMedia.kind, articleMedia.sourceType);
    }

    return media;
  }

  static final _scriptMediaUrls = RegExp(
    r'''(?:"|')((?:https?:)?//[^"'\\\s>]+?(?:\.m3u8|\.mp4|\.webm|\.mov|\.m4v|\.mkv|\.mpd|\.mp3|\.m4a|\.aac|\.ogg|\.opus|\.wav)(?:\?[^"'\\\s>]*)?|(?:https?:)?//[^"'\\\s>]+?(?:youtube\.com|youtu\.be|bilibili\.com|player\.vimeo\.com|vimeo\.com|dailymotion\.com|dai\.ly)[^"'\\\s>]*)(?:"|')''',
    caseSensitive: false,
  );

  List<ExtractedVideo> extractVideos(String htmlContent, {String? baseUrl}) {
    final mediaItems = extractMedia(htmlContent, baseUrl: baseUrl);
    return mediaItems
        .where(
          (item) =>
              item.kind == RssMediaKind.video ||
              item.kind == RssMediaKind.iframe,
        )
        .map((item) => ExtractedVideo(url: item.url, type: item.sourceType))
        .toList();
  }

  RssMediaItem? pickPreferredMedia(List<RssMediaItem> items) {
    for (final item in items) {
      if (item.isNativePlayable) return item;
    }
    return items.isEmpty ? null : items.first;
  }

  bool _isVideoSource(dom.Element sourceElement, String? sourceUrl) {
    if (sourceUrl == null || sourceUrl.trim().isEmpty) return false;
    final typeAttr = sourceElement.attributes['type']?.toLowerCase() ?? '';
    if (typeAttr.startsWith('video/') ||
        typeAttr.contains('mpegurl') ||
        typeAttr.contains('dash')) {
      return true;
    }
    return _isVideoUrl(sourceUrl);
  }

  bool _isAudioSource(dom.Element sourceElement, String? sourceUrl) {
    if (sourceUrl == null || sourceUrl.trim().isEmpty) return false;
    final typeAttr = sourceElement.attributes['type']?.toLowerCase() ?? '';
    if (typeAttr.startsWith('audio/')) {
      return true;
    }
    return _isAudioUrl(sourceUrl);
  }

  String _normalizeUrl(String? rawUrl, String? baseUrl) =>
      normalizeRssMediaHttpUrl(rawUrl, baseUrl: baseUrl)?.toString() ?? '';

  bool _matchesHost(String host, String domain) =>
      host == domain || host.endsWith('.$domain');

  VideoSourceType _inferIframeVideoType(String? url) {
    final host = normalizeRssMediaHttpUrl(url)?.host.toLowerCase() ?? '';
    if (_matchesHost(host, 'youtube.com') ||
        _matchesHost(host, 'youtu.be') ||
        _matchesHost(host, 'youtube-nocookie.com')) {
      return VideoSourceType.youtube;
    }
    if (_matchesHost(host, 'bilibili.com') || _matchesHost(host, 'b23.tv')) {
      return VideoSourceType.bilibili;
    }
    if (_matchesHost(host, 'vimeo.com')) return VideoSourceType.vimeo;
    if (_matchesHost(host, 'dailymotion.com') || _matchesHost(host, 'dai.ly')) {
      return VideoSourceType.dailymotion;
    }
    return VideoSourceType.unknown;
  }

  bool _isVideoPage(Uri uri) {
    final path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    final host = uri.host.toLowerCase();
    if (path.isEmpty) return false;
    switch (_inferIframeVideoType(uri.toString())) {
      case VideoSourceType.youtube:
        return _matchesHost(host, 'youtu.be') ||
            (path.first == 'watch' &&
                (uri.queryParameters['v'] ?? '').isNotEmpty) ||
            (path.length >= 2 &&
                const {'shorts', 'live', 'embed'}.contains(path.first));
      case VideoSourceType.bilibili:
        return isRssBilibiliVideoPage(uri);
      case VideoSourceType.vimeo:
        return int.tryParse(path.last) != null;
      case VideoSourceType.dailymotion:
        return _matchesHost(host, 'dai.ly') ||
            (path.length >= 2 && path.first == 'video');
      default:
        return false;
    }
  }

  _MediaInference? _inferMediaFromUrl(String? url, {String? baseUrl}) {
    final normalized = _normalizeUrl(url, baseUrl);
    if (normalized.isEmpty) return null;
    if (_isVideoUrl(normalized)) {
      return const _MediaInference(
        kind: RssMediaKind.video,
        sourceType: VideoSourceType.direct,
      );
    }
    if (_isAudioUrl(normalized)) {
      return const _MediaInference(
        kind: RssMediaKind.audio,
        sourceType: VideoSourceType.direct,
      );
    }

    final iframeType = _inferIframeVideoType(normalized);
    if (iframeType != VideoSourceType.unknown &&
        _isVideoPage(Uri.parse(normalized))) {
      return _MediaInference(kind: RssMediaKind.iframe, sourceType: iframeType);
    }
    return null;
  }

  bool _isDirectMediaUrl(String url) => _isVideoUrl(url) || _isAudioUrl(url);

  bool _isVideoUrl(String url) {
    final lowerUrl = url.toLowerCase();
    if (lowerUrl.isEmpty) return false;
    if (RegExp(
      r'\.(mp4|m3u8|webm|mov|m4v|mkv|mpd)(\?|#|$)',
    ).hasMatch(lowerUrl)) {
      return true;
    }
    if (lowerUrl.contains('video/mp4') ||
        lowerUrl.contains('application/x-mpegurl') ||
        lowerUrl.contains('format=m3u8') ||
        lowerUrl.contains('playlist.m3u8')) {
      return true;
    }
    return false;
  }

  bool _isAudioUrl(String url) {
    final lowerUrl = url.toLowerCase();
    if (lowerUrl.isEmpty) return false;
    if (RegExp(r'\.(mp3|m4a|aac|ogg|opus|wav)(\?|#|$)').hasMatch(lowerUrl)) {
      return true;
    }
    if (lowerUrl.contains('audio/')) {
      return true;
    }
    return false;
  }
}

class _MediaInference {
  const _MediaInference({required this.kind, required this.sourceType});

  final RssMediaKind kind;
  final VideoSourceType sourceType;
}
