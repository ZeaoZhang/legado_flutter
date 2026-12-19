import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:path/path.dart' as path;
import 'package:synchronized/synchronized.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/services/file/file_import_service.dart'
    as file_import_service;
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';

class BookImportProvider extends ChangeNotifier {
  final file_import_service.ImportService _importService;
  final TxtParser _txtParser;
  final EpubParser _epubParser;
  final PdfParser _pdfParser;
  final BookRepository _books;
  final ChapterRepository _chapters;
  final FileService _fileService;
  bool _disposed = false;

  // Serialize the digest check and filesystem/DB write across import screens.
  static final _localImportLock = Lock();

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  BookImportProvider({
    required file_import_service.ImportService importService,
    required TxtParser txtParser,
    required EpubParser epubParser,
    PdfParser? pdfParser,
    required BookRepository bookRepository,
    required ChapterRepository chapterRepository,
    FileService? fileService,
  }) : _importService = importService,
       _txtParser = txtParser,
       _epubParser = epubParser,
       _pdfParser = pdfParser ?? PdfParser(),
       _books = bookRepository,
       _chapters = chapterRepository,
       _fileService = fileService ?? FileService();

  final List<file_import_service.ImportFileInfo> _selectedFiles = [];
  final List<ImportResult> _importResults = [];
  final Map<String, ImportResult> _resultByPath = <String, ImportResult>{};
  late final List<file_import_service.ImportFileInfo> _selectedFilesView =
      UnmodifiableListView<file_import_service.ImportFileInfo>(_selectedFiles);
  late final List<ImportResult> _importResultsView =
      UnmodifiableListView<ImportResult>(_importResults);
  bool _isImporting = false;
  bool _isSelectingLocalFiles = false;
  String? _error;

  List<file_import_service.ImportFileInfo> get selectedFiles =>
      _selectedFilesView;
  List<ImportResult> get importResults => _importResultsView;
  bool get isImporting => _isImporting;
  bool get isSelectingFiles => _isSelectingLocalFiles;
  String? get error => _error;

  bool get hasSelectedFiles => _selectedFiles.isNotEmpty;
  bool get hasImportResults => _importResults.isNotEmpty;
  int get completedImportCount {
    var count = 0;
    for (final ImportResult result in _importResults) {
      if (result.status != ImportStatus.processing) {
        count++;
      }
    }
    return count;
  }

  int get failedImportCount {
    var count = 0;
    for (final ImportResult result in _importResults) {
      if (result.status == ImportStatus.failed) {
        count++;
      }
    }
    return count;
  }

  bool get allImportsSucceeded {
    if (_selectedFiles.isEmpty) return false;
    for (final file_import_service.ImportFileInfo fileInfo in _selectedFiles) {
      final ImportResult? result =
          _resultByPath[_normalizedAbsolutePath(fileInfo.file)];
      if (result == null || result.status != ImportStatus.success) {
        return false;
      }
    }
    return true;
  }

  ImportResult? resultFor(file_import_service.ImportFileInfo fileInfo) {
    return _resultByPath[_normalizedAbsolutePath(fileInfo.file)];
  }

  static String _normalizedAbsolutePath(File file) =>
      path.normalize(path.absolute(file.path));

  /// Sanitizes raw import errors to stable, safe Chinese user messages.
  /// Raw error details are logged before sanitization; this output never
  /// contains absolute paths, SQL details, or internal schema information.
  @visibleForTesting
  static String sanitizeImportError(Object error) {
    final String raw = error.toString();

    if (raw.contains('FilePicker') ||
        raw.contains('pickFiles') ||
        raw.contains('无法读取文件')) {
      return '无法选择文件，请检查存储权限后重试';
    }
    if (raw.contains('数据库保存失败') || raw.contains('DatabaseException')) {
      return '书籍信息保存失败，请检查存储空间后重试';
    }
    if (raw.contains('SQLITE') ||
        raw.contains('sqlite') ||
        raw.contains('Sqlite')) {
      return '书籍信息保存失败，请稍后重试';
    }
    if (raw.contains('文件持久化') || raw.contains('FileSystemException')) {
      return '文件保存失败，请检查存储空间后重试';
    }
    if (raw.contains('parse') ||
        raw.contains('解析') ||
        raw.contains('FormatException')) {
      return '无法解析此文件，请确认文件格式正确且未损坏';
    }
    if (raw.contains('不支持的文件格式')) {
      final match = RegExp(r'不支持的文件格式[：:]\s*(.+)').firstMatch(raw);
      return match != null ? '不支持的文件格式：${match.group(1)}' : '不支持的文件格式';
    }
    return '操作失败，请稍后重试';
  }

  /// 选择本地文件
  Future<void> selectLocalFiles() async {
    if (_isImporting || _isSelectingLocalFiles) return;

    _isSelectingLocalFiles = true;
    try {
      _error = null;
      notifyListeners();

      final List<File>? files = await _importService.pickLocalFiles();
      if (files == null || files.isEmpty) return;

      final file_import_service.BatchFileInfoResult batchResult =
          await _importService.getFilesInfo(files);
      final List<file_import_service.ImportFileInfo> pickedFileInfos =
          batchResult.infos;
      if (batchResult.hasFailures) {
        _error = '部分文件信息读取失败（${batchResult.failedNames.join('、')}），已跳过';
      }
      if (pickedFileInfos.isEmpty) return;

      final Set<String> selectedPaths = _selectedFiles
          .map(
            (file_import_service.ImportFileInfo fileInfo) =>
                _normalizedAbsolutePath(fileInfo.file),
          )
          .toSet();
      bool added = false;
      for (final file_import_service.ImportFileInfo fileInfo
          in pickedFileInfos) {
        if (selectedPaths.add(_normalizedAbsolutePath(fileInfo.file))) {
          _selectedFiles.add(fileInfo);
          added = true;
        }
      }
      if (added) {
        notifyListeners();
      }
    } catch (e) {
      _error = sanitizeImportError(e);
      AppLogger.instance.debug('选择文件失败: $e');
    } finally {
      _isSelectingLocalFiles = false;
      notifyListeners();
    }
  }

  /// 选择单个文件
  Future<void> selectSingleFile() async {
    if (_isImporting || _isSelectingLocalFiles) return;
    _isSelectingLocalFiles = true;
    try {
      _error = null;
      notifyListeners();

      final File? file = await _importService.pickSingleFile();
      if (file != null) {
        final file_import_service.ImportFileInfo fileInfo = await _importService
            .getFileInfo(file);
        _clearImportResults();
        _selectedFiles
          ..clear()
          ..add(fileInfo);
        notifyListeners();
      }
    } catch (e) {
      _error = sanitizeImportError(e);
      AppLogger.instance.debug('选择文件失败: $e');
    } finally {
      _isSelectingLocalFiles = false;
      notifyListeners();
    }
  }

  /// 移除选中的文件
  void removeSelectedFile(int index) {
    if (_isImporting || _isSelectingLocalFiles) return;
    if (index >= 0 && index < _selectedFiles.length) {
      final String key = _normalizedAbsolutePath(_selectedFiles[index].file);
      _importResults.removeWhere(
        (r) => _normalizedAbsolutePath(r.fileInfo.file) == key,
      );
      _resultByPath.remove(key);
      _selectedFiles.removeAt(index);
      notifyListeners();
    }
  }

  /// 清空选中的文件
  void clearSelectedFiles() {
    if (_isImporting || _isSelectingLocalFiles) return;
    _selectedFiles.clear();
    _clearImportResults();
    notifyListeners();
  }

  /// 预览文件内容，失败时返回稳定的中文提示。
  Future<String> previewFileContent(
    file_import_service.ImportFileInfo fileInfo,
  ) async {
    try {
      return await _importService.previewFileContent(fileInfo.file);
    } catch (e) {
      AppLogger.instance.debug('预览文件失败: ${fileInfo.file.path}, $e');
      return '无法预览此文件，请确认文件可访问后重试';
    }
  }

  /// 导入选中的文件，跳过已成功保存的文件。
  Future<void> importSelectedFiles() => importPendingAndFailedFiles();

  bool _canReconnect(file_import_service.ImportFileInfo fileInfo) =>
      !_disposed &&
      !_isImporting &&
      !_isSelectingLocalFiles &&
      _selectedFiles.contains(fileInfo) &&
      resultFor(fileInfo)?.status != ImportStatus.success;

  bool _sameFormat(Book book, file_import_service.ImportFileInfo fileInfo) =>
      path.extension(book.bookUrl).toLowerCase() == fileInfo.extension;

  Future<List<Book>> legacyReconnectCandidates(
    file_import_service.ImportFileInfo fileInfo,
  ) async {
    if (!_canReconnect(fileInfo)) return [];
    _isSelectingLocalFiles = true;
    _error = null;
    notifyListeners();
    try {
      final candidates = <Book>[];
      for (final book in await _books.getBooksByOrigin(
        'local',
        orderBy: 'name ASC, book_url ASC',
      )) {
        if (book.variableMap[localFileDigestKey]?.isNotEmpty == true ||
            !FileService.isManagedBookUrl(book.bookUrl) ||
            !_sameFormat(book, fileInfo)) {
          continue;
        }
        try {
          if (await _fileService.existingManagedBookFile(book.bookUrl) ==
              null) {
            candidates.add(book);
          }
        } on FileSystemException catch (error) {
          AppLogger.instance.warning('跳过无法重新关联的书籍路径: $error');
        }
      }
      return candidates;
    } catch (error) {
      AppLogger.instance.warning('查找缺失书籍失败: $error');
      _error = sanitizeImportError(error);
      return [];
    } finally {
      _isSelectingLocalFiles = false;
      notifyListeners();
    }
  }

  // Call only after the user confirms the association. Failures are deliberately
  // not queued for the generic import retry, which may create a new book.
  Future<void> reconnectLegacyFile(
    file_import_service.ImportFileInfo fileInfo,
    Book confirmedBook,
  ) async {
    if (!_canReconnect(fileInfo)) return;
    _isImporting = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _importSingleFile(
        fileInfo,
        confirmedLegacyBook: confirmedBook,
      );
      if (result.status == ImportStatus.success) {
        final key = _normalizedAbsolutePath(fileInfo.file);
        _importResults.removeWhere(
          (r) => _normalizedAbsolutePath(r.fileInfo.file) == key,
        );
        _importResults.add(result);
        _resultByPath[key] = result;
      } else {
        _error = result.error;
      }
    } finally {
      _isImporting = false;
      notifyListeners();
    }
  }

  Future<ImportResult> _importSingleFile(
    file_import_service.ImportFileInfo fileInfo, {
    DateTime? startTime,
    Book? confirmedLegacyBook,
  }) => _localImportLock.synchronized(
    () => _persistImport(
      fileInfo,
      startTime: startTime,
      confirmedLegacyBook: confirmedLegacyBook,
    ),
  );

  Future<ImportResult> _persistImport(
    file_import_service.ImportFileInfo fileInfo, {
    DateTime? startTime,
    Book? confirmedLegacyBook,
  }) async {
    final DateTime importStartedAt = startTime ?? DateTime.now();
    File? copiedFile;
    try {
      final ImportResult result = ImportResult(
        fileInfo: fileInfo,
        status: ImportStatus.processing,
        startTime: importStartedAt,
      );

      Book book;
      List<BookChapter> chapters;

      if (!fileInfo.isTxt && !fileInfo.isEpub && !fileInfo.isPdf) {
        throw Exception('不支持的文件格式: ${fileInfo.extension}');
      }
      final digest = await _fileService.localFileDigest(fileInfo.file);
      final matches = await _books.getLocalBooksByDigest(digest);
      String? repairUrl;
      if (confirmedLegacyBook != null) {
        final target = await _books.getBookByUrl(confirmedLegacyBook.bookUrl);
        if (target == null ||
            target.origin != 'local' ||
            target.variableMap[localFileDigestKey]?.isNotEmpty == true ||
            !_sameFormat(target, fileInfo) ||
            await _fileService.existingManagedBookFile(target.bookUrl) !=
                null) {
          throw StateError('Missing legacy copy changed');
        }
        if (matches.isNotEmpty) {
          return result.copyWith(
            status: ImportStatus.failed,
            error: '此文件已关联到书架中的其他书籍',
            endTime: DateTime.now(),
          );
        }
        repairUrl = target.bookUrl;
      } else {
        Book? existing;
        for (final match in matches) {
          final storedFile = await _fileService.existingManagedBookFile(
            match.bookUrl,
          );
          if (storedFile == null && _sameFormat(match, fileInfo)) {
            repairUrl ??= match.bookUrl;
          } else if (storedFile != null &&
              existing == null &&
              await _fileService.localFileDigest(storedFile) == digest) {
            existing = match;
          }
        }
        if (repairUrl == null && existing != null) {
          return result.copyWith(
            status: ImportStatus.success,
            book: existing,
            chapters: await _chapters.getChaptersByBookUrl(existing.bookUrl),
            endTime: DateTime.now(),
          );
        }
        if (repairUrl == null && matches.isNotEmpty) {
          return result.copyWith(
            status: ImportStatus.failed,
            error: '无法校验书架中的原有副本，请检查文件及格式',
            endTime: DateTime.now(),
          );
        }
      }

      // 解析书籍和章节
      if (fileInfo.isTxt) {
        book = await _txtParser.parseBook(fileInfo.file);
        chapters = await _txtParser.parseChapters(fileInfo.file);
      } else if (fileInfo.isEpub) {
        book = await _epubParser.parseBook(fileInfo.file);
        chapters = await _epubParser.parseChapters(fileInfo.file);
      } else {
        book = await _pdfParser.parseBook(fileInfo.file);
        chapters = await _pdfParser.parseChapters(fileInfo.file);
      }

      try {
        copiedFile = repairUrl != null
            ? await _fileService.restoreMissingBookFile(
                fileInfo.file,
                repairUrl,
              )
            : await _fileService.copyFileToBooks(
                fileInfo.file,
                fileInfo.name,
                deleteSource: false,
                acceptName: (name) async =>
                    await _books.getBookByUrl('books/$name') == null,
              );
        AppLogger.instance.debug(
          '文件已复制: ${fileInfo.file.path} → ${copiedFile.path}',
        );
        final copiedDigest = await _fileService.localFileDigest(copiedFile);
        if (copiedDigest != digest) {
          throw StateError('Source changed during import');
        }
      } catch (copyError) {
        AppLogger.instance.debug('文件复制失败: $copyError');
        throw Exception('文件持久化失败: $copyError');
      }

      // Retain the original key (including transfer subdirectories) on repair.
      final String relativePath =
          repairUrl ?? 'books/${path.basename(copiedFile.path)}';

      // 更新书籍信息，使用相对路径
      book = book.copyWith(
        bookUrl: relativePath, // 使用相对路径
        totalChapterNum: chapters.length,
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
        variable: jsonEncode({...book.variableMap, localFileDigestKey: digest}),
      );

      // 更新所有章节的 bookUrl，使用相对路径
      if (fileInfo.isPdf) {
        chapters = _pdfParser.createChaptersForBook(
          relativePath,
          chapters.fold<int>(
            0,
            (maxPage, chapter) =>
                (chapter.end ?? 0) > maxPage ? chapter.end! : maxPage,
          ),
        );
      } else {
        chapters = chapters
            .map(
              (BookChapter chapter) => chapter.copyWith(
                bookUrl: relativePath, // 使用相对路径
                url: '$relativePath#${chapter.index}',
              ),
            )
            .toList();
      }

      try {
        book = repairUrl != null
            ? await _books.reattachLocalBook(
                book,
                chapters,
                _chapters,
                confirmedLegacyBook: confirmedLegacyBook,
              )
            : await _books.insertLocalBook(book, chapters, _chapters);
      } catch (dbError) {
        AppLogger.instance.debug('保存到数据库失败: $dbError');
        throw Exception('数据库保存失败: $dbError');
      }
      copiedFile = null; // The committed book now owns the copy.

      return result.copyWith(
        status: ImportStatus.success,
        book: book,
        chapters: chapters,
        endTime: DateTime.now(),
      );
    } catch (e) {
      if (copiedFile != null) {
        try {
          await copiedFile.delete();
        } on FileSystemException catch (cleanupError) {
          AppLogger.instance.error('清理导入副本失败: $cleanupError');
        }
      }
      AppLogger.instance.debug('导入文件失败: ${fileInfo.name}, $e');
      return ImportResult(
        fileInfo: fileInfo,
        status: ImportStatus.failed,
        error: sanitizeImportError(e),
        startTime: importStartedAt,
        endTime: DateTime.now(),
      );
    }
  }

  /// 重试导入失败的文件（仅当前选中文件中失败的）
  Future<void> retryFailedImports() async {
    if (_isImporting || _isSelectingLocalFiles) return;

    final List<ImportResult> failedResults = _importResults
        .where((ImportResult result) => result.status == ImportStatus.failed)
        .where((ImportResult result) {
          final String key = _normalizedAbsolutePath(result.fileInfo.file);
          return _selectedFiles.any(
            (f) => _normalizedAbsolutePath(f.file) == key,
          );
        })
        .toList();

    if (failedResults.isEmpty) return;

    _isImporting = true;
    notifyListeners();

    try {
      for (final ImportResult failedResult in failedResults) {
        final int index = _importResults.indexOf(failedResult);
        if (index < 0) continue;
        final ImportResult processingResult = ImportResult(
          fileInfo: failedResult.fileInfo,
          status: ImportStatus.processing,
          startTime: DateTime.now(),
        );
        _importResults[index] = processingResult;
        _resultByPath[_normalizedAbsolutePath(failedResult.fileInfo.file)] =
            processingResult;
        notifyListeners();
        final ImportResult newResult = await _importSingleFile(
          failedResult.fileInfo,
          startTime: processingResult.startTime,
        );
        if (index >= _importResults.length) continue;
        _importResults[index] = newResult;
        _resultByPath[_normalizedAbsolutePath(failedResult.fileInfo.file)] =
            newResult;
        notifyListeners();
      }
    } finally {
      _isImporting = false;
      notifyListeners();
    }
  }

  /// 导入待处理及失败的选中文件，跳过已成功的文件
  Future<void> importPendingAndFailedFiles() async {
    if (_selectedFiles.isEmpty || _isImporting || _isSelectingLocalFiles) {
      return;
    }

    final List<file_import_service.ImportFileInfo> filesToImport =
        <file_import_service.ImportFileInfo>[];
    for (final file_import_service.ImportFileInfo fileInfo in _selectedFiles) {
      final String key = _normalizedAbsolutePath(fileInfo.file);
      final ImportResult? existing = _resultByPath[key];
      if (existing == null || existing.status != ImportStatus.success) {
        filesToImport.add(fileInfo);
      }
    }

    if (filesToImport.isEmpty) return;

    _isImporting = true;

    for (final file_import_service.ImportFileInfo fileInfo in filesToImport) {
      final String key = _normalizedAbsolutePath(fileInfo.file);
      final int existingIndex = _importResults.indexWhere(
        (ImportResult r) => _normalizedAbsolutePath(r.fileInfo.file) == key,
      );
      final ImportResult processingResult = ImportResult(
        fileInfo: fileInfo,
        status: ImportStatus.processing,
        startTime: DateTime.now(),
      );
      if (existingIndex >= 0) {
        _importResults[existingIndex] = processingResult;
      } else {
        _importResults.add(processingResult);
      }
      _resultByPath[key] = processingResult;
    }
    _error = null;
    notifyListeners();

    try {
      for (final file_import_service.ImportFileInfo fileInfo in filesToImport) {
        final int index = _importResults.indexWhere(
          (ImportResult r) =>
              _normalizedAbsolutePath(r.fileInfo.file) ==
              _normalizedAbsolutePath(fileInfo.file),
        );
        if (index < 0 || index >= _importResults.length) continue;
        final ImportResult result = await _importSingleFile(
          fileInfo,
          startTime: _importResults[index].startTime,
        );
        _importResults[index] = result;
        _resultByPath[_normalizedAbsolutePath(fileInfo.file)] = result;
        notifyListeners();
      }
    } catch (e) {
      _error = sanitizeImportError(e);
      AppLogger.instance.debug('批量导入失败: $e');
    } finally {
      _isImporting = false;
      notifyListeners();
    }
  }

  /// 获取导入统计信息
  ImportStats getImportStats() {
    int successCount = 0;
    int failedCount = 0;
    int processingCount = 0;

    for (final ImportResult result in _importResults) {
      switch (result.status) {
        case ImportStatus.success:
          successCount++;
          break;
        case ImportStatus.failed:
          failedCount++;
          break;
        case ImportStatus.processing:
          processingCount++;
          break;
      }
    }

    return ImportStats(
      total: _importResults.length,
      success: successCount,
      failed: failedCount,
      processing: processingCount,
    );
  }

  void _clearImportResults() {
    _importResults.clear();
    _resultByPath.clear();
  }

  /// 清空导入结果
  void clearImportResults() {
    if (_isImporting) return;
    _importResults.clear();
    _resultByPath.clear();
    notifyListeners();
  }

  /// 清空错误信息
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// 获取成功导入的书籍列表
  List<Book> getImportedBooks() {
    return {
      for (final result in _importResults)
        if (result.status == ImportStatus.success && result.book != null)
          result.book!.bookUrl: result.book!,
    }.values.toList();
  }

  /// 获取导入的章节列表
  List<BookChapter> getImportedChapters(String bookUrl) {
    final ImportResult result = _importResults.firstWhere(
      (ImportResult result) => result.book?.bookUrl == bookUrl,
      orElse: () => ImportResult(
        fileInfo: file_import_service.ImportFileInfo(
          file: File(''),
          name: '',
          size: 0,
          sizeString: '',
          extension: '',
          encoding: '',
          modifiedTime: DateTime.now(),
        ),
        status: ImportStatus.failed,
        startTime: DateTime.now(),
      ),
    );

    return result.chapters ?? <BookChapter>[];
  }
}

/// 导入结果
class ImportResult {
  const ImportResult({
    required this.fileInfo,
    required this.status,
    this.book,
    this.chapters,
    this.error,
    required this.startTime,
    this.endTime,
  });

  final file_import_service.ImportFileInfo fileInfo;
  final ImportStatus status;
  final Book? book;
  final List<BookChapter>? chapters;
  final String? error;
  final DateTime startTime;
  final DateTime? endTime;

  Duration? get duration {
    if (endTime != null) {
      return endTime!.difference(startTime);
    }
    return null;
  }

  ImportResult copyWith({
    file_import_service.ImportFileInfo? fileInfo,
    ImportStatus? status,
    Book? book,
    List<BookChapter>? chapters,
    String? error,
    DateTime? startTime,
    DateTime? endTime,
  }) {
    return ImportResult(
      fileInfo: fileInfo ?? this.fileInfo,
      status: status ?? this.status,
      book: book ?? this.book,
      chapters: chapters ?? this.chapters,
      error: error ?? this.error,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
    );
  }
}

/// 导入状态
enum ImportStatus { processing, success, failed }

/// 导入统计信息
class ImportStats {
  const ImportStats({
    required this.total,
    required this.success,
    required this.failed,
    required this.processing,
  });

  final int total;
  final int success;
  final int failed;
  final int processing;

  double get successRate {
    if (total == 0) return 0.0;
    return success / total;
  }

  bool get isCompleted => processing == 0;
  bool get hasFailures => failed > 0;
}
