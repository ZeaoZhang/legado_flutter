// lib/apis/network/network_service_interface.dart
// 网络服务抽象接口定义
// 用于支持依赖注入，实现测试时的 Mock 替换

import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/network_response.dart';

/// 网络服务抽象接口
///
/// 定义标准的 HTTP 请求方法，允许在生产环境使用真实网络服务，
/// 在测试环境注入 MockNetworkService 返回预设响应。
///
/// 使用示例:
/// ```dart
/// // 生产环境 - 使用真实网络服务
/// final service = NetworkService();
///
/// // 测试环境 - 注入 mock 服务
/// final mockService = MockNetworkService();
/// mockService.registerResponse('.*search.*', MockResponse(body: '...'));
/// ```
abstract class INetworkService {
  /// 通用请求方法
  ///
  /// [url] 请求 URL
  /// [method] HTTP 方法，默认 'GET'
  /// [data] 请求体数据（POST/PUT 时使用）
  /// [queryParameters] URL 查询参数
  /// [headers] 请求头
  /// [timeout] 超时时间
  /// [encoding] 响应编码
  Future<NetworkResponse> request(
    String url, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
    String? encoding,
    CancelToken? cancelToken,
  });

  /// GET 请求
  Future<NetworkResponse> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  });

  /// POST 请求
  Future<NetworkResponse> post(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  });

  /// PUT 请求
  Future<NetworkResponse> put(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  });

  /// DELETE 请求
  Future<NetworkResponse> delete(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  });
}
