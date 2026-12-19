import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/text_action/search_engine.dart';
import 'package:legado_ios/models/text_action/dictionary_source.dart';
import 'package:legado_ios/models/text_action/translation_result.dart';
import 'package:legado_ios/config/text_action_config.dart';
import 'package:legado_ios/services/text_action/text_action_service.dart';
import 'package:legado_ios/services/text_action/dictionary_service.dart';
import 'package:legado_ios/services/text_action/translation_service.dart';

/// 文本操作Provider
/// 管理文本选择和操作菜单的状态
class TextActionProvider extends ChangeNotifier {
  TextActionProvider() {
    _loadConfig();
  }

  final TextActionService _textActionService = TextActionService();
  final DictionaryService _dictionaryService = DictionaryService();
  final TranslationService _translationService = TranslationService();

  // 配置
  TextActionConfig _config = TextActionConfig();
  TextActionConfig get config => _config;

  // 选中的文本
  String _selectedText = '';
  String get selectedText => _selectedText;

  // 菜单位置
  Offset _menuPosition = Offset.zero;
  Offset get menuPosition => _menuPosition;

  // 菜单显示状态
  bool _showMenu = false;
  bool get showMenu => _showMenu;

  // 当前书籍信息
  Book? _currentBook;
  Book? get currentBook => _currentBook;

  String _currentBookUrl = '';
  String get currentBookUrl => _currentBookUrl;

  int _currentChapterIndex = 0;
  int get currentChapterIndex => _currentChapterIndex;

  int _currentPageIndex = 0;
  int get currentPageIndex => _currentPageIndex;

  // 加载状态
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _error;
  String? get error => _error;

  /// 加载配置
  Future<void> _loadConfig() async {
    try {
      _config = await TextActionConfig.load();
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('加载文本操作配置失败: $e');
    }
  }

  /// 保存配置
  Future<void> saveConfig() async {
    try {
      await _config.save();
    } catch (e) {
      AppLogger.instance.debug('保存文本操作配置失败: $e');
      rethrow;
    }
  }

  /// 设置当前书籍信息
  void setBookInfo({
    required Book book,
    required int chapterIndex,
    required int pageIndex,
  }) {
    _currentBook = book;
    _currentBookUrl = book.bookUrl;
    _currentChapterIndex = chapterIndex;
    _currentPageIndex = pageIndex;
  }

  /// 显示操作菜单
  void showActionMenu(String text, Offset position) {
    _selectedText = text;
    _menuPosition = position;
    _showMenu = true;
    notifyListeners();
  }

  /// 隐藏菜单
  void hideActionMenu() {
    _showMenu = false;
    _selectedText = '';
    notifyListeners();
  }

  /// 复制操作
  Future<void> copyText() async {
    try {
      await _textActionService.copyText(_selectedText);
    } catch (e) {
      _error = '复制失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 搜索操作
  Future<void> searchText(BuildContext context) async {
    if (_currentBook == null) {
      _error = '当前书籍信息不可用';
      notifyListeners();
      return;
    }

    try {
      await _textActionService.searchInBook(
        _selectedText,
        context,
        book: _currentBook!,
      );
    } catch (e) {
      _error = '搜索失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 分享操作
  Future<void> shareText(BuildContext context) async {
    try {
      await _textActionService.shareText(
        _selectedText,
        context: context,
        subject: '来自Legado的分享',
      );
    } catch (e) {
      _error = '分享失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 网络搜索操作
  Future<void> searchOnline(SearchEngine engine) async {
    try {
      await _textActionService.searchOnline(_selectedText, engine);
    } catch (e) {
      _error = '网络搜索失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 字典查询操作
  Future<DictionaryResult> queryDictionary({DictionarySource? source}) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final DictionarySource dictionarySource =
          source ?? _config.getDefaultDictionarySource()!;

      final DictionaryResult result = await _dictionaryService.queryWord(
        _selectedText,
        source: dictionarySource,
      );

      _isLoading = false;
      notifyListeners();

      return result;
    } catch (e) {
      _isLoading = false;
      _error = '字典查询失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 翻译操作
  Future<TranslationResult> translateText({
    required String targetLang,
    TranslationEngine? engine,
  }) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final TranslationEngine translationEngine =
          engine ?? _config.getDefaultTranslationEngine()!;

      final TranslationResult result = await _translationService.translate(
        _selectedText,
        targetLang: targetLang,
        engine: translationEngine,
      );

      _isLoading = false;
      notifyListeners();

      return result;
    } catch (e) {
      _isLoading = false;
      _error = '翻译失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 添加书签操作
  Future<void> addBookmark() async {
    try {
      await _textActionService.addBookmark(
        _selectedText,
        bookUrl: _currentBookUrl,
        chapterIndex: _currentChapterIndex,
        pageIndex: _currentPageIndex,
      );
    } catch (e) {
      _error = '添加书签失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 添加笔记操作
  Future<void> addNote() async {
    try {
      await _textActionService.addToNote(
        _selectedText,
        bookUrl: _currentBookUrl,
        chapterIndex: _currentChapterIndex,
      );
    } catch (e) {
      _error = '添加笔记失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 获取文本类型
  TextType getTextType() {
    return _textActionService.detectTextType(_selectedText);
  }

  /// 获取启用的操作列表
  List<String> getEnabledActions() {
    final TextType textType = getTextType();
    final List<String> actions = List<String>.from(_config.enabledActions);

    // 根据文本类型过滤操作
    switch (textType) {
      case TextType.word:
        // 单词：显示所有操作
        break;
      case TextType.phrase:
        // 短语：不显示字典查询
        actions.remove('dictionary');
      case TextType.sentence:
        // 句子：只显示复制、分享、翻译、搜索
        actions.removeWhere(
          (String action) => action == 'dictionary' || action == 'bookmark',
        );
      case TextType.url:
        // URL：只显示复制、分享、浏览器打开
        return <String>['copy', 'share', 'browser'];
      case TextType.empty:
        return <String>[];
    }

    return actions;
  }

  /// 更新配置
  void updateConfig(TextActionConfig newConfig) {
    _config = newConfig;
    notifyListeners();
  }

  /// 清除错误
  void clearError() {
    _error = null;
    notifyListeners();
  }
}
