import 'dart:io';
import 'package:path/path.dart' as path;

import 'package:legado_ios/constants/book_file_formats.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';

/// Remote book management for WebDAV
class RemoteBookWebDav {
  final String rootBookUrl;
  final WebDavService _webDavService;
  final int? serverId;

  RemoteBookWebDav({
    required this.rootBookUrl,
    required WebDavService webDavService,
    this.serverId,
  }) : _webDavService = webDavService;

  /// Get remote book list from WebDAV path
  Future<List<RemoteBook>> getRemoteBookList(String remotePath) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV not configured');
    }

    try {
      final fileInfos = await _webDavService.listDirectory(remotePath);
      final remoteBooks = <RemoteBook>[];

      for (final fileInfo in fileInfos) {
        if (_isBookFile(fileInfo.name) || _isArchiveFile(fileInfo.name)) {
          remoteBooks.add(
            RemoteBook(
              filename: fileInfo.name,
              path: '$remotePath${fileInfo.name}',
              isDirectory: fileInfo.isDirectory,
              size: fileInfo.size,
              lastModified: fileInfo.modifiedTime ?? DateTime.now(),
            ),
          );
        } else if (fileInfo.isDirectory) {
          remoteBooks.add(
            RemoteBook(
              filename: fileInfo.name,
              path: '$remotePath${fileInfo.name}/',
              isDirectory: true,
              size: fileInfo.size,
              lastModified: fileInfo.modifiedTime ?? DateTime.now(),
            ),
          );
        }
      }

      return remoteBooks;
    } catch (e) {
      logError('Failed to get remote book list: $e');
      throw Exception('Failed to get remote book list: $e');
    }
  }

  /// Get single remote book info
  Future<RemoteBook?> getRemoteBook(String remotePath) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV not configured');
    }

    try {
      final exists = await _webDavService.fileExists(remotePath);
      if (!exists) return null;

      final fileName = path.basename(remotePath);
      return RemoteBook(
        filename: fileName,
        path: remotePath,
        isDirectory: false,
        size: 0,
        lastModified: DateTime.now(),
      );
    } catch (e) {
      logError('Failed to get remote book: $e');
      return null;
    }
  }

  /// Download remote book
  Future<String> downloadRemoteBook(
    RemoteBook remoteBook,
    String localDir,
  ) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV not configured');
    }

    try {
      final localPath = path.join(localDir, remoteBook.filename);
      final localFile = File(localPath);
      await _webDavService.downloadFile(remoteBook.path, localFile);
      return localPath;
    } catch (e) {
      logError('Failed to download remote book: $e');
      throw Exception('Failed to download remote book: $e');
    }
  }

  /// Upload book to WebDAV
  Future<void> uploadBook(Book book, String localPath) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV not configured');
    }

    try {
      final fileName = path.basename(localPath);
      final remotePath = '$rootBookUrl$fileName';
      final localFile = File(localPath);

      await _webDavService.uploadFile(localFile, remotePath);

      logInfo('Book uploaded successfully: $fileName');
    } catch (e) {
      logError('Failed to upload book: $e');
      throw Exception('Failed to upload book: $e');
    }
  }

  /// Delete remote book
  Future<void> deleteRemoteBook(String remotePath) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV not configured');
    }

    try {
      await _webDavService.deleteFile(remotePath);
      logInfo('Remote book deleted: $remotePath');
    } catch (e) {
      logError('Failed to delete remote book: $e');
      throw Exception('Failed to delete remote book: $e');
    }
  }

  /// Check if file is a supported book format
  bool _isBookFile(String filename) {
    return BookFileFormats.isSupported(filename);
  }

  /// Check if file is a supported archive format
  bool _isArchiveFile(String filename) {
    final ext = path.extension(filename).toLowerCase();
    return ['.zip', '.rar', '.7z', '.tar', '.gz'].contains(ext);
  }
}

/// Remote book model
class RemoteBook {
  final String filename;
  final String path;
  final bool isDirectory;
  final int size;
  final DateTime lastModified;

  const RemoteBook({
    required this.filename,
    required this.path,
    required this.isDirectory,
    required this.size,
    required this.lastModified,
  });

  @override
  String toString() {
    return 'RemoteBook(filename: $filename, path: $path, isDir: $isDirectory)';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RemoteBook &&
          runtimeType == other.runtimeType &&
          path == other.path;

  @override
  int get hashCode => path.hashCode;
}
