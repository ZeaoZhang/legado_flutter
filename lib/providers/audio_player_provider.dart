import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/pages/book/audio/audio_play_state.dart';
import 'package:legado_ios/pages/book/audio/audio_player_service.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';

/// 音频播放器状态管理
class AudioPlayerProvider extends ChangeNotifier {
  final Logger _logger = Logger('AudioPlayerProvider');
  final BookRepository _bookRepository;
  final ChapterRepository _chapterRepository;
  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;

  late final AudioPlayerService _audioService;

  /// 当前书籍
  Book? _book;

  /// 章节列表
  List<BookChapter> _chapters = [];

  /// 当前章节索引
  int _currentChapterIndex = 0;

  /// 是否加载中
  bool _isLoading = false;

  /// 错误信息
  String? _errorMessage;

  /// 播放速度
  double _playbackSpeed = 1.0;

  /// 播放模式
  AudioPlayMode _playMode = AudioPlayMode.listEndStop;

  /// 定时关闭(分钟)
  int _timerMinutes = 0;

  /// 音频时长
  Duration _duration = Duration.zero;

  /// 当前播放位置
  Duration _position = Duration.zero;

  /// 缓冲位置
  Duration _bufferedPosition = Duration.zero;

  /// 播放状态
  AudioPlayState _playState = AudioPlayState.stop;

  AudioPlayerProvider({
    required BookRepository bookRepository,
    required ChapterRepository chapterRepository,
    required BookSourceRepository bookSourceRepository,
    required BookSourceService bookSourceService,
  }) : _bookRepository = bookRepository,
       _chapterRepository = chapterRepository,
       _bookSourceRepository = bookSourceRepository,
       _bookSourceService = bookSourceService {
    _audioService = AudioPlayerService(_bookSourceService);
    _setupListeners();
  }

  // Getters
  Book? get book => _book;
  List<BookChapter> get chapters => _chapters;
  int get currentChapterIndex => _currentChapterIndex;
  BookChapter? get currentChapter =>
      _chapters.isNotEmpty && _currentChapterIndex < _chapters.length
      ? _chapters[_currentChapterIndex]
      : null;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  double get playbackSpeed => _playbackSpeed;
  AudioPlayMode get playMode => _playMode;
  int get timerMinutes => _timerMinutes;
  Duration get duration => _duration;
  Duration get position => _position;
  Duration get bufferedPosition => _bufferedPosition;
  AudioPlayState get playState => _playState;

  bool get isPlaying => _playState == AudioPlayState.playing;
  bool get canPlayPrevious => _currentChapterIndex > 0;
  bool get canPlayNext => _currentChapterIndex < _chapters.length - 1;

  /// 进度百分比
  double get progress {
    if (_duration.inMilliseconds == 0) return 0;
    return _position.inMilliseconds / _duration.inMilliseconds;
  }

  /// 格式化时间
  String formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// 初始化播放器监听
  void _setupListeners() {
    // 监听播放状态变化
    _audioService.playerStateStream.listen((playerState) {
      _updatePlayState(playerState);
    });

    // 监听播放位置变化
    _audioService.positionStream.listen((position) {
      _position = position;
      notifyListeners();
    });

    // 监听缓冲位置变化
    _audioService.bufferedPositionStream.listen((bufferedPosition) {
      if (bufferedPosition != null) {
        _bufferedPosition = bufferedPosition;
        notifyListeners();
      }
    });

    // 监听总时长变化
    _audioService.durationStream.listen((duration) {
      if (duration != null && duration > Duration.zero) {
        _duration = duration;
        notifyListeners();
      } else {
        _syncDurationFromChapterMetadata();
      }
    });
  }

  /// 同步章节元数据中的时长，避免无媒体时长时展示 0/0
  void _syncDurationFromChapterMetadata() {
    final chapterDurationMs = currentChapter?.end;
    if (chapterDurationMs == null || chapterDurationMs <= 0) {
      return;
    }
    final metadataDuration = Duration(milliseconds: chapterDurationMs);
    if (_duration != metadataDuration) {
      _duration = metadataDuration;
      notifyListeners();
    }
  }

  /// 重置播放进度状态
  void _resetPlaybackState() {
    _position = Duration.zero;
    _bufferedPosition = Duration.zero;
    _duration = Duration.zero;
  }

  /// 更新播放状态
  void _updatePlayState(PlayerState playerState) {
    final processingState = playerState.processingState;
    final playing = playerState.playing;

    if (processingState == ProcessingState.loading) {
      _playState = AudioPlayState.loading;
    } else if (processingState == ProcessingState.buffering) {
      _playState = AudioPlayState.buffering;
    } else if (playing) {
      _playState = AudioPlayState.playing;
    } else if (processingState == ProcessingState.completed) {
      _playState = AudioPlayState.stop;
    } else {
      _playState = AudioPlayState.paused;
    }

    notifyListeners();
  }

  /// 加载书籍并开始播放
  Future<bool> loadAndPlay(String bookUrl, {Book? fallbackBook}) async {
    try {
      _setLoading(true);
      _clearError();

      // 加载书籍信息
      final dbBook = await _bookRepository.getBookByUrl(bookUrl);
      _book = dbBook ?? fallbackBook;
      if (_book == null) {
        throw Exception('书籍不存在');
      }
      if (dbBook == null && fallbackBook != null) {
        await _bookRepository.insertOrUpdateBook(fallbackBook);
      }

      // 加载章节列表
      _chapters = await _chapterRepository.getChaptersByBookUrl(_book!.bookUrl);

      // 章节为空时尝试从书源补拉（与详情页“章节验证”逻辑保持一致）
      if (_chapters.isEmpty) {
        final source = await _bookSourceRepository.getBookSourceByUrl(
          _book!.origin,
        );
        if (source == null) {
          throw Exception('书源不存在');
        }

        final fetchedChapters = await _bookSourceService.getChapterList(
          source,
          _book!,
          timeout: const Duration(seconds: 30),
        );

        if (fetchedChapters.isNotEmpty) {
          _book = await _chapterRepository.replaceToc(
            _book!,
            fetchedChapters,
            reversed: false,
          );
          _chapters = fetchedChapters;
        }
      }

      if (_chapters.isEmpty) {
        throw Exception('章节列表为空');
      }

      // 加载书源
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null) {
        throw Exception('书源不存在');
      }

      // 设置当前章节索引
      _currentChapterIndex = _book!.durChapterIndex;
      if (_currentChapterIndex < 0 ||
          _currentChapterIndex >= _chapters.length) {
        _currentChapterIndex = 0;
      }
      _resetPlaybackState();
      _syncDurationFromChapterMetadata();

      // 开始播放
      await _audioService.loadAndPlay(
        _book!,
        currentChapter!,
        bookSource,
        startPosition: _book!.durChapterPos,
      );

      _setLoading(false);
      return true;
    } catch (e) {
      _logger.severe('Failed to load and play audio book', e);
      _setError(e.toString());
      _setLoading(false);
      return false;
    }
  }

  /// 播放/暂停
  Future<void> togglePlayPause() async {
    try {
      await _audioService.togglePlayPause();
    } catch (e) {
      _logger.severe('Failed to toggle play/pause', e);
      _setError(e.toString());
    }
  }

  /// 播放
  Future<void> play() async {
    try {
      await _audioService.play();
    } catch (e) {
      _logger.severe('Failed to play', e);
      _setError(e.toString());
    }
  }

  /// 暂停
  Future<void> pause() async {
    try {
      await _audioService.pause();
    } catch (e) {
      _logger.severe('Failed to pause', e);
      _setError(e.toString());
    }
  }

  /// 停止
  Future<void> stop() async {
    try {
      await _audioService.stop();
    } catch (e) {
      _logger.severe('Failed to stop', e);
      _setError(e.toString());
    }
  }

  /// 播放下一章
  Future<void> playNext() async {
    if (!canPlayNext) return;

    try {
      _setLoading(true);
      _currentChapterIndex++;
      _resetPlaybackState();
      _syncDurationFromChapterMetadata();

      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null) {
        throw Exception('书源不存在');
      }

      await _audioService.loadAndPlay(_book!, currentChapter!, bookSource);

      _setLoading(false);
    } catch (e) {
      _logger.severe('Failed to play next chapter', e);
      _setError(e.toString());
      _setLoading(false);
    }
  }

  /// 播放上一章
  Future<void> playPrevious() async {
    if (!canPlayPrevious) return;

    try {
      _setLoading(true);
      _currentChapterIndex--;
      _resetPlaybackState();
      _syncDurationFromChapterMetadata();

      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null) {
        throw Exception('书源不存在');
      }

      await _audioService.loadAndPlay(_book!, currentChapter!, bookSource);

      _setLoading(false);
    } catch (e) {
      _logger.severe('Failed to play previous chapter', e);
      _setError(e.toString());
      _setLoading(false);
    }
  }

  /// 播放指定章节
  Future<void> playChapter(int chapterIndex) async {
    if (chapterIndex < 0 || chapterIndex >= _chapters.length) return;

    try {
      _setLoading(true);
      _currentChapterIndex = chapterIndex;
      _resetPlaybackState();
      _syncDurationFromChapterMetadata();

      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null) {
        throw Exception('书源不存在');
      }

      await _audioService.loadAndPlay(_book!, currentChapter!, bookSource);

      _setLoading(false);
    } catch (e) {
      _logger.severe('Failed to play chapter', e);
      _setError(e.toString());
      _setLoading(false);
    }
  }

  /// 跳转到指定位置
  Future<void> seekTo(Duration position) async {
    try {
      await _audioService.seekTo(position);
    } catch (e) {
      _logger.severe('Failed to seek', e);
      _setError(e.toString());
    }
  }

  /// 设置播放速度
  Future<void> setSpeed(double speed) async {
    try {
      await _audioService.setSpeed(speed);
      _playbackSpeed = speed;
      notifyListeners();
    } catch (e) {
      _logger.severe('Failed to set speed', e);
      _setError(e.toString());
    }
  }

  /// 增加播放速度
  Future<void> increaseSpeed() async {
    await setSpeed(_playbackSpeed + 0.1);
  }

  /// 减少播放速度
  Future<void> decreaseSpeed() async {
    await setSpeed(_playbackSpeed - 0.1);
  }

  /// 快进
  Future<void> fastForward() async {
    try {
      await _audioService.fastForward();
    } catch (e) {
      _logger.severe('Failed to fast forward', e);
      _setError(e.toString());
    }
  }

  /// 快退
  Future<void> rewind() async {
    try {
      await _audioService.rewind();
    } catch (e) {
      _logger.severe('Failed to rewind', e);
      _setError(e.toString());
    }
  }

  /// 切换播放模式
  void togglePlayMode() {
    _playMode = _playMode.next;
    _audioService.setPlayMode(_playMode);
    notifyListeners();
  }

  /// 设置定时关闭
  void setTimer(int minutes) {
    _timerMinutes = minutes;
    _audioService.setTimer(minutes);
    notifyListeners();
  }

  /// 增加定时器
  void addTimer(int minutes) {
    setTimer(_timerMinutes + minutes);
  }

  // 内部方法
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void _setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  void _clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _audioService.dispose();
    super.dispose();
  }
}
