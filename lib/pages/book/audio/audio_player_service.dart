import 'dart:convert';

import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/pages/book/audio/audio_play_state.dart';

/// 音频播放服务
/// 负责管理音频播放、进度控制和状态管理
class AudioPlayerService {
  final Logger _logger = Logger('AudioPlayerService');
  final BookSourceService _bookSourceService;

  /// 音频播放器实例
  final AudioPlayer _player = AudioPlayer();

  /// 当前播放的书籍
  Book? _currentBook;

  /// 当前章节
  BookChapter? _currentChapter;

  /// 书源
  BookSource? _bookSource;

  /// 播放速度
  double _playbackSpeed = 1.0;

  /// 播放模式
  AudioPlayMode _playMode = AudioPlayMode.listEndStop;

  /// 定时关闭时间(分钟)
  int _timerMinutes = 0;

  /// 音频URL
  String _audioUrl = '';

  // 兜底提取正文中的 URL（用于音频规则返回 HTML/文本片段时）
  static final RegExp _urlPattern = RegExp(
    "(https?:\\/\\/[^\\s<>\"']+|\\/\\/[^\\s<>\"']+)",
    caseSensitive: false,
  );

  AudioPlayerService(this._bookSourceService) {
    _setupPlayerListeners();
  }

  // Getters
  AudioPlayer get player => _player;
  Book? get currentBook => _currentBook;
  BookChapter? get currentChapter => _currentChapter;
  BookSource? get bookSource => _bookSource;
  double get playbackSpeed => _playbackSpeed;
  AudioPlayMode get playMode => _playMode;
  int get timerMinutes => _timerMinutes;
  String get audioUrl => _audioUrl;

  /// 播放状态流
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  /// 播放进度流
  Stream<Duration> get positionStream => _player.positionStream;

  /// 缓冲进度流
  Stream<Duration?> get bufferedPositionStream =>
      _player.bufferedPositionStream;

  /// 总时长流
  Stream<Duration?> get durationStream => _player.durationStream;

  /// 当前播放状态
  AudioPlayState get playState {
    if (_player.playerState.processingState == ProcessingState.loading) {
      return AudioPlayState.loading;
    }
    if (_player.playerState.processingState == ProcessingState.buffering) {
      return AudioPlayState.buffering;
    }
    if (_player.playing) {
      return AudioPlayState.playing;
    }
    if (_player.playerState.processingState == ProcessingState.completed) {
      return AudioPlayState.stop;
    }
    return AudioPlayState.paused;
  }

  /// 初始化播放器监听
  void _setupPlayerListeners() {
    // 监听播放完成事件
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _onAudioCompleted();
      }
    });

    // 监听位置变化以保存进度
    _player.positionStream.listen((position) {
      if (_currentBook != null && _currentChapter != null) {
        _saveReadProgress(position.inMilliseconds);
      }
    });
  }

  /// 音频播放完成处理
  void _onAudioCompleted() {
    _logger.info('Audio completed, handling next action based on play mode');

    switch (_playMode) {
      case AudioPlayMode.listEndStop:
        // 如果还有下一章，播放下一章
        if (_canPlayNext()) {
          playNext();
        } else {
          stop();
        }
        break;
      case AudioPlayMode.singleLoop:
        // 单章循环，重新播放当前章节
        _player.seek(Duration.zero);
        _player.play();
        break;
      case AudioPlayMode.random:
        // 随机播放
        playRandom();
        break;
      case AudioPlayMode.listLoop:
        // 列表循环
        if (_canPlayNext()) {
          playNext();
        } else {
          // 回到第一章
          playChapter(0);
        }
        break;
    }
  }

  /// 加载并播放音频书籍
  Future<void> loadAndPlay(
    Book book,
    BookChapter chapter,
    BookSource bookSource, {
    int startPosition = 0,
  }) async {
    try {
      _logger.info(
        'Loading audio: book=${book.name}, chapter=${chapter.title}',
      );

      _currentBook = book;
      _currentChapter = chapter;
      _bookSource = bookSource;

      // 获取音频URL
      final content = await _bookSourceService.getBookContent(
        bookSource,
        book,
        chapter,
      );

      // Content is nullable, check with null-aware operator
      if (content?.isEmpty ?? true) {
        throw Exception('未获取到音频链接');
      }

      final resolvedRequest = await _resolveAudioRequest(
        rawContent: content!.trim(),
        bookSource: bookSource,
        book: book,
        chapter: chapter,
      );
      _audioUrl = resolvedRequest.url;
      final headers = _mergeRequestHeaders(bookSource, resolvedRequest.headers);

      _logger.info(
        'Audio URL resolved: $_audioUrl, method=${resolvedRequest.method}, headers=${headers.length}',
      );

      // 设置音频源
      await _player.setUrl(
        _audioUrl,
        headers: headers.isEmpty ? null : headers,
      );

      // 设置播放速度
      await _player.setSpeed(_playbackSpeed);

      // 跳转到指定位置
      if (startPosition > 0) {
        await _player.seek(Duration(milliseconds: startPosition));
      }

      // 开始播放
      await _player.play();
    } catch (e) {
      _logger.severe('Failed to load and play audio', e);
      rethrow;
    }
  }

  /// 将章节内容解析为可播放请求（URL + headers）
  ///
  /// 对齐 legado Android 的 AnalyzeUrl 逻辑：
  /// - 支持规则 URL / JS 结果 / URL 选项
  /// - 支持从文本/HTML 中兜底提取音频链接
  Future<_ResolvedAudioRequest> _resolveAudioRequest({
    required String rawContent,
    required BookSource bookSource,
    required Book book,
    required BookChapter chapter,
  }) async {
    final candidates = _buildAudioUrlCandidates(rawContent);
    Exception? lastError;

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
        lastError = Exception(e.toString());
        _logger.warning('音频链接解析失败，尝试下一个候选: $candidate, error: $e');
      }
    }

    throw lastError ?? Exception('未解析到可播放音频链接');
  }

  /// 使用 AnalyzeUrl 解析单个候选链接
  Future<_ResolvedAudioRequest?> _tryAnalyzeRequest({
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
      throw Exception('暂不支持 $method 方法的音频请求');
    }

    final url = analyzer.getUrl().trim();
    if (url.isEmpty) {
      return null;
    }
    final parsedUri = Uri.tryParse(url);
    if (parsedUri == null || (!parsedUri.hasScheme && !url.startsWith('//'))) {
      return null;
    }

    final headers = analyzer.getHeaders() ?? const <String, String>{};
    return _ResolvedAudioRequest(url: url, headers: headers, method: method);
  }

  /// 构建候选链接列表（先原文，再从文本中提取 URL）
  List<String> _buildAudioUrlCandidates(String rawContent) {
    final candidates = <String>{};

    final normalizedRaw = _normalizeCandidate(rawContent);
    if (normalizedRaw.isNotEmpty) {
      candidates.add(normalizedRaw);
    }

    for (final match in _urlPattern.allMatches(rawContent)) {
      final candidate = _normalizeCandidate(match.group(0));
      if (candidate.isNotEmpty) {
        candidates.add(candidate);
      }
    }

    return candidates.toList(growable: false);
  }

  /// 清理候选链接文本
  String _normalizeCandidate(String? input) {
    if (input == null) return '';
    var value = input.trim();
    if (value.isEmpty) return value;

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

  /// 合并请求头：书源头 + URL 选项头（后者优先）
  Map<String, String> _mergeRequestHeaders(
    BookSource source,
    Map<String, String> analyzedHeaders,
  ) {
    final headers = _extractBookSourceHeaders(source);
    if (analyzedHeaders.isNotEmpty) {
      headers.addAll(analyzedHeaders);
    }
    return headers;
  }

  /// 解析书源 header 字段
  Map<String, String> _extractBookSourceHeaders(BookSource source) {
    final headers = <String, String>{};
    final rawHeader = source.header;
    if (rawHeader != null && rawHeader.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHeader);
        if (decoded is Map<String, dynamic>) {
          decoded.forEach((key, value) {
            headers[key] = value.toString();
          });
        }
      } catch (e) {
        _logger.warning('解析书源 Header 失败，忽略: $e');
      }
    }
    headers.putIfAbsent('User-Agent', () => 'Legado/1.0 (Flutter)');
    return headers;
  }

  /// 播放
  Future<void> play() async {
    await _player.play();
  }

  /// 暂停
  Future<void> pause() async {
    await _player.pause();
  }

  /// 停止
  Future<void> stop() async {
    await _player.stop();
    await _player.seek(Duration.zero);
  }

  /// 播放/暂停切换
  Future<void> togglePlayPause() async {
    if (_player.playing) {
      await pause();
    } else {
      await play();
    }
  }

  /// 跳转到指定位置
  Future<void> seekTo(Duration position) async {
    await _player.seek(position);
  }

  /// 调整播放速度
  Future<void> setSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 3.0);
    await _player.setSpeed(_playbackSpeed);
  }

  /// 增加速度
  Future<void> increaseSpeed([double delta = 0.1]) async {
    await setSpeed(_playbackSpeed + delta);
  }

  /// 减少速度
  Future<void> decreaseSpeed([double delta = 0.1]) async {
    await setSpeed(_playbackSpeed - delta);
  }

  /// 快进
  Future<void> fastForward([
    Duration duration = const Duration(seconds: 15),
  ]) async {
    final currentPosition = _player.position;
    final totalDuration = _player.duration ?? Duration.zero;
    final newPosition = currentPosition + duration;

    if (newPosition < totalDuration) {
      await _player.seek(newPosition);
    } else {
      await _player.seek(totalDuration);
    }
  }

  /// 快退
  Future<void> rewind([Duration duration = const Duration(seconds: 15)]) async {
    final currentPosition = _player.position;
    final newPosition = currentPosition - duration;

    if (newPosition > Duration.zero) {
      await _player.seek(newPosition);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  /// 切换播放模式
  void togglePlayMode() {
    _playMode = _playMode.next;
    _logger.info('Play mode changed to: ${_playMode.displayName}');
  }

  /// 设置播放模式
  void setPlayMode(AudioPlayMode mode) {
    _playMode = mode;
  }

  /// 播放指定章节
  Future<void> playChapter(
    int chapterIndex, {
    List<BookChapter>? chapters,
  }) async {
    if (_currentBook == null || _bookSource == null) {
      throw Exception('Book or book source is not initialized');
    }

    // 这里需要从数据库或缓存获取章节
    // 暂时使用传入的章节列表
    if (chapters != null && chapterIndex < chapters.length) {
      final chapter = chapters[chapterIndex];
      await loadAndPlay(_currentBook!, chapter, _bookSource!);
    }
  }

  /// 播放下一章
  Future<void> playNext() async {
    if (_currentBook == null || _currentChapter == null) return;

    final nextIndex = _currentChapter!.index + 1;
    if (nextIndex < _currentBook!.totalChapterNum) {
      _logger.info('Playing next chapter: $nextIndex');
    }
  }

  /// 播放上一章
  Future<void> playPrevious() async {
    if (_currentBook == null || _currentChapter == null) return;

    final prevIndex = _currentChapter!.index - 1;
    if (prevIndex >= 0) {
      _logger.info('Playing previous chapter: $prevIndex');
    }
  }

  /// 随机播放
  Future<void> playRandom() async {
    if (_currentBook == null) return;

    _logger.info('Playing random chapter');
  }

  /// 是否可以播放下一章
  bool _canPlayNext() {
    if (_currentBook == null || _currentChapter == null) return false;
    return _currentChapter!.index + 1 < _currentBook!.totalChapterNum;
  }

  /// 是否可以播放上一章
  bool canPlayPrevious() {
    if (_currentChapter == null) return false;
    return _currentChapter!.index > 0;
  }

  /// 设置定时关闭
  void setTimer(int minutes) {
    _timerMinutes = minutes;
    _logger.info('Timer set to $_timerMinutes minutes');

    if (minutes > 0) {}
  }

  /// 保存阅读进度
  void _saveReadProgress(int positionMs) {
    // 需要更新 Book 的 durChapterPos
  }

  /// 清理资源
  void dispose() {
    _player.dispose();
  }
}

class _ResolvedAudioRequest {
  final String url;
  final Map<String, String> headers;
  final String method;

  const _ResolvedAudioRequest({
    required this.url,
    required this.headers,
    required this.method,
  });
}
