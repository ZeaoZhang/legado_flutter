import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';

/// 网络响应适配器类(用于向后兼容旧API)
///
/// 将 NetworkStrResponse 包装为兼容旧版 NetworkService API 的格式。
/// 主要差异:
/// - 旧API使用 `data` 属性,新API使用 `body` 属性
/// - 提供完全兼容的属性访问接口
class NetworkResponse {
  final NetworkStrResponse _response;
  final String? _mockData;
  final int? _mockStatusCode;
  final Map<String, dynamic>? _mockHeaders;
  final List<String>? _mockRedirectUrls;

  NetworkResponse(this._response)
    : _mockData = null,
      _mockStatusCode = null,
      _mockHeaders = null,
      _mockRedirectUrls = null;

  /// 用于测试的命名构造函数(兼容旧版测试代码)
  NetworkResponse.mock({
    required String? data,
    required int statusCode,
    Map<String, dynamic>? headers,
    List<String>? redirectUrls,
  }) : _mockData = data,
       _mockStatusCode = statusCode,
       _mockHeaders = headers,
       _mockRedirectUrls = redirectUrls,
       _response = NetworkStrResponse(
         raw: Response(
           requestOptions: RequestOptions(path: 'mock'),
           statusCode: statusCode,
           data: data,
         ),
         body: data,
       );

  /// 从 Response 创建
  factory NetworkResponse.fromResponse(
    Response<dynamic> response, {
    bool autoDetectEncoding = true,
  }) {
    return NetworkResponse(
      NetworkStrResponse.fromResponse(
        response,
        autoDetectEncoding: autoDetectEncoding,
      ),
    );
  }

  /// 创建错误响应
  factory NetworkResponse.error(String url, String message) {
    return NetworkResponse(NetworkStrResponse.error(url, message));
  }

  /// 获取响应体(兼容旧API的data属性)
  String? get data => _mockData ?? _response.body;

  /// 获取状态码
  int get statusCode => _mockStatusCode ?? _response.statusCode;

  /// 获取响应头(返回Dio Headers对象或从Map转换)
  Headers get headers {
    final mockHeaders = _mockHeaders;
    if (mockHeaders != null) {
      // 为测试创建一个简单的Headers对象
      final headersMap = <String, List<String>>{};
      mockHeaders.forEach((key, value) {
        headersMap[key] = [value.toString()];
      });
      return Headers.fromMap(headersMap);
    }
    return _response.headers;
  }

  /// 获取重定向URL列表
  List<String>? get redirectUrls {
    if (_mockRedirectUrls != null) {
      return _mockRedirectUrls;
    }
    final urls = _response.redirectUrls;
    return urls.isEmpty ? null : urls;
  }

  /// 获取URL
  String get url => _response.url;

  /// 是否成功
  bool get isSuccess => _response.isSuccess;

  /// 获取错误信息
  String? get error => _response.error;

  /// 获取原始响应
  NetworkStrResponse get raw => _response;

  @override
  String toString() => _response.toString();
}
