import 'dart:io';

import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

class PdfParser {
  static const int pagesPerChapter = 10;
  static const String imageScheme = 'legado-pdf';

  final Map<String, _ParsedPdfInfo> _cache = <String, _ParsedPdfInfo>{};

  Future<Book> parseBook(File file) async {
    final fileName = file.path.split(Platform.pathSeparator).last;
    final bookName = fileName.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );

    return Book(
      bookUrl: file.path,
      name: bookName,
      author: '未知作者',
      originName: fileName,
      origin: BookType.localTag,
      type: BookType.image,
      intro: 'PDF 本地书籍',
    );
  }

  Future<List<BookChapter>> parseChapters(File file) async {
    try {
      final pageCount = await getPageCount(file);
      if (pageCount <= 0) {
        throw Exception('PDF没有可阅读页面');
      }
      return createChaptersForBook(file.path, pageCount);
    } catch (e) {
      AppLogger.instance.debug('解析PDF章节失败: $e');
      rethrow;
    }
  }

  List<BookChapter> createChaptersForBook(String bookUrl, int pageCount) {
    if (pageCount <= 0) {
      return <BookChapter>[];
    }

    final chapters = <BookChapter>[];
    for (
      int startPage = 0, chapterIndex = 0;
      startPage < pageCount;
      startPage += pagesPerChapter, chapterIndex++
    ) {
      final endPage = (startPage + pagesPerChapter).clamp(0, pageCount);
      chapters.add(
        BookChapter(
          bookUrl: bookUrl,
          url: 'pdf_$chapterIndex',
          title: '分段_$chapterIndex',
          index: chapterIndex,
          start: startPage,
          end: endPage,
          chapterSize: endPage - startPage,
        ),
      );
    }
    return chapters;
  }

  Future<String> getChapterContent(File file, BookChapter chapter) async {
    try {
      final pageCount = await getPageCount(file);
      if (pageCount <= 0) {
        throw Exception('PDF没有可阅读页面');
      }

      final startPage = chapter.start ?? chapter.index * pagesPerChapter;
      if (startPage >= pageCount) {
        return '';
      }
      final endPage = (chapter.end ?? startPage + pagesPerChapter).clamp(
        0,
        pageCount,
      );

      final buffer = StringBuffer();
      for (var pageIndex = startPage; pageIndex < endPage; pageIndex++) {
        buffer
          ..write('<img src="')
          ..write(buildPageUri(file.path, pageIndex))
          ..writeln('" >');
      }

      return buffer.toString().trimRight();
    } catch (e) {
      AppLogger.instance.debug('获取PDF章节内容失败: $e');
      rethrow;
    }
  }

  String buildPageUri(String filePath, int pageIndex) {
    return Uri(
      scheme: imageScheme,
      path: filePath,
      queryParameters: <String, String>{'page': pageIndex.toString()},
    ).toString();
  }

  static bool isPdfPageUri(String url) {
    return Uri.tryParse(url)?.scheme == imageScheme;
  }

  static PdfPageRef? parsePageUri(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != imageScheme) {
      return null;
    }
    final pageIndex = int.tryParse(uri.queryParameters['page'] ?? '');
    if (pageIndex == null || pageIndex < 0) {
      return null;
    }
    return PdfPageRef(filePath: uri.path, pageIndex: pageIndex);
  }

  Future<int> getPageCount(File file) async {
    return (await _readPdfInfo(file)).pageCount;
  }

  Future<PdfFileStats> getFileStats(File file) async {
    final pageCount = await getPageCount(file);
    return PdfFileStats(
      fileSize: await file.length(),
      totalPages: pageCount,
      totalChapters: (pageCount / pagesPerChapter).ceil(),
      wordCount: 0,
    );
  }

  Future<_ParsedPdfInfo> _readPdfInfo(File file) async {
    final cacheKey =
        '${file.path}:${await file.length()}:${await file.lastModified()}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    PdfDocument? document;
    try {
      document = PdfDocument(inputBytes: await file.readAsBytes());
      final parsed = _ParsedPdfInfo(document.pages.count);
      _cache
        ..clear()
        ..[cacheKey] = parsed;
      return parsed;
    } finally {
      document?.dispose();
    }
  }
}

class PdfPageRef {
  final String filePath;
  final int pageIndex;

  const PdfPageRef({required this.filePath, required this.pageIndex});
}

class PdfFileStats {
  final int fileSize;
  final int totalPages;
  final int totalChapters;
  final int wordCount;

  PdfFileStats({
    required this.fileSize,
    required this.totalPages,
    required this.totalChapters,
    required this.wordCount,
  });
}

class _ParsedPdfInfo {
  final int pageCount;

  _ParsedPdfInfo(this.pageCount);
}
