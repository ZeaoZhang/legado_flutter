import 'dart:io';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/constants/book_file_formats.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/utils/logger.dart';

class ImportService {
  final FileService _fileService = FileService();

  /// 选择本地文件
  Future<List<File>?> pickLocalFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: BookFileFormats.extensions,
        allowMultiple: true,
        withData: false,
        withReadStream: true,
      );

      if (result != null && result.files.isNotEmpty) {
        final files = <File>[];
        for (final platformFile in result.files) {
          final File? file = await _materializePickedFile(platformFile);
          if (file == null) {
            throw Exception('无法读取文件：${platformFile.name}');
          }
          files.add(file);
        }
        return files;
      }

      return null;
    } catch (e) {
      AppLogger.instance.debug('选择文件失败: $e');
      rethrow;
    }
  }

  Future<File?> _materializePickedFile(PlatformFile platformFile) async {
    final String? pickedPath = platformFile.path;
    if (pickedPath != null && pickedPath.isNotEmpty) {
      return File(pickedPath);
    }

    if (platformFile.bytes == null && platformFile.readStream == null) {
      return null;
    }

    final Directory temporaryDirectory = await getTemporaryDirectory();
    final Directory stagingDirectory = Directory(
      path.join(temporaryDirectory.path, 'book_import_picker'),
    );
    await stagingDirectory.create(recursive: true);

    final String safeName = path.basename(platformFile.name);
    final File stagedFile = await _createAvailableStagingFile(
      stagingDirectory,
      safeName,
    );
    if (platformFile.bytes != null) {
      return stagedFile.writeAsBytes(platformFile.bytes!, flush: true);
    }

    final IOSink sink = stagedFile.openWrite();
    try {
      await sink.addStream(platformFile.readStream!);
    } finally {
      await sink.close();
    }
    return stagedFile;
  }

  Future<File> _createAvailableStagingFile(
    Directory directory,
    String fileName,
  ) async {
    final String baseName = path.basenameWithoutExtension(fileName);
    final String extension = path.extension(fileName);
    var candidate = File(path.join(directory.path, fileName));
    var counter = 1;
    while (await candidate.exists()) {
      candidate = File(
        path.join(directory.path, '${baseName}_$counter$extension'),
      );
      counter++;
    }
    return candidate;
  }

  /// 选择单个文件
  Future<File?> pickSingleFile() async {
    final files = await pickLocalFiles();
    return files?.isNotEmpty == true ? files!.first : null;
  }

  /// 验证文件是否为支持的格式
  bool validateBookFile(File file) {
    return _fileService.isSupportedBookFormat(file.path);
  }

  /// 获取文件信息
  Future<ImportFileInfo> getFileInfo(File file) async {
    final stat = await file.stat();
    final extension = _fileService.getFileExtension(file.path);
    final encoding = extension == '.txt'
        ? await _fileService.detectFileEncoding(file)
        : 'binary';

    return ImportFileInfo(
      file: file,
      name: file.path.split('/').last,
      size: stat.size,
      sizeString: _fileService.getFileSizeString(stat.size),
      extension: extension,
      encoding: encoding,
      modifiedTime: stat.modified,
    );
  }

  /// 批量获取文件信息，返回成功的信息与失败摘要。
  /// 仅在所有文件都失败时才抛出异常。
  Future<BatchFileInfoResult> getFilesInfo(List<File> files) async {
    final infos = <ImportFileInfo>[];
    final failedNames = <String>[];

    for (final file in files) {
      try {
        final info = await getFileInfo(file);
        infos.add(info);
      } catch (e) {
        AppLogger.instance.debug('获取文件信息失败: ${file.path}, $e');
        failedNames.add(file.path.split('/').last);
      }
    }

    if (infos.isEmpty && files.isNotEmpty) {
      throw Exception('无法读取所选文件信息，请检查文件是否可访问');
    }

    return BatchFileInfoResult(infos: infos, failedNames: failedNames);
  }

  /// 预览文件内容（读取前几行）。
  /// 失败时返回稳定的中文提示，原始异常仅记录日志。
  Future<String> previewFileContent(File file, {int lines = 10}) async {
    try {
      if (_fileService.getFileExtension(file.path) != '.txt') {
        final extension = _fileService
            .getFileExtension(file.path)
            .toUpperCase();
        return '$extension 文件暂不支持文本预览，可导入后在阅读器中打开。';
      }
      final content = await _fileService.readFileAsString(file);
      final contentLines = content.split('\n');

      if (contentLines.length <= lines) {
        return content;
      }

      return '${contentLines.take(lines).join('\n')}\n...';
    } catch (e) {
      AppLogger.instance.debug('预览文件失败: ${file.path}, $e');
      return '无法预览此文件，请确认文件可访问后重试';
    }
  }

  /// 从URL导入文件
  Future<File?> importFromUrl(String url) async {
    try {
      // 验证URL格式
      final uri = Uri.tryParse(url);
      if (uri == null ||
          (!uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https'))) {
        throw Exception('无效的URL格式');
      }

      // 创建HTTP客户端
      final dio = Dio();

      // 设置超时时间
      dio.options.connectTimeout = const Duration(seconds: 30);
      dio.options.receiveTimeout = const Duration(minutes: 5);

      // 获取书籍目录（改为使用文档目录而非临时目录）
      final booksDir = await _fileService.getBooksDirectory();

      // 从URL提取文件名，如果没有则使用时间戳
      String fileName = uri.pathSegments.isNotEmpty
          ? uri.pathSegments.last
          : '';
      if (fileName.isEmpty || !fileName.contains('.')) {
        fileName = 'downloaded_file_${DateTime.now().millisecondsSinceEpoch}';
      }

      // 确保文件有适当的扩展名
      if (!BookFileFormats.hasSupportedExtension(fileName)) {
        fileName += '.txt'; // 默认为txt格式
      }

      // 处理文件名冲突
      String finalFileName = fileName;
      File targetFile = File('${booksDir.path}/$finalFileName');
      int counter = 1;
      while (await targetFile.exists()) {
        final ext = _fileService.getFileExtension(fileName);
        final nameWithoutExt = fileName.replaceAll(ext, '');
        finalFileName = '${nameWithoutExt}_$counter$ext';
        targetFile = File('${booksDir.path}/$finalFileName');
        counter++;
      }

      final filePath = targetFile.path;

      logInfo('开始从URL下载文件: $url');
      logDebug('保存路径: $filePath');

      // 下载文件
      await dio.download(
        url,
        filePath,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            final progress = (received / total * 100).toStringAsFixed(1);
            logDebug('下载进度: $progress%');
          }
        },
      );

      final downloadedFile = File(filePath);
      if (await downloadedFile.exists()) {
        logInfo('文件下载成功: ${downloadedFile.path}');
        return downloadedFile;
      } else {
        throw Exception('下载的文件不存在');
      }
    } catch (e) {
      logError('从URL导入文件失败', e);
      if (e is DioException) {
        switch (e.type) {
          case DioExceptionType.connectionTimeout:
            throw Exception('连接超时，请检查网络连接');
          case DioExceptionType.receiveTimeout:
            throw Exception('下载超时，文件可能过大');
          case DioExceptionType.badResponse:
            throw Exception('服务器响应错误: ${e.response?.statusCode}');
          default:
            throw Exception('网络错误: ${e.message}');
        }
      }
      rethrow;
    }
  }

  /// 扫描目录中的电子书文件

  /// Import a book from a file path (convenience method)
  Future<File?> importBookFromFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        throw Exception('文件不存在: $filePath');
      }

      if (!validateBookFile(file)) {
        throw Exception('不支持的文件格式');
      }

      // Copy to books directory
      final booksDir = await _fileService.getBooksDirectory();
      final fileName = filePath.split('/').last;
      final destPath = '${booksDir.path}/$fileName';

      // If file already exists, add timestamp
      var finalDestPath = destPath;
      if (await File(destPath).exists()) {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final ext = _fileService.getFileExtension(filePath);
        final nameWithoutExt = fileName.replaceAll(ext, '');
        finalDestPath = '${booksDir.path}/${nameWithoutExt}_$timestamp$ext';
      }

      final importedFile = await file.copy(finalDestPath);
      logInfo('成功导入书籍: ${importedFile.path}');
      return importedFile;
    } catch (e) {
      logError('导入书籍失败', e);
      rethrow;
    }
  }

  Future<List<File>> scanDirectoryForBooks(Directory directory) async {
    final books = <File>[];

    try {
      await for (final entity in directory.list(recursive: true)) {
        if (entity is File && _fileService.isSupportedBookFormat(entity.path)) {
          books.add(entity);
        }
      }
    } catch (e) {
      AppLogger.instance.debug('扫描目录失败: $e');
    }

    return books;
  }

  /// 获取最近导入的文件
  Future<List<File>> getRecentImportedFiles() async {
    try {
      final booksDir = await _fileService.getBooksDirectory();
      final files = <File>[];

      await for (final entity in booksDir.list()) {
        if (entity is File && _fileService.isSupportedBookFormat(entity.path)) {
          files.add(entity);
        }
      }

      // 按修改时间排序
      files.sort((a, b) {
        final aStat = a.statSync();
        final bStat = b.statSync();
        return bStat.modified.compareTo(aStat.modified);
      });

      return files.take(10).toList();
    } catch (e) {
      AppLogger.instance.debug('获取最近导入文件失败: $e');
      return [];
    }
  }
}

/// 导入文件信息
class ImportFileInfo {
  final File file;
  final String name;
  final int size;
  final String sizeString;
  final String extension;
  final String encoding;
  final DateTime modifiedTime;

  ImportFileInfo({
    required this.file,
    required this.name,
    required this.size,
    required this.sizeString,
    required this.extension,
    required this.encoding,
    required this.modifiedTime,
  });

  bool get isTxt => extension == '.txt';
  bool get isEpub => extension == '.epub';
  bool get isPdf => extension == '.pdf';

  @override
  String toString() {
    return 'ImportFileInfo(name: $name, size: $sizeString, extension: $extension)';
  }
}

/// 批量文件信息获取结果。
class BatchFileInfoResult {
  final List<ImportFileInfo> infos;
  /// 已去除路径的文件名列表，可直接用于用户展示。
  final List<String> failedNames;

  const BatchFileInfoResult({
    required this.infos,
    required this.failedNames,
  });

  bool get hasFailures => failedNames.isNotEmpty;
}
