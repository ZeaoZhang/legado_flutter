import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cancellation_manager.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/page_anim_config.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart'
    hide SearchResult;
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/purchase/reading_presets.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:legado_ios/models/search_result.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';

import 'package:legado_ios/models/theme_info.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';
import 'package:legado_ios/models/reading/theme/reader_theme.dart';

enum ReadAloudState { stopped, loading, playing, paused, error }

ReadConfig readConfigForReaderTheme(String themeName) {
  switch (themeName.toLowerCase()) {
    case 'dark':
      return ReadConfig.darkConfig;
    case 'amoled':
      return ReadConfig.amoledConfig;
    case 'eyecare':
    case 'eye_care':
      return ReadConfig.eyeCareConfig;
    case 'parchment':
      return ReadConfig.parchmentConfig;
    case 'paper':
      return ReadConfig.parchmentConfig.copyWith(theme: 'paper');
    case 'warm_yellow':
      return ReadConfig.defaultConfig.copyWith(
        theme: 'warm_yellow',
        bgColorHex: '#FFFFF8DC',
        textColorHex: '#FF3E3A2F',
      );
    case 'gray':
      return ReadConfig.defaultConfig.copyWith(
        theme: 'gray',
        bgColorHex: '#FFE8E8E8',
        textColorHex: '#FF2C2C2C',
      );
    case 'blue_eye_care':
      return ReadConfig.defaultConfig.copyWith(
        theme: 'blue_eye_care',
        bgColorHex: _colorToHex(ReaderTheme.blueEyeCare.backgroundColor),
        textColorHex: _colorToHex(ReaderTheme.blueEyeCare.textColor),
      );
    case 'quiet_night':
      return ReadConfig.darkConfig.copyWith(
        theme: 'quiet_night',
        bgColorHex: _colorToHex(ReaderTheme.quietNight.backgroundColor),
        textColorHex: _colorToHex(ReaderTheme.quietNight.textColor),
      );
    case 'warm_paper':
      return ReadConfig.parchmentConfig.copyWith(
        theme: 'warm_paper',
        bgColorHex: _colorToHex(ReaderTheme.warmPaper.backgroundColor),
        textColorHex: _colorToHex(ReaderTheme.warmPaper.textColor),
      );
    case 'light':
    case 'default':
    default:
      return ReadConfig.defaultConfig;
  }
}

List<ThemeInfo> availableReaderThemes() {
  return <ThemeInfo>[
    ThemeInfo(
      name: '日间',
      id: 'light',
      config: readConfigForReaderTheme('light'),
    ),
    ThemeInfo(name: '夜间', id: 'dark', config: readConfigForReaderTheme('dark')),
    ThemeInfo(
      name: 'AMOLED',
      id: 'amoled',
      config: readConfigForReaderTheme('amoled'),
    ),
    ThemeInfo(
      name: '静谧夜',
      id: 'quiet_night',
      config: readConfigForReaderTheme('quiet_night'),
    ),
    ThemeInfo(
      name: '护眼',
      id: 'eye_care',
      config: readConfigForReaderTheme('eye_care'),
    ),
    ThemeInfo(
      name: '羊皮纸',
      id: 'parchment',
      config: readConfigForReaderTheme('parchment'),
    ),
    ThemeInfo(
      name: '暖纸',
      id: 'warm_paper',
      config: readConfigForReaderTheme('warm_paper'),
    ),
    ThemeInfo(
      name: '淡蓝',
      id: 'blue_eye_care',
      config: readConfigForReaderTheme('blue_eye_care'),
    ),
  ];
}

ReadConfig applyReaderThemeToConfig(
  ReadConfig currentConfig,
  String themeName,
) {
  final themeConfig = readConfigForReaderTheme(themeName);
  return currentConfig.copyWith(
    theme: themeConfig.theme,
    bgColorHex: themeConfig.bgColorHex,
    textColorHex: themeConfig.textColorHex,
  );
}

String readerThemeNameForConfig(ReadConfig config) {
  final themeId = _normalizeReaderThemeId(config.theme);
  final theme = availableReaderThemes().where(
    (theme) => _normalizeReaderThemeId(theme.id) == themeId,
  );
  if (theme.isNotEmpty) return theme.first.name;

  final currentBg = config.backgroundColor.toARGB32();
  final currentText = config.textColor.toARGB32();
  for (final theme in availableReaderThemes()) {
    if (currentBg == theme.config.backgroundColor.toARGB32() &&
        currentText == theme.config.textColor.toARGB32()) {
      return theme.name;
    }
  }
  return '自定义';
}

/// 阅读书籍状态管理 (Unified Provider)
class ReadBookProvider with ChangeNotifier implements TTSServiceDelegate {
  final BookReadingService _readingService; // Injected
  final BookmarkService _bookmarkService; // Injected
  final ReadConfigManager _configService; // Injected
  final BrightnessControlService _brightnessService; // Injected
  final TTSService _ttsService; // Injected
  TTSConfigProvider? _aloudConfig;
  TTSConfigProvider get _ttsConfig =>
      _aloudConfig ??= TTSConfigProvider(ttsService: _ttsService);
  List<int> _spokenLineStarts = [];
  int _aloudGeneration = 0;
  bool _ownsAloudQueue = false;
  final ReadingStatsRepository _readingStatsRepository;
  final EffectiveReplaceService _effectiveReplaceService; // New dependency

  /// 请求取消管理器
  final CancellationManager _cancellation = CancellationManager();

  bool _showMenu = false;
  bool get showMenu => _showMenu;

  bool _showChapterList = false;
  bool get showChapterList => _showChapterList;

  Timer? _readingTimer;

  static const _statsCheckpointSeconds = 15;
  ReadingStats? _readingStats;
  Future<void>? _statsWrite;
  int _secondsSinceStatsCheckpoint = 0;
  bool _changingSource = false;

  int _currentPageIndex = 0;
  int _scrollJumpRevision = 0;
  int get scrollJumpRevision => _scrollJumpRevision;

  List<TextPage> _currentPages = [];
  String? _pagedBookUrl;
  int _paginationGeneration = 0;
  int _viewportRevision = 0;

  TextPageFactory? _pageFactory;

  // 底部安全区高度（用于分页时预留底部进度条空间）
  double _bottomSafeArea = 0;
  double _bottomOverlayHeight = 0;
  // 顶部章节名栏高度（用于分页时避免正文与顶部章节名重叠）
  double _topOverlayHeight = 0;
  // 最近一次用于分页的可用视口尺寸（SafeArea + LayoutBuilder）
  Size? _lastPageSize;
  Size? get currentPageSize => _lastPageSize;

  bool _isFullScreen = false;
  bool get isFullScreen => _isFullScreen;

  ReadAloudState _readAloudState = ReadAloudState.stopped;
  ReadAloudState get readAloudState => _readAloudState;

  int? _ttsHighlightStart;
  int? get ttsHighlightStart => _ttsHighlightStart;

  int? _ttsHighlightEnd;
  int? get ttsHighlightEnd => _ttsHighlightEnd;

  int _currentParagraph = 0;
  int get currentParagraph => _currentParagraph;

  int _totalParagraphs = 0;
  int get totalParagraphs => _totalParagraphs;

  double _ttsProgress = 0.0;
  double get ttsProgress => _ttsProgress;

  String? _readAloudErrorMessage;
  String? get readAloudErrorMessage => _readAloudErrorMessage;

  ClickAreaConfig? _clickAreaConfig;
  ClickAreaConfig? get clickAreaConfig => _clickAreaConfig;

  bool _isDisposed = false;
  bool _isLoading = false;
  bool get isLoading => _isLoading;
  String? _loadingHint;
  String? get loadingHint => _loadingHint;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  NeedsLoginException? _needsLoginException;
  NeedsLoginException? get needsLoginException => _needsLoginException;

  bool _isFixingMetadata = false;
  bool get isFixingMetadata => _isFixingMetadata;

  String? _metadataFixMessage;
  String? get metadataFixMessage => _metadataFixMessage;

  Book? get currentBook => _readingService.currentBook;
  BookChapter? get currentChapter => _readingService.currentChapter;
  String? get currentChapterContent => _readingService.currentChapterContent;
  Future<String?> readChapterForSearch(BookChapter chapter) =>
      _readingService.readChapterForSearch(chapter);
  void clearSearchTextCache() => _readingService.clearSearchTextCache();
  int get currentChapterIndex => _readingService.currentChapterIndex;
  int get currentPageIndex => _currentPageIndex;
  List<TextPage> get currentPages => _currentPages;
  TextPage? get currentPage =>
      _currentPageIndex >= 0 && _currentPageIndex < _currentPages.length
      ? _currentPages[_currentPageIndex]
      : null;
  List<BookChapter> get chapters => _readingService.chapters;
  int get currentChapterNumber =>
      _readingService.chapterNumbering.numberAt(currentChapterIndex);
  int get readableChapterCount => _readingService.chapterNumbering.count;
  bool get hasNextChapter =>
      readableRow(chapters, currentChapterIndex + 1) != null;
  bool get hasPreviousChapter =>
      readableRow(chapters, currentChapterIndex - 1, backwards: true) != null;
  ReadConfig get readConfig => _readingService.readConfig;
  ReaderPapers papers = (day: null, night: null);

  bool get isPlayingAloud => _readAloudState == ReadAloudState.playing;

  /// 检测当前内容是否为漫画内容（包含 <img> 标签）
  bool get isMangaContent {
    final content = currentChapterContent;
    if (content == null || content.isEmpty) return false;
    return content.contains('<img');
  }

  /// 从漫画内容中提取图片 URL 列表
  List<String> get mangaImageUrls {
    return mangaImageRequests.map((e) => e.imageUrl).toList();
  }

  /// 从漫画内容中提取图片请求（含可选 headers）
  List<MangaImageRequest> get mangaImageRequests {
    return MangaImageParser.parse(currentChapterContent);
  }

  double get speechRate => _ttsService.speechRate;
  double get pitch => _ttsService.pitch;
  double get speechVolume => _ttsService.volume;
  bool get usesNetworkVoice => _aloudConfig?.engine == TTSEngine.http;
  String? get tuningSaveError => _aloudConfig?.saveError;

  bool _isAutoScrolling = false;
  bool get isAutoScrolling => _isAutoScrolling;

  Timer? _autoScrollTimer;
  Future<void> _configSaveQueue = Future.value();
  double _readerBrightness = 0.5;
  bool _hasReaderBrightness = false;
  int _brightnessRevision = 0;
  ({bool isCustom, double value})? _brightnessBeforeChange;
  double get readerBrightness => _readerBrightness;
  bool get hasReaderBrightness => _hasReaderBrightness;

  ReadBookProvider({
    required ReadingStatsRepository readingStatsRepository,
    required EffectiveReplaceService effectiveReplaceService,
    required BookmarkService bookmarkService,
    required ReadConfigManager configService,
    required BrightnessControlService brightnessService,
    required TTSService ttsService,
    required BookReadingService readingService,
  }) : _readingStatsRepository = readingStatsRepository,
       _effectiveReplaceService = effectiveReplaceService,
       _bookmarkService = bookmarkService,
       _configService = configService,
       _brightnessService = brightnessService,
       _ttsService = ttsService,
       _readingService = readingService {
    _ttsService.addDelegate(this);

    // 设置元数据修复状态回调
    _readingService.onMetadataFixingChanged = (bool isFixing, String? message) {
      _isFixingMetadata = isFixing;
      _metadataFixMessage = message;
      notifyListeners();
    };
  }

  Future<void> loadReaderBrightness() async {
    if (_brightnessBeforeChange != null) return;
    final revision = ++_brightnessRevision;
    try {
      final current = await _brightnessService.getCurrentBrightness();
      final custom = await _brightnessService.hasApplicationBrightness();
      if (_isDisposed || revision != _brightnessRevision) return;
      _readerBrightness = current.clamp(0.0, 1.0);
      _hasReaderBrightness = custom;
    } catch (e) {
      AppLogger.instance.debug('加载阅读亮度失败: $e');
      return;
    }
    notifyListeners();
  }

  // Undo must restore ownership too: a pre-existing override belongs to the
  // caller, whereas one set in this reader must be released on exit.
  Future<void> Function() captureBrightnessUndo() {
    if (!_hasReaderBrightness) return resetReaderBrightness;
    final baseline = _brightnessBeforeChange;
    final value = _readerBrightness;
    return () {
      _brightnessBeforeChange = baseline;
      return _applyBrightness(value);
    };
  }

  Future<void> updateReaderBrightness(double brightness) {
    _brightnessBeforeChange ??= (
      isCustom: _hasReaderBrightness,
      value: _readerBrightness,
    );
    return _applyBrightness(brightness.clamp(0.0, 1.0));
  }

  Future<void> _applyBrightness(double value) {
    _brightnessRevision++;
    _readerBrightness = value;
    _hasReaderBrightness = true;
    notifyListeners();
    return _brightnessService.setBrightness(value);
  }

  Future<void> resetReaderBrightness() async {
    if (!_hasReaderBrightness) return;
    final revision = ++_brightnessRevision;
    _brightnessBeforeChange = null;
    _hasReaderBrightness = false;
    await _brightnessService.resetBrightness();
    double? system;
    try {
      system = await _brightnessService.getSystemBrightness();
    } catch (e) {
      AppLogger.instance.debug('恢复系统亮度后读取失败: $e');
    }
    if (_isDisposed || revision != _brightnessRevision) return;
    if (system != null) _readerBrightness = system.clamp(0.0, 1.0);
    notifyListeners();
  }

  /// Flush the old position before a source migration can replace its row.
  Future<void> beforeSourceChange() async {
    if (_isDisposed || _isLoading) {
      throw StateError('Reader is not ready to change source');
    }
    final position = _saveCurrentPosition(isLifecycleSave: true);
    _changingSource = true;
    _invalidateAloud();
    await position;
    await _readingService.flushProgress();
  }

  ({
    List<BookChapter> chapters,
    String rawBody,
    String body,
    List<TextPage> pages,
    ReadConfig config,
    int viewportRevision,
  })?
  _preparedSource;

  Future<void> prepareSource(
    Book book,
    List<BookChapter> chapters,
    String body,
  ) async {
    if (!_changingSource ||
        _isDisposed ||
        currentPageSize == null ||
        book.durChapterPos != 0) {
      throw StateError('阅读器暂时无法换源');
    }
    final chapter = chapters[book.durChapterIndex];
    final config = readConfig;
    final previous = _preparedSource;
    final normalized =
        previous != null &&
            identical(previous.config, config) &&
            identical(previous.chapters, chapters) &&
            previous.rawBody == body
        ? previous.body
        : await _readingService.prepareBody(book, body, config);
    final size = currentPageSize!;
    final viewportRevision = _viewportRevision;
    final factory = TextPageFactory(config, _effectiveReplaceService);
    try {
      final pages = await factory.createPages(
        chapter,
        normalized,
        size,
        bottomSafeArea: _bottomSafeArea,
        bottomOverlayHeight: _bottomOverlayHeight,
        topOverlayHeight: _topOverlayHeight,
      );
      if (_isDisposed ||
          !_changingSource ||
          !pages.any((page) => page.textEnd > 0)) {
        throw StateError('未能排版新书源的章节，请重试');
      }
      _preparedSource = (
        chapters: chapters,
        rawBody: body,
        body: normalized,
        pages: pages,
        config: config,
        viewportRevision: viewportRevision,
      );
    } finally {
      factory.dispose();
    }
  }

  Future<void> activatePreparedSource(Book book) async {
    if (_isDisposed) return;
    var prepared = _preparedSource!;
    // The book and TOC transaction has already committed. An unavailable
    // cache or a failed resize must not leave progress bound to the old row.
    var cached = false;
    try {
      cached = await _readingService.isSourceChapterCached(
        book,
        prepared.chapters[book.durChapterIndex],
      );
    } catch (error) {
      AppLogger.instance.warning('换源后无法确认离线缓存：$error');
    }
    if (_isDisposed) return;
    while (prepared.viewportRevision != _viewportRevision ||
        !identical(prepared.config, readConfig)) {
      try {
        await prepareSource(book, prepared.chapters, prepared.rawBody);
      } catch (error) {
        if (_isDisposed) return;
        AppLogger.instance.warning('换源后重排失败，保留已验证的目标章排版：$error');
        break;
      }
      if (_isDisposed) return;
      prepared = _preparedSource!;
    }
    _preparedSource = null;
    _paginationGeneration++;
    _resetSelection();
    _highlightedSearchResult = null;
    _scrollAnchor = null;
    _readingService.adoptSource(
      book,
      prepared.chapters,
      prepared.body,
      isCurrentChapterCached: cached,
    );
    _currentPages = prepared.pages;
    _pagedBookUrl = book.bookUrl;
    _currentPageIndex = 0;
    _changingSource = false;
    _errorMessage = null;
    _needsLoginException = null;
    if (_readingStats?.bookUrl != book.bookUrl) {
      unawaited(_saveReadingStats());
      _readingStats = null;
    }
    unawaited(
      _ensureReadingStats().catchError((Object error) {
        AppLogger.instance.warning('换源后统计不可用：$error');
      }),
    );
    notifyListeners();
  }

  /// Restore progress tracking if the migration fails before reopening.
  void cancelSourceChange() {
    _preparedSource = null;
    _changingSource = false;
  }

  /// 打开书籍
  Future<void> openBook(Book book, {Size? pageSize}) async {
    if (_isDisposed || _isLoading) return;
    _invalidateAloud();
    _paginationGeneration++;
    _stopReadingTimer();
    final sourceChanged = _changingSource;
    if (!sourceChanged) {
      unawaited(_saveCurrentPosition(isLifecycleSave: true));
    }
    _changingSource = false;
    final outgoingStats = _saveReadingStats();
    _rememberPageSize(pageSize);
    _currentPages = [];
    _pagedBookUrl = null;
    _currentPageIndex = 0;
    _readingStats = null;
    _scrollAnchor = null;
    _isLoading = true;
    _loadingHint = '正在加载书籍...';
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();

    try {
      final config = _configService.loadReadConfig();
      papers = _configService.papers;
      if (_isDisposed) return;
      await _readingService.openBook(
        book,
        config: config,
        sourceChanged: sourceChanged,
      );
      if (_isDisposed) return;

      _pageFactory?.dispose();
      _pageFactory = TextPageFactory(readConfig, _effectiveReplaceService);
      // Read same-book statistics only after flushing the outgoing snapshot.
      await outgoingStats;
      if (_isDisposed) return;

      // Load reading stats and start timer
      await _ensureReadingStats();
      if (_isDisposed) return;
      await _createPages(preservePosition: true);
      if (_isDisposed) return;

      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
    } on NeedsLoginException catch (e) {
      if (_isDisposed) return;
      _needsLoginException = e;
      _errorMessage = e.userFriendlyMessage;
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('打开书籍失败(需要登录): $e');
    } catch (e) {
      if (_isDisposed) return;
      // 打开书籍失败时需要给 UI 可恢复入口，否则会出现“暂无内容且无法操作”的体验
      _errorMessage = '打开书籍失败: $e';
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('打开书籍失败: $e');
    }
  }

  void _restorePageAtOffset(int offset) {
    _currentPageIndex = 0;
    for (var index = 0; index < _currentPages.length; index++) {
      final page = _currentPages[index];
      if (page.textStart > offset) break;
      _currentPageIndex = index;
    }
  }

  Future<void> _createPages({bool preservePosition = false}) async {
    final generation = ++_paginationGeneration;
    final bookUrl = currentBook?.bookUrl;
    final chapter = currentChapter;
    final content = currentChapterContent;
    if (bookUrl == null || chapter == null || content == null) {
      _currentPages = [];
      _pagedBookUrl = null;
      return;
    }
    while (!_isDisposed && generation == _paginationGeneration) {
      final pageSize = _lastPageSize;
      if (pageSize == null) {
        _currentPages = [];
        _pagedBookUrl = null;
        return;
      }
      final viewportRevision = _viewportRevision;
      _pageFactory ??= TextPageFactory(readConfig, _effectiveReplaceService);
      final pages = await _pageFactory!.createPages(
        chapter,
        content,
        pageSize,
        bottomSafeArea: _bottomSafeArea,
        bottomOverlayHeight: _bottomOverlayHeight,
        topOverlayHeight: _topOverlayHeight,
      );
      if (_isDisposed ||
          generation != _paginationGeneration ||
          currentBook?.bookUrl != bookUrl ||
          currentChapter?.url != chapter.url ||
          currentChapter?.index != chapter.index ||
          currentChapterContent != content) {
        return;
      }
      // If a resize arrived during a load, this request still owns the
      // commit, but must paginate again with the latest viewport.
      if (viewportRevision != _viewportRevision) continue;

      // A user can turn a page while the new layout is being built.
      final page = currentPage;
      final book = currentBook;
      final savedOffset = book?.durChapterIndex == currentChapterIndex
          ? book?.durChapterPos
          : null;
      final visibleOffset =
          _pagedBookUrl == bookUrl && page?.chapterIndex == chapter.index
          ? page?.textStart
          : null;
      final spokenOffset =
          _ownsAloudQueue && _currentParagraph < _spokenLineStarts.length
          ? _spokenLineStarts[_currentParagraph]
          : null;
      final offset = preservePosition
          ? spokenOffset ??
                (visibleOffset != null ? _scrollAnchor : null) ??
                savedOffset ??
                visibleOffset ??
                0
          : null;
      _resetSelection();
      _currentPages = pages;
      _pagedBookUrl = bookUrl;
      _scrollAnchor = null;
      if (offset != null) {
        _restorePageAtOffset(offset);
        final restored = currentPage;
        if (animationType == PageFlipAnimation.scroll &&
            restored != null &&
            offset > restored.textStart &&
            offset <= restored.textEnd) {
          _scrollAnchor = offset;
        }
      }
      AppLogger.instance.debug('已创建 ${pages.length} 页');
      return;
    }
  }

  void _rememberPageSize(Size? pageSize) {
    if (pageSize == null || _lastPageSize == pageSize) return;
    _lastPageSize = pageSize;
    _viewportRevision++;
  }

  // --- Animation State ---
  PageFlipDirection _pageFlipDirection = PageFlipDirection.forward;
  PageFlipDirection get pageFlipDirection => _pageFlipDirection;

  PageFlipAnimation get animationType {
    return PageFlipAnimation.values[readConfig.pageAnim.clamp(
      0,
      PageFlipAnimation.values.length - 1,
    )];
  }

  Future<void> updateAnimationType(
    PageFlipAnimation type, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(pageAnim: type.index),
      pageSize: pageSize ?? _lastPageSize,
    );
  }

  // --- Navigation ---
  Future<bool> nextPage({Size? pageSize}) async {
    if (_isDisposed || _isLoading || _changingSource) return false;
    _pageFlipDirection = PageFlipDirection.forward;
    if (_currentPageIndex >= _currentPages.length - 1) {
      return await nextChapter(pageSize: pageSize);
    }
    jumpToPage(_currentPageIndex + 1);
    return true;
  }

  Future<bool> previousPage({Size? pageSize}) async {
    if (_isDisposed || _isLoading || _changingSource) return false;
    _pageFlipDirection = PageFlipDirection.backward;
    if (_currentPageIndex == 0) {
      return _moveToPreviousChapter(pageSize: pageSize, startAtLastPage: true);
    }
    jumpToPage(_currentPageIndex - 1);
    return true;
  }

  Future<bool> nextChapter({Size? pageSize}) =>
      _nextChapter(pageSize: pageSize);

  Future<bool> _nextChapter({Size? pageSize, bool forAloud = false}) async {
    if (_isDisposed || _isLoading || _changingSource || !hasNextChapter) {
      return false;
    }
    if (!forAloud) _invalidateAloud();
    final revision = _readingService.reserveNavigationRevision();
    _rememberPageSize(pageSize);
    _paginationGeneration++;
    _isLoading = true;
    _loadingHint = '正在加载下一章...';
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();
    try {
      final success = await _readingService.nextChapter();
      if (_isDisposed) return false;
      if (success) {
        await _createPages();
        if (_isDisposed) return false;
        _currentPageIndex = 0;
        await _ensureReadingStats();
        if (_isDisposed) return false;
      }
      _isLoading = false;
      _loadingHint = null;
      if (success) {
        unawaited(_saveCurrentPosition(navigationRevision: revision));
      }
      notifyListeners();
      return success;
    } on NeedsLoginException catch (e) {
      if (_isDisposed) return false;
      _needsLoginException = e;
      _errorMessage = e.userFriendlyMessage;
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('切换下一章失败(需要登录): $e');
      return false;
    } catch (e) {
      if (_isDisposed) return false;
      _errorMessage = '切换下一章失败: $e';
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('切换下一章失败: $e');
      return false;
    }
  }

  Future<bool> previousChapter({Size? pageSize}) =>
      _moveToPreviousChapter(pageSize: pageSize);

  Future<bool> _moveToPreviousChapter({
    Size? pageSize,
    bool startAtLastPage = false,
  }) async {
    if (_isDisposed || _isLoading || _changingSource || !hasPreviousChapter) {
      return false;
    }
    _invalidateAloud();
    final revision = _readingService.reserveNavigationRevision();
    _rememberPageSize(pageSize);
    _paginationGeneration++;
    _isLoading = true;
    _loadingHint = '正在加载上一章...';
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();
    try {
      final success = await _readingService.previousChapter();
      if (_isDisposed) return false;
      if (success) {
        await _createPages();
        if (_isDisposed) return false;
        _currentPageIndex = startAtLastPage && _currentPages.isNotEmpty
            ? _currentPages.length - 1
            : 0;
        await _ensureReadingStats();
        if (_isDisposed) return false;
      }
      _isLoading = false;
      _loadingHint = null;
      if (success) {
        unawaited(_saveCurrentPosition(navigationRevision: revision));
      }
      notifyListeners();
      return success;
    } on NeedsLoginException catch (e) {
      if (_isDisposed) return false;
      _needsLoginException = e;
      _errorMessage = e.userFriendlyMessage;
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('切换上一章失败(需要登录): $e');
      return false;
    } catch (e) {
      if (_isDisposed) return false;
      _errorMessage = '切换上一章失败: $e';
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('切换上一章失败: $e');
      return false;
    }
  }

  Future<void> jumpToChapter(
    int chapterIndex, {
    Size? pageSize,
    bool cacheOnly = false,
    int? characterOffset,
  }) async {
    if (_isDisposed ||
        _isLoading ||
        _changingSource ||
        chapterIndex < 0 ||
        chapterIndex >= chapters.length) {
      return;
    }
    _invalidateAloud();
    final revision = _readingService.reserveNavigationRevision();
    _rememberPageSize(pageSize);
    _paginationGeneration++;
    _isLoading = true;
    _loadingHint = '正在跳转到第${chapterIndex + 1}章...';
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();
    try {
      if (cacheOnly) {
        await _readingService.loadOfflineChapter(chapterIndex);
      } else {
        await _readingService.jumpToChapter(chapterIndex);
      }
      if (_isDisposed) return;
      await _createPages();
      if (_isDisposed) return;
      _restorePageAtOffset(characterOffset ?? 0);
      await _ensureReadingStats();
      if (_isDisposed) return;
      _isLoading = false;
      _loadingHint = null;
      unawaited(_saveCurrentPosition(navigationRevision: revision));
      notifyListeners();
    } on NeedsLoginException catch (e) {
      if (_isDisposed) return;
      _needsLoginException = e;
      _errorMessage = e.userFriendlyMessage;
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('跳转章节失败(需要登录): $e');
    } catch (e) {
      if (_isDisposed) return;
      _errorMessage = '跳转章节失败: $e';
      _isLoading = false;
      _loadingHint = null;
      notifyListeners();
      AppLogger.instance.error('跳转章节失败: $e');
    }
  }

  Future<void> jumpToSearchResult(SearchResult result, {Size? pageSize}) async {
    if (_isDisposed || _isLoading || _changingSource) return;
    if (result.chapterIndex == currentChapterIndex && currentPages.isNotEmpty) {
      final position = result.charIndexInChapter;
      var index = 0;
      while (index + 1 < currentPages.length &&
          currentPages[index + 1].textStart <= position) {
        index++;
      }
      jumpToPage(index);
    } else {
      await jumpToChapter(
        result.chapterIndex,
        pageSize: pageSize,
        characterOffset: result.charIndexInChapter,
      );
    }
    if (!_isDisposed &&
        _errorMessage == null &&
        currentChapterIndex == result.chapterIndex) {
      highlightSearchResult(result);
    }
  }

  void _recordPageChange(int target) {
    final delta = target == _currentPageIndex + 1
        ? _currentPages[target].textStart -
              _currentPages[_currentPageIndex].textStart
        : 0;
    _readingService.recordPageChange(delta);
  }

  void jumpToPage(int pageIndex) {
    if (!_canTrackPage(pageIndex)) return;
    _scrollJumpRevision++;
    final moved = pageIndex != currentPageIndex;
    final save = moved || _scrollAnchor != null;
    if (moved) {
      _recordPageChange(pageIndex);
      _resetSelection();
    }
    _currentPageIndex = pageIndex;
    _scrollAnchor = null;
    if (save) unawaited(_saveCurrentPosition());
    notifyListeners();
  }

  bool _canTrackPage(int pageIndex) =>
      !_isDisposed &&
      !_isLoading &&
      !_changingSource &&
      pageIndex >= 0 &&
      pageIndex < _currentPages.length;

  ReadingPreset? _previousTypography;
  bool get canUndoTypography => _previousTypography != null;
  bool _applyingTypography = false;
  int? _scrollAnchor;
  int? get scrollRestoreOffset => _scrollAnchor;

  // A scroll viewport can straddle two pages. Remember the first fully
  // visible line, not the beginning of the mostly scrolled-away page.
  void rememberVisibleLine(
    double pixels,
    double height, {
    bool settled = true,
  }) {
    if (animationType != PageFlipAnimation.scroll ||
        pixels < 0 ||
        height <= 0) {
      return;
    }
    final index = (pixels / height).floor();
    if (!_canTrackPage(index)) return;
    final moved = index != currentPageIndex;
    if (moved) {
      _recordPageChange(index);
      _resetSelection();
      _currentPageIndex = index;
    }
    final top = pixels - index * height;
    final page = currentPages[index];
    int? anchor;
    for (final line in page.lines) {
      if (!line.isTitle && line.lineTop >= top - 0.5) {
        anchor = line.lineStart;
        break;
      }
    }
    _scrollAnchor =
        anchor ??
        (index + 1 < currentPages.length
            ? currentPages[index + 1].textStart
            : page.textEnd);
    // Track the line continuously for a mid-drag exit, but don't write all
    // intermediate pages during a single fling.
    if (settled && _scrollAnchor != currentBook?.durChapterPos) {
      unawaited(_saveCurrentPosition());
    }
    if (moved) notifyListeners();
  }

  Future<bool> undoTypography() async {
    final previous = _previousTypography;
    if (previous == null) return false;
    return _switchTypography(previous, undo: true);
  }

  Future<bool> applyTypography(ReadingPreset preset) =>
      _switchTypography(preset, undo: false);

  Future<bool> _switchTypography(
    ReadingPreset preset, {
    required bool undo,
  }) async {
    final chapter = currentChapter;
    final content = currentChapterContent;
    final size = currentPageSize;
    if (_isDisposed ||
        _applyingTypography ||
        isLoading ||
        _changingSource ||
        chapter == null ||
        content == null ||
        size == null) {
      return false;
    }
    _applyingTypography = true;
    final previous = readConfig;
    final generation = _paginationGeneration;
    bool active() =>
        !_isDisposed &&
        !_changingSource &&
        !isLoading &&
        generation == _paginationGeneration &&
        identical(previous, readConfig);
    TextPageFactory? factory;
    try {
      final next = preset.applyTo(previous);
      factory = TextPageFactory(next, _effectiveReplaceService);
      final pages = await factory.createPages(
        chapter,
        content,
        size,
        bottomSafeArea: _bottomSafeArea,
        bottomOverlayHeight: _bottomOverlayHeight,
        topOverlayHeight: _topOverlayHeight,
      );
      if (!active() || !pages.any((p) => p.textEnd > 0)) return false;
      // Join manual saves. Never publish a half-applied layout, nor let a
      // failed/stale save overwrite a later adjustment in the same queue.
      var applied = false;
      _configSaveQueue = _configSaveQueue.then((_) async {
        if (!active()) return;
        if (!await _configService.saveReadConfig(next) || !active()) {
          await _configService.saveReadConfig(previous);
          return;
        }
        final offset =
            _scrollAnchor ??
            (currentBook?.durChapterIndex == currentChapterIndex
                ? currentBook?.durChapterPos
                : null) ??
            currentPage?.textStart ??
            0;
        _previousTypography = undo ? null : ReadingPresets.snapshot(previous);
        _paginationGeneration++;
        _readingService.updateReadConfig(next);
        _pageFactory?.dispose();
        _pageFactory = factory;
        factory = null;
        _currentPages = pages;
        _restorePageAtOffset(offset);
        _scrollAnchor = animationType == PageFlipAnimation.scroll
            ? offset
            : null;
        applied = true;
        if (currentBook?.durChapterPos != offset) {
          unawaited(
            _readingService.saveProgress(
              chapterIndex: currentChapterIndex,
              chapterPos: offset,
            ),
          );
        }
        notifyListeners();
      });
      await _configSaveQueue;
      return applied;
    } catch (error) {
      AppLogger.instance.warning('排版未切换：$error');
      return false;
    } finally {
      factory?.dispose();
      _applyingTypography = false;
    }
  }

  // --- Config Methods (Merged) ---
  Future<void> updateReadConfig(
    ReadConfig config, {
    Size? pageSize,
    bool saveConfig = true,
  }) async {
    _readingService.updateReadConfig(config);
    _pageFactory?.dispose();
    _pageFactory = TextPageFactory(config, _effectiveReplaceService);
    _rememberPageSize(pageSize);
    _viewportRevision++;
    Future<void>? saveFuture;
    if (saveConfig) {
      saveFuture = _enqueueReadConfigSave(config);
    }
    if (!_isLoading && _lastPageSize != null) {
      await _createPages(preservePosition: true);
    } else if (_currentPages.isEmpty) {
      _currentPageIndex = 0;
    }
    if (saveFuture != null) {
      await saveFuture;
    }
    if (_isDisposed) return;
    notifyListeners();
  }

  Future<void> _enqueueReadConfigSave(ReadConfig config) {
    final remembered = papers;
    _configSaveQueue = _configSaveQueue
        .catchError((error, stackTrace) {
          AppLogger.instance.error('串行保存阅读配置时发生前序异常', error, stackTrace);
        })
        .then((_) async {
          try {
            await _configService.saveReadConfig(config, papers: remembered);
          } catch (error, stackTrace) {
            AppLogger.instance.error('保存阅读配置失败', error, stackTrace);
          }
        });
    return _configSaveQueue;
  }

  Future<void> updateFontSize(double fontSize, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(textSize: fontSize.toInt()),
      pageSize: pageSize,
    );
  }

  Future<void> updateLetterSpacing(
    double letterSpacing, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(letterSpacing: letterSpacing),
      pageSize: pageSize,
    );
  }

  Future<void> updateLineSpacing(double lineSpacing, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(lineSpacing: lineSpacing),
      pageSize: pageSize,
    );
  }

  Future<void> updateTextFont(String? fontFamily, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(textFont: fontFamily),
      pageSize: pageSize,
    );
  }

  Future<void> updateBackgroundColor(
    Color backgroundColor, {
    Size? pageSize,
  }) async {
    final hexColor =
        '#${backgroundColor.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';
    await updateReadConfig(
      readConfig.copyWith(bgColorHex: hexColor),
      pageSize: pageSize,
    );
  }

  Future<void> updateBackgroundImage(
    String? imagePath, {
    double? blur,
    double? opacity,
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(
        backgroundImage: imagePath,
        backgroundImageBlur: blur,
        backgroundImageOpacity: opacity,
      ),
      pageSize: pageSize,
    );
  }

  Future<void> updateTextColor(Color textColor, {Size? pageSize}) async {
    final hexColor =
        '#${textColor.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';
    await updateReadConfig(
      readConfig.copyWith(textColorHex: hexColor),
      pageSize: pageSize,
    );
  }

  Future<void> updatePageMargin(EdgeInsets pageMargin, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(
        paddingLeft: pageMargin.left,
        paddingTop: pageMargin.top,
        paddingRight: pageMargin.right,
        paddingBottom: pageMargin.bottom,
      ),
      pageSize: pageSize,
    );
  }

  Future<void> resetToDefault({Size? pageSize}) async {
    await updateReadConfig(ReadConfig.defaultConfig, pageSize: pageSize);
  }

  Future<void> applyTheme(String themeName, {Size? pageSize}) async {
    await updateReadConfig(
      applyReaderThemeToConfig(readConfig, themeName),
      pageSize: pageSize,
    );
  }

  Map<String, dynamic> exportConfig() {
    return readConfig.toJson();
  }

  Future<void> importConfig(
    Map<String, dynamic> configData, {
    Size? pageSize,
  }) async {
    try {
      final newConfig = ReadConfig.fromJson(configData);
      await updateReadConfig(newConfig, pageSize: pageSize);
    } catch (e) {
      AppLogger.instance.debug('导入配置失败: $e');
      throw Exception('配置格式不正确');
    }
  }

  Future<void> updateClickAreaConfig(ClickAreaConfig config) async {
    _clickAreaConfig = config;
    notifyListeners();
  }

  List<ThemeInfo> getAvailableThemes() {
    return availableReaderThemes();
  }

  String get currentThemeName => readerThemeNameForConfig(readConfig);

  // 兼容旧调用方，自动翻页的间隔统一使用秒数，不占用每日阅读章节数。
  int get autoReadSpeed => readConfig.autoScrollInterval.round();

  Future<void> updateAutoReadSpeed(int speed, {Size? pageSize}) =>
      updateAutoScrollInterval(speed.toDouble(), pageSize: pageSize);

  void startAutoScroll() {
    if (_isAutoScrolling) return;
    _isAutoScrolling = true;
    _autoScrollTimer = Timer.periodic(
      Duration(milliseconds: (readConfig.autoScrollInterval * 1000).toInt()),
      (timer) {
        if (_showMenu || _showChapterList || hasSelection || _isLoading) return;
        if (_currentPageIndex >= _currentPages.length - 1) {
          stopAutoScroll(); // Stop at the end of the chapter
        } else {
          nextPage();
        }
      },
    );
    notifyListeners();
  }

  void stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _isAutoScrolling = false;
    notifyListeners();
  }

  Future<void> updateAutoScrollInterval(
    double seconds, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(autoScrollInterval: seconds),
      pageSize: pageSize,
    );
    if (_isAutoScrolling) {
      // Restart with new interval
      stopAutoScroll();
      startAutoScroll();
    }
  }

  // --- Header/Footer Visibility ---
  Future<void> updateShowTitle(bool show, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(showTitle: show),
      pageSize: pageSize,
    );
  }

  Future<void> updateShowProgress(bool show, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(showProgress: show),
      pageSize: pageSize,
    );
  }

  Future<void> updateShowTime(bool show, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(showTime: show),
      pageSize: pageSize,
    );
  }

  Future<void> updateShowBattery(bool show, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(showBattery: show),
      pageSize: pageSize,
    );
  }

  // Additional config methods for compatibility with ReadingConfigProvider

  /// Convenience getter that maps to readConfig for compatibility
  ReadConfig get config => readConfig;

  /// Convenience method that maps to updateReadConfig for compatibility
  Future<void> updateConfig(ReadConfig config, {Size? pageSize}) async {
    await updateReadConfig(config, pageSize: pageSize);
  }

  Future<void> updateParagraphSpacing(
    double paragraphSpacing, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(paragraphSpacing: paragraphSpacing),
      pageSize: pageSize,
    );
  }

  Future<void> updateTextAlign(TextAlign textAlign, {Size? pageSize}) async {
    int alignValue;
    switch (textAlign) {
      case TextAlign.left:
        alignValue = 0;
        break;
      case TextAlign.center:
        alignValue = 1;
        break;
      case TextAlign.justify:
        alignValue = 2;
        break;
      default:
        alignValue = 2;
    }
    await updateReadConfig(
      readConfig.copyWith(textAlignValue: alignValue),
      pageSize: pageSize,
    );
  }

  Future<void> updateTextBold(bool textBold, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(textBold: textBold),
      pageSize: pageSize,
    );
  }

  Future<void> updateHideStatusBar(bool hideStatusBar, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(hideStatusBar: hideStatusBar),
      pageSize: pageSize,
    );
  }

  Future<void> updateHideNavigationBar(
    bool hideNavigationBar, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(hideNavigationBar: hideNavigationBar),
      pageSize: pageSize,
    );
  }

  Future<void> updateFullScreen(bool fullScreen, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(fullScreen: fullScreen),
      pageSize: pageSize,
    );
  }

  Future<void> updateScreenAlwaysOn(
    bool screenAlwaysOn, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(screenAlwaysOn: screenAlwaysOn),
      pageSize: pageSize,
    );
  }

  Future<void> updateVolumeKeyPage(bool volumeKeyPage, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(volumeKeyPage: volumeKeyPage),
      pageSize: pageSize,
    );
  }

  Future<void> updatePageAnim(int pageAnim, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(pageAnim: pageAnim),
      pageSize: pageSize,
    );
  }

  Future<void> updateUseReplaceRule(
    bool useReplaceRule, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(useReplaceRule: useReplaceRule),
      pageSize: pageSize,
    );
  }

  Future<void> updateSplitLongChapter(
    bool splitLongChapter, {
    Size? pageSize,
  }) async {
    await updateReadConfig(
      readConfig.copyWith(splitLongChapter: splitLongChapter),
      pageSize: pageSize,
    );
  }

  Future<void> updateReSegment(bool reSegment, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(reSegment: reSegment),
      pageSize: pageSize,
    );
  }

  Future<void> updateReverseToc(bool reverseToc, {Size? pageSize}) async {
    await updateReadConfig(
      readConfig.copyWith(reverseToc: reverseToc),
      pageSize: pageSize,
    );
  }

  // --- Bookmark Methods ---
  Future<void>? _pageBookmarkMutation;

  Future<Bookmark?> findCurrentPageBookmark() async {
    final book = currentBook;
    final page = currentPage;
    final chapterIndex = currentChapterIndex;
    if (book == null || page == null) return null;
    await _pageBookmarkMutation;
    return _bookmarkService.findPageBookmark(
      bookUrl: book.bookUrl,
      bookName: book.name,
      bookAuthor: book.author,
      chapterIndex: chapterIndex,
      chapterPos: page.textStart,
    );
  }

  Future<void> changePageBookmark(
    Bookmark? bookmark,
    FutureOr<void> Function() add,
  ) async {
    if (_pageBookmarkMutation != null || currentPage == null) return;
    final mutation = Future<void>.sync(() async {
      if (bookmark == null) {
        await add();
      } else {
        await deleteBookmark(bookmark);
      }
    });
    _pageBookmarkMutation = mutation;
    try {
      await mutation;
    } finally {
      _pageBookmarkMutation = null;
    }
  }

  Future<void> addBookmark({String content = ''}) async {
    if (currentBook == null || currentChapter == null || currentPage == null) {
      return;
    }
    final bookmark = Bookmark.create(
      bookUrl: currentBook!.bookUrl,
      bookName: currentBook!.name,
      bookAuthor: currentBook!.author,
      chapterIndex: currentChapterIndex,
      chapterPos: currentPage!.textStart,
      chapterName: currentChapter!.title,
      bookText: _getBookmarkText(),
      content: content,
    );
    await _bookmarkService.addBookmark(bookmark);
    AppLogger.instance.debug('书签已添加');
  }

  String _getBookmarkText() {
    if (currentPage == null || currentChapterContent == null) {
      return '';
    }
    final start = currentPage!.textStart;
    final end = currentPage!.textEnd;
    if (start >= 0 && end < currentChapterContent!.length) {
      final text = currentChapterContent!.substring(start, end);
      return text.length > 100 ? text.substring(0, 100) : text;
    }
    return '';
  }

  Future<List<Bookmark>> getBookmarks() async {
    if (currentBook == null) {
      return [];
    }
    return _bookmarkService.getBookmarksByBook(
      currentBook!.name,
      currentBook!.author,
    );
  }

  Future<void> deleteBookmark(Bookmark bookmark) async {
    await _bookmarkService.deleteBookmark(bookmark.time);
  }

  Future<void> jumpToBookmark(Bookmark bookmark, {Size? pageSize}) async {
    await jumpToChapter(
      bookmark.chapterIndex,
      pageSize: pageSize,
      characterOffset: bookmark.chapterPos,
    );
  }

  // --- Read Aloud Methods ---
  Future<void> playAloud() async {
    if (_isDisposed ||
        _isLoading ||
        _changingSource ||
        _errorMessage != null ||
        isPlayingAloud ||
        readAloudState == ReadAloudState.loading) {
      return;
    }
    if (readAloudState == ReadAloudState.paused && _ownsAloudQueue) {
      await _ttsService.resume();
      return;
    }
    await _startAloud(++_aloudGeneration);
  }

  Future<void> _startAloud(int generation) async {
    _readAloudErrorMessage = null;
    _setReadAloudState(ReadAloudState.loading);
    if (_isDisposed || generation != _aloudGeneration) return;
    try {
      // Keep the chapter's text and offsets stable across viewport changes.
      // Progress maps those offsets onto whichever layout is currently visible.
      final texts = <String>[];
      final starts = <int>[];
      if (_pagedBookUrl == currentBook?.bookUrl &&
          _readingService.currentChapterHasBody &&
          currentChapterContent?.trim().isNotEmpty == true &&
          !isMangaContent) {
        for (
          var index = _currentPageIndex;
          index < _currentPages.length;
          index++
        ) {
          final page = _currentPages[index];
          if (page.chapterIndex != currentChapter?.index) break;
          for (final line in page.lines) {
            if (line.isTitle || line.isEmptyLine) continue;
            texts.add(line.text);
            starts.add(line.lineStart);
          }
        }
      }
      if (texts.isEmpty) {
        _setReadAloudState(ReadAloudState.stopped);
        return;
      }
      await _ttsConfig.loadPlaybackSettings(
        defaultAutoPlayNext: readConfig.autoNextChapter,
      );
      if (_isDisposed || generation != _aloudGeneration) return;
      await _ttsService.setContent(texts);
      if (_isDisposed || generation != _aloudGeneration) return;
      _spokenLineStarts = starts;
      _currentParagraph = 0;
      _totalParagraphs = texts.length;
      _ttsProgress = 0;
      _ownsAloudQueue = true;
      await _ttsService.play();
    } catch (error) {
      if (!_isDisposed && generation == _aloudGeneration) {
        _ownsAloudQueue = false;
        _clearAloudHighlight();
        _setReadAloudError('播放失败: $error');
      }
    }
  }

  Future<void> pauseAloud() async {
    if (readAloudState == ReadAloudState.loading && !_ownsAloudQueue) {
      await stopAloud();
    } else if (_ownsAloudQueue) {
      await _ttsService.pause();
    }
  }

  void _invalidateAloud() {
    if (_ownsAloudQueue || readAloudState == ReadAloudState.loading) {
      unawaited(stopAloud());
    }
  }

  void _clearAloudHighlight() {
    _ttsHighlightStart = null;
    _ttsHighlightEnd = null;
  }

  Future<void> stopAloud() async {
    _aloudGeneration++;
    _ownsAloudQueue = false;
    _spokenLineStarts = [];
    _clearAloudHighlight();
    _currentParagraph = 0;
    _totalParagraphs = 0;
    _ttsProgress = 0;
    final stopped = _ttsService.stop();
    if (!_isDisposed) _setReadAloudState(ReadAloudState.stopped);
    await stopped;
  }

  void _setReadAloudState(ReadAloudState newState) {
    if (_readAloudState != newState) {
      _readAloudState = newState;
      notifyListeners();
    }
  }

  void _setReadAloudError(String error) {
    _readAloudErrorMessage = error;
    _setReadAloudState(ReadAloudState.error);
    AppLogger.instance.debug('ReadAloud Error: $error');
  }

  // --- TTSServiceDelegate ---
  @override
  void onTTSProgress(int current, int total) {
    if (!_ownsAloudQueue ||
        _isDisposed ||
        current >= _spokenLineStarts.length) {
      return;
    }
    _clearAloudHighlight();
    final offset = _spokenLineStarts[current];
    final oldPage = _currentPageIndex;
    _restorePageAtOffset(offset);
    if (oldPage != _currentPageIndex) {
      _scrollJumpRevision++;
      _scrollAnchor = null;
      unawaited(_saveCurrentPosition());
    }
    _currentParagraph = current;
    _totalParagraphs = total;
    _ttsProgress = total > 0 ? current / total : 0.0;
    notifyListeners();
  }

  @override
  void onTTSStateChanged(TTSState ttsState) {
    if (!_ownsAloudQueue || _isDisposed) return;
    switch (ttsState) {
      case TTSState.playing:
        _setReadAloudState(ReadAloudState.playing);
        break;
      case TTSState.paused:
        _clearAloudHighlight();
        _setReadAloudState(ReadAloudState.paused);
        break;
      case TTSState.stopped:
        _clearAloudHighlight();
        _setReadAloudState(ReadAloudState.stopped);
        break;
      case TTSState.continued:
        _setReadAloudState(ReadAloudState.playing);
        break;
    }
  }

  @override
  void onTTSError(String error) {
    if (_isDisposed || !_ownsAloudQueue) return;
    _ownsAloudQueue = false;
    _clearAloudHighlight();
    _setReadAloudError(error);
  }

  @override
  void onTTSWordProgress(int start, int end) {
    if (!_ownsAloudQueue ||
        !isPlayingAloud ||
        _ttsService.currentParagraph >= _spokenLineStarts.length) {
      return;
    }
    final offset = _spokenLineStarts[_ttsService.currentParagraph];
    _ttsHighlightStart = offset + start;
    _ttsHighlightEnd = offset + end;
    notifyListeners();
  }

  @override
  void onChapterComplete() {
    if (!_ownsAloudQueue ||
        _isDisposed ||
        _isLoading ||
        _changingSource ||
        readAloudState != ReadAloudState.stopped) {
      return;
    }
    _ownsAloudQueue = false;
    _ttsProgress = 1;
    if (_ttsConfig.autoPlayNext && hasNextChapter) {
      unawaited(_continueAloud(++_aloudGeneration));
    } else {
      notifyListeners();
    }
  }

  Future<void> _continueAloud(int generation) async {
    _setReadAloudState(ReadAloudState.loading);
    if (_isDisposed || generation != _aloudGeneration) return;
    final success = await _nextChapter(forAloud: true);
    if (_isDisposed || generation != _aloudGeneration) return;
    if (success) {
      _scrollJumpRevision++;
      await _startAloud(generation);
    } else {
      _setReadAloudState(ReadAloudState.stopped);
    }
  }

  Future<void> refreshReadAloudTuning() async {
    bool stillIdle() =>
        !_isDisposed &&
        (readAloudState == ReadAloudState.stopped ||
            readAloudState == ReadAloudState.error);
    if (!stillIdle()) return;
    await _ttsConfig.refreshReadingTuning(stillIdle: stillIdle);
    if (stillIdle()) notifyListeners();
  }

  Future<void> setPitch(double pitch) async {
    await _ttsConfig.setPitch(pitch);
    if (!_isDisposed) notifyListeners();
  }

  Future<void> setSpeechVolume(double volume) async {
    await _ttsConfig.setVolume(volume);
    if (!_isDisposed) notifyListeners();
  }

  Future<void> setSpeechRate(double rate) async {
    await _ttsConfig.setSpeechRate(rate);
    if (!_isDisposed) notifyListeners();
  }

  // --- UI Methods ---
  void toggleMenu() {
    _showMenu = !_showMenu;
    notifyListeners();
  }

  int _cachePageRevision = 0;

  Future<void> checkVisibleCache(int start, int end) async {
    final revision = ++_cachePageRevision;
    bool active() =>
        !_isDisposed && _showChapterList && revision == _cachePageRevision;
    try {
      final changed = await _readingService.refreshCacheRange(
        start,
        end,
        isCurrent: active,
      );
      if (changed && active()) notifyListeners();
    } catch (error) {
      AppLogger.instance.warning('无法检查本页缓存：$error');
    }
  }

  void toggleChapterList() {
    _showChapterList = !_showChapterList;
    notifyListeners();
  }

  void toggleFullScreen() {
    _isFullScreen = !_isFullScreen;
    notifyListeners();
  }

  Future<void> _ensureReadingStats() async {
    final bookUrl = currentBook?.bookUrl;
    if (_isDisposed || bookUrl == null || currentChapterContent == null) return;
    if (_readingStats?.bookUrl != bookUrl) {
      final stats = await _readingStatsRepository.getReadingStats(bookUrl);
      if (_isDisposed || currentBook?.bookUrl != bookUrl) return;
      _readingStats = stats ?? ReadingStats(bookUrl: bookUrl);
    }
    if (_readingTimer == null) _startReadingTimer();
  }

  void _startReadingTimer() {
    _readingTimer?.cancel(); // Cancel any existing timer
    _readingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _updateReadingTime();
    });
  }

  void _stopReadingTimer() {
    _readingTimer?.cancel();
    _readingTimer = null;
  }

  void _updateReadingTime() {
    if (_showMenu || _showChapterList) return;
    if (_isLoading || _errorMessage != null || currentChapterContent == null) {
      return;
    }
    if (_readingStats != null) {
      final now = DateTime.now();
      final lastRead = _readingStats!.lastReadDate;
      int newTodayReadTime = _readingStats!.todayReadTime + 1;

      // Check if it's a new day
      if (lastRead != null &&
          (now.year > lastRead.year ||
              now.month > lastRead.month ||
              now.day > lastRead.day)) {
        newTodayReadTime = 1; // Reset for the new day
      }

      _readingStats = _readingStats!.copyWith(
        totalReadTime: _readingStats!.totalReadTime + 1,
        todayReadTime: newTodayReadTime,
        lastReadDate: now,
      );
      if (++_secondsSinceStatsCheckpoint >= _statsCheckpointSeconds &&
          _statsWrite == null) {
        unawaited(_saveReadingStats());
      }
      // No need to notifyListeners() every second unless UI needs it
    }
  }

  void hideAllMenus() {
    _showMenu = false;
    _showChapterList = false;
    notifyListeners();
  }

  double getProgress() {
    return _readingService.getChapterProgress();
  }

  Future<void> onPageSizeChanged(
    Size pageSize, {
    double bottomSafeArea = 0,
    double bottomOverlayHeight = 0,
    double topOverlayHeight = 0,
  }) async {
    if (_isDisposed ||
        (_lastPageSize == pageSize &&
            _bottomSafeArea == bottomSafeArea &&
            _bottomOverlayHeight == bottomOverlayHeight &&
            _topOverlayHeight == topOverlayHeight)) {
      return;
    }
    _lastPageSize = pageSize;
    _bottomSafeArea = bottomSafeArea;
    _bottomOverlayHeight = bottomOverlayHeight;
    _topOverlayHeight = topOverlayHeight;
    _viewportRevision++;
    if (_isLoading || currentChapterContent == null) return;
    final generation = _paginationGeneration + 1;
    await _createPages(preservePosition: true);
    if (_isDisposed || _isLoading || generation != _paginationGeneration) {
      return;
    }
    notifyListeners();
  }

  Future<void> _saveCurrentPosition({
    bool isLifecycleSave = false,
    bool preserveSavedOffset = false,
    int? navigationRevision,
  }) async {
    final page = currentPage;
    if (_changingSource ||
        _isLoading ||
        _errorMessage != null ||
        page == null ||
        page.textEnd == 0 ||
        _pagedBookUrl != currentBook?.bookUrl ||
        page.chapterIndex != currentChapter?.index) {
      return;
    }
    final book = currentBook!;
    final savedOffset = book.durChapterPos;
    final keepSavedOffset =
        (isLifecycleSave || preserveSavedOffset) &&
        book.durChapterIndex == currentChapterIndex &&
        savedOffset >= page.textStart &&
        savedOffset <= page.textEnd;
    final offset =
        _scrollAnchor ?? (keepSavedOffset ? savedOffset : page.textStart);

    await _readingService.saveProgress(
      chapterIndex: currentChapterIndex,
      chapterPos: offset,
      isLifecycleSave: isLifecycleSave,
      navigationRevision: navigationRevision,
    );
  }

  Future<void> saveProgress() async {
    final position = _saveCurrentPosition(isLifecycleSave: true);
    await _saveReadingStats();
    await position;
  }

  Future<void> _saveReadingStats() async {
    _secondsSinceStatsCheckpoint = 0;
    final stats = _readingStats;
    if (stats == null) {
      await _statsWrite;
      return;
    }

    Future<void> writeStats() async {
      try {
        await _readingStatsRepository.saveReadingStats(stats);
      } catch (error, stackTrace) {
        AppLogger.instance.error('保存阅读统计失败', error, stackTrace);
      }
    }

    final previous = _statsWrite;
    final write = previous == null
        ? writeStats()
        : previous.then((_) => writeStats());
    _statsWrite = write;
    try {
      await write;
    } finally {
      if (identical(_statsWrite, write)) _statsWrite = null;
    }
  }

  /// Refresh the current chapter, retrying cache-first after a failed load.
  Future<void> refreshCurrentChapter({Size? pageSize}) =>
      _reloadCurrentChapter(_readingService.refreshCurrentChapter, pageSize);

  Future<void> refetchCurrentChapterOnline({Size? pageSize}) =>
      _reloadCurrentChapter(
        _readingService.refetchCurrentChapterOnline,
        pageSize,
      );

  Future<void> _reloadCurrentChapter(
    Future<String> Function() load,
    Size? pageSize,
  ) async {
    if (_isDisposed ||
        _isLoading ||
        _changingSource ||
        currentChapter == null) {
      return;
    }
    _invalidateAloud();
    _rememberPageSize(pageSize);
    var generation = ++_paginationGeneration;
    final bookUrl = currentBook?.bookUrl;
    final chapter = currentChapter!;
    final navigationRevision = _readingService.navigationRevisionForRetry;
    bool ownsRetry() =>
        !_isDisposed &&
        generation == _paginationGeneration &&
        currentBook?.bookUrl == bookUrl &&
        currentChapter?.index == chapter.index &&
        currentChapter?.url == chapter.url;

    _isLoading = true;
    _loadingHint = '正在刷新本章内容...';
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();

    try {
      if (!ownsRetry()) return;
      await load();
      if (!ownsRetry()) return;

      generation = _paginationGeneration + 1;
      await _createPages(preservePosition: true);
      if (!ownsRetry()) return;
      await _ensureReadingStats();
    } on NeedsLoginException catch (e) {
      if (!ownsRetry()) return;
      _needsLoginException = e;
      _errorMessage = e.userFriendlyMessage;
      AppLogger.instance.error('[ReadBookProvider] 刷新章节失败(需要登录): $e');
    } catch (e) {
      if (!ownsRetry()) return;
      _errorMessage = '刷新章节失败: $e';
      AppLogger.instance.error('[ReadBookProvider] 刷新章节失败: $e');
    } finally {
      if (ownsRetry()) {
        _isLoading = false;
        _loadingHint = null;
        // Commit before listeners can close the reader. A failed chapter move
        // reserved an intent but never committed it, so a lifecycle save alone
        // would reject the recovered chapter.
        unawaited(
          _saveCurrentPosition(
            preserveSavedOffset: true,
            navigationRevision: navigationRevision,
          ),
        );
        notifyListeners();
      }
    }
  }

  Future<void> refreshBookAfterPayAction({
    Size? pageSize,
    CancelToken? cancelToken,
  }) async {
    final targetBookUrl = currentBook?.bookUrl;
    if (targetBookUrl == null ||
        _isDisposed ||
        _isLoading ||
        _changingSource ||
        cancelToken?.isCancelled == true) {
      return;
    }
    _invalidateAloud();
    final oldChapter = currentChapter;
    _rememberPageSize(pageSize);

    _isLoading = true;
    _loadingHint = '正在更新章节目录...';
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();

    try {
      await _readingService.loadChapters(
        forceRefresh: true,
        cancelToken: cancelToken,
      );
      if (_isDisposed ||
          cancelToken?.isCancelled == true ||
          currentBook?.bookUrl != targetBookUrl) {
        return;
      }

      final chapter = currentChapter;
      final preservePosition =
          oldChapter?.url == chapter?.url &&
          oldChapter?.title == chapter?.title;
      _paginationGeneration++;
      final contentRefreshIndex = currentChapterIndex;
      final contentRefreshUrl = currentChapter?.url;
      await _readingService.refreshCurrentChapter(cancelToken: cancelToken);
      if (_isDisposed ||
          cancelToken?.isCancelled == true ||
          currentBook?.bookUrl != targetBookUrl ||
          currentChapterIndex != contentRefreshIndex ||
          currentChapter?.url != contentRefreshUrl) {
        return;
      }

      await _createPages(preservePosition: preservePosition);
      await _ensureReadingStats();
    } on NeedsLoginException catch (error) {
      if (_isDisposed || cancelToken?.isCancelled == true) return;
      _needsLoginException = error;
      _errorMessage = error.userFriendlyMessage;
      AppLogger.instance.error('[ReadBookProvider] 付费后刷新失败(需要登录): $error');
    } catch (error) {
      if (_isDisposed || cancelToken?.isCancelled == true) return;
      _errorMessage = '付费后刷新章节失败: $error';
      AppLogger.instance.error('[ReadBookProvider] 付费后刷新章节失败: $error');
    } finally {
      if (!_isDisposed) {
        _isLoading = false;
        _loadingHint = null;
        notifyListeners();
      }
    }
  }

  /// 清除当前错误（包括登录异常）
  void clearErrorState() {
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();
  }

  /// 清除登录异常（用于 UI 完成登录后重试）
  void clearNeedsLoginException() {
    _needsLoginException = null;
    notifyListeners();
  }

  /// 仅缓存指定章节，不改变当前阅读位置
  ///
  /// 返回true表示缓存成功。普通缓存失败仅记录日志，不污染阅读器主错误状态。
  Future<bool> cacheChapter(int chapterIndex) async {
    final targetBookUrl = currentBook?.bookUrl;
    if (targetBookUrl == null) return false;

    try {
      final success = await _readingService.cacheChapterOnly(chapterIndex);
      if (currentBook?.bookUrl != targetBookUrl) {
        return false;
      }

      if (success) notifyListeners();
      return success;
    } on NeedsLoginException catch (e) {
      if (currentBook?.bookUrl != targetBookUrl) {
        return false;
      }

      _needsLoginException = e;
      AppLogger.instance.error('[ReadBookProvider] 缓存章节失败(需要登录): $e');
      notifyListeners();
      return false;
    } catch (e) {
      AppLogger.instance.error('[ReadBookProvider] 缓存章节失败: $e');
      return false;
    }
  }

  /// 清除当前书籍的缓存
  Future<bool> clearCurrentBookCache() async {
    final book = currentBook;
    if (book == null) return false;
    try {
      await _readingService.clearBookCache(book.bookUrl);
      AppLogger.instance.debug('[ReadBookProvider] 已清除书籍缓存: ${book.name}');
      return true;
    } catch (e) {
      AppLogger.instance.debug(
        '[ReadBookProvider] clearCurrentBookCache error: $e',
      );
      return false;
    }
  }

  /// 取消所有进行中的请求
  void cancelAllRequests() {
    _paginationGeneration++;
    _cancellation.cancelAll(reason: 'User cancelled');
    _isLoading = false;
    _loadingHint = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    // 取消所有进行中的请求
    _cancellation.cancelAll(reason: 'Reader disposed');
    _ttsService.removeDelegate(this);
    _aloudGeneration++;
    final config = _aloudConfig;
    if (config != null) {
      config.dispose();
    } else {
      unawaited(_ttsService.dispose());
    }
    stopAutoScroll();
    _stopReadingTimer();
    unawaited(saveProgress());
    // iOS reset writes a cached system value, even if this page never set one.
    final previous = _brightnessBeforeChange;
    if (previous != null) {
      final restore = previous.isCustom
          ? _brightnessService.setBrightness(previous.value)
          : _brightnessService.resetBrightness();
      unawaited(
        restore.catchError((Object e) {
          AppLogger.instance.debug('销毁阅读器时恢复亮度失败: $e');
        }),
      );
    }
    _readingService.closeBook();
    _pageFactory?.dispose();
    super.dispose();
  }

  Future<List<SearchResult>> search(String query) async {
    if (query.isEmpty || currentChapterContent == null) {
      return [];
    }

    final List<SearchResult> results = [];
    final chapter = currentChapter;
    final String? searchableContent;
    if (chapter != null) {
      searchableContent =
          await readChapterForSearch(chapter) ?? currentChapterContent;
    } else {
      searchableContent = currentChapterContent;
    }
    if (searchableContent == null) return [];
    final content = searchableContent.toLowerCase();
    final lowerQuery = query.toLowerCase();
    int startIndex = 0;

    while ((startIndex = content.indexOf(lowerQuery, startIndex)) != -1) {
      final snippetStart = (startIndex - 20).clamp(0, content.length);
      final snippetEnd = (startIndex + query.length + 20).clamp(
        0,
        content.length,
      );

      results.add(
        SearchResult(
          chapterIndex: currentChapterIndex,
          chapterTitle: currentChapter?.title ?? '',
          charIndexInChapter: startIndex,
          keyword: query,
          snippet: searchableContent.substring(snippetStart, snippetEnd),
        ),
      );

      startIndex += query.length;
    }

    return results;
  }

  void stopReadingTimer() => _stopReadingTimer();

  void startReadingTimer() => _startReadingTimer();

  // --- Text Selection Support ---
  TextPage? _selectionPage;
  TextRange? _selectionAnchor;
  TextRange? _selectionExtent;
  SearchResult? _highlightedSearchResult;

  bool get hasSelection => _selectionPage != null;

  bool hasSelectionOn(TextPage page) => identical(_selectionPage, page);

  // Both bounds use chapter offsets, with an exclusive end.
  int? get selectionStart => _selectionAnchor == null
      ? null
      : math.min(_selectionAnchor!.start, _selectionExtent!.start);
  int? get selectionEnd => _selectionAnchor == null
      ? null
      : math.max(_selectionAnchor!.end, _selectionExtent!.end);
  SearchResult? get highlightedSearchResult => _highlightedSearchResult;

  String getSelectedText() {
    final page = _selectionPage;
    if (page == null) return '';
    final start = selectionStart!;
    final end = selectionEnd!;
    final text = StringBuffer();
    int? previousEnd;
    for (final line in page.lines) {
      if (line.isTitle ||
          line.lineEnd < start ||
          line.lineStart >= end ||
          line.text.isEmpty) {
        continue;
      }
      final from = math.max(start, line.lineStart);
      final to = math.min(end, line.lineEnd + 1);
      if (previousEnd != null && from > previousEnd) {
        // Offsets include paragraph breaks but not visual line wrapping.
        text.write('\n' * (from - previousEnd));
      }
      text.write(
        line.text.substring(from - line.lineStart, to - line.lineStart),
      );
      previousEnd = to;
    }
    return text.toString();
  }

  void clearSelection() {
    if (!hasSelection) return;
    _resetSelection();
    notifyListeners();
  }

  void _resetSelection() {
    _selectionPage = null;
    _selectionAnchor = null;
    _selectionExtent = null;
  }

  /// Select the complete character at the long-press position.
  void handleSelection(
    TextPage page,
    Offset localPosition, {
    required double contentWidth,
    required TextAlign textAlign,
  }) {
    final range = _findCharRangeAtPosition(
      page,
      localPosition,
      contentWidth,
      textAlign,
    );
    if (range == null) {
      clearSelection();
      return;
    }
    _selectionPage = page;
    _selectionAnchor = _selectionExtent = range;
    notifyListeners();
  }

  void updateSelection(
    TextPage page,
    Offset localPosition, {
    required double contentWidth,
    required TextAlign textAlign,
  }) {
    if (!identical(_selectionPage, page)) return;
    final range = _findCharRangeAtPosition(
      page,
      localPosition,
      contentWidth,
      textAlign,
    );
    if (range == null || range == _selectionExtent) return;
    _selectionExtent = range;
    notifyListeners();
  }

  TextRange? _findCharRangeAtPosition(
    TextPage page,
    Offset position,
    double contentWidth,
    TextAlign textAlign,
  ) {
    for (final line in page.lines) {
      if (line.isTitle ||
          line.text.isEmpty ||
          position.dy < line.lineTop ||
          position.dy >= line.lineBottom) {
        continue;
      }
      final painter = TextPainter(
        text: line.textSpan,
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
        maxLines: 1,
      );
      try {
        painter.layout(maxWidth: contentWidth);
        final hit = painter.getPositionForOffset(
          position - Offset(0, line.lineTop),
        );
        var offset = hit.offset;
        final previous = painter.getOffsetBefore(offset);
        if (previous != null &&
            (offset == line.text.length ||
                painter
                    .getBoxesForSelection(
                      TextSelection(baseOffset: previous, extentOffset: offset),
                    )
                    .any(
                      (box) =>
                          position.dx >= box.left && position.dx <= box.right,
                    ))) {
          offset = previous;
        }
        final end = painter.getOffsetAfter(offset) ?? line.text.length;
        return TextRange(
          start: line.lineStart + offset,
          end: line.lineStart + end,
        );
      } finally {
        painter.dispose();
      }
    }
    return null;
  }

  /// 高亮当前搜索结果
  void highlightSearchResult(SearchResult? result) {
    _highlightedSearchResult = result;
    notifyListeners();
  }
}

String _colorToHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

String _normalizeReaderThemeId(String themeId) =>
    themeId.toLowerCase() == 'eyecare' ? 'eye_care' : themeId.toLowerCase();
