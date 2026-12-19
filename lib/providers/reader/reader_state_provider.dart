import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/reading/gesture_config.dart';
import 'package:legado_ios/models/reading/text_selection_info.dart';
import 'package:legado_ios/models/reading/page_animation_config.dart';
import 'package:legado_ios/models/reading/menu_state.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/reading/text_selection_service.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';

/// 阅读器状态管理 Provider（重构版本）
///
/// 负责管理阅读器的核心状态，包括三页缓存、UI状态、配置、文本选择等
class ReaderStateProvider extends ChangeNotifier {
  /// ===== 服务依赖 =====

  /// 书籍阅读服务
  final BookReadingService _readingService;

  /// 替换规则服务
  final EffectiveReplaceService _replaceService;

  /// 文本分页工厂（延迟初始化）
  TextPageFactory? _pageFactory;

  /// 文本选择服务
  final TextSelectionService _selectionService = TextSelectionService();

  /// ===== 书籍和章节数据 =====

  /// 当前书籍
  Book? _currentBook;
  Book? get currentBook => _currentBook;

  /// 章节列表
  List<BookChapter> _chapters = <BookChapter>[];
  List<BookChapter> get chapters => _chapters;

  /// 当前章节索引
  int _currentChapterIndex = 0;
  int get currentChapterIndex => _currentChapterIndex;

  /// 当前章节
  BookChapter? get currentChapter {
    if (_currentChapterIndex >= 0 && _currentChapterIndex < _chapters.length) {
      return _chapters[_currentChapterIndex];
    }
    return null;
  }

  /// 当前章节内容
  String? _currentChapterContent;
  String? get currentChapterContent => _currentChapterContent;

  /// ===== 三页缓存数据 =====

  /// 上一页
  TextPage? _prevPage;
  TextPage? get prevPage => _prevPage;

  /// 当前页
  TextPage? _currentPage;
  TextPage? get currentPage => _currentPage;

  /// 下一页
  TextPage? _nextPage;
  TextPage? get nextPage => _nextPage;

  /// 当前页面索引（在当前章节的所有页面中）
  int _currentPageIndex = 0;
  int get currentPageIndex => _currentPageIndex;

  /// 当前章节的所有页面
  List<TextPage> _currentPages = <TextPage>[];
  List<TextPage> get currentPages => _currentPages;

  /// ===== UI 状态 =====

  /// 菜单状态
  ReaderMenuState _menuState = const ReaderMenuState.hidden();
  ReaderMenuState get menuState => _menuState;

  /// 是否显示菜单（兼容旧代码）
  bool _showMenu = false;
  bool get showMenu => _showMenu;

  /// 是否显示章节列表（兼容旧代码）
  bool _showChapterList = false;
  bool get showChapterList => _showChapterList;

  /// 是否选中文本
  bool _isTextSelected = false;
  bool get isTextSelected => _isTextSelected;

  /// 文本选择范围（已弃用，使用 currentSelectionInfo）
  TextSelection? _textSelection;
  TextSelection? get textSelection => _textSelection;

  /// 是否全屏模式（暂未使用）
  final bool _isFullScreen = false;
  bool get isFullScreen => _isFullScreen;

  /// 是否正在加载
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  /// 错误消息
  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  /// ===== 文本选择相关状态 =====

  /// 当前选择信息
  TextSelectionInfo? _currentSelectionInfo;
  TextSelectionInfo? get currentSelectionInfo => _currentSelectionInfo;

  /// 选择起始位置（用于拖动更新）
  Offset? _selectionStartOffset;

  /// 选择结束位置（用于拖动更新）
  Offset? _selectionEndOffset;

  /// ===== 配置 =====

  /// 阅读配置
  ReadConfig _readConfig = ReadConfig.defaultConfig;
  ReadConfig get readConfig => _readConfig;

  /// 手势配置
  GestureConfig _gestureConfig = GestureConfig.defaultConfig();
  GestureConfig get gestureConfig => _gestureConfig;

  /// 页面大小（用于分页）
  Size _pageSize = Size.zero;
  Size get pageSize => _pageSize;

  /// ===== 构造函数 =====

  ReaderStateProvider({
    required BookReadingService readingService,
    required EffectiveReplaceService replaceService,
  }) : _readingService = readingService,
       _replaceService = replaceService;

  /// ===== 核心方法 =====

  /// 打开书籍
  Future<void> openBook(Book book, {Size? pageSize}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _currentBook = book;

      // 设置页面大小
      if (pageSize != null) {
        _pageSize = pageSize;
      }

      // 打开书籍并加载章节
      await _readingService.openBook(book, config: _readConfig);
      _chapters = _readingService.chapters;

      // 恢复阅读进度
      final int savedChapterIndex = book.durChapterIndex;
      if (savedChapterIndex >= 0 && savedChapterIndex < _chapters.length) {
        await loadChapter(savedChapterIndex);
      } else {
        await loadChapter(0);
      }

      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _errorMessage = '打开书籍失败: $e';
      _isLoading = false;
      notifyListeners();
      AppLogger.instance.debug('打开书籍失败: $e');
    }
  }

  /// 加载指定章节
  Future<void> loadChapter(
    int chapterIndex, {
    bool forceRefresh = false,
  }) async {
    if (chapterIndex < 0 || chapterIndex >= _chapters.length) {
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      _currentChapterIndex = chapterIndex;

      // 从服务加载章节内容（支持强制刷新）
      final String content = await _readingService.loadChapter(
        chapterIndex,
        forceRefresh: forceRefresh,
      );
      _currentChapterContent = content;

      // 创建页面（如果有页面大小）
      if (_pageSize.width > 0 && _pageSize.height > 0) {
        await _createPages(content);
        // 初始化三页缓存
        _currentPageIndex = 0;
        _updateThreePageCache();
      }

      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _errorMessage = '加载章节失败: $e';
      _isLoading = false;
      notifyListeners();
      AppLogger.instance.debug('加载章节失败: $e');
    }
  }

  /// 刷新当前章节（绕过缓存，重新从网络获取）
  Future<void> refreshCurrentChapter() async {
    if (_currentChapterIndex < 0 || _currentChapterIndex >= _chapters.length) {
      return;
    }
    await loadChapter(_currentChapterIndex, forceRefresh: true);
  }

  /// 创建页面
  Future<void> _createPages(String content) async {
    try {
      // 初始化页面工厂（如果尚未初始化）
      _pageFactory ??= TextPageFactory(_readConfig, _replaceService);

      // 获取当前章节
      final BookChapter? chapter = currentChapter;
      if (chapter == null) {
        _currentPages = <TextPage>[];
        return;
      }

      // 使用工厂创建页面
      _currentPages = await _pageFactory!.createPages(
        chapter,
        content,
        _pageSize,
      );

      AppLogger.instance.debug('创建了 ${_currentPages.length} 页');
    } catch (e) {
      AppLogger.instance.debug('创建页面失败: $e');
      _currentPages = <TextPage>[];
    }
  }

  /// 下一页
  Future<void> goToNextPage() async {
    if (_currentPageIndex < _currentPages.length - 1) {
      _currentPageIndex++;
      _updateThreePageCache();
      notifyListeners();
    } else {
      // 到达章节末尾，加载下一章
      await goToNextChapter();
    }
  }

  /// 上一页
  Future<void> goToPreviousPage() async {
    if (_currentPageIndex > 0) {
      _currentPageIndex--;
      _updateThreePageCache();
      notifyListeners();
    } else {
      // 到达章节开头，加载上一章
      await goToPreviousChapter();
    }
  }

  /// 下一章
  Future<void> goToNextChapter() async {
    if (_currentChapterIndex < _chapters.length - 1) {
      await loadChapter(_currentChapterIndex + 1);
      _currentPageIndex = 0;
      _updateThreePageCache();
    }
  }

  /// 上一章
  Future<void> goToPreviousChapter() async {
    if (_currentChapterIndex > 0) {
      await loadChapter(_currentChapterIndex - 1);
      // 跳转到上一章的最后一页
      if (_currentPages.isNotEmpty) {
        _currentPageIndex = _currentPages.length - 1;
      }
      _updateThreePageCache();
    }
  }

  /// 跳转到指定章节
  Future<void> jumpToChapter(int chapterIndex) async {
    await loadChapter(chapterIndex);
    _currentPageIndex = 0;
    _updateThreePageCache();
  }

  /// 下一章（别名方法，用于菜单）
  Future<void> nextChapter() => goToNextChapter();

  /// 上一章（别名方法，用于菜单）
  Future<void> previousChapter() => goToPreviousChapter();

  /// 跳转到指定页面
  void jumpToPage(int pageIndex) {
    if (pageIndex >= 0 && pageIndex < _currentPages.length) {
      _currentPageIndex = pageIndex;
      _updateThreePageCache();
      notifyListeners();
    }
  }

  /// 更新三页缓存
  ///
  /// 根据当前页面索引，更新上一页、当前页和下一页的引用
  void _updateThreePageCache() {
    // 更新上一页
    if (_currentPageIndex > 0 && _currentPageIndex <= _currentPages.length) {
      _prevPage = _currentPages[_currentPageIndex - 1];
    } else {
      _prevPage = null;
    }

    // 更新当前页
    if (_currentPageIndex >= 0 && _currentPageIndex < _currentPages.length) {
      _currentPage = _currentPages[_currentPageIndex];
    } else {
      _currentPage = null;
    }

    // 更新下一页
    if (_currentPageIndex >= 0 &&
        _currentPageIndex < _currentPages.length - 1) {
      _nextPage = _currentPages[_currentPageIndex + 1];
    } else {
      _nextPage = null;
    }

    AppLogger.instance.debug(
      '三页缓存更新: prev=${_prevPage != null}, current=${_currentPage != null}, next=${_nextPage != null}',
    );
  }

  /// 当页面大小改变时重新分页
  Future<void> onPageSizeChanged(Size newSize) async {
    if (_pageSize != newSize) {
      _pageSize = newSize;

      // 重新创建页面工厂
      _pageFactory?.dispose();
      _pageFactory = TextPageFactory(_readConfig, _replaceService);

      // 重新创建当前章节的页面
      if (_currentChapterContent != null) {
        await _createPages(_currentChapterContent!);

        // 保持当前页码不变（如果可能）
        if (_currentPageIndex >= _currentPages.length) {
          _currentPageIndex = _currentPages.length - 1;
        }
        if (_currentPageIndex < 0) {
          _currentPageIndex = 0;
        }

        _updateThreePageCache();
        notifyListeners();
      }
    }
  }

  /// 切换菜单显示
  void toggleMenu() {
    _menuState = _menuState.toggleBottomBar();
    _showMenu = _menuState.isBottomBarVisible;
    notifyListeners();
  }

  /// 显示指定菜单
  void showMenuType(ReaderMenuType menuType) {
    _menuState = ReaderMenuState(currentMenu: menuType);
    _showMenu = menuType != ReaderMenuType.none;
    _showChapterList = menuType == ReaderMenuType.chapterList;
    notifyListeners();
  }

  /// 切换章节列表显示
  void toggleChapterList() {
    if (_menuState.currentMenu == ReaderMenuType.chapterList) {
      _menuState = const ReaderMenuState.hidden();
      _showChapterList = false;
    } else {
      _menuState = const ReaderMenuState.chapterList();
      _showChapterList = true;
    }
    _showMenu = _menuState.isBottomBarVisible;
    notifyListeners();
  }

  /// 隐藏所有菜单
  void hideAllMenus() {
    _menuState = const ReaderMenuState.hidden();
    _showMenu = false;
    _showChapterList = false;
    notifyListeners();
  }

  /// ===== 文本选择方法 =====

  /// 开始文本选择（长按触发）
  void startTextSelection(Offset position) {
    if (_currentPage == null) return;

    _isTextSelected = true;
    _selectionStartOffset = position;
    _selectionEndOffset = position;

    // 创建初始选择
    _updateTextSelectionInternal();

    notifyListeners();
  }

  /// 更新文本选择范围（拖动时）
  void updateTextSelection(Offset position) {
    if (!_isTextSelected || _currentPage == null) return;

    _selectionEndOffset = position;
    _updateTextSelectionInternal();

    notifyListeners();
  }

  /// 结束文本选择（松手时）
  void endTextSelection() {
    if (!_isTextSelected) return;

    // 保持选择状态，等待用户操作
    // UI 层会显示上下文菜单
    notifyListeners();
  }

  /// 更新选择信息（内部方法）
  void _updateTextSelectionInternal() {
    if (_selectionStartOffset == null ||
        _selectionEndOffset == null ||
        _currentPage == null) {
      return;
    }

    _currentSelectionInfo = _selectionService.getSelection(
      _selectionStartOffset!,
      _selectionEndOffset!,
      _currentPage!,
      _readConfig,
    );
  }

  /// 更新起始光标位置
  void updateStartCursorPosition(Offset newPosition) {
    if (_currentPage == null || _selectionEndOffset == null) return;

    _selectionStartOffset = newPosition;
    _updateTextSelectionInternal();
    notifyListeners();
  }

  /// 更新结束光标位置
  void updateEndCursorPosition(Offset newPosition) {
    if (_currentPage == null || _selectionStartOffset == null) return;

    _selectionEndOffset = newPosition;
    _updateTextSelectionInternal();
    notifyListeners();
  }

  /// 复制选中的文本
  Future<void> copySelectedText() async {
    if (_currentSelectionInfo == null) return;

    try {
      await Clipboard.setData(
        ClipboardData(text: _currentSelectionInfo!.selectedText),
      );

      AppLogger.instance.debug(
        '已复制: ${_currentSelectionInfo!.selectedText.length} 字符',
      );
    } catch (e) {
      AppLogger.instance.debug('复制失败: $e');
    }

    clearTextSelection();
  }

  /// 搜索选中的文本
  void searchSelectedText() {
    if (_currentSelectionInfo == null) return;

    final String query = _currentSelectionInfo!.selectedText;

    AppLogger.instance.debug('搜索文本: $query');

    clearTextSelection();
  }

  /// 分享选中的文本
  Future<void> shareSelectedText() async {
    if (_currentSelectionInfo == null || _currentBook == null) return;

    final String text = _currentSelectionInfo!.selectedText;
    final String bookName = _currentBook!.name;
    final String chapterName = currentChapter?.title ?? '未知章节';

    final String shareText =
        '''
「$text」

—— 摘自《$bookName》$chapterName
''';

    AppLogger.instance.debug('准备分享: $shareText');

    clearTextSelection();
  }

  /// 朗读选中的文本
  void speakSelectedText() {
    if (_currentSelectionInfo == null) return;

    final String text = _currentSelectionInfo!.selectedText;

    final String preview = text.length > 20 ? text.substring(0, 20) : text;
    AppLogger.instance.debug('朗读选中文本: $preview...');

    clearTextSelection();
  }

  /// 添加书签（包含选中文本）
  Future<void> addBookmarkWithSelection() async {
    if (_currentSelectionInfo == null || _currentBook == null) return;

    AppLogger.instance.debug('添加书签: ${_currentSelectionInfo!.selectedText}');

    clearTextSelection();
  }

  /// 清除文本选择
  void clearTextSelection() {
    _isTextSelected = false;
    _textSelection = null;
    _currentSelectionInfo = null;
    _selectionStartOffset = null;
    _selectionEndOffset = null;
    notifyListeners();
  }

  /// 更新阅读配置
  Future<void> updateReadConfig(ReadConfig config) async {
    _readConfig = config;

    // 更新服务中的配置
    _readingService.updateReadConfig(config);

    // 重新创建页面工厂
    _pageFactory?.dispose();
    _pageFactory = TextPageFactory(_readConfig, _replaceService);

    // 重新创建页面
    if (_currentChapterContent != null && _pageSize.width > 0) {
      await _createPages(_currentChapterContent!);

      // 尽量保持当前页码
      if (_currentPageIndex >= _currentPages.length) {
        _currentPageIndex = _currentPages.length - 1;
      }
      if (_currentPageIndex < 0) {
        _currentPageIndex = 0;
      }

      _updateThreePageCache();
    }

    notifyListeners();
  }

  /// 更新手势配置
  void updateGestureConfig(GestureConfig config) {
    _gestureConfig = config;
    notifyListeners();
  }

  /// 保存阅读进度
  Future<void> saveProgress() async {
    if (_currentBook == null) return;

    // 当前实现只是打印日志
    AppLogger.instance.debug(
      '保存阅读进度: 章节$_currentChapterIndex, 页面$_currentPageIndex',
    );
  }

  /// ===== 动画配置 =====

  /// 获取当前动画类型
  PageAnimationType get animationType {
    return PageAnimationType.fromReadConfig(_readConfig);
  }

  /// 获取当前动画类型（别名方法，用于菜单）
  PageAnimationType get pageAnimationType => animationType;

  /// 设置动画类型
  void setAnimationType(PageAnimationType type) {
    final ReadConfig newConfig = _readConfig.copyWith(pageAnim: type.value);
    updateReadConfig(newConfig);
  }

  /// 切换夜间/日间模式
  void toggleNightMode() {
    // 判断当前是否为深色模式
    final isDark = _readConfig.backgroundColor.computeLuminance() < 0.5;

    if (isDark) {
      // 切换到日间模式
      updateReadConfig(
        ReadConfig.defaultConfig.copyWith(
          textSize: _readConfig.textSize,
          lineSpacing: _readConfig.lineSpacing,
          paragraphSpacing: _readConfig.paragraphSpacing,
          letterSpacing: _readConfig.letterSpacing,
          pageAnim: _readConfig.pageAnim,
        ),
      );
    } else {
      // 切换到夜间模式
      updateReadConfig(
        ReadConfig.darkConfig.copyWith(
          textSize: _readConfig.textSize,
          lineSpacing: _readConfig.lineSpacing,
          paragraphSpacing: _readConfig.paragraphSpacing,
          letterSpacing: _readConfig.letterSpacing,
          pageAnim: _readConfig.pageAnim,
        ),
      );
    }
  }

  @override
  void dispose() {
    _pageFactory?.dispose();
    saveProgress();
    super.dispose();
  }
}
