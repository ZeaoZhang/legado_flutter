import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;
import 'package:archive/archive.dart';

/// Book export configuration
class ExportConfig {
  final String outputPath;
  final ExportType type;
  final int epubSize;
  final String? epubScope;
  final bool includeImages;
  final String? customTemplate;
  final bool useReplace;
  final bool exportToWebDav;
  final bool parallelExport;
  final String charset;
  final bool includeChapterName;

  const ExportConfig({
    required this.outputPath,
    required this.type,
    this.epubSize = 1,
    this.epubScope,
    this.includeImages = true,
    this.customTemplate,
    this.useReplace = true,
    this.exportToWebDav = false,
    this.parallelExport = true,
    this.charset = 'UTF-8',
    this.includeChapterName = true,
  });

  Map<String, dynamic> toJson() {
    return {
      'outputPath': outputPath,
      'type': type.name,
      'epubSize': epubSize,
      'epubScope': epubScope,
      'includeImages': includeImages,
      'customTemplate': customTemplate,
    };
  }

  factory ExportConfig.fromJson(Map<String, dynamic> json) {
    return ExportConfig(
      outputPath: json['outputPath'],
      type: ExportType.values.firstWhere((e) => e.name == json['type']),
      epubSize: json['epubSize'] ?? 1,
      epubScope: json['epubScope'],
      includeImages: json['includeImages'] ?? true,
      customTemplate: json['customTemplate'],
    );
  }
}

/// Export format types
enum ExportType { txt, epub, pdf, html, json }

/// Export progress information
class ExportProgress {
  final String bookId;
  final String bookTitle;
  final int currentChapter;
  final int totalChapters;
  final int percentage;
  final String status;
  final String? error;

  const ExportProgress({
    required this.bookId,
    required this.bookTitle,
    required this.currentChapter,
    required this.totalChapters,
    required this.percentage,
    required this.status,
    this.error,
  });

  Map<String, dynamic> toJson() {
    return {
      'bookId': bookId,
      'bookTitle': bookTitle,
      'currentChapter': currentChapter,
      'totalChapters': totalChapters,
      'percentage': percentage,
      'status': status,
      'error': error,
    };
  }
}

/// Book export service for multiple format support
class BookExportService extends ChangeNotifier {
  static const String _exportDir = 'exports';

  final Map<String, ExportProgress> _exportProgress = {};
  final Map<String, StreamController<ExportProgress>> _progressControllers = {};
  final Set<String> _activeExports = {};

  Map<String, ExportProgress> get exportProgress =>
      Map.unmodifiable(_exportProgress);
  bool isExporting(String bookId) => _activeExports.contains(bookId);

  /// Start book export with progress tracking
  Future<String> exportBook({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    Function(ExportProgress)? onProgress,
  }) async {
    if (_activeExports.contains(bookId)) {
      throw StateError('Book $bookId is already being exported');
    }

    _activeExports.add(bookId);
    final controller = StreamController<ExportProgress>.broadcast();
    _progressControllers[bookId] = controller;

    try {
      // Listen to progress updates
      controller.stream.listen((progress) {
        _exportProgress[bookId] = progress;
        onProgress?.call(progress);
        notifyListeners();
      });

      // Start export process
      final outputPath = await _performExport(
        bookId: bookId,
        bookTitle: bookTitle,
        chapters: chapters,
        config: config,
        progressController: controller,
      );

      // Mark as completed
      final finalProgress = ExportProgress(
        bookId: bookId,
        bookTitle: bookTitle,
        currentChapter: chapters.length,
        totalChapters: chapters.length,
        percentage: 100,
        status: 'completed',
      );
      controller.add(finalProgress);

      return outputPath;
    } catch (e) {
      // Mark as failed
      final errorProgress = ExportProgress(
        bookId: bookId,
        bookTitle: bookTitle,
        currentChapter: 0,
        totalChapters: chapters.length,
        percentage: 0,
        status: 'failed',
        error: e.toString(),
      );
      controller.add(errorProgress);
      rethrow;
    } finally {
      _activeExports.remove(bookId);
      await controller.close();
      _progressControllers.remove(bookId);

      // Clean up progress after a delay
      Timer(const Duration(minutes: 5), () {
        _exportProgress.remove(bookId);
        notifyListeners();
      });
    }
  }

  /// Cancel ongoing export
  Future<void> cancelExport(String bookId) async {
    if (!_activeExports.contains(bookId)) return;

    _activeExports.remove(bookId);
    final controller = _progressControllers.remove(bookId);
    await controller?.close();
    _exportProgress.remove(bookId);
    notifyListeners();
  }

  /// Perform the actual export based on type
  Future<String> _performExport({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required StreamController<ExportProgress> progressController,
  }) async {
    final sanitizedTitle = _sanitizeFileName(bookTitle);
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    switch (config.type) {
      case ExportType.txt:
        return await _exportToTxt(
          bookId: bookId,
          bookTitle: bookTitle,
          chapters: chapters,
          outputPath: path.join(
            config.outputPath,
            _exportDir,
            '$sanitizedTitle-$timestamp.txt',
          ),
          progressController: progressController,
        );

      case ExportType.epub:
        return await _exportToEpub(
          bookId: bookId,
          bookTitle: bookTitle,
          chapters: chapters,
          config: config,
          outputPath: path.join(
            config.outputPath,
            _exportDir,
            '$sanitizedTitle-$timestamp.epub',
          ),
          progressController: progressController,
        );

      case ExportType.html:
        return await _exportToHtml(
          bookId: bookId,
          bookTitle: bookTitle,
          chapters: chapters,
          config: config,
          outputPath: path.join(
            config.outputPath,
            _exportDir,
            '$sanitizedTitle-$timestamp.html',
          ),
          progressController: progressController,
        );

      case ExportType.json:
        return await _exportToJson(
          bookId: bookId,
          bookTitle: bookTitle,
          chapters: chapters,
          outputPath: path.join(
            config.outputPath,
            _exportDir,
            '$sanitizedTitle-$timestamp.json',
          ),
          progressController: progressController,
        );

      case ExportType.pdf:
        return await _exportToPdf(
          bookId: bookId,
          bookTitle: bookTitle,
          chapters: chapters,
          config: config,
          outputPath: path.join(
            config.outputPath,
            _exportDir,
            '$sanitizedTitle-$timestamp.pdf',
          ),
          progressController: progressController,
        );
    }
  }

  /// Export to TXT format
  Future<String> _exportToTxt({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required String outputPath,
    required StreamController<ExportProgress> progressController,
  }) async {
    final file = File(outputPath);
    await file.parent.create(recursive: true);

    final sink = file.openWrite(encoding: utf8);

    try {
      // Write book title
      sink.writeln(bookTitle);
      sink.writeln('=' * bookTitle.length);
      sink.writeln();

      for (int i = 0; i < chapters.length; i++) {
        final chapter = chapters[i];
        final chapterTitle = chapter['title'] ?? 'Chapter ${i + 1}';
        final chapterContent = chapter['content'] ?? '';

        // Write chapter
        sink.writeln(chapterTitle);
        sink.writeln('-' * chapterTitle.length);
        sink.writeln();
        sink.writeln(chapterContent);
        sink.writeln();
        sink.writeln();

        // Update progress
        final progress = ExportProgress(
          bookId: bookId,
          bookTitle: bookTitle,
          currentChapter: i + 1,
          totalChapters: chapters.length,
          percentage: ((i + 1) / chapters.length * 100).round(),
          status: 'exporting',
        );
        progressController.add(progress);
      }

      return outputPath;
    } finally {
      await sink.close();
    }
  }

  /// Export to EPUB format
  Future<String> _exportToEpub({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required String outputPath,
    required StreamController<ExportProgress> progressController,
  }) async {
    // For EPUB export, we would use a library like epub_writer
    // This is a simplified implementation focusing on structure

    final file = File(outputPath);
    await file.parent.create(recursive: true);

    final archive = Archive();

    // Create EPUB structure
    _addEpubMimeType(archive);
    _addEpubContainer(archive);
    await _addEpubContent(
      archive: archive,
      bookId: bookId,
      bookTitle: bookTitle,
      chapters: chapters,
      config: config,
      progressController: progressController,
    );

    // Write EPUB file
    final encoder = ZipEncoder();
    final zipData = encoder.encode(archive);
    await file.writeAsBytes(zipData!);

    return outputPath;
  }

  /// Export to HTML format
  Future<String> _exportToHtml({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required String outputPath,
    required StreamController<ExportProgress> progressController,
  }) async {
    final file = File(outputPath);
    await file.parent.create(recursive: true);

    final sink = file.openWrite(encoding: utf8);

    try {
      // HTML header
      sink.writeln('<!DOCTYPE html>');
      sink.writeln('<html lang="zh">');
      sink.writeln('<head>');
      sink.writeln('  <meta charset="UTF-8">');
      sink.writeln(
        '  <meta name="viewport" content="width=device-width, initial-scale=1.0">',
      );
      sink.writeln('  <title>$bookTitle</title>');
      sink.writeln('  <style>');
      sink.writeln(_getDefaultHtmlStyles(config));
      sink.writeln('  </style>');
      sink.writeln('</head>');
      sink.writeln('<body>');
      sink.writeln('  <div class="book">');
      sink.writeln('    <h1 class="book-title">$bookTitle</h1>');

      // Add table of contents
      sink.writeln('    <div class="toc">');
      sink.writeln('      <h2>目录</h2>');
      sink.writeln('      <ul>');
      for (int i = 0; i < chapters.length; i++) {
        final chapterTitle = chapters[i]['title'] ?? 'Chapter ${i + 1}';
        sink.writeln(
          '        <li><a href="#chapter-$i">$chapterTitle</a></li>',
        );
      }
      sink.writeln('      </ul>');
      sink.writeln('    </div>');

      // Add chapters
      for (int i = 0; i < chapters.length; i++) {
        final chapter = chapters[i];
        final chapterTitle = chapter['title'] ?? 'Chapter ${i + 1}';
        final chapterContent = chapter['content'] ?? '';

        sink.writeln('    <div class="chapter" id="chapter-$i">');
        sink.writeln('      <h2 class="chapter-title">$chapterTitle</h2>');
        sink.writeln('      <div class="chapter-content">');

        // Convert plain text to HTML paragraphs
        final paragraphs = chapterContent.split('\n\n');
        for (final paragraph in paragraphs) {
          if (paragraph.trim().isNotEmpty) {
            sink.writeln('        <p>${_escapeHtml(paragraph.trim())}</p>');
          }
        }

        sink.writeln('      </div>');
        sink.writeln('    </div>');

        // Update progress
        final progress = ExportProgress(
          bookId: bookId,
          bookTitle: bookTitle,
          currentChapter: i + 1,
          totalChapters: chapters.length,
          percentage: ((i + 1) / chapters.length * 100).round(),
          status: 'exporting',
        );
        progressController.add(progress);
      }

      sink.writeln('  </div>');
      sink.writeln('</body>');
      sink.writeln('</html>');

      return outputPath;
    } finally {
      await sink.close();
    }
  }

  /// Export to JSON format
  Future<String> _exportToJson({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required String outputPath,
    required StreamController<ExportProgress> progressController,
  }) async {
    final file = File(outputPath);
    await file.parent.create(recursive: true);

    final bookData = {
      'id': bookId,
      'title': bookTitle,
      'exportDate': DateTime.now().toIso8601String(),
      'totalChapters': chapters.length,
      'chapters': chapters,
    };

    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(bookData),
      encoding: utf8,
    );

    // Simulate progress for JSON export
    final progress = ExportProgress(
      bookId: bookId,
      bookTitle: bookTitle,
      currentChapter: chapters.length,
      totalChapters: chapters.length,
      percentage: 100,
      status: 'exporting',
    );
    progressController.add(progress);

    return outputPath;
  }

  /// Export to PDF format (placeholder implementation)
  Future<String> _exportToPdf({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required String outputPath,
    required StreamController<ExportProgress> progressController,
  }) async {
    throw UnsupportedError('PDF export is not available in this build');
  }

  /// Helper methods for EPUB creation
  void _addEpubMimeType(Archive archive) {
    final mimetypeFile = ArchiveFile(
      'mimetype',
      20,
      utf8.encode('application/epub+zip'),
    );
    archive.addFile(mimetypeFile);
  }

  void _addEpubContainer(Archive archive) {
    const containerXml = '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';

    final containerFile = ArchiveFile(
      'META-INF/container.xml',
      containerXml.length,
      utf8.encode(containerXml),
    );
    archive.addFile(containerFile);
  }

  Future<void> _addEpubContent({
    required Archive archive,
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required StreamController<ExportProgress> progressController,
  }) async {
    // Add content.opf
    final contentOpf = _generateContentOpf(bookTitle, chapters);
    final contentOpfFile = ArchiveFile(
      'OEBPS/content.opf',
      contentOpf.length,
      utf8.encode(contentOpf),
    );
    archive.addFile(contentOpfFile);

    // Add toc.ncx
    final tocNcx = _generateTocNcx(bookTitle, chapters);
    final tocNcxFile = ArchiveFile(
      'OEBPS/toc.ncx',
      tocNcx.length,
      utf8.encode(tocNcx),
    );
    archive.addFile(tocNcxFile);

    // Add chapter HTML files
    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final chapterHtml = _generateChapterHtml(chapter, i);
      final chapterFile = ArchiveFile(
        'OEBPS/chapter$i.xhtml',
        chapterHtml.length,
        utf8.encode(chapterHtml),
      );
      archive.addFile(chapterFile);

      // Update progress
      final progress = ExportProgress(
        bookId: bookId,
        bookTitle: bookTitle,
        currentChapter: i + 1,
        totalChapters: chapters.length,
        percentage: ((i + 1) / chapters.length * 100).round(),
        status: 'exporting',
      );
      progressController.add(progress);
    }
  }

  String _generateContentOpf(
    String bookTitle,
    List<Map<String, dynamic>> chapters,
  ) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln(
      '<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="2.0">',
    );
    buffer.writeln('  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">');
    buffer.writeln('    <dc:title>$bookTitle</dc:title>');
    buffer.writeln(
      '    <dc:identifier id="bookid">${DateTime.now().millisecondsSinceEpoch}</dc:identifier>',
    );
    buffer.writeln('    <dc:language>zh</dc:language>');
    buffer.writeln('  </metadata>');
    buffer.writeln('  <manifest>');
    buffer.writeln(
      '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
    );

    for (int i = 0; i < chapters.length; i++) {
      buffer.writeln(
        '    <item id="chapter$i" href="chapter$i.xhtml" media-type="application/xhtml+xml"/>',
      );
    }

    buffer.writeln('  </manifest>');
    buffer.writeln('  <spine toc="ncx">');

    for (int i = 0; i < chapters.length; i++) {
      buffer.writeln('    <itemref idref="chapter$i"/>');
    }

    buffer.writeln('  </spine>');
    buffer.writeln('</package>');

    return buffer.toString();
  }

  String _generateTocNcx(
    String bookTitle,
    List<Map<String, dynamic>> chapters,
  ) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln(
      '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">',
    );
    buffer.writeln('  <head>');
    buffer.writeln(
      '    <meta name="dtb:uid" content="${DateTime.now().millisecondsSinceEpoch}"/>',
    );
    buffer.writeln('    <meta name="dtb:depth" content="1"/>');
    buffer.writeln('    <meta name="dtb:totalPageCount" content="0"/>');
    buffer.writeln('    <meta name="dtb:maxPageNumber" content="0"/>');
    buffer.writeln('  </head>');
    buffer.writeln('  <docTitle><text>$bookTitle</text></docTitle>');
    buffer.writeln('  <navMap>');

    for (int i = 0; i < chapters.length; i++) {
      final chapterTitle = chapters[i]['title'] ?? 'Chapter ${i + 1}';
      buffer.writeln('    <navPoint id="navpoint-$i" playOrder="${i + 1}">');
      buffer.writeln('      <navLabel><text>$chapterTitle</text></navLabel>');
      buffer.writeln('      <content src="chapter$i.xhtml"/>');
      buffer.writeln('    </navPoint>');
    }

    buffer.writeln('  </navMap>');
    buffer.writeln('</ncx>');

    return buffer.toString();
  }

  String _generateChapterHtml(Map<String, dynamic> chapter, int index) {
    final title = chapter['title'] ?? 'Chapter ${index + 1}';
    final content = chapter['content'] ?? '';

    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln(
      '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">',
    );
    buffer.writeln('<html xmlns="http://www.w3.org/1999/xhtml">');
    buffer.writeln('<head>');
    buffer.writeln('  <title>$title</title>');
    buffer.writeln(
      '  <meta http-equiv="Content-Type" content="text/html; charset=utf-8"/>',
    );
    buffer.writeln('</head>');
    buffer.writeln('<body>');
    buffer.writeln('  <h1>$title</h1>');

    // Convert content to HTML paragraphs
    final paragraphs = content.split('\n\n');
    for (final paragraph in paragraphs) {
      if (paragraph.trim().isNotEmpty) {
        buffer.writeln('  <p>${_escapeHtml(paragraph.trim())}</p>');
      }
    }

    buffer.writeln('</body>');
    buffer.writeln('</html>');

    return buffer.toString();
  }

  String _getDefaultHtmlStyles(ExportConfig config) {
    return '''
    body {
      font-family: 'Times New Roman', serif;
      font-size: 16px;
      line-height: 1.6;
      max-width: 800px;
      margin: 0 auto;
      padding: 20px;
      background-color: #ffffff;
      color: #333333;
    }

    .book-title {
      text-align: center;
      font-size: 2.5em;
      margin-bottom: 1em;
      border-bottom: 2px solid #333;
      padding-bottom: 0.5em;
    }

    .toc {
      margin-bottom: 2em;
      padding: 1em;
      background-color: #f8f8f8;
      border-left: 4px solid #333;
    }

    .toc h2 {
      margin-top: 0;
      color: #555;
    }

    .toc ul {
      list-style-type: none;
      padding-left: 0;
    }

    .toc li {
      margin: 0.5em 0;
    }

    .toc a {
      text-decoration: none;
      color: #0066cc;
    }

    .toc a:hover {
      text-decoration: underline;
    }

    .chapter {
      margin-bottom: 3em;
      page-break-before: always;
    }

    .chapter-title {
      font-size: 1.8em;
      margin-bottom: 1em;
      border-bottom: 1px solid #ccc;
      padding-bottom: 0.3em;
    }

    .chapter-content p {
      text-align: justify;
      margin-bottom: 1em;
      text-indent: 2em;
    }

    @media print {
      body {
        font-size: 12pt;
        max-width: none;
      }

      .chapter {
        page-break-before: always;
      }

      .toc {
        page-break-after: always;
      }
    }
    ''';
  }

  String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#x27;');
  }

  String _sanitizeFileName(String fileName) {
    return fileName
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
  }

  @override
  void dispose() {
    for (final controller in _progressControllers.values) {
      controller.close();
    }
    _progressControllers.clear();
    _exportProgress.clear();
    _activeExports.clear();
    super.dispose();
  }
}

/// Custom exporter for splitting large books into multiple EPUB files
class CustomBookExporter {
  static const String _exportDir = 'exports';
  final String scope;
  final int size;
  final WebDavService _webDavService = WebDavService();
  final Dio _dio = Dio();

  CustomBookExporter({required this.scope, required this.size});

  /// Export book with custom scope and splitting
  Future<List<String>> export({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    Function(ExportProgress)? onProgress,
  }) async {
    final parsedScope = parseScope(scope, chapters.length);
    if (parsedScope.isEmpty) {
      throw ArgumentError('Invalid scope: $scope');
    }

    final filteredChapters = chapters
        .asMap()
        .entries
        .where((entry) => parsedScope.contains(entry.key))
        .map((entry) => entry.value)
        .toList();

    if (filteredChapters.isEmpty) {
      throw StateError('No chapters selected for export');
    }

    final numEpubs = calculateNumberOfEpubs(filteredChapters.length, size);
    final outputPaths = <String>[];

    for (int i = 0; i < numEpubs; i++) {
      final startIndex = i * size;
      final endIndex = (startIndex + size).clamp(0, filteredChapters.length);
      final chapterSlice = filteredChapters.sublist(startIndex, endIndex);

      final sanitizedTitle = sanitizeFileName(bookTitle);
      final epubPath = path.join(
        config.outputPath,
        '$sanitizedTitle-${i + 1}.epub',
      );

      await _exportSingleEpub(
        bookId: bookId,
        bookTitle: '$bookTitle (${i + 1}/$numEpubs)',
        chapters: chapterSlice,
        config: config,
        outputPath: epubPath,
        partIndex: i,
        totalParts: numEpubs,
        onProgress: onProgress,
      );

      outputPaths.add(epubPath);
    }

    return outputPaths;
  }

  /// Export a single EPUB file
  Future<void> _exportSingleEpub({
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required String outputPath,
    required int partIndex,
    required int totalParts,
    Function(ExportProgress)? onProgress,
  }) async {
    final file = File(outputPath);
    await file.parent.create(recursive: true);

    final archive = Archive();

    // Create EPUB structure
    _addEpubMimeType(archive);
    _addEpubContainer(archive);

    // Add content
    await _addEpubContentForPart(
      archive: archive,
      bookId: bookId,
      bookTitle: bookTitle,
      chapters: chapters,
      config: config,
      partIndex: partIndex,
      totalParts: totalParts,
      onProgress: onProgress,
    );

    // Write EPUB file
    final encoder = ZipEncoder();
    final zipData = encoder.encode(archive);
    await file.writeAsBytes(zipData!);

    // Upload to WebDAV if configured
    if (config.exportToWebDav) {
      await _uploadToWebDav(file);
    }
  }

  /// Add EPUB content for a specific part
  Future<void> _addEpubContentForPart({
    required Archive archive,
    required String bookId,
    required String bookTitle,
    required List<Map<String, dynamic>> chapters,
    required ExportConfig config,
    required int partIndex,
    required int totalParts,
    Function(ExportProgress)? onProgress,
  }) async {
    // Add content.opf
    final contentOpf = generatePartContentOpf(
      bookTitle,
      chapters,
      partIndex,
      totalParts,
    );
    final contentOpfFile = ArchiveFile(
      'OEBPS/content.opf',
      contentOpf.length,
      utf8.encode(contentOpf),
    );
    archive.addFile(contentOpfFile);

    // Add toc.ncx
    final tocNcx = generatePartTocNcx(
      bookTitle,
      chapters,
      partIndex,
      totalParts,
    );
    final tocNcxFile = ArchiveFile(
      'OEBPS/toc.ncx',
      tocNcx.length,
      utf8.encode(tocNcx),
    );
    archive.addFile(tocNcxFile);

    // Add default CSS
    final css = getDefaultEpubCSS();
    final cssFile = ArchiveFile(
      'OEBPS/styles.css',
      css.length,
      utf8.encode(css),
    );
    archive.addFile(cssFile);

    // Add chapter HTML files
    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final chapterHtml = generateChapterHtml(chapter, i, config);
      final chapterFile = ArchiveFile(
        'OEBPS/chapter$i.xhtml',
        chapterHtml.length,
        utf8.encode(chapterHtml),
      );
      archive.addFile(chapterFile);

      // Update progress
      if (onProgress != null) {
        final overallProgress =
            (partIndex * chapters.length + i + 1) /
            (totalParts * chapters.length);
        final progress = ExportProgress(
          bookId: bookId,
          bookTitle: bookTitle,
          currentChapter: partIndex * chapters.length + i + 1,
          totalChapters: totalParts * chapters.length,
          percentage: (overallProgress * 100).round(),
          status: 'exporting',
        );
        onProgress(progress);
      }

      // Handle images if enabled
      if (config.includeImages) {
        await _addChapterImages(archive, chapter, i);
      }
    }
  }

  /// Parse scope string into chapter indices
  @visibleForTesting
  Set<int> parseScope(String scope, int maxChapters) {
    final result = <int>{};
    final ranges = scope.split(',');

    for (final range in ranges) {
      final trimmed = range.trim();
      if (trimmed.contains('-')) {
        final parts = trimmed.split('-');
        if (parts.length == 2) {
          final start = int.tryParse(parts[0].trim());
          final end = int.tryParse(parts[1].trim());
          if (start != null && end != null && start <= end) {
            for (int i = start - 1; i < end && i < maxChapters; i++) {
              if (i >= 0) result.add(i);
            }
          }
        }
      } else {
        final index = int.tryParse(trimmed);
        if (index != null && index > 0 && index <= maxChapters) {
          result.add(index - 1);
        }
      }
    }

    return result;
  }

  /// Calculate number of EPUB files needed
  @visibleForTesting
  int calculateNumberOfEpubs(int totalChapters, int chaptersPerEpub) {
    return (totalChapters / chaptersPerEpub).ceil();
  }

  /// Generate content.opf for a part
  @visibleForTesting
  String generatePartContentOpf(
    String bookTitle,
    List<Map<String, dynamic>> chapters,
    int partIndex,
    int totalParts,
  ) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln(
      '<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="2.0">',
    );
    buffer.writeln('  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">');
    buffer.writeln('    <dc:title>$bookTitle</dc:title>');
    buffer.writeln(
      '    <dc:identifier id="bookid">${DateTime.now().millisecondsSinceEpoch}-$partIndex</dc:identifier>',
    );
    buffer.writeln('    <dc:language>zh</dc:language>');
    buffer.writeln('    <meta name="cover" content="cover"/>');
    buffer.writeln('  </metadata>');
    buffer.writeln('  <manifest>');
    buffer.writeln(
      '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
    );
    buffer.writeln(
      '    <item id="css" href="styles.css" media-type="text/css"/>',
    );

    for (int i = 0; i < chapters.length; i++) {
      buffer.writeln(
        '    <item id="chapter$i" href="chapter$i.xhtml" media-type="application/xhtml+xml"/>',
      );
    }

    buffer.writeln('  </manifest>');
    buffer.writeln('  <spine toc="ncx">');

    for (int i = 0; i < chapters.length; i++) {
      buffer.writeln('    <itemref idref="chapter$i"/>');
    }

    buffer.writeln('  </spine>');
    buffer.writeln('</package>');

    return buffer.toString();
  }

  /// Generate toc.ncx for a part
  @visibleForTesting
  String generatePartTocNcx(
    String bookTitle,
    List<Map<String, dynamic>> chapters,
    int partIndex,
    int totalParts,
  ) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln(
      '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">',
    );
    buffer.writeln('  <head>');
    buffer.writeln(
      '    <meta name="dtb:uid" content="${DateTime.now().millisecondsSinceEpoch}-$partIndex"/>',
    );
    buffer.writeln('    <meta name="dtb:depth" content="1"/>');
    buffer.writeln('    <meta name="dtb:totalPageCount" content="0"/>');
    buffer.writeln('    <meta name="dtb:maxPageNumber" content="0"/>');
    buffer.writeln('  </head>');
    buffer.writeln('  <docTitle><text>$bookTitle</text></docTitle>');
    buffer.writeln('  <navMap>');

    for (int i = 0; i < chapters.length; i++) {
      final chapterTitle = chapters[i]['title'] ?? 'Chapter ${i + 1}';
      buffer.writeln('    <navPoint id="navpoint-$i" playOrder="${i + 1}">');
      buffer.writeln('      <navLabel><text>$chapterTitle</text></navLabel>');
      buffer.writeln('      <content src="chapter$i.xhtml"/>');
      buffer.writeln('    </navPoint>');
    }

    buffer.writeln('  </navMap>');
    buffer.writeln('</ncx>');

    return buffer.toString();
  }

  /// Generate enhanced chapter HTML with better formatting
  @visibleForTesting
  String generateChapterHtml(
    Map<String, dynamic> chapter,
    int index,
    ExportConfig config,
  ) {
    final title = chapter['title'] ?? 'Chapter ${index + 1}';
    final content = chapter['content'] ?? '';

    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln(
      '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">',
    );
    buffer.writeln('<html xmlns="http://www.w3.org/1999/xhtml">');
    buffer.writeln('<head>');
    buffer.writeln('  <title>$title</title>');
    buffer.writeln(
      '  <meta http-equiv="Content-Type" content="text/html; charset=${config.charset}"/>',
    );
    buffer.writeln(
      '  <link rel="stylesheet" type="text/css" href="styles.css"/>',
    );
    buffer.writeln('</head>');
    buffer.writeln('<body>');

    if (config.includeChapterName) {
      buffer.writeln('  <h1 class="chapter-title">$title</h1>');
    }

    buffer.writeln('  <div class="chapter-content">');

    // Process content with better paragraph handling
    final processedContent = processChapterContent(content, config);
    buffer.writeln(processedContent);

    buffer.writeln('  </div>');
    buffer.writeln('</body>');
    buffer.writeln('</html>');

    return buffer.toString();
  }

  /// Process chapter content with advanced formatting
  @visibleForTesting
  String processChapterContent(String content, ExportConfig config) {
    final buffer = StringBuffer();
    final lines = content.split('\n');

    for (final line in lines) {
      final trimmedLine = line.trim();
      if (trimmedLine.isEmpty) {
        buffer.writeln('    <p class="empty-line">&nbsp;</p>');
      } else {
        final escapedLine = escapeHtml(trimmedLine);
        // Handle dialogue and special formatting
        if (trimmedLine.startsWith('"') || trimmedLine.startsWith('"')) {
          buffer.writeln('    <p class="dialogue">$escapedLine</p>');
        } else if (trimmedLine.length < 50 &&
            !trimmedLine.contains('。') &&
            !trimmedLine.contains('.')) {
          buffer.writeln('    <p class="short-line">$escapedLine</p>');
        } else {
          buffer.writeln('    <p class="normal">$escapedLine</p>');
        }
      }
    }

    return buffer.toString();
  }

  /// Add chapter images to archive
  Future<void> _addChapterImages(
    Archive archive,
    Map<String, dynamic> chapter,
    int chapterIndex,
  ) async {
    final content = chapter['content']?.toString();
    if (content == null || content.isEmpty) {
      return;
    }

    final imageUrls = <String>{};
    // 使用双引号包裹的 raw string 来避免单引号转义问题
    final imgTagRegex = RegExp(
      r'<img[^>]+src=["'
      "'"
      r']([^"'
      "'"
      r']+)["'
      "'"
      r']',
      caseSensitive: false,
    );
    final srcRegex = RegExp(
      r'src=["'
      "'"
      r']([^"'
      "'"
      r']+)["'
      "'"
      r']',
      caseSensitive: false,
    );

    for (final match in imgTagRegex.allMatches(content)) {
      final url = match.group(1)?.trim();
      if (url != null && url.isNotEmpty) {
        imageUrls.add(url);
      }
    }

    for (final match in srcRegex.allMatches(content)) {
      final url = match.group(1)?.trim();
      if (url != null && url.isNotEmpty) {
        imageUrls.add(url);
      }
    }

    if (imageUrls.isEmpty) {
      return;
    }

    final tempDir = await Directory.systemTemp.createTemp('legado_epub_img');

    try {
      var imageIndex = 0;
      for (final imageUrl in imageUrls) {
        final normalizedUrl = imageUrl.trim();
        if (normalizedUrl.isEmpty) continue;

        final uri = Uri.tryParse(normalizedUrl);
        if (uri == null || !uri.hasScheme || !(uri.scheme.startsWith('http'))) {
          AppLogger.instance.debug('跳过非 HTTP 图片地址: $normalizedUrl');
          continue;
        }

        try {
          final response = await _dio.get<List<int>>(
            normalizedUrl,
            options: Options(responseType: ResponseType.bytes),
          );
          final data = response.data;
          if (data == null || data.isEmpty) {
            AppLogger.instance.debug('图片无内容: $normalizedUrl');
            continue;
          }

          final bytes = Uint8List.fromList(data);

          var extension = path.extension(uri.path);
          if (extension.isEmpty) {
            extension = '.img';
          }

          final tempFile = File(
            path.join(
              tempDir.path,
              'chapter${chapterIndex}_image$imageIndex$extension',
            ),
          );
          await tempFile.writeAsBytes(bytes, flush: true);

          final archivePath =
              'OEBPS/images/chapter${chapterIndex}_image$imageIndex$extension';

          final archiveFile = ArchiveFile(archivePath, bytes.length, bytes);
          archive.addFile(archiveFile);

          imageIndex++;
        } catch (e, stackTrace) {
          AppLogger.instance.error('下载章节图片失败: $normalizedUrl', e, stackTrace);
        }
      }
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Get default EPUB CSS
  @visibleForTesting
  String getDefaultEpubCSS() {
    return '''
body {
  font-family: "Times New Roman", "SimSun", serif;
  font-size: 16px;
  line-height: 1.8;
  margin: 20px;
  color: #333;
  background-color: #fff;
}

.chapter-title {
  font-size: 24px;
  font-weight: bold;
  text-align: center;
  margin: 30px 0;
  border-bottom: 2px solid #333;
  padding-bottom: 10px;
}

.chapter-content {
  text-align: justify;
  word-break: break-word;
}

.normal {
  text-indent: 2em;
  margin: 0.5em 0;
}

.dialogue {
  text-indent: 2em;
  margin: 0.5em 0;
  font-style: italic;
}

.short-line {
  text-align: center;
  margin: 1em 0;
  font-weight: bold;
}

.empty-line {
  height: 1em;
  margin: 0;
}

@page {
  margin: 1cm;
}
''';
  }

  /// Upload to WebDAV
  Future<void> _uploadToWebDav(File file) async {
    AppLogger.instance.debug('准备上传到 WebDAV: ${file.path}');

    if (!await file.exists()) {
      throw StateError('待上传文件不存在: ${file.path}');
    }

    await _webDavService.init();
    if (!_webDavService.isConfigured) {
      throw StateError('WebDAV 服务尚未配置，无法上传');
    }

    try {
      final bytes = await file.readAsBytes();
      final remoteFileName = path.basename(file.path);
      final remotePath = path
          .join(_exportDir, remoteFileName)
          .replaceAll('\\', '/');

      await _webDavService.upload(remotePath, Uint8List.fromList(bytes));

      AppLogger.instance.info('WebDAV 上传成功: $remotePath');
    } catch (e, stackTrace) {
      AppLogger.instance.error('上传文件到 WebDAV 失败: ${file.path}', e, stackTrace);
      rethrow;
    }
  }

  @visibleForTesting
  String sanitizeFileName(String fileName) {
    return fileName
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim()
        .replaceAll(
          RegExp(r'^_+|_+$'),
          '',
        ); // Remove leading/trailing underscores
  }

  @visibleForTesting
  String escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#x27;');
  }

  void _addEpubMimeType(Archive archive) {
    final mimetypeFile = ArchiveFile(
      'mimetype',
      20,
      utf8.encode('application/epub+zip'),
    );
    archive.addFile(mimetypeFile);
  }

  void _addEpubContainer(Archive archive) {
    const containerXml = '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';

    final containerFile = ArchiveFile(
      'META-INF/container.xml',
      containerXml.length,
      utf8.encode(containerXml),
    );
    archive.addFile(containerFile);
  }
}

/// Export utilities for common operations
class ExportUtils {
  /// Get default export directory path
  static Future<String> getDefaultExportPath() async {
    // This would typically use path_provider to get the documents directory
    // For now, return a placeholder path
    return '/storage/emulated/0/Documents/LegadoExports';
  }

  /// Get available export formats
  static List<ExportType> getAvailableFormats() {
    return [
      ExportType.txt,
      ExportType.epub,
      ExportType.html,
      ExportType.json,
      // ExportType.pdf, // Uncomment when PDF support is implemented
    ];
  }

  /// Get format description
  static String getFormatDescription(ExportType type) {
    switch (type) {
      case ExportType.txt:
        return '纯文本格式，适合简单阅读';
      case ExportType.epub:
        return 'EPUB电子书格式，支持大多数阅读器';
      case ExportType.html:
        return 'HTML网页格式，可在浏览器中查看';
      case ExportType.json:
        return 'JSON数据格式，便于程序处理';
      case ExportType.pdf:
        return 'PDF文档格式，适合打印和分享';
    }
  }

  /// Get format file extension
  static String getFormatExtension(ExportType type) {
    switch (type) {
      case ExportType.txt:
        return '.txt';
      case ExportType.epub:
        return '.epub';
      case ExportType.html:
        return '.html';
      case ExportType.json:
        return '.json';
      case ExportType.pdf:
        return '.pdf';
    }
  }
}
