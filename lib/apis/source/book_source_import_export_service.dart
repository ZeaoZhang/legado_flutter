import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/utils/book_source_rule_validator.dart';
import 'package:legado_ios/utils/logger.dart';

/// Import/Export result
class ImportExportResult {
  final bool success;
  final String message;
  final int totalCount;
  final int successCount;
  final int failedCount;
  final int addedCount;
  final int updatedCount;
  final int skippedCount;
  final Set<String> writtenSourceUrls;
  final List<String> errors;
  final List<String> warnings;
  final String? filePath;

  ImportExportResult({
    required this.success,
    required this.message,
    this.totalCount = 0,
    this.successCount = 0,
    this.failedCount = 0,
    this.addedCount = 0,
    this.updatedCount = 0,
    this.skippedCount = 0,
    this.writtenSourceUrls = const {},
    this.errors = const [],
    this.warnings = const [],
    this.filePath,
  });

  ImportExportResult withPreviewIssues(
    List<String> errors,
    List<String> warnings,
  ) {
    if (errors.isEmpty && warnings.isEmpty) return this;
    return ImportExportResult(
      success: success,
      message: message,
      totalCount: totalCount + errors.length,
      successCount: successCount,
      failedCount: failedCount + errors.length,
      addedCount: addedCount,
      updatedCount: updatedCount,
      skippedCount: skippedCount,
      writtenSourceUrls: writtenSourceUrls,
      errors: [...this.errors, ...errors],
      warnings: [...this.warnings, ...warnings],
      filePath: filePath,
    );
  }

  Map<String, dynamic> toJson() => {
    'success': success,
    'message': message,
    'totalCount': totalCount,
    'successCount': successCount,
    'failedCount': failedCount,
    'errors': errors,
    'warnings': warnings,
    'filePath': filePath,
  };
}

/// Import source types
enum ImportSourceType { file, url, qrcode, clipboard }

/// Export format types
enum ExportFormat { json, legadoJson, txt }

/// Import/Export configuration
class ImportExportConfig {
  final bool validateSources;
  final bool overwriteExisting;
  final bool enableDebugLog;
  final List<String> excludeGroups;
  final List<String> includeGroups;

  const ImportExportConfig({
    this.validateSources = true,
    this.overwriteExisting = false,
    this.enableDebugLog = false,
    this.excludeGroups = const [],
    this.includeGroups = const [],
  });
}

/// 校验结果（私有类）
class _ValidationResult {
  final BookSource source;
  final List<String> warnings;

  _ValidationResult(this.source, this.warnings);
}

@visibleForTesting
String normalizeImportFileReadError(
  dynamic error, {
  String? filePath,
  bool? isMacOS,
}) {
  if (error is FileSystemException) {
    final errorCode = error.osError?.errorCode;
    final message = error.message.toLowerCase();
    final isPermissionDenied =
        errorCode == 1 ||
        message.contains('operation not permitted') ||
        message.contains('permission denied');

    if ((isMacOS ?? Platform.isMacOS) && isPermissionDenied) {
      final pathLabel = filePath == null || filePath.isEmpty
          ? '该文件'
          : '文件 $filePath';
      return '$pathLabel 无法直接读取。macOS 沙盒通常只允许访问应用容器内文件或当前文件选择器授权的文件。\n'
          '请改用“选择文件”重新授权，或先把文件复制到应用文稿目录后再导入。';
    }
  }

  if (error is Exception) {
    return error.toString().replaceFirst('Exception: ', '');
  }

  return '读取文件失败: ${error.toString()}';
}

/// Book source batch import/export service
class BookSourceImportExportService {
  final Dio _dio = Dio();
  final BookSourceRepository _repository;
  late Directory _tempDir;
  bool _initialized = false;

  BookSourceImportExportService({
    required DatabaseService databaseService,
    HttpClientAdapter? httpClientAdapter,
  }) : _repository = BookSourceRepository(databaseService: databaseService) {
    if (httpClientAdapter != null) _dio.httpClientAdapter = httpClientAdapter;
    _setupDio();
  }

  void _setupDio() {
    _dio.options.connectTimeout = const Duration(seconds: 60);
    _dio.options.receiveTimeout = const Duration(seconds: 60);
    _dio.options.followRedirects = true;
    _dio.options.maxRedirects = 5;
    _dio.options.headers.addAll({
      'User-Agent':
          'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
      'Accept-Encoding': 'gzip, deflate',
      'Connection': 'keep-alive',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache',
    });
  }

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final tempDir = await getTemporaryDirectory();
      _tempDir = Directory('${tempDir.path}/legado_import_export');
      if (!await _tempDir.exists()) {
        await _tempDir.create(recursive: true);
      }
      _initialized = true;
      AppLogger.instance.debug(
        '[ImportExportService] Initialized at ${_tempDir.path}',
      );
    } catch (e) {
      AppLogger.instance.error('[ImportExportService] Initialize failed: $e');
    }
  }

  /// Check if error is retryable
  bool _isRetryableError(dynamic error) {
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.connectionError:
          return true;
        case DioExceptionType.badResponse:
          // Retry on server errors (5xx) but not client errors (4xx)
          final statusCode = error.response?.statusCode;
          return statusCode != null && statusCode >= 500;
        case DioExceptionType.unknown:
          // Retry on network-related unknown errors
          final errorMsg = error.message?.toLowerCase() ?? '';
          return errorMsg.contains('connection') ||
              errorMsg.contains('timeout') ||
              errorMsg.contains('network') ||
              errorMsg.contains('socket') ||
              errorMsg.contains('reset by peer') ||
              errorMsg.contains('host');
        default:
          return error.type.name == 'transformTimeout';
      }
    }

    // Retry on socket exceptions
    if (error is SocketException) {
      return true;
    }

    // Retry on timeout exceptions
    if (error is TimeoutException) {
      return true;
    }

    return false;
  }

  /// Get user-friendly error message
  String _getErrorMessage(dynamic error) {
    if (error is DioException) {
      switch (error.type.name) {
        case 'connectionTimeout':
          return '网络连接超时，请检查网络连接后重试';
        case 'sendTimeout':
          return '发送数据超时，请检查网络连接后重试';
        case 'receiveTimeout':
          return '接收数据超时，服务器响应缓慢，请稍后重试';
        case 'transformTimeout':
          return '响应数据转换超时，请稍后重试';
        case 'connectionError':
          final msg = error.message?.toLowerCase() ?? '';
          if (msg.contains('reset by peer')) {
            return '网络连接被重置，请检查网络连接或稍后重试';
          } else if (msg.contains('host')) {
            return 'DNS解析失败，无法连接到服务器，请检查网址是否正确';
          } else if (msg.contains('ssl') || msg.contains('certificate')) {
            return 'SSL/TLS证书验证失败，服务器证书可能无效或过期';
          }
          return '网络连接错误: ${error.message}';
        case 'badResponse':
          final statusCode = error.response?.statusCode;
          if (statusCode == 400) {
            return 'HTTP 400: 请求格式错误';
          } else if (statusCode == 401) {
            return 'HTTP 401: 需要身份验证，请检查访问权限';
          } else if (statusCode == 403) {
            return 'HTTP 403: 访问被拒绝，可能需要登录或权限不足';
          } else if (statusCode == 404) {
            return 'HTTP 404: 资源不存在，请检查URL是否正确';
          } else if (statusCode == 429) {
            return 'HTTP 429: 请求过于频繁，请稍后再试';
          } else if (statusCode != null && statusCode >= 500) {
            return 'HTTP $statusCode: 服务器错误，请稍后重试';
          }
          return 'HTTP错误: ${statusCode ?? "未知"}';
        case 'cancel':
          return '请求已取消';
        case 'badCertificate':
          return 'SSL证书验证失败，服务器证书不受信任';
        case 'unknown':
        default:
          final msg = error.message?.toLowerCase() ?? '';
          if (msg.contains('socket')) {
            return '网络Socket错误，连接异常断开';
          }
          return '未知网络错误: ${error.message}';
      }
    }

    if (error is SocketException) {
      return '网络Socket异常: ${error.message}';
    }

    if (error is TimeoutException) {
      return '操作超时: ${error.message ?? "请求响应时间过长"}';
    }

    if (error is FormatException) {
      return '数据格式错误: ${error.message}';
    }

    return '发生错误: ${error.toString()}';
  }

  /// Retry with exponential backoff
  Future<T> _retryWithBackoff<T>(
    Future<T> Function() operation, {
    int maxRetries = 3,
    Duration initialDelay = const Duration(seconds: 2),
    Function(String)? onProgress,
  }) async {
    int attempt = 0;
    Duration delay = initialDelay;

    while (true) {
      try {
        attempt++;
        if (attempt > 1 && onProgress != null) {
          onProgress('重试中... ($attempt/$maxRetries)');
        }

        return await operation();
      } catch (e) {
        final isLastAttempt = attempt >= maxRetries;
        final shouldRetry = _isRetryableError(e);

        if (!shouldRetry || isLastAttempt) {
          rethrow;
        }

        AppLogger.instance.error(
          '[ImportExportService] Attempt $attempt failed: $e. Retrying in ${delay.inSeconds}s...',
        );

        if (onProgress != null) {
          onProgress('第$attempt次尝试失败，等待${delay.inSeconds}秒后重试...');
        }

        await Future.delayed(delay);

        // Exponential backoff: 2s, 4s, 8s
        delay = Duration(seconds: delay.inSeconds * 2);
      }
    }
  }

  /// 从URL下载内容（仅下载，不解析或导入）
  ///
  /// 用于预览模式，只下载内容而不保存到数据库
  /// [url] 下载地址
  /// [onProgress] 进度回调
  /// 返回下载的内容字符串，失败时抛出异常
  Future<String> fetchContentFromUrl(
    String url, {
    Function(String)? onProgress,
  }) async {
    url = url.trim();
    if (!_isHttpUrl(url)) {
      throw const FormatException('下载地址必须是带主机的 HTTP(S) URL');
    }
    if (!_initialized) await initialize();

    try {
      onProgress?.call('正在下载: $url');

      // Download content from URL with retry logic
      final response = await _retryWithBackoff<Response>(
        () async {
          return await _dio.get(
            url,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (status) => status != null && status < 500,
            ),
          );
        },
        maxRetries: 3,
        initialDelay: const Duration(seconds: 2),
        onProgress: onProgress,
      );

      // Check response status
      if (response.statusCode != 200) {
        final errorMessage = response.statusCode == 404
            ? 'HTTP 404: 资源不存在，请检查URL是否正确'
            : response.statusCode == 403
            ? 'HTTP 403: 访问被拒绝，可能需要登录或权限不足'
            : response.statusCode == 401
            ? 'HTTP 401: 需要身份验证'
            : 'HTTP错误: ${response.statusCode}';

        throw Exception(errorMessage);
      }

      final contentTypes = response.headers[Headers.contentTypeHeader];
      if (contentTypes != null && contentTypes.any(_isHtmlContentType)) {
        throw const FormatException('URL 返回了 HTML 页面，请提供书源 JSON 下载地址');
      }

      // Validate response data
      String content;
      if (response.data is String) {
        content = response.data as String;
      } else if (response.data != null) {
        content = response.data.toString();
      } else {
        throw Exception('服务器返回空响应');
      }

      // Check for empty content
      if (content.isEmpty) {
        throw Exception('URL返回空内容，请检查URL是否正确');
      }

      onProgress?.call('下载完成');
      return content;
    } catch (e) {
      AppLogger.instance.error(
        '[ImportExportService] Fetch content from URL error: $e',
      );

      if (e is Exception) {
        rethrow;
      }

      final errorMessage = _getErrorMessage(e);
      throw Exception('从URL下载失败: $errorMessage');
    }
  }

  static bool _isHtmlContentType(String value) {
    final separator = value.indexOf(';');
    final mime = (separator < 0 ? value : value.substring(0, separator))
        .trim()
        .toLowerCase();
    return mime == 'text/html' || mime == 'application/xhtml+xml';
  }

  /// Import sources from URL with retry logic
  Future<ImportExportResult> importFromUrl(
    String url, {
    ImportExportConfig? config,
    Function(String)? onProgress,
  }) async {
    if (!_initialized) await initialize();

    config ??= const ImportExportConfig();

    try {
      // 下载内容
      final content = await fetchContentFromUrl(url, onProgress: onProgress);

      // 解析并导入
      onProgress?.call('正在解析内容...');
      return await importFromContent(content, config, onProgress);
    } catch (e) {
      AppLogger.instance.error(
        '[ImportExportService] Import from URL error: $e',
      );

      final errorMessage = e is Exception
          ? e.toString().replaceFirst('Exception: ', '')
          : _getErrorMessage(e);
      return ImportExportResult(success: false, message: errorMessage);
    }
  }

  /// 从文件读取内容（仅读取，不解析或导入）
  ///
  /// 用于预览模式，只读取文件内容而不保存到数据库
  /// [filePath] 文件路径，如果为null则弹出文件选择器
  /// [onProgress] 进度回调
  /// 返回文件内容字符串，失败时抛出异常
  Future<String> fetchContentFromFile({
    String? filePath,
    Function(String)? onProgress,
  }) async {
    if (!_initialized) await initialize();

    String? selectedPath = filePath;

    try {
      PlatformFile? platformFile;

      // If no file path provided, let user pick file
      if (selectedPath == null) {
        // macOS/Desktop 平台不需要 withData，直接使用文件路径
        // iOS 平台需要 withData 来获取文件内容
        final isDesktop =
            !kIsWeb &&
            (Platform.isMacOS || Platform.isLinux || Platform.isWindows);

        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json', 'txt'],
          allowMultiple: false,
          withData: !isDesktop, // 仅 iOS/Android 需要此参数
        );

        if (result == null || result.files.isEmpty) {
          throw Exception('未选择文件');
        }

        platformFile = result.files.first;
        selectedPath = platformFile.path;
      }

      onProgress?.call('读取文件...');

      String content;

      // 优先使用文件路径读取（Desktop/Android）
      if (selectedPath != null) {
        final file = File(selectedPath);
        if (await file.exists()) {
          content = await file.readAsString();
          onProgress?.call('文件读取完成: $selectedPath');
        } else {
          throw Exception('文件不存在: $selectedPath');
        }
      }
      // iOS平台可能path为null，使用bytes读取
      else if (platformFile != null) {
        final bytes = platformFile.bytes;
        if (bytes != null) {
          content = utf8.decode(bytes);
          onProgress?.call('文件读取完成: ${platformFile.name}');
        } else {
          throw Exception('无法读取文件内容（bytes为空）');
        }
      } else {
        throw Exception('文件路径无效且无法获取文件数据');
      }

      if (content.isEmpty) {
        throw Exception('文件内容为空');
      }

      return content;
    } catch (e) {
      AppLogger.instance.error(
        '[ImportExportService] Fetch content from file error: $e',
      );
      throw Exception(normalizeImportFileReadError(e, filePath: selectedPath));
    }
  }

  /// Import sources from file
  Future<ImportExportResult> importFromFile({
    String? filePath,
    ImportExportConfig? config,
    Function(String)? onProgress,
  }) async {
    if (!_initialized) await initialize();

    config ??= const ImportExportConfig();

    try {
      // 读取文件内容
      final content = await fetchContentFromFile(
        filePath: filePath,
        onProgress: onProgress,
      );

      // 解析并导入
      return await importFromContent(content, config, onProgress);
    } catch (e) {
      AppLogger.instance.error(
        '[ImportExportService] Import from file error: $e',
      );

      final errorMessage = e is Exception
          ? e.toString().replaceFirst('Exception: ', '')
          : e.toString();
      return ImportExportResult(success: false, message: errorMessage);
    }
  }

  // Classify before decoding: broken JSON must never become URL text.
  List<({String label, Object? value})> _classifyImportContent(String content) {
    final input = content.trim();
    if (input.startsWith('{') || input.startsWith('[')) {
      final Object? decoded;
      try {
        decoded = jsonDecode(input);
      } on FormatException {
        throw const FormatException('JSON 格式错误，请检查书源 JSON 后重试');
      }
      final Object? payload =
          decoded is Map<String, dynamic> &&
              !decoded.containsKey('bookSourceUrl') &&
              decoded.containsKey('sources')
          ? decoded['sources']
          : decoded;
      final entries = payload is List ? payload : [payload];
      return [
        for (var i = 0; i < entries.length; i++)
          (label: '第${i + 1}个书源', value: entries[i]),
      ];
    }

    if (input.startsWith('<')) {
      throw const FormatException(
        '不支持 HTML 或 XML，请提供书源 JSON 或每行一个 HTTP(S) URL',
      );
    }

    final lines = content.split(RegExp(r'\r\n|\n|\r'));
    return [
      for (var i = 0; i < lines.length; i++)
        if (lines[i].trim().isNotEmpty)
          (label: '第${i + 1}行', value: {'bookSourceUrl': lines[i].trim()}),
    ];
  }

  static final _invalidUrlCharacters = RegExp(
    r'[\s\x00-\x1f\x7f<>"\\]|%(?![0-9a-fA-F]{2})',
  );

  // Inspect the raw authority: Uri can normalize escaped host characters and
  // erase explicit ports, such as an empty port or the scheme's default port.
  static final _httpAuthority = RegExp(
    r'^https?://(?:[^/?#@]*@)?(\[[^\]]+\]|[^:/?#@]+)(?::([0-9]+))?(?=[/?#]|$)',
    caseSensitive: false,
  );
  static final _dnsLabel = RegExp(
    r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$',
  );
  static final _numericHost = RegExp(
    r'^(?:[0-9]+|0[xX][0-9a-fA-F]+)(?:\.(?:[0-9]+|0[xX][0-9a-fA-F]+))*$',
  );
  static final _ipv4Octet = RegExp(r'^(?:0|[1-9][0-9]{0,2})$');

  static bool _isHttpUrl(String address) {
    if (_invalidUrlCharacters.hasMatch(address)) return false;
    final authority = _httpAuthority.firstMatch(address);
    if (authority == null) return false;

    final portText = authority[2];
    if (portText != null) {
      final port = int.tryParse(portText, radix: 10);
      if (port == null || port < 1 || port > 65535) return false;
    }

    final uri = Uri.tryParse(address);
    if (uri == null) return false;
    final host = authority[1]!;
    if (host.startsWith('[')) {
      // Uri validates bracketed IPv6, including compressed literals.
      return uri.host.contains(':');
    }

    final name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
    if (name.length > 253) return false;
    final labels = name.split('.');
    if (_numericHost.hasMatch(name)) {
      return name == host &&
          labels.length == 4 &&
          labels.every(
            (octet) => _ipv4Octet.hasMatch(octet) && int.parse(octet) <= 255,
          );
    }
    return labels.every(_dnsLabel.hasMatch);
  }

  BookSource _parseImportEntry(Object? value, int index) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('书源必须是 JSON 对象');
    }

    final rawAddress = value['bookSourceUrl'];
    final address = rawAddress is String ? rawAddress.trim() : '';
    if (!_isHttpUrl(address)) {
      throw const FormatException('书源地址必须是带主机的 HTTP(S) URL');
    }

    value['bookSourceUrl'] = address;
    if (!value.containsKey('bookSourceName') ||
        value['bookSourceName'].toString().isEmpty) {
      value['bookSourceName'] = '未命名书源${index + 1}';
    }
    // The model's legacy fallback also reads the snake_case key. Keep it
    // from overriding the address that was just validated.
    value.remove('book_source_url');
    return BookSource.fromJson(value);
  }

  String _importEntryError(String label, Object error) =>
      '$label：${error is FormatException ? error.message : '解析失败，请检查书源字段'}';

  static const _emptyContentError = '没有找到书源，请提供书源 JSON 或每行一个 HTTP(S) URL';

  /// Import sources from content string
  Future<ImportExportResult> importFromContent(
    String content,
    ImportExportConfig config,
    Function(String)? onProgress,
  ) async {
    try {
      onProgress?.call('解析书源数据...');

      final sourceData = _classifyImportContent(content);
      if (sourceData.isEmpty) {
        return ImportExportResult(
          success: false,
          message: _emptyContentError,
          errors: [_emptyContentError],
        );
      }

      onProgress?.call('处理 ${sourceData.length} 个书源...');

      final List<BookSource> sources = [];
      final List<String> errors = [];
      final List<String> warnings = [];

      for (int i = 0; i < sourceData.length; i++) {
        try {
          final source = _parseImportEntry(sourceData[i].value, i);

          // 对齐 legado：规则校验仅提示，不阻止导入
          if (config.validateSources) {
            final validationResult = BookSourceRuleValidator.validate(source);
            final issues = [
              ...validationResult.errors,
              ...validationResult.warnings,
            ];
            if (issues.isNotEmpty) {
              final name = source.bookSourceName.isNotEmpty
                  ? source.bookSourceName
                  : source.bookSourceUrl;
              warnings.add('书源 "$name" 规则校验提示: ${issues.join('；')}');
            }
          }

          sources.add(source);

          if (config.enableDebugLog) {
            AppLogger.instance.debug(
              '[ImportExportService] Parsed source: ${source.bookSourceName}',
            );
          }
        } catch (e) {
          errors.add(_importEntryError(sourceData[i].label, e));
          if (config.enableDebugLog) {
            AppLogger.instance.error('[ImportExportService] Parse error: $e');
          }
        }

        // Update progress
        if ((i + 1) % 10 == 0 || i == sourceData.length - 1) {
          onProgress?.call('已处理 ${i + 1}/${sourceData.length} 个书源');
        }
      }

      if (sources.isEmpty) {
        return ImportExportResult(
          success: false,
          message: errors.first,
          totalCount: sourceData.length,
          failedCount: sourceData.length,
          errors: errors,
        );
      }

      // Check for mobile User-Agent warnings
      for (final source in sources) {
        // Only check sources with explore function enabled
        if (source.exploreUrl != null && source.exploreUrl!.isNotEmpty) {
          final userAgent = _extractUserAgent(source.header);
          if (UserAgentRotator.isMobileUserAgent(userAgent)) {
            warnings.add(
              '${source.bookSourceName}: 检测到移动端 User-Agent,可能导致发现功能异常。\n'
              '建议: 移除自定义 UA 或使用桌面端 UA',
            );
          }
        }
      }

      // Save sources to database
      onProgress?.call('保存书源到数据库...');

      int dbSuccessCount = 0;
      int dbFailedCount = 0;
      final dbErrors = <String>[];

      try {
        if (config.overwriteExisting) {
          // Overwrite mode: use batch insert with REPLACE conflict algorithm
          // This will replace existing sources with the same URL
          onProgress?.call('保存 ${sources.length} 个书源 (覆盖模式)...');

          try {
            await _repository.insertOrUpdateBookSources(sources);
            dbSuccessCount = sources.length;

            if (config.enableDebugLog) {
              AppLogger.instance.debug(
                '[ImportExportService] Batch saved ${sources.length} sources with overwrite',
              );
            }
          } catch (e) {
            // If batch operation fails, fall back to individual saves
            AppLogger.instance.error(
              '[ImportExportService] Batch save failed, trying individual saves: $e',
            );

            for (int i = 0; i < sources.length; i++) {
              try {
                await _repository.insertOrUpdateBookSource(sources[i]);
                dbSuccessCount++;

                if ((i + 1) % 50 == 0 || i == sources.length - 1) {
                  onProgress?.call('已保存 ${i + 1}/${sources.length} 个书源');
                }
              } catch (saveError) {
                dbFailedCount++;
                final errorMsg =
                    '保存书源 "${sources[i].bookSourceName}" 失败: ${saveError.toString()}';
                dbErrors.add(errorMsg);

                if (config.enableDebugLog) {
                  AppLogger.instance.debug('[ImportExportService] $errorMsg');
                }
              }
            }
          }
        } else {
          // Skip existing mode: check each source before saving
          onProgress?.call('检查并保存 ${sources.length} 个书源 (跳过已存在)...');

          for (int i = 0; i < sources.length; i++) {
            try {
              final source = sources[i];

              // Check if source already exists
              final exists = await _repository.bookSourceExists(
                source.bookSourceUrl,
              );

              if (exists) {
                dbFailedCount++;
                dbErrors.add('书源 "${source.bookSourceName}" 已存在，跳过');

                if (config.enableDebugLog) {
                  AppLogger.instance.debug(
                    '[ImportExportService] Source ${source.bookSourceUrl} already exists, skipping',
                  );
                }
              } else {
                // Insert new source
                await _repository.insertOrUpdateBookSource(source);
                dbSuccessCount++;

                if (config.enableDebugLog) {
                  AppLogger.instance.debug(
                    '[ImportExportService] Saved new source: ${source.bookSourceName}',
                  );
                }
              }

              // Update progress every 20 sources or at the end
              if ((i + 1) % 20 == 0 || i == sources.length - 1) {
                onProgress?.call(
                  '已处理 ${i + 1}/${sources.length} 个书源 (成功: $dbSuccessCount, 跳过: $dbFailedCount)',
                );
              }
            } catch (saveError) {
              dbFailedCount++;
              final errorMsg =
                  '保存书源 "${sources[i].bookSourceName}" 失败: ${saveError.toString()}';
              dbErrors.add(errorMsg);

              if (config.enableDebugLog) {
                AppLogger.instance.debug('[ImportExportService] $errorMsg');
              }
            }
          }
        }

        // Merge parsing errors and database errors
        final allErrors = [...errors, ...dbErrors];

        if (dbSuccessCount == 0) {
          return ImportExportResult(
            success: false,
            message: '没有成功保存的书源',
            totalCount: sourceData.length,
            successCount: 0,
            failedCount: sourceData.length,
            errors: allErrors,
          );
        }

        // Build result message
        final messageBuffer = StringBuffer();
        messageBuffer.write('成功导入 $dbSuccessCount 个书源');

        final totalFailed = sourceData.length - dbSuccessCount;
        if (totalFailed > 0) {
          if (config.overwriteExisting) {
            messageBuffer.write('，$totalFailed 个失败');
          } else {
            messageBuffer.write('，$totalFailed 个跳过或失败');
          }
        }

        return ImportExportResult(
          success: true,
          message: messageBuffer.toString(),
          totalCount: sourceData.length,
          successCount: dbSuccessCount,
          failedCount: dbFailedCount + (sourceData.length - sources.length),
          errors: allErrors,
          warnings: warnings,
        );
      } catch (e) {
        AppLogger.instance.error(
          '[ImportExportService] Database save error: $e',
        );

        return ImportExportResult(
          success: false,
          message: '数据库保存失败: ${e.toString()}',
          totalCount: sourceData.length,
          successCount: dbSuccessCount,
          failedCount: sourceData.length - dbSuccessCount,
          errors: [...errors, ...dbErrors, '数据库错误: ${e.toString()}'],
        );
      }
    } on FormatException catch (e) {
      return ImportExportResult(
        success: false,
        message: e.message,
        errors: [e.message],
      );
    } catch (e) {
      AppLogger.instance.error(
        '[ImportExportService] Import content error: $e',
      );
      return ImportExportResult(
        success: false,
        message: '导入失败: ${e.toString()}',
      );
    }
  }

  /// 解析并生成导入预览
  ///
  /// 解析导入内容并与现有书源对比，生成预览列表供用户决策
  /// [content] 导入的内容字符串
  /// [onProgress] 进度回调
  /// 返回 ImportPreviewResult 包含所有预览条目
  Future<ImportPreviewResult> parseAndPreview(
    String content, {
    Function(String)? onProgress,
  }) async {
    try {
      onProgress?.call('解析书源数据...');

      final sourceData = _classifyImportContent(content);
      if (sourceData.isEmpty) {
        return ImportPreviewResult(items: [], errors: [_emptyContentError]);
      }

      onProgress?.call('分析 ${sourceData.length} 个书源...');

      final List<ImportPreviewItem> items = [];
      final List<String> errors = [];
      final List<String> warnings = [];

      Map<String, BookSource>? existingSourcesMap;

      for (int i = 0; i < sourceData.length; i++) {
        try {
          final source = _parseImportEntry(sourceData[i].value, i);

          // 校验和修复书源
          final validationResult = _validateAndFixSource(source);
          final validatedSource = validationResult.source;
          final validationWarnings = <String>[...validationResult.warnings];

          final ruleIssues = BookSourceRuleValidator.validateSource(
            validatedSource,
          );
          if (ruleIssues.isNotEmpty) {
            validationWarnings.add('规则校验提示: ${ruleIssues.join('；')}');
          }

          // Query only when there is a valid source to compare. A storage
          // failure makes conflict decisions unsafe for the entire batch.
          if (existingSourcesMap == null) {
            try {
              existingSourcesMap = {
                for (final existing in await _repository.getAllBookSources())
                  existing.bookSourceUrl: existing,
              };
            } catch (e) {
              AppLogger.instance.error(
                '[ImportExportService] Preview conflict lookup failed: $e',
              );
              return ImportPreviewResult(
                items: [],
                errors: ['无法读取本地书源数据库以检查冲突，请检查设备存储后重试。'],
              );
            }
          }
          final existingSource =
              existingSourcesMap[validatedSource.bookSourceUrl];

          ImportAction suggestedAction;
          bool hasConflict = false;
          List<String> conflicts = [];

          if (existingSource == null) {
            // 新书源
            suggestedAction = ImportAction.add;
          } else {
            // 书源已存在，检查是否有实质性变化
            final changes = _compareBookSources(
              existingSource,
              validatedSource,
            );

            if (changes.isEmpty) {
              // 完全相同，建议保留
              suggestedAction = ImportAction.keep;
            } else {
              // 有变化，建议更新
              suggestedAction = ImportAction.update;
              hasConflict = true;
              conflicts = changes;
            }
          }

          // 检查移动端 User-Agent 警告
          if (validatedSource.exploreUrl != null &&
              validatedSource.exploreUrl!.isNotEmpty) {
            final userAgent = _extractUserAgent(validatedSource.header);
            if (UserAgentRotator.isMobileUserAgent(userAgent)) {
              warnings.add(
                '${validatedSource.bookSourceName}: 检测到移动端 User-Agent，可能导致发现功能异常',
              );
            }
          }

          items.add(
            ImportPreviewItem(
              source: validatedSource,
              suggestedAction: suggestedAction,
              hasConflict: hasConflict,
              isSelected: suggestedAction != ImportAction.keep,
              existingSource: existingSource,
              conflicts: conflicts,
              validationWarnings: validationWarnings,
            ),
          );

          if ((i + 1) % 10 == 0 || i == sourceData.length - 1) {
            onProgress?.call('已分析 ${i + 1}/${sourceData.length} 个书源');
          }
        } catch (e) {
          errors.add(_importEntryError(sourceData[i].label, e));
          AppLogger.instance.error(
            '[ImportExportService] Parse error at index $i: $e',
          );
        }
      }

      onProgress?.call('分析完成');

      return ImportPreviewResult(
        items: items,
        errors: errors,
        warnings: warnings,
      );
    } on FormatException catch (e) {
      return ImportPreviewResult(items: [], errors: [e.message]);
    } catch (e) {
      AppLogger.instance.error('[ImportExportService] Preview parse error: $e');
      return ImportPreviewResult(items: [], errors: ['解析失败: ${e.toString()}']);
    }
  }

  /// 应用导入决策
  ///
  /// 根据用户在预览中的选择批量导入书源
  /// [items] 用户决策后的预览条目列表
  /// [onProgress] 进度回调
  /// 返回导入结果
  Future<ImportExportResult> applyImportDecisions(
    List<ImportPreviewItem> items, {
    Function(String)? onProgress,
  }) async {
    try {
      // Retain the last selected rule for each URL, as a database upsert would.
      final byUrl = <String, ImportPreviewItem>{
        for (final item in items)
          if (item.shouldImport && item.isSelected)
            item.source.bookSourceUrl: item,
      };
      final itemsToImport = byUrl.values.toList();

      if (itemsToImport.isEmpty) {
        return ImportExportResult(
          success: false,
          message: '没有选择要导入的书源',
          totalCount: items.length,
          skippedCount: items.length,
        );
      }

      final ruleWarnings = <String>[];
      for (final item in itemsToImport) {
        final issues = BookSourceRuleValidator.validateSource(item.source);
        if (issues.isNotEmpty) {
          final name = item.source.bookSourceName.isNotEmpty
              ? item.source.bookSourceName
              : item.source.bookSourceUrl;
          ruleWarnings.add('书源 "$name" 规则校验提示: ${issues.join('；')}');
        }
      }

      onProgress?.call('准备导入 ${itemsToImport.length} 个书源...');

      final written = await _repository.importReviewedSources(
        itemsToImport.map((item) => (item.source, item.existingSource)),
      );
      final writtenUrls = {for (final source in written) source.bookSourceUrl};
      final successCount = writtenUrls.length;
      final addedCount = writtenUrls.where((url) => byUrl[url]!.existingSource == null).length;
      final errors = [
        for (final item in itemsToImport)
          if (!writtenUrls.contains(item.displayUrl))
            '书源 "${item.displayName}" 的本地记录已变更，请重新检查后再导入。',
      ];
      final failedCount = errors.length;

      onProgress?.call('导入完成: 成功 $successCount 个');

      if (successCount == 0) {
        return ImportExportResult(
          success: false,
          message: '本地书源已变更，请重新检查后再导入。',
          totalCount: items.length,
          skippedCount: items.length - itemsToImport.length,
          failedCount: failedCount,
          errors: errors,
          warnings: ruleWarnings,
        );
      }

      final messageBuffer = StringBuffer();
      messageBuffer.write('成功导入 $successCount 个书源');
      final totalFailed = failedCount;
      if (totalFailed > 0) {
        messageBuffer.write('，$totalFailed 个失败');
      }

      return ImportExportResult(
        success: true,
        message: messageBuffer.toString(),
        totalCount: items.length,
        successCount: successCount,
        failedCount: totalFailed,
        addedCount: addedCount,
        updatedCount: successCount - addedCount,
        skippedCount: items.length - itemsToImport.length,
        writtenSourceUrls: Set.unmodifiable(writtenUrls),
        errors: errors,
        warnings: ruleWarnings,
      );
    } catch (e) {
      AppLogger.instance.error(
        '[ImportExportService] Apply decisions error: $e',
      );
      return ImportExportResult(
        success: false,
        message: '导入失败: ${e.toString()}',
        totalCount: items.length,
        failedCount: items.length,
      );
    }
  }

  /// 校验和修复书源
  ///
  /// 对书源进行完整校验，返回修复后的书源和校验警告列表
  /// 警告不阻止导入，仅供用户参考
  _ValidationResult _validateAndFixSource(BookSource source) {
    var fixed = source;
    final warnings = <String>[];

    // 确保有书源名称
    if (fixed.bookSourceName.isEmpty) {
      fixed = fixed.copyWith(
        bookSourceName: '未命名书源_${DateTime.now().millisecondsSinceEpoch}',
      );
      warnings.add('书源名称为空，已自动命名');
    }

    // 校验搜索功能
    if (fixed.searchUrl == null || fixed.searchUrl!.isEmpty) {
      warnings.add('缺少搜索地址，无法执行搜索');
    } else if (fixed.ruleSearch == null) {
      warnings.add('缺少搜索规则，搜索可能无结果');
    } else {
      // 检查搜索规则的关键字段
      if (fixed.ruleSearch!.bookList == null ||
          fixed.ruleSearch!.bookList!.isEmpty) {
        warnings.add('搜索规则缺少书籍列表规则 (bookList)');
      }
      if (fixed.ruleSearch!.name == null || fixed.ruleSearch!.name!.isEmpty) {
        warnings.add('搜索规则缺少书名规则 (name)');
      }
    }

    // 校验书籍详情规则
    if (fixed.ruleBookInfo == null) {
      // 不是所有书源都需要详情规则
    } else {
      // 检查详情规则的关键字段
      if ((fixed.ruleBookInfo!.name == null ||
              fixed.ruleBookInfo!.name!.isEmpty) &&
          (fixed.ruleSearch?.name == null || fixed.ruleSearch!.name!.isEmpty)) {
        warnings.add('缺少书名规则 (详情或搜索中至少需要一个)');
      }
    }

    // 校验目录规则
    if (fixed.ruleToc == null) {
      warnings.add('缺少目录规则，无法获取章节列表');
    } else {
      if (fixed.ruleToc!.chapterList == null ||
          fixed.ruleToc!.chapterList!.isEmpty) {
        warnings.add('目录规则缺少章节列表规则 (chapterList)');
      }
      if (fixed.ruleToc!.chapterName == null ||
          fixed.ruleToc!.chapterName!.isEmpty) {
        warnings.add('目录规则缺少章节名称规则 (chapterName)');
      }
    }

    // 校验正文规则
    if (fixed.ruleContent == null) {
      warnings.add('缺少正文规则，无法获取章节内容');
    } else {
      if (fixed.ruleContent!.content == null ||
          fixed.ruleContent!.content!.isEmpty) {
        warnings.add('正文规则缺少内容规则 (content)');
      }
    }

    return _ValidationResult(fixed, warnings);
  }

  /// 比较两个书源，返回差异列表
  ///
  /// [existing] 现有书源
  /// [incoming] 待导入书源
  /// 返回差异描述列表
  List<String> _compareBookSources(BookSource existing, BookSource incoming) {
    final differences = <String>[];

    // 比较关键字段
    if (existing.bookSourceName != incoming.bookSourceName) {
      differences.add(
        '书源名称: "${existing.bookSourceName}" → "${incoming.bookSourceName}"',
      );
    }

    if (existing.bookSourceGroup != incoming.bookSourceGroup) {
      differences.add(
        '书源分组: "${existing.bookSourceGroup ?? "无"}" → "${incoming.bookSourceGroup ?? "无"}"',
      );
    }

    if (existing.enabled != incoming.enabled) {
      differences.add(
        '启用状态: ${existing.enabled ? "启用" : "禁用"} → ${incoming.enabled ? "启用" : "禁用"}',
      );
    }

    if (existing.jsLib != incoming.jsLib) differences.add('脚本库已变更');
    if (existing.coverDecodeJs != incoming.coverDecodeJs) {
      differences.add('封面解码脚本已变更');
    }
    if (existing.loginUrl != incoming.loginUrl ||
        existing.loginUi != incoming.loginUi ||
        existing.loginCheckJs != incoming.loginCheckJs) {
      differences.add('登录配置已变更');
    }
    if (existing.header != incoming.header) differences.add('请求头已变更');
    if (existing.bookSourceType != incoming.bookSourceType) {
      differences.add('书源类型已变更');
    }

    if (existing.searchUrl != incoming.searchUrl) {
      differences.add('搜索地址已变更');
    }

    if (existing.enabledExplore != incoming.enabledExplore ||
        existing.exploreUrl != incoming.exploreUrl ||
        existing.exploreScreen != incoming.exploreScreen ||
        !mapEquals(
          existing.ruleExplore?.toJson(),
          incoming.ruleExplore?.toJson(),
        )) {
      differences.add('发现规则或启用状态已变更');
    }

    if (!mapEquals(
      existing.ruleSearch?.toJson(),
      incoming.ruleSearch?.toJson(),
    )) {
      differences.add('搜索规则已变更');
    }

    if (!mapEquals(
      existing.ruleBookInfo?.toJson(),
      incoming.ruleBookInfo?.toJson(),
    )) {
      differences.add('详情规则已变更');
    }

    if (!mapEquals(existing.ruleToc?.toJson(), incoming.ruleToc?.toJson())) {
      differences.add('目录规则已变更');
    }

    if (!mapEquals(
      existing.ruleContent?.toJson(),
      incoming.ruleContent?.toJson(),
    )) {
      differences.add('正文规则已变更');
    }

    return differences;
  }

  /// Export sources to file
  Future<ImportExportResult> exportToFile(
    List<BookSource> sources, {
    ExportFormat format = ExportFormat.json,
    String? fileName,
    ImportExportConfig? config,
    Function(String)? onProgress,
  }) async {
    if (!_initialized) await initialize();

    config ??= const ImportExportConfig();

    try {
      onProgress?.call('准备导出 ${sources.length} 个书源...');

      // Filter sources if needed
      final filteredSources = _filterSources(sources, config);

      if (filteredSources.isEmpty) {
        return ImportExportResult(success: false, message: '没有符合条件的书源');
      }

      onProgress?.call('格式化书源数据...');

      // Generate content based on format
      String content;
      String fileExtension;

      switch (format) {
        case ExportFormat.json:
          content = formatAsJson(filteredSources, false);
          fileExtension = 'json';
          break;
        case ExportFormat.legadoJson:
          content = formatAsJson(filteredSources, true);
          fileExtension = 'json';
          break;
        case ExportFormat.txt:
          content = formatAsTxt(filteredSources);
          fileExtension = 'txt';
          break;
      }

      // Generate file name if not provided
      final finalFileName =
          fileName ??
          'legado_sources_${DateTime.now().millisecondsSinceEpoch}.$fileExtension';

      onProgress?.call('保存文件...');

      // Save to temporary directory first
      final tempFile = File('${_tempDir.path}/$finalFileName');
      await tempFile.writeAsString(content, encoding: utf8);

      // Use file picker to save file
      final directory = await getApplicationDocumentsDirectory();
      final outputFile = File('${directory.path}/$finalFileName');
      await tempFile.copy(outputFile.path);

      onProgress?.call('导出完成');

      return ImportExportResult(
        success: true,
        message: '成功导出 ${filteredSources.length} 个书源',
        totalCount: sources.length,
        successCount: filteredSources.length,
        filePath: outputFile.path,
      );
    } catch (e) {
      AppLogger.instance.error('[ImportExportService] Export error: $e');
      return ImportExportResult(
        success: false,
        message: '导出失败: ${e.toString()}',
      );
    }
  }

  /// Filter sources based on configuration
  List<BookSource> _filterSources(
    List<BookSource> sources,
    ImportExportConfig config,
  ) {
    return sources.where((source) {
      // Filter by include groups
      if (config.includeGroups.isNotEmpty) {
        final sourceGroup = source.bookSourceGroup ?? '';
        if (!config.includeGroups.any((group) => sourceGroup.contains(group))) {
          return false;
        }
      }

      // Filter by exclude groups
      if (config.excludeGroups.isNotEmpty) {
        final sourceGroup = source.bookSourceGroup ?? '';
        if (config.excludeGroups.any((group) => sourceGroup.contains(group))) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  /// Format sources as JSON
  String formatAsJson(List<BookSource> sources, bool legadoFormat) {
    final entries = [
      for (final source in sources)
        {
          ...source.toJson(),
          'enabled': source.enabled,
          'enabledExplore': source.enabledExplore,
          'enabledCookieJar': source.enabledCookieJar,
        },
    ];
    if (legadoFormat) {
      // Legado format includes additional metadata
      final data = {
        'version': '1.0',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'count': sources.length,
        'sources': entries,
      };
      return const JsonEncoder.withIndent('  ').convert(data);
    } else {
      // Simple JSON array
      return const JsonEncoder.withIndent('  ').convert(entries);
    }
  }

  /// Format sources as plain text
  String formatAsTxt(List<BookSource> sources) {
    final buffer = StringBuffer();
    buffer.writeln('# Legado 书源列表');
    buffer.writeln('# 导出时间: ${DateTime.now().toString()}');
    buffer.writeln('# 书源数量: ${sources.length}');
    buffer.writeln();

    for (final source in sources) {
      buffer.writeln('## ${source.bookSourceName}');
      buffer.writeln('地址: ${source.bookSourceUrl}');
      if (source.bookSourceGroup?.isNotEmpty == true) {
        buffer.writeln('分组: ${source.bookSourceGroup}');
      }
      if (source.bookSourceComment?.isNotEmpty == true) {
        buffer.writeln('说明: ${source.bookSourceComment}');
      }
      buffer.writeln('状态: ${source.enabled ? "启用" : "禁用"}');
      buffer.writeln();
    }

    return buffer.toString();
  }

  /// Generate QR code data for sources (testing support)
  String generateQRCodeData(List<BookSource> sources) {
    if (sources.isEmpty) return '';
    if (sources.length == 1) {
      return jsonEncode(sources.first.toJson());
    } else {
      return jsonEncode(sources.map((s) => s.toJson()).toList());
    }
  }

  /// Extract User-Agent from header string
  ///
  /// Parses header string format: "key1: value1\nkey2: value2"
  String _extractUserAgent(String? header) {
    if (header == null || header.isEmpty) {
      return UserAgentRotator.userAgent;
    }

    // Parse header string
    final lines = header.split('\n');
    for (final line in lines) {
      final parts = line.split(':');
      if (parts.length >= 2) {
        final key = parts[0].trim();
        if (key.toLowerCase() == 'user-agent') {
          return parts.sublist(1).join(':').trim();
        }
      }
    }

    return UserAgentRotator.userAgent;
  }

  /// Dispose service
  void dispose() {
    _dio.close();
  }
}
