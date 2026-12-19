import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 聚合导入错误类
class RssAggregateImportError {
  /// 失败的 URL
  final String url;

  /// 错误类型：http, parse, field
  final String errorType;

  /// 错误消息
  final String message;

  /// HTTP 状态码（仅 HTTP 错误）
  final int? statusCode;

  RssAggregateImportError({
    required this.url,
    required this.errorType,
    required this.message,
    this.statusCode,
  });

  @override
  String toString() {
    if (statusCode != null) {
      return '导入失败 [$url]: HTTP $statusCode - $message';
    }
    return '导入失败 [$url]: $message';
  }
}

/// RSS 聚合导入结果
class RssAggregateImportResult {
  /// 成功解析的订阅源列表
  final List<Map<String, dynamic>> sources;

  /// 失败的 URL 及错误信息
  final List<RssAggregateImportError> errors;

  RssAggregateImportResult({required this.sources, required this.errors});

  /// 是否有错误
  bool get hasErrors => errors.isNotEmpty;

  /// 是否完全成功
  bool get isFullSuccess => errors.isEmpty;

  /// 成功计数
  int get successCount => sources.length;

  /// 失败计数
  int get errorCount => errors.length;
}

/// RSS 聚合导入服务
///
/// 负责处理包含 `sourceUrls` 数组的聚合配置，
/// 逐个下载、解析并合并多个 URL 的订阅源列表
class RssAggregateImportService {
  final Dio _dio;

  RssAggregateImportService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );

  /// 检测输入是否为聚合配置
  ///
  /// 聚合配置格式: { "sourceUrls": ["url1", "url2", ...] }
  static bool isAggregateConfig(dynamic payload) {
    if (payload is! Map<String, dynamic>) return false;

    final sourceUrls = payload['sourceUrls'];
    return sourceUrls is List && sourceUrls.isNotEmpty;
  }

  /// 导入聚合配置
  ///
  /// 从聚合配置中提取 URL 列表，逐个下载并合并结果
  ///
  /// [payload] 聚合配置对象，格式: { "sourceUrls": ["url1", "url2"] }
  ///
  /// 返回聚合导入结果，包含成功解析的源和失败的 URL 列表
  Future<RssAggregateImportResult> importAggregateConfig(
    Map<String, dynamic> payload,
  ) async {
    if (!isAggregateConfig(payload)) {
      throw ArgumentError('输入不是有效的聚合配置，缺少 sourceUrls 数组');
    }

    final sourceUrls = (payload['sourceUrls'] as List)
        .map((e) => e.toString())
        .toList();

    AppLogger.instance.info('开始聚合导入，URL 数量: ${sourceUrls.length}');

    final allSources = <Map<String, dynamic>>[];
    final errors = <RssAggregateImportError>[];

    for (final url in sourceUrls) {
      try {
        AppLogger.instance.debug('正在下载: $url');

        final sources = await _downloadAndParse(url);
        allSources.addAll(sources);

        AppLogger.instance.debug('成功解析 $url，获得 ${sources.length} 个订阅源');
      } catch (e) {
        AppLogger.instance.error('下载或解析失败: $url', e);

        // 根据错误类型创建错误记录
        if (e is DioException) {
          errors.add(_createHttpError(url, e));
        } else if (e is FormatException) {
          errors.add(
            RssAggregateImportError(
              url: url,
              errorType: 'parse',
              message: '解析错误: ${e.message}',
            ),
          );
        } else {
          errors.add(
            RssAggregateImportError(
              url: url,
              errorType: 'unknown',
              message: e.toString(),
            ),
          );
        }
      }
    }

    // 去重：相同 sourceUrl 只保留第一个
    final deduped = _deduplicateSources(allSources);

    AppLogger.instance.info(
      '聚合导入完成: ${deduped.length} 个有效源, ${errors.length} 个失败 URL',
    );

    return RssAggregateImportResult(sources: deduped, errors: errors);
  }

  /// 下载并解析单个 URL
  Future<List<Map<String, dynamic>>> _downloadAndParse(String url) async {
    // 下载 JSON 数据
    final response = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'User-Agent': 'Legado/3.0'},
      ),
    );

    if (response.statusCode != 200) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        error: 'HTTP ${response.statusCode}',
      );
    }

    final data = response.data;
    if (data == null || data.isEmpty) {
      throw FormatException('响应数据为空');
    }

    // 解析 JSON
    final payload = jsonDecode(data);

    // 使用 RssSourceCompat 归一化
    return RssSourceCompat.prepareSources(payload);
  }

  /// 创建 HTTP 错误记录
  RssAggregateImportError _createHttpError(String url, DioException e) {
    int? statusCode;
    String message;

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        message = '连接超时';
        break;
      case DioExceptionType.sendTimeout:
        message = '发送超时';
        break;
      case DioExceptionType.receiveTimeout:
        message = '接收超时';
        break;
      case DioExceptionType.badResponse:
        statusCode = e.response?.statusCode;
        message = e.response?.statusMessage ?? '请求失败';
        break;
      case DioExceptionType.cancel:
        message = '请求已取消';
        break;
      case DioExceptionType.connectionError:
        message = '网络连接错误';
        break;
      default:
        message = e.message ?? '未知错误';
    }

    return RssAggregateImportError(
      url: url,
      errorType: 'http',
      message: message,
      statusCode: statusCode,
    );
  }

  /// 去重订阅源
  ///
  /// 根据 sourceUrl 去重，相同 URL 只保留第一个
  List<Map<String, dynamic>> _deduplicateSources(
    List<Map<String, dynamic>> sources,
  ) {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];

    for (final source in sources) {
      final sourceUrl = RssSourceCompat.getSourceUrl(source);
      if (sourceUrl != null && !seen.contains(sourceUrl)) {
        seen.add(sourceUrl);
        result.add(source);
      }
    }

    return result;
  }
}
