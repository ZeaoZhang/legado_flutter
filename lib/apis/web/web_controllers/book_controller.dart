import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/constants/book_file_formats.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for book operations
class BookWebController {
  final BookRepository _bookRepository;
  final ChapterRepository _chapterRepository;
  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;
  final TxtParser _txtParser;
  final EpubParser _epubParser;
  final PdfParser _pdfParser;
  final FileService _fileService;

  BookWebController({
    required DatabaseService databaseService,
    BookRepository? bookRepository,
    ChapterRepository? chapterRepository,
    BookSourceRepository? bookSourceRepository,
    BookSourceService? bookSourceService,
    TxtParser? txtParser,
    EpubParser? epubParser,
    PdfParser? pdfParser,
    FileService? fileService,
  }) : _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService),
       _chapterRepository =
           chapterRepository ??
           ChapterRepository(databaseService: databaseService),
       _bookSourceRepository =
           bookSourceRepository ??
           BookSourceRepository(databaseService: databaseService),
       _bookSourceService =
           bookSourceService ??
           BookSourceService(
             bookSourceRepository ??
                 BookSourceRepository(databaseService: databaseService),
           ),
       _txtParser = txtParser ?? TxtParser(),
       _epubParser = epubParser ?? EpubParser(),
       _pdfParser = pdfParser ?? PdfParser(),
       _fileService = fileService ?? FileService();

  /// Get all books in bookshelf
  Future<ApiResponse<List<Map<String, dynamic>>>> getBookshelf({
    Map<String, String>? params,
  }) async {
    try {
      final limitParam = params?['limit'];
      final orderBy = params?['orderBy'];
      final group = params?['group'];
      final origin = params?['origin'];
      final keyword = params?['keyword'];

      final limit = limitParam != null ? int.tryParse(limitParam) : null;
      List<Book> books;

      if (group != null && group.isNotEmpty) {
        final groupId = int.tryParse(group);
        books = groupId != null
            ? await _bookRepository.getBooksByGroup(groupId, orderBy: orderBy)
            : await _bookRepository.getAllBooks(orderBy: orderBy, limit: limit);
      } else if (origin != null && origin.isNotEmpty) {
        books = await _bookRepository.getBooksByOrigin(
          origin,
          orderBy: orderBy,
        );
      } else if (keyword != null && keyword.isNotEmpty) {
        books = await _bookRepository.searchBooks(keyword, limit: limit);
      } else {
        books = await _bookRepository.getAllBooks(
          orderBy: orderBy,
          limit: limit,
        );
      }

      final results = books.map((book) => book.toJson()).toList();

      return ApiResponse.success(
        results,
        meta: {
          'count': results.length,
          'limit': ?limit,
          'orderBy': ?orderBy,
          'group': ?group,
          'origin': ?origin,
          'keyword': ?keyword,
        },
      );
    } catch (e) {
      AppLogger.instance.error(
        '[BookWebController] Error getting bookshelf: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取书架数据失败: ${e.toString()}');
    }
  }

  /// Get a single book by URL
  Future<ApiResponse<Map<String, dynamic>>> getBookDetail(
    String bookUrl,
  ) async {
    try {
      if (bookUrl.isEmpty) {
        throw ApiError.badRequest('bookUrl 不能为空');
      }

      final book = await _bookRepository.getBookByUrl(bookUrl);
      if (book == null) {
        throw ApiError.notFound('书籍不存在: $bookUrl');
      }

      return ApiResponse.success(book.toJson());
    } catch (e) {
      AppLogger.instance.error(
        '[BookWebController] Error getting book detail: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取书籍信息失败: ${e.toString()}');
    }
  }

  /// Save or update book information
  Future<ApiResponse<Map<String, dynamic>>> saveBook(String? postData) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = _asString(data['bookUrl']) ?? _asString(data['book_url']);
      final name = _asString(data['name']);
      final author = _asString(data['author']);

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('缺少必要字段：bookUrl');
      }

      final existing = await _bookRepository.getBookByUrl(bookUrl);
      final now = DateTime.now().millisecondsSinceEpoch;
      final book = (existing ?? Book(bookUrl: bookUrl)).copyWith(
        name: name ?? existing?.name ?? '',
        author: author ?? existing?.author ?? '',
        intro: _asString(data['intro']) ?? existing?.intro,
        coverUrl: _asString(data['coverUrl']) ?? existing?.coverUrl,
        customCoverUrl:
            _asString(data['customCoverUrl']) ?? existing?.customCoverUrl,
        latestChapterTitle:
            _asString(data['latestChapterTitle']) ??
            existing?.latestChapterTitle,
        latestChapterTime:
            _asInt(data['latestChapterTime']) ??
            existing?.latestChapterTime ??
            now,
        durChapterTitle:
            _asString(data['durChapterTitle']) ?? existing?.durChapterTitle,
        durChapterIndex:
            _asInt(data['durChapterIndex']) ?? existing?.durChapterIndex ?? 0,
        durChapterPos:
            _asInt(data['durChapterPos']) ?? existing?.durChapterPos ?? 0,
        durChapterTime:
            _asInt(data['durChapterTime']) ?? existing?.durChapterTime ?? now,
        kind: _asString(data['kind']) ?? existing?.kind,
        customTag: _asString(data['customTag']) ?? existing?.customTag,
        origin: _asString(data['origin']) ?? existing?.origin,
        originName: _asString(data['originName']) ?? existing?.originName,
        group: _asInt(data['group']) ?? existing?.group ?? 0,
        totalChapterNum:
            _asInt(data['totalChapterNum']) ?? existing?.totalChapterNum ?? 0,
        lastCheckTime:
            _asInt(data['lastCheckTime']) ?? existing?.lastCheckTime ?? now,
        lastCheckCount:
            _asInt(data['lastCheckCount']) ?? existing?.lastCheckCount ?? 0,
        wordCount: _asString(data['wordCount']) ?? existing?.wordCount,
        syncTime: _asInt(data['syncTime']) ?? existing?.syncTime ?? now,
      );

      await _bookRepository.insertOrUpdateBook(book);

      return ApiResponse.success({
        'bookUrl': book.bookUrl,
        'message': existing == null ? '书籍已添加' : '书籍已更新',
      });
    } catch (e) {
      AppLogger.instance.error('[BookWebController] Error saving book: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('保存书籍失败: ${e.toString()}');
    }
  }

  /// Delete book by URL
  Future<ApiResponse<Map<String, dynamic>>> deleteBookByUrl(
    String bookUrl,
  ) async {
    try {
      if (bookUrl.isEmpty) {
        throw ApiError.badRequest('bookUrl 不能为空');
      }

      final deleted = await _bookRepository.deleteBook(bookUrl);
      await _chapterRepository.deleteChaptersByBookUrl(bookUrl);

      if (deleted == 0) {
        throw ApiError.notFound('书籍不存在: $bookUrl');
      }

      return ApiResponse.success({'bookUrl': bookUrl, 'message': '书籍已删除'});
    } catch (e) {
      AppLogger.instance.error('[BookWebController] Error deleting book: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('删除书籍失败: ${e.toString()}');
    }
  }

  /// Delete book via POST payload (legacy compatibility)
  Future<ApiResponse<Map<String, dynamic>>> deleteBook(String? postData) async {
    if (postData == null || postData.isEmpty) {
      throw ApiError.badRequest('请求数据为空');
    }

    final data = jsonDecode(postData) as Map<String, dynamic>;
    final bookUrl = _asString(data['bookUrl']) ?? _asString(data['book_url']);

    if (bookUrl == null || bookUrl.isEmpty) {
      throw ApiError.badRequest('缺少必要字段：bookUrl');
    }

    return deleteBookByUrl(bookUrl);
  }

  /// Save book reading progress
  Future<ApiResponse<Map<String, dynamic>>> saveBookProgress(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final bookUrl = _asString(data['bookUrl']) ?? _asString(data['book_url']);
      final chapterIndex = _asInt(data['durChapterIndex']);
      final chapterPos = _asInt(data['durChapterPos']);
      final chapterTitle =
          _asString(data['durChapterTitle']) ?? _asString(data['chapterTitle']);

      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('缺少必要字段：bookUrl');
      }

      if (chapterIndex == null) {
        throw ApiError.badRequest('缺少必要字段：durChapterIndex');
      }

      await _bookRepository.updateBookProgress(
        bookUrl: bookUrl,
        chapterIndex: chapterIndex,
        chapterPos: chapterPos ?? 0,
        chapterTitle: chapterTitle,
      );

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'durChapterIndex': chapterIndex,
        'durChapterPos': chapterPos ?? 0,
        'durChapterTitle': chapterTitle,
      });
    } catch (e) {
      AppLogger.instance.error('[BookWebController] Error saving progress: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('保存阅读进度失败: ${e.toString()}');
    }
  }

  /// Get chapter list (legacy compatibility)
  Future<ApiResponse<List<Map<String, dynamic>>>> getChapterList(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['url'] ?? params['bookUrl'] ?? params['book_url'];
      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 url/bookUrl 不能为空');
      }

      final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
      final chapterList = chapters.map((chapter) {
        return {
          'index': chapter.index,
          'title': chapter.title,
          'url': chapter.url,
          'bookUrl': chapter.bookUrl,
          'isVolume': chapter.isVolume,
          'isVip': chapter.isVip,
          'isPay': chapter.isPay,
        };
      }).toList();

      return ApiResponse.success(chapterList);
    } catch (e) {
      AppLogger.instance.error(
        '[BookWebController] Error getting chapter list: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取章节列表失败: ${e.toString()}');
    }
  }

  /// 获取封面图片或代理远程图片
  ///
  /// params:
  /// - path/url: 图片路径或 URL
  /// - width: 可选，目标宽度（用于缩放提示）
  ///
  /// 返回图片的代理信息或实际文件数据
  Future<ApiResponse<Map<String, dynamic>>> getCover(
    Map<String, String> params,
  ) async {
    final coverPath = params['path'] ?? params['url'];
    if (coverPath == null || coverPath.isEmpty) {
      throw ApiError.badRequest('图片路径不能为空');
    }

    final widthParam = params['width'];
    final width = widthParam != null ? int.tryParse(widthParam) : null;

    try {
      // 检查是否是本地文件
      if (!coverPath.startsWith('http://') &&
          !coverPath.startsWith('https://')) {
        // 本地文件处理
        final file = File(coverPath);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          return ApiResponse.success({
            'type': 'local',
            'path': coverPath,
            'data': base64Encode(bytes),
            'size': bytes.length,
            'requestedWidth': ?width,
          });
        } else {
          throw ApiError.notFound('图片文件不存在: $coverPath');
        }
      }

      // 远程图片代理
      // 返回代理 URL 信息，让客户端直接请求或通过代理
      return ApiResponse.success({
        'type': 'remote',
        'url': coverPath,
        'proxyUrl':
            '/api/image?url=${Uri.encodeComponent(coverPath)}${width != null ? '&width=$width' : ''}',
        'requestedWidth': ?width,
      });
    } catch (e) {
      AppLogger.instance.error('[BookWebController] Error getting cover: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取封面失败: ${e.toString()}');
    }
  }

  /// 图片代理端点 - 代理远程图片请求
  ///
  /// params:
  /// - url: 远程图片 URL
  /// - width: 可选，目标宽度（返回在响应头中供客户端参考）
  Future<Map<String, dynamic>> proxyImage(Map<String, String> params) async {
    final imageUrl = params['url'];
    if (imageUrl == null || imageUrl.isEmpty) {
      throw ApiError.badRequest('参数 url 不能为空');
    }

    // 安全检查：验证 URL scheme 和 host，防止 SSRF 攻击
    final uri = Uri.tryParse(imageUrl);
    if (uri == null) {
      throw ApiError.badRequest('无效的 URL 格式');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw ApiError.badRequest('仅支持 http/https 协议');
    }
    // 阻止访问内网地址
    if (_isPrivateHost(uri.host)) {
      throw ApiError.badRequest('不允许访问内网地址');
    }

    final widthParam = params['width'];
    final width = widthParam != null ? int.tryParse(widthParam) : null;

    HttpClient? httpClient;
    try {
      // 使用 HttpClient 获取远程图片
      httpClient = HttpClient();
      httpClient.connectionTimeout = const Duration(seconds: 10);

      final request = await httpClient.getUrl(uri);
      request.headers.set(
        'User-Agent',
        'Mozilla/5.0 (compatible; LegadoApp/1.0)',
      );

      final response = await request.close();

      if (response.statusCode != 200) {
        throw ApiError.internal('获取远程图片失败: HTTP ${response.statusCode}');
      }

      // 读取图片数据
      final bytes = await response.fold<List<int>>(
        <int>[],
        (previous, element) => previous..addAll(element),
      );

      // 获取 Content-Type
      final contentType =
          response.headers.contentType?.mimeType ?? 'image/jpeg';

      return {
        'statusCode': 200,
        'contentType': contentType,
        'data': bytes,
        'headers': {
          'Content-Type': contentType,
          'Content-Length': bytes.length.toString(),
          'Cache-Control': 'public, max-age=86400',
          if (width != null) 'X-Requested-Width': width.toString(),
        },
      };
    } catch (e) {
      AppLogger.instance.error('[BookWebController] Error proxying image: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('代理图片失败: ${e.toString()}');
    } finally {
      httpClient?.close();
    }
  }

  /// 获取阅读配置（Web端使用）
  Future<ApiResponse<Map<String, dynamic>>> getReadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final config = {
        // 字体设置
        'fontSize': prefs.getInt('readConfig_fontSize') ?? 18,
        'fontFamily': prefs.getString('readConfig_fontFamily') ?? '',
        'fontWeight': prefs.getInt('readConfig_fontWeight') ?? 400,

        // 间距设置
        'lineSpacing': prefs.getDouble('readConfig_lineSpacing') ?? 1.5,
        'letterSpacing': prefs.getDouble('readConfig_letterSpacing') ?? 0.0,
        'paragraphSpacing':
            prefs.getDouble('readConfig_paragraphSpacing') ?? 1.0,

        // 页面设置
        'pageMode': prefs.getString('readConfig_pageMode') ?? 'scroll',
        'padding': prefs.getInt('readConfig_padding') ?? 16,

        // 颜色设置
        'textColor': prefs.getString('readConfig_textColor') ?? '#333333',
        'backgroundColor':
            prefs.getString('readConfig_backgroundColor') ?? '#FFFFFF',

        // 其他设置
        'brightness': prefs.getDouble('readConfig_brightness') ?? -1.0,
        'keepScreenOn': prefs.getBool('readConfig_keepScreenOn') ?? true,
        'showBattery': prefs.getBool('readConfig_showBattery') ?? true,
        'showTime': prefs.getBool('readConfig_showTime') ?? true,
        'showProgress': prefs.getBool('readConfig_showProgress') ?? true,
      };

      return ApiResponse.success(config);
    } catch (e) {
      AppLogger.instance.error(
        '[BookWebController] Error getting read config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取阅读配置失败: ${e.toString()}');
    }
  }

  /// 保存阅读配置
  Future<ApiResponse<Map<String, dynamic>>> saveReadConfig(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final prefs = await SharedPreferences.getInstance();

      // 字体设置
      if (data.containsKey('fontSize')) {
        await prefs.setInt(
          'readConfig_fontSize',
          _asInt(data['fontSize']) ?? 18,
        );
      }
      if (data.containsKey('fontFamily')) {
        await prefs.setString(
          'readConfig_fontFamily',
          _asString(data['fontFamily']) ?? '',
        );
      }
      if (data.containsKey('fontWeight')) {
        await prefs.setInt(
          'readConfig_fontWeight',
          _asInt(data['fontWeight']) ?? 400,
        );
      }

      // 间距设置
      if (data.containsKey('lineSpacing')) {
        await prefs.setDouble(
          'readConfig_lineSpacing',
          (data['lineSpacing'] as num?)?.toDouble() ?? 1.5,
        );
      }
      if (data.containsKey('letterSpacing')) {
        await prefs.setDouble(
          'readConfig_letterSpacing',
          (data['letterSpacing'] as num?)?.toDouble() ?? 0.0,
        );
      }
      if (data.containsKey('paragraphSpacing')) {
        await prefs.setDouble(
          'readConfig_paragraphSpacing',
          (data['paragraphSpacing'] as num?)?.toDouble() ?? 1.0,
        );
      }

      // 页面设置
      if (data.containsKey('pageMode')) {
        await prefs.setString(
          'readConfig_pageMode',
          _asString(data['pageMode']) ?? 'scroll',
        );
      }
      if (data.containsKey('padding')) {
        await prefs.setInt('readConfig_padding', _asInt(data['padding']) ?? 16);
      }

      // 颜色设置
      if (data.containsKey('textColor')) {
        await prefs.setString(
          'readConfig_textColor',
          _asString(data['textColor']) ?? '#333333',
        );
      }
      if (data.containsKey('backgroundColor')) {
        await prefs.setString(
          'readConfig_backgroundColor',
          _asString(data['backgroundColor']) ?? '#FFFFFF',
        );
      }

      // 其他设置
      if (data.containsKey('brightness')) {
        await prefs.setDouble(
          'readConfig_brightness',
          (data['brightness'] as num?)?.toDouble() ?? -1.0,
        );
      }
      if (data.containsKey('keepScreenOn')) {
        await prefs.setBool(
          'readConfig_keepScreenOn',
          data['keepScreenOn'] == true,
        );
      }
      if (data.containsKey('showBattery')) {
        await prefs.setBool(
          'readConfig_showBattery',
          data['showBattery'] == true,
        );
      }
      if (data.containsKey('showTime')) {
        await prefs.setBool('readConfig_showTime', data['showTime'] == true);
      }
      if (data.containsKey('showProgress')) {
        await prefs.setBool(
          'readConfig_showProgress',
          data['showProgress'] == true,
        );
      }

      return ApiResponse.success({
        'message': '阅读配置已保存',
        'updatedKeys': data.keys.toList(),
      });
    } catch (e) {
      AppLogger.instance.error(
        '[BookWebController] Error saving read config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('保存阅读配置失败: ${e.toString()}');
    }
  }

  /// 上传本地书籍（支持 Base64 编码的文件内容）
  ///
  /// POST body: {
  ///   "fileName": "book.txt",
  ///   "fileContent": "base64 encoded content"
  /// }
  Future<ApiResponse<Map<String, dynamic>>> addLocalBook(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final fileName = _asString(data['fileName']);
      final fileContent = _asString(data['fileContent']);

      if (fileName == null || fileName.isEmpty) {
        throw ApiError.badRequest('缺少必要字段：fileName');
      }
      if (fileContent == null || fileContent.isEmpty) {
        throw ApiError.badRequest('缺少必要字段：fileContent');
      }

      // 安全处理：防止路径遍历攻击
      final sanitizedFileName = _sanitizeFileName(fileName);
      if (sanitizedFileName.isEmpty) {
        throw ApiError.badRequest('无效的文件名');
      }

      // 检查文件类型
      final extension = path.extension(sanitizedFileName).toLowerCase();
      if (!BookFileFormats.dottedExtensions.contains(extension)) {
        throw ApiError.badRequest(
          '不支持的文件格式: $extension，仅支持 ${BookFileFormats.displayNames}',
        );
      }

      // 解码 Base64 内容
      final bytes = base64Decode(fileContent);

      // 文件大小限制检查（默认 100MB）
      const maxFileSizeBytes = 100 * 1024 * 1024; // 100 MB
      if (bytes.length > maxFileSizeBytes) {
        throw ApiError.badRequest(
          '文件大小超出限制：${(bytes.length / (1024 * 1024)).toStringAsFixed(2)} MB，最大允许 100 MB',
        );
      }

      // 保存文件到缓存目录
      final tempDir = await _fileService.getCacheDirectory();
      final tempFile = File(
        path.join(tempDir.path, 'upload_$sanitizedFileName'),
      );
      await tempFile.writeAsBytes(bytes);

      try {
        // 解析书籍和章节
        Book book;
        List<BookChapter> chapters;

        if (extension == '.txt') {
          book = await _txtParser.parseBook(tempFile);
          chapters = await _txtParser.parseChapters(tempFile);
        } else if (extension == '.epub') {
          book = await _epubParser.parseBook(tempFile);
          chapters = await _epubParser.parseChapters(tempFile);
        } else {
          book = await _pdfParser.parseBook(tempFile);
          chapters = await _pdfParser.parseChapters(tempFile);
        }

        // 复制文件到应用文档目录
        final copiedFile = await _fileService.copyFileToBooks(
          tempFile,
          sanitizedFileName,
        );
        final relativePath = 'books/${path.basename(copiedFile.path)}';

        // 更新书籍信息
        book = book.copyWith(
          bookUrl: relativePath,
          totalChapterNum: chapters.length,
          lastCheckTime: DateTime.now().millisecondsSinceEpoch,
        );

        // 更新章节的 bookUrl
        final List<BookChapter> updatedChapters = extension == '.pdf'
            ? _pdfParser.createChaptersForBook(
                relativePath,
                chapters.fold<int>(
                  0,
                  (maxPage, chapter) =>
                      (chapter.end ?? 0) > maxPage ? chapter.end! : maxPage,
                ),
              )
            : chapters.map((chapter) {
                return chapter.copyWith(
                  bookUrl: relativePath,
                  url: '$relativePath#${chapter.index}',
                );
              }).toList();

        // 保存到数据库
        await _bookRepository.insertOrUpdateBook(book);
        if (updatedChapters.isNotEmpty) {
          await _chapterRepository.insertOrUpdateChapters(updatedChapters);
        }

        // 清理临时文件
        try {
          await tempFile.delete();
        } catch (_) {}

        return ApiResponse.success({
          'bookUrl': book.bookUrl,
          'name': book.name,
          'author': book.author,
          'totalChapterNum': chapters.length,
          'message': '书籍导入成功',
        });
      } finally {
        // 确保临时文件被清理
        if (await tempFile.exists()) {
          try {
            await tempFile.delete();
          } catch (_) {}
        }
      }
    } catch (e) {
      AppLogger.instance.error(
        '[BookWebController] Error adding local book: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('导入本地书籍失败: ${e.toString()}');
    }
  }

  /// 刷新书籍目录（从书源重新获取）
  Future<ApiResponse<Map<String, dynamic>>> refreshToc(
    Map<String, String> params,
  ) async {
    try {
      final bookUrl = params['url'] ?? params['bookUrl'];
      if (bookUrl == null || bookUrl.isEmpty) {
        throw ApiError.badRequest('参数 url/bookUrl 不能为空');
      }

      // 获取书籍
      final book = await _bookRepository.getBookByUrl(bookUrl);
      if (book == null) {
        throw ApiError.notFound('书籍不存在: $bookUrl');
      }

      // 获取书源
      final origin = book.origin;
      if (origin.isEmpty) {
        throw ApiError.badRequest('书籍没有关联书源');
      }

      final bookSource = await _bookSourceRepository.getBookSourceByUrl(origin);
      if (bookSource == null) {
        throw ApiError.notFound('书源不存在: $origin');
      }

      // 使用书源服务刷新目录
      final chapters = await _bookSourceService.getChapterList(
        bookSource,
        book,
        timeout: const Duration(seconds: 30),
      );

      // 安全检查：只有获取到新章节后才更新数据库，避免数据丢失
      if (chapters.isEmpty) {
        throw ApiError.internal('获取目录失败：未能从书源获取到章节');
      }

      await _chapterRepository.replaceToc(book, chapters);

      // 返回新的章节列表
      final chapterList = chapters.map((chapter) {
        return {
          'index': chapter.index,
          'title': chapter.title,
          'url': chapter.url,
          'bookUrl': chapter.bookUrl,
          'isVolume': chapter.isVolume,
          'isVip': chapter.isVip,
          'isPay': chapter.isPay,
        };
      }).toList();

      return ApiResponse.success({
        'bookUrl': bookUrl,
        'totalChapterNum': chapters.length,
        'chapters': chapterList,
        'message': '目录已刷新',
      });
    } catch (e) {
      AppLogger.instance.error('[BookWebController] Error refreshing toc: $e');
      if (e is ApiError) rethrow;
      throw ApiError.internal('刷新目录失败: ${e.toString()}');
    }
  }

  /// Utility: convert dynamic to String
  String? _asString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return null;
  }

  /// Utility: convert dynamic to int
  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// 检查是否为内网/私有地址，防止 SSRF 攻击
  bool _isPrivateHost(String host) {
    // 检查 localhost
    if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
      return true;
    }

    // 尝试解析为 IP 地址
    final ip = InternetAddress.tryParse(host);
    if (ip != null) {
      final bytes = ip.rawAddress;

      // IPv4 私有地址段
      if (bytes.length == 4) {
        // 10.0.0.0/8
        if (bytes[0] == 10) return true;
        // 172.16.0.0/12
        if (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) return true;
        // 192.168.0.0/16
        if (bytes[0] == 192 && bytes[1] == 168) return true;
        // 169.254.0.0/16 (link-local)
        if (bytes[0] == 169 && bytes[1] == 254) return true;
        // 127.0.0.0/8 (loopback)
        if (bytes[0] == 127) return true;
        // 0.0.0.0/8
        if (bytes[0] == 0) return true;
      }

      // IPv6 私有地址
      if (bytes.length == 16) {
        // ::1 loopback
        if (ip.isLoopback) return true;
        // fc00::/7 (Unique Local Address)
        if (bytes[0] == 0xfc || bytes[0] == 0xfd) return true;
        // fe80::/10 (Link-Local)
        if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true;
      }
    }

    // 检查常见内网域名模式
    if (host.endsWith('.local') ||
        host.endsWith('.internal') ||
        host.endsWith('.intranet') ||
        host.contains('.corp.') ||
        host.contains('.home.')) {
      return true;
    }

    return false;
  }

  /// 安全处理文件名，防止路径遍历攻击
  ///
  /// - 提取基础文件名（移除路径部分）
  /// - 移除控制字符和特殊字符
  /// - 拒绝包含路径分隔符的文件名
  String _sanitizeFileName(String fileName) {
    // 提取基础文件名，移除路径部分
    var sanitized = path.basename(fileName);

    // 移除控制字符 (ASCII 0-31) 和其他危险字符
    sanitized = sanitized.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*\\]'), '');

    // 检查是否包含路径分隔符（二次检查）
    if (sanitized.contains('/') || sanitized.contains('\\')) {
      return '';
    }

    // 检查特殊名称
    if (sanitized == '.' || sanitized == '..') {
      return '';
    }

    return sanitized.trim();
  }
}
