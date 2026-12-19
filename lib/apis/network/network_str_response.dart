import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/encoding_detector.dart';

/// 网络响应包装类（对应Android中的StrResponse）
class NetworkStrResponse {
  final Response<dynamic> raw;
  final String? body;
  final String? errorMessage;
  // 来自 AntiBot/语义层的错误信息（例如防爬未通过），用于区分"HTTP 成功但语义失败"的场景
  final String? antiBotError;

  /// 更新后的变量存储（来自 source.setVariable()）
  /// 如果 JS 中调用了 source.setVariable()，这里会包含更新后的值
  /// 调用方应该将其保存到 BookSource.variableStore
  final String? updatedVariableStore;

  /// 标记此响应是否通过 WebView 获取
  /// 用于统计分析和调试
  final bool usedWebView;

  NetworkStrResponse({
    required this.raw,
    this.body,
    this.errorMessage,
    this.antiBotError,
    this.updatedVariableStore,
    this.usedWebView = false,
  });

  /// 从Response创建StrResponse
  ///
  /// [autoDetectEncoding] - 是否自动检测并转换编码
  /// 自动处理 gzip/deflate 压缩内容的解压
  factory NetworkStrResponse.fromResponse(
    Response<dynamic> response, {
    bool autoDetectEncoding = true,
    bool encodeBytesAsHex = false,
    String? updatedVariableStore,
  }) {
    String? bodyStr;
    try {
      if (response.data is String) {
        bodyStr = response.data;
      } else if (response.data is List<int> || response.data is Uint8List) {
        // 处理原始字节数据
        var bytes = response.data is Uint8List
            ? response.data as Uint8List
            : Uint8List.fromList(response.data as List<int>);

        // 首先检查是否需要解压（gzip/deflate/br）
        // 获取 Content-Encoding 头来判断压缩类型
        final contentEncoding = response.headers.value('content-encoding');
        bytes = EncodingDetector.decompress(
          bytes,
          contentEncoding: contentEncoding,
        );

        if (encodeBytesAsHex) {
          bodyStr = _bytesToLowerHex(bytes);
        } else if (autoDetectEncoding) {
          final contentType = response.headers.value('content-type');
          bodyStr = EncodingDetector.decode(
            bytes: bytes,
            contentType: contentType,
          );
        } else {
          // Fallback to simple UTF-8 decode
          bodyStr = utf8.decode(bytes, allowMalformed: true);
        }
      } else if (response.data != null) {
        bodyStr = response.data.toString();
      }
    } catch (e) {
      bodyStr = null;
    }

    return NetworkStrResponse(
      raw: response,
      body: bodyStr,
      updatedVariableStore: updatedVariableStore,
    );
  }

  static String _bytesToLowerHex(Uint8List bytes) {
    const digits = '0123456789abcdef';
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer
        ..write(digits[(byte >> 4) & 0x0f])
        ..write(digits[byte & 0x0f]);
    }
    return buffer.toString();
  }

  /// 创建错误响应
  factory NetworkStrResponse.error(String url, String message) {
    final request = RequestOptions(path: url);
    final response = Response(
      requestOptions: request,
      statusCode: 500,
      statusMessage: message,
    );

    return NetworkStrResponse(raw: response, errorMessage: message);
  }

  /// 基于现有响应创建一个带 AntiBot 错误语义的响应
  factory NetworkStrResponse.withAntiBotError({
    required NetworkStrResponse base,
    required String antiBotError,
  }) {
    return NetworkStrResponse(
      raw: base.raw,
      body: base.body,
      errorMessage: base.errorMessage,
      antiBotError: antiBotError,
      usedWebView: base.usedWebView,
    );
  }

  /// 从HTML内容创建响应（用于WebView等场景）
  factory NetworkStrResponse.fromHtml({
    required String body,
    required String url,
    int statusCode = 200,
    Map<String, List<String>>? headers,
    bool usedWebView = false,
  }) {
    final request = RequestOptions(path: url);
    final response = Response(
      requestOptions: request,
      statusCode: statusCode,
      data: body,
      headers: headers != null ? Headers.fromMap(headers) : Headers(),
    );

    return NetworkStrResponse(
      raw: response,
      body: body,
      usedWebView: usedWebView,
    );
  }

  /// 获取URL
  String get url {
    try {
      return raw.realUri.toString();
    } on FormatException {
      // Dio 会把 RequestOptions.path 交给 Uri.parse；Legado 书源使用的
      // data: 内部载体并不一定符合严格 MIME URI 语法，此时保留原始 path。
      return raw.requestOptions.path;
    }
  }

  /// 获取状态码
  int get statusCode => raw.statusCode ?? 0;

  /// 获取状态消息
  String get statusMessage => raw.statusMessage ?? '';

  /// 获取响应头
  Headers get headers => raw.headers;

  /// 是否成功（接受 2xx 和 3xx 状态码，与 validateStatus 保持一致），且未被语义层标记为失败
  bool get isSuccess =>
      statusCode >= 200 &&
      statusCode < 400 &&
      (antiBotError == null || antiBotError!.isEmpty);

  /// 是否有错误（包含 HTTP 错误和 AntiBot/语义错误）
  bool get hasError => error != null;

  /// 获取错误信息（优先返回语义错误，其次为自定义错误消息，最后是 HTTP 状态消息）
  String? get error =>
      antiBotError ??
      errorMessage ??
      (statusCode >= 200 && statusCode < 400 ? null : statusMessage);

  /// 获取重定向URL列表
  List<String> get redirectUrls {
    final redirects = <String>[];
    if (raw.redirects.isNotEmpty) {
      for (final redirect in raw.redirects) {
        redirects.add(redirect.location.toString());
      }
    }
    return redirects;
  }

  /// 获取指定响应头
  String? getHeader(String name) {
    return headers.value(name);
  }

  /// 获取所有同名响应头
  List<String>? getHeaders(String name) {
    return headers[name];
  }

  /// 获取Content-Type
  String? get contentType => getHeader('content-type');

  /// 获取Content-Length
  int? get contentLength {
    final lengthStr = getHeader('content-length');
    if (lengthStr != null) {
      return int.tryParse(lengthStr);
    }
    return null;
  }

  /// 获取编码
  String? get encoding {
    final contentType = this.contentType?.toLowerCase();
    if (contentType != null) {
      final match = RegExp(r'charset=([^;]+)').firstMatch(contentType);
      if (match != null) {
        return match.group(1);
      }
    }
    return null;
  }

  /// 判断是否为JSON响应
  bool get isJson {
    final contentType = this.contentType?.toLowerCase();
    return contentType?.contains('application/json') == true;
  }

  /// 判断是否为XML响应
  bool get isXml {
    final contentType = this.contentType?.toLowerCase();
    return contentType?.contains('application/xml') == true ||
        contentType?.contains('text/xml') == true ||
        body?.trimLeft().startsWith('<?xml') == true;
  }

  /// 判断是否为HTML响应
  bool get isHtml {
    final contentType = this.contentType?.toLowerCase();
    return contentType?.contains('text/html') == true;
  }

  @override
  String toString() {
    return 'NetworkStrResponse(url: $url, status: $statusCode, hasBody: ${body != null}, error: $error)';
  }
}
