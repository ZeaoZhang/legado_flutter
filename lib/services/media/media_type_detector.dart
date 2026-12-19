import 'package:dio/dio.dart';
import 'package:legado_ios/utils/logger.dart';

/// 媒体内容类型
enum MediaContentType {
  /// 视频类型
  video,

  /// 音频类型
  audio,

  /// 文本类型
  text,

  /// 未知类型
  unknown,
}

/// 媒体类型检测器
///
/// 实现三层检测策略:
/// 1. URL 扩展名检测(快速)
/// 2. HTTP HEAD 请求获取 Content-Type
/// 3. 结果缓存(避免重复请求)
class MediaTypeDetector {
  final Dio _dio;
  final Map<String, MediaContentType> _cache = {};

  /// 支持的视频文件扩展名
  static const _videoExtensions = {
    '.mp4',
    '.m3u8',
    '.mov',
    '.webm',
    '.mkv',
    '.avi',
    '.flv',
    '.wmv',
    '.mpg',
    '.mpeg',
    '.3gp',
  };

  /// 支持的音频文件扩展名
  static const _audioExtensions = {
    '.mp3',
    '.m4a',
    '.aac',
    '.wav',
    '.flac',
    '.ogg',
    '.wma',
    '.opus',
  };

  MediaTypeDetector({Dio? dio}) : _dio = dio ?? Dio();

  /// 检测 URL 的媒体类型
  ///
  /// 检测策略:
  /// 1. 检查缓存
  /// 2. 尝试从 URL 扩展名快速检测
  /// 3. 如果扩展名检测失败,发起 HEAD 请求获取 Content-Type
  /// 4. 解析 Content-Type 并缓存结果
  ///
  /// [url] 要检测的媒体 URL
  /// [headers] 可选的请求头
  /// [timeout] 请求超时时间,默认 5 秒
  Future<MediaContentType> detect(
    String url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    // 1. 检查缓存
    if (_cache.containsKey(url)) {
      final cached = _cache[url]!;
      AppLogger.instance.debug('[MediaTypeDetector] 使用缓存结果: $url -> $cached');
      return cached;
    }

    // 2. 尝试从扩展名检测
    final extensionType = detectFromExtension(url);
    if (extensionType != MediaContentType.unknown) {
      AppLogger.instance.debug(
        '[MediaTypeDetector] 从扩展名检测成功: $url -> $extensionType',
      );
      _cache[url] = extensionType;
      return extensionType;
    }

    // 3. 发起 HEAD 请求获取 Content-Type
    AppLogger.instance.debug('[MediaTypeDetector] 扩展名检测失败,发起 HEAD 请求: $url');
    try {
      final response = await _dio.headUri(
        Uri.parse(url),
        options: Options(
          headers: headers,
          sendTimeout: timeout,
          receiveTimeout: timeout,
          followRedirects: true,
          maxRedirects: 3,
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      final contentType = response.headers.value('content-type');
      AppLogger.instance.debug(
        '[MediaTypeDetector] HEAD 响应 Content-Type: $contentType',
      );

      final detectedType = _parseContentType(contentType);
      _cache[url] = detectedType;

      AppLogger.instance.info(
        '[MediaTypeDetector] 检测完成: $url -> $detectedType (Content-Type: $contentType)',
      );
      return detectedType;
    } on DioException catch (e) {
      AppLogger.instance.error('[MediaTypeDetector] HEAD 请求失败: $url', e);
      // HEAD 请求失败,返回 unknown 但不缓存(允许后续重试)
      return MediaContentType.unknown;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[MediaTypeDetector] 未知错误: $url', e, stackTrace);
      return MediaContentType.unknown;
    }
  }

  /// 清除缓存
  void clearCache() {
    AppLogger.instance.debug('[MediaTypeDetector] 清除缓存 (${_cache.length} 条)');
    _cache.clear();
  }

  /// 从 URL 扩展名快速检测
  ///
  /// 处理包含查询参数的 URL (如 video.mp4?token=xxx)
  ///
  /// [url] 要检测的 URL
  /// 返回检测到的媒体类型,如果无法识别返回 [MediaContentType.unknown]
  MediaContentType detectFromExtension(String url) {
    try {
      // 解析 URL,提取路径部分(去除查询参数和锚点)
      final uri = Uri.parse(url);
      var path = uri.path.toLowerCase();

      // 移除路径末尾的斜杠
      if (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }

      // 检查视频扩展名
      for (final ext in _videoExtensions) {
        if (path.endsWith(ext)) {
          return MediaContentType.video;
        }
      }

      // 检查音频扩展名
      for (final ext in _audioExtensions) {
        if (path.endsWith(ext)) {
          return MediaContentType.audio;
        }
      }

      // 无法从扩展名识别
      return MediaContentType.unknown;
    } catch (e) {
      AppLogger.instance.error('[MediaTypeDetector] URL 解析失败: $url', e);
      return MediaContentType.unknown;
    }
  }

  /// 从 Content-Type 解析媒体类型
  ///
  /// 支持的 Content-Type:
  /// - video/*: 视频类型
  /// - audio/*: 音频类型
  /// - text/*: 文本类型
  /// - application/vnd.apple.mpegurl: HLS 播放列表(.m3u8)
  /// - application/x-mpegURL: HLS 播放列表(.m3u8)
  /// - application/dash+xml: DASH 清单
  ///
  /// [contentType] HTTP Content-Type 头的值
  MediaContentType _parseContentType(String? contentType) {
    if (contentType == null || contentType.isEmpty) {
      return MediaContentType.unknown;
    }

    // 转换为小写并提取主类型(忽略参数,如 charset)
    final mainType = contentType.toLowerCase().split(';').first.trim();

    // 检查主类型
    if (mainType.startsWith('video/')) {
      return MediaContentType.video;
    }

    if (mainType.startsWith('audio/')) {
      return MediaContentType.audio;
    }

    if (mainType.startsWith('text/')) {
      return MediaContentType.text;
    }

    // 特殊处理 HLS 和 DASH
    switch (mainType) {
      case 'application/vnd.apple.mpegurl':
      case 'application/x-mpegurl':
      case 'application/dash+xml':
        return MediaContentType.video;
      default:
        return MediaContentType.unknown;
    }
  }
}
