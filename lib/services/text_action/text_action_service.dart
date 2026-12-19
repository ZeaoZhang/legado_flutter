import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:legado_ios/models/text_action/search_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/services/annotation/annotation_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/annotation/text_selection_service.dart';
import 'package:legado_ios/utils/app_router.dart';

/// 文本操作服务
/// 提供文本选择后的各种操作功能
class TextActionService {
  /// 单例模式
  factory TextActionService() => _instance;
  TextActionService._();
  static final TextActionService _instance = TextActionService._();

  final AnnotationService _annotationService = AnnotationService(
    databaseService: DatabaseService(),
  );
  final BookmarkService _bookmarkService = BookmarkService(
    bookmarkRepository: BookmarkRepository(),
  );

  /// 复制文本到剪贴板
  Future<void> copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// 分享文本
  /// [text] 要分享的文本
  /// [subject] 分享的主题（可选）
  /// [context] 用于确定分享弹窗的位置
  Future<void> shareText(
    String text, {
    String? subject,
    BuildContext? context,
  }) async {
    try {
      await ShareHelper.shareText(text, subject: subject, context: context);
    } catch (e) {
      AppLogger.instance.debug('分享文本失败: $e');
      rethrow;
    }
  }

  /// 搜索文本（在当前书籍中）
  /// 导航到搜索内容页面
  Future<void> searchInBook(
    String keyword,
    BuildContext context, {
    required Book book,
  }) async {
    if (!context.mounted) {
      return;
    }

    try {
      context.goToSearchContent(book: book, keyword: keyword);
    } catch (e) {
      AppLogger.instance.debug('搜索书籍内容失败: $e');
      rethrow;
    }
  }

  /// 网络搜索
  /// [keyword] 搜索关键词
  /// [searchEngine] 搜索引擎配置
  Future<void> searchOnline(String keyword, SearchEngine searchEngine) async {
    try {
      final String url = searchEngine.generateUrl(keyword);
      final Uri uri = Uri.parse(url);

      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('无法打开链接: $url');
      }
    } catch (e) {
      AppLogger.instance.debug('网络搜索失败: $e');
      rethrow;
    }
  }

  /// 字典查询
  /// 需要先配置字典源
  Future<void> queryInDictionary(String word, BuildContext context) async {
    if (!context.mounted) {
      return;
    }

    try {
      // 导航到字典查询页面或显示字典对话框
      // 这里使用对话框方式
      await _showDictionaryDialog(context, word);
    } catch (e) {
      AppLogger.instance.debug('字典查询失败: $e');
      rethrow;
    }
  }

  /// 翻译文本
  /// [text] 要翻译的文本
  /// [targetLang] 目标语言代码
  Future<void> translate(
    String text,
    String targetLang,
    BuildContext context,
  ) async {
    if (!context.mounted) {
      return;
    }

    try {
      // 导航到翻译页面或显示翻译对话框
      await _showTranslationDialog(context, text, targetLang);
    } catch (e) {
      AppLogger.instance.debug('翻译失败: $e');
      rethrow;
    }
  }

  /// 添加到笔记
  /// [text] 笔记内容
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  Future<void> addToNote(
    String text, {
    required String bookUrl,
    required int chapterIndex,
  }) async {
    try {
      final String noteText = text.trim();
      if (noteText.isEmpty) {
        throw Exception('笔记内容不能为空');
      }

      final _ReadingContext context = await _loadReadingContext(
        bookUrl,
        chapterIndex,
      );

      final TextSelectionResult selection = TextSelectionResult(
        startOffset: 0,
        endOffset: noteText.length,
        selectedText: noteText,
        selectionRect: Rect.zero,
      );

      final TextAnnotation annotation = await _annotationService
          .createAnnotation(
            bookUrl: bookUrl,
            bookName: context.bookName,
            bookAuthor: context.bookAuthor,
            chapterIndex: chapterIndex,
            chapterName: context.chapterName,
            selection: selection,
            note: noteText,
            annotationType: AnnotationType.highlight, // 暂用高亮类型标记笔记
          );

      AppLogger.instance.debug('添加笔记成功: ${annotation.id}');
    } catch (e) {
      AppLogger.instance.debug('添加笔记失败: $e');
      rethrow;
    }
  }

  /// 添加书签
  /// [text] 书签内容（选中的文本）
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// [pageIndex] 页面索引
  Future<void> addBookmark(
    String text, {
    required String bookUrl,
    required int chapterIndex,
    required int pageIndex,
  }) async {
    try {
      final String bookmarkText = text.trim();
      if (bookmarkText.isEmpty) {
        throw Exception('书签内容不能为空');
      }

      final _ReadingContext context = await _loadReadingContext(
        bookUrl,
        chapterIndex,
      );

      final Bookmark bookmark = Bookmark.create(
        bookUrl: bookUrl,
        bookName: context.bookName,
        bookAuthor: context.bookAuthor,
        chapterIndex: chapterIndex,
        chapterPos: pageIndex,
        chapterName: context.chapterName,
        bookText: bookmarkText,
      );

      final bool success = await _bookmarkService.addBookmark(bookmark);
      if (!success) {
        throw Exception('保存书签失败');
      }

      AppLogger.instance.debug('添加书签成功: ${bookmark.time}');
    } catch (e) {
      AppLogger.instance.debug('添加书签失败: $e');
      rethrow;
    }
  }

  Future<_ReadingContext> _loadReadingContext(
    String bookUrl,
    int chapterIndex,
  ) async {
    final bookRepository = BookRepository();
    final chapterRepository = ChapterRepository();

    final book = await bookRepository.getBookByUrl(bookUrl);
    if (book == null) {
      throw Exception('未找到书籍信息');
    }

    final chapter = await chapterRepository.getChapterByIndex(
      bookUrl,
      chapterIndex,
    );
    if (chapter == null) {
      throw Exception('未找到章节信息');
    }

    return _ReadingContext(
      bookName: book.name,
      bookAuthor: book.author,
      chapterName: chapter.title,
    );
  }

  /// 显示字典对话框
  Future<void> _showDictionaryDialog(BuildContext context, String word) async {
    // 这里会显示字典查询结果对话框
    // 需要在创建dictionary_result_dialog.dart后实现
    AppLogger.instance.debug('显示字典查询: $word');
  }

  /// 显示翻译对话框
  Future<void> _showTranslationDialog(
    BuildContext context,
    String text,
    String targetLang,
  ) async {
    // 这里会显示翻译结果对话框
    // 需要在创建translation_result_dialog.dart后实现
    AppLogger.instance.debug('显示翻译: $text -> $targetLang');
  }

  /// 检测文本类型
  /// 返回是否为单词、短语或句子
  TextType detectTextType(String text) {
    final String trimmed = text.trim();

    if (trimmed.isEmpty) {
      return TextType.empty;
    }

    // 检查是否为URL
    if (_isUrl(trimmed)) {
      return TextType.url;
    }

    // 检查是否为单词（不包含空格，且为英文字母）
    if (!trimmed.contains(' ') && _isEnglishWord(trimmed)) {
      return TextType.word;
    }

    // 检查是否为短语（少于10个词）
    final int wordCount = trimmed.split(RegExp(r'\s+')).length;
    if (wordCount <= 10) {
      return TextType.phrase;
    }

    // 其他情况视为句子或段落
    return TextType.sentence;
  }

  /// 判断是否为URL
  bool _isUrl(String text) {
    return text.startsWith('http://') ||
        text.startsWith('https://') ||
        text.startsWith('www.');
  }

  /// 判断是否为英文单词
  bool _isEnglishWord(String text) {
    return RegExp(r'^[a-zA-Z]+$').hasMatch(text);
  }
}

/// 文本类型枚举
enum TextType {
  empty, // 空文本
  word, // 单词
  phrase, // 短语
  sentence, // 句子
  url, // URL链接
}

class _ReadingContext {
  final String bookName;
  final String bookAuthor;
  final String chapterName;

  const _ReadingContext({
    required this.bookName,
    required this.bookAuthor,
    required this.chapterName,
  });
}
