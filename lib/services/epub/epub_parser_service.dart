import 'dart:io';

import 'package:legado_ios/utils/logger.dart';
import 'package:epub_view/epub_view.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'package:legado_ios/models/models.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/services/services.dart';

/// EPUB解析服务
///
/// 提供高效的EPUB文件解析、章节提取和内容处理功能
/// 参考Android Legado的EpubFile实现
class EpubParserService {
  final ChapterCacheService _cacheService;
  final EpubRenderOptimizer
  _renderOptimizer; // Add EpubRenderOptimizer instance

  // 缓存已解析的EpubBook对象，避免重复解析
  final Map<String, EpubBook> _epubBookCache = {};

  // 内存缓存大小限制
  static const int _maxCacheSize = 3;

  EpubParserService({PreloadService? preloadService}) // Constructor injection
    : _cacheService = ChapterCacheService(),
      _renderOptimizer = EpubRenderOptimizer(
        preloadService,
      ); // Instantiate EpubRenderOptimizer

  /// 解析EPUB文件为书籍对象
  Future<Book> parseBook(File file) async {
    try {
      final epubBook = await _readEpubBook(file);

      final fileName = file.path.split('/').last;
      final bookName = epubBook.Title?.trim().isNotEmpty == true
          ? epubBook.Title!
          : fileName.replaceAll(RegExp(r'\.(epub|EPUB)$'), '');
      final author = epubBook.Author?.trim().isNotEmpty == true
          ? epubBook.Author!
          : '未知作者';

      // 提取描述信息
      String description = '';
      if (epubBook.Schema?.Package?.Metadata?.Description != null) {
        description = epubBook.Schema!.Package!.Metadata!.Description!;
        // 如果描述是HTML格式，提取纯文本
        if (description.contains('<')) {
          final doc = html_parser.parse(description);
          description = doc.body?.text ?? description;
        }
      }

      return Book(
        bookUrl: file.path,
        name: bookName,
        author: author,
        intro: description,
        originName: fileName,
        origin: BookType.localTag,
        type: BookType.text,
        coverUrl: await _extractCoverImage(epubBook, file.path),
      );
    } catch (e) {
      AppLogger.instance.debug('解析EPUB文件失败: $e');
      rethrow;
    }
  }

  /// 解析EPUB文件的章节列表
  ///
  /// 支持复杂的TOC结构和子章节
  Future<List<BookChapter>> parseChapters(File file) async {
    try {
      final epubBook = await _readEpubBook(file);
      final chapterList = <BookChapter>[];
      final epubChapterDataList = <EpubChapterData>[];

      // 获取目录引用
      final refs = epubBook.Chapters;

      if (refs == null || refs.isEmpty) {
        // 如果NCX文件解析失败，使用spine作为章节列表
        AppLogger.instance.debug('EPUB: NCX文件解析失败，使用spine作为章节列表');
        await _parseChaptersFromSpine(
          file,
          epubBook,
          chapterList,
          epubChapterDataList,
        );
      } else {
        // 解析首页内容（封面、扉页等）
        await _parseFirstPage(
          file,
          epubBook,
          refs,
          chapterList,
          epubChapterDataList,
        );

        // 递归解析目录
        await _parseMenu(
          file,
          epubBook,
          refs,
          chapterList,
          epubChapterDataList,
          0,
        );
      }

      // 设置章节索引
      for (int i = 0; i < chapterList.length; i++) {
        chapterList[i] = chapterList[i].copyWith(index: i);
      }

      return chapterList;
    } catch (e) {
      AppLogger.instance.debug('解析EPUB章节失败: $e');
      rethrow;
    }
  }

  /// 从Spine解析章节（当TOC不可用时）
  Future<void> _parseChaptersFromSpine(
    File file,
    EpubBook epubBook,
    List<BookChapter> chapterList,
    List<EpubChapterData> epubDataList,
  ) async {
    // EpubContent contains Html, Css, Images, Fonts, AllFiles properties
    final htmlContents = epubBook.Content?.Html?.values.toList();
    if (htmlContents == null || htmlContents.isEmpty) return;

    for (int i = 0; i < htmlContents.length; i++) {
      final content = htmlContents[i];

      // Only HTML content is in this collection - ContentType is enum, compare directly
      // Skip if not HTML (we already filtered for HTML in the collection)

      String title = content.FileName ?? '';
      if (title.isEmpty) {
        // 尝试从HTML中提取title
        try {
          final doc = html_parser.parse(content.Content!);
          final titleElement = doc.querySelector('title');
          title = titleElement?.text.trim() ?? '第${i + 1}章';
        } catch (e) {
          title = '第${i + 1}章';
        }
      }

      // 清洗章节标题中的装饰符号和特殊字符
      final rawTitle = i == 0 && title.isEmpty ? '封面' : title;
      final sanitizedTitle = BookMetadataSanitizer.sanitizeChapterTitle(
        rawTitle,
      );
      final chapter = BookChapter(
        bookUrl: file.path,
        url: '${file.path}#$i',
        title: sanitizedTitle.isNotEmpty ? sanitizedTitle : rawTitle,
        index: i,
      );

      final epubData = EpubChapterData(
        completeHref: content.FileName ?? '',
        resourceHref: content.FileName ?? '',
        fragmentId: null,
      );

      chapterList.add(chapter);
      epubDataList.add(epubData);
    }
  }

  /// 解析首页内容（封面、引言等）
  Future<void> _parseFirstPage(
    File file,
    EpubBook epubBook,
    List<EpubChapter> refs,
    List<BookChapter> chapterList,
    List<EpubChapterData> epubDataList,
  ) async {
    // EpubContent contains Html, Css, Images, Fonts, AllFiles properties
    final htmlContents = epubBook.Content?.Html?.values.toList();
    if (htmlContents == null || htmlContents.isEmpty || refs.isEmpty) return;

    final firstRef = refs.first;
    final firstRefHref = _getHrefWithoutFragment(firstRef.Anchor ?? '');

    for (final content in htmlContents) {
      // Content is already filtered for HTML, no need to check ContentType

      final contentHref = content.FileName ?? '';
      if (firstRefHref == contentHref) break;

      // 提取标题
      String title = content.FileName ?? '';
      if (title.isEmpty) {
        try {
          final doc = html_parser.parse(content.Content!);
          final titleElement = doc.querySelector('title');
          title = titleElement?.text.trim() ?? '--卷首--';
        } catch (e) {
          title = '--卷首--';
        }
      }

      // 清洗章节标题中的装饰符号和特殊字符
      final sanitizedTitle = BookMetadataSanitizer.sanitizeChapterTitle(title);
      final chapter = BookChapter(
        bookUrl: file.path,
        url: contentHref,
        title: sanitizedTitle.isNotEmpty ? sanitizedTitle : title,
        index: chapterList.length,
      );

      final fragmentId = _getFragmentId(contentHref);
      final epubData = EpubChapterData(
        completeHref: contentHref,
        resourceHref: _getHrefWithoutFragment(contentHref),
        fragmentId: fragmentId,
        startFragmentId: fragmentId,
      );

      // 设置上一章节的结束fragment
      if (epubDataList.isNotEmpty) {
        final lastData = epubDataList.last;
        epubDataList[epubDataList.length - 1] = lastData.copyWith(
          endFragmentId: fragmentId,
          nextUrl: contentHref,
        );
      }

      chapterList.add(chapter);
      epubDataList.add(epubData);
    }
  }

  /// 递归解析目录结构
  Future<void> _parseMenu(
    File file,
    EpubBook epubBook,
    List<EpubChapter> refs,
    List<BookChapter> chapterList,
    List<EpubChapterData> epubDataList,
    int level,
  ) async {
    for (final ref in refs) {
      final anchor = ref.Anchor ?? '';
      if (anchor.isEmpty) continue;

      // 清洗章节标题中的装饰符号和特殊字符
      final rawTitle = ref.Title ?? '未命名章节';
      final sanitizedTitle = BookMetadataSanitizer.sanitizeChapterTitle(
        rawTitle,
      );
      final chapter = BookChapter(
        bookUrl: file.path,
        url: anchor,
        title: sanitizedTitle.isNotEmpty ? sanitizedTitle : rawTitle,
        index: chapterList.length,
      );

      final fragmentId = _getFragmentId(anchor);
      final epubData = EpubChapterData(
        completeHref: anchor,
        resourceHref: _getHrefWithoutFragment(anchor),
        fragmentId: fragmentId,
        startFragmentId: fragmentId,
        level: level,
        isVolume: ref.SubChapters?.isNotEmpty ?? false,
      );

      // 设置上一章节的结束fragment和下一章URL
      if (epubDataList.isNotEmpty) {
        final lastData = epubDataList.last;
        epubDataList[epubDataList.length - 1] = lastData.copyWith(
          endFragmentId: fragmentId,
          nextUrl: anchor,
        );
      }

      chapterList.add(chapter);
      epubDataList.add(epubData);

      // 递归处理子章节
      if (ref.SubChapters != null && ref.SubChapters!.isNotEmpty) {
        await _parseMenu(
          file,
          epubBook,
          ref.SubChapters!,
          chapterList,
          epubDataList,
          level + 1,
        );
      }
    }
  }

  /// 获取章节内容
  ///
  /// 支持fragment截取和多资源合并
  /// [useDisplayFallback] 为 false 时，无法提取的正文返回空字符串。
  /// [useCache] 为 false 时，由调用方管理正文缓存。
  Future<String> getChapterContent(
    File file,
    BookChapter chapter,
    EpubConfig config, {
    bool useDisplayFallback = true,
    bool useCache = true,
  }) async {
    try {
      if (useCache) {
        final cachedContent = await _cacheService.getCachedChapterContent(
          chapter.bookUrl,
          chapter.index,
        );
        if (cachedContent != null) return cachedContent;
      }

      final epubBook = await _readEpubBook(file);
      final extracted = await _extractChapterContent(epubBook, chapter, config);

      if (extracted == null) return useDisplayFallback ? '章节内容未找到' : '';
      final (:content, :hasBody) = extracted;
      if (!hasBody && !useDisplayFallback) return '';
      if (useCache && hasBody) {
        final filePath = await _cacheService.getChapterCacheFilePath(
          chapter.bookUrl,
          chapter.index,
        );
        await File(filePath).writeAsString(content);
      }

      return content;
    } catch (e) {
      AppLogger.instance.debug('获取EPUB章节内容失败: $e');
      return useDisplayFallback ? '获取章节内容失败: $e' : '';
    }
  }

  /// 提取章节内容（核心逻辑）
  Future<({String content, bool hasBody})?> _extractChapterContent(
    EpubBook epubBook,
    BookChapter chapter,
    EpubConfig config,
  ) async {
    // EpubContent contains Html, Css, Images, Fonts, AllFiles properties
    final htmlContents = epubBook.Content?.Html?.values.toList();
    if (htmlContents == null || htmlContents.isEmpty) {
      return null;
    }

    // 解析URL获取资源href和fragment
    final currentHref = _getHrefWithoutFragment(chapter.url);
    final startFragment = _getFragmentId(chapter.url);

    // 当前实现仅提取当前资源内容，未解析chapter.variables中的nextUrl与endFragment

    final htmlElements = <dom.Element>[];

    for (final content in htmlContents) {
      // Content is already filtered for HTML in the collection

      final contentHref = content.FileName ?? '';
      if (currentHref != contentHref) continue;

      // 找到目标资源 - Content is already a String
      final htmlContent = content.Content!;
      final doc = html_parser.parse(htmlContent);
      final body = doc.body;

      if (body != null) {
        htmlElements.add(_processBodyElement(body, startFragment, null, config));
      }
      break;
    }

    if (htmlElements.isEmpty) {
      return null;
    }

    final StringBuffer buffer = StringBuffer();
    for (final dom.Element element in htmlElements) {
      buffer.writeln(element.outerHtml);
    }

    String finalContent = buffer.toString();

    // Apply lazy loading to images if enabled
    if (config.lazyLoadImages) {
      finalContent = _renderOptimizer.applyLazyLoadingToImages(finalContent);
    }

    final hasBody = htmlElements.any(
      (element) => element.children.isNotEmpty || element.text.trim().isNotEmpty,
    );
    return (content: finalContent, hasBody: hasBody);
  }

  /// 处理body元素（应用配置和过滤）
  dom.Element _processBodyElement(
    dom.Element body,
    String? startFragment,
    String? endFragment,
    EpubConfig config,
  ) {
    // 移除script和style标签
    body.querySelectorAll('script').forEach((e) => e.remove());
    body.querySelectorAll('style').forEach((e) => e.remove());

    // 根据配置移除特定标签
    if (config.removeHTags) {
      body
          .querySelectorAll('h1, h2, h3, h4, h5, h6')
          .forEach((e) => e.remove());
    }

    if (config.removeRuby) {
      body.querySelectorAll('rp, rt').forEach((e) => e.remove());
    }

    // 移除隐藏元素
    body.querySelectorAll('[style*="display:none"]').forEach((e) => e.remove());

    // 处理图片
    if (!config.showImages) {
      body.querySelectorAll('img').forEach((e) => e.remove());
    } else {
      _processImages(body, config);
    }

    // 清理重复封面
    final coverImages = body.querySelectorAll('img[src*="cover"]');
    if (coverImages.length > 1) {
      for (int i = 1; i < coverImages.length; i++) {
        coverImages[i].remove();
      }
    }

    return body;
  }

  /// 处理图片元素
  void _processImages(dom.Element body, EpubConfig config) {
    body.querySelectorAll('img').forEach((img) {
      // 清理多余属性，只保留src
      final src = img.attributes['src'];
      img.attributes.clear();
      if (src != null) {
        img.attributes['src'] = src;
      }

      // 设置最大宽度
      if (config.imageMaxWidthRatio < 1.0) {
        final maxWidth = (config.imageMaxWidthRatio * 100).toInt();
        img.attributes['style'] = 'max-width: $maxWidth%;';
      }
    });

    // 处理<image>标签（SVG）
    body.querySelectorAll('image').forEach((image) {
      final xlinkHref = image.attributes['xlink:href'];
      if (xlinkHref != null) {
        final img = dom.Element.tag('img');
        img.attributes['src'] = xlinkHref;
        image.replaceWith(img);
      }
    });
  }

  /// 提取封面图片
  Future<String?> _extractCoverImage(EpubBook epubBook, String bookPath) async {
    try {
      final img.Image? coverImage = epubBook.CoverImage;
      if (coverImage == null) {
        return null;
      }

      final cacheDir = await getTemporaryDirectory();
      final coversDir = Directory('${cacheDir.path}/epub_covers');
      if (!await coversDir.exists()) {
        await coversDir.create(recursive: true);
      }

      final baseName = bookPath.split(Platform.pathSeparator).last;
      final sanitizedName = baseName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final hashSegment = (bookPath.hashCode & 0x7fffffff).toString();
      final fileName =
          '${sanitizedName.isNotEmpty ? sanitizedName : 'epub'}_${hashSegment}_cover.png';
      final coverFile = File('${coversDir.path}/$fileName');

      final pngBytes = img.encodePng(coverImage);
      await coverFile.writeAsBytes(pngBytes, flush: true);
      return coverFile.path;
    } catch (e) {
      AppLogger.instance.debug('提取封面图片失败: $e');
      return null;
    }
  }

  /// 读取EPUB书籍（带缓存）
  Future<EpubBook> _readEpubBook(File file) async {
    final filePath = file.path;

    // 检查缓存
    if (_epubBookCache.containsKey(filePath)) {
      return _epubBookCache[filePath]!;
    }

    // 读取EPUB
    final bytes = await file.readAsBytes();
    final epubBook = await EpubReader.readBook(bytes);

    // 缓存管理
    if (_epubBookCache.length >= _maxCacheSize) {
      final firstKey = _epubBookCache.keys.first;
      _epubBookCache.remove(firstKey);
    }
    _epubBookCache[filePath] = epubBook;

    return epubBook;
  }

  /// 获取不带fragment的href
  String _getHrefWithoutFragment(String href) {
    final index = href.indexOf('#');
    return index >= 0 ? href.substring(0, index) : href;
  }

  /// 获取fragment ID
  String? _getFragmentId(String href) {
    final index = href.indexOf('#');
    if (index >= 0 && index < href.length - 1) {
      return href.substring(index + 1);
    }
    return null;
  }

  /// 清理缓存
  void clearCache() {
    _epubBookCache.clear();
  }

  /// 获取EPUB书籍元数据
  Future<Map<String, String>> getMetadata(File file) async {
    final epubBook = await _readEpubBook(file);
    final metadata = <String, String>{};

    metadata['title'] = epubBook.Title ?? '未知标题';
    metadata['author'] = epubBook.Author ?? '未知作者';

    if (epubBook.Schema?.Package?.Metadata != null) {
      final meta = epubBook.Schema!.Package!.Metadata!;

      if (meta.Publishers?.isNotEmpty == true) {
        metadata['publisher'] = meta.Publishers!.first;
      }
      if (meta.Languages?.isNotEmpty == true) {
        metadata['language'] = meta.Languages!.first;
      }
      if (meta.Description != null) {
        metadata['description'] = meta.Description!;
      }
    }

    return metadata;
  }
}
