import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:video_player/video_player.dart';
import 'package:logging/logging.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/pages/book/video/video_play_state.dart';
import 'package:legado_ios/pages/book/video/video_player_service.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';

/// 视频播放器状态管理
/// 负责管理视频播放的全局状态、进度同步和播放控制
class VideoPlayerProvider extends ChangeNotifier {
  final Logger _logger = Logger('VideoPlayerProvider');

  // 依赖注入
  final BookRepository _bookRepository;
  final ChapterRepository _chapterRepository;
  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;
  late final VideoPlayerService _videoService;

  /// 流订阅列表，用于在 dispose 时安全取消
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// 防止在 dispose 后调用服务或通知监听器
  bool _isDisposed = false;

  /// 防止并发章节切换（completion 与用户点击 Next/Prev race）
  bool _isTransitioning = false;
  // 状态字段

  /// 当前播放的书籍
  Book? _book;

  /// 当前书籍是否已在书架（仅书架内书籍持久化播放进度）
  bool _isBookInBookshelf = false;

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
  VideoPlayMode _playMode = VideoPlayMode.listEndStop;

  /// 定时关闭（分钟）
  int _timerMinutes = 0;

  /// 视频总时长
  Duration _duration = Duration.zero;

  /// 当前播放位置
  Duration _position = Duration.zero;

  /// 缓冲位置
  Duration _bufferedPosition = Duration.zero;

  /// 播放状态
  VideoPlayState _playState = VideoPlayState.stop;

  VideoPlayerProvider({
    required BookRepository bookRepository,
    required ChapterRepository chapterRepository,
    required BookSourceRepository bookSourceRepository,
    required BookSourceService bookSourceService,
  }) : _bookRepository = bookRepository,
       _chapterRepository = chapterRepository,
       _bookSourceRepository = bookSourceRepository,
       _bookSourceService = bookSourceService {
    _videoService = VideoPlayerService();
    _setupListeners();
  }

  // Getters

  /// 获取当前播放的书籍
  Book? get book => _book;

  /// 获取章节列表
  List<BookChapter> get chapters => _chapters;

  /// 获取当前章节索引
  int get currentChapterIndex => _currentChapterIndex;

  /// 获取当前章节
  BookChapter? get currentChapter =>
      _chapters.isNotEmpty && _currentChapterIndex < _chapters.length
      ? _chapters[_currentChapterIndex]
      : null;

  /// 是否正在加载
  bool get isLoading => _isLoading;

  /// 获取错误信息
  String? get errorMessage => _errorMessage;

  /// 获取播放速度
  double get playbackSpeed => _playbackSpeed;

  /// 获取播放模式
  VideoPlayMode get playMode => _playMode;

  /// 获取定时关闭时间（分钟）
  int get timerMinutes => _timerMinutes;

  /// 获取视频总时长
  Duration get duration => _duration;

  /// 获取当前播放位置
  Duration get position => _position;

  /// 获取缓冲位置
  Duration get bufferedPosition => _bufferedPosition;

  /// 获取播放状态
  VideoPlayState get playState => _playState;

  // 计算属性

  /// 是否正在播放
  bool get isPlaying => _playState == VideoPlayState.playing;

  /// 是否可以播放上一章
  bool get canPlayPrevious => _currentChapterIndex > 0;

  /// 是否可以播放下一章
  bool get canPlayNext => _currentChapterIndex < _chapters.length - 1;

  /// 播放进度（0.0 - 1.0）
  double get progress {
    if (_duration.inMilliseconds == 0) return 0;
    return _position.inMilliseconds / _duration.inMilliseconds;
  }

  /// 缓冲进度（0.0 - 1.0）
  double get bufferedProgress {
    if (_duration.inMilliseconds == 0) return 0;
    return _bufferedPosition.inMilliseconds / _duration.inMilliseconds;
  }

  /// 格式化时长为 MM:SS 格式
  ///
  /// [duration] 要格式化的时长
  /// 返回格式化后的字符串，如 "03:45"
  String formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// 获取视频播放器控制器（供 UI 层直接使用）
  VideoPlayerController? get controller => _videoService.controller;

  // Stream 监听

  /// 初始化播放器监听
  ///
  /// 监听来自 VideoPlayerService 的所有状态流，并同步到 Provider
  void _setupListeners() {
    // 监听播放状态变化
    _subscriptions.add(
      _videoService.stateStream.listen((state) {
        if (_isDisposed) return;
        _playState = state;
        notifyListeners();
      }),
    );

    // 监听播放位置变化
    _subscriptions.add(
      _videoService.positionStream.listen((position) {
        if (_isDisposed) return;
        _position = position;
        notifyListeners();
      }),
    );

    // 监听总时长变化
    _subscriptions.add(
      _videoService.durationStream.listen((duration) {
        if (_isDisposed) return;
        _duration = duration;
        notifyListeners();
      }),
    );

    // 监听缓冲位置变化
    _subscriptions.add(
      _videoService.bufferedStream.listen((bufferedPosition) {
        if (_isDisposed) return;
        _bufferedPosition = bufferedPosition;
        notifyListeners();
      }),
    );

    // 监听视频完成事件
    _subscriptions.add(
      _videoService.completedStream.listen((_) {
        if (_isDisposed) return;
        _handleVideoCompleted();
      }),
    );

    // 设置进度保存回调
    _videoService.onProgressChange = _saveProgress;
  }

  /// 保存播放进度到数据库
  ///
  /// [positionMs] 当前播放位置（毫秒）
  /// 更新书籍的阅读进度和时间戳
  Future<void> _saveProgress(int positionMs) async {
    if (_book == null) return;

    try {
      // 更新书籍进度
      final updatedBook = _book!.copyWith(
        durChapterIndex: _currentChapterIndex,
        durChapterPos: positionMs,
        durChapterTime: DateTime.now().millisecondsSinceEpoch,
      );

      if (_isBookInBookshelf) {
        await _bookRepository.updateBook(updatedBook);
      }
      _book = updatedBook;
    } catch (e) {
      _logger.warning('保存播放进度失败: $e');
    }
  }

  /// 处理视频播放完成事件，根据播放模式决定下一步
  Future<void> _handleVideoCompleted() async {
    if (_isDisposed || _isTransitioning) return;
    _isTransitioning = true;
    try {
      switch (_playMode) {
        case VideoPlayMode.listEndStop:
          if (canPlayNext) {
            await _guardedPlayNext();
          } else {
            await _guardedStop();
          }
          break;

        case VideoPlayMode.singleLoop:
          await _guardedSeekTo(Duration.zero);
          await _guardedPlay();
          break;

        case VideoPlayMode.listLoop:
          if (canPlayNext) {
            await _guardedPlayNext();
          } else {
            await _guardedPlayChapter(0);
          }
          break;
      }
    } catch (e) {
      _logger.severe('视频播放完成处理失败', e);
      _setError(e.toString());
    } finally {
      _isTransitioning = false;
    }
  }

  Future<void> _guardedPlayNext() async {
    if (_isDisposed) return;
    if (!canPlayNext) return;
    try {
      _setLoading(true);
      _currentChapterIndex++;
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null || _isDisposed) return;
      await _videoService.loadAndPlay(_book!, currentChapter!, bookSource);
    } catch (e) {
      _logger.severe('播放下一章失败', e);
      _setError(e.toString());
    } finally {
      if (!_isDisposed) _setLoading(false);
    }
  }

  Future<void> _guardedPlayChapter(int chapterIndex) async {
    if (_isDisposed) return;
    if (chapterIndex < 0 || chapterIndex >= _chapters.length) return;
    try {
      _setLoading(true);
      _currentChapterIndex = chapterIndex;
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null || _isDisposed) return;
      await _videoService.loadAndPlay(_book!, currentChapter!, bookSource);
    } catch (e) {
      _logger.severe('播放指定章节失败', e);
      _setError(e.toString());
    } finally {
      if (!_isDisposed) _setLoading(false);
    }
  }

  Future<void> _guardedPlayPrevious() async {
    if (_isDisposed) return;
    if (!canPlayPrevious) return;
    try {
      _setLoading(true);
      _currentChapterIndex--;
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (bookSource == null || _isDisposed) return;
      await _videoService.loadAndPlay(_book!, currentChapter!, bookSource);
    } catch (e) {
      _logger.severe('播放上一章失败', e);
      _setError(e.toString());
    } finally {
      if (!_isDisposed) _setLoading(false);
    }
  }

  Future<void> _guardedStop() async {
    if (_isDisposed) return;
    await _videoService.stop();
  }

  Future<void> _guardedSeekTo(Duration position) async {
    if (_isDisposed) return;
    await _videoService.seekTo(position);
  }

  Future<void> _guardedPlay() async {
    if (_isDisposed) return;
    await _videoService.play();
  }

  // 公开方法（代理 VideoPlayerService）

  /// 加载书籍并开始播放
  ///
  /// [bookUrl] 书籍 URL
  /// 返回是否加载成功
  Future<bool> loadAndPlay(String bookUrl, {Book? fallbackBook}) async {
    if (_isDisposed || _isTransitioning) return false;
    _isTransitioning = true;
    try {
      _setLoading(true);
      _clearError();

      // 1. 加载书籍信息
      final dbBook = await _bookRepository.getBookByUrl(bookUrl);
      if (_isDisposed) return false;
      _book = dbBook ?? fallbackBook;
      if (_book == null) {
        throw Exception('书籍不存在');
      }
      _isBookInBookshelf = dbBook != null;

      // 2. 加载书源
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        _book!.origin,
      );
      if (_isDisposed) return false;
      if (bookSource == null) {
        throw Exception('书源不存在');
      }

      // 3. 加载章节列表
      _chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
      if (_isDisposed) return false;

      // 章节为空时尝试从书源补拉（与音频阅读器保持一致）
      if (_chapters.isEmpty) {
        final fetchedChapters = await _bookSourceService.getChapterList(
          bookSource,
          _book!,
          timeout: const Duration(seconds: 30),
        );
        if (_isDisposed) return false;
        if (fetchedChapters.isNotEmpty) {
          final updated = await _chapterRepository.replaceToc(
            _book!,
            fetchedChapters,
            reversed: false,
          );
          if (_isDisposed) return false;
          _book = updated;
          _chapters = fetchedChapters;
        }
      }

      if (_chapters.isEmpty) {
        throw Exception('章节列表为空');
      }

      // 4. 设置当前章节索引
      _currentChapterIndex = _book!.durChapterIndex;
      if (_currentChapterIndex < 0 ||
          _currentChapterIndex >= _chapters.length) {
        _currentChapterIndex = 0;
      }

      // 5. 开始播放
      await _videoService.loadAndPlay(
        _book!,
        currentChapter!,
        bookSource,
        startPosition: _book!.durChapterPos,
      );

      if (!_isDisposed) _setLoading(false);
      return true;
    } catch (e) {
      _logger.severe('加载并播放视频书籍失败', e);
      if (!_isDisposed) {
        _setError(e.toString());
        _setLoading(false);
      }
      return false;
    } finally {
      _isTransitioning = false;
    }
  }

  /// 播放
  Future<void> play() async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.play();
    } catch (e) {
      _logger.severe('播放失败', e);
      _setError(e.toString());
    }
  }

  /// 暂停
  Future<void> pause() async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.pause();
    } catch (e) {
      _logger.severe('暂停失败', e);
      _setError(e.toString());
    }
  }

  /// 停止
  Future<void> stop() async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.stop();
    } catch (e) {
      _logger.severe('停止失败', e);
      _setError(e.toString());
    }
  }

  /// 播放/暂停切换
  Future<void> togglePlayPause() async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.togglePlayPause();
    } catch (e) {
      _logger.severe('切换播放状态失败', e);
      _setError(e.toString());
    }
  }

  /// 播放下一章
  Future<void> playNext() async {
    if (_isDisposed || _isTransitioning) return;
    if (!canPlayNext) {
      _logger.info('已是最后一章');
      return;
    }
    _isTransitioning = true;
    try {
      await _guardedPlayNext();
    } finally {
      _isTransitioning = false;
    }
  }

  /// 播放上一章
  Future<void> playPrevious() async {
    if (_isDisposed || _isTransitioning) return;
    if (!canPlayPrevious) {
      _logger.info('已是第一章');
      return;
    }
    _isTransitioning = true;
    try {
      await _guardedPlayPrevious();
    } finally {
      _isTransitioning = false;
    }
  }

  /// 播放指定章节
  ///
  /// [chapterIndex] 章节索引
  Future<void> playChapter(int chapterIndex) async {
    if (_isDisposed || _isTransitioning) return;
    if (chapterIndex < 0 || chapterIndex >= _chapters.length) {
      _logger.warning('章节索引超出范围: $chapterIndex');
      return;
    }
    _isTransitioning = true;
    try {
      await _guardedPlayChapter(chapterIndex);
    } finally {
      _isTransitioning = false;
    }
  }

  /// 跳转到指定位置
  ///
  /// [position] 目标位置
  Future<void> seekTo(Duration position) async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.seekTo(position);
    } catch (e) {
      _logger.severe('跳转失败', e);
      _setError(e.toString());
    }
  }

  /// 设置播放速度
  ///
  /// [speed] 播放速度（0.5 - 3.0）
  Future<void> setSpeed(double speed) async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.setSpeed(speed);
      if (_isDisposed) return;
      _playbackSpeed = speed;
      notifyListeners();
    } catch (e) {
      _logger.severe('设置播放速度失败', e);
      _setError(e.toString());
    }
  }

  /// 增加播放速度
  ///
  /// [delta] 速度增量，默认 0.1
  Future<void> increaseSpeed([double delta = 0.1]) async {
    await setSpeed(_playbackSpeed + delta);
  }

  /// 减少播放速度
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
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.fastForward(duration);
    } catch (e) {
      _logger.severe('快进失败', e);
      _setError(e.toString());
    }
  }

  /// 快退
  ///
  /// [duration] 快退时长，默认 15 秒
  Future<void> rewind([Duration duration = const Duration(seconds: 15)]) async {
    if (_isDisposed || _isTransitioning) return;
    try {
      await _videoService.rewind(duration);
    } catch (e) {
      _logger.severe('快退失败', e);
      _setError(e.toString());
    }
  }

  /// 切换播放模式
  ///
  /// 循环切换: listEndStop -> singleLoop -> listLoop -> listEndStop
  void togglePlayMode() {
    if (_isDisposed) return;
    _playMode = _playMode.next;
    _videoService.setPlayMode(_playMode);
    notifyListeners();
  }

  /// 设置播放模式
  ///
  /// [mode] 目标播放模式
  void setPlayMode(VideoPlayMode mode) {
    if (_isDisposed) return;
    _playMode = mode;
    _videoService.setPlayMode(mode);
    notifyListeners();
  }

  /// 设置定时关闭
  ///
  /// [minutes] 定时时长（分钟）
  void setTimer(int minutes) {
    if (_isDisposed) return;
    _timerMinutes = minutes;
    _videoService.setTimer(minutes);
    notifyListeners();
  }

  /// 增加定时器
  ///
  /// [minutes] 增加的分钟数
  void addTimer(int minutes) {
    if (_isDisposed) return;
    setTimer(_timerMinutes + minutes);
  }

  // 内部辅助方法

  /// 设置加载状态
  void _setLoading(bool loading) {
    if (_isDisposed) return;
    _isLoading = loading;
    notifyListeners();
  }

  /// 设置错误信息
  void _setError(String message) {
    if (_isDisposed) return;
    _errorMessage = message;
    notifyListeners();
  }

  /// 清除错误信息
  void _clearError() {
    if (_isDisposed) return;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _videoService.dispose();
    super.dispose();
  }
}
