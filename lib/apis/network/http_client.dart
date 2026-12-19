import 'dart:io' as io;
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:gbk_codec/gbk_codec.dart';
import 'package:legado_ios/apis/network/anti_crawler_header_builder.dart';
import 'package:legado_ios/apis/network/encoding_detector.dart';
import 'package:legado_ios/apis/network/rate_limit_manager.dart';
import 'package:legado_ios/apis/network/proxy_manager.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/apis/network/optimized_log_interceptor.dart';
import 'package:legado_ios/services/cache/http_response_cache.dart';

/// User-Agent轮换器（用于反爬虫）
///
/// 实现与 legado Android 一致的 User-Agent 三层架构：
/// - 第一层（最高优先级）：书源自定义 UA - 如果书源配置了 header 中的 User-Agent，保留使用
/// - 第二层：全局默认 UA - 自动注入，确保所有请求都有桌面端 UA
/// - 第三层：显式移除 - 如果 UA 设置为 "null"，则完全移除 User-Agent 头
///
/// 参考：legado Android AppConfig.kt 第548-554行
class UserAgentRotator {
  static final math.Random _random = math.Random();

  /// 默认 User-Agent (Chrome 桌面版)
  /// 这是全局默认值，确保所有请求都使用桌面端 UA 避免移动端重定向问题
  /// 更新至 Chrome 131（2024年12月最新稳定版）
  static const String defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// 用户自定义 User-Agent (可通过设置修改)
  static String? customUserAgent;

  /// UA 池 (用于反爬虫场景的随机轮换)
  /// 更新至 2024 年主流浏览器版本
  static const List<String> _userAgentPool = [
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:132.0) Gecko/20100101 Firefox/132.0',
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Mozilla/5.0 (X11; Ubuntu; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0',
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1',
  ];

  /// 获取当前生效的全局 User-Agent
  /// 优先使用用户自定义，否则使用默认值
  ///
  /// 与 legado Android 的 AppConfig.userAgent 对应
  static String get userAgent {
    return customUserAgent ?? defaultUserAgent;
  }

  /// 获取随机 User-Agent (用于反爬虫场景)
  static String getRandomUserAgent() {
    return _userAgentPool[_random.nextInt(_userAgentPool.length)];
  }

  /// 检测是否为移动端 User-Agent
  ///
  /// 用于在书源导入时警告用户移动端 UA 可能导致的问题
  /// 移动端 UA 会触发网站的移动端重定向，导致 HTML 结构不匹配
  static bool isMobileUserAgent(String? ua) {
    if (ua == null || ua.isEmpty) return false;

    final mobilePatterns = [
      'android',
      'iphone',
      'ipad',
      'mobile',
      'tablet',
      'webos',
      'ipod',
      'blackberry',
      'windows phone',
      'opera mini',
      'iemobile',
    ];

    final lowerUa = ua.toLowerCase();
    return mobilePatterns.any((pattern) => lowerUa.contains(pattern));
  }

  /// 检测 User-Agent 是否应该被移除
  ///
  /// 参考 legado Android 的三层架构：
  /// 如果 UA 显式设置为 "null"，则应该移除 User-Agent 头
  static bool shouldRemoveUserAgent(String? ua) {
    return ua == 'null' || ua == '"null"';
  }
}

class HttpClient {
  static HttpClient? _instance;
  late Dio _dio;
  final math.Random _random = math.Random();

  /// 频率限制管理器
  final RateLimitManager _rateLimitManager = RateLimitManager();

  /// 代理管理器
  ///
  /// 对外暴露为字段，避免不必要的 getter。
  final ProxyManager proxyManager = ProxyManager();

  /// 反爬虫头部构建器 (静态工具类,无需实例化)
  // AntiCrawlerHeaderBuilder 是静态工具类

  /// 当前使用的代理配置(缓存)
  ProxyConfig? _currentProxy;

  HttpClient._internal({Dio? dio}) {
    if (dio != null) {
      _dio = dio;
    } else {
      _initializeDio();
    }
  }

  factory HttpClient({Dio? dio}) {
    if (dio != null) {
      // For testing: create a new instance with the provided Dio
      return HttpClient._internal(dio: dio);
    }
    _instance ??= HttpClient._internal();
    return _instance!;
  }

  void _initializeDio() {
    _dio = Dio();

    // 基础配置
    // 与 legado Android 原版保持一致：只发送最基本的请求头
    // 参考: HttpHelper.kt:70-81
    _dio.options = BaseOptions(
      connectTimeout: const Duration(seconds: 15), // 与原版一致: 15秒
      receiveTimeout: const Duration(seconds: 60), // 与原版一致: 60秒
      sendTimeout: const Duration(seconds: 15), // 与原版一致: 15秒
      headers: {
        // User-Agent: 与原版默认值一致 (Windows Chrome)
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        // 与原版一致: 只发送以下3个头部
        'Keep-Alive': '300',
        'Connection': 'Keep-Alive',
        'Cache-Control': 'no-cache',
        // 注意: 原版不发送 Accept, Accept-Language, Accept-Encoding 等头部
        // 这些头部由书源规则或反爬虫增强时按需添加
      },
      followRedirects: true,
      maxRedirects: 5,
      // 接受所有状态码，让业务层通过 NetworkStrResponse.isSuccess 判断
      // 这样可以让 404/5xx 等错误正常返回 Response，避免在 HTTP 层抛异常
      validateStatus: (status) {
        return status != null;
      },
    );

    // 禁用重试拦截器：HTTP 层不再重试，失败后由上层直接切换到 WebView
    // 原因：多层重试叠加导致总等待时间过长，影响用户体验
    // _dio.interceptors.add(RetryInterceptor(
    //   dio: _dio,
    //   maxRetries: 0,
    //   retryDelay: const Duration(seconds: 1),
    // ));

    // 添加错误处理拦截器
    _dio.interceptors.add(ErrorHandlingInterceptor());

    // 添加优化的日志拦截器（仅在调试模式下）
    if (kDebugMode) {
      _dio.interceptors.add(
        OptimizedLogInterceptor(
          maxResponseLength: 1000,
          logRequestHeaders: true,
          logResponseHeaders: true,
          logRequestBody: false,
          logResponseBody: true,
        ),
      );
    }

    // 配置HTTPS证书忽略（用于测试环境）
    if (_dio.httpClientAdapter is IOHttpClientAdapter) {
      (_dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final client = io.HttpClient();
        client.badCertificateCallback = (cert, host, port) => true;
        client.connectionTimeout = const Duration(seconds: 10);
        client.idleTimeout = const Duration(seconds: 30);
        return client;
      };
    }
  }

  /// 配置代理
  ///
  /// 根据enableProxy参数和ProxyManager状态配置HttpClient的代理设置。
  /// 支持代理失败后自动切换和降级到直连。
  void _configureProxy({required bool enableProxy}) {
    if (!kIsWeb && _dio.httpClientAdapter is IOHttpClientAdapter) {
      final adapter = _dio.httpClientAdapter as IOHttpClientAdapter;

      if (enableProxy) {
        // 尝试获取可用代理
        final proxy = proxyManager.getNextProxy();

        if (proxy != null && proxy != _currentProxy) {
          // 代理配置变更,更新HttpClient
          _currentProxy = proxy;

          adapter.createHttpClient = () {
            final client = io.HttpClient();

            // 配置代理
            client.findProxy = (uri) => proxy.toProxyString();

            // 配置代理认证
            if (proxy.username != null && proxy.password != null) {
              client.addProxyCredentials(
                proxy.host,
                proxy.port,
                'realm',
                io.HttpClientBasicCredentials(proxy.username!, proxy.password!),
              );
            }

            // 保持其他配置
            client.badCertificateCallback = (cert, host, port) => true;
            client.connectionTimeout = const Duration(seconds: 10);
            client.idleTimeout = const Duration(seconds: 30);

            return client;
          };

          AppLogger.instance.debug(
            '[HttpClient] 代理已配置: ${proxy.toProxyString()}',
          );
        } else if (proxy == null && _currentProxy != null) {
          // 所有代理不可用,降级到直连
          _currentProxy = null;
          _resetHttpClientAdapter();
          AppLogger.instance.debug('[HttpClient] 所有代理不可用,降级到直连');
        }
      } else if (_currentProxy != null) {
        // 禁用代理,重置为直连
        _currentProxy = null;
        _resetHttpClientAdapter();
        AppLogger.instance.debug('[HttpClient] 代理已禁用,使用直连');
      }
    }
  }

  /// 重置HttpClient适配器为直连模式
  void _resetHttpClientAdapter() {
    if (!kIsWeb && _dio.httpClientAdapter is IOHttpClientAdapter) {
      final adapter = _dio.httpClientAdapter as IOHttpClientAdapter;

      adapter.createHttpClient = () {
        final client = io.HttpClient();
        client.badCertificateCallback = (cert, host, port) => true;
        client.connectionTimeout = const Duration(seconds: 10);
        client.idleTimeout = const Duration(seconds: 30);
        return client;
      };
    }
  }

  static String _decodeTextResponse(
    List<int> bytes,
    RequestOptions _,
    ResponseBody response,
  ) {
    final contentType =
        response.headers[Headers.contentTypeHeader]?.firstOrNull;
    return EncodingDetector.decode(
      bytes: bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
      contentType: contentType,
    );
  }

  /// 创建全新的 Dio 实例（无状态污染）
  ///
  /// 解决问题：单例 Dio 的 IOHttpClientAdapter/连接池可能导致某些请求失败（HTTP 400）
  /// 通过每次请求创建新实例，避免连接池状态、TLS 会话等被复用
  Dio _createFreshDio({
    Map<String, dynamic>? headers,
    Duration? connectTimeout,
    Duration? receiveTimeout,
    Duration? sendTimeout,
    bool followRedirects = true,
  }) {
    final freshDio = Dio();
    // 与 legado Android 原版保持一致的默认请求头
    // 参考: HttpHelper.kt:70-81
    final defaultHeaders = <String, dynamic>{
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      'Keep-Alive': '300',
      'Connection': 'Keep-Alive',
      'Cache-Control': 'no-cache',
    };
    // 如果传入了自定义headers，合并到默认headers（自定义优先）
    if (headers != null) {
      defaultHeaders.addAll(headers);
    }
    freshDio.options = BaseOptions(
      connectTimeout: connectTimeout ?? const Duration(seconds: 15),
      receiveTimeout: receiveTimeout ?? const Duration(seconds: 60),
      sendTimeout: sendTimeout ?? const Duration(seconds: 15),
      headers: defaultHeaders,
      followRedirects: followRedirects,
      maxRedirects: 5,
      validateStatus: (status) => status != null,
    );

    // 配置 HTTPS 证书忽略（用于支持证书配置不规范的书源站点）
    if (!kIsWeb && freshDio.httpClientAdapter is IOHttpClientAdapter) {
      (freshDio.httpClientAdapter as IOHttpClientAdapter).createHttpClient =
          () {
            final client = io.HttpClient();
            client.badCertificateCallback = (cert, host, port) => true;
            client.connectionTimeout =
                connectTimeout ?? const Duration(seconds: 10);
            client.idleTimeout = const Duration(seconds: 30);
            return client;
          };
    }

    // 仅在调试模式下添加优化的日志拦截器
    if (kDebugMode) {
      freshDio.interceptors.add(
        OptimizedLogInterceptor(
          maxResponseLength: 500,
          logRequestHeaders: true,
          logResponseHeaders: false,
          logRequestBody: false,
          logResponseBody: false,
        ),
      );
    }

    if (_dio.httpClientAdapter is! IOHttpClientAdapter) {
      freshDio.httpClientAdapter = _dio.httpClientAdapter;
    }

    return freshDio;
  }

  /// 执行HTTP请求，带有重试、错误处理和域名迁移
  Future<Response<dynamic>> request({
    required String url,
    String method = 'GET',
    Map<String, dynamic>? headers,
    dynamic data,
    Map<String, dynamic>? queryParameters,
    int maxRetries = 3,
    int statusRetries = 0,
    Duration? timeout,
    String? requestCharset, // e.g. 'GBK'
    String? responseCharset, // e.g. 'GBK'
    bool enableCookieJar = false,
    bool sendStoredCookies = true,
    bool enableRandomDelay = false, // 启用随机延迟(反爬虫) - 已废弃,使用enableAntiCrawler
    bool rotateUserAgent =
        false, // 启用User-Agent轮换(反爬虫) - 已废弃,使用enableAntiCrawler
    bool enableAntiCrawler = false, // 启用完整的反爬虫增强(P0功能)
    bool enableEnhancedHeaders = false, // 启用增强请求头(Sec-Ch-Ua等)
    bool enableProxy = false, // 启用代理支持(P1功能)
    bool retainRawResponseBytes = false, // 显式保留响应字节，供 AnalyzeUrl.type 转 hex
    CancelToken? cancelToken,
  }) async {
    final requestId = DateTime.now().millisecondsSinceEpoch
        .toString()
        .substring(8);
    final startTime = DateTime.now();

    final redactedUrl = _redactedUrlForLog(url);
    AppLogger.instance.info('[HTTP][$requestId] ========== 开始请求 ==========');
    AppLogger.instance.info('[HTTP][$requestId] $method $redactedUrl');
    AppLogger.instance.debug('[HTTP][$requestId] URL: $redactedUrl');
    if (headers != null && headers.isNotEmpty) {
      AppLogger.instance.debug(
        '[HTTP][$requestId] 请求头: ${headers.keys.join(', ')}',
      );
    }
    if (data != null) {
      AppLogger.instance.debug(
        '[HTTP][$requestId] 请求体: ${data.toString().length}字符',
      );
    }
    AppLogger.instance.debug(
      '[HTTP][$requestId] 选项: timeout=${timeout?.inSeconds}s, charset=$responseCharset, cookie=$enableCookieJar, antiCrawler=$enableAntiCrawler, proxy=$enableProxy',
    );

    // 如果URL是来自JS/WebView的错误字符串，直接抛出说明性异常，避免继续发起网络请求
    if (url.startsWith('error:')) {
      AppLogger.instance.error(
        '[HTTP][$requestId] URL无效: ${_redactedUrlForLog(url)}',
      );
      throw ArgumentError('Invalid URL from JS/WebView');
    }
    final normalizedUrl = _normalizeUrl(url);

    try {
      // ========== 代理支持: 配置代理 ==========
      if (enableProxy) {
        _configureProxy(enableProxy: true);
      }

      // ========== 反爬虫增强: 频率控制 ==========
      if (enableAntiCrawler) {
        // 等待频率控制(令牌桶 + 自适应延迟)
        await _rateLimitManager.acquire(normalizedUrl);
      } else if (enableRandomDelay) {
        // 向后兼容: 旧的随机延迟逻辑
        final delayMs = 100 + _random.nextInt(400);
        await Future.delayed(Duration(milliseconds: delayMs));
      }

      final options = Options(
        method: method,
        headers: headers,
        sendTimeout: timeout ?? const Duration(seconds: 30),
        receiveTimeout: timeout ?? const Duration(seconds: 60), // 与基础配置保持一致
      );

      // 如果期望特定编码或调用方显式需要响应字节，则以字节形式接收。
      if (retainRawResponseBytes ||
          (responseCharset != null && responseCharset.isNotEmpty)) {
        options.responseType = ResponseType.bytes;
        if (responseCharset != null && responseCharset.isNotEmpty) {
          AppLogger.instance.debug(
            '[HttpClient] 设置 ResponseType.bytes 用于 $responseCharset 编码解码',
          );
        } else {
          AppLogger.instance.debug(
            '[HttpClient] 设置 ResponseType.bytes 保留原始响应字节',
          );
        }
      } else {
        // 避免对 HTML 响应错误地按 JSON 解析
        options.responseType = ResponseType.plain;
        options.responseDecoder = _decodeTextResponse;
      }

      dynamic outgoingData = data;
      Map<String, dynamic> outgoingHeaders = _normalizeHeaderKeys(
        Map<String, dynamic>.from(headers ?? {}),
      );
      // Keep caller-provided cookies separate from cookies attached from the
      // jar. The latter are regenerated for every status retry so a Set-Cookie
      // from the previous response can take effect immediately.
      final explicitCookieHeader = _getHeaderIgnoreCase(
        outgoingHeaders,
        'Cookie',
      );

      // ========== 反爬虫增强: 请求头增强 ==========
      if (enableAntiCrawler || enableEnhancedHeaders) {
        // 使用 AntiCrawlerHeaderBuilder 构建完整的现代浏览器指纹
        final customUA = outgoingHeaders['User-Agent']?.toString();
        final customReferer = outgoingHeaders['Referer']?.toString();

        // 构建增强头部
        final enhancedHeaders = AntiCrawlerHeaderBuilder.buildHeaders(
          url: normalizedUrl,
          customUserAgent: customUA,
          referer: customReferer,
          rotateProfile: enableAntiCrawler ? true : false,
          existingHeaders: outgoingHeaders,
        );

        // 合并增强头部(现有头部优先)
        for (final entry in enhancedHeaders.entries) {
          if (!outgoingHeaders.containsKey(entry.key)) {
            outgoingHeaders[entry.key] = entry.value;
          }
        }

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HttpClient] 使用反爬虫增强请求头 (${enhancedHeaders.length}个头部)',
          );
        }
      } else {
        // ========== 向后兼容: 旧的UA处理逻辑 ==========
        const uaKey = 'User-Agent';
        final existingUA = outgoingHeaders[uaKey]?.toString();

        if (existingUA == null || existingUA.isEmpty) {
          // 层级2: 请求中无 UA → 使用全局默认 (自动注入)
          if (rotateUserAgent) {
            outgoingHeaders[uaKey] = UserAgentRotator.getRandomUserAgent();
            AppLogger.instance.debug('[HttpClient] 注入随机 User-Agent (反爬虫)');
          } else {
            outgoingHeaders[uaKey] = UserAgentRotator.userAgent;
            AppLogger.instance.debug('[HttpClient] 注入全局默认 User-Agent');
          }
        } else if (UserAgentRotator.shouldRemoveUserAgent(existingUA)) {
          // 层级3: 显式 "null" → 移除 UA 头
          outgoingHeaders.remove(uaKey);
          AppLogger.instance.debug('[HttpClient] 移除 User-Agent (显式 null)');
        }
        // 层级1: 请求中已有 UA → 保持不变 (书源自定义)
      }

      // 按需对请求体进行编码和设置 Content-Type
      // 与 legado Android 原版对齐: OkHttpUtils.kt:139-199, AnalyzeUrl.kt:440-468
      // POST 请求的 Content-Type 判断逻辑:
      // 1. 如果 headers 中已有 Content-Type → 使用自定义值
      // 2. 如果 body 是 JSON 格式 → application/json; charset=UTF-8
      // 3. 否则 → application/x-www-form-urlencoded
      if (method.toUpperCase() == 'POST' && data is String) {
        final existingContentType = outgoingHeaders['Content-Type']?.toString();

        if (existingContentType != null && existingContentType.isNotEmpty) {
          // 情况1: 已有自定义 Content-Type，保持不变
          // 如果需要 GBK 编码，进行编码
          if (requestCharset != null && requestCharset.toUpperCase() == 'GBK') {
            outgoingData = gbk_bytes.encode(data);
          }
          AppLogger.instance.debug(
            '[HttpClient] POST 使用自定义 Content-Type: $existingContentType',
          );
        } else if (_isJsonContent(data)) {
          // 情况2: body 是 JSON 格式，使用 application/json
          outgoingHeaders['Content-Type'] = 'application/json; charset=UTF-8';
          AppLogger.instance.debug(
            '[HttpClient] POST 检测到 JSON body，使用 application/json',
          );
        } else {
          // 情况3: 默认表单格式
          if (requestCharset != null && requestCharset.toUpperCase() == 'GBK') {
            outgoingData = gbk_bytes.encode(data);
            outgoingHeaders['Content-Type'] =
                'application/x-www-form-urlencoded; charset=GBK';
          } else {
            outgoingHeaders['Content-Type'] =
                'application/x-www-form-urlencoded; charset=UTF-8';
          }
          AppLogger.instance.debug('[HttpClient] POST 使用表单格式');
        }

        // 常见站点校验：Referer 与 Origin
        try {
          final uri = Uri.parse(url);
          outgoingHeaders.putIfAbsent(
            'Origin',
            () => '${uri.scheme}://${uri.host}',
          );
          outgoingHeaders.putIfAbsent('Referer', () => url);
        } catch (_) {}
      }

      options.headers = outgoingHeaders;

      // Only per-exchange options can carry Cookie. A base header would also
      // apply on redirects where this header was deliberately omitted.
      final baseHeaders = Map<String, dynamic>.from(outgoingHeaders);
      _removeHeaderIgnoreCase(baseHeaders, 'Cookie');

      // 使用全新的 Dio 实例发送请求（解决单例连接池/状态污染问题）
      final freshDio = _createFreshDio(
        headers: baseHeaders,
        connectTimeout: timeout ?? const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 60),
        sendTimeout: const Duration(seconds: 30),
        // Handle redirects one hop at a time so intermediate Set-Cookie
        // headers can be persisted and destination-scoped cookies attached.
        followRedirects: false,
      );

      Response<dynamic> response;
      var attempt = 0;
      while (true) {
        response = await _requestFollowingRedirects(
          dio: freshDio,
          url: normalizedUrl,
          data: outgoingData,
          queryParameters: queryParameters,
          options: options,
          cancelToken: cancelToken,
          requestHeaders: outgoingHeaders,
          explicitCookie: explicitCookieHeader,
          sendStoredCookies: sendStoredCookies,
          persistCookies: enableCookieJar,
        );
        final statusCode = response.statusCode ?? 0;
        final shouldRetryStatus =
            (statusCode < 200 || statusCode >= 300) &&
            attempt < statusRetries &&
            !(response.headers['cf-mitigated']?.any(
                  (value) => value.trim().toLowerCase() == 'challenge',
                ) ??
                false);
        if (!shouldRetryStatus) {
          break;
        }
        if (cancelToken?.isCancelled == true) {
          throw DioException.requestCancelled(
            requestOptions: response.requestOptions,
            reason: 'Request cancelled before status retry',
          );
        }

        // A retry is a new HTTP exchange. Persist cookies from the failed
        // response and refresh the next request's Cookie header first.
        if (enableCookieJar) {
          await _saveCookies(normalizedUrl, response);
        }
        attempt++;
      }

      // ========== 响应日志 ==========
      final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      final responseSize = response.data?.toString().length ?? 0;
      AppLogger.instance.info(
        '[HTTP][$requestId] ✅ 响应成功: ${response.statusCode} ${response.statusMessage ?? ''} (${elapsedMs}ms, $responseSize 字符)',
      );
      AppLogger.instance.debug(
        '[HTTP][$requestId] 响应头: ${response.headers.map.keys.join(', ')}',
      );
      if (responseSize > 0 && responseSize < 500) {
        AppLogger.instance.debug('[HTTP][$requestId] 响应体预览: ${response.data}');
      } else if (responseSize >= 500) {
        AppLogger.instance.debug(
          '[HTTP][$requestId] 响应体预览: ${response.data.toString().substring(0, 200)}...(共 $responseSize 字符)',
        );
      }

      // ========== 反爬虫增强: 记录成功请求 ==========
      if (enableAntiCrawler) {
        _rateLimitManager.recordRequest(
          sourceUrl: normalizedUrl,
          success: true,
          statusCode: response.statusCode,
        );
      }

      // ========== 代理支持: 标记代理成功 ==========
      if (enableProxy && _currentProxy != null) {
        proxyManager.markProxySuccess(_currentProxy!.id);
      }

      // 如需按指定编码解码响应体
      if (!retainRawResponseBytes &&
          responseCharset != null &&
          responseCharset.isNotEmpty) {
        AppLogger.instance.debug(
          '[HttpClient] 检测到 responseCharset: $responseCharset',
        );
        AppLogger.instance.debug(
          '[HttpClient] response.data 类型: ${response.data.runtimeType}',
        );

        if (response.data is List<int>) {
          final bytes = response.data as List<int>;
          AppLogger.instance.debug(
            '[HttpClient] 开始解码 ${bytes.length} 字节，使用编码: $responseCharset',
          );

          String decoded;
          final charsetUpper = responseCharset.toUpperCase();
          if (charsetUpper == 'GBK' || charsetUpper == 'GB2312') {
            decoded = gbk_bytes.decode(Uint8List.fromList(bytes));
            AppLogger.instance.debug(
              '[HttpClient] GBK 解码完成，结果长度: ${decoded.length} 字符',
            );
          } else {
            // 对于 UTF-8 或其他编码，使用 utf8.decode 并允许畸形字符
            decoded = utf8.decode(bytes, allowMalformed: true);
            AppLogger.instance.debug(
              '[HttpClient] UTF-8 解码完成，结果长度: ${decoded.length} 字符',
            );
          }

          // 覆盖 data 为解码后的字符串
          if (enableCookieJar) {
            await _saveCookies(normalizedUrl, response);
          }
          return Response<String>(
            data: decoded,
            headers: response.headers,
            isRedirect: response.isRedirect,
            redirects: response.redirects,
            requestOptions: response.requestOptions,
            statusCode: response.statusCode,
            statusMessage: response.statusMessage,
            extra: response.extra,
          );
        } else {
          AppLogger.instance.warning(
            '[HttpClient] 警告: response.data 不是 List<int>，跳过自定义解码',
          );
        }
      }
      if (enableCookieJar) {
        await _saveCookies(normalizedUrl, response);
      }
      return response;
    } on DioException catch (e) {
      if (_shouldSuppressExpectedCancelLog(e)) {
        rethrow;
      }

      // ========== 错误日志 ==========
      final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      AppLogger.instance.error(
        '[HTTP][$requestId] ❌ 请求失败: ${e.type.name} (${elapsedMs}ms)',
      );
      AppLogger.instance.error('[HTTP][$requestId] 错误信息: ${e.message}');
      if (e.response != null) {
        AppLogger.instance.error(
          '[HTTP][$requestId] 响应状态: ${e.response?.statusCode} ${e.response?.statusMessage}',
        );
        final errorBody = e.response?.data?.toString() ?? '';
        if (errorBody.isNotEmpty && errorBody.length < 500) {
          AppLogger.instance.debug(
            '[HTTP][$requestId] 错误响应体: ${errorBody.length}字符',
          );
        }
      }

      // ========== 反爬虫增强: 记录失败请求 ==========
      if (enableAntiCrawler) {
        _rateLimitManager.recordRequest(
          sourceUrl: normalizedUrl,
          success: false,
          statusCode: e.response?.statusCode,
        );
      }

      // ========== 代理支持: 标记代理失败并尝试切换 ==========
      if (enableProxy && _currentProxy != null) {
        final isProxyError = _isProxyRelatedError(e);
        if (isProxyError) {
          proxyManager.markProxyFailure(
            _currentProxy!.id,
            e.message ?? '代理连接失败',
          );
          AppLogger.instance.error('[HttpClient] 代理失败,尝试切换到下一个代理...');

          // 尝试切换代理并重试
          final nextProxy = proxyManager.getNextProxy();
          if (nextProxy != null && nextProxy.id != _currentProxy!.id) {
            AppLogger.instance.debug('[HttpClient] 切换到下一个代理');
            // 递归重试(使用新代理)
            return await request(
              url: url,
              method: method,
              headers: headers,
              data: data,
              queryParameters: queryParameters,
              maxRetries: maxRetries > 0 ? maxRetries - 1 : 0,
              statusRetries: statusRetries,
              timeout: timeout,
              requestCharset: requestCharset,
              responseCharset: responseCharset,
              enableCookieJar: enableCookieJar,
              sendStoredCookies: sendStoredCookies,
              enableRandomDelay: enableRandomDelay,
              rotateUserAgent: rotateUserAgent,
              enableAntiCrawler: enableAntiCrawler,
              enableEnhancedHeaders: enableEnhancedHeaders,
              enableProxy: enableProxy,
              retainRawResponseBytes: retainRawResponseBytes,
              cancelToken: cancelToken,
            );
          }
        }
      }

      // DNS解析失败或其他错误，直接抛出
      // 注意：移除了域名迁移逻辑，与 Legado 原版保持一致
      AppLogger.instance.error('[HTTP ERROR] ${_redactedUrlForLog(url)}: $e');
      rethrow;
    } catch (e) {
      AppLogger.instance.error(
        '[HTTP ERROR] ${_redactedUrlForLog(url)}: ${e.runtimeType}',
      );
      rethrow;
    }
  }

  static bool _shouldSuppressExpectedCancelLog(Object error) {
    if (error is! DioException || error.type != DioExceptionType.cancel) {
      return false;
    }
    final text = '${error.message ?? ''} ${error.error ?? ''}';
    return text.contains('reset search view state') ||
        text.contains('user stopped search') ||
        text.contains('user paused search') ||
        text.contains('source search finished');
  }

  @visibleForTesting
  static bool shouldSuppressErrorLogForTesting(Object error) =>
      _shouldSuppressExpectedCancelLog(error);

  static String _redactedUrlForLog(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.host.isEmpty) {
      return rawUrl.length > 80 ? '${rawUrl.substring(0, 77)}...' : rawUrl;
    }
    final port = uri.hasPort ? ':${uri.port}' : '';
    final query = uri.hasQuery ? '?…' : '';
    return '${uri.scheme}://${uri.host}$port/…$query';
  }

  String? _validateHttpUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed != null &&
        parsed.hasScheme &&
        parsed.host.isNotEmpty &&
        !parsed.host.contains('%')) {
      return parsed.toString();
    }
    return null;
  }

  String _normalizeUrl(String rawUrl) {
    final trimmed = rawUrl.trim();

    // 非 http/https 的 URL 保持原样交由上游处理
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return trimmed;
    }

    final validated = _validateHttpUrl(trimmed);
    if (validated != null) {
      return validated;
    }

    // 尝试修复 host 与路径混在一起的场景，例如 http://example.com%E4B8%AD
    final schemeEnd = trimmed.indexOf('://');
    final afterScheme = schemeEnd >= 0 && schemeEnd + 3 < trimmed.length
        ? trimmed.substring(schemeEnd + 3)
        : '';

    // 找到第一个不是合法 host 字符的分界点
    final invalidHostChar = RegExp(
      r'[^A-Za-z0-9.\-:\[\]]',
    ).firstMatch(afterScheme);
    if (invalidHostChar != null) {
      final hostPart = afterScheme.substring(0, invalidHostChar.start);
      final rest = afterScheme.substring(invalidHostChar.start);
      if (rest.isNotEmpty &&
          !rest.startsWith('/') &&
          !rest.startsWith('?') &&
          !rest.startsWith('#')) {
        final candidate =
            '${trimmed.substring(0, schemeEnd + 3)}$hostPart/${rest.startsWith('/') ? rest.substring(1) : rest}';
        final normalized = _validateHttpUrl(candidate);
        if (normalized != null) {
          AppLogger.instance.debug('[REQUEST] 修正缺失路径分隔符的URL: $normalized');
          return normalized;
        }
      }
    }

    throw ArgumentError('Invalid URL: $rawUrl');
  }

  @visibleForTesting
  String normalizeUrlForTesting(String url) => _normalizeUrl(url);

  String? _mergeCookies(String? existing, String? newCookie) =>
      CookieManager().mergeRequestCookies(existing, newCookie);

  /// 规范化请求头键名（大小写不敏感）
  ///
  /// 重点处理 `Cookie/cookie` 重复键，避免重复发送导致请求头膨胀。
  Map<String, dynamic> _normalizeHeaderKeys(Map<String, dynamic> headers) {
    if (headers.isEmpty) return headers;

    const canonicalMap = <String, String>{
      'cookie': 'Cookie',
      'user-agent': 'User-Agent',
      'content-type': 'Content-Type',
      'referer': 'Referer',
      'origin': 'Origin',
    };

    final normalized = <String, dynamic>{};
    String? mergedCookie;

    headers.forEach((key, value) {
      final canonicalKey = canonicalMap[key.toLowerCase()] ?? key;
      if (canonicalKey == 'Cookie') {
        mergedCookie = _mergeCookies(mergedCookie, value.toString());
        return;
      }
      normalized[canonicalKey] = value;
    });

    if (mergedCookie != null && mergedCookie!.isNotEmpty) {
      normalized['Cookie'] = mergedCookie!;
    }

    return normalized;
  }

  String? _getHeaderIgnoreCase(Map<String, dynamic> headers, String name) {
    final target = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) {
        return entry.value?.toString();
      }
    }
    return null;
  }

  void _removeHeaderIgnoreCase(Map<String, dynamic> headers, String name) {
    final target = name.toLowerCase();
    final keys = headers.keys.where((k) => k.toLowerCase() == target).toList();
    for (final key in keys) {
      headers.remove(key);
    }
  }

  Future<Response<dynamic>> _requestFollowingRedirects({
    required Dio dio,
    required String url,
    required dynamic data,
    required Map<String, dynamic>? queryParameters,
    required Options options,
    required CancelToken? cancelToken,
    required Map<String, dynamic> requestHeaders,
    required String? explicitCookie,
    required bool sendStoredCookies,
    required bool persistCookies,
  }) async {
    final originalUri = Uri.parse(url);
    var currentUri = originalUri;
    var currentMethod = options.method ?? 'GET';
    dynamic currentData = data;
    Map<String, dynamic>? currentQueryParameters = queryParameters;
    var dropBodyHeaders = false;
    final redirects = <RedirectRecord>[];
    final maxRedirects = options.maxRedirects ?? dio.options.maxRedirects;

    while (true) {
      final headers = Map<String, dynamic>.from(requestHeaders);
      final sameOrigin = _sameOrigin(originalUri, currentUri);
      if (!sameOrigin) {
        for (final name in ['Authorization', 'Proxy-Authorization', 'Host']) {
          _removeHeaderIgnoreCase(headers, name);
        }
      }
      if (dropBodyHeaders) {
        for (final name in [
          'Content-Length',
          'Content-Type',
          'Transfer-Encoding',
        ]) {
          _removeHeaderIgnoreCase(headers, name);
        }
      }

      _removeHeaderIgnoreCase(headers, 'Cookie');
      final exchangeOptions = options.copyWith(
        method: currentMethod,
        headers: headers,
        followRedirects: false,
      );
      final exchangeCookie = sameOrigin ? explicitCookie : null;
      if (sendStoredCookies) {
        await _attachCookies(
          currentUri.toString(),
          exchangeOptions,
          explicitCookie: exchangeCookie,
        );
      } else if (exchangeCookie != null) {
        headers['Cookie'] = exchangeCookie;
        exchangeOptions.headers = headers;
      }

      final response = await dio.request(
        currentUri.toString(),
        data: currentData,
        queryParameters: currentQueryParameters,
        options: exchangeOptions,
        cancelToken: cancelToken,
      );
      final statusCode = response.statusCode ?? 0;
      final location = response.headers.value('location');
      if (![301, 302, 303, 307, 308].contains(statusCode) ||
          location == null ||
          location.trim().isEmpty) {
        response
          ..redirects = redirects
          ..isRedirect = redirects.isNotEmpty || response.isRedirect;
        return response;
      }

      if (redirects.length >= maxRedirects) {
        throw DioException(
          requestOptions: response.requestOptions,
          response: response,
          type: DioExceptionType.badResponse,
          message: 'Too many redirects while requesting $url',
        );
      }

      final targetUri = currentUri.resolve(location.trim());
      if (targetUri.host.isEmpty ||
          (targetUri.scheme != 'http' && targetUri.scheme != 'https')) {
        response
          ..redirects = redirects
          ..isRedirect = redirects.isNotEmpty || response.isRedirect;
        return response;
      }

      if (persistCookies) {
        await _saveCookies(currentUri.toString(), response);
      }
      redirects.add(RedirectRecord(statusCode, currentMethod, targetUri));

      final method = currentMethod.toUpperCase();
      final switchToGet =
          statusCode == 303 ||
          ((statusCode == 301 || statusCode == 302) && method == 'POST');
      if (switchToGet) {
        currentMethod = 'GET';
        currentData = null;
        dropBodyHeaders = true;
      }
      currentUri = targetUri;
      currentQueryParameters = null;
    }
  }

  bool _sameOrigin(Uri first, Uri second) =>
      first.scheme.toLowerCase() == second.scheme.toLowerCase() &&
      first.host.toLowerCase() == second.host.toLowerCase() &&
      first.port == second.port;

  Future<void> _attachCookies(
    String url,
    Options options, {
    String? explicitCookie,
  }) async {
    try {
      // 使用 CookieManager 获取合并后的 Cookie（持久 + Session）
      // 对齐 Android: AnalyzeUrl.kt:604-626
      final cookieManager = CookieManager();
      await cookieManager.initialize(); // 确保 Cookie 从数据库加载
      final mergedCookie = cookieManager.getCookie(url);

      final headerMap = Map<String, dynamic>.from(options.headers ?? {});
      _removeHeaderIgnoreCase(headerMap, 'Cookie');
      var finalCookie = _mergeCookies(mergedCookie, explicitCookie);
      if (finalCookie != null && finalCookie.isNotEmpty) {
        finalCookie = cookieManager.limitCookieSize(
          finalCookie,
          maxSize: CookieManager.maxRequestCookieSize,
          preferAuthCookies: true,
        );
        headerMap['Cookie'] = finalCookie;

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[HttpClient] 附加 Cookie: ${finalCookie.length} 字符',
          );
        }
      }
      options.headers = headerMap;
    } catch (e) {
      AppLogger.instance.error('[Cookie] 附加 Cookie 失败: $e');
    }
  }

  Future<void> _saveCookies(String url, Response response) async {
    try {
      final setCookies = response.headers['set-cookie'];
      if (setCookies == null || setCookies.isEmpty) return;

      // 使用 CookieManager 保存 Cookie（统一管理持久化）
      final cookieManager = CookieManager();
      await cookieManager.initialize();

      final responseUri = response.realUri;
      final cookieUrl = responseUri.hasScheme && responseUri.host.isNotEmpty
          ? responseUri.toString()
          : url;

      // 构建 headers map 供 CookieManager 解析
      final headersMap = <String, List<String>>{'set-cookie': setCookies};
      await cookieManager.saveCookiesFromHeaders(headersMap, cookieUrl);

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[Cookie] 保存 ${setCookies.length} 条 Cookie: ${Uri.parse(cookieUrl).host}',
        );
      }
    } catch (e) {
      if (CookieManager.hasResponseCookieWriter) rethrow;
      if (kDebugMode) {
        AppLogger.instance.error('[Cookie] 保存 Cookie 失败: $e');
      }
    }
  }

  /// 从WebView保存Cookie
  ///
  /// WebView执行后调用此方法同步Cookie到HTTP客户端
  ///
  /// [P0-2] 统一 Cookie 存储：委托给 CookieManager.replaceCookie
  /// 确保 HTTP 请求侧读取的 Cookie 与 WebView 写入的 Cookie 来自同一存储源
  ///
  /// @param url 页面URL，用于提取domain
  /// @param cookies Cookie字符串，格式：name1=value1; name2=value2
  Future<void> saveCookiesFromWebView(String url, String cookies) async {
    if (cookies.isEmpty) return;

    try {
      // [P0-2] 统一使用 CookieManager 作为单一真源
      final cookieManager = CookieManager();
      await cookieManager.replaceCookie(url, cookies);

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[Cookie] 从WebView保存Cookie: ${Uri.parse(url).host} (${cookies.length} chars)',
        );
      }
    } catch (e) {
      AppLogger.instance.error('[Cookie] 从WebView保存Cookie异常: $e');
    }
  }

  /// GET请求
  Future<Response<dynamic>> get(
    String url, {
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
    Duration? timeout,
  }) async {
    return request(
      url: url,
      method: 'GET',
      headers: headers,
      queryParameters: queryParameters,
      timeout: timeout,
    );
  }

  /// GET请求 (带缓存支持)
  ///
  /// 优先从缓存获取响应，缓存未命中时发起网络请求并缓存结果。
  /// 适用于书源搜索、书籍详情、目录等可缓存的请求。
  ///
  /// [url] 请求URL
  /// [headers] 请求头
  /// [queryParameters] 查询参数
  /// [timeout] 超时时间
  /// [cacheTtl] 缓存有效期（默认使用HttpResponseCache配置的10分钟）
  /// [skipCache] 是否跳过缓存（强制从网络获取）
  Future<Response<dynamic>> cachedGet(
    String url, {
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
    Duration? timeout,
    Duration? cacheTtl,
    bool skipCache = false,
  }) async {
    final cache = HttpResponseCache.instance;

    // 1. 尝试从缓存获取（除非明确跳过）
    if (!skipCache) {
      final cachedResponse = await cache.get(
        url,
        method: 'GET',
        headers: headers,
        queryParameters: queryParameters,
      );

      if (cachedResponse != null) {
        // 构造一个模拟的Response返回
        return Response<String>(
          data: cachedResponse,
          requestOptions: RequestOptions(path: url),
          statusCode: 200,
          statusMessage: 'OK (cached)',
        );
      }
    }

    // 2. 缓存未命中，发起网络请求
    final response = await request(
      url: url,
      method: 'GET',
      headers: headers,
      queryParameters: queryParameters,
      timeout: timeout,
    );

    // 3. 缓存成功的响应
    if (response.statusCode != null &&
        response.statusCode! >= 200 &&
        response.statusCode! < 300) {
      final responseData = response.data;
      if (responseData is String && responseData.isNotEmpty) {
        await cache.put(
          url,
          responseData,
          method: 'GET',
          headers: headers,
          queryParameters: queryParameters,
          ttl: cacheTtl,
        );
      }
    }

    return response;
  }

  /// POST请求
  Future<Response<dynamic>> post(
    String url, {
    Map<String, dynamic>? headers,
    dynamic data,
    Duration? timeout,
  }) async {
    return request(
      url: url,
      method: 'POST',
      headers: headers,
      data: data,
      timeout: timeout,
    );
  }

  /// 下载文件
  Future<Response<dynamic>> download(
    String url,
    String savePath, {
    Map<String, dynamic>? headers,
    ProgressCallback? onReceiveProgress,
  }) async {
    return await _dio.download(
      url,
      savePath,
      options: Options(headers: headers),
      onReceiveProgress: onReceiveProgress,
    );
  }

  /// 检查URL可达性
  Future<bool> isUrlReachable(String url, {Duration? timeout}) async {
    try {
      final response = await _dio.head(
        url,
        options: Options(
          sendTimeout: timeout ?? const Duration(seconds: 5),
          receiveTimeout: timeout ?? const Duration(seconds: 5),
        ),
      );
      return response.statusCode != null && response.statusCode! < 400;
    } catch (e) {
      AppLogger.instance.debug('[URL REACHABLE CHECK] $url: $e');
      return false;
    }
  }

  /// 批量检查URL可达性
  Future<Map<String, bool>> checkMultipleUrls(
    List<String> urls, {
    Duration? timeout,
    int concurrency = 5,
  }) async {
    final results = <String, bool>{};
    final semaphore = Semaphore(concurrency);

    final futures = urls.map((url) async {
      await semaphore.acquire();
      try {
        final isReachable = await isUrlReachable(url, timeout: timeout);
        results[url] = isReachable;
      } finally {
        semaphore.release();
      }
    });

    await Future.wait(futures);
    return results;
  }

  // ============================================================
  // JSON 检测功能
  // ============================================================

  /// 检测字符串是否为 JSON 格式
  ///
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:447-454
  /// 用于决定 POST 请求的 Content-Type
  bool _isJsonContent(String content) {
    if (content.isEmpty) return false;
    final trimmed = content.trim();
    // JSON 对象或数组
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      return true;
    }
    return false;
  }

  /// 检查是否为代理相关错误
  ///
  /// 识别与代理连接相关的错误,用于触发代理切换逻辑。
  /// 包括:
  /// - 连接超时(可能是代理服务器无响应)
  /// - 连接错误(可能是代理拒绝连接)
  /// - Socket异常(网络层错误)
  /// - HTTP 407(代理认证失败)
  bool _isProxyRelatedError(DioException error) {
    // 连接超时或连接错误很可能是代理问题
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.connectionError) {
      return true;
    }

    // 检查Socket异常
    if (error.error is io.SocketException) {
      final socketError = error.error as io.SocketException;
      final message = socketError.message.toLowerCase();

      // 检查是否包含代理相关的错误消息
      if (message.contains('proxy') ||
          message.contains('connection refused') ||
          message.contains('connection failed') ||
          message.contains('connection reset')) {
        return true;
      }
    }

    // HTTP 407: Proxy Authentication Required
    if (error.response?.statusCode == 407) {
      return true;
    }

    return false;
  }

  /// 销毁客户端
  void dispose() {
    proxyManager.dispose(); // 释放代理管理器资源
    _dio.close();
  }
}

/// 重试拦截器
class RetryInterceptor extends Interceptor {
  final int maxRetries;
  final Duration retryDelay;
  final Dio? dio;

  RetryInterceptor({
    this.maxRetries = 3,
    this.retryDelay = const Duration(seconds: 1),
    this.dio,
  });

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final extra = err.requestOptions.extra;
    final retryCount = extra['retryCount'] ?? 0;

    if (retryCount < maxRetries && _shouldRetry(err)) {
      // 安全地构建URL用于日志
      final urlForLog = _buildUrlSafely(err.requestOptions);
      AppLogger.instance.debug(
        '[RETRY] $urlForLog - Attempt ${retryCount + 1}',
      );

      // 403反爬虫检测：轮换User-Agent
      if (err.response?.statusCode == 403) {
        err.requestOptions.headers['User-Agent'] =
            UserAgentRotator.getRandomUserAgent();
        AppLogger.instance.debug(
          '[RETRY] 403 Forbidden detected, rotating User-Agent',
        );
      }

      // 等待重试
      await Future.delayed(retryDelay * (retryCount + 1));

      // 更新重试次数
      err.requestOptions.extra['retryCount'] = retryCount + 1;

      try {
        // 使用原始的Dio实例重试,保持配置一致
        final dioInstance = dio ?? Dio();
        final response = await dioInstance.fetch(err.requestOptions);
        return handler.resolve(response);
      } catch (e) {
        if (e is DioException) {
          return onError(e, handler);
        }
      }
    }

    return handler.next(err);
  }

  /// 安全地构建URL字符串用于日志,避免URI解析错误
  String _buildUrlSafely(RequestOptions options) {
    try {
      return options.uri.toString();
    } catch (e) {
      // 如果uri解析失败,手动拼接
      final base = options.baseUrl.isNotEmpty ? options.baseUrl : '';
      final path = options.path;
      return '$base$path';
    }
  }

  bool _shouldRetry(DioException error) {
    // 重试条件：网络错误、超时、403反爬虫、或5xx服务器错误
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.unknown ||
        (error.response?.statusCode == 403) ||
        (error.response?.statusCode != null &&
            error.response!.statusCode! >= 500);
  }
}

/// 错误处理拦截器
class ErrorHandlingInterceptor extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    String errorMessage = _getErrorMessage(err);
    AppLogger.instance.error(
      '[HTTP ERROR] ${err.requestOptions.uri}: $errorMessage',
    );

    // 可以在这里添加错误日志记录
    super.onError(err, handler);
  }

  String _getErrorMessage(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return '连接超时';
      case DioExceptionType.sendTimeout:
        return '发送超时';
      case DioExceptionType.receiveTimeout:
        return '接收超时';
      case DioExceptionType.badResponse:
        return '服务器错误: ${error.response?.statusCode}';
      case DioExceptionType.cancel:
        return '请求取消';
      case DioExceptionType.unknown:
        if (error.error is io.SocketException) {
          return '网络连接失败';
        }
        return '未知错误: ${error.error}';
      default:
        return '请求失败';
    }
  }
}

/// 信号量实现，用于控制并发数
class Semaphore {
  final int maxCount;
  int _currentCount;
  final Queue<Completer<void>> _waitQueue = Queue<Completer<void>>();

  Semaphore(this.maxCount) : _currentCount = maxCount;

  Future<void> acquire() async {
    if (_currentCount > 0) {
      _currentCount--;
      return;
    }

    final completer = Completer<void>();
    _waitQueue.add(completer);
    return completer.future;
  }

  void release() {
    if (_waitQueue.isNotEmpty) {
      final completer = _waitQueue.removeFirst();
      completer.complete();
    } else {
      _currentCount++;
    }
  }
}
