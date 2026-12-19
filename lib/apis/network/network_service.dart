import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/apis/network/network_service_interface.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/network/network_url_analyzer.dart';
import 'package:legado_ios/apis/network/request_options.dart' as custom;
import 'package:legado_ios/apis/network/network_response.dart';
import 'package:legado_ios/utils/logger.dart';

class NetworkService implements INetworkService {
  static NetworkService? _instance;
  late final Dio _dio;
  late final Dio _webViewDio;

  // Cookie管理
  final Map<String, String> _cookieStore = {};

  // 代理客户端缓存
  final Map<String, Dio> _proxyClients = {};

  NetworkService._internal() {
    _initializeDio();
  }

  factory NetworkService() {
    _instance ??= NetworkService._internal();
    return _instance!;
  }

  void _initializeDio() {
    final baseOptions = BaseOptions(
      connectTimeout: ApiConstants.connectTimeout,
      receiveTimeout: ApiConstants.readTimeout,
      sendTimeout: ApiConstants.defaultTimeout,
      headers: Map.from(ApiConstants.defaultHeaders),
      followRedirects: true,
      maxRedirects: 5,
      // 接受所有状态码，让业务层通过 NetworkStrResponse.isSuccess 判断
      // 避免 403/404 等在 HTTP 层抛异常，导致书源 JS/java.ajax 或发现页面直接失败
      validateStatus: (status) => status != null,
    );

    _dio = Dio(baseOptions);
    _webViewDio = Dio(
      baseOptions.copyWith(
        connectTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 60),
      ),
    );

    // 配置SSL证书验证绕过（用于处理一些有SSL证书问题的网站）
    _configureSslBypass(_dio);
    _configureSslBypass(_webViewDio);

    // 添加拦截器
    _setupInterceptors(_dio);
    _setupInterceptors(_webViewDio);
  }

  /// 配置SSL证书验证绕过
  void _configureSslBypass(Dio dio) {
    (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
      final client = HttpClient();
      // 允许不安全的SSL连接（绕过证书验证）
      client.badCertificateCallback =
          (X509Certificate cert, String host, int port) {
            AppLogger.instance.debug('[SSL] 允许不安全的SSL连接: $host:$port');
            return true; // 接受所有证书
          };
      return client;
    };
  }

  void _setupInterceptors(Dio dio) {
    // 日志拦截器
    if (kDebugMode) {
      dio.interceptors.add(
        LogInterceptor(
          requestBody: true,
          responseBody: false, // 避免大量日志
          logPrint: (obj) => AppLogger.instance.debug('[HTTP] $obj'),
        ),
      );
    }

    // 请求拦截器
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // 添加通用请求头
          options.headers.addAll({
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
            'Cache-Control': 'no-cache',
            'Pragma': 'no-cache',
          });

          // 添加Cookie
          _addCookiesToRequest(options);

          handler.next(options);
        },
        onResponse: (response, handler) {
          // 保存Cookie
          _saveCookiesFromResponse(response);
          handler.next(response);
        },
        onError: (error, handler) {
          AppLogger.instance.error(
            '[HTTP ERROR] ${error.requestOptions.uri}: ${error.message}',
          );
          handler.next(error);
        },
      ),
    );

    // 禁用重试拦截器：HTTP 层不再重试，失败后由上层直接切换到 WebView
    // 原因：多层重试叠加导致总等待时间过长，影响用户体验
    // dio.interceptors.add(
    //   RetryInterceptor(
    //     retries: 0,
    //     retryDelays: const [],
    //   ),
    // );
  }

  /// 使用URL分析器发送请求
  Future<NetworkStrResponse> requestWithAnalyzer(
    String url, {
    Map<String, String>? headers,
    String? baseUrl,
    int? page,
    String? key,
    bool useWebView = false,
  }) async {
    try {
      final analyzer = NetworkUrlAnalyzer(
        originalUrl: url,
        headers: headers,
        baseUrl: baseUrl,
        page: page,
        key: key,
      );

      // Wait for URL processing to complete
      await analyzer.waitForReady();

      final requestOptions = analyzer.getRequestOptions();

      // 根据需要选择是否使用WebView
      if (analyzer.useWebView && useWebView) {
        return await _requestWithWebView(analyzer);
      } else {
        return await _executeRequest(requestOptions);
      }
    } catch (e) {
      return NetworkStrResponse.error(url, e.toString());
    }
  }

  /// 执行普通HTTP请求
  Future<NetworkStrResponse> _executeRequest(
    custom.NetworkRequestOptions options,
  ) async {
    try {
      final dio = _getProxyClient(options.proxy);
      Response response;

      // For text responses, get raw bytes to handle encoding properly
      final responseType =
          options.url.toLowerCase().contains('.json') ||
              (options.headers?['accept']?.toLowerCase().contains('json') ??
                  false)
          ? ResponseType.json
          : ResponseType.bytes;

      for (int i = 0; i <= options.retry; i++) {
        try {
          switch (options.method) {
            case custom.RequestMethod.get:
              response = await dio.get(
                options.url,
                queryParameters: options.queryParameters,
                options: Options(
                  headers: options.headers,
                  responseType: responseType,
                  receiveTimeout: options.receiveTimeout,
                  sendTimeout: options.sendTimeout,
                  contentType: options.contentType,
                ),
              );
              break;

            case custom.RequestMethod.post:
              response = await dio.post(
                options.url,
                data: options.data,
                queryParameters: options.queryParameters,
                options: Options(
                  headers: options.headers,
                  responseType: responseType,
                  receiveTimeout: options.receiveTimeout,
                  sendTimeout: options.sendTimeout,
                  contentType: options.contentType ?? Headers.jsonContentType,
                ),
              );
              break;

            case custom.RequestMethod.put:
              response = await dio.put(
                options.url,
                data: options.data,
                queryParameters: options.queryParameters,
                options: Options(
                  headers: options.headers,
                  responseType: responseType,
                  receiveTimeout: options.receiveTimeout,
                  sendTimeout: options.sendTimeout,
                  contentType: options.contentType ?? Headers.jsonContentType,
                ),
              );
              break;

            case custom.RequestMethod.delete:
              response = await dio.delete(
                options.url,
                data: options.data,
                queryParameters: options.queryParameters,
                options: Options(
                  headers: options.headers,
                  responseType: responseType,
                  receiveTimeout: options.receiveTimeout,
                  sendTimeout: options.sendTimeout,
                ),
              );
              break;

            default:
              throw UnsupportedError(
                'Unsupported HTTP method: ${options.method}',
              );
          }

          // 请求成功，返回结果（带编码检测）
          return NetworkStrResponse.fromResponse(
            response,
            autoDetectEncoding: true,
          );
        } catch (e) {
          if (i == options.retry) {
            rethrow; // 最后一次重试失败，抛出异常
          }
          // 等待后重试
          await Future.delayed(Duration(milliseconds: 1000 * (i + 1)));
        }
      }

      throw Exception('Request failed after ${options.retry + 1} attempts');
    } catch (e) {
      return NetworkStrResponse.error(options.url, e.toString());
    }
  }

  /// 使用WebView执行请求（模拟实现）
  Future<NetworkStrResponse> _requestWithWebView(
    NetworkUrlAnalyzer analyzer,
  ) async {
    // 在实际实现中，这里应该使用WebView执行JavaScript
    // 目前返回普通HTTP请求结果
    final options = analyzer.getRequestOptions();
    return await _executeRequest(options);
  }

  /// 获取代理客户端
  Dio _getProxyClient(String? proxy) {
    if (proxy == null || proxy.isEmpty) {
      return _dio;
    }

    if (_proxyClients.containsKey(proxy)) {
      return _proxyClients[proxy]!;
    }

    final proxyDio = Dio(_dio.options.copyWith());

    // 配置代理（这里需要根据实际代理格式解析）
    // 例如：http://proxy.example.com:8080
    try {
      final proxyUri = Uri.parse(proxy);
      (proxyDio.httpClientAdapter as IOHttpClientAdapter)
          .createHttpClient = () {
        final client = HttpClient();
        client.findProxy = (uri) => 'PROXY ${proxyUri.host}:${proxyUri.port}';
        // 同样需要SSL证书验证绕过
        client.badCertificateCallback =
            (X509Certificate cert, String host, int port) {
              AppLogger.instance.debug('[SSL] 允许不安全的SSL连接 (代理): $host:$port');
              return true;
            };
        return client;
      };
    } catch (e) {
      AppLogger.instance.error('[PROXY ERROR] Failed to configure proxy: $e');
    }

    _proxyClients[proxy] = proxyDio;
    return proxyDio;
  }

  /// 添加Cookie到请求
  void _addCookiesToRequest(RequestOptions options) {
    final domain = _getDomain(options.uri.toString());
    final cookie = _cookieStore[domain];

    if (cookie != null && cookie.isNotEmpty) {
      final existingCookie = options.headers['Cookie']?.toString();
      if (existingCookie != null && existingCookie.isNotEmpty) {
        options.headers['Cookie'] = '$existingCookie; $cookie';
      } else {
        options.headers['Cookie'] = cookie;
      }
    }
  }

  /// 从响应中保存Cookie
  void _saveCookiesFromResponse(Response response) {
    final domain = _getDomain(response.requestOptions.uri.toString());
    final setCookieHeaders = response.headers['set-cookie'];

    if (setCookieHeaders != null && setCookieHeaders.isNotEmpty) {
      final cookies = <String>[];
      for (final setCookie in setCookieHeaders) {
        final cookie = setCookie.split(';').first;
        if (cookie.isNotEmpty) {
          cookies.add(cookie);
        }
      }

      if (cookies.isNotEmpty) {
        _cookieStore[domain] = cookies.join('; ');
      }
    }
  }

  /// 获取域名
  String _getDomain(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.host;
    } catch (e) {
      return url;
    }
  }

  /// 设置Cookie
  void setCookie(String domain, String cookie) {
    _cookieStore[domain] = cookie;
  }

  /// 获取Cookie
  String? getCookie(String domain) {
    return _cookieStore[domain];
  }

  /// 清除Cookie
  void clearCookie(String domain) {
    _cookieStore.remove(domain);
  }

  /// 清除所有Cookie
  void clearAllCookies() {
    _cookieStore.clear();
  }

  /// 获取所有Cookie
  Map<String, String> getAllCookies() {
    return Map.from(_cookieStore);
  }

  /// 检查网络连接
  Future<bool> checkConnection([String? testUrl]) async {
    try {
      final url = testUrl ?? 'https://www.baidu.com';
      final response = await _dio.get(
        url,
        options: Options(
          receiveTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 10),
        ),
      );
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  /// 通用请求方法(兼容旧API)
  @override
  Future<NetworkResponse> request(
    String url, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
    String? encoding,
    CancelToken? cancelToken,
  }) async {
    try {
      final dio = _dio;
      Response response;

      final responseType = ResponseType.bytes;
      final options = Options(
        headers: headers,
        responseType: responseType,
        receiveTimeout: timeout,
        sendTimeout: timeout,
      );

      switch (method.toUpperCase()) {
        case 'GET':
          response = await dio.get(
            url,
            queryParameters: queryParameters,
            options: options,
            cancelToken: cancelToken,
          );
          break;
        case 'POST':
          response = await dio.post(
            url,
            data: data,
            queryParameters: queryParameters,
            options: options,
            cancelToken: cancelToken,
          );
          break;
        case 'PUT':
          response = await dio.put(
            url,
            data: data,
            queryParameters: queryParameters,
            options: options,
            cancelToken: cancelToken,
          );
          break;
        case 'DELETE':
          response = await dio.delete(
            url,
            data: data,
            queryParameters: queryParameters,
            options: options,
            cancelToken: cancelToken,
          );
          break;
        default:
          throw UnsupportedError('Unsupported HTTP method: $method');
      }

      return NetworkResponse.fromResponse(
        response,
        autoDetectEncoding: encoding != null,
      );
    } catch (e) {
      return NetworkResponse.error(url, e.toString());
    }
  }

  /// GET请求便捷方法(兼容旧API)
  @override
  Future<NetworkResponse> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) async {
    AppLogger.instance.debug('[NetworkService] GET request: $url');
    if (queryParameters != null && queryParameters.isNotEmpty) {
      AppLogger.instance.debug(
        '[NetworkService] Query parameters: $queryParameters',
      );
    }
    if (headers != null && headers.isNotEmpty) {
      AppLogger.instance.debug('[NetworkService] Headers: $headers');
    }
    final result = await request(
      url,
      method: 'GET',
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
    AppLogger.instance.debug(
      '[NetworkService] GET response: statusCode=${result.statusCode}, success=${result.isSuccess}',
    );
    return result;
  }

  /// POST请求便捷方法(兼容旧API)
  @override
  Future<NetworkResponse> post(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) async {
    return request(
      url,
      method: 'POST',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  /// PUT请求便捷方法(兼容旧API)
  @override
  Future<NetworkResponse> put(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) async {
    return request(
      url,
      method: 'PUT',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  /// DELETE请求便捷方法(兼容旧API)
  @override
  Future<NetworkResponse> delete(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) async {
    return request(
      url,
      method: 'DELETE',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  /// 下载文件
  Future<void> downloadFile(
    String url,
    String savePath, {
    Map<String, dynamic>? headers,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    await _dio.download(
      url,
      savePath,
      options: Options(headers: headers),
      onReceiveProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  /// 释放资源
  void dispose() {
    _dio.close();
    _webViewDio.close();
    for (var client in _proxyClients.values) {
      client.close();
    }
    _proxyClients.clear();
    _cookieStore.clear();
  }
}

/// 重试拦截器
class RetryInterceptor extends Interceptor {
  final int retries;
  final List<Duration> retryDelays;

  RetryInterceptor({required this.retries, required this.retryDelays});

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final extra = err.requestOptions.extra;
    final retryCount = extra['retryCount'] ?? 0;

    if (retryCount < retries && _shouldRetry(err)) {
      extra['retryCount'] = retryCount + 1;

      final delay = retryCount < retryDelays.length
          ? retryDelays[retryCount]
          : retryDelays.last;

      await Future.delayed(delay);

      try {
        final response = await Dio().fetch(err.requestOptions);
        handler.resolve(response);
      } catch (e) {
        handler.next(err);
      }
    } else {
      handler.next(err);
    }
  }

  bool _shouldRetry(DioException err) {
    return err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.connectionError ||
        (err.type == DioExceptionType.badResponse &&
            err.response?.statusCode != null &&
            err.response!.statusCode! >= 500);
  }
}
