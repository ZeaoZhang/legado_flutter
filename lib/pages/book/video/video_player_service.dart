import 'package:meta/meta.dart';
import 'dart:async';
import 'dart:convert';
import 'package:video_player/video_player.dart';
import 'package:logging/logging.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/book/video/video_play_state.dart';

/// 视频播放服务
/// 负责管理视频播放、进度控制和状态管理
class VideoPlayerService {
  final Logger _logger = Logger('VideoPlayerService');
  final HttpClient _httpClient;

  /// 视频播放器实例
  VideoPlayerController? _controller;

  /// 当前播放的书籍
  Book? _currentBook;

  /// 当前章节
  BookChapter? _currentChapter;

  /// 书源
  BookSource? _bookSource;

  /// 是否已释放，防止 dispose 后继续执行异步操作
  bool _isDisposed = false;

  /// 播放速度
  double _playbackSpeed = 1.0;

  /// 播放模式
  VideoPlayMode _playMode = VideoPlayMode.listEndStop;

  /// 定时关闭时间(分钟)
  int _timerMinutes = 0;

  /// 定时器
  Timer? _sleepTimer;

  /// 当前视频是否已发出过完成事件
  bool _completionEmittedForCurrentVideo = false;

  /// 视频完成事件流
  final _completedController = StreamController<void>.broadcast();

  /// 视频URL
  String _videoUrl = '';

  /// 支持的视频文件扩展名
  static const Set<String> _videoExtensions = {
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

  /// 从文本中提取 URL 的正则
  static final RegExp _urlPattern = RegExp(
    "(https?:\\/\\/[^\\s<>\"']+|\\/\\/[^\\s<>\"']+)",
    caseSensitive: false,
  );

  /// 状态流控制器
  final _stateController = StreamController<VideoPlayState>.broadcast();

  /// 播放进度流控制器
  final _positionController = StreamController<Duration>.broadcast();

  /// 总时长流控制器
  final _durationController = StreamController<Duration>.broadcast();

  /// 缓冲进度流控制器
  final _bufferedController = StreamController<Duration>.broadcast();

  /// 进度变更回调（参数为当前播放位置的毫秒数）
  Future<void> Function(int positionMs)? onProgressChange;

  /// 上次保存进度的时间，用于节流
  DateTime _lastProgressSave = DateTime.now();

  VideoPlayerService({HttpClient? httpClient})
    : _httpClient = httpClient ?? HttpClient();

  /// Sets the video controller for testing completion behavior.
  @visibleForTesting
  set testController(VideoPlayerController? controller) {
    _controller?.removeListener(_onControllerUpdate);
    _controller?.dispose();
    _controller = controller;
    _setupControllerListeners();
  }

  /// Drives the completion predicate with explicit position/duration for testing.
  /// Calls the same _checkCompletion helper used by production _onControllerUpdate.
  @visibleForTesting
  void emulateControllerUpdate(Duration position, Duration duration) {
    if (_isDisposed) return;
    _checkCompletion(position, duration);
  }

  // -------- Shared completion helpers used by production and tests --------

  /// Checks completion condition and calls _onVideoCompleted if met.
  /// Used by _onControllerUpdate (production) and emulateControllerUpdate (test).
  void _checkCompletion(Duration position, Duration duration) {
    if (position >= duration &&
        duration > Duration.zero &&
        !_completionEmittedForCurrentVideo) {
      _onVideoCompleted();
    }
  }

  /// Resets the completion guard when seeking below duration.
  /// Used by seekTo (production) and resetCompletionForSeekToTest (test).
  void _maybeResetCompletionGuard(Duration targetPosition, Duration duration) {
    if (targetPosition < duration) {
      _completionEmittedForCurrentVideo = false;
    }
  }

  /// Resets the completion guard using the same helper as production seekTo.
  @visibleForTesting
  void resetCompletionForSeekToTest(
    Duration targetPosition,
    Duration duration,
  ) {
    _maybeResetCompletionGuard(targetPosition, duration);
  }

  VideoPlayerController? get controller => _controller;

  /// 获取当前播放的书籍
  Book? get currentBook => _currentBook;

  /// 获取当前章节
  BookChapter? get currentChapter => _currentChapter;

  /// 获取书源
  BookSource? get bookSource => _bookSource;

  /// 获取播放速度
  double get playbackSpeed => _playbackSpeed;

  /// 获取播放模式
  VideoPlayMode get playMode => _playMode;

  /// 获取定时关闭时间
  int get timerMinutes => _timerMinutes;

  /// 获取视频URL
  String get videoUrl => _videoUrl;

  /// 当前播放状态
  VideoPlayState get playState {
    if (_controller == null) {
      return VideoPlayState.stop;
    }
    if (!_controller!.value.isInitialized) {
      return VideoPlayState.loading;
    }
    if (_controller!.value.isBuffering) {
      return VideoPlayState.buffering;
    }
    if (_controller!.value.isPlaying) {
      return VideoPlayState.playing;
    }
    if (_controller!.value.hasError) {
      return VideoPlayState.error;
    }
    return VideoPlayState.paused;
  }

  // Streams
  /// 播放状态流
  Stream<VideoPlayState> get stateStream => _stateController.stream;

  /// 播放进度流
  Stream<Duration> get positionStream => _positionController.stream;

  /// 总时长流
  Stream<Duration> get durationStream => _durationController.stream;

  /// 缓冲进度流
  Stream<Duration> get bufferedStream => _bufferedController.stream;

  /// 视频完成事件流
  Stream<void> get completedStream => _completedController.stream;

  /// 加载并播放视频书籍
  ///
  /// [book] 要播放的书籍
  /// [chapter] 要播放的章节
  /// [bookSource] 书源配置
  /// [startPosition] 起始播放位置（毫秒）
  Future<void> loadAndPlay(
    Book book,
    BookChapter chapter,
    BookSource bookSource, {
    int startPosition = 0,
  }) async {
    if (_isDisposed) return;
    // Detach old controller before any state change
    await _disposeController();
    if (_isDisposed) return;
    _currentBook = book;
    _currentChapter = chapter;
    _bookSource = bookSource;
    _completionEmittedForCurrentVideo = false;

    try {
      _logger.info('开始加载视频: ${book.name} - ${chapter.title}');

      // 优先使用章节直链，失败后回退到章节页直链提取
      final resolvedRequest = await _resolveVideoRequest(
        book: book,
        chapter: chapter,
        bookSource: bookSource,
      );
      if (_isDisposed) return;
      _videoUrl = resolvedRequest.url;
      _logger.info(
        '获取到视频链接: $_videoUrl, method=${resolvedRequest.method}, headers=${resolvedRequest.headers.length}',
      );

      // 合并书源 Header 与 URL 规则 Header（后者优先）
      final headers = _mergeRequestHeaders(bookSource, resolvedRequest.headers);

      // 创建新控制器
      _logger.info('初始化视频播放器...');
      _controller = VideoPlayerController.networkUrl(
        Uri.parse(_videoUrl),
        httpHeaders: headers,
      );
      await _controller!.initialize();
      if (_isDisposed) {
        await _controller?.dispose();
        _controller = null;
        return;
      }
      _setupControllerListeners();

      // 设置播放速度和位置
      await _controller!.setPlaybackSpeed(_playbackSpeed);
      if (_isDisposed) {
        await _controller?.dispose();
        _controller = null;
        return;
      }

      if (startPosition > 0) {
        _logger.info('跳转到起始位置: ${startPosition}ms');
        await _controller!.seekTo(Duration(milliseconds: startPosition));
        if (_isDisposed) {
          await _controller?.dispose();
          _controller = null;
          return;
        }
      }

      // 开始播放
      await _controller!.play();
      if (_isDisposed) {
        await _controller?.dispose();
        _controller = null;
        return;
      }
      _logger.info('视频开始播放');

      // 通知状态变更
      if (!_isDisposed) {
        _stateController.add(playState);
      }
    } catch (e, stackTrace) {
      if (!_isDisposed) {
        _logger.severe('加载视频失败', e, stackTrace);
        _stateController.add(VideoPlayState.error);
      }
      rethrow;
    }
  }

  /// 解析视频请求（URL + headers）
  ///
  /// 优先使用章节中的直链信息，失败后回退到章节页直链提取。
  Future<_ResolvedVideoRequest> _resolveVideoRequest({
    required Book book,
    required BookChapter chapter,
    required BookSource bookSource,
  }) async {
    Exception? lastError;

    // 1) 先尝试章节直链（适配无 ruleContent 的视频源）
    final directCandidates = _buildDirectChapterCandidates(chapter, bookSource);
    for (final candidate in directCandidates) {
      try {
        final request = await _tryAnalyzeRequest(
          candidate: candidate,
          bookSource: bookSource,
          book: book,
          chapter: chapter,
        );
        if (request != null) {
          _logger.info('使用章节直链播放视频: $candidate');
          return request;
        }
      } catch (e) {
        lastError = Exception(e.toString());
        _logger.warning('章节直链解析失败，尝试下一个候选: $candidate, error: $e');
      }
    }

    // 2) 回退：直接请求章节页提取视频链接（不执行正文规则，避免触发 startBrowser）
    try {
      final chapterPageRequest = await _resolveFromChapterPage(
        book: book,
        chapter: chapter,
        bookSource: bookSource,
      );
      if (chapterPageRequest != null) {
        return chapterPageRequest;
      }
    } catch (e) {
      lastError = Exception(e.toString());
      _logger.warning('章节页解析失败: $e');
    }

    if (lastError != null) throw lastError;
    throw Exception('未解析到可播放视频链接');
  }

  /// 直接请求章节页并提取视频候选链接
  ///
  /// 说明：
  /// - 这里不走 getBookContent/ruleContent，避免触发书源中的 startBrowser 副作用；
  /// - 仅把章节页当作原始文本解析，提取 m3u8/mp4 直链。
  Future<_ResolvedVideoRequest?> _resolveFromChapterPage({
    required Book book,
    required BookChapter chapter,
    required BookSource bookSource,
  }) async {
    // Pass the original chapter rule through the same parser as text books;
    // candidate cleanup can strip the closing delimiter of an authored script.
    final chapterUrl = _chapterCandidate(chapter, bookSource);
    if (chapterUrl.isEmpty) {
      return null;
    }

    final analyzer = AnalyzeUrl(
      originalUrl: chapterUrl,
      baseUrl: bookSource.bookSourceUrl,
      bookSource: bookSource,
      book: book,
      chapter: chapter,
    );
    await analyzer.init();

    final method = analyzer.getMethod().toUpperCase();
    if (method != 'GET' && method != 'POST') {
      throw Exception('暂不支持 $method 方法的章节页请求');
    }

    var requestUrl = analyzer.getUrl().trim();
    if (requestUrl.isEmpty) {
      return null;
    }
    if (requestUrl.startsWith('//')) {
      requestUrl = 'https:$requestUrl';
    }

    final requestHeaders = _mergeRequestHeaders(
      bookSource,
      analyzer.getHeaders() ?? const <String, String>{},
    );
    final requestBody = analyzer.getRequestBody();
    final response = await _httpClient.request(
      url: requestUrl,
      method: method,
      headers: requestHeaders,
      data: requestBody,
      timeout: const Duration(seconds: 20),
      requestCharset: analyzer.getCharset(),
      responseCharset: analyzer.getCharset(),
      enableCookieJar: bookSource.enabledCookieJar,
    );

    final statusCode = response.statusCode ?? 0;
    if (statusCode >= 400) {
      throw Exception('章节页请求失败: HTTP $statusCode');
    }

    final rawBody = _responseBodyToText(response.data).trim();
    if (rawBody.isEmpty) {
      return null;
    }

    final candidates = _buildVideoUrlCandidates(rawBody);
    for (final candidate in candidates) {
      try {
        final request = await _tryAnalyzeRequest(
          candidate: candidate,
          bookSource: bookSource,
          book: book,
          chapter: chapter,
        );
        if (request != null) {
          return request;
        }
      } catch (e) {
        _logger.warning('章节页候选链接解析失败，尝试下一个: $candidate, error: $e');
      }
    }

    return null;
  }

  /// 将 HTTP 响应体统一转换为文本
  String _responseBodyToText(dynamic data) {
    if (data == null) return '';
    if (data is String) return data;
    if (data is List<int>) {
      return utf8.decode(data, allowMalformed: true);
    }
    return data.toString();
  }

  String _chapterCandidate(BookChapter chapter, BookSource source) =>
      AnalyzeUrl.usesCaptureUrls(source)
      ? chapter.url
      : _normalizeCandidate(chapter.url);

  /// 构建章节直链候选列表
  List<String> _buildDirectChapterCandidates(
    BookChapter chapter,
    BookSource bookSource,
  ) {
    final candidates = <String>{};

    final resourceCandidate = _normalizeCandidate(chapter.resourceUrl);
    if (resourceCandidate.isNotEmpty) {
      candidates.add(resourceCandidate);
    }

    final chapterUrlCandidate = _chapterCandidate(chapter, bookSource);
    if (chapterUrlCandidate.isNotEmpty &&
        _isLikelyMediaUrl(chapterUrlCandidate)) {
      candidates.add(chapterUrlCandidate);
    }

    return candidates.toList(growable: false);
  }

  /// 从正文文本中提取视频 URL 候选
  List<String> _buildVideoUrlCandidates(String rawContent) {
    final candidates = <String>{};

    final normalizedRaw = _normalizeCandidate(rawContent);
    if (_looksLikeUrl(normalizedRaw)) {
      candidates.add(normalizedRaw);
    }

    for (final match in _urlPattern.allMatches(rawContent)) {
      final candidate = _normalizeCandidate(match.group(0));
      if (candidate.isNotEmpty) {
        candidates.add(candidate);
      }
    }

    final ordered = candidates.toList(growable: false);
    ordered.sort((a, b) {
      final aLikelyMedia = _isLikelyMediaUrl(a);
      final bLikelyMedia = _isLikelyMediaUrl(b);
      if (aLikelyMedia == bLikelyMedia) return 0;
      return aLikelyMedia ? -1 : 1;
    });
    return ordered;
  }

  bool _looksLikeUrl(String value) {
    if (value.isEmpty) return false;
    return value.startsWith('http://') ||
        value.startsWith('https://') ||
        value.startsWith('//');
  }

  /// 使用 AnalyzeUrl 解析候选链接
  Future<_ResolvedVideoRequest?> _tryAnalyzeRequest({
    required String candidate,
    required BookSource bookSource,
    required Book book,
    required BookChapter chapter,
  }) async {
    final baseUrl = chapter.url.isNotEmpty
        ? chapter.url
        : bookSource.bookSourceUrl;
    final analyzer = AnalyzeUrl(
      originalUrl: candidate,
      baseUrl: baseUrl,
      bookSource: bookSource,
      book: book,
      chapter: chapter,
    );
    await analyzer.init();

    final method = analyzer.getMethod().toUpperCase();
    if (method != 'GET') {
      throw Exception('暂不支持 $method 方法的视频请求');
    }

    var url = analyzer.getUrl().trim();
    if (url.isEmpty) {
      return null;
    }
    if (url.startsWith('//')) {
      url = 'https:$url';
    }

    final parsedUri = Uri.tryParse(url);
    if (parsedUri == null || !parsedUri.hasScheme) {
      return null;
    }

    final headers = analyzer.getHeaders() ?? const <String, String>{};
    return _ResolvedVideoRequest(url: url, headers: headers, method: method);
  }

  /// 判断是否为可能的媒体链接
  bool _isLikelyMediaUrl(String url) {
    final parsedUri = Uri.tryParse(url);
    if (parsedUri == null) return false;

    final path = parsedUri.path.toLowerCase();
    for (final ext in _videoExtensions) {
      if (path.endsWith(ext)) {
        return true;
      }
    }

    final lowerUrl = url.toLowerCase();
    return lowerUrl.contains('.m3u8') ||
        lowerUrl.contains('.mp4') ||
        lowerUrl.contains('.flv');
  }

  /// 规范化候选文本
  String _normalizeCandidate(String? input) {
    if (input == null) return '';
    var value = input.trim();
    if (value.isEmpty) return '';

    // 兼容 JSON 转义斜杠
    value = value.replaceAll('\\/', '/');

    // 去掉常见包裹字符
    value = value
        .replaceFirst(RegExp("^[\\s\"'<>]+"), '')
        .replaceFirst(RegExp("[\\s\"'<>]+\$"), '');

    // 协议相对 URL 补全
    if (value.startsWith('//')) {
      value = 'https:$value';
    }

    return value.trim();
  }

  /// 播放
  Future<void> play() async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      await controller.play();
      if (_isDisposed || _controller != controller) return;
      _logger.info('开始播放');
      _stateController.add(VideoPlayState.playing);
    } catch (e) {
      if (_isDisposed || _controller != controller) return;
      _logger.severe('播放失败', e);
      _stateController.add(VideoPlayState.error);
      rethrow;
    }
  }

  /// 暂停
  Future<void> pause() async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      await controller.pause();
      if (_isDisposed || _controller != controller) return;
      _logger.info('暂停播放');
      _stateController.add(VideoPlayState.paused);
    } catch (e) {
      if (_isDisposed || _controller != controller) return;
      _logger.severe('暂停失败', e);
      rethrow;
    }
  }

  /// 停止
  Future<void> stop() async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      await controller.pause();
      if (_isDisposed || _controller != controller) return;
      await controller.seekTo(Duration.zero);
      if (_isDisposed || _controller != controller) return;
      _logger.info('停止播放');
      _stateController.add(VideoPlayState.stop);
    } catch (e) {
      if (_isDisposed || _controller != controller) return;
      _logger.severe('停止失败', e);
      rethrow;
    }
  }

  /// 播放/暂停切换
  Future<void> togglePlayPause() async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    if (controller.value.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  /// 跳转到指定位置
  ///
  /// [position] 目标位置
  Future<void> seekTo(Duration position) async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      final duration = controller.value.duration;
      final targetPosition = position > duration ? duration : position;

      await controller.seekTo(targetPosition);
      if (_isDisposed || _controller != controller) return;
      _maybeResetCompletionGuard(targetPosition, duration);
      _logger.info('跳转到位置: ${targetPosition.inSeconds}秒');
    } catch (e) {
      if (_isDisposed || _controller != controller) return;
      _logger.severe('跳转失败', e);
      rethrow;
    }
  }

  /// 调整播放速度
  ///
  /// [speed] 播放速度，范围 0.5 - 3.0
  Future<void> setSpeed(double speed) async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      _playbackSpeed = speed.clamp(0.5, 3.0);
      await controller.setPlaybackSpeed(_playbackSpeed);
      if (_isDisposed || _controller != controller) return;
      _logger.info('播放速度设置为: $_playbackSpeed');
    } catch (e) {
      if (_isDisposed || _controller != controller) return;
      _logger.severe('设置播放速度失败', e);
      rethrow;
    }
  }

  /// 增加速度
  ///
  /// [delta] 速度增量，默认 0.1
  Future<void> increaseSpeed([double delta = 0.1]) async {
    await setSpeed(_playbackSpeed + delta);
  }

  /// 减少速度
  ///
  /// [delta] 速度减量，默认 0.1
  Future<void> decreaseSpeed([double delta = 0.1]) async {
    await setSpeed(_playbackSpeed - delta);
  }

  /// 快进
  ///
  /// [duration] 快进时长，默认 15 秒
  Future<void> fastForward([
    Duration duration = const Duration(seconds: 15),
  ]) async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      final currentPosition = controller.value.position;
      final totalDuration = controller.value.duration;
      final newPosition = currentPosition + duration;

      if (newPosition < totalDuration) {
        await seekTo(newPosition);
      } else {
        await seekTo(totalDuration);
      }
    } catch (e) {
      if (_isDisposed) return;
      _logger.severe('快进失败', e);
      rethrow;
    }
  }

  /// 快退
  ///
  /// [duration] 快退时长，默认 15 秒
  Future<void> rewind([Duration duration = const Duration(seconds: 15)]) async {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    try {
      final currentPosition = controller.value.position;
      final newPosition = currentPosition - duration;

      if (newPosition > Duration.zero) {
        await seekTo(newPosition);
      } else {
        await seekTo(Duration.zero);
      }
    } catch (e) {
      if (_isDisposed) return;
      _logger.severe('快退失败', e);
      rethrow;
    }
  }

  /// 切换播放模式
  void togglePlayMode() {
    if (_isDisposed) return;
    _playMode = _playMode.next;
    _logger.info('播放模式切换为: ${_playMode.displayName}');
  }

  /// 设置播放模式
  ///
  /// [mode] 目标播放模式
  void setPlayMode(VideoPlayMode mode) {
    if (_isDisposed) return;
    _playMode = mode;
    _logger.info('播放模式设置为: ${_playMode.displayName}');
  }

  /// [minutes] 定时时长（分钟）
  void setTimer(int minutes) {
    if (_isDisposed) return;
    final clamped = minutes < 0 ? 0 : minutes;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _timerMinutes = clamped;

    if (clamped == 0) {
      _logger.info('已关闭视频定时停止');
      return;
    }

    _sleepTimer = Timer(Duration(minutes: clamped), () async {
      try {
        await stop();
      } catch (e) {
        _logger.severe('视频定时停止失败', e);
      }
    });
    _logger.info('视频定时停止设置为: $clamped 分钟');
  }

  /// 初始化播放器监听
  void _setupControllerListeners() {
    if (_controller != null) {
      _controller!.addListener(_onControllerUpdate);
    }
  }

  /// 控制器状态更新回调
  void _onControllerUpdate() {
    if (_controller == null || _isDisposed) return;
    // 发送状态更新
    _stateController.add(playState);

    // 发送播放进度
    if (_controller!.value.isInitialized) {
      final position = _controller!.value.position;
      final duration = _controller!.value.duration;

      _positionController.add(position);
      _durationController.add(duration);

      // 发送缓冲进度
      final buffered = _controller!.value.buffered;
      if (buffered.isNotEmpty) {
        _bufferedController.add(buffered.last.end);
      }

      // 节流保存播放进度（每5秒保存一次）
      final now = DateTime.now();
      if (onProgressChange != null &&
          now.difference(_lastProgressSave).inSeconds >= 5) {
        _lastProgressSave = now;
        onProgressChange!(position.inMilliseconds);
      }

      // 检查视频是否播放完成
      _checkCompletion(position, duration);
    }
  }

  /// 合并请求头（书源 Header + URL 规则 Header）
  Map<String, String> _mergeRequestHeaders(
    BookSource source,
    Map<String, String> analyzedHeaders,
  ) {
    final headers = _extractHeaders(source);
    if (analyzedHeaders.isNotEmpty) {
      headers.addAll(analyzedHeaders);
    }
    return headers;
  }

  /// 提取 HTTP headers
  ///
  /// 从书源配置中提取 HTTP 请求头
  Map<String, String> _extractHeaders(BookSource bookSource) {
    final headers = <String, String>{};

    if (bookSource.header != null && bookSource.header!.isNotEmpty) {
      try {
        final headerMap =
            jsonDecode(bookSource.header!) as Map<String, dynamic>;
        headerMap.forEach((key, value) {
          headers[key] = value.toString();
        });
        _logger.info('解析到书源 headers: $headers');
      } catch (e) {
        _logger.warning('解析书源 headers 失败: $e');
      }
    }

    // 添加默认 User-Agent
    headers.putIfAbsent('User-Agent', () => 'Legado/1.0 (Flutter)');

    return headers;
  }

  /// 释放控制器
  ///
  /// 释放当前播放器控制器并清理监听器
  Future<void> _disposeController() async {
    if (_controller != null) {
      _logger.info('释放旧的视频播放器控制器');
      _controller!.removeListener(_onControllerUpdate);
      await _controller!.dispose();
      _controller = null;
    }
  }

  /// 视频播放完成处理
  void _onVideoCompleted() {
    if (_isDisposed) return;
    if (_completionEmittedForCurrentVideo) return;
    _completionEmittedForCurrentVideo = true;
    _logger.info('视频播放完成');
    _completedController.add(null);
  }

  /// 清理资源
  void dispose() {
    _isDisposed = true;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _controller?.removeListener(_onControllerUpdate);
    _controller?.dispose();
    _controller = null;
    _stateController.close();
    _positionController.close();
    _durationController.close();
    _bufferedController.close();
    _completedController.close();
  }
}

class _ResolvedVideoRequest {
  final String url;
  final Map<String, String> headers;
  final String method;

  const _ResolvedVideoRequest({
    required this.url,
    required this.headers,
    required this.method,
  });
}
