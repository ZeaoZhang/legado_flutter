import 'package:legado_ios/utils/logger.dart';
import 'dart:io';

import 'package:epub_view/epub_view.dart';

import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';
import 'package:legado_ios/services/file/file_service.dart';

/// EPUB解析器（兼容层）
///
/// 提供向后兼容的API，内部使用增强的EpubParserService
class EpubParser {
  final FileService _fileService;

  EpubParser() : _fileService = FileService();

  /// 解析EPUB文件为书籍对象
  Future<Book> parseBook(File file) async {
    try {
      final epubBook = await EpubReader.readBook(file.readAsBytesSync());

      final fileName = file.path.split('/').last;
      final bookName =
          epubBook.Title ?? fileName.replaceAll(RegExp(r'\.(epub|EPUB)$'), '');
      final author = epubBook.Author ?? '未知作者';
      final description = epubBook.Schema?.Package?.Metadata?.Description ?? '';

      return Book(
        bookUrl: file.path,
        name: bookName,
        author: author,
        intro: description,
        originName: fileName,
        origin: BookType.localTag,
        type: BookType.text,
        coverUrl: await _extractCoverImage(epubBook),
      );
    } catch (e) {
      AppLogger.instance.debug('解析EPUB文件失败: $e');
      rethrow;
    }
  }

  /// 解析EPUB文件的章节
  Future<List<BookChapter>> parseChapters(File file) async {
    try {
      final epubBook = await EpubReader.readBook(file.readAsBytesSync());
      final chapters = <BookChapter>[];

      if (epubBook.Chapters != null) {
        for (int i = 0; i < epubBook.Chapters!.length; i++) {
          final chapter = epubBook.Chapters![i];

          // 清洗章节标题中的装饰符号和特殊字符
          final rawTitle = chapter.Title ?? '第${i + 1}章';
          final sanitizedTitle = BookMetadataSanitizer.sanitizeChapterTitle(
            rawTitle,
          );
          chapters.add(
            BookChapter(
              bookUrl: file.path,
              url: '${file.path}#$i',
              title: sanitizedTitle.isNotEmpty ? sanitizedTitle : rawTitle,
              index: i,
              chapterSize: _estimateChapterSize(chapter),
            ),
          );

          // 递归处理子章节
          if (chapter.SubChapters != null && chapter.SubChapters!.isNotEmpty) {
            _addSubChapters(file.path, chapter.SubChapters!, chapters, i);
          }
        }
      }

      return chapters;
    } catch (e) {
      AppLogger.instance.debug('解析EPUB章节失败: $e');
      rethrow;
    }
  }

  /// 添加子章节
  void _addSubChapters(
    String bookUrl,
    List<EpubChapter> subChapters,
    List<BookChapter> chapters,
    int parentIndex,
  ) {
    for (int i = 0; i < subChapters.length; i++) {
      final subChapter = subChapters[i];
      final chapterIndex = chapters.length;

      // 清洗章节标题中的装饰符号和特殊字符
      final rawTitle = subChapter.Title ?? '第${chapterIndex + 1}章';
      final sanitizedTitle = BookMetadataSanitizer.sanitizeChapterTitle(
        rawTitle,
      );
      chapters.add(
        BookChapter(
          bookUrl: bookUrl,
          url: '$bookUrl#$chapterIndex',
          title: sanitizedTitle.isNotEmpty ? sanitizedTitle : rawTitle,
          index: chapterIndex,
          chapterSize: _estimateChapterSize(subChapter),
        ),
      );

      // 递归处理更深层的子章节
      if (subChapter.SubChapters != null &&
          subChapter.SubChapters!.isNotEmpty) {
        _addSubChapters(
          bookUrl,
          subChapter.SubChapters!,
          chapters,
          chapterIndex,
        );
      }
    }
  }

  /// 估算章节大小
  int _estimateChapterSize(EpubChapter chapter) {
    try {
      final content = chapter.HtmlContent ?? '';
      return content.length;
    } catch (e) {
      return 0;
    }
  }

  /// 获取指定章节的内容
  Future<String> getChapterContent(File file, BookChapter chapter) async {
    try {
      final epubBook = await EpubReader.readBook(file.readAsBytesSync());

      if (epubBook.Chapters != null &&
          chapter.index < epubBook.Chapters!.length) {
        final epubChapter = _findChapterByIndex(
          epubBook.Chapters!,
          chapter.index,
        );
        if (epubChapter != null) {
          final htmlContent = epubChapter.HtmlContent ?? '';
          return _extractTextFromHtml(htmlContent);
        }
      }

      return '章节内容未找到';
    } catch (e) {
      AppLogger.instance.debug('获取EPUB章节内容失败: $e');
      return '获取章节内容失败: $e';
    }
  }

  /// 根据索引查找章节
  EpubChapter? _findChapterByIndex(
    List<EpubChapter> chapters,
    int targetIndex,
  ) {
    int currentIndex = 0;

    for (final chapter in chapters) {
      if (currentIndex == targetIndex) {
        return chapter;
      }
      currentIndex++;

      // 检查子章节
      if (chapter.SubChapters != null) {
        for (final subChapter in chapter.SubChapters!) {
          if (currentIndex == targetIndex) {
            return subChapter;
          }
          currentIndex++;
        }
      }
    }

    return null;
  }

  /// 从HTML中提取纯文本
  String _extractTextFromHtml(String html) {
    // 简单的HTML标签移除
    String text = html
        .replaceAll(RegExp(r'<[^>]*>'), '') // 移除HTML标签
        .replaceAll(RegExp(r'&nbsp;'), ' ') // 替换HTML实体
        .replaceAll(RegExp(r'&lt;'), '<')
        .replaceAll(RegExp(r'&gt;'), '>')
        .replaceAll(RegExp(r'&amp;'), '&')
        .replaceAll(RegExp(r'&quot;'), '"')
        .replaceAll(RegExp(r'&#\d+;'), '') // 移除数字HTML实体
        .replaceAll(RegExp(r'\s+'), ' ') // 合并多个空白字符
        .trim();

    return text.isNotEmpty ? text : '章节内容为空';
  }

  /// 提取封面图片
  Future<String?> _extractCoverImage(EpubBook epubBook) async {
    try {
      // 尝试获取封面图片
      if (epubBook.CoverImage != null) {
        // 这里可以将图片保存到本地并返回路径
        // 或者转换为base64字符串
        return 'data:image/jpeg;base64,${epubBook.CoverImage}';
      }
      return null;
    } catch (e) {
      AppLogger.instance.debug('提取封面图片失败: $e');
      return null;
    }
  }

  /// 验证EPUB文件格式
  bool validateEpubFile(File file) {
    final extension = _fileService.getFileExtension(file.path);
    return extension == '.epub';
  }

  /// 获取EPUB文件统计信息
  Future<EpubFileStats> getFileStats(File file) async {
    try {
      final epubBook = await EpubReader.readBook(file.readAsBytesSync());
      final chapters = await parseChapters(file);

      // 计算总字数
      int totalWordCount = 0;
      if (epubBook.Chapters != null) {
        for (final chapter in epubBook.Chapters!) {
          final content = _extractTextFromHtml(chapter.HtmlContent ?? '');
          totalWordCount += _countWords(content);
        }
      }

      return EpubFileStats(
        fileSize: await file.length(),
        title: epubBook.Title ?? '未知标题',
        author: epubBook.Author ?? '未知作者',
        publisher:
            epubBook.Schema?.Package?.Metadata?.Publishers?.isNotEmpty == true
            ? epubBook.Schema!.Package!.Metadata!.Publishers!.first
            : '',
        language:
            epubBook.Schema?.Package?.Metadata?.Languages?.isNotEmpty == true
            ? epubBook.Schema!.Package!.Metadata!.Languages!.first
            : '',
        totalChapters: chapters.length,
        wordCount: totalWordCount,
        hasCover: epubBook.CoverImage != null,
      );
    } catch (e) {
      AppLogger.instance.debug('获取EPUB文件统计信息失败: $e');
      rethrow;
    }
  }

  /// 统计字数
  int _countWords(String content) {
    // 移除空白字符后计算字符数
    return content.replaceAll(RegExp(r'\s'), '').length;
  }

  /// 获取EPUB书籍信息（用于预览）
  Future<EpubBookInfo> getBookInfo(File file) async {
    try {
      final epubBook = await EpubReader.readBook(file.readAsBytesSync());

      return EpubBookInfo(
        title: epubBook.Title ?? '未知标题',
        author: epubBook.Author ?? '未知作者',
        publisher:
            epubBook.Schema?.Package?.Metadata?.Publishers?.isNotEmpty == true
            ? epubBook.Schema!.Package!.Metadata!.Publishers!.first
            : '',
        description: epubBook.Schema?.Package?.Metadata?.Description ?? '',
        language:
            epubBook.Schema?.Package?.Metadata?.Languages?.isNotEmpty == true
            ? epubBook.Schema!.Package!.Metadata!.Languages!.first
            : '',
        rights: epubBook.Schema?.Package?.Metadata?.Rights?.isNotEmpty == true
            ? epubBook.Schema!.Package!.Metadata!.Rights!.first
            : '',
        publishDate:
            epubBook.Schema?.Package?.Metadata?.Dates?.isNotEmpty == true
            ? epubBook.Schema!.Package!.Metadata!.Dates!.first.Event ?? ''
            : '',
        hasCover: epubBook.CoverImage != null,
      );
    } catch (e) {
      AppLogger.instance.debug('获取EPUB书籍信息失败: $e');
      rethrow;
    }
  }

  /// 导出EPUB章节内容为纯文本
  Future<String> exportToText(File file) async {
    try {
      final epubBook = await EpubReader.readBook(file.readAsBytesSync());
      final buffer = StringBuffer();

      // 添加书籍信息
      buffer.writeln('书名: ${epubBook.Title ?? "未知"}');
      buffer.writeln('作者: ${epubBook.Author ?? "未知"}');
      if (epubBook.Schema?.Package?.Metadata?.Description?.isNotEmpty == true) {
        buffer.writeln(
          '简介: ${epubBook.Schema!.Package!.Metadata!.Description}',
        );
      }
      buffer.writeln();
      buffer.writeln('=' * 50);
      buffer.writeln();

      // 添加章节内容
      if (epubBook.Chapters != null) {
        for (final chapter in epubBook.Chapters!) {
          buffer.writeln(chapter.Title ?? '');
          buffer.writeln('-' * 30);

          final content = _extractTextFromHtml(chapter.HtmlContent ?? '');
          buffer.writeln(content);
          buffer.writeln();

          // 处理子章节
          if (chapter.SubChapters != null) {
            for (final subChapter in chapter.SubChapters!) {
              buffer.writeln(subChapter.Title ?? '');
              buffer.writeln('-' * 20);

              final subContent = _extractTextFromHtml(
                subChapter.HtmlContent ?? '',
              );
              buffer.writeln(subContent);
              buffer.writeln();
            }
          }
        }
      }

      return buffer.toString();
    } catch (e) {
      AppLogger.instance.debug('导出EPUB为文本失败: $e');
      rethrow;
    }
  }
}

/// EPUB文件统计信息
class EpubFileStats {
  final int fileSize;
  final String title;
  final String author;
  final String publisher;
  final String language;
  final int totalChapters;
  final int wordCount;
  final bool hasCover;

  EpubFileStats({
    required this.fileSize,
    required this.title,
    required this.author,
    required this.publisher,
    required this.language,
    required this.totalChapters,
    required this.wordCount,
    required this.hasCover,
  });

  @override
  String toString() {
    return 'EpubFileStats(标题: $title, 作者: $author, 出版社: $publisher, '
        '章节数: $totalChapters, 字数: $wordCount, 有封面: $hasCover)';
  }
}

/// EPUB书籍信息
class EpubBookInfo {
  final String title;
  final String author;
  final String publisher;
  final String description;
  final String language;
  final String rights;
  final String publishDate;
  final bool hasCover;

  EpubBookInfo({
    required this.title,
    required this.author,
    required this.publisher,
    required this.description,
    required this.language,
    required this.rights,
    required this.publishDate,
    required this.hasCover,
  });

  @override
  String toString() {
    return 'EpubBookInfo(标题: $title, 作者: $author)';
  }
}
