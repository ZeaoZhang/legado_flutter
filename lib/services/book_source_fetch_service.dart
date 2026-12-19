import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/anti_crawler_config.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_global_config.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/apis/source/book_source_antibot_handler.dart';
import 'package:legado_ios/services/network/concurrent_rate_limiter.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/services/web/webview_factory.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/utils/url_option_parser.dart';

/// 统一的书源页面抓取服务
///
/// 负责为搜索和发现提供统一的页面抓取入口，包含：
/// - URL 解析与变量替换
/// - HTTP/WebView 请求
/// - Cookie 预热与同步
/// - AntiBot 反爬处理（预留接口）
///
/// [PHASE: add-explore-anti-bot-support] 统一抓取与反爬管道
class BookSourceFetchService {
  static final BookSourceFetchService _instance =
      BookSourceFetchService._internal();
  static BookSourceFetchService get instance => _instance;

  final HttpClient _httpClient;
  final RuleAnalyzer _ruleAnalyzer;
  final BookSourceAntiBotHandler _antiBotHandler;
  final ConcurrentRateLimiter _rateLimiter;
  final AdaptiveFetcher _adaptiveFetcher;

  BookSourceFetchService._internal()
    : _httpClient = HttpClient(),
      _ruleAnalyzer = RuleAnalyzer(),
      _antiBotHandler = BookSourceAntiBotHandler.instance,
      _rateLimiter = ConcurrentRateLimiter(
        defaultMaxConcurrent: 3, // 默认每个域名最多 3 个并发请求
      ),
      _adaptiveFetcher = AdaptiveFetcher.instance;

  /// 带反爬能力的统一页面抓取
  ///
  /// [source] 书源对象
  /// [originalUrl] 原始 URL（可能包含规则）
  /// [baseUrl] 基础 URL（用于相对路径解析）
  /// [variables] 变量替换（如 key、page）
  /// [headers] 额外请求头
  /// [isExplore] 是否为发现请求（用于日志区分）
  /// [enableCookieJar] 是否启用 Cookie 管理
  /// [timeout] 超时时间
  /// [cancelToken] 取消令牌
  /// 返回 [NetworkStrResponse]，已经过 AntiBot 处理
  Future<NetworkStrResponse> fetchPageWithAntiBot({
    required BookSource source,
    required String originalUrl,
    required String baseUrl,
    Map<String, dynamic>? variables,
    Map<String, String>? headers,
    bool isExplore = false,
    bool enableCookieJar = true,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
    BookSourceRequestContext? requestContext,
  }) async {
    final logPrefix = isExplore ? '[FETCH-EXPLORE]' : '[FETCH-SEARCH]';

    if (cancelToken?.isCancelled == true) {
      throw cancelToken!.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: originalUrl),
            reason: 'Book source fetch cancelled before start',
          );
    }

    DiagnosticLogger.logPhase(
      DiagnosticLogger.networkRequest,
      '$logPrefix 统一抓取开始',
      details: {
        '书源': source.bookSourceName,
        '原始URL': DiagnosticLogger.truncate(originalUrl),
      },
    );

    try {
      // 1. 使用 AnalyzeUrl 解析 URL（支持 JS、变量替换、相对路径）
      final analyzeUrl = AnalyzeUrl(
        originalUrl: originalUrl,
        baseUrl: baseUrl,
        variables: variables ?? {},
        ruleAnalyzer: _ruleAnalyzer,
        bookSource: source,
        requestContext: requestContext,
      );

      await analyzeUrl.init();
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: originalUrl),
              reason: 'Book source fetch cancelled during URL analysis',
            );
      }
      final finalUrl = analyzeUrl.getUrl();
      final effectiveCharset = _resolveFetchCharset(
        source: source,
        analyzeUrl: analyzeUrl,
        isExplore: isExplore,
        logPrefix: logPrefix,
      );

      // 提取 source.setVariable() 的更新（如果有）
      final updatedVariableStore = analyzeUrl.getUpdatedVariableStore();
      if (updatedVariableStore != null) {
        developer.log(
          '$logPrefix 检测到 variableStore 更新，将随响应返回',
          name: 'BookSourceFetchService',
        );
      }

      developer.log(
        '$logPrefix 最终URL: ${DiagnosticLogger.truncate(finalUrl)}',
        name: 'BookSourceFetchService',
      );
      developer.log(
        '$logPrefix 请求方法: ${analyzeUrl.getMethod()}',
        name: 'BookSourceFetchService',
      );
      if (effectiveCharset != null && effectiveCharset.isNotEmpty) {
        developer.log(
          '$logPrefix 请求字符集: $effectiveCharset',
          name: 'BookSourceFetchService',
        );
      }

      // 2. 合并请求头
      final requestHeaders = <String, String>{};

      // 书源头（header + loginHeader）
      final sourceHeaders = await SourceAuthHeaderResolver.resolveSourceHeaders(
        sourceUrl: source.bookSourceUrl,
        sourceHeader: source.header,
      );
      if (sourceHeaders.isNotEmpty) {
        requestHeaders.addAll(sourceHeaders);
      }

      // 调用方传入的额外头部
      if (headers != null) {
        requestHeaders.addAll(headers);
      }

      // URL 选项中的头部
      if (analyzeUrl.getHeaders() != null) {
        requestHeaders.addAll(analyzeUrl.getHeaders()!);
      }

      // 注入全局 User-Agent，确保 HTTP/WebView 行为一致（书源自定义 UA 优先）
      requestHeaders.putIfAbsent(
        'User-Agent',
        () => UserAgentRotator.userAgent,
      );

      if (requestHeaders.isNotEmpty) {
        developer.log(
          '$logPrefix 请求头: ${requestHeaders.keys.join(", ")}',
          name: 'BookSourceFetchService',
        );
      }

      // 3. 解析反爬虫配置
      AntiCrawlerConfig antiCrawlerConfig = const AntiCrawlerConfig();
      if (source.antiCrawlerConfig != null &&
          source.antiCrawlerConfig!.isNotEmpty) {
        try {
          antiCrawlerConfig = AntiCrawlerConfig.fromJsonString(
            source.antiCrawlerConfig!,
          );
          developer.log(
            '$logPrefix 反爬虫配置: $antiCrawlerConfig',
            name: 'BookSourceFetchService',
          );
        } catch (e) {
          developer.log(
            '$logPrefix 解析反爬虫配置失败,使用默认配置: $e',
            name: 'BookSourceFetchService',
            level: 900, // Warning
          );
        }
      }

      final shouldEnableCookie = enableCookieJar && source.enabledCookieJar;

      // 4. 发送请求 - 使用自适应策略
      final forceWebView = NetworkGlobalConfig.forceBookSourceWebView;
      final hasResponseType = analyzeUrl.hasResponseType();
      final urlRequiresWebView = analyzeUrl.useWebView() && !hasResponseType;

      DiagnosticLogger.log(
        DiagnosticLogger.networkRequest,
        '$logPrefix 最终URL: ${DiagnosticLogger.truncate(finalUrl)}',
      );

      final requestStartTime = DateTime.now();
      NetworkStrResponse networkResponse;

      // 如果 URL 规则明确要求 WebView，或全局强制 WebView，则直接使用 WebView
      if (finalUrl.startsWith('data:')) {
        networkResponse = _buildDataUrlResponse(
          finalUrl,
          encodeBytesAsHex: hasResponseType,
        );
      } else if (hasResponseType) {
        final response = await _httpClient.request(
          url: finalUrl,
          method: analyzeUrl.getMethod(),
          headers: requestHeaders,
          data: analyzeUrl.getRequestBody(),
          requestCharset: effectiveCharset,
          responseCharset: effectiveCharset,
          timeout: timeout,
          statusRetries: analyzeUrl.getRetry(),
          enableCookieJar: shouldEnableCookie,
          retainRawResponseBytes: true,
          cancelToken: cancelToken,
        );
        networkResponse = NetworkStrResponse.fromResponse(
          response,
          encodeBytesAsHex: true,
        );
      } else if ((forceWebView || urlRequiresWebView) &&
          await _ensureWebViewAvailable(logPrefix)) {
        DiagnosticLogger.log(
          DiagnosticLogger.networkRequest,
          '$logPrefix >>> 使用 WebView 发起请求 (${forceWebView ? "全局强制" : "URL规则要求"})...',
        );
        networkResponse = await _fetchWithWebView(
          url: finalUrl,
          headers: requestHeaders,
          enableCookieJar: shouldEnableCookie,
          timeout: timeout,
          logPrefix: logPrefix,
          analyzeUrl: analyzeUrl,
          cancelToken: cancelToken,
        );
      } else {
        // 使用自适应策略：根据域名策略缓存自动选择最佳请求方式
        DiagnosticLogger.log(
          DiagnosticLogger.networkRequest,
          '$logPrefix >>> 使用自适应策略发起请求...',
        );
        networkResponse = await _fetchWithAdaptive(
          url: finalUrl,
          method: analyzeUrl.getMethod(),
          headers: requestHeaders,
          body: analyzeUrl.getRequestBody(),
          requestCharset: effectiveCharset,
          responseCharset: effectiveCharset,
          timeout: timeout,
          statusRetries: analyzeUrl.getRetry(),
          cancelToken: cancelToken,
          logPrefix: logPrefix,
          webViewDelayTime: Duration(
            milliseconds: analyzeUrl.getWebViewDelayTime(),
          ),
        );
      }

      final requestDuration = DateTime.now().difference(requestStartTime);
      DiagnosticLogger.log(
        DiagnosticLogger.networkRequest,
        '$logPrefix 请求完成，耗时: ${requestDuration.inMilliseconds}ms, 状态: ${networkResponse.isSuccess ? "成功" : "失败"}',
      );
      developer.log(
        '$logPrefix 响应状态: ${networkResponse.isSuccess ? "成功" : "失败"}',
        name: 'BookSourceFetchService',
      );
      developer.log(
        '$logPrefix 响应大小: ${networkResponse.body?.length ?? 0} 字节',
        name: 'BookSourceFetchService',
      );

      // [对齐 legado Android: WebBook.kt:71-75]
      // 执行 loginCheckJs：每次请求后无条件执行，允许 JS 修改响应内容
      // 用途包括：解密响应、重组数据、登录状态检测等
      if (source.loginCheckJs != null &&
          source.loginCheckJs!.isNotEmpty &&
          networkResponse.isSuccess &&
          networkResponse.body != null) {
        developer.log(
          '$logPrefix 执行 loginCheckJs...',
          name: 'BookSourceFetchService',
        );
        try {
          final processedResponse = await _antiBotHandler.executeLoginCheckJs(
            source: source,
            response: networkResponse,
            requestUrl: finalUrl,
          );
          // executeLoginCheckJs 始终返回响应，若内容有变化则更新
          if (processedResponse.body != networkResponse.body) {
            networkResponse = processedResponse;
            developer.log(
              '$logPrefix loginCheckJs 执行成功，响应已更新',
              name: 'BookSourceFetchService',
            );
          }
        } on NeedsLoginException {
          rethrow;
        } catch (e) {
          developer.log(
            '$logPrefix loginCheckJs 执行失败: $e',
            name: 'BookSourceFetchService',
            level: 900, // Warning
          );
          rethrow;
        }
      }

      // 返回最终响应
      DiagnosticLogger.logPhase(
        DiagnosticLogger.networkRequest,
        '$logPrefix 统一抓取完成',
        details: {
          '状态': networkResponse.isSuccess ? '成功' : '失败',
          '响应大小': '${networkResponse.body?.length ?? 0}字节',
        },
      );

      // 如果有 variableStore 更新，创建新的响应对象包含更新
      if (updatedVariableStore != null) {
        return NetworkStrResponse(
          raw: networkResponse.raw,
          body: networkResponse.body,
          errorMessage: networkResponse.errorMessage,
          antiBotError: networkResponse.antiBotError,
          updatedVariableStore: updatedVariableStore,
        );
      }

      return networkResponse;
    } catch (e, stackTrace) {
      if (cancelToken?.isCancelled == true ||
          (e is DioException && e.type == DioExceptionType.cancel)) {
        rethrow;
      }
      DiagnosticLogger.logError(
        DiagnosticLogger.networkRequest,
        '$logPrefix 抓取失败',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// 使用 WebView 发送请求
  ///
  /// 超时策略说明:
  /// - [timeout] 参数代表WebView页面加载的超时时间
  /// - CancelToken 会停止当前页面加载或销毁 Headless WebView
  /// - 超时后停止页面加载并清理 WebView 资源
  /// - 信号量等待使用独立的短超时(5秒),避免占用请求超时预算
  /// - 超时层次: 信号量等待(5s) → WebView加载(30s) → WebViewService(30s,清理资源)
  Future<NetworkStrResponse> _fetchWithWebView({
    required String url,
    Map<String, String>? headers,
    required bool enableCookieJar,
    required Duration timeout,
    required String logPrefix,
    AnalyzeUrl? analyzeUrl,
    CancelToken? cancelToken,
  }) async {
    // 提取域名用于限流
    final domain = _extractDomain(url);

    developer.log(
      '$logPrefix 对域名 $domain 应用并发限流（WebView模式）',
      name: 'BookSourceFetchService',
    );

    // 信号量等待超时：使用较短的独立超时，避免占用WebView请求预算
    const semaphoreTimeout = Duration(seconds: 5);

    // 使用限流器包裹 WebView 请求
    return await _rateLimiter.withLimit(
      domain,
      () async {
        // 懒初始化 WebView，避免仅依赖启动阶段预初始化
        if (!await _ensureWebViewAvailable(logPrefix)) {
          developer.log(
            '$logPrefix WebView 运行时不可用，返回错误响应',
            name: 'BookSourceFetchService',
            level: 900,
          );

          // 返回标记响应，而非抛出异常
          return NetworkStrResponse.error(url, 'WebView 运行时不可用');
        }

        // 从 AnalyzeUrl 中提取 webViewDelayTime
        final delayTimeMs = analyzeUrl?.getWebViewDelayTime() ?? 0;
        final delayTime = delayTimeMs > 0
            ? Duration(milliseconds: delayTimeMs)
            : Duration.zero;

        if (delayTime > Duration.zero) {
          developer.log(
            '$logPrefix 使用 webViewDelayTime: ${delayTime.inMilliseconds}ms',
            name: 'BookSourceFetchService',
          );
        }

        // 使用 WebViewFactory 获取页面
        final htmlContent = await WebViewFactory.instance.getSource(
          url: url,
          headers: headers?.isNotEmpty == true ? headers : null,
          timeout: timeout,
          delayTime: delayTime,
          cancelToken: cancelToken,
        );

        if (htmlContent == null || htmlContent.isEmpty) {
          throw Exception('WebView返回空内容');
        }

        // 同步 WebView 提取的 Cookies 到 HTTP 客户端
        if (enableCookieJar) {
          final extractedCookies = WebViewFactory.instance.lastExtractedCookies;
          if (extractedCookies != null && extractedCookies.isNotEmpty) {
            try {
              await _httpClient.saveCookiesFromWebView(url, extractedCookies);
              developer.log(
                '$logPrefix ✓ 已同步WebView的Cookies到HTTP客户端',
                name: 'BookSourceFetchService',
              );
            } catch (e) {
              developer.log(
                '$logPrefix Cookie同步失败（忽略）: $e',
                name: 'BookSourceFetchService',
                level: 900, // Warning
              );
            }
          }
        }

        // 将 HTML 内容包装为 NetworkStrResponse 格式
        // 注意：WebView 获取不到真实 HTTP 状态码，这里根据内容做一次“错误页”识别，
        // 避免 403/404 等拦截页被误判为成功而导致解析空结果。
        final mockRequest = RequestOptions(path: url);

        final errorPage = _detectWebViewErrorPage(htmlContent);
        if (errorPage != null) {
          DiagnosticLogger.log(
            DiagnosticLogger.networkRequest,
            '$logPrefix WebView 返回疑似错误页: ${errorPage.message}',
          );

          final errorResponse = Response(
            requestOptions: mockRequest,
            statusCode: errorPage.statusCode,
            statusMessage: errorPage.statusCode == 403
                ? 'Forbidden'
                : (errorPage.statusCode == 404 ? 'Not Found' : 'Error'),
            data: htmlContent,
          );

          final baseFromResponse = NetworkStrResponse.fromResponse(
            errorResponse,
          );
          // WebView 获取的响应，标记 usedWebView: true
          final base = NetworkStrResponse(
            raw: baseFromResponse.raw,
            body: baseFromResponse.body,
            errorMessage: baseFromResponse.errorMessage,
            antiBotError: baseFromResponse.antiBotError,
            usedWebView: true,
          );
          if (errorPage.isAntiBot) {
            return NetworkStrResponse.withAntiBotError(
              base: base,
              antiBotError: errorPage.message,
            );
          }
          return NetworkStrResponse(
            raw: base.raw,
            body: base.body,
            errorMessage: errorPage.message,
            antiBotError: base.antiBotError,
            usedWebView: true,
          );
        }

        final mockResponse = Response(
          requestOptions: mockRequest,
          statusCode: 200,
          statusMessage: 'OK',
          data: htmlContent,
        );

        final response = NetworkStrResponse(
          raw: mockResponse,
          body: htmlContent,
          usedWebView: true,
        );

        // WebView 结果也做一次反爬检测：若仍是验证/拦截页，标记为语义失败，避免误判为成功。
        final antiBotDetection = _antiBotHandler.detectOnly(response);
        if (antiBotDetection != AntiBotDetectionResult.normalPage) {
          final message = antiBotDetection == AntiBotDetectionResult.jsRequired
              ? 'WebView 返回疑似需要 JavaScript 渲染的占位页面($antiBotDetection)，可尝试增加书源 webViewDelayTime 或检查站点是否限制抓取'
              : 'WebView 返回防爬/验证页面($antiBotDetection)，请在浏览器中完成验证后重试';
          return NetworkStrResponse.withAntiBotError(
            base: response,
            antiBotError: message,
          );
        }

        return response;
      },
      timeout: semaphoreTimeout,
      cancelToken: cancelToken,
    );
  }

  /// 清除规则分析器变量（避免跨请求污染）
  void clearVariables() {
    _ruleAnalyzer.clearVariables();
  }

  /// 从 URL 中提取域名
  ///
  /// 用于并发限流的域名识别
  String _extractDomain(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.host.isNotEmpty ? uri.host : url;
    } catch (e) {
      // 如果 URL 解析失败，返回原始 URL 作为域名
      developer.log(
        '[FETCH] 域名提取失败，使用完整 URL: $e',
        name: 'BookSourceFetchService',
        level: 900,
      );
      return url;
    }
  }

  /// 识别 WebView 返回的"错误页"
  ///
  /// WebView 无法稳定拿到真实 HTTP 状态码，因此需要通过内容信号识别：
  /// - 403 禁止访问/需要验证
  /// - 404 页面不存在
  ///
  /// 仅对“短内容”做识别，避免误伤正常页面。
  _WebViewErrorPage? _detectWebViewErrorPage(String html) {
    final text = html.trim();
    if (text.isEmpty) return const _WebViewErrorPage.empty();

    // 错误页通常很短，正常列表页往往更长
    final shouldCheck = text.length <= 6000;
    if (!shouldCheck) return null;

    final lower = text.toLowerCase();

    // 403
    final looks403 =
        lower.contains('403 forbidden') ||
        lower.contains('<title>403') ||
        lower.contains('<h1>403') ||
        lower.contains('access denied') ||
        lower.contains('禁止访问') ||
        lower.contains('拒绝访问');
    if (looks403) {
      return const _WebViewErrorPage(
        statusCode: 403,
        message: 'WebView 返回 403 禁止访问，可能被站点反爬拦截/需要验证',
        isAntiBot: true,
      );
    }

    // 404
    final looks404 =
        lower.contains('404 not found') ||
        lower.contains('<title>404') ||
        lower.contains('<h1>404') ||
        lower.contains('页面不存在') ||
        lower.contains('找不到页面');
    if (looks404) {
      return const _WebViewErrorPage(
        statusCode: 404,
        message: 'WebView 返回 404 页面不存在，可能是规则失效或链接错误',
        isAntiBot: false,
      );
    }

    return null;
  }

  /// 使用自适应策略请求页面
  ///
  /// [P1-2] 多阶段自适应请求：根据域名策略缓存自动选择最佳请求方式
  ///
  /// 请求阶段：
  /// 1. 直接 HTTP 请求（最快）
  /// 2. 增强 HTTP（完整反爬虫头 + 延迟）
  /// 3. Headless WebView（处理 JS 渲染）
  /// 4. WebView + Cookie 注入（处理登录态/挑战态）
  ///
  /// [url] 请求 URL
  /// [method] HTTP 方法
  /// [headers] 请求头
  /// [body] 请求体
  /// [timeout] 超时时间
  /// [cancelToken] 取消令牌
  /// [logPrefix] 日志前缀
  ///
  /// 返回 [NetworkStrResponse]
  Future<NetworkStrResponse> _fetchWithAdaptive({
    required String url,
    String method = 'GET',
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    required Duration timeout,
    int statusRetries = 0,
    CancelToken? cancelToken,
    required String logPrefix,
    Duration webViewDelayTime = Duration.zero,
  }) async {
    // 提取域名用于限流
    final domain = _extractDomain(url);

    developer.log(
      '$logPrefix 使用自适应策略请求: $domain',
      name: 'BookSourceFetchService',
    );

    // 使用限流器包裹请求
    return await _rateLimiter.withLimit(
      domain,
      () async {
        try {
          final result = await _adaptiveFetcher.fetch(
            url: url,
            method: method,
            headers: headers,
            body: body,
            requestCharset: requestCharset,
            responseCharset: responseCharset,
            timeout: timeout,
            statusRetries: statusRetries,
            cancelToken: cancelToken,
            webViewDelayTime: webViewDelayTime,
          );

          DiagnosticLogger.log(
            DiagnosticLogger.networkRequest,
            '$logPrefix 自适应请求完成: ${result.usedStrategy.name}, '
            '尝试次数=${result.attempts}, 耗时=${result.elapsedMs}ms',
          );

          return result.response;
        } on WebViewUnavailableException catch (e) {
          if (cancelToken?.isCancelled == true) rethrow;
          DiagnosticLogger.logWarning(
            DiagnosticLogger.networkRequest,
            '$logPrefix WebView 不可用，降级为语义失败: ${e.message}',
          );

          final baseResponse = NetworkStrResponse.error(url, e.message);
          if (e.antiBotDetection != null && e.antiBotDetection!.isNotEmpty) {
            return NetworkStrResponse.withAntiBotError(
              base: baseResponse,
              antiBotError: '检测到反爬验证(${e.antiBotDetection})，但当前环境 WebView 不可用',
            );
          }
          return baseResponse;
        } catch (e) {
          if (cancelToken?.isCancelled == true ||
              (e is DioException && e.type == DioExceptionType.cancel)) {
            rethrow;
          }
          DiagnosticLogger.logError(
            DiagnosticLogger.networkRequest,
            '$logPrefix 自适应请求失败',
            error: e,
          );
          return NetworkStrResponse.error(url, '自适应请求失败: $e');
        }
      },
      timeout: timeout,
      cancelToken: cancelToken,
    );
  }

  /// 获取指定 URL 的域名策略
  ///
  /// 用于调试和外部查询当前域名的最佳请求策略
  DomainStrategyType getStrategyForUrl(String url) {
    return DomainStrategyCache.instance.getStrategy(url);
  }

  /// 重置指定 URL 的域名策略
  ///
  /// 用于用户手动清除某个域名的策略缓存
  void resetStrategyForUrl(String url) {
    DomainStrategyCache.instance.resetStrategy(url);
  }

  /// 获取域名策略缓存统计
  Map<String, dynamic> getStrategyStats() {
    return DomainStrategyCache.instance.getStats();
  }

  String? _resolveFetchCharset({
    required BookSource source,
    required AnalyzeUrl analyzeUrl,
    required bool isExplore,
    required String logPrefix,
  }) {
    final explicitCharset = analyzeUrl.getCharset()?.trim();
    if (explicitCharset != null && explicitCharset.isNotEmpty) {
      return explicitCharset;
    }

    if (!isExplore) {
      return null;
    }

    final fallbackCharset = UrlOptionParser.extractCharset(
      source.searchUrl ?? '',
    )?.trim();

    if (fallbackCharset != null && fallbackCharset.isNotEmpty) {
      developer.log(
        '$logPrefix 发现页未声明 charset，回退复用 searchUrl charset: $fallbackCharset',
        name: 'BookSourceFetchService',
      );
      return fallbackCharset;
    }

    return null;
  }

  NetworkStrResponse _buildDataUrlResponse(
    String dataUrl, {
    required bool encodeBytesAsHex,
  }) {
    Uint8List bytes;
    try {
      bytes = UriData.parse(dataUrl).contentAsBytes();
    } catch (_) {
      final commaIndex = dataUrl.indexOf(',');
      if (commaIndex < 0) {
        bytes = Uint8List(0);
      } else {
        final metadata = dataUrl.substring(0, commaIndex);
        final payload = dataUrl.substring(commaIndex + 1);
        bytes = metadata.contains(';base64')
            ? Uint8List.fromList(base64Decode(payload))
            : Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
      }
    }

    return NetworkStrResponse.fromResponse(
      Response<Uint8List>(
        requestOptions: RequestOptions(path: dataUrl),
        statusCode: 200,
        statusMessage: 'OK',
        data: bytes,
      ),
      encodeBytesAsHex: encodeBytesAsHex,
    );
  }

  /// 确保 WebView 运行时可用
  ///
  /// 优先使用已初始化实例；未初始化时尝试懒初始化。
  /// 初始化失败时返回 false，由调用方决定是否降级。
  Future<bool> _ensureWebViewAvailable(String logPrefix) async {
    if (WebViewFactory.isInitialized) {
      return true;
    }
    try {
      await WebViewFactory.initialize();
      return true;
    } catch (e) {
      developer.log(
        '$logPrefix WebView 初始化失败（将降级）: $e',
        name: 'BookSourceFetchService',
        level: 900,
      );
      return false;
    }
  }
}

class _WebViewErrorPage {
  final int statusCode;
  final String message;
  final bool isAntiBot;

  const _WebViewErrorPage({
    required this.statusCode,
    required this.message,
    required this.isAntiBot,
  });

  const _WebViewErrorPage.empty()
    : statusCode = 0,
      message = 'WebView 返回空内容',
      isAntiBot = false;
}
