import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/file/file_service.dart';

class WebFileDownloadService {
  WebFileDownloadService({
    required BookSourceService bookSourceService,
    FileService? fileService,
    Future<Directory> Function()? booksDirectoryProvider,
  }) : _bookSourceService = bookSourceService,
       _fileService = fileService ?? FileService(),
       _booksDirectoryProvider = booksDirectoryProvider;

  final BookSourceService _bookSourceService;
  final FileService _fileService;
  final Future<Directory> Function()? _booksDirectoryProvider;
  static Future<void> _booksCommitQueue = Future<void>.value();

  Future<({Uint8List bytes, String? contentDisposition})> fetch({
    required BookSource source,
    required Book book,
    required String url,
    CancelToken? cancelToken,
  }) {
    return _bookSourceService.downloadWebFile(
      source,
      book,
      url,
      cancelToken: cancelToken,
    );
  }

  Future<File> saveToBooks({
    required Uint8List bytes,
    required String? contentDisposition,
    required String downloadUrl,
    required String bookName,
    CancelToken? cancelToken,
  }) async {
    if (bytes.isEmpty) {
      throw const FormatException('下载文件内容为空');
    }

    _throwIfCancelled(cancelToken);
    final fileName = suggestedFileName(
      contentDisposition: contentDisposition,
      downloadUrl: downloadUrl,
      bookName: bookName,
    );
    final directory = _booksDirectoryProvider == null
        ? await _fileService.getBooksDirectory()
        : await _booksDirectoryProvider();
    return _writeUniqueFile(
      directory,
      fileName,
      bytes,
      cancelToken: cancelToken,
    );
  }

  Future<File> downloadToBooks({
    required BookSource source,
    required Book book,
    required String url,
    CancelToken? cancelToken,
  }) async {
    final response = await fetch(
      source: source,
      book: book,
      url: url,
      cancelToken: cancelToken,
    );
    if (cancelToken?.isCancelled == true) {
      final cancelError = cancelToken?.cancelError;
      if (cancelError != null) throw cancelError;
      throw const FormatException('下载已取消');
    }
    return saveToBooks(
      bytes: response.bytes,
      contentDisposition: response.contentDisposition,
      downloadUrl: url,
      bookName: book.name,
      cancelToken: cancelToken,
    );
  }

  static String suggestedFileName({
    required String? contentDisposition,
    required String downloadUrl,
    required String bookName,
  }) {
    String? name = _filenameFromContentDisposition(contentDisposition);
    if (name == null || name.trim().isEmpty) {
      final uri = Uri.tryParse(downloadUrl);
      if (uri != null && uri.pathSegments.isNotEmpty) {
        name = uri.pathSegments.last;
        try {
          name = Uri.decodeComponent(name);
        } on FormatException {
          // Keep the encoded path segment when it is malformed.
        }
      }
    }

    name ??= bookName.trim().isEmpty ? 'downloaded_file' : bookName.trim();
    return _sanitizeFileName(name);
  }

  static String _sanitizeFileName(String name) {
    var safeName = path.basename(name.replaceAll('\\', '/')).trim();
    safeName = safeName.replaceAll(RegExp(r'[\u0000-\u001f<>:"|?*]'), '_');
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      safeName = 'downloaded_file';
    }
    if (path.extension(safeName).isEmpty) safeName = '$safeName.bin';
    return safeName;
  }

  static String? _filenameFromContentDisposition(String? header) {
    if (header == null || header.isEmpty) return null;

    final encoded = RegExp(
      r"filename\*\s*=\s*UTF-8''([^;]+)",
      caseSensitive: false,
    ).firstMatch(header);
    if (encoded != null) {
      try {
        return Uri.decodeComponent(encoded.group(1)!.trim());
      } on FormatException {
        return encoded.group(1)!.trim();
      }
    }

    final quoted = RegExp(
      r'filename\s*=\s*"([^"]+)"',
      caseSensitive: false,
    ).firstMatch(header);
    if (quoted != null) return quoted.group(1);

    return RegExp(
      r'filename\s*=\s*([^;]+)',
      caseSensitive: false,
    ).firstMatch(header)?.group(1)?.trim();
  }

  void _throwIfCancelled(CancelToken? cancelToken) {
    if (cancelToken?.isCancelled != true) return;
    final cancelError = cancelToken?.cancelError;
    if (cancelError != null) throw cancelError;
    throw const FormatException('下载已取消');
  }

  Future<File> _writeUniqueFile(
    Directory directory,
    String fileName,
    List<int> bytes, {
    CancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    final commit = _booksCommitQueue.then<File>(
      (_) => _withCommitLock(directory, () async {
        _throwIfCancelled(cancelToken);
        final stagingDirectory = await _fileService.getCacheDirectory();
        _throwIfCancelled(cancelToken);
        final stagingRoot = path.normalize(
          path.absolute(stagingDirectory.path),
        );
        final stagingFile = File(
          path.join(stagingDirectory.path, '.webfile-download.part'),
        );
        final stagingPath = path.normalize(path.absolute(stagingFile.path));
        if (!path.isWithin(stagingRoot, stagingPath)) {
          throw StateError('WebFile staging path escaped the cache directory');
        }

        await stagingFile.writeAsBytes(bytes, flush: true);
        _throwIfCancelled(cancelToken);
        return _commitStagingFile(
          directory,
          fileName,
          stagingFile,
          cancelToken,
        );
      }),
    );
    _booksCommitQueue = commit.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return commit;
  }

  Future<File> _withCommitLock(
    Directory booksDirectory,
    Future<File> Function() commit,
  ) async {
    final booksRoot = path.normalize(path.absolute(booksDirectory.path));
    final lockDirectory = Directory(path.dirname(booksRoot));
    final lockRoot = path.normalize(path.absolute(lockDirectory.path));
    final lockFile = File(
      path.join(lockDirectory.path, '.webfile-commit.lock'),
    );
    final lockPath = path.normalize(path.absolute(lockFile.path));
    if (!path.isWithin(lockRoot, lockPath)) {
      throw StateError('WebFile commit lock escaped app support directory');
    }

    final handle = await lockFile.open(mode: FileMode.append);
    var locked = false;
    try {
      await handle.lock(FileLock.exclusive);
      locked = true;
      return await commit();
    } finally {
      if (locked) await handle.unlock();
      await handle.close();
    }
  }

  Future<File> _commitStagingFile(
    Directory directory,
    String fileName,
    File stagingFile,
    CancelToken? cancelToken,
  ) async {
    final booksRoot = path.normalize(path.absolute(directory.path));
    final extension = path.extension(fileName);
    final baseName = path.basenameWithoutExtension(fileName);
    var suffix = 0;

    while (true) {
      _throwIfCancelled(cancelToken);
      final candidateName = suffix == 0
          ? fileName
          : '${baseName}_$suffix$extension';
      final candidate = File(path.join(directory.path, candidateName));
      final candidatePath = path.normalize(path.absolute(candidate.path));
      if (!path.isWithin(booksRoot, candidatePath)) {
        throw StateError('WebFile target path escaped the books directory');
      }
      if (await candidate.exists()) {
        suffix++;
        continue;
      }

      _throwIfCancelled(cancelToken);
      return stagingFile.rename(candidate.path);
    }
  }
}
