import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:charset/charset.dart' show gbk;
import 'package:legado_ios/constants/book_file_formats.dart';
import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/utils/logger.dart';

export 'file_import_service.dart' show ImportFileInfo;

class FileService {
  factory FileService() {
    _instance ??= FileService._internal();
    return _instance!;
  }

  FileService._internal();

  static FileService? _instance;

  /// 获取应用数据目录（Application Support）
  ///
  /// 从 v1.1 开始，数据存储从 Documents 迁移到 Application Support
  /// 这是 iOS 应用私有数据的推荐存储位置，不会在文件 App 中显示
  Future<Directory> getAppDocumentsDirectory() async {
    return await getApplicationSupportDirectory();
  }

  /// 获取应用数据根目录的别名（更语义化的命名）
  Future<Directory> getAppDataDirectory() async {
    return await getApplicationSupportDirectory();
  }

  /// 获取书籍存储目录
  Future<Directory> getBooksDirectory() async {
    final Directory appDir = await getAppDocumentsDirectory();
    final Directory booksDir = Directory(
      path.join(appDir.path, AppConstants.booksPath),
    );
    await _checkBooksDirectory(booksDir, create: true);
    return booksDir;
  }

  static bool _safeBookSegment(String value) =>
      value.isNotEmpty &&
      value != '.' &&
      value != '..' &&
      !value.contains(RegExp(r'[/\\:\x00-\x1f\x7f]'));

  /// 相册封面、EPUB 提取图和导入书库的封面只允许从应用管理的目录读取。
  Future<File?> existingCoverFile(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.hasAuthority && uri.host.isNotEmpty) return null;
    if (uri.hasScheme && uri.scheme != 'file') return null;
    final filename = uri.scheme == 'file' ? uri.toFilePath() : value;
    if (path.split(filename).contains('..')) return null;
    if (!const {
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.gif',
      '.bmp',
      '.avif',
      '.heic',
      '.heif',
    }.contains(path.extension(filename).toLowerCase())) {
      return null;
    }
    final roots = await Future.wait([
      getAppDataDirectory(),
      getApplicationDocumentsDirectory(),
      getTemporaryDirectory(),
    ]);
    for (final root in roots) {
      if (path.isAbsolute(filename) && !path.isWithin(root.path, filename)) {
        continue;
      }
      final relative = path.isAbsolute(filename)
          ? path.relative(filename, from: root.path)
          : filename;
      final parts = path.split(relative);
      if (!parts.every(_safeBookSegment)) continue;
      final allowed = switch (parts) {
        ['covers' || 'epub_covers', _] => true,
        [AppConstants.cachePath, 'epub_covers', _] => true,
        [AppConstants.booksPath, final folder, final file] =>
          folder.startsWith('transfer-') && file.startsWith('cover-'),
        _ => false,
      };
      if (!allowed) continue;
      var current = root.path;
      for (final part in parts.take(parts.length - 1)) {
        current = path.join(current, part);
        await _checkBooksDirectory(Directory(current), create: false);
      }
      final file = File(path.join(current, parts.last));
      if (await FileSystemEntity.type(file.path, followLinks: false) ==
          FileSystemEntityType.file) {
        return file;
      }
    }
    return null;
  }

  static bool isManagedBookUrl(String url) {
    final parts = url.split('/');
    if ((parts.length != 2 && parts.length != 3) ||
        parts.first != AppConstants.booksPath ||
        !parts.every(_safeBookSegment)) {
      return false;
    }
    return parts.length == 2 ||
        (RegExp(r'^transfer-[A-Za-z0-9_-]+$').hasMatch(parts[1]) &&
            RegExp(r'^book-[1-9][0-9]*\.[a-z0-9]{1,10}$').hasMatch(parts.last));
  }

  static Future<void> _checkBooksDirectory(
    Directory dir, {
    required bool create,
  }) async {
    final type = await FileSystemEntity.type(dir.path, followLinks: false);
    if (type == FileSystemEntityType.directory) return;
    if (type == FileSystemEntityType.notFound) {
      if (!create) return;
      await dir.create();
      if (await FileSystemEntity.type(dir.path, followLinks: false) ==
          FileSystemEntityType.directory) {
        return;
      }
    }
    throw FileSystemException('Unsafe books directory', dir.path);
  }

  Future<File> _managedBookAt(
    Directory root,
    String url, {
    bool create = false,
  }) async {
    if (!isManagedBookUrl(url)) throw FileSystemException('Invalid book URL');
    final parts = url.split('/');
    var directory = root;
    for (final part in parts.take(parts.length - 1)) {
      directory = Directory(path.join(directory.path, part));
      await _checkBooksDirectory(directory, create: create);
    }
    final file = File(path.join(directory.path, parts.last));
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw FileSystemException('Unsafe book file', file.path);
    }
    return file;
  }

  /// Unlike the reader's general resolver, reconnect accepts only managed paths.
  Future<File?> existingManagedBookFile(String url) async {
    final primary = await _managedBookAt(await getAppDataDirectory(), url);
    if (await primary.exists()) return primary;
    final legacy = await _managedBookAt(
      await getApplicationDocumentsDirectory(),
      url,
    );
    return await legacy.exists() ? legacy : null;
  }

  Future<File> restoreMissingBookFile(File source, String url) async {
    await _checkImportSource(source);
    final target = await _managedBookAt(
      await getAppDataDirectory(),
      url,
      create: true,
    );
    await target.create(exclusive: true);
    return _copyReservedBookFile(source, target, deleteSource: false);
  }

  /// 将持久化的本地书籍 URL 解析为当前容器内的文件路径。
  ///
  /// 相对路径始终以 Application Support 为根目录，与导入存储位置保持一致。
  Future<File> resolveBookFile(String bookUrl) async {
    if (bookUrl.startsWith('file://')) {
      final Uri? uri = Uri.tryParse(bookUrl);
      if (uri != null) {
        return File.fromUri(uri);
      }
      return File(bookUrl.replaceFirst('file://', ''));
    }

    if (path.isAbsolute(bookUrl)) {
      return File(bookUrl);
    }

    final Directory appDataDir = await getAppDataDirectory();
    final File appDataFile = File(path.join(appDataDir.path, bookUrl));
    if (await appDataFile.exists()) {
      AppLogger.instance.debug('相对路径转换: $bookUrl → ${appDataFile.path}');
      return appDataFile;
    }

    // 兼容 v1.1 以前保存在 Documents 下、尚未迁移的本地书籍。
    final Directory legacyDocumentsDir =
        await getApplicationDocumentsDirectory();
    final File legacyFile = File(path.join(legacyDocumentsDir.path, bookUrl));
    if (legacyFile.path != appDataFile.path && await legacyFile.exists()) {
      AppLogger.instance.debug('使用旧版书籍路径: $bookUrl → ${legacyFile.path}');
      return legacyFile;
    }

    AppLogger.instance.debug('相对路径转换: $bookUrl → ${appDataFile.path}');
    return appDataFile;
  }

  /// 获取缓存目录
  Future<Directory> getCacheDirectory() async {
    final Directory appDir = await getAppDocumentsDirectory();
    final Directory cacheDir = Directory(
      path.join(appDir.path, AppConstants.cachePath),
    );
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  /// 获取书源目录
  Future<Directory> getSourcesDirectory() async {
    final Directory appDir = await getAppDocumentsDirectory();
    final Directory sourcesDir = Directory(
      path.join(appDir.path, AppConstants.sourcesPath),
    );
    if (!await sourcesDir.exists()) {
      await sourcesDir.create(recursive: true);
    }
    return sourcesDir;
  }

  /// 获取备份目录
  Future<Directory> getBackupDirectory() async {
    final Directory appDir = await getAppDocumentsDirectory();
    final Directory backupDir = Directory(
      path.join(appDir.path, AppConstants.backupPath),
    );
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
    return backupDir;
  }

  /// 移动文件到书籍目录（优先），失败时复制并删除源文件
  ///
  /// 如果目标文件已存在，自动生成唯一文件名（追加序号）
  /// 优先使用移动操作避免创建重复文件
  ///
  /// [sourceFile] 源文件
  /// [fileName] 目标文件名
  /// [deleteSource] 如果为false，总是复制文件保留源文件；如果为true，优先移动（默认true）
  ///
  /// 返回移动/复制后的文件对象
  Future<File> copyFileToBooks(
    File sourceFile,
    String fileName, {
    bool deleteSource = true,
    Future<bool> Function(String fileName)? acceptName,
  }) async {
    if (!_safeBookSegment(fileName)) {
      throw FileSystemException('Invalid book filename');
    }
    await _checkImportSource(sourceFile);
    final Directory booksDir = await getBooksDirectory();

    final baseName = path.basenameWithoutExtension(fileName);
    final extension = path.extension(fileName);
    for (var counter = 0; ; counter++) {
      final candidate = counter == 0
          ? path.basename(fileName)
          : '${baseName}_$counter$extension';
      if (acceptName != null && !await acceptName(candidate)) continue;
      final targetFile = File(path.join(booksDir.path, candidate));
      try {
        await targetFile.create(exclusive: true);
      } on PathExistsException {
        continue;
      }

      return _copyReservedBookFile(
        sourceFile,
        targetFile,
        deleteSource: deleteSource,
      );
    }
  }

  // This call owns the exclusive reservation, including on failure.
  Future<File> _copyReservedBookFile(
    File source,
    File target, {
    required bool deleteSource,
  }) async {
    try {
      if (deleteSource) {
        try {
          return await source.rename(target.path);
        } on FileSystemException {
          // Cross-volume moves need to copy before deleting the source.
        }
      }
      final copiedFile = await source.copy(target.path);
      if (deleteSource) {
        try {
          await source.delete();
        } on FileSystemException catch (error) {
          AppLogger.instance.warning('无法删除源文件: $error');
        }
      }
      return copiedFile;
    } catch (_) {
      try {
        await target.delete();
      } on FileSystemException catch (error) {
        AppLogger.instance.warning('清理导入副本失败: $error');
      }
      rethrow;
    }
  }

  static Future<void> _checkImportSource(File file) async {
    if (file.path.split(path.separator).contains('..') ||
        await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw FileSystemException('Invalid import file', file.path);
    }
  }

  Future<String> localFileDigest(File file) async {
    await _checkImportSource(file);
    return (await sha256.bind(file.openRead()).single).toString();
  }

  /// 读取文件内容
  Future<String> readFileAsString(File file, {String? encoding}) async {
    try {
      if (encoding != null) {
        final List<int> bytes = await file.readAsBytes();
        // 根据编码读取文件
        switch (encoding.toLowerCase()) {
          case 'utf-8':
          case 'utf8':
            try {
              // 移除UTF-8 BOM如果存在
              if (bytes.length >= 3 &&
                  bytes[0] == 0xEF &&
                  bytes[1] == 0xBB &&
                  bytes[2] == 0xBF) {
                return utf8.decode(bytes.sublist(3), allowMalformed: false);
              }
              return utf8.decode(bytes, allowMalformed: false);
            } catch (e) {
              // UTF-8解码失败，自动尝试GBK（容错机制）
              AppLogger.instance.error('UTF-8解码失败，尝试GBK: $e');
              try {
                return gbk.decode(bytes, allowMalformed: true);
              } catch (gbkError) {
                // GBK也失败，使用宽容模式的UTF-8
                AppLogger.instance.error('GBK解码也失败，使用UTF-8宽容模式: $gbkError');
                return utf8.decode(bytes, allowMalformed: true);
              }
            }
          case 'utf-16le':
            return String.fromCharCodes(
              Uint8List.view(
                Uint8List.fromList(bytes).buffer,
              ).buffer.asUint16List(),
            );
          case 'utf-16be':
            final uint16List = Uint8List.view(
              Uint8List.fromList(bytes).buffer,
            ).buffer.asUint16List();
            // 转换字节序
            for (int i = 0; i < uint16List.length; i++) {
              final value = uint16List[i];
              uint16List[i] = ((value & 0xFF) << 8) | ((value >> 8) & 0xFF);
            }
            return String.fromCharCodes(uint16List);
          case 'gbk':
          case 'gb2312':
          case 'gb18030':
            // 使用GBK解码器
            return gbk.decode(bytes, allowMalformed: true);
          default:
            // 默认尝试UTF-8，失败则尝试GBK
            try {
              return utf8.decode(bytes, allowMalformed: false);
            } catch (e) {
              AppLogger.instance.error('默认UTF-8解码失败，尝试GBK: $e');
              return gbk.decode(bytes, allowMalformed: true);
            }
        }
      } else {
        return await file.readAsString();
      }
    } catch (e) {
      throw Exception('读取文件失败: $e');
    }
  }

  /// 检测文件编码
  ///
  /// Strict BOM/UTF-8/GBK detection inspects the first 16KB only. The legacy
  /// tolerant GBK fallback still decodes the whole file so its garbled-count
  /// decision matches previous releases exactly; callers that search many
  /// chapters can reuse one result per query instead of re-detecting.
  Future<String> detectFileEncoding(File file) async {
    final int fileLength = await file.length();
    final int readLength = fileLength > 16388 ? 16388 : fileLength;
    final List<int> bytes = readLength == 0
        ? <int>[]
        : await file.openRead(0, readLength).fold<List<int>>(
            <int>[],
            (result, chunk) => result..addAll(chunk),
          );

    if (bytes.isEmpty) return 'utf-8';

    // 检查BOM标记
    if (bytes.length >= 3) {
      if (bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        AppLogger.instance.debug('[编码检测] 检测到UTF-8 BOM');
        return 'utf-8';
      }
    }

    if (bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        AppLogger.instance.debug('[编码检测] 检测到UTF-16LE BOM');
        return 'utf-16le';
      }
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        AppLogger.instance.debug('[编码检测] 检测到UTF-16BE BOM');
        return 'utf-16be';
      }
    }

    // 启发式编码检测
    // 采样前16KB进行检测
    final sampleSize = bytes.length > 16384 ? 16384 : bytes.length;
    final sample = bytes.sublist(0, sampleSize);

    AppLogger.instance.debug(
      '[编码检测] 文件大小: $fileLength 字节, 采样: $sampleSize 字节',
    );

    // 1. 尝试UTF-8严格解码
    bool isValidUtf8 = false;
    int utf8ChineseCount = 0;
    String? utf8Decoded;

    try {
      utf8Decoded = _decodeUtf8Sample(bytes, sampleSize);
      // 检查是否有替换字符
      if (!utf8Decoded.contains('\uFFFD')) {
        isValidUtf8 = true;
        // 统计中文字符
        final chinesePattern = RegExp(r'[\u4e00-\u9fa5]');
        utf8ChineseCount = chinesePattern.allMatches(utf8Decoded).length;

        AppLogger.instance.debug('[编码检测] UTF-8解码成功');
        AppLogger.instance.debug('[编码检测]   中文字符: $utf8ChineseCount');
        AppLogger.instance.debug(
          '[编码检测]   内容预览: ${utf8Decoded.substring(0, utf8Decoded.length > 100 ? 100 : utf8Decoded.length)}',
        );

        // 如果UTF-8解码成功且包含中文，很可能就是UTF-8
        if (utf8ChineseCount > 0) {
          AppLogger.instance.debug('[编码检测] ✓ 确定为UTF-8 (有中文字符)');
          return 'utf-8';
        }
      } else {
        AppLogger.instance.debug('[编码检测] UTF-8解码包含替换字符');
      }
    } catch (e) {
      AppLogger.instance.error('[编码检测] UTF-8解码失败: $e');
      isValidUtf8 = false;
    }

    // 2. 尝试GBK解码
    bool isValidGbk = false;
    int gbkChineseCount = 0;
    String? gbkDecoded;

    try {
      gbkDecoded = gbk.decode(sample, allowMalformed: true);

      // 统计中文字符
      final chinesePattern = RegExp(r'[\u4e00-\u9fa5]');
      gbkChineseCount = chinesePattern.allMatches(gbkDecoded).length;

      AppLogger.instance.debug('[编码检测] GBK解码成功');
      AppLogger.instance.debug('[编码检测]   中文字符: $gbkChineseCount');
      AppLogger.instance.debug('[编码检测]   内容长度: ${gbkDecoded.length}');
      AppLogger.instance.debug(
        '[编码检测]   内容预览: ${gbkDecoded.substring(0, gbkDecoded.length > 100 ? 100 : gbkDecoded.length)}',
      );

      // GBK要被认为有效，必须包含足够的中文字符
      if (gbkChineseCount >= 10) {
        final chineseRatio = gbkChineseCount / gbkDecoded.length;
        AppLogger.instance.debug(
          '[编码检测]   中文占比: ${(chineseRatio * 100).toStringAsFixed(2)}%',
        );

        // 中文字符占比应该在合理范围内（0.5%-95%）
        // 对于中文书籍，中文占比可以很高（80-90%）
        if (chineseRatio >= 0.005 && chineseRatio <= 0.95) {
          isValidGbk = true;
        } else {
          AppLogger.instance.debug('[编码检测]   中文占比不合理，可能是误判');
        }
      } else {
        AppLogger.instance.debug('[编码检测]   中文字符太少 (<10)，不认为是GBK');
      }
    } catch (e) {
      AppLogger.instance.error('[编码检测] GBK解码失败: $e');
      isValidGbk = false;
    }

    // 3. 决策逻辑
    if (isValidUtf8 && isValidGbk) {
      // 两者都成功，比较哪个更合理
      AppLogger.instance.debug('[编码检测] UTF-8和GBK都成功，比较中文字符数');
      AppLogger.instance.debug('[编码检测]   UTF-8: $utf8ChineseCount 个中文');
      AppLogger.instance.debug('[编码检测]   GBK: $gbkChineseCount 个中文');

      // 优先UTF-8，除非GBK的中文字符明显更多
      if (gbkChineseCount > utf8ChineseCount * 1.5 && gbkChineseCount >= 20) {
        AppLogger.instance.debug('[编码检测] ✓ 选择GBK (中文字符明显更多)');
        return 'gbk';
      } else {
        AppLogger.instance.debug('[编码检测] ✓ 选择UTF-8 (优先级更高)');
        return 'utf-8';
      }
    } else if (isValidUtf8) {
      AppLogger.instance.debug('[编码检测] ✓ 确定为UTF-8');
      return 'utf-8';
    } else if (isValidGbk) {
      AppLogger.instance.debug('[编码检测] ✓ 确定为GBK');
      return 'gbk';
    }

    // 4. 都失败，尝试宽容模式的GBK
    // 因为GBK几乎不会解码失败，所以默认用GBK试试。
    // 兼容旧判定：这里必须按完整文件统计乱码数，不能只看 16KB 采样。
    AppLogger.instance.error('[编码检测] ⚠ 严格检测都失败，尝试GBK宽容模式');
    try {
      final List<int> fallbackBytes = fileLength > bytes.length
          ? await file.readAsBytes()
          : bytes;
      final decoded = gbk.decode(fallbackBytes, allowMalformed: true);
      // 检查是否有明显的乱码特征
      final garbledCount = RegExp(r'[�\uFFFD锟斤拷]').allMatches(decoded).length;
      if (garbledCount < 10) {
        // 乱码字符很少，可能是GBK
        AppLogger.instance.debug('[编码检测] ✓ GBK宽容模式成功，乱码数: $garbledCount');
        return 'gbk';
      }
    } catch (e) {
      AppLogger.instance.error('[编码检测] GBK宽容模式也失败: $e');
    }

    // 5. 最后尝试UTF-8宽容模式
    AppLogger.instance.warning('[编码检测] ⚠ 最后尝试UTF-8宽容模式');
    return 'utf-8';
  }

  String _decodeUtf8Sample(List<int> bytes, int sampleSize) {
    var end = sampleSize;
    while (end > 0) {
      try {
        return utf8.decode(bytes.sublist(0, end), allowMalformed: false);
      } on FormatException {
        if (end == bytes.length) {
          rethrow;
        }
        end--;
      }
    }
    return utf8.decode(bytes, allowMalformed: false);
  }

  /// 获取文件大小（格式化字符串）
  String getFileSizeString(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    } else if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
  }

  /// 获取文件扩展名
  String getFileExtension(String filePath) {
    return path.extension(filePath).toLowerCase();
  }

  /// 检查是否为支持的电子书格式
  bool isSupportedBookFormat(String filePath) {
    return BookFileFormats.isSupported(filePath);
  }

  /// 生成唯一的文件名
  String generateUniqueFileName(String originalName) {
    final int timestamp = DateTime.now().millisecondsSinceEpoch;
    final String ext = path.extension(originalName);
    final String baseName = path.basenameWithoutExtension(originalName);
    return '${baseName}_$timestamp$ext';
  }

  /// 删除文件
  Future<bool> deleteFile(String filePath) async {
    try {
      final File file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// 创建书籍缓存目录
  Future<Directory> createBookCacheDirectory(String bookUrl) async {
    final Directory cacheDir = await getCacheDirectory();
    // 使用书籍URL的哈希值作为目录名
    final String bookHash = bookUrl.hashCode.toString();
    final Directory bookCacheDir = Directory(
      path.join(cacheDir.path, bookHash),
    );

    if (!await bookCacheDir.exists()) {
      await bookCacheDir.create(recursive: true);
    }

    return bookCacheDir;
  }

  /// 保存章节内容到缓存
  Future<File> saveChapterContent(
    String bookUrl,
    int chapterIndex,
    String content,
  ) async {
    final Directory bookCacheDir = await createBookCacheDirectory(bookUrl);
    final File chapterFile = File(
      path.join(bookCacheDir.path, '$chapterIndex.txt'),
    );
    await chapterFile.writeAsString(content);
    return chapterFile;
  }

  /// 读取缓存的章节内容
  Future<String?> getCachedChapterContent(
    String bookUrl,
    int chapterIndex,
  ) async {
    try {
      final Directory bookCacheDir = await createBookCacheDirectory(bookUrl);
      final File chapterFile = File(
        path.join(bookCacheDir.path, '$chapterIndex.txt'),
      );

      if (await chapterFile.exists()) {
        return await chapterFile.readAsString();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// 检查章节是否已缓存
  Future<bool> isChapterCached(String bookUrl, int chapterIndex) async {
    try {
      final Directory bookCacheDir = await createBookCacheDirectory(bookUrl);
      final File chapterFile = File(
        path.join(bookCacheDir.path, '$chapterIndex.txt'),
      );
      return await chapterFile.exists();
    } catch (e) {
      return false;
    }
  }

  /// 清理书籍缓存
  Future<bool> clearBookCache(String bookUrl) async {
    try {
      final Directory bookCacheDir = await createBookCacheDirectory(bookUrl);
      if (await bookCacheDir.exists()) {
        await bookCacheDir.delete(recursive: true);
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// 获取缓存目录大小
  Future<int> getCacheSize() async {
    try {
      final Directory cacheDir = await getCacheDirectory();
      return await _getDirectorySize(cacheDir);
    } catch (e) {
      return 0;
    }
  }

  /// 计算目录大小
  Future<int> _getDirectorySize(Directory directory) async {
    int size = 0;

    if (await directory.exists()) {
      await for (final FileSystemEntity entity in directory.list(
        recursive: true,
      )) {
        if (entity is File) {
          size += await entity.length();
        }
      }
    }

    return size;
  }

  /// 清理所有缓存
  Future<bool> clearAllCache() async {
    try {
      final Directory cacheDir = await getCacheDirectory();
      if (await cacheDir.exists()) {
        await cacheDir.delete(recursive: true);
        await cacheDir.create();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// 检查书籍文件是否存在
  ///
  /// 支持相对路径和绝对路径：
  /// - 相对路径（如 "books/xxx.txt"）会自动拼接 Application Support 目录
  /// - 绝对路径（以 / 开头）直接使用
  Future<bool> checkBookFileExists(String bookUrl) async {
    try {
      final File file = await resolveBookFile(bookUrl);
      return await file.exists();
    } catch (e) {
      AppLogger.instance.error('检查文件存在性失败: $e');
      return false;
    }
  }

  /// 批量检查书籍文件是否存在
  Future<Map<String, bool>> checkBooksFileExistence(
    List<String> bookUrls,
  ) async {
    final Map<String, bool> results = <String, bool>{};

    for (final bookUrl in bookUrls) {
      results[bookUrl] = await checkBookFileExists(bookUrl);
    }

    return results;
  }
}
