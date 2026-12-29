import 'dart:async';
import 'dart:io';

import 'package:legado_ios/utils/logger.dart';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/search_result.dart' as model_search;
import 'package:legado_ios/models/search_content_result.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/book/changesource/widgets/change_source_panel.dart';
import 'package:legado_ios/pages/reader/widgets/reader_decoded_image.dart';
import 'package:legado_ios/pages/reader/widgets/reader_volume_keys.dart';
import 'package:legado_ios/pages/reader/widgets/reading_guide.dart';
import 'package:legado_ios/pages/reader/widgets/reader_menu/reader_panel_theme.dart';
import 'package:legado_ios/pages/browser/start_browser_page.dart';
import 'package:legado_ios/pages/welcome/local_reading_sample.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/javascript/rule_hook_executor.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/image_decode_future_cache.dart';
import 'package:legado_ios/services/reading/pay_action_result.dart';
import 'package:legado_ios/services/reading/reader_image_style_resolver.dart';

import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/file/pdf_page_image_service.dart';

import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/widgets/reading/text_page_widget.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:legado_ios/widgets/reading/reader_single_image_pager.dart';
import 'package:legado_ios/widgets/reading/chapter_list_widget.dart';
import 'package:legado_ios/widgets/app_restart.dart';
import 'package:legado_ios/widgets/skeleton_loader.dart';

import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';

/// 统一的阅读器页面
///
/// 支持 TXT、EPUB 和 PDF 格式，提供完整的阅读体验
class ReaderPage extends StatefulWidget {
  final Book book;

  final bool openLatest;
  final bool startReadAloud;
  final ValueChanged<Book>? onSourceChanged;
  const ReaderPage({
    super.key,
    required this.book,
    this.openLatest = false,
    this.startReadAloud = false,
    this.onSourceChanged,
  });

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> with WidgetsBindingObserver {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );
  static const int _layoutRevision = 1;
  static const double _topStatusBarHeight = 14.0;
  static const double _topStatusBarReservedSpace = 14.0;
  static const double _bottomStatusBarReservedSpace = 24.0;
  ReadBookProvider? _provider;
  late bool _startReadAloudPending = widget.startReadAloud;
  BookReadingService? _readingService;
  BookSource? _readerBookSource;
  String? _readerBookSourceOrigin;
  final RuleHookExecutor _ruleHookExecutor = RuleHookExecutor();
  final ImageDecodeFutureCache<(_ImageDecodeScope, String, String), Uint8List>
  _imageDecodeFutures = ImageDecodeFutureCache(
    maxBytes: 16 * 1024 * 1024,
    sizeOf: (bytes) => bytes.lengthInBytes,
  );
  final Set<CancelToken> _imageFetchCancelTokens = <CancelToken>{};
  CancelToken? _payActionCancelToken;
  bool _isPayActionPending = false;
  _ImageDecodeScope? _imageDecodeScope;
  String? _singleImageScope;
  int _singleImageIndex = 0;
  Size _pageSize = Size.zero;
  int? _lastAppliedLayoutRevision;
  double? _lastAppliedBottomSafeArea;
  double? _lastAppliedBottomOverlayHeight;
  double? _lastAppliedTopOverlayHeight;

  // 使用单一 Battery 实例，避免重复创建
  late final Battery _battery = Battery();
  StreamSubscription<BatteryState>? _batterySubscription;
  int? _batteryLevel;
  Timer? _clockTicker;
  String _clockText = '';

  // Handlers for gestures
  Offset _pageDrag = Offset.zero;
  double _overlayBackDrag = 0;

  // Search panel state
  bool _showSearchPanel = false;
  bool _showSearchResultDrawer = false;
  final _searchController = TextEditingController();
  List<model_search.SearchResult> _searchResults = [];
  int _currentResultIndex = -1;

  final ScrollController _scrollController = ScrollController(
    keepScrollOffset: false,
  );
  List<TextPage>? _scrollPages;
  double? _scrollPageHeight;
  int? _scrollJumpRevision;
  bool _syncingScrollPosition = false;
  int? _lastScrollBoundaryChapterIndex;
  bool _isScrollBoundarySwitchingChapter = false;
  double _chapterPull = 0;
  String? _readingHint;
  Timer? _readingHintTimer;
  bool _showReaderRecoveryOptions = false;
  late final SharedPreferences _preferences;
  bool _guidePending = false;

  void _offerGuide(ReadBookProvider provider) {
    if (_guidePending ||
        provider.isLoading ||
        provider.errorMessage != null ||
        provider.currentPages.isEmpty ||
        provider.showMenu ||
        provider.showChapterList ||
        provider.isMangaContent ||
        _showSearchPanel) {
      return;
    }
    final scroll = provider.animationType == PageFlipAnimation.scroll;
    final key = scroll ? 'reader.guide.scroll' : 'reader.guide.pages';
    if (_preferences.getBool(key) == true) return;
    _guidePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted ||
            ModalRoute.of(context)?.isCurrent != true ||
            provider.showMenu ||
            provider.isLoading ||
            provider.errorMessage != null ||
            scroll != (provider.animationType == PageFlipAnimation.scroll)) {
          return;
        }
        provider.stopReadingTimer();
        await showReadingGuide(context, provider.readConfig, scroll: scroll);
        if (mounted) provider.startReadingTimer();
        await _preferences.setBool(key, true);
      } finally {
        _guidePending = false;
      }
    });
  }

  double _adaptiveReaderPlaceholderHeight({
    required BuildContext context,
    required double ratio,
    required double minHeight,
    required double maxHeight,
  }) {
    final size = MediaQuery.sizeOf(context);
    return (size.width * ratio).clamp(minHeight, maxHeight).toDouble();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startClockTicker();
    _initBatteryMonitoring();
    _initProvider();
  }

  void _initBatteryMonitoring() {
    _refreshBatteryStatus();
    _batterySubscription = _battery.onBatteryStateChanged.listen((_) {
      if (_provider?.readConfig.showBattery == true) _refreshBatteryStatus();
    });
  }

  Future<void> _refreshBatteryStatus() async {
    try {
      final level = await _battery.batteryLevel;
      if (!mounted) return;
      setState(() {
        _batteryLevel = level >= 0 && level <= 100 ? level : null;
      });
    } catch (e) {
      AppLogger.instance.debug('获取电量信息失败: $e');
    }
  }

  void _initProvider() {
    try {
      AppLogger.instance.debug('[ReaderPage] 开始初始化 provider...');

      // === 从 Provider 树获取已存在的服务，避免重复创建 ===
      // 说明：这些服务在 main.dart 的 MultiProvider 中已注册，
      // 直接使用 context.read<T>() 获取单例，显著减少初始化时间（~500ms → ~50ms）

      final bookmarkRepository = context.read<BookmarkRepository>();
      final bookSourceRepository = context.read<BookSourceRepository>();
      final bookSourceService = context.read<BookSourceService>();
      final preloadService = context.read<PreloadService>();
      final chapterCache = context.read<ChapterCacheService?>();
      final readingStatsRepository = context.read<ReadingStatsRepository>();

      // 单例服务保持原有访问方式
      final effectiveReplaceService = EffectiveReplaceService.instance;

      // === 以下服务为页面级别，需要本地创建 ===
      final brightnessControlService = ScreenBrightnessControlService();

      _preferences = context.read<SharedPreferences>();
      final readConfigManager = ReadConfigManager(
        sharedPreferences: _preferences,
      );
      final initialConfig = readConfigManager.loadReadConfig();

      final ttsService = TTSService();

      final bookmarkService = BookmarkService(
        bookmarkRepository: bookmarkRepository,
      );
      final readingService = BookReadingService(
        openLatest: widget.openLatest,
        effectiveReplaceService: effectiveReplaceService,
        preloadService: preloadService,
        chapterCacheService: chapterCache,
        bookSourceRepository: bookSourceRepository,
        bookSourceService: bookSourceService,
      )..updateReadConfig(initialConfig);

      _provider = ReadBookProvider(
        readingStatsRepository: readingStatsRepository,
        effectiveReplaceService: effectiveReplaceService,
        bookmarkService: bookmarkService,
        configService: readConfigManager,
        brightnessService: brightnessControlService,
        ttsService: ttsService,
        readingService: readingService,
      );

      _readingService = readingService;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openBook());
      });
    } catch (e, stackTrace) {
      AppLogger.instance.debug('Error initializing provider: $e');
      AppLogger.instance.debug('Stack trace: $stackTrace');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelPendingImageFetches('ReaderPage disposed');
    _payActionCancelToken?.cancel('ReaderPage disposed');
    _imageDecodeFutures.clear();
    _batterySubscription?.cancel();
    _clockTicker?.cancel();
    _readingHintTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    _provider?.dispose();
    super.dispose();
  }

  void _startClockTicker() {
    _clockText = _formatCurrentTime();
    _clockTicker?.cancel();
    _clockTicker = Timer.periodic(const Duration(seconds: 30), (_) {
      final latest = _formatCurrentTime();
      if (!mounted ||
          latest == _clockText ||
          _provider?.readConfig.showTime != true) {
        return;
      }
      setState(() {
        _clockText = latest;
      });
    });
  }

  String _formatCurrentTime() {
    final now = DateTime.now();
    final hour = now.hour.toString().padLeft(2, '0');
    final minute = now.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final provider = _provider;
    if (provider == null) return;

    if (state == AppLifecycleState.paused) {
      provider.stopReadingTimer();
      if (provider.isAutoScrolling) provider.stopAutoScroll();
      unawaited(provider.saveProgress());
    } else if (state == AppLifecycleState.resumed) {
      provider.startReadingTimer();
    }
  }

  Future<void> _openBook() async {
    final provider = _provider;
    if (provider == null) return;

    final bookToOpen = provider.currentBook ?? widget.book;
    await _ensureReaderBookSource(bookToOpen);
    if (!mounted || _provider == null) return;

    final initialPageSize =
        provider.currentPageSize ?? MediaQuery.of(context).size;
    _pageSize = initialPageSize;
    await provider.openBook(bookToOpen, pageSize: initialPageSize);

    final refreshedBook = provider.currentBook;
    if (mounted &&
        refreshedBook != null &&
        refreshedBook.origin != _readerBookSourceOrigin) {
      await _ensureReaderBookSource(refreshedBook);
    }
    if (mounted && _startReadAloudPending && provider.errorMessage == null) {
      _startReadAloudPending = false;
      await provider.playAloud();
    }
  }

  Future<void> _ensureReaderBookSource(Book book) async {
    if (book.origin == BookType.localTag) {
      _cancelPendingImageFetches('Opened local book');
      _readerBookSource = null;
      _readerBookSourceOrigin = book.origin;
      _imageDecodeFutures.clear();
      return;
    }
    if (_readerBookSourceOrigin == book.origin) return;

    BookSource? source;
    try {
      source = await context.read<BookSourceRepository>().getBookSourceByUrl(
        book.origin,
      );
    } catch (error) {
      AppLogger.instance.debug('[ReaderPage] 获取图片书源失败: $error');
    }
    if (!mounted) return;
    _cancelPendingImageFetches('Reader source changed');
    setState(() {
      _readerBookSource = source;
      _readerBookSourceOrigin = source == null ? null : book.origin;
      _imageDecodeFutures.clear();
    });
  }

  void _cancelPendingImageFetches(String reason) {
    for (final token in _imageFetchCancelTokens.toList()) {
      if (!token.isCancelled) token.cancel(reason);
    }
    _imageFetchCancelTokens.clear();
  }

  /// 处理点击事件
  void _handleTap(TapUpDetails details) =>
      _handleReaderTap(details.globalPosition);

  void _handleReaderTap(Offset position) {
    if (_provider == null) return;

    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final screenWidth = box.size.width;
    final screenHeight = box.size.height;
    final local = box.globalToLocal(position);
    final dx = local.dx;
    final dy = local.dy;

    // 如果菜单正在显示,点击任何位置都隐藏菜单
    if (_provider!.showMenu || _provider!.showChapterList) {
      _provider!.hideAllMenus();
      return;
    }

    // 将屏幕分为9个区域
    final horizontalZone = dx < screenWidth / 3
        ? 0
        : dx < screenWidth * 2 / 3
        ? 1
        : 2;
    final verticalZone = dy < screenHeight / 3
        ? 0
        : dy < screenHeight * 2 / 3
        ? 1
        : 2;

    // 中心区域显示菜单
    if (horizontalZone == 1 && verticalZone == 1) {
      _provider!.toggleMenu();
      return;
    }

    final isScrollMode = _provider!.animationType == PageFlipAnimation.scroll;
    if (isScrollMode) {
      // 滚动阅读模式下，点击区域改为上下分区：
      // 上半屏上一页（上滚），下半屏下一页（下滚）
      final scrollDown = dy >= screenHeight / 2;
      if (_scrollController.hasClients) {
        final position = _scrollController.position;
        if ((scrollDown ? position.extentAfter : position.extentBefore) <= 1) {
          _handleScrollBoundaryChapterChange(
            provider: _provider!,
            toNextChapter: scrollDown,
          );
          return;
        }
        final delta = position.viewportDimension * 0.9 * (scrollDown ? 1 : -1);
        final target = (position.pixels + delta)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if (MediaQuery.disableAnimationsOf(context)) {
          _scrollController.jumpTo(target);
        } else {
          _scrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      }
      return;
    }

    // 右侧区域翻页
    if (horizontalZone == 2 || (horizontalZone == 1 && verticalZone == 2)) {
      _advancePage(_provider!);
    }
    // 左侧区域翻页
    else {
      _retreatPage(_provider!);
    }
  }

  /// 处理滑动手势
  void _handlePanStart(DragStartDetails details) => _pageDrag = Offset.zero;

  void _trackPageDrag(DragUpdateDetails details) => _pageDrag += details.delta;

  void _handlePanEnd(DragEndDetails details) {
    final provider = _provider;
    if (provider == null ||
        provider.isLoading ||
        provider.hasSelection ||
        provider.animationType == PageFlipAnimation.scroll) {
      return;
    }
    // A deliberate slow drag can end at rest. Keep short flicks responsive
    // but ignore vertical movement and tiny drifts while holding the phone.
    final velocity = details.velocity.pixelsPerSecond;
    final direction =
        _pageDrag.dx.abs() >= (_pageSize.width * .16).clamp(42, 88)
        ? _pageDrag
        : velocity.dx.abs() > 100
        ? velocity
        : Offset.zero;
    if (direction.dx.abs() <= direction.dy.abs()) return;
    if (direction.dx > 0) {
      _retreatPage(provider);
    } else {
      _advancePage(provider);
    }
  }

  Duration _resolvePageAnimationDuration(PageFlipAnimation animationType) {
    if (MediaQuery.disableAnimationsOf(context)) return Duration.zero;
    switch (animationType) {
      case PageFlipAnimation.none:
        return Duration.zero;
      case PageFlipAnimation.slide:
      case PageFlipAnimation.cover:
        return const Duration(milliseconds: 240);
      case PageFlipAnimation.simulation:
        return const Duration(milliseconds: 340);
      case PageFlipAnimation.scroll:
        return const Duration(milliseconds: 200);
      case PageFlipAnimation.curl:
        return const Duration(milliseconds: 300);
      case PageFlipAnimation.fade:
        return const Duration(milliseconds: 220);
    }
  }

  Curve _resolvePageAnimationCurve(PageFlipAnimation animationType) {
    switch (animationType) {
      case PageFlipAnimation.simulation:
      case PageFlipAnimation.curl:
        return Curves.easeOutCubic;
      case PageFlipAnimation.fade:
        return Curves.easeOut;
      case PageFlipAnimation.none:
        return Curves.linear;
      default:
        return Curves.easeOutCubic;
    }
  }

  void _showReadingHint(
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    if (!mounted) return;
    setState(() {
      _readingHint = message;
    });
    _readingHintTimer?.cancel();
    _readingHintTimer = Timer(duration, () {
      if (!mounted) return;
      setState(() {
        _readingHint = null;
      });
    });
  }

  bool _canVolumePage(ReadBookProvider provider) =>
      provider.readConfig.volumeKeyPage &&
      !provider.showMenu &&
      !provider.showChapterList &&
      !provider.isLoading &&
      provider.errorMessage == null &&
      !_showSearchPanel &&
      !provider.hasSelection &&
      (provider.readAloudState == ReadAloudState.stopped ||
          provider.readAloudState == ReadAloudState.error) &&
      provider.currentPage != null;

  void _retreatPage(ReadBookProvider provider) {
    if (provider.isLoading) return;
    if (provider.currentPageIndex == 0 && !provider.hasPreviousChapter) {
      _showReadingHint('已到第一页');
      return;
    }
    provider.previousPage(pageSize: _pageSize);
  }

  void _advancePage(ReadBookProvider provider) {
    if (provider.isLoading) return;
    if (provider.currentPageIndex >= provider.currentPages.length - 1 &&
        !provider.hasNextChapter) {
      if (!_showSampleEnd(provider)) _showReadingHint('已到最后一页');
      return;
    }
    provider.nextPage(pageSize: _pageSize);
  }

  bool _showSampleEnd(ReadBookProvider provider) {
    final book = provider.currentBook;
    if (book == null ||
        provider.isLoading ||
        provider.hasNextChapter ||
        !LocalReadingSample.isSample(book) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('示例已读完'),
        content: const Text('可以导入本机的书，或用自己的书源搜书。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('留在本页'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, AppRouter.search),
            child: const Text('搜书'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, AppRouter.import),
            child: const Text('导入自己的书'),
          ),
        ],
      ),
    ).then((route) {
      if (mounted && route != null) context.push(route);
    });
    return true;
  }

  Future<void> _handleScrollBoundaryChapterChange({
    required ReadBookProvider provider,
    required bool toNextChapter,
  }) async {
    if (_isScrollBoundarySwitchingChapter || provider.isLoading) {
      return;
    }

    if (toNextChapter
        ? !provider.hasNextChapter
        : !provider.hasPreviousChapter) {
      if (!toNextChapter || !_showSampleEnd(provider)) {
        _showReadingHint(toNextChapter ? '已到最后一页' : '已到第一页');
      }
      return;
    }
    _isScrollBoundarySwitchingChapter = true;
    var keepLockedForPostFrame = false;

    try {
      _showReadingHint(
        toNextChapter ? '已到本章末尾，正在加载下一章...' : '已到本章开头，正在加载上一章...',
      );

      final success = toNextChapter
          ? await provider.nextChapter(pageSize: _pageSize)
          : await provider.previousPage(pageSize: _pageSize);
      if (!success || !mounted) {
        return;
      }

      keepLockedForPostFrame = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _isScrollBoundarySwitchingChapter = false;
      });
    } finally {
      if (!keepLockedForPostFrame) {
        _isScrollBoundarySwitchingChapter = false;
      }
    }
  }

  // 到达首尾后留在当前页，继续拖出边界才换章。单页章节的两端
  // 位置相同，必须依据手势方向判断。兼容弹性滚动和钳制滚动。
  void _trackChapterPull(ReadBookProvider provider, ScrollNotification event) {
    final metrics = event.metrics;
    if (event is ScrollStartNotification) {
      _chapterPull = 0;
    } else if (event is OverscrollNotification && event.dragDetails != null) {
      _chapterPull += event.overscroll;
    } else if (event is ScrollUpdateNotification && event.dragDetails != null) {
      _chapterPull =
          metrics.pixels -
          metrics.pixels.clamp(
            metrics.minScrollExtent,
            metrics.maxScrollExtent,
          );
    } else if (event is ScrollEndNotification) {
      final pull = _chapterPull;
      _chapterPull = 0;
      if (pull.abs() < 24) return;
      if ((pull > 0 ? metrics.extentAfter : metrics.extentBefore) <= 1) {
        _handleScrollBoundaryChapterChange(
          provider: provider,
          toNextChapter: pull > 0,
        );
      }
    }
  }

  void _trackScrollChapterBoundary(ReadBookProvider provider) {
    if (provider.animationType != PageFlipAnimation.scroll ||
        provider.currentPages.isEmpty) {
      _lastScrollBoundaryChapterIndex = provider.currentChapterIndex;
      return;
    }

    final currentChapterIndex = provider.currentChapterIndex;
    if (_lastScrollBoundaryChapterIndex == null) {
      _lastScrollBoundaryChapterIndex = currentChapterIndex;
      return;
    }
    if (_lastScrollBoundaryChapterIndex == currentChapterIndex) {
      return;
    }

    _lastScrollBoundaryChapterIndex = currentChapterIndex;
    final chapterTotal = provider.readableChapterCount;
    final number = provider.currentChapterNumber;
    final chapterTitle = provider.currentChapter?.getDisplayTitle() ?? '';
    final message = chapterTitle.isEmpty
        ? '已进入第 $number/$chapterTotal 章'
        : '已进入第 $number/$chapterTotal 章 · $chapterTitle';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showReadingHint(message);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_provider == null) {
      final initializationPalette = ReaderChromePalette.fromConfig(
        Theme.of(context).brightness == Brightness.dark
            ? ReadConfig.darkConfig
            : ReadConfig.defaultConfig,
      );
      return Scaffold(
        backgroundColor: initializationPalette.backgroundColor,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline,
                  color: initializationPalette.accentColor,
                  size: 48,
                ),
                const SizedBox(height: 16),
                Text(
                  '无法初始化阅读器，请返回后重试。',
                  style: TextStyle(
                    color: initializationPalette.textColor,
                    fontSize: 16,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                CupertinoButton.filled(
                  color: initializationPalette.accentColor,
                  foregroundColor: initializationPalette.onAccentColor,
                  onPressed: () {
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    } else if (context.canPop()) {
                      context.pop();
                    }
                  },
                  child: const Text('返回'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ChangeNotifierProvider.value(
      value: _provider!,
      child: Consumer<ReadBookProvider>(
        builder: (context, provider, child) {
          if (provider.errorMessage != null ||
              provider.animationType != PageFlipAnimation.scroll) {
            _syncingScrollPosition = false;
            _scrollPages = null;
          }
          _trackScrollChapterBoundary(provider);
          _offerGuide(provider);
          final covered = provider.showMenu || provider.showChapterList;
          final hasOverlay =
              !covered &&
              provider.errorMessage == null &&
              (_showSearchPanel || provider.hasSelection);
          final darkPaper = ReaderChromePalette.fromConfig(
            provider.readConfig,
          ).isDark;
          final icons = darkPaper ? Brightness.light : Brightness.dark;
          final content = ReaderVolumeKeys(
            enabled: _canVolumePage(provider),
            previous: () {
              if (_canVolumePage(provider)) _retreatPage(provider);
            },
            next: () {
              if (_canVolumePage(provider)) _advancePage(provider);
            },
            child: Scaffold(
              backgroundColor: provider.readConfig.backgroundColor,
              body: Stack(
                children: [
                  // 主阅读区域
                  if (provider.errorMessage == null)
                    Semantics(
                      container: true,
                      hidden: covered,
                      excludeSemantics: covered,
                      child: IgnorePointer(
                        ignoring: covered,
                        child: _buildReadingArea(provider),
                      ),
                    ),

                  if (_isE2eMode)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Opacity(
                        opacity: 0.01,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: IconButton(
                            key: const ValueKey('reader-e2e-show-menu'),
                            onPressed: provider.toggleMenu,
                            icon: const Icon(Icons.menu),
                          ),
                        ),
                      ),
                    ),

                  if (!provider.showMenu &&
                      !provider.showChapterList &&
                      !_showSearchPanel &&
                      !provider.hasSelection &&
                      provider.currentPages.isNotEmpty)
                    _buildTopStatusBar(provider),

                  // 元数据修复进度指示器
                  if (provider.isFixingMetadata)
                    _buildMetadataFixingOverlay(provider),

                  // 加载指示器
                  if (provider.isLoading && !provider.isFixingMetadata)
                    if (provider.currentPages.isNotEmpty)
                      _buildChapterTransitionPlaceholder(provider)
                    else
                      Center(
                        child: CircularProgressIndicator(
                          color: ReaderChromePalette.fromConfig(
                            provider.readConfig,
                          ).accentColor,
                        ),
                      ),

                  if (!provider.isLoading &&
                      (provider.readConfig.showTopTitle ||
                          provider.isMangaContent ||
                          MediaQuery.accessibleNavigationOf(context)) &&
                      provider.errorMessage == null &&
                      !provider.showMenu &&
                      !provider.showChapterList &&
                      !_showSearchPanel &&
                      !provider.hasSelection &&
                      (provider.currentPages.isNotEmpty ||
                          provider.isMangaContent))
                    PositionedDirectional(
                      top: 0,
                      end: 0,
                      child: SafeArea(
                        bottom: false,
                        child: IconButton(
                          tooltip: '阅读设置与排版',
                          constraints: const BoxConstraints.tightFor(
                            width: 48,
                            height: 48,
                          ),
                          iconSize: 16,
                          color: ReaderChromePalette.fromConfig(
                            provider.readConfig,
                          ).secondaryTextColor,
                          onPressed: provider.toggleMenu,
                          icon: const Icon(Icons.tune),
                        ),
                      ),
                    ),

                  // 阅读边界提示
                  if (_readingHint != null &&
                      !provider.showMenu &&
                      !provider.showChapterList)
                    _buildReadingHintOverlay(provider),

                  // 错误消息
                  if (provider.errorMessage != null &&
                      !provider.isLoading &&
                      !provider.isFixingMetadata)
                    _buildErrorOverlay(provider),

                  // 章节列表
                  if (provider.showChapterList)
                    ChapterListWidget(
                      chapters: provider.chapters,
                      currentChapterIndex: provider.currentChapterIndex,
                      readConfig: provider.readConfig,
                      onChapterSelected: (index) {
                        provider.jumpToChapter(index, pageSize: _pageSize);
                        provider.toggleChapterList();
                      },
                      onClose: () => provider.toggleChapterList(),
                      onCacheChapter: provider.cacheChapter,
                      onVisibleRange: provider.checkVisibleCache,
                    ),

                  // 底部菜单
                  if (provider.showMenu && provider.errorMessage == null)
                    ReaderMenuWidget(
                      onClose: () => provider.toggleMenu(),
                      onReaderSourceChanged: (book) =>
                          unawaited(_ensureReaderBookSource(book)),
                      onShowChapterList: () {
                        provider.toggleMenu();
                        provider.toggleChapterList();
                      },
                      onConfigChanged: (config) {
                        if (config.showTime) _clockText = _formatCurrentTime();
                        if (config.showBattery &&
                            !provider.readConfig.showBattery) {
                          unawaited(_refreshBatteryStatus());
                        }
                        provider.updateReadConfig(config, pageSize: _pageSize);
                      },
                      onAddBookmark: () => provider.addBookmark(),
                      onSourceLogin: () => _handleManualSourceLogin(provider),
                      showPayAction: _canShowPayAction(provider),
                      onPayAction: () => unawaited(_handlePayAction(provider)),
                    ),

                  // Search Result Drawer
                  if (provider.errorMessage == null &&
                      _showSearchPanel &&
                      _showSearchResultDrawer &&
                      _searchResults.isNotEmpty)
                    _buildSearchResultsDrawer(),

                  // Search Panel
                  if (provider.errorMessage == null && _showSearchPanel)
                    _buildSearchPanel(),

                  // Context Menu for Text Selection
                  if (provider.errorMessage == null &&
                      provider.hasSelection &&
                      !provider.showMenu &&
                      !provider.showChapterList)
                    _buildContextMenu(provider),

                  // Cupertino does not start a route gesture when any
                  // PopScope vetoes the pop. Reserve the edge only then.
                  if (defaultTargetPlatform == TargetPlatform.iOS &&
                      (hasOverlay ||
                          provider.showChapterList ||
                          (provider.showMenu && provider.errorMessage == null)))
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 20,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        dragStartBehavior: DragStartBehavior.down,
                        onHorizontalDragStart: (_) => _overlayBackDrag = 0,
                        onHorizontalDragUpdate: (details) {
                          _overlayBackDrag += details.primaryDelta!;
                        },
                        onHorizontalDragEnd: (_) {
                          if (_overlayBackDrag >= 72 &&
                              ModalRoute.of(context)?.isCurrent == true) {
                            // All overlays use the same one-level back action
                            // for this gesture and the platform Back button.
                            unawaited(Navigator.of(context).maybePop());
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
          return PopScope<Object?>(
            canPop: !hasOverlay,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) {
                unawaited(provider.saveProgress());
                final current = provider.currentBook;
                final notifyDetails = widget.onSourceChanged;
                if (current == null || notifyDetails == null) return;
                final original = widget.book;
                final changedEdition =
                    current.origin != original.origin ||
                    current.bookUrl != original.bookUrl;
                // A trial has no shelf row to reload on the next visit.
                final moved =
                    current.durChapterIndex != original.durChapterIndex ||
                    current.durChapterPos != original.durChapterPos;
                if (changedEdition ||
                    (moved &&
                        TrialBookUrl.sourceUrl(current.bookUrl) !=
                            current.bookUrl)) {
                  notifyDetails(current);
                }
              } else if (hasOverlay) {
                if (provider.hasSelection) {
                  _clearReaderSelection(provider);
                } else if (_showSearchResultDrawer) {
                  _toggleSearchResultDrawer(false);
                } else {
                  _closeSearchPanel();
                }
              }
            },
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarBrightness: darkPaper
                    ? Brightness.dark
                    : Brightness.light,
                statusBarIconBrightness: icons,
                systemNavigationBarColor: provider.readConfig.backgroundColor,
                systemNavigationBarIconBrightness: icons,
              ),
              child: content,
            ),
          );
        },
      ),
    );
  }

  /// 处理阅读链路中的登录异常
  /// 阅读器中的手动登录入口
  ///
  /// 统一走 WebView 登录，登录成功后立即刷新当前章节。
  Future<void> _handleManualSourceLogin(ReadBookProvider provider) async {
    final book = provider.currentBook;
    if (book == null || book.origin == 'local') {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本地书籍无需登录书源')));
      }
      return;
    }

    if (provider.showMenu) {
      provider.toggleMenu();
    }

    final sourceRepository = context.read<BookSourceRepository>();
    final sourceUrl =
        provider.needsLoginException?.bookSourceUrl ?? book.origin;
    final targetChapter = provider.currentChapter;
    bool stillOnTarget() =>
        mounted &&
        provider.currentBook?.bookUrl == book.bookUrl &&
        provider.currentChapter?.index == targetChapter?.index &&
        provider.currentChapter?.url == targetChapter?.url &&
        !provider.isLoading;
    BookSource? source;
    try {
      source = await sourceRepository.getBookSourceByUrl(sourceUrl);
    } catch (e) {
      AppLogger.instance.debug('[ReaderPage] 手动登录时加载书源失败: $e');
    }

    if (!mounted || !stillOnTarget()) return;
    if (source == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('未找到当前书源配置')));
      return;
    }
    final currentSource = source;

    final result = await LoginButtonWidget.manage(context, currentSource);
    if (!stillOnTarget() || result != SourceLoginActionResult.saved) return;

    if (provider.currentChapter != null) {
      await provider.refreshCurrentChapter(pageSize: _pageSize);
    } else {
      await _openBook();
    }
  }

  bool _canShowPayAction(ReadBookProvider provider) {
    return !isStoreRelease &&
        !_isPayActionPending &&
        provider.currentChapter != null &&
        _readerBookSource?.ruleContent?.payAction?.trim().isNotEmpty == true;
  }

  Future<void> _handlePayAction(ReadBookProvider provider) async {
    if (isStoreRelease || _isPayActionPending) return;
    final book = provider.currentBook;
    final chapter = provider.currentChapter;
    final source = _readerBookSource;
    if (book == null || chapter == null || source == null) return;
    if (source.ruleContent?.payAction?.trim().isNotEmpty != true) return;

    _isPayActionPending = true;
    if (provider.showMenu) provider.toggleMenu();
    CancelToken? cancelToken;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('获取付费章节'),
          content: Text('是否为“${chapter.title}”执行书源规则？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('继续'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;

      cancelToken = CancelToken();
      _payActionCancelToken = cancelToken;
      final result = await context.read<BookSourceService>().executePayAction(
        source,
        book,
        chapter,
        cancelToken: cancelToken,
      );
      if (!mounted ||
          provider.currentBook?.bookUrl != book.bookUrl ||
          provider.currentBook?.origin != book.origin ||
          provider.currentChapter?.url != chapter.url ||
          provider.currentChapter?.index != chapter.index) {
        return;
      }

      switch (result.kind) {
        case PayActionResultKind.openUrl:
          final url = result.url;
          if (url == null) return;
          await Navigator.of(context, rootNavigator: true).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => StartBrowserPage(url: url, title: chapter.title),
              settings: const RouteSettings(name: 'readerPayAction'),
            ),
          );
        case PayActionResultKind.refreshChapterList:
          await provider.refreshBookAfterPayAction(
            pageSize: _pageSize,
            cancelToken: cancelToken,
          );
        case PayActionResultKind.none:
          break;
      }
    } catch (error) {
      AppLogger.instance.error(
        '[ReaderPage] payAction failed (${error.runtimeType})',
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('付费规则执行失败')));
      }
    } finally {
      if (cancelToken != null &&
          identical(_payActionCancelToken, cancelToken)) {
        _payActionCancelToken = null;
      }
      _isPayActionPending = false;
      if (mounted) setState(() {});
    }
  }

  void _syncScrollLayout(ReadBookProvider provider, double pageHeight) {
    final pages = provider.currentPages;
    final jumpRevision = provider.scrollJumpRevision;
    final pagesChanged = !identical(_scrollPages, pages);
    if (!pagesChanged &&
        _scrollPageHeight == pageHeight &&
        _scrollJumpRevision == jumpRevision) {
      return;
    }

    final anchor = pagesChanged ? provider.scrollRestoreOffset : null;
    _scrollPages = pages;
    _scrollPageHeight = pageHeight;
    _scrollJumpRevision = jumpRevision;
    _syncingScrollPosition = true;
    // A new pagination result can move the restored anchor to another page
    // without changing the chapter. Do not treat this jump as a user scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(_scrollPages, pages) ||
          _scrollJumpRevision != jumpRevision ||
          _scrollPageHeight != pageHeight) {
        return;
      }
      try {
        if (!_scrollController.hasClients ||
            !identical(provider.currentPages, pages) ||
            provider.scrollJumpRevision != jumpRevision ||
            provider.animationType != PageFlipAnimation.scroll) {
          return;
        }
        final pageIndex = provider.currentPageIndex;
        var lineTop = 0.0;
        if (anchor != null && anchor > 0) {
          final page = pages[pageIndex];
          if (anchor >= page.textStart && anchor <= page.textEnd) {
            for (var i = page.lines.length - 1; i >= 0; i--) {
              final line = page.lines[i];
              if (!line.isTitle && line.lineStart <= anchor) {
                lineTop = line.lineTop;
                break;
              }
            }
          }
        }
        final position = _scrollController.position;
        final target = (pageIndex * pageHeight + lineTop)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if (position.pixels != target) _scrollController.jumpTo(target);
      } finally {
        _syncingScrollPosition = false;
      }
    });
  }

  /// 构建阅读区域
  Widget _buildReadingArea(ReadBookProvider provider) {
    // 检测漫画内容
    if (provider.isMangaContent) {
      final imageStyle = ReaderImageStyleResolver.resolve(
        bookType: provider.currentBook?.type,
        bookSetting: provider.currentBook?.readConfig?.imageStyle,
        userSetting: provider.readConfig.imageStyle,
        sourceRule: _readerBookSource?.ruleContent?.imageStyle,
      );
      switch (imageStyle) {
        case ReaderImageStyleResolver.text:
          return _buildMangaTextReadingArea(provider);
        case ReaderImageStyleResolver.single:
          return _buildMangaSingleImageArea(provider);
        case ReaderImageStyleResolver.full:
          return _buildMangaReadingArea(provider, imageFit: BoxFit.fitWidth);
        default:
          return _buildMangaReadingArea(provider, imageFit: BoxFit.scaleDown);
      }
    }
    final enablePanGesture = provider.animationType != PageFlipAnimation.scroll;

    // Measure the SafeArea during loading so the first pagination already
    // uses the same viewport as the painter, including header and footer.
    if (provider.currentPages.isEmpty &&
        !provider.isLoading &&
        provider.currentBook != null) {
      return GestureDetector(
        onTapUp: _handleTap,
        onPanStart: enablePanGesture ? _handlePanStart : null,
        onPanUpdate: enablePanGesture ? _trackPageDrag : null,
        onPanEnd: enablePanGesture ? _handlePanEnd : null,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '暂无内容',
                    style: TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '可尝试重新加载或返回书架',
                    style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () {
                          _openBook();
                        },
                        child: const Text('重试加载'),
                      ),
                      OutlinedButton(
                        onPressed: _leaveReader,
                        child: const Text('返回'),
                      ),
                      FilledButton(
                        onPressed: () {
                          AppRestart.restart(reason: 'reader_empty_content');
                        },
                        child: const Text('重启应用'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final headerHeight = provider.readConfig.showTopTitle
        ? _topStatusBarReservedSpace +
              MediaQuery.textScalerOf(context).scale(11) -
              11
        : 0.0;
    final scrollMode = provider.animationType == PageFlipAnimation.scroll;
    return GestureDetector(
      onPanStart: enablePanGesture ? _handlePanStart : null,
      onPanUpdate: enablePanGesture ? _trackPageDrag : null,
      onPanEnd: enablePanGesture ? _handlePanEnd : null,
      child: SafeArea(
        // 使用 SafeArea 自动处理顶部和底部安全区域
        child: Stack(
          children: [
            // 主要的文本内容区域 - 填充整个可用空间
            Positioned.fill(
              // A scrolling line can otherwise pass directly under the fixed
              // chapter title, especially when restoring a mid-page anchor.
              top: scrollMode ? headerHeight : 0.0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // LayoutBuilder 自动提供精确的可用尺寸
                  final newSize = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  // SafeArea already consumed the system bar insets;
                  // pass zero so the factory doesn't deduct them again.
                  const bottomSafeArea = 0.0;
                  final topOverlayHeight = scrollMode ? 0.0 : headerHeight;
                  final bottomOverlayHeight = _shouldShowBottomBar(provider)
                      ? _bottomStatusBarReservedSpace
                      : 0.0;

                  // 检测尺寸或预留浮层高度变化并更新
                  if (_pageSize != newSize ||
                      _lastAppliedLayoutRevision != _layoutRevision ||
                      _lastAppliedBottomSafeArea != bottomSafeArea ||
                      _lastAppliedBottomOverlayHeight != bottomOverlayHeight ||
                      _lastAppliedTopOverlayHeight != topOverlayHeight) {
                    _pageSize = newSize;
                    _lastAppliedLayoutRevision = _layoutRevision;
                    _lastAppliedBottomSafeArea = bottomSafeArea;
                    _lastAppliedBottomOverlayHeight = bottomOverlayHeight;
                    _lastAppliedTopOverlayHeight = topOverlayHeight;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted ||
                          _pageSize != newSize ||
                          _lastAppliedBottomOverlayHeight !=
                              bottomOverlayHeight ||
                          _lastAppliedTopOverlayHeight != topOverlayHeight) {
                        return;
                      }
                      // The provider restores the text offset after repagination.
                      // Scroll callbacks below must not overwrite that anchor.
                      provider.onPageSizeChanged(
                        newSize,
                        bottomSafeArea: bottomSafeArea,
                        bottomOverlayHeight: bottomOverlayHeight,
                        topOverlayHeight: topOverlayHeight,
                      );
                    });
                  }

                  if (provider.currentPages.isEmpty) {
                    return const SizedBox.expand();
                  }
                  // Compute shared layout metrics for TextPagePainter.
                  final layoutMetrics = ReaderTextLayoutMetrics.resolve(
                    provider.readConfig,
                    _pageSize,
                    bottomSafeArea: bottomSafeArea,
                    bottomOverlayHeight: bottomOverlayHeight,
                    topOverlayHeight: topOverlayHeight,
                  );

                  if (provider.animationType == PageFlipAnimation.scroll) {
                    _syncScrollLayout(provider, newSize.height);

                    return NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (_isScrollBoundarySwitchingChapter ||
                            _syncingScrollPosition ||
                            provider.currentPageSize != newSize ||
                            provider.isLoading) {
                          return false;
                        }

                        if (notification is ScrollUpdateNotification ||
                            notification is ScrollEndNotification) {
                          provider.rememberVisibleLine(
                            notification.metrics.pixels,
                            newSize.height,
                            settled: notification is ScrollEndNotification,
                          );
                        }
                        _trackChapterPull(provider, notification);
                        return false;
                      },
                      child: ListView.builder(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.zero,
                        itemExtent: newSize.height,
                        itemCount: provider.currentPages.length,
                        itemBuilder: (context, index) {
                          return TextPageWidget(
                            key: ValueKey<int>(index),
                            page: provider.currentPages[index],
                            config: provider.readConfig,
                            bookTitle: provider.currentBook?.name ?? '',
                            bookAuthor: provider.currentBook?.author ?? '',
                            totalChapters: provider.readableChapterCount,
                            chapterNumber: provider.currentChapterNumber,
                            footerMetaText: _buildFooterMetaText(provider),
                            footerReservedSpace: bottomOverlayHeight,
                            horizontalInset: layoutMetrics.leftInset,
                            contentWidth: layoutMetrics.contentWidth,
                            onPageTap: _handleReaderTap,
                          );
                        },
                      ),
                    );
                  }
                  _scrollPages = null;
                  _scrollPageHeight = null;
                  _scrollJumpRevision = null;
                  _syncingScrollPosition = false;

                  return AnimatedSwitcher(
                    duration: _resolvePageAnimationDuration(
                      provider.animationType,
                    ),
                    switchInCurve: _resolvePageAnimationCurve(
                      provider.animationType,
                    ),
                    switchOutCurve: Curves.easeInQuad,
                    transitionBuilder:
                        (Widget child, Animation<double> animation) {
                          final controller = PageFlipAnimationController(
                            animationType: provider.animationType,
                          );
                          return controller.buildTransition(
                            child: child,
                            animation: animation,
                            direction: provider.pageFlipDirection,
                          );
                        },
                    child: TextPageWidget(
                      key: ValueKey<int>(provider.currentPageIndex),
                      page: provider.currentPages[provider.currentPageIndex],
                      config: provider.readConfig,
                      bookTitle: provider.currentBook?.name ?? '',
                      bookAuthor: provider.currentBook?.author ?? '',
                      totalChapters: provider.readableChapterCount,
                      chapterNumber: provider.currentChapterNumber,
                      footerMetaText: _buildFooterMetaText(provider),
                      footerReservedSpace: bottomOverlayHeight,
                      horizontalInset: layoutMetrics.leftInset,
                      contentWidth: layoutMetrics.contentWidth,
                      onPageTap: _handleReaderTap,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建章节切换过渡占位层
  Widget _buildChapterTransitionPlaceholder(ReadBookProvider provider) {
    final hint = provider.loadingHint ?? '正在切换章节...';
    final chapterTitle = provider.currentChapter?.getDisplayTitle() ?? '';
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);

    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: palette.backgroundColor.withValues(alpha: 0.9),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                    decoration: BoxDecoration(
                      color: palette.surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: palette.borderColor,
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              palette.accentColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textColor,
                                ),
                              ),
                              if (chapterTitle.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  chapterTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.secondaryTextColor,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.surfaceColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: palette.borderColor,
                          width: 0.8,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final availableHeight = (constraints.maxHeight - 32)
                                .clamp(0.0, double.infinity);
                            final estimatedLines = (availableHeight / 28)
                                .floor()
                                .clamp(6, 22)
                                .toInt();
                            return Align(
                              alignment: Alignment.topLeft,
                              child: ReadingContentSkeleton(
                                lineCount: estimatedLines,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 构建阅读边界提示层
  Widget _buildReadingHintOverlay(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    return Positioned(
      top: MediaQuery.of(context).padding.top + 12,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: Center(
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: _readingHint == null ? 0 : 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: palette.surfaceColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.borderColor, width: 0.7),
              ),
              child: Text(
                _readingHint ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.textColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 构建阅读错误覆盖层
  ///
  /// 说明：之前仅展示文本会遮挡手势，导致用户“无法点击/操作”；
  /// 这里提供可恢复入口（重试/返回/重启）。
  Widget _buildErrorOverlay(ReadBookProvider provider) {
    final lookup = _readingService?.offlineRecovery;
    return FutureBuilder<int?>(
      key: ObjectKey(lookup),
      future: lookup,
      builder: (context, snapshot) =>
          _buildRecoveryActions(provider, snapshot.data),
    );
  }

  Widget _buildRecoveryActions(ReadBookProvider provider, int? offlineIndex) {
    final reading = _readingService;
    final failure = reading?.availabilityFailure;
    final login = provider.needsLoginException;
    final isMissingFile = failure is LocalBookUnavailable;
    final title = switch (failure) {
      ReaderConnectionFailure() => '暂时无法连接书源',
      LocalBookUnavailable() => '本地书籍文件缺失',
      ChapterBodyUnavailable() => '本章正文不可用',
      _ when login != null => '需要登录书源',
      _ => '加载失败',
    };
    final message = switch (failure) {
      ReaderConnectionFailure() => '请检查网络后重试，或选择本机已缓存的章节。',
      LocalBookUnavailable() => '请恢复原书文件后重试，或返回书架重新导入。',
      ChapterBodyUnavailable() when reading?.isLocalBook == true =>
        '本章没有可显示的正文。可重试、从目录选择其他章节，或返回书架。',
      ChapterBodyUnavailable() => '本章未找到可读正文。请检查网络和书源后重试，或阅读已缓存的章节。',
      _ => login?.userFriendlyMessage ?? '暂时无法加载，请重试或返回书架。',
    };
    final chapters = provider.chapters;
    Future<void> retry() async {
      if (provider.currentChapter == null) {
        await _openBook();
      } else {
        await provider.refreshCurrentChapter(pageSize: _pageSize);
      }
    }

    return Positioned.fill(
      child: Container(
        color: ReaderChromePalette.fromConfig(
          provider.readConfig,
        ).backgroundColor,
        child: ReaderErrorRecoveryView(
          config: provider.readConfig,
          title: title,
          message: message,
          expanded: _showReaderRecoveryOptions,
          onRetry: retry,
          onChangeSource:
              reading != null &&
                  !reading.isLocalBook &&
                  provider.currentBook != null
              ? () => _recoverWithAnotherSource(provider)
              : null,
          onRefetchOnline:
              failure is ChapterBodyUnavailable &&
                  reading?.canRefetchCurrentChapterOnline == true
              ? () => provider.refetchCurrentChapterOnline(pageSize: _pageSize)
              : null,
          onLogin: login == null
              ? null
              : () => _handleManualSourceLogin(provider),
          offline: failure is ReaderConnectionFailure,
          missingBody: failure is ChapterBodyUnavailable,
          onReimport: isMissingFile
              ? () => context.push(AppRouter.import)
              : null,
          cachedChapterLabel: offlineIndex == null
              ? null
              : '离线读第 ${offlineIndex + 1} 章',
          onPreviousReadable: offlineIndex == null
              ? null
              : () => provider.jumpToChapter(
                  offlineIndex,
                  pageSize: _pageSize,
                  cacheOnly: true,
                ),
          onChapterList: chapters.isEmpty || isMissingFile
              ? null
              : provider.toggleChapterList,
          onBack: _leaveReader,
          onToggleExpanded: () {
            setState(() {
              _showReaderRecoveryOptions = !_showReaderRecoveryOptions;
            });
          },
          onClearCacheAndRetry:
              failure != null || login != null || reading?.isLocalBook != false
              ? null
              : () async {
                  // Never delete downloaded files in error recovery.
                  _imageDecodeFutures.clear();
                  await retry();
                },
          onRestart: () {
            AppRestart.restart(reason: 'reader_error_restart');
          },
        ),
      ),
    );
  }

  Future<void> _recoverWithAnotherSource(ReadBookProvider provider) async {
    final book = provider.currentBook!;
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    await showReaderSourceRecoverySheet(
      context: context,
      backgroundColor: palette.backgroundColor,
      onSourceChanged: (replacement) async {
        if (mounted) unawaited(_ensureReaderBookSource(replacement));
      },
      builder: (sheet, onSourceChanged) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: FractionallySizedBox(
          heightFactor: .9,
          child: ReaderPanelTheme(
            palette: palette,
            child: ChangeSourcePanel.forReader(
              book: book,
              reader: provider,
              compact: true,
              onSourceChanged: onSourceChanged,
            ),
          ),
        ),
      ),
    );
  }

  void _leaveReader() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      context.go(AppRouter.bookshelf);
    }
  }

  /// 构建漫画阅读区域
  Widget _buildMangaReadingArea(
    ReadBookProvider provider, {
    BoxFit imageFit = BoxFit.fitWidth,
  }) {
    final imageRequests = provider.mangaImageRequests;

    if (imageRequests.isEmpty) {
      return GestureDetector(
        onTapUp: _handleTap,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '暂无图片内容',
                    style: TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '可尝试重新加载或返回书架',
                    style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () {
                          _openBook();
                        },
                        child: const Text('重试加载'),
                      ),
                      OutlinedButton(
                        onPressed: _leaveReader,
                        child: const Text('返回'),
                      ),
                      FilledButton(
                        onPressed: () {
                          AppRestart.restart(reason: 'reader_empty_manga');
                        },
                        child: const Text('重启应用'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    AppLogger.instance.debug(
      '[ReaderPage] 检测到漫画内容，共 ${imageRequests.length} 张图片',
    );

    return GestureDetector(
      onTapUp: _handleTap,
      child: SafeArea(
        child: Stack(
          children: [
            // 漫画图片垂直滚动列表
            Positioned.fill(
              child: ListView.builder(
                key: ValueKey<int>(provider.currentChapterIndex),
                itemCount: imageRequests.length,
                itemBuilder: (context, index) {
                  final imageRequest = imageRequests[index];
                  final placeholderHeight = _adaptiveReaderPlaceholderHeight(
                    context: context,
                    ratio: 0.82,
                    minHeight: 180,
                    maxHeight: 320,
                  );
                  final errorHeight = _adaptiveReaderPlaceholderHeight(
                    context: context,
                    ratio: 0.58,
                    minHeight: 140,
                    maxHeight: 220,
                  );
                  return _buildMangaImage(
                    request: imageRequest,
                    index: index,
                    total: imageRequests.length,
                    placeholderHeight: placeholderHeight,
                    errorHeight: errorHeight,
                    imageFit: imageFit,
                  );
                },
              ),
            ),

            // 漫画进度指示器
            if (!provider.showMenu)
              Positioned(
                bottom: MediaQuery.of(context).padding.bottom + 8,
                left: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '第 ${provider.currentChapterIndex + 1} 章 · ${imageRequests.length} 张图片',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMangaSingleImageArea(ReadBookProvider provider) {
    final imageRequests = provider.mangaImageRequests;
    if (imageRequests.isEmpty) {
      return _buildMangaReadingArea(provider, imageFit: BoxFit.contain);
    }

    final scope =
        '${provider.currentBook?.bookUrl ?? ''}|${provider.currentChapterIndex}';
    final currentIndex = _singleImageScope == scope
        ? _singleImageIndex.clamp(0, imageRequests.length - 1).toInt()
        : 0;
    return GestureDetector(
      onTapUp: _handleMangaContentTap,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: ReaderSingleImagePager(
                key: ValueKey<String>('manga-single-$scope'),
                itemCount: imageRequests.length,
                initialPage: currentIndex,
                onPageChanged: (index) {
                  if (!mounted) return;
                  setState(() {
                    _singleImageScope = scope;
                    _singleImageIndex = index;
                  });
                },
                itemBuilder: (context, index) {
                  final placeholderHeight =
                      MediaQuery.sizeOf(context).height * 0.62;
                  final errorHeight = _adaptiveReaderPlaceholderHeight(
                    context: context,
                    ratio: 0.4,
                    minHeight: 120,
                    maxHeight: 200,
                  );
                  return Center(
                    child: _buildMangaImage(
                      request: imageRequests[index],
                      index: index,
                      total: imageRequests.length,
                      placeholderHeight: placeholderHeight,
                      errorHeight: errorHeight,
                      imageFit: BoxFit.contain,
                    ),
                  );
                },
              ),
            ),
            if (!provider.showMenu)
              Positioned(
                bottom: MediaQuery.of(context).padding.bottom + 8,
                left: 16,
                right: 16,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        '图片 ${currentIndex + 1}/${imageRequests.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMangaTextReadingArea(ReadBookProvider provider) {
    final segments = MangaImageParser.parseContentSegments(
      provider.currentChapterContent,
    );
    if (segments.isEmpty) {
      return _buildMangaReadingArea(provider, imageFit: BoxFit.fitWidth);
    }

    final imageIndexBySegment = <int, int>{};
    var imageCount = 0;
    for (var index = 0; index < segments.length; index++) {
      if (segments[index].imageRequest != null) {
        imageIndexBySegment[index] = imageCount++;
      }
    }
    final config = provider.readConfig;
    final textStyle = config.textStyle.copyWith(
      color: config.textColor,
      height: config.lineSpacing,
      letterSpacing: config.letterSpacing,
    );

    return GestureDetector(
      onTapUp: _handleMangaContentTap,
      child: SafeArea(
        child: ListView.builder(
          key: ValueKey<String>(
            'manga-text-${provider.currentBook?.bookUrl ?? ''}-${provider.currentChapterIndex}',
          ),
          padding: config.pageMargin,
          itemCount: segments.length,
          itemBuilder: (context, index) {
            final segment = segments[index];
            final text = segment.text;
            if (text != null) {
              return Padding(
                padding: EdgeInsets.symmetric(
                  vertical: (config.paragraphSpacing / 2)
                      .clamp(0.0, 20.0)
                      .toDouble(),
                ),
                child: Text(
                  text,
                  style: textStyle,
                  textAlign: config.textAlign,
                ),
              );
            }

            final request = segment.imageRequest;
            if (request == null) return const SizedBox.shrink();
            final imageIndex = imageIndexBySegment[index] ?? 0;
            return _buildMangaImage(
              request: request,
              index: imageIndex,
              total: imageCount,
              placeholderHeight: _adaptiveReaderPlaceholderHeight(
                context: context,
                ratio: 0.82,
                minHeight: 180,
                maxHeight: 320,
              ),
              errorHeight: _adaptiveReaderPlaceholderHeight(
                context: context,
                ratio: 0.58,
                minHeight: 140,
                maxHeight: 220,
              ),
              imageFit: BoxFit.fitWidth,
            );
          },
        ),
      ),
    );
  }

  void _handleMangaContentTap(TapUpDetails details) {
    final provider = _provider;
    if (provider == null) return;
    if (provider.showMenu || provider.showChapterList) {
      provider.hideAllMenus();
      return;
    }

    final width = MediaQuery.sizeOf(context).width;
    final x = details.localPosition.dx;
    if (x >= width / 3 && x < width * 2 / 3) {
      provider.toggleMenu();
    }
  }

  Widget _buildMangaImage({
    required MangaImageRequest request,
    required int index,
    required int total,
    required double placeholderHeight,
    required double errorHeight,
    BoxFit imageFit = BoxFit.fitWidth,
  }) {
    final url = request.imageUrl;
    if (PdfPageImageService.isPdfPageUri(url)) {
      return FutureBuilder<File>(
        future: PdfPageImageService().renderPageToFile(url),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return _buildImagePlaceholder(placeholderHeight);
          }
          final file = snapshot.data;
          if (snapshot.hasError || file == null) {
            return _buildImageError(index, total, errorHeight);
          }
          return Image.file(file, fit: BoxFit.fitWidth);
        },
      );
    }

    if (url.startsWith('file://') || url.startsWith('/')) {
      final file = url.startsWith('file://')
          ? File.fromUri(Uri.parse(url))
          : File(url);
      return Image.file(
        file,
        fit: imageFit,
        errorBuilder: (context, error, stackTrace) =>
            _buildImageError(index, total, errorHeight),
      );
    }

    final source = _readerBookSource;
    final provider = _provider;
    final book = provider?.currentBook;
    final chapter = provider?.currentChapter;
    final imageDecode = source?.ruleContent?.imageDecode;
    if (source != null &&
        imageDecode != null &&
        imageDecode.trim().isNotEmpty &&
        book != null &&
        chapter != null) {
      final baseUrl = chapter.baseUrl.isNotEmpty
          ? chapter.baseUrl
          : chapter.url;
      final imageUrl = _resolveMangaImageUrl(url, baseUrl);
      final scope = (
        sourceUrl: source.bookSourceUrl,
        imageDecode: imageDecode,
        bookUrl: book.bookUrl,
        chapterIndex: chapter.index,
        chapterUrl: chapter.url,
        baseUrl: baseUrl,
      );
      if (_imageDecodeScope != scope) {
        _imageDecodeScope = scope;
        _cancelPendingImageFetches('Reader chapter or source changed');
        _imageDecodeFutures.clear();
      }

      // rawSrc includes the per-image request options, including headers.
      final cacheKey = (scope, request.rawSrc, imageUrl);
      return ReaderDecodedImage(
        requestKey: cacheKey,
        cache: _imageDecodeFutures,
        load: () => _downloadAndDecodeMangaImage(
          source: source,
          book: book,
          chapter: chapter,
          request: request,
          imageUrl: imageUrl,
        ),
        placeholderBuilder: (_) => _buildImagePlaceholder(placeholderHeight),
        errorBuilder: (retry) =>
            _buildImageError(index, total, errorHeight, onRetry: retry),
        fit: imageFit,
      );
    }

    return CachedNetworkImage(
      imageUrl: url,
      httpHeaders: request.httpHeaders,
      fit: imageFit,
      placeholder: (context, url) => _buildImagePlaceholder(placeholderHeight),
      errorWidget: (context, url, error) =>
          _buildImageError(index, total, errorHeight),
    );
  }

  Future<Uint8List> _downloadAndDecodeMangaImage({
    required BookSource source,
    required Book book,
    required BookChapter chapter,
    required MangaImageRequest request,
    required String imageUrl,
  }) async {
    final cancelToken = CancelToken();
    _imageFetchCancelTokens.add(cancelToken);
    try {
      final bytes = await context.read<BookSourceService>().downloadImageBytes(
        source,
        book,
        imageUrl,
        extraHeaders: request.httpHeaders,
        cancelToken: cancelToken,
      );
      return await _ruleHookExecutor.executeImageDecodeBytes(
        source: source,
        imageBytes: bytes,
        imageUrl: imageUrl,
        book: book,
        chapter: chapter,
        baseUrl: chapter.baseUrl.isNotEmpty ? chapter.baseUrl : chapter.url,
      );
    } finally {
      _imageFetchCancelTokens.remove(cancelToken);
    }
  }

  String _resolveMangaImageUrl(String imageUrl, String baseUrl) {
    final parsed = Uri.tryParse(imageUrl);
    if (parsed == null || parsed.hasScheme) return imageUrl;
    final base = Uri.tryParse(baseUrl);
    if (base == null || !base.hasScheme) return imageUrl;
    return base.resolveUri(parsed).toString();
  }

  Widget _buildImagePlaceholder(double height) {
    return Container(
      height: height,
      color: Colors.grey[200],
      child: const Center(child: CircularProgressIndicator()),
    );
  }

  Widget _buildImageError(
    int index,
    int total,
    double height, {
    VoidCallback? onRetry,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: BoxConstraints(minHeight: height),
      color: colors.surface,
      alignment: Alignment.center,
      child: SingleChildScrollView(
        primary: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '图片加载失败 · ${index + 1}/$total',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurface),
              ),
              if (onRetry != null)
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('重新加载图片'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _shouldShowBottomBar(ReadBookProvider provider) {
    final config = provider.readConfig;
    return config.showProgress || config.showBattery || config.showTime;
  }

  String _buildFooterMetaText(ReadBookProvider provider) {
    final config = provider.readConfig;
    final parts = <String>[
      if (config.showBattery && _batteryLevel != null) '$_batteryLevel%',
      if (config.showTime) _clockText,
    ];
    return parts.join('  ');
  }

  Widget _buildTopStatusBar(ReadBookProvider provider) {
    final config = provider.readConfig;
    final palette = ReaderChromePalette.fromConfig(config);
    if (!config.showTopTitle) {
      return const SizedBox.shrink();
    }

    final chapter = provider.currentChapter;
    if (chapter == null) return const SizedBox.shrink();
    final page = provider.currentPage;
    final chapterTitle =
        page != null &&
            page.chapterIndex == chapter.index &&
            page.title.trim().isNotEmpty
        ? page.title
        : chapter.getDisplayTitle();
    final titleStyle = TextStyle(
      color: palette.secondaryTextColor,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.12,
      height: 1.0,
    );

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: IgnorePointer(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 60),
            child: SizedBox(
              height:
                  _topStatusBarHeight +
                  MediaQuery.textScalerOf(context).scale(11) -
                  11,
              child: Center(
                child: Text(
                  chapterTitle.replaceAll(RegExp(r'[\r\n]+'), ' ').trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: titleStyle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _performSearch(String query) async {
    if (_provider == null) return;
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) {
      _provider!.highlightSearchResult(null);
      if (!mounted) return;
      setState(() {
        _showSearchResultDrawer = false;
        _searchResults.clear();
        _currentResultIndex = -1;
      });
      return;
    }
    final results = await _provider!.search(trimmedQuery);
    if (!mounted) return;
    setState(() {
      _showSearchResultDrawer = false;
      _searchResults = results;
      _currentResultIndex = -1;
    });
    _provider!.highlightSearchResult(null);
  }

  void _closeSearchPanel() {
    _provider?.highlightSearchResult(null);
    setState(() {
      _showSearchPanel = false;
      _showSearchResultDrawer = false;
      _searchController.clear();
      _searchResults.clear();
      _currentResultIndex = -1;
    });
  }

  void _jumpToSearchResult(int index) {
    if (_provider == null || _searchResults.isEmpty) return;
    final normalizedIndex = index.clamp(0, _searchResults.length - 1).toInt();
    final result = _searchResults[normalizedIndex];
    setState(() {
      _currentResultIndex = normalizedIndex;
    });
    unawaited(_provider!.jumpToSearchResult(result, pageSize: _pageSize));
  }

  void _jumpToPreviousSearchResult() {
    if (_searchResults.isEmpty) return;
    if (_currentResultIndex < 0) {
      _jumpToSearchResult(_searchResults.length - 1);
      return;
    }
    _jumpToSearchResult(
      (_currentResultIndex - 1 + _searchResults.length) % _searchResults.length,
    );
  }

  void _jumpToNextSearchResult() {
    if (_searchResults.isEmpty) return;
    if (_currentResultIndex < 0) {
      _jumpToSearchResult(0);
      return;
    }
    _jumpToSearchResult((_currentResultIndex + 1) % _searchResults.length);
  }

  void _clearReaderSelection(ReadBookProvider provider) {
    provider.clearSelection();
  }

  void _searchSelectedText(ReadBookProvider provider, String text) {
    final keyword = text.trim();
    if (keyword.isEmpty) return;
    _clearReaderSelection(provider);
    provider.highlightSearchResult(null);
    setState(() {
      _showSearchPanel = true;
      _showSearchResultDrawer = false;
      _searchController.text = keyword;
      _searchResults.clear();
      _currentResultIndex = -1;
    });
    unawaited(_performSearch(keyword));
  }

  Future<void> _searchSelectedTextInBook(
    ReadBookProvider provider,
    String text,
  ) async {
    final book = provider.currentBook;
    final keyword = text.trim();
    if (book == null || keyword.isEmpty) return;
    final result = await context.push<SearchContentResult>(
      AppRouter.searchContent,
      extra: {'book': book.toJson(), 'keyword': keyword, 'reader': provider},
    );
    if (!mounted ||
        result == null ||
        result.bookUrl != provider.currentBook?.bookUrl) {
      return;
    }
    _clearReaderSelection(provider);
    await provider.jumpToSearchResult(
      model_search.SearchResult(
        chapterIndex: result.chapterIndex,
        chapterTitle: result.chapterTitle,
        charIndexInChapter: result.position,
        keyword: result.keyword,
        snippet: result.context,
      ),
      pageSize: _pageSize,
    );
  }

  void _toggleSearchResultDrawer([bool? force]) {
    final nextValue = force ?? !_showSearchResultDrawer;
    setState(() {
      _showSearchResultDrawer = nextValue && _searchResults.isNotEmpty;
    });
  }

  void _jumpToSearchResultFromDrawer(int index) {
    _toggleSearchResultDrawer(false);
    _jumpToSearchResult(index);
  }

  void _showReaderSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<int> _visibleSearchPreviewIndexes() {
    const maxPreviewCount = 4;
    if (_searchResults.isEmpty) {
      return const [];
    }
    if (_searchResults.length <= maxPreviewCount) {
      return List<int>.generate(_searchResults.length, (index) => index);
    }
    if (_currentResultIndex < 0) {
      return List<int>.generate(maxPreviewCount, (index) => index);
    }
    final start = (_currentResultIndex - 1).clamp(
      0,
      _searchResults.length - maxPreviewCount,
    );
    return List<int>.generate(maxPreviewCount, (offset) => start + offset);
  }

  List<InlineSpan> _buildHighlightedSpans({
    required String text,
    required String keyword,
    required TextStyle baseStyle,
    required TextStyle highlightStyle,
  }) {
    final normalizedText = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final normalizedKeyword = keyword.trim();
    if (normalizedText.isEmpty || normalizedKeyword.isEmpty) {
      return [TextSpan(text: normalizedText, style: baseStyle)];
    }

    final lowerText = normalizedText.toLowerCase();
    final lowerKeyword = normalizedKeyword.toLowerCase();
    final spans = <InlineSpan>[];
    var searchStart = 0;

    while (searchStart < normalizedText.length) {
      final matchIndex = lowerText.indexOf(lowerKeyword, searchStart);
      if (matchIndex < 0) {
        spans.add(
          TextSpan(
            text: normalizedText.substring(searchStart),
            style: baseStyle,
          ),
        );
        break;
      }
      if (matchIndex > searchStart) {
        spans.add(
          TextSpan(
            text: normalizedText.substring(searchStart, matchIndex),
            style: baseStyle,
          ),
        );
      }
      spans.add(
        TextSpan(
          text: normalizedText.substring(
            matchIndex,
            matchIndex + normalizedKeyword.length,
          ),
          style: highlightStyle,
        ),
      );
      searchStart = matchIndex + normalizedKeyword.length;
    }

    return spans;
  }

  Widget _buildSearchPreviewItem({
    required int index,
    required model_search.SearchResult result,
    required ReaderChromePalette palette,
    VoidCallback? onTap,
  }) {
    final isActive = index == _currentResultIndex;
    final titleStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: isActive ? palette.onAccentSoftColor : palette.secondaryTextColor,
    );
    final snippetStyle = TextStyle(
      fontSize: 13.5,
      height: 1.45,
      color: isActive ? palette.onAccentSoftColor : palette.textColor,
    );
    final highlightStyle = snippetStyle.copyWith(
      fontWeight: FontWeight.w700,
      color: isActive ? palette.onAccentSoftColor : palette.accentColor,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap ?? () => _jumpToSearchResult(index),
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isActive ? palette.accentSoftColor : palette.mutedFillColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.borderColor),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isActive
                      ? palette.textColor.withValues(
                          alpha: palette.isDark ? 0.18 : 0.12,
                        )
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isActive
                        ? palette.onAccentSoftColor
                        : palette.secondaryTextColor,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      result.chapterTitle.isEmpty
                          ? '当前章节'
                          : result.chapterTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children: _buildHighlightedSpans(
                          text: result.snippet,
                          keyword: result.keyword,
                          baseStyle: snippetStyle,
                          highlightStyle: highlightStyle,
                        ),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayIconButton({
    required IconData icon,
    required VoidCallback? onPressed,
    required ReaderChromePalette palette,
    required String tooltip,
    bool isEmphasized = false,
  }) {
    final isEnabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        label: tooltip,
        button: true,
        enabled: isEnabled,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(14),
            child: Ink(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isEnabled
                    ? (isEmphasized
                          ? palette.accentSoftColor
                          : palette.mutedFillColor)
                    : palette.mutedFillColor.withValues(
                        alpha: palette.isDark ? 0.5 : 0.72,
                      ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.borderColor),
              ),
              child: Icon(
                icon,
                size: 20,
                color: !isEnabled
                    ? palette.secondaryTextColor.withValues(alpha: 0.46)
                    : isEmphasized
                    ? palette.onAccentSoftColor
                    : palette.textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    required ReaderChromePalette palette,
  }) {
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
            decoration: BoxDecoration(
              color: palette.mutedFillColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: palette.borderColor),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth < 125 ||
                    MediaQuery.textScalerOf(context).scale(14) > 15;
                if (compact) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 18, color: palette.textColor),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.textColor,
                        ),
                      ),
                    ],
                  );
                }

                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 18, color: palette.textColor),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.textColor,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayMiniButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    required ReaderChromePalette palette,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
          decoration: BoxDecoration(
            color: palette.accentSoftColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: palette.onAccentSoftColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: palette.onAccentSoftColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchResultsDrawer() {
    final config = _provider?.readConfig;
    final palette = ReaderChromePalette.fromConfig(
      config ?? ReadConfig.defaultConfig,
    );
    final currentLabel = _currentResultIndex >= 0
        ? '当前 ${_currentResultIndex + 1}/${_searchResults.length}'
        : '共 ${_searchResults.length} 条';
    final maxHeight = MediaQuery.of(context).size.height * 0.54;

    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => _toggleSearchResultDrawer(false),
              behavior: HitTestBehavior.translucent,
              child: Container(
                color: Colors.black.withValues(
                  alpha: palette.isDark ? 0.18 : 0.08,
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: _buildReaderOverlayCard(
                    palette: palette,
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: maxHeight),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 34,
                              height: 4,
                              decoration: BoxDecoration(
                                color: palette.secondaryTextColor.withValues(
                                  alpha: 0.38,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '搜索结果',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textColor,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.accentSoftColor,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  currentLabel,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.onAccentSoftColor,
                                  ),
                                ),
                              ),
                              _buildOverlayIconButton(
                                icon: Icons.expand_more_rounded,
                                onPressed: () =>
                                    _toggleSearchResultDrawer(false),
                                palette: palette,
                                tooltip: '收起结果列表',
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '点击任一结果可直接跳转并高亮当前命中位置',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: palette.secondaryTextColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Flexible(
                            child: ListView.separated(
                              shrinkWrap: true,
                              physics: const BouncingScrollPhysics(),
                              itemCount: _searchResults.length,
                              separatorBuilder: (context, index) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                return _buildSearchPreviewItem(
                                  index: index,
                                  result: _searchResults[index],
                                  palette: palette,
                                  onTap: () =>
                                      _jumpToSearchResultFromDrawer(index),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReaderOverlayCard({
    required Widget child,
    required ReaderChromePalette palette,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: palette.surfaceColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: palette.borderColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.24 : 0.1,
              ),
              blurRadius: 26,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: child,
      ),
    );
  }

  Widget _buildSearchPanel() {
    final config = _provider?.readConfig;
    final palette = ReaderChromePalette.fromConfig(
      config ?? ReadConfig.defaultConfig,
    );
    final hasResults = _searchResults.isNotEmpty;
    final hasQuery = _searchController.text.trim().isNotEmpty;
    final previewIndexes = _visibleSearchPreviewIndexes();
    final currentResult =
        hasResults &&
            _currentResultIndex >= 0 &&
            _currentResultIndex < _searchResults.length
        ? _searchResults[_currentResultIndex]
        : null;
    final statusText = currentResult != null
        ? currentResult.snippet.replaceAll('\n', ' ').trim()
        : hasQuery
        ? (hasResults
              ? '已找到 ${_searchResults.length} 处命中，使用右侧按钮逐条定位'
              : '当前章节未找到匹配内容')
        : '输入关键词后回车检索当前章节内容';
    final resultBadgeText = hasResults
        ? (_currentResultIndex >= 0
              ? '${_currentResultIndex + 1}/${_searchResults.length}'
              : '共 ${_searchResults.length} 条')
        : (hasQuery ? '无结果' : '搜索');

    return Positioned(
      top: 8,
      bottom: 8,
      left: 12,
      right: 12,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              child: _buildReaderOverlayCard(
                palette: palette,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _buildOverlayIconButton(
                          icon: Icons.arrow_back_rounded,
                          onPressed: _closeSearchPanel,
                          palette: palette,
                          tooltip: '关闭搜索',
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 46),
                            decoration: BoxDecoration(
                              color: palette.mutedFillColor,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: palette.borderColor),
                            ),
                            child: Row(
                              children: [
                                const SizedBox(width: 12),
                                Icon(
                                  Icons.search_rounded,
                                  size: 18,
                                  color: palette.secondaryTextColor,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _searchController,
                                    autofocus: true,
                                    textInputAction: TextInputAction.search,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: palette.textColor,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: '搜索当前章节内容',
                                      hintStyle: TextStyle(
                                        color: palette.secondaryTextColor,
                                      ),
                                      border: InputBorder.none,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                    onSubmitted: _performSearch,
                                  ),
                                ),
                                if (_searchController.text.trim().isNotEmpty)
                                  _buildOverlayIconButton(
                                    icon: Icons.close_rounded,
                                    onPressed: () {
                                      _provider?.highlightSearchResult(null);
                                      setState(() {
                                        _showSearchResultDrawer = false;
                                        _searchController.clear();
                                        _searchResults.clear();
                                        _currentResultIndex = -1;
                                      });
                                    },
                                    palette: palette,
                                    tooltip: '清空关键词',
                                  ),
                                const SizedBox(width: 6),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        resultBadgeText,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final compact =
                            constraints.maxWidth < 360 ||
                            MediaQuery.textScalerOf(context).scale(13) > 15;
                        final actionButtons = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildOverlayIconButton(
                              icon: Icons.keyboard_arrow_up_rounded,
                              onPressed: hasResults
                                  ? _jumpToPreviousSearchResult
                                  : null,
                              palette: palette,
                              tooltip: '上一个结果',
                              isEmphasized: hasResults,
                            ),
                            const SizedBox(width: 8),
                            _buildOverlayIconButton(
                              icon: Icons.keyboard_arrow_down_rounded,
                              onPressed: hasResults
                                  ? _jumpToNextSearchResult
                                  : null,
                              palette: palette,
                              tooltip: '下一个结果',
                              isEmphasized: hasResults,
                            ),
                          ],
                        );

                        if (compact) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                statusText,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.45,
                                  color: palette.secondaryTextColor,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: actionButtons,
                              ),
                            ],
                          );
                        }

                        return Row(
                          children: [
                            Expanded(
                              child: Text(
                                statusText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.45,
                                  color: palette.secondaryTextColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            actionButtons,
                          ],
                        );
                      },
                    ),
                    if (hasResults) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                        decoration: BoxDecoration(
                          color: palette.mutedFillColor.withValues(
                            alpha: palette.isDark ? 0.82 : 0.92,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: palette.borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final compact =
                                      constraints.maxWidth < 320 ||
                                      MediaQuery.textScalerOf(
                                            context,
                                          ).scale(12) >
                                          14;
                                  final trailing = Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '当前章节',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: palette.secondaryTextColor,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _buildOverlayMiniButton(
                                        icon: _showSearchResultDrawer
                                            ? Icons.keyboard_arrow_down_rounded
                                            : Icons.unfold_more_rounded,
                                        label: _showSearchResultDrawer
                                            ? '收起列表'
                                            : (_searchResults.length >
                                                      previewIndexes.length
                                                  ? '更多结果'
                                                  : '结果列表'),
                                        onPressed: () =>
                                            _toggleSearchResultDrawer(),
                                        palette: palette,
                                      ),
                                    ],
                                  );

                                  if (compact) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '命中预览',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: palette.textColor,
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        trailing,
                                      ],
                                    );
                                  }

                                  return Row(
                                    children: [
                                      Text(
                                        '命中预览',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: palette.textColor,
                                          letterSpacing: 0.2,
                                        ),
                                      ),
                                      const Spacer(),
                                      trailing,
                                    ],
                                  );
                                },
                              ),
                            ),
                            for (
                              int itemIndex = 0;
                              itemIndex < previewIndexes.length;
                              itemIndex++
                            ) ...[
                              _buildSearchPreviewItem(
                                index: previewIndexes[itemIndex],
                                result:
                                    _searchResults[previewIndexes[itemIndex]],
                                palette: palette,
                              ),
                              if (itemIndex != previewIndexes.length - 1)
                                const SizedBox(height: 8),
                            ],
                            if (_searchResults.length > previewIndexes.length)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
                                child: Text(
                                  '还有 ${_searchResults.length - previewIndexes.length} 条结果，可继续上下切换',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: palette.secondaryTextColor,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContextMenu(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    final selectedText = provider.getSelectedText();
    final previewText = selectedText.replaceAll(RegExp(r'\s+'), ' ').trim();

    return Positioned(
      top: 12,
      bottom: 12,
      left: 12,
      right: 12,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              child: _buildReaderOverlayCard(
                palette: palette,
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: palette.accentSoftColor,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.format_quote_rounded,
                            size: 18,
                            color: palette.onAccentSoftColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selectedText.isEmpty
                                    ? '已选文本'
                                    : '已选 ${selectedText.length} 字',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.3,
                                  color: palette.secondaryTextColor,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '可复制、搜索或添加为书签',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.35,
                                  color: palette.secondaryTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildOverlayIconButton(
                          icon: Icons.close_rounded,
                          onPressed: () => _clearReaderSelection(provider),
                          palette: palette,
                          tooltip: '关闭菜单',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: palette.mutedFillColor,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.borderColor),
                      ),
                      child: Text(
                        previewText,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: palette.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final scale =
                            MediaQuery.textScalerOf(context).scale(14) / 14;
                        final columns =
                            constraints.maxWidth < 200 || scale > 1.5 ? 1 : 2;
                        final spacing = 10.0;
                        final actionWidth =
                            (constraints.maxWidth - (columns - 1) * spacing) /
                            columns;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: 10,
                          children: [
                            SizedBox(
                              width: actionWidth,
                              child: _buildOverlayActionButton(
                                icon: Icons.copy_rounded,
                                label: '复制',
                                onPressed: () {
                                  if (selectedText.isNotEmpty) {
                                    Clipboard.setData(
                                      ClipboardData(text: selectedText),
                                    );
                                    _showReaderSnackBar('已复制到剪贴板');
                                  }
                                  _clearReaderSelection(provider);
                                },
                                palette: palette,
                              ),
                            ),
                            SizedBox(
                              width: actionWidth,
                              child: _buildOverlayActionButton(
                                icon: Icons.search_rounded,
                                label: '搜索本章',
                                onPressed: () =>
                                    _searchSelectedText(provider, selectedText),
                                palette: palette,
                              ),
                            ),
                            SizedBox(
                              width: actionWidth,
                              child: _buildOverlayActionButton(
                                icon: Icons.manage_search_rounded,
                                label: '搜索全书',
                                onPressed: () => _searchSelectedTextInBook(
                                  provider,
                                  selectedText,
                                ),
                                palette: palette,
                              ),
                            ),
                            SizedBox(
                              width: actionWidth,
                              child: _buildOverlayActionButton(
                                icon: Icons.bookmark_add_outlined,
                                label: '加书签',
                                onPressed: () async {
                                  await provider.addBookmark(
                                    content: selectedText,
                                  );
                                  if (!mounted) return;
                                  _showReaderSnackBar('书签已添加');
                                  _clearReaderSelection(provider);
                                },
                                palette: palette,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 构建元数据修复覆盖层
  Widget _buildMetadataFixingOverlay(ReadBookProvider provider) {
    final book = provider.currentBook;
    final message = provider.metadataFixMessage;
    final isError = message != null && message.startsWith('修复失败');
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);

    return Container(
      color: palette.scrimColor,
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(32.0),
          padding: const EdgeInsets.all(24.0),
          decoration: BoxDecoration(
            color: palette.surfaceColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isError) ...[
                // 正在修复状态
                CircularProgressIndicator(color: palette.accentColor),
                const SizedBox(height: 24),
                Text(
                  message ?? '正在修复目录链接...',
                  style: TextStyle(fontSize: 16, color: palette.textColor),
                  textAlign: TextAlign.center,
                ),
              ] else ...[
                // 修复失败状态
                Icon(Icons.error_outline, color: palette.accentColor, size: 56),
                const SizedBox(height: 16),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 16,
                    color: palette.textColor,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (book != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    '书名: ${book.name}',
                    style: TextStyle(
                      fontSize: 14,
                      color: palette.secondaryTextColor,
                    ),
                  ),
                  Text(
                    '书源: ${book.originName}',
                    style: TextStyle(
                      fontSize: 14,
                      color: palette.secondaryTextColor,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () {
                        // 返回上一页
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else if (context.canPop()) {
                          context.pop();
                        }
                      },
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('返回'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.mutedFillColor,
                        foregroundColor: palette.textColor,
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () {
                        // 重新打开书籍以触发修复
                        if (book != null) {
                          _openBook();
                        }
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.accentColor,
                        foregroundColor: palette.onAccentColor,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

typedef _ImageDecodeScope = ({
  String sourceUrl,
  String imageDecode,
  String bookUrl,
  int chapterIndex,
  String chapterUrl,
  String baseUrl,
});

Future<void> showReaderSourceRecoverySheet({
  required BuildContext context,
  required Color backgroundColor,
  required Future<void> Function(Book) onSourceChanged,
  required Widget Function(BuildContext, Future<void> Function(Book)) builder,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: backgroundColor,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) {
      final route = ModalRoute.of(sheet)!;
      return builder(sheet, (replacement) async {
        await onSourceChanged(replacement);
        if (route.isCurrent) route.navigator!.pop();
      });
    },
  );
}

/// Theme-aware, scrollable recovery content used by the reader error overlay.
///
/// Kept as a standalone widget so compact-height and accessibility behavior can
/// be verified without initializing the complete reader service graph.
class ReaderErrorRecoveryView extends StatelessWidget {
  const ReaderErrorRecoveryView({
    super.key,
    required this.config,
    this.title = '加载失败',
    this.onLogin,
    this.onPreviousReadable,
    this.cachedChapterLabel,
    this.offline = false,
    this.missingBody = false,
    this.onReimport,
    this.onChangeSource,
    this.onChapterList,
    required this.message,
    required this.expanded,
    required this.onRetry,
    this.onRefetchOnline,
    required this.onBack,
    required this.onToggleExpanded,
    required this.onClearCacheAndRetry,
    required this.onRestart,
  });

  final ReadConfig config;
  final String title;
  final Future<void> Function()? onLogin;
  final Future<void> Function()? onPreviousReadable;
  final String? cachedChapterLabel;
  final bool offline;
  final bool missingBody;
  final VoidCallback? onReimport;
  final VoidCallback? onChangeSource;
  final VoidCallback? onChapterList;
  final String message;
  final bool expanded;
  final Future<void> Function() onRetry;
  final Future<void> Function()? onRefetchOnline;
  final VoidCallback onBack;
  final VoidCallback onToggleExpanded;
  final Future<void> Function()? onClearCacheAndRetry;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final palette = ReaderChromePalette.fromConfig(config);
    final actions = <String, (String, VoidCallback)>{
      if (onLogin != null) 'login': ('登录书源', onLogin!),
      if (onReimport != null) 'reimport': ('重新导入文件', onReimport!),
      if (onPreviousReadable != null)
        'cached': (cachedChapterLabel ?? '上一可读章', onPreviousReadable!),
      if (onChangeSource != null) 'source': ('换源阅读', onChangeSource!),
      'retry': ('重试', onRetry),
      if (onRefetchOnline != null) 'online': ('联网重取本章', onRefetchOnline!),
      if (onChapterList != null) 'toc': ('目录', onChapterList!),
      'back': ('返回', onBack),
    };
    final primary = onLogin != null
        ? 'login'
        : onReimport != null
        ? 'reimport'
        : offline
        ? (onPreviousReadable != null ? 'cached' : 'retry')
        : missingBody && onChangeSource != null
        ? 'source'
        : 'retry';
    final main = actions.remove(primary)!;
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth = constraints.maxWidth.clamp(0.0, 520.0);
          final contentMinHeight = (constraints.maxHeight - 32).clamp(
            0.0,
            double.infinity,
          );
          return Center(
            child: SizedBox(
              width: contentWidth,
              height: constraints.maxHeight,
              child: SingleChildScrollView(
                key: const ValueKey('reader-error-recovery-scroll'),
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: contentMinHeight),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: palette.accentColor,
                          size: 40,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          title,
                          style: TextStyle(
                            color: palette.textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          message,
                          style: TextStyle(
                            color: palette.textColor,
                            fontSize: 14,
                            height: 1.3,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            CupertinoButton.filled(
                              key: ValueKey('reader-error-$primary'),
                              minimumSize: const Size(88, 48),
                              color: palette.accentColor,
                              foregroundColor: palette.onAccentColor,
                              onPressed: main.$2,
                              child: Text(main.$1),
                            ),
                            for (final entry in actions.entries)
                              CupertinoButton.tinted(
                                key: ValueKey('reader-error-${entry.key}'),
                                minimumSize: const Size(88, 48),
                                color: palette.accentSoftColor,
                                foregroundColor: palette.onAccentSoftColor,
                                onPressed: entry.value.$2,
                                child: Text(entry.value.$1),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Semantics(
                          key: const ValueKey(
                            'reader-error-more-solutions-semantics',
                          ),
                          container: true,
                          button: true,
                          expanded: expanded,
                          label: '更多解决方式',
                          onTap: onToggleExpanded,
                          child: ExcludeSemantics(
                            child: CupertinoButton(
                              key: const ValueKey(
                                'reader-error-more-solutions',
                              ),
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              color: palette.accentSoftColor,
                              foregroundColor: palette.onAccentSoftColor,
                              onPressed: onToggleExpanded,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Flexible(
                                    child: Text(
                                      '更多解决方式',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    expanded
                                        ? CupertinoIcons.chevron_up
                                        : CupertinoIcons.chevron_down,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (expanded) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              if (onClearCacheAndRetry != null)
                                CupertinoButton.tinted(
                                  key: const ValueKey(
                                    'reader-error-clear-cache',
                                  ),
                                  minimumSize: const Size(112, 48),
                                  color: palette.accentSoftColor,
                                  foregroundColor: palette.onAccentSoftColor,
                                  onPressed: () async {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (dialog) => AlertDialog(
                                        scrollable: true,
                                        title: const Text('清理临时图片缓存？'),
                                        content: const Text(
                                          '仅清理阅读器内存中的图片并重试，不删除已下载的章节。',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(dialog),
                                            child: const Text('取消'),
                                          ),
                                          FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(dialog, true),
                                            child: const Text('清理并重试'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed == true && context.mounted) {
                                      await onClearCacheAndRetry!();
                                    }
                                  },
                                  child: const Text('清临时缓存重试'),
                                ),
                              CupertinoButton(
                                key: const ValueKey('reader-error-restart'),
                                minimumSize: const Size(96, 48),
                                color: palette.mutedFillColor,
                                foregroundColor: palette.textColor,
                                onPressed: onRestart,
                                child: const Text('重启应用'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
