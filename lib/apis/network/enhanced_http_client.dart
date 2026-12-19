import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/cloudflare_detector.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/utils/logger.dart';

@visibleForTesting
typedef EnhancedHttpRequestHandler =
    Future<Response<dynamic>> Function({
      required String url,
      String method,
      Map<String, dynamic>? headers,
      dynamic data,
      Map<String, dynamic>? queryParameters,
      bool enableAntiCrawler,
      bool enableEnhancedHeaders,
      CancelToken? cancelToken,
    });

/// CloudflareBypassException
///
/// 当检测到 Cloudflare 挑战时抛出此异常
class CloudflareBypassException implements Exception {
  final String url;
  final String? rayId;
  final String message;

  CloudflareBypassException({
    required this.url,
    this.rayId,
    required this.message,
  });

  @override
  String toString() {
    return 'CloudflareBypassException: $message\nURL: $url${rayId != null ? '\nRay ID: $rayId' : ''}';
  }
}

/// 增强型网络请求服务
///
/// 在 HttpClient 基础上增加：
/// 1. Cookie 持久化管理
/// 2. Cloudflare 挑战检测
/// 3. WebView 回退提示
class EnhancedHttpClient {
  final HttpClient _httpClient;
  final CookieManager _cookieManager;
  final EnhancedHttpRequestHandler? _requestHandler;

  EnhancedHttpClient({
    HttpClient? httpClient,
    CookieManager? cookieManager,
    @visibleForTesting EnhancedHttpRequestHandler? requestHandler,
  }) : _httpClient = httpClient ?? HttpClient(),
       _cookieManager = cookieManager ?? CookieManager(),
       _requestHandler = requestHandler;

  /// 初始化 Cookie 管理器
  Future<void> initialize() async {
    await _cookieManager.initialize();
  }

  /// 执行增强型 HTTP 请求
  ///
  /// [url] 请求 URL
  /// [method] HTTP 方法
  /// [headers] 请求头
  /// [data] 请求体
  /// [queryParameters] 查询参数
  /// [enableAntiCrawler] 启用反爬虫增强
  /// [enableCookieManagement] 启用 Cookie 管理（默认 true）
  /// [detectCloudflare] 检测 Cloudflare 挑战（默认 true）
  /// [throwOnCloudflare] 检测到 Cloudflare 时是否抛出异常（默认 true）
  ///
  /// 返回 NetworkStrResponse
  Future<NetworkStrResponse> request({
    required String url,
    String method = 'GET',
    Map<String, dynamic>? headers,
    dynamic data,
    Map<String, dynamic>? queryParameters,
    bool enableAntiCrawler = true,
    bool enableCookieManagement = true,
    bool detectCloudflare = true,
    bool throwOnCloudflare = true,
    CancelToken? cancelToken,
  }) async {
    try {
      // 1. 准备请求头
      final requestHeaders = Map<String, dynamic>.from(headers ?? {});

      final requestHandler = _requestHandler;
      final response = requestHandler != null
          ? await requestHandler(
              url: url,
              method: method,
              headers: requestHeaders,
              data: data,
              queryParameters: queryParameters,
              enableAntiCrawler: enableAntiCrawler,
              enableEnhancedHeaders: enableAntiCrawler,
              cancelToken: cancelToken,
            )
          : await _httpClient.request(
              url: url,
              method: method,
              headers: requestHeaders,
              data: data,
              queryParameters: queryParameters,
              enableAntiCrawler: enableAntiCrawler,
              enableEnhancedHeaders: enableAntiCrawler,
              enableCookieJar: enableCookieManagement,
              sendStoredCookies: enableCookieManagement,
              cancelToken: cancelToken,
            );

      // 构建响应对象
      final networkResponse = NetworkStrResponse.fromResponse(response);

      // 检测 Cloudflare 挑战
      if (detectCloudflare &&
          networkResponse.body != null &&
          networkResponse.body!.isNotEmpty) {
        final isChallenge = CloudflareDetector.isChallengePage(
          networkResponse.body!,
          networkResponse.statusCode,
        );

        if (isChallenge) {
          final rayId = CloudflareDetector.extractRayId(networkResponse.body!);

          if (kDebugMode) {
            AppLogger.instance.warning(
              '[EnhancedHttpClient] 检测到 Cloudflare 挑战: $url${rayId != null ? ' (Ray ID: $rayId)' : ''}',
            );
          }

          if (throwOnCloudflare) {
            throw CloudflareBypassException(
              url: url,
              rayId: rayId,
              message: CloudflareDetector.generateErrorMessage(
                url: url,
                rayId: rayId,
              ),
            );
          }
        }
      }

      return networkResponse;
    } on CloudflareBypassException {
      rethrow;
    } catch (e, stackTrace) {
      if (kDebugMode) {
        AppLogger.instance.error(
          '[EnhancedHttpClient] 请求失败: $url',
          e,
          stackTrace,
        );
      }
      rethrow;
    }
  }

  /// GET 请求
  Future<NetworkStrResponse> get(
    String url, {
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
    bool enableAntiCrawler = true,
    bool enableCookieManagement = true,
    bool detectCloudflare = true,
    bool throwOnCloudflare = true,
    CancelToken? cancelToken,
  }) {
    return request(
      url: url,
      method: 'GET',
      headers: headers,
      queryParameters: queryParameters,
      enableAntiCrawler: enableAntiCrawler,
      enableCookieManagement: enableCookieManagement,
      detectCloudflare: detectCloudflare,
      throwOnCloudflare: throwOnCloudflare,
      cancelToken: cancelToken,
    );
  }

  /// POST 请求
  Future<NetworkStrResponse> post(
    String url, {
    Map<String, dynamic>? headers,
    dynamic data,
    Map<String, dynamic>? queryParameters,
    bool enableAntiCrawler = true,
    bool enableCookieManagement = true,
    bool detectCloudflare = true,
    bool throwOnCloudflare = true,
    CancelToken? cancelToken,
  }) {
    return request(
      url: url,
      method: 'POST',
      headers: headers,
      data: data,
      queryParameters: queryParameters,
      enableAntiCrawler: enableAntiCrawler,
      enableCookieManagement: enableCookieManagement,
      detectCloudflare: detectCloudflare,
      throwOnCloudflare: throwOnCloudflare,
      cancelToken: cancelToken,
    );
  }

  /// 清除指定域名的 Cookie
  Future<void> clearCookiesForDomain(String host) async {
    await _cookieManager.clearCookiesForDomain(host);
  }

  /// 清除所有 Cookie
  Future<void> clearAllCookies() async {
    await _cookieManager.clearAll();
  }

  /// 检查是否有 Cloudflare clearance cookie
  bool hasCloudflareClearance(String url) {
    return _cookieManager.hasCloudflareClearance(url);
  }

  /// 获取 Cookie 管理器（用于手动管理）
  CookieManager get cookieManager => _cookieManager;
}
