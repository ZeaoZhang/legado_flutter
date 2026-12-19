import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/book/manga/config/manga_config.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_chapter.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_loading_state.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_page.dart';
import 'package:legado_ios/pages/book/manga/services/manga_image_service.dart';

/// 漫画阅读状态管理
/// 参考Android的ReadManga单例模式
class MangaProvider extends ChangeNotifier {
  MangaProvider({required this.imageService});

  final MangaImageService imageService;

  /// 当前书籍信息
  String? _bookUrl;
  String? _bookName;

  /// 当前章节索引
  int _currentChapterIndex = 0;

  /// 当前页面索引
  int _currentPageIndex = 0;

  /// 章节总数
  int _totalChapterCount = 0;

  /// 已加载的章节数据
  final Map<int, MangaChapter> _loadedChapters = <int, MangaChapter>{};

  /// 当前显示的所有页面（包括前后章节）
  final List<MangaPage> _allPages = <MangaPage>[];

  /// 加载状态
  MangaLoadingInfo _loadingInfo = const MangaLoadingInfo(
    state: MangaLoadingState.idle,
  );

  /// 漫画配置
  MangaConfig _config = MangaConfig();

  /// 是否显示菜单
  bool _isMenuVisible = false;

  // Getters
  String? get bookUrl => _bookUrl;

  String? get bookName => _bookName;

  int get currentChapterIndex => _currentChapterIndex;

  int get currentPageIndex => _currentPageIndex;

  int get totalChapterCount => _totalChapterCount;

  List<MangaPage> get allPages => List<MangaPage>.unmodifiable(_allPages);

  MangaLoadingInfo get loadingInfo => _loadingInfo;

  MangaConfig get config => _config;

  bool get isMenuVisible => _isMenuVisible;

  MangaChapter? get currentChapter => _loadedChapters[_currentChapterIndex];

  bool get hasNextChapter => _currentChapterIndex < _totalChapterCount - 1;

  bool get hasPreviousChapter => _currentChapterIndex > 0;

  int get currentChapterImageCount => currentChapter?.imageCount ?? 0;

  /// 初始化漫画数据
  Future<void> initialize({
    required String bookUrl,
    required String bookName,
    required int totalChapterCount,
    required int initialChapterIndex,
    required int initialPageIndex,
  }) async {
    _bookUrl = bookUrl;
    _bookName = bookName;
    _totalChapterCount = totalChapterCount;
    _currentChapterIndex = initialChapterIndex;
    _currentPageIndex = initialPageIndex;

    // 加载配置
    _config = await MangaConfig.load();

    notifyListeners();

    // 加载当前章节
    await loadChapter(_currentChapterIndex);
  }

  /// 加载章节内容
  Future<void> loadChapter(
    int chapterIndex, {
    String? chapterName,
    String? content,
  }) async {
    if (_loadedChapters.containsKey(chapterIndex)) {
      _rebuildPageList();
      return;
    }

    if (chapterName == null || content == null) {
      // 需要从外部获取章节数据
      _setLoadingState(MangaLoadingState.loading);
      return;
    }

    try {
      _setLoadingState(MangaLoadingState.loading);

      // 解析图片URL
      final List<String> imageUrls = await imageService.parseImageUrls(
        content: content,
        bookUrl: _bookUrl ?? '',
        chapterUrl: '', // 需要传入实际的章节URL
      );

      if (imageUrls.isEmpty) {
        _setLoadingState(MangaLoadingState.error, message: '章节无图片内容');
        return;
      }

      // 构建章节数据
      final MangaChapter chapter = imageService.buildMangaChapter(
        chapterIndex: chapterIndex,
        chapterSize: _totalChapterCount,
        chapterName: chapterName,
        imageUrls: imageUrls,
      );

      _loadedChapters[chapterIndex] = chapter;
      _rebuildPageList();

      _setLoadingState(MangaLoadingState.success);

      // 预加载相邻章节
      _preloadAdjacentChapters();
    } catch (e) {
      AppLogger.instance.debug('Error loading chapter $chapterIndex: $e');
      _setLoadingState(MangaLoadingState.error, message: '加载章节失败: $e');
    }
  }

  /// 跳转到指定章节和页面
  Future<void> jumpTo({required int chapterIndex, int pageIndex = 0}) async {
    if (chapterIndex < 0 || chapterIndex >= _totalChapterCount) {
      return;
    }

    _currentChapterIndex = chapterIndex;
    _currentPageIndex = pageIndex;

    notifyListeners();

    // 如果章节未加载，需要触发加载
    if (!_loadedChapters.containsKey(chapterIndex)) {
      _setLoadingState(MangaLoadingState.loading);
    } else {
      _rebuildPageList();
      _preloadAdjacentChapters();
    }
  }

  /// 更新当前页面索引（在滚动时调用）
  void updateCurrentPage(int pageIndex) {
    if (_currentPageIndex == pageIndex) {
      return;
    }

    _currentPageIndex = pageIndex;
    notifyListeners();

    // 触发预加载
    _preloadAroundCurrentPage();
  }

  /// 下一页
  Future<void> nextPage() async {
    if (_currentPageIndex < currentChapterImageCount - 1) {
      updateCurrentPage(_currentPageIndex + 1);
    } else if (hasNextChapter) {
      await jumpTo(chapterIndex: _currentChapterIndex + 1);
    }
  }

  /// 上一页
  Future<void> previousPage() async {
    if (_currentPageIndex > 0) {
      updateCurrentPage(_currentPageIndex - 1);
    } else if (hasPreviousChapter) {
      final MangaChapter? prevChapter =
          _loadedChapters[_currentChapterIndex - 1];
      final int lastPageIndex = (prevChapter?.imageCount ?? 1) - 1;
      await jumpTo(
        chapterIndex: _currentChapterIndex - 1,
        pageIndex: lastPageIndex,
      );
    }
  }

  /// 更新配置
  Future<void> updateConfig(MangaConfig newConfig) async {
    _config = newConfig;
    await _config.save();
    notifyListeners();
  }

  /// 切换菜单显示状态
  void toggleMenu() {
    _isMenuVisible = !_isMenuVisible;
    notifyListeners();
  }

  /// 显示菜单
  void showMenu() {
    if (!_isMenuVisible) {
      _isMenuVisible = true;
      notifyListeners();
    }
  }

  /// 隐藏菜单
  void hideMenu() {
    if (_isMenuVisible) {
      _isMenuVisible = false;
      notifyListeners();
    }
  }

  /// 重建页面列表（包含前后章节）
  void _rebuildPageList() {
    _allPages.clear();

    // 添加前一章节的页面
    final MangaChapter? prevChapter = _loadedChapters[_currentChapterIndex - 1];
    if (prevChapter != null) {
      _allPages.addAll(prevChapter.pages);
    }

    // 添加当前章节的页面
    final MangaChapter? currentChapter = _loadedChapters[_currentChapterIndex];
    if (currentChapter != null) {
      _allPages.addAll(currentChapter.pages);
    }

    // 添加下一章节的页面
    final MangaChapter? nextChapter = _loadedChapters[_currentChapterIndex + 1];
    if (nextChapter != null) {
      _allPages.addAll(nextChapter.pages);
    }

    notifyListeners();
  }

  /// 预加载相邻章节
  void _preloadAdjacentChapters() {
    // 预加载下一章节
    if (hasNextChapter &&
        !_loadedChapters.containsKey(_currentChapterIndex + 1)) {
      // 需要外部触发加载
    }

    // 预加载上一章节
    if (hasPreviousChapter &&
        !_loadedChapters.containsKey(_currentChapterIndex - 1)) {
      // 需要外部触发加载
    }
  }

  /// 预加载当前页面周围的图片
  void _preloadAroundCurrentPage() {
    if (_allPages.isEmpty) {
      return;
    }

    final int currentGlobalIndex = _findGlobalPageIndex(
      _currentChapterIndex,
      _currentPageIndex,
    );

    if (currentGlobalIndex >= 0) {
      imageService.preloadAroundPage(
        allPages: _allPages,
        currentIndex: currentGlobalIndex,
        preloadCount: _config.preloadCount,
      );
    }
  }

  /// 查找页面在全局列表中的索引
  int _findGlobalPageIndex(int chapterIndex, int pageIndex) {
    for (int i = 0; i < _allPages.length; i++) {
      final MangaPage page = _allPages[i];
      if (page.chapterIndex == chapterIndex && page.index == pageIndex) {
        return i;
      }
    }
    return -1;
  }

  /// 设置加载状态
  void _setLoadingState(MangaLoadingState state, {String message = ''}) {
    _loadingInfo = MangaLoadingInfo(state: state, message: message);
    notifyListeners();
  }

  /// 清除章节缓存
  void clearChapterCache() {
    _loadedChapters.clear();
    _allPages.clear();
    imageService.clearPreloadCache();
    notifyListeners();
  }

  @override
  void dispose() {
    clearChapterCache();
    imageService.dispose();
    super.dispose();
  }
}
