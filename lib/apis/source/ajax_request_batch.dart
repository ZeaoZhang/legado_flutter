import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:legado_ios/utils/diagnostic_logger.dart';

/// Ajax 请求配置
class AjaxRequest {
  AjaxRequest({
    required String url,
    String? raw,
    String method = 'GET',
    this.body,
    this.headers,
  }) : url = url.trim(),
       raw = (raw ?? url).trim(),
       method = method.toUpperCase().trim().isEmpty
           ? 'GET'
           : method.toUpperCase();

  /// 请求地址
  final String url;

  /// 原始请求字符串（保留完整 options，用于支持 webView/charset 等）
  final String raw;

  /// HTTP 方法（始终为大写）
  final String method;

  /// 请求体
  final String? body;

  /// 自定义请求头
  final Map<String, String>? headers;

  /// 从 URL + options 字符串解析
  /// 格式: "url" 或 "url,{method:'POST',body:'...',headers:{...}}"
  factory AjaxRequest.parse(String urlWithOptions) {
    final trimmed = urlWithOptions.trim();
    if (trimmed.isEmpty) {
      return AjaxRequest(url: '', raw: '');
    }

    final parts = _splitUrlAndOptions(trimmed);
    final baseUrl = (parts['url'] ?? trimmed).trim();
    final optionsJson = parts['options'];

    if (optionsJson == null) {
      return AjaxRequest(url: baseUrl, raw: trimmed);
    }

    final preparedJson = _prepareJson(optionsJson);
    Map<String, dynamic>? options = _tryDecodeOptions(preparedJson);

    if (options == null) {
      final normalizedJson = _normalizeOptionsJson(preparedJson);
      if (normalizedJson != preparedJson) {
        options = _tryDecodeOptions(normalizedJson);
      }
    }

    if (options == null) {
      DiagnosticLogger.log(
        DiagnosticLogger.networkRequest,
        '[HTTP] 解析Ajax选项失败，按 GET 请求处理: $optionsJson',
      );
      return AjaxRequest(url: baseUrl, raw: trimmed);
    }

    final method = (options['method'] as String?)?.toUpperCase() ?? 'GET';
    final body = _parseBody(options);
    final headers = _parseHeaders(options['headers']);
    return AjaxRequest(
      url: baseUrl,
      raw: trimmed,
      method: method,
      body: body,
      headers: headers,
    );
  }

  /// 用于缓存的唯一键
  String get cacheKey => '$method:$url:${body ?? ''}';

  static Map<String, String?> _splitUrlAndOptions(String input) {
    final pattern = RegExp(r',\s*(\{.*\})\s*$', dotAll: true);
    final match = pattern.firstMatch(input);
    if (match == null) {
      return {'url': input.trim(), 'options': null};
    }
    final optionsPart = match.group(1);
    if (optionsPart == null || !_hasBalancedBraces(optionsPart)) {
      return {'url': input.trim(), 'options': null};
    }
    final urlPart = input.substring(0, match.start).trim();
    return {'url': urlPart, 'options': optionsPart.trim()};
  }

  static bool _hasBalancedBraces(String input) {
    int depth = 0;
    for (int i = 0; i < input.length; i++) {
      final char = input[i];
      if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth < 0) {
          return false;
        }
      }
    }
    return depth == 0;
  }

  static String _prepareJson(String json) {
    var trimmed = json.trim();
    if (trimmed.startsWith('\uFEFF')) {
      trimmed = trimmed.substring(1);
    }
    if (trimmed.contains('%')) {
      try {
        trimmed = Uri.decodeComponent(trimmed);
      } catch (_) {
        // 忽略解码失败，继续使用原始内容
      }
    }
    return trimmed;
  }

  static Map<String, dynamic>? _tryDecodeOptions(String source) {
    try {
      final dynamic decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static String _normalizeOptionsJson(String json) {
    var fixed = json.trim();
    fixed = fixed.replaceAllMapped(
      RegExp(r'([,{]\s*)([a-zA-Z_][a-zA-Z0-9_]*)(\s*:)'),
      (match) => '${match.group(1)}"${match.group(2)}"${match.group(3)}',
    );
    fixed = fixed.replaceAll("'", '"');
    return fixed;
  }

  static String? _parseBody(Map<String, dynamic> options) {
    if (options['body'] != null) {
      return options['body'].toString();
    }
    if (options['data'] != null) {
      return options['data'].toString();
    }
    return null;
  }

  static Map<String, String>? _parseHeaders(dynamic rawHeaders) {
    if (rawHeaders == null) {
      return null;
    }
    if (rawHeaders is String) {
      if (rawHeaders.trim().isEmpty) {
        return null;
      }
      try {
        final dynamic decoded = jsonDecode(rawHeaders);
        if (decoded is Map) {
          return decoded.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          );
        }
      } catch (_) {
        return null;
      }
      return null;
    }
    if (rawHeaders is Map) {
      return rawHeaders.map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      );
    }
    return null;
  }
}

/// HTTP 请求批量执行器
///
/// 功能:
/// 1. 批量并发执行 HTTP 请求
/// 2. 管理超时和限流
/// 3. 统一错误处理和格式化
class AjaxRequestBatch {
  AjaxRequestBatch({
    required this.httpClient,
    this.timeout = const Duration(seconds: 5),
    this.maxConcurrent = 5,
  });

  /// HTTP 客户端
  final http.Client httpClient;

  /// 单个请求超时时间
  final Duration timeout;

  /// 最大并发请求数
  final int maxConcurrent;

  /// 批量执行 HTTP 请求
  ///
  /// 参数:
  /// - [requests]: 待请求的 AjaxRequest 列表
  ///
  /// 返回:
  /// - `Map<String, String>`: cacheKey -> 响应内容 或 错误信息
  Future<Map<String, String>> executeBatch(List<AjaxRequest> requests) async {
    final results = <String, String>{};

    if (requests.isEmpty) {
      return results;
    }

    // 分批执行（限流）
    for (int i = 0; i < requests.length; i += maxConcurrent) {
      final batchRequests = requests.skip(i).take(maxConcurrent).toList();
      final batchIndex = i ~/ maxConcurrent + 1;
      final totalBatches = (requests.length / maxConcurrent).ceil();

      DiagnosticLogger.log(
        DiagnosticLogger.networkRequest,
        '[HTTP_BATCH] 执行批次 $batchIndex/$totalBatches，包含 ${batchRequests.length} 个请求',
      );

      // 并发执行当前批次
      final futures = batchRequests.map(_executeSingleRequest).toList();
      final batchResults = await Future.wait(futures);

      // 合并结果
      for (int j = 0; j < batchRequests.length; j++) {
        results[batchRequests[j].cacheKey] = batchResults[j];
      }
    }

    DiagnosticLogger.log(
      DiagnosticLogger.networkRequest,
      '[HTTP_BATCH] 批量执行完成，总计 ${requests.length} 个请求',
    );

    return results;
  }

  /// 执行单个 HTTP 请求
  ///
  /// 返回:
  /// - String: 响应体字符串 或 错误信息（格式: "Error: ..."）
  Future<String> _executeSingleRequest(AjaxRequest request) async {
    try {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.networkRequest,
        '[HTTP] ${request.method} 请求: ${request.url}',
      );

      final uri = Uri.parse(request.url);
      final headers = Map<String, String>.from(request.headers ?? {});

      late http.Response response;

      switch (request.method) {
        case 'POST':
          response = await httpClient
              .post(uri, headers: headers, body: request.body)
              .timeout(timeout);
          break;
        case 'PUT':
          response = await httpClient
              .put(uri, headers: headers, body: request.body)
              .timeout(timeout);
          break;
        case 'PATCH':
          response = await httpClient
              .patch(uri, headers: headers, body: request.body)
              .timeout(timeout);
          break;
        case 'DELETE':
          response = await httpClient
              .delete(uri, headers: headers, body: request.body)
              .timeout(timeout);
          break;
        case 'HEAD':
          response = await httpClient
              .head(uri, headers: headers)
              .timeout(timeout);
          break;
        case 'GET':
        default:
          response = await httpClient
              .get(uri, headers: headers)
              .timeout(timeout);
          break;
      }

      if (response.statusCode == 200) {
        final body = response.body;
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.networkRequest,
          '[HTTP] 成功: ${request.url} (${body.length} 字节)',
        );
        return body;
      } else {
        final error =
            'HTTP ${response.statusCode}: ${response.reasonPhrase ?? 'Unknown Error'}';
        DiagnosticLogger.log(
          DiagnosticLogger.networkRequest,
          '[HTTP] 失败: ${request.url} - $error',
        );
        return 'Error: $error';
      }
    } on TimeoutException catch (e) {
      final error = '请求超时 (${timeout.inSeconds}秒)';
      DiagnosticLogger.logError(
        DiagnosticLogger.networkRequest,
        '[HTTP] 超时: ${request.url}',
        error: e,
      );
      return 'Error: $error';
    } on SocketException catch (e) {
      final error = '网络不可达: ${e.message}';
      DiagnosticLogger.logError(
        DiagnosticLogger.networkRequest,
        '[HTTP] 网络错误: ${request.url}',
        error: e,
      );
      return 'Error: $error';
    } on HttpException catch (e) {
      final error = 'HTTP错误: ${e.message}';
      DiagnosticLogger.logError(
        DiagnosticLogger.networkRequest,
        '[HTTP] HTTP异常: ${request.url}',
        error: e,
      );
      return 'Error: $error';
    } on FormatException catch (e) {
      final error = 'URL格式错误: ${e.message}';
      DiagnosticLogger.logError(
        DiagnosticLogger.networkRequest,
        '[HTTP] URL解析失败: ${request.url}',
        error: e,
      );
      return 'Error: $error';
    } catch (e, stack) {
      DiagnosticLogger.logError(
        DiagnosticLogger.networkRequest,
        '[HTTP] 未知异常: ${request.url}',
        error: e,
        stackTrace: stack,
      );
      return 'Error: ${e.toString()}';
    }
  }
}
