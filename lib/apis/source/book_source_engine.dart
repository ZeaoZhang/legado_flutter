import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/source/book_source_antibot_handler.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/chapter_body_issue.dart';
import 'package:legado_ios/services/web/webview_factory.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';
import 'package:legado_ios/utils/chapter_text_formatter.dart';
import 'package:legado_ios/utils/html_formatter.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/utils/anti_bot_login_helper.dart';
import 'package:meta/meta.dart';

/// WebView 页面加载超时时间
/// 注意：SPA 页面（如猫耳听书）需要较长时间等待 JavaScript 渲染完成
const kWebViewPageLoadTimeout = Duration(seconds: 60);

/// WebView JavaScript 执行超时时间
const kWebViewJsExecuteTimeout = Duration(seconds: 10);

/// API 业务层错误信息
///
/// 用于封装 JSON API 返回的业务错误（如 `{code: 4005, msg: "认证失败"}`）
class _ApiBusinessError {
  /// 业务错误码
  final int code;

  /// 错误消息
  final String message;

  const _ApiBusinessError({required this.code, required this.message});

  @override
  String toString() => '$message (code=$code)';
}

/// 目录 preUpdateJs 执行结果
class _TocPreUpdateExecutionResult {
  /// preUpdateJs 执行后的书籍对象（可能已更新 bookUrl/tocUrl）
  final Book effectiveBook;

  /// 是否需要在拿到目录响应后再次执行 preUpdateJs（用于处理依赖 result/src 的规则）
  final bool shouldRunResponsePreUpdate;

  const _TocPreUpdateExecutionResult({
    required this.effectiveBook,
    this.shouldRunResponsePreUpdate = false,
  });
}

enum _TocAnchor { current, onlyChild }

/// 书源搜索引擎
class BookSourceEngine {
  // WebView cannot inherit a per-source proxy. Explicit routing takes
  // precedence over the app preference, and binary responses always use HTTP.
  Future<bool> _useWebView(
    BookSource source,
    AnalyzeUrl url,
    Map<String, String> headers,
  ) async {
    if (url.hasResponseType() || _isDataUrl(url.getUrl())) return false;
    if (source.useProxy) {
      if (url.useWebView()) {
        throw BookSourcePlatformException(
          message: '此书源规则要求使用 WebView，无法同时使用书源代理',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          missingCapability: 'WebView proxy',
        );
      }
      return false;
    }
    final network = await SettingsService.currentNetwork();
    if (!url.useWebView() &&
        (!network.forceWebView ||
            url.getMethod() != 'GET' ||
            !await _ensureWebViewRuntimeAvailable())) {
      return false;
    }
    if (!headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] = network.effectiveUserAgent;
    }
    return true;
  }

  Future<Response<dynamic>> _readHttpPage(
    BookSource source,
    AnalyzeUrl rule,
    String url,
    Map<String, String> headers, {
    CancelToken? cancelToken,
  }) => _fetchService.observe(
    source,
    url,
    () => _httpClient.request(
      url: url,
      method: rule.getMethod(),
      data: rule.getRequestBody(),
      headers: headers.isEmpty ? null : headers,
      requestCharset: rule.getCharset(),
      responseCharset: rule.getCharset(),
      enableCookieJar: source.enabledCookieJar,
      enableProxy: source.useProxy,
      retainRawResponseBytes: rule.hasResponseType(),
      statusRetries: rule.getRetry(),
      cancelToken: cancelToken,
    ),
    cancelToken: cancelToken,
  );

  Future<String?> _readWebPage(
    BookSource source,
    AnalyzeUrl rule,
    String url,
    Map<String, String> headers, {
    String? chapterContentRule,
    CancelToken? cancelToken,
  }) => _fetchService.observe(
    source,
    url,
    () => WebViewFactory.instance.getSource(
      url: url,
      headers: headers.isEmpty ? null : headers,
      timeout: kWebViewPageLoadTimeout,
      delayTime: Duration(milliseconds: rule.getWebViewDelayTime()),
      chapterContentRule: chapterContentRule,
      cancelToken: cancelToken,
    ),
    webView: true,
    cancelToken: cancelToken,
  );

  final HttpClient _httpClient;
  final RuleAnalyzer _ruleAnalyzer;
  final EnhancedBookSourceFetchService _fetchService;
  final BookSourceAntiBotHandler _antiBotHandler;

  /// 最后一次搜索/操作中更新的 variableStore
  /// 如果 JS 中调用了 source.setVariable()，这里会包含更新后的值
  /// 调用方应在操作完成后检查并保存
  String? lastUpdatedVariableStore;

  BookSourceEngine({
    HttpClient? httpClient,
    RuleAnalyzer? ruleAnalyzer,
    EnhancedBookSourceFetchService? fetchService,
    BookSourceAntiBotHandler? antiBotHandler,
  }) : _httpClient = httpClient ?? HttpClient(),
       _ruleAnalyzer = ruleAnalyzer ?? RuleAnalyzer(),
       _fetchService = fetchService ?? EnhancedBookSourceFetchService.instance,
       _antiBotHandler = antiBotHandler ?? BookSourceAntiBotHandler.instance {
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '[BookSourceEngine] RuleAnalyzer实例: ${_ruleAnalyzer.hashCode} (${ruleAnalyzer != null ? "注入" : "新建"})',
    );
  }

  Future<T> withRequestContext<T>(
    BookSourceRequestContext? requestContext,
    Future<T> Function() operation,
  ) async {
    if (requestContext == null) return operation();

    final initialVariables = Map<String, dynamic>.from(
      requestContext.variableStoreSnapshot,
    );
    final ruleContext = requestContext.ruleContext;
    ruleContext.setVariables(<String, String>{
      for (final entry in initialVariables.entries)
        entry.key: entry.value?.toString() ?? '',
    });

    try {
      return await _ruleAnalyzer.withCancelToken(
        requestContext.cancelToken,
        () => _ruleAnalyzer.withRuleContext(ruleContext, operation),
      );
    } finally {
      for (final entry in ruleContext.variables.entries) {
        if (initialVariables[entry.key]?.toString() != entry.value) {
          requestContext.setStoreVariable(entry.key, entry.value);
        }
      }
    }
  }

  /// 在指定书源中搜索书籍
  ///
  /// [maxResults] 每个书源最大返回书籍数量，0 表示不限制
  /// [requestContext] 请求上下文，用于变量隔离（推荐）
  Future<List<SearchBook>> searchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
    CancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 30),
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    // 使用 requestContext 的 cancelToken（如果提供）
    final effectiveCancelToken = requestContext?.cancelToken ?? cancelToken;

    // 清除上一次搜索的变量，避免跨搜索污染
    // 如果使用 requestContext，则通过 ruleContext 隔离，无需清除全局变量
    if (requestContext == null) {
      _ruleAnalyzer.clearVariables();
    }

    try {
      if (source.searchUrl == null || source.searchUrl!.isEmpty) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          '书源没有配置搜索地址',
        );
        throw BookSourceConfigException(
          message: '书源没有配置搜索地址',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          fieldName: 'searchUrl',
        );
      }

      final rawSearchUrl = source.searchUrl!.trim();
      if (_isDisabledPlaceholderUrl(rawSearchUrl)) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '搜索地址是占位值，静默跳过: $rawSearchUrl',
        );
        return <SearchBook>[];
      }

      var sourceBaseUrl = source.bookSourceUrl;
      final fragmentIndex = sourceBaseUrl.indexOf('#');
      if (fragmentIndex >= 0) {
        sourceBaseUrl = sourceBaseUrl.substring(0, fragmentIndex);
      }
      final networkResponse = await _fetchService.fetchPageWithFullEnhancement(
        source: source,
        originalUrl: source.searchUrl!,
        baseUrl: sourceBaseUrl,
        variables: {'key': keyword, 'page': page},
        isExplore: false,
        enableCookieJar: source.enabledCookieJar,
        timeout: timeout,
        cancelToken: effectiveCancelToken,
        requestContext: requestContext,
      );

      // 重定向检测（对齐 Android WebBook.checkRedirect）
      final redirects = networkResponse.redirectUrls;
      if (redirects.isNotEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '[重定向] ${source.bookSourceName}: ${redirects.join(' -> ')}',
        );
        if (redirects.length > 3) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '[重定向] 过长重定向链 (${redirects.length}跳): ${source.bookSourceName}',
          );
        }
      }

      if (!networkResponse.isSuccess) {
        final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
          source: source,
          operation: '搜索失败',
          antiBotError: networkResponse.antiBotError,
          fallbackError: networkResponse.error,
          requestUrl: networkResponse.url,
          responseUrl: networkResponse.url,
        );
        if (needsLogin != null) {
          throw needsLogin;
        }

        // 区分错误类型以提供更精确的诊断信息
        final errorType = _determineSearchErrorType(networkResponse);

        // 根据错误类型提供更友好的错误消息
        final errorMessage = _formatSearchError(networkResponse, errorType);
        throw BookSourceNetworkException(
          message: errorMessage,
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: networkResponse.statusCode,
          requestUrl: networkResponse.url,
        );
      }

      // 空响应体视作搜索失败
      if (networkResponse.body == null ||
          networkResponse.body!.trim().isEmpty) {
        throw BookSourceNetworkException(
          message: '搜索响应为空',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: networkResponse.statusCode,
          requestUrl: networkResponse.url,
        );
      }

      // 解析搜索结果

      final results = await _parseSearchResults(
        source,
        networkResponse,
        keyword,
        maxResults: maxResults,
        requestContext: requestContext,
      );

      // 保存 variableStore 更新（如果有）
      // 优先写入 requestContext（并发安全），其次写入全局字段（兼容旧代码）
      final updatedVarStore = networkResponse.updatedVariableStore;
      if (updatedVarStore != null) {
        if (requestContext != null) {
          try {
            final decoded = jsonDecode(updatedVarStore);
            if (decoded is Map<String, dynamic>) {
              for (final entry in decoded.entries) {
                requestContext.setStoreVariable(entry.key, entry.value);
              }
            }
          } catch (e) {
            // JSON 解析失败，忽略
          }
        } else {
          lastUpdatedVariableStore = updatedVarStore;
        }
      }

      return results;
    } catch (e) {
      rethrow;
    }
  }

  /// 在指定书源中发现/探索书籍
  ///
  /// [requestContext] 请求上下文，用于变量隔离（推荐）
  Future<List<SearchBook>> exploreBooks(
    BookSource source,
    String? exploreUrl, {
    int page = 1,
    CancelToken? cancelToken,
    BookSourceRequestContext? requestContext,
  }) async {
    final startTime = DateTime.now();

    // 使用 requestContext 的 cancelToken（如果提供）
    final effectiveCancelToken = requestContext?.cancelToken ?? cancelToken;

    // ❌ 不要在这里清除变量！
    // Explore 阶段会存储变量（如 @put:{bid:$.comic_id}），这些变量需要在 GetBookInfo 阶段使用。
    // 如果在这里清除，会导致 Explore → GetBookInfo 的变量传递断裂。
    // 只在新的 Explore/Search 开始时清除变量即可。
    // _ruleAnalyzer.clearVariables();

    DiagnosticLogger.logPhase(
      DiagnosticLogger.bookSourceEngine,
      '发现开始',
      details: {
        '书源': source.bookSourceName,
        '页码': page,
        '时间戳': startTime.toIso8601String(),
      },
    );

    try {
      if (exploreUrl == null || exploreUrl.isEmpty) {
        DiagnosticLogger.logError(DiagnosticLogger.bookSourceEngine, '发现URL为空');
        throw BookSourceConfigException(
          message: '发现URL为空',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          fieldName: 'exploreUrl',
        );
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '发现URL规则: ${DiagnosticLogger.truncate(exploreUrl)}',
      );

      // 解析exploreUrl，支持三种格式
      String actualExploreUrl;

      if (exploreUrl.startsWith('[')) {
        // JSON数组格式: [{"title":"玄幻","url":"http://..."},...]
        // 支持非标准JSON（单引号、无引号键名等）
        final categories = LenientJsonDecoder.decodeList(exploreUrl);
        if (categories == null || categories.isEmpty) {
          throw BookSourceConfigException(
            message: 'JSON格式发现URL解析失败',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            fieldName: 'exploreUrl',
          );
        }
        final firstCategory = categories[0];
        if (firstCategory is! Map || firstCategory['url'] == null) {
          throw BookSourceConfigException(
            message: 'JSON格式发现URL无效',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            fieldName: 'exploreUrl',
          );
        }
        actualExploreUrl = firstCategory['url'].toString();
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '解析JSON格式 - 分类: ${firstCategory['title'] ?? "未知"}',
        );
      } else if (exploreUrl.contains('::')) {
        // 多分类格式: "玄幻::http://...\n都市::http://..."
        final parts = exploreUrl
            .split('\n')
            .where((p) => p.contains('::'))
            .toList();
        if (parts.isEmpty) {
          throw BookSourceConfigException(
            message: '多分类格式发现URL无效',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            fieldName: 'exploreUrl',
          );
        }
        final categoryParts = parts[0].split('::');
        if (categoryParts.length < 2) {
          throw BookSourceConfigException(
            message: '多分类格式发现URL无效',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            fieldName: 'exploreUrl',
          );
        }
        actualExploreUrl = categoryParts[1];
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '解析多分类格式 - 分类: ${categoryParts[0]}',
        );
      } else {
        // 单一URL格式
        actualExploreUrl = exploreUrl;
        DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '使用单一URL格式');
      }

      // 获取书源的基础URL（移除fragment部分）
      var sourceBaseUrl = source.bookSourceUrl;
      final fragmentIndex = sourceBaseUrl.indexOf('#');
      if (fragmentIndex >= 0) {
        sourceBaseUrl = sourceBaseUrl.substring(0, fragmentIndex);
      }
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '基础URL: $sourceBaseUrl',
      );

      // 检测是否为JavaScript自请求模式
      // 特征：ruleExplore.bookList 以 <js> 开头，且包含 java.ajax 调用
      // 这种模式下，JavaScript代码会自己发起HTTP请求，系统不应该预先请求exploreUrl
      final bookListRule = source.ruleExplore?.bookList ?? '';
      final isJsSelfRequestMode = _isJsSelfRequestMode(bookListRule);

      if (isJsSelfRequestMode) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '检测到JavaScript自请求模式，跳过HTTP请求',
        );

        // 处理页码变量替换
        String processedUrl = actualExploreUrl;
        processedUrl = processedUrl.replaceAll('{{page}}', page.toString());
        processedUrl = processedUrl.replaceAll('{page}', page.toString());

        // 直接执行JavaScript规则，将exploreUrl作为baseUrl传递
        // JavaScript代码会从baseUrl中提取参数并自行发起请求
        final results = await _parseExploreResultsWithJsSelfRequest(
          source,
          processedUrl,
          sourceBaseUrl,
        );

        final totalDuration = DateTime.now().difference(startTime);
        DiagnosticLogger.logPhase(
          DiagnosticLogger.bookSourceEngine,
          '发现成功（JS自请求模式）',
          details: {
            '找到结果': '${results.length} 本',
            '总耗时': '${totalDuration.inMilliseconds}ms',
          },
        );

        return results;
      }

      // 使用AnalyzeUrl处理发现URL
      DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '开始解析发现URL...');
      final analyzeUrl = AnalyzeUrl(
        originalUrl: actualExploreUrl,
        baseUrl: sourceBaseUrl,
        variables: {'page': page},
        ruleAnalyzer: _ruleAnalyzer,
        bookSource: source, // 传入书源，支持 source.getKey() 等 JS 调用
        requestContext: requestContext,
      );

      // 初始化AnalyzeUrl以处理URL（异步）
      await analyzeUrl.init();

      final finalExploreUrl = analyzeUrl.getUrl();
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '最终发现URL: ${DiagnosticLogger.truncate(finalExploreUrl)}',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '请求方法: ${analyzeUrl.getMethod()}',
      );
      if (analyzeUrl.getBody() != null) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '请求体: ${DiagnosticLogger.truncate(analyzeUrl.getBody()!)}',
        );
      }

      // 解析头部信息（支持 @js: 动态头部）
      final headers = await _resolveHeaders(
        source,
        requestUrl: analyzeUrl.getUrl(),
        context: {'page': page},
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '书源头部: ${headers?.keys.join(", ") ?? "无"}',
      );

      // 合并来自URL选项的头部
      final requestHeaders = <String, String>{};
      if (headers != null) {
        requestHeaders.addAll(headers);
      }
      if (analyzeUrl.getHeaders() != null) {
        requestHeaders.addAll(analyzeUrl.getHeaders()!);
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'URL选项头部: ${analyzeUrl.getHeaders()!.keys.join(", ")}',
        );
      }
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '请求头摘要: ${_formatHeadersForLog(requestHeaders)}',
      );

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        'Cookie管理: ${source.enabledCookieJar ? "启用" : "禁用"}',
      );

      // 可选预热：若启用 CookieJar，先访问主页以获取初始 Cookie
      if (source.enabledCookieJar) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '预热: 访问主页获取Cookie...',
        );
        try {
          // 从sourceBaseUrl中提取域名根路径用于预热
          final uri = Uri.parse(sourceBaseUrl);
          final rootUrl = '${uri.scheme}://${uri.host}';

          await _httpClient.request(
            enableProxy: source.useProxy,
            url: rootUrl,
            method: 'GET',
            headers: headers,
            enableCookieJar: true,
          );
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '预热成功 ($rootUrl)',
          );
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            '预热失败(忽略): $e',
          );
        }
      }

      // 发送发现请求（支持HTTP或WebView）
      final useWebView = await _useWebView(source, analyzeUrl, requestHeaders);
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '📡 发送请求: ${useWebView ? "WebView模式" : "HTTP模式"} | URL: ${analyzeUrl.getUrl().length > 80 ? "${analyzeUrl.getUrl().substring(0, 80)}..." : analyzeUrl.getUrl()}',
      );
      if (useWebView) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '根据书源规则或网络设置使用 WebView',
        );
      }
      final requestStartTime = DateTime.now();

      // 使用 late 而非 final，因为可能需要在 WAF 检测后重新赋值
      late NetworkStrResponse networkResponse;

      if (useWebView) {
        // 检查 WebView 平台是否可用
        if (!await _ensureWebViewRuntimeAvailable()) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'WebView 平台不可用（可能在测试环境中），跳过此书源',
          );
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '书源 ${source.bookSourceName} 需要 JavaScript 渲染，但当前环境不支持',
          );
          return []; // 返回空列表，表示无发现结果
        }

        // 使用 HeadlessWebView 获取页面
        try {
          final htmlContent = await _readWebPage(
            source,
            analyzeUrl,
            finalExploreUrl,
            requestHeaders,
            cancelToken: effectiveCancelToken,
          );

          // 如果有 webJs，执行 JavaScript（失败忽略，不影响主流程）
          final webJs = analyzeUrl.getWebJs();
          if (webJs != null && webJs.isNotEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '执行 webJs: ${webJs.length}字符',
            );
            try {
              final jsResult = await WebViewFactory.instance.evaluateJavaScript(
                url: finalExploreUrl,
                js: webJs,
                headers: requestHeaders.isNotEmpty ? requestHeaders : null,
                timeout: kWebViewJsExecuteTimeout,
              );
              final jsResultStr = jsResult?.toString();
              final preview = jsResultStr == null
                  ? 'null'
                  : jsResultStr.substring(
                      0,
                      jsResultStr.length > 100 ? 100 : jsResultStr.length,
                    );
              DiagnosticLogger.log(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行成功，返回: $preview',
              );
            } catch (e) {
              DiagnosticLogger.logError(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行失败（忽略）',
                error: e,
              );
            }
          }

          if (htmlContent == null || htmlContent.isEmpty) {
            throw BookSourceNetworkException(
              message: 'WebView返回空内容',
              bookSourceName: source.bookSourceName,
              bookSourceUrl: source.bookSourceUrl,
            );
          }

          // 同步WebView提取的Cookies到HTTP客户端（仅当启用Cookie管理时）
          if (source.enabledCookieJar) {
            final extractedCookies =
                WebViewFactory.instance.lastExtractedCookies;
            if (extractedCookies != null && extractedCookies.isNotEmpty) {
              try {
                await _httpClient.saveCookiesFromWebView(
                  finalExploreUrl,
                  extractedCookies,
                );
                DiagnosticLogger.log(
                  DiagnosticLogger.bookSourceEngine,
                  '✓ 已同步WebView的Cookies到HTTP客户端',
                );
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'Cookie同步失败（忽略）: $e',
                  error: e,
                );
              }
            }
          }

          // 将HTML内容包装为NetworkStrResponse格式
          final mockRequest = RequestOptions(path: finalExploreUrl);
          final mockResponse = Response(
            requestOptions: mockRequest,
            statusCode: 200,
            statusMessage: 'OK',
            data: htmlContent,
          );
          networkResponse = NetworkStrResponse.fromResponse(mockResponse);

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取完成，耗时: ${requestDuration.inMilliseconds}ms',
          );
        } catch (e) {
          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.logError(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取失败（耗时${requestDuration.inMilliseconds}ms）: $e',
            error: e,
          );
          rethrow;
        }
      } else {
        // 使用传统HTTP请求
        final response = await _readHttpPage(
          source,
          analyzeUrl,
          finalExploreUrl,
          requestHeaders,
          cancelToken: effectiveCancelToken,
        );

        final requestDuration = DateTime.now().difference(requestStartTime);
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'HTTP请求完成，耗时: ${requestDuration.inMilliseconds}ms',
        );

        networkResponse = NetworkStrResponse.fromResponse(
          response,
          encodeBytesAsHex: analyzeUrl.hasResponseType(),
        );

        // 检测 WAF 探针页面，自动切换到 WebView 模式重试
        final responseBody = networkResponse.body ?? '';
        if (!source.useProxy && _isWafChallengePage(responseBody)) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '🔄 [FALLBACK] 检测到WAF/Cloudflare探针页面，HTTP请求被拦截，自动切换到WebView模式重试',
          );

          // 检查 WebView 平台是否可用
          if (await _ensureWebViewRuntimeAvailable()) {
            try {
              final htmlContent = await _readWebPage(
                source,
                analyzeUrl,
                finalExploreUrl,
                requestHeaders,
                cancelToken: effectiveCancelToken,
              );

              if (htmlContent != null && htmlContent.isNotEmpty) {
                // 同步 Cookies
                if (source.enabledCookieJar) {
                  final extractedCookies =
                      WebViewFactory.instance.lastExtractedCookies;
                  if (extractedCookies != null && extractedCookies.isNotEmpty) {
                    try {
                      await _httpClient.saveCookiesFromWebView(
                        finalExploreUrl,
                        extractedCookies,
                      );
                      DiagnosticLogger.log(
                        DiagnosticLogger.bookSourceEngine,
                        '✓ 已同步WebView的Cookies到HTTP客户端',
                      );
                    } catch (e) {
                      // Cookie 同步失败不影响主流程
                    }
                  }
                }

                // 更新响应
                final mockRequest = RequestOptions(path: finalExploreUrl);
                final mockResponse = Response(
                  requestOptions: mockRequest,
                  statusCode: 200,
                  statusMessage: 'OK',
                  data: htmlContent,
                );
                networkResponse = NetworkStrResponse.fromResponse(mockResponse);

                DiagnosticLogger.log(
                  DiagnosticLogger.bookSourceEngine,
                  '✓ WebView回退成功，内容长度: ${htmlContent.length}',
                );
              }
            } catch (e) {
              DiagnosticLogger.logError(
                DiagnosticLogger.bookSourceEngine,
                'WebView回退失败: $e',
                error: e,
              );
            }
          } else {
            DiagnosticLogger.logWarning(
              DiagnosticLogger.bookSourceEngine,
              'WebView平台不可用，无法绕过WAF',
            );
          }
        }
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '响应成功: ${networkResponse.isSuccess}',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '响应URL: ${networkResponse.url}',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '响应体大小: ${networkResponse.body?.length ?? 0} 字节',
      );

      if (!networkResponse.isSuccess) {
        final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
          source: source,
          operation: '发现失败',
          antiBotError: networkResponse.antiBotError,
          fallbackError: networkResponse.error,
          requestUrl: finalExploreUrl,
          responseUrl: networkResponse.url,
        );
        if (needsLogin != null) {
          throw needsLogin;
        }

        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          '请求失败: ${networkResponse.error}',
        );
        throw BookSourceNetworkException(
          message: '发现请求失败: ${networkResponse.error}',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: networkResponse.statusCode,
          requestUrl: networkResponse.url,
        );
      }

      // 解析发现结果
      DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '开始解析发现结果...');
      final parseStartTime = DateTime.now();

      final results = await _parseExploreResults(source, networkResponse);

      final parseDuration = DateTime.now().difference(parseStartTime);
      final totalDuration = DateTime.now().difference(startTime);

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '解析完成，耗时: ${parseDuration.inMilliseconds}ms',
      );
      DiagnosticLogger.logPhase(
        DiagnosticLogger.bookSourceEngine,
        '发现成功',
        details: {
          '找到结果': '${results.length} 本',
          '总耗时': '${totalDuration.inMilliseconds}ms',
        },
      );

      return results;
    } on NeedsLoginException catch (e) {
      // 捕获"需要登录"异常，记录日志并重新抛出供 UI 层处理
      final duration = DateTime.now().difference(startTime);
      DiagnosticLogger.logPhase(
        DiagnosticLogger.bookSourceEngine,
        '发现失败：需要登录',
        details: {
          '书源': source.bookSourceName,
          '域名': e.domain,
          'Cookie键名': e.cookieKey,
          '登录URL': e.loginUrl ?? '未提供',
          '耗时': '${duration.inMilliseconds}ms',
        },
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '书源需要登录: ${e.message}',
      );
      // 重新抛出，让 UI 层处理
      rethrow;
    } catch (e, stackTrace) {
      final duration = DateTime.now().difference(startTime);
      DiagnosticLogger.logPhase(
        DiagnosticLogger.bookSourceEngine,
        '发现失败',
        details: {
          '书源': source.bookSourceName,
          '错误类型': e.runtimeType.toString(),
          '耗时': '${duration.inMilliseconds}ms',
        },
      );
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '发现失败: $e',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Downloads a binary WebFile using the source request pipeline.
  Future<({Uint8List bytes, String? contentDisposition})> downloadWebFile(
    BookSource source,
    Book book,
    String downloadUrl, {
    BookSourceRequestContext? requestContext,
    Map<String, String>? extraHeaders,
    bool allowStructuredAttachment = true,
  }) async {
    try {
      final baseUrl = book.bookUrl.isNotEmpty
          ? book.bookUrl
          : source.bookSourceUrl;
      final analyzeUrl = AnalyzeUrl(
        originalUrl: downloadUrl,
        baseUrl: baseUrl,
        ruleAnalyzer: _ruleAnalyzer,
        requestContext: requestContext,
        bookSource: source,
        book: book,
      );
      await analyzeUrl.init();

      if (analyzeUrl.useWebView()) {
        throw BookSourcePlatformException(
          message: '当前平台不支持通过 WebView 下载书源文件',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          missingCapability: 'binary WebView download',
        );
      }

      final requestUrl = analyzeUrl.getUrl();
      final headers = await _resolveHeaders(source, requestUrl: requestUrl);
      final requestHeaders = <String, String>{
        if (headers != null) ...headers,
        if (analyzeUrl.getHeaders() != null) ...analyzeUrl.getHeaders()!,
        if (extraHeaders != null) ...extraHeaders,
      };
      final response = await _httpClient.request(
        enableProxy: source.useProxy,
        url: requestUrl,
        method: analyzeUrl.getMethod(),
        data: analyzeUrl.getRequestBody(),
        headers: requestHeaders.isEmpty ? null : requestHeaders,
        timeout: requestContext?.timeout,
        requestCharset: analyzeUrl.getCharset(),
        enableCookieJar: source.enabledCookieJar,
        statusRetries: analyzeUrl.getRetry(),
        retainRawResponseBytes: true,
        cancelToken: requestContext?.cancelToken,
      );

      final statusCode = response.statusCode ?? 0;
      if (statusCode < 200 || statusCode >= 300) {
        throw BookSourceNetworkException(
          message: '下载书源文件失败: HTTP $statusCode',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: statusCode,
          requestUrl: requestUrl,
        );
      }

      final responseData = response.data;
      final bytes = switch (responseData) {
        Uint8List value => value,
        List<int> value => Uint8List.fromList(value),
        String value => Uint8List.fromList(utf8.encode(value)),
        _ => throw BookSourceParseException(
          message: '下载响应不是有效的二进制文件',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          phase: 'download',
        ),
      };
      if (bytes.isEmpty) {
        throw BookSourceParseException(
          message: '下载文件内容为空',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          phase: 'download',
        );
      }

      final contentType =
          response.headers.value('content-type')?.toLowerCase() ?? '';
      final contentDisposition = response.headers.value('content-disposition');
      final hasExplicitAttachment = _hasExplicitAttachmentFilename(
        contentDisposition,
      );
      final htmlPayload =
          contentType.contains('text/html') ||
          contentType.contains('application/xhtml+xml') ||
          _looksLikeHtmlPayload(bytes);
      final jsonMime =
          contentType.contains('application/json') ||
          contentType.contains('text/json') ||
          contentType.contains('+json');
      final jsonBody =
          (contentType.isEmpty ||
              contentType.startsWith('text/') ||
              contentType.contains('octet-stream')) &&
          _looksLikeJsonBytesPayload(bytes);
      final jsonPayload = jsonMime || jsonBody;
      final textualPayload =
          htmlPayload || jsonPayload || contentType.startsWith('text/');

      if (textualPayload &&
          bytes.length <= 1024 * 1024 &&
          source.loginCheckJs?.trim().isNotEmpty == true) {
        final textResponse = NetworkStrResponse.fromResponse(response);
        final checkedResponse = await _executeLoginCheckJsIfNeeded(
          source: source,
          response: textResponse,
          requestUrl: requestUrl,
          phaseLabel: 'WebFile',
        );
        if (!checkedResponse.isSuccess) {
          final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
            source: source,
            operation: '下载书源文件失败',
            antiBotError: checkedResponse.antiBotError,
            fallbackError: checkedResponse.error,
            requestUrl: requestUrl,
            responseUrl: checkedResponse.url,
          );
          if (needsLogin != null) throw needsLogin;
          throw BookSourceNetworkException(
            message: 'WebFile 响应未通过登录检查: ${checkedResponse.error}',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            statusCode: statusCode,
            requestUrl: requestUrl,
          );
        }
      }

      if ((htmlPayload || jsonPayload) &&
          (!allowStructuredAttachment || !hasExplicitAttachment)) {
        throw BookSourceParseException(
          message: '下载链接返回网页或 JSON 内容，而不是明确声明的附件',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          phase: 'download',
        );
      }

      final updatedVariableStore = analyzeUrl.getUpdatedVariableStore();
      if (updatedVariableStore != null) {
        lastUpdatedVariableStore = updatedVariableStore;
      }
      return (bytes: bytes, contentDisposition: contentDisposition);
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '下载书源文件失败 [${source.bookSourceName}] ${DiagnosticLogger.truncate(downloadUrl)}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Downloads image bytes without WebFile attachment semantics.
  Future<Uint8List> downloadImageBytes(
    BookSource source,
    Book book,
    String imageUrl, {
    BookSourceRequestContext? requestContext,
    Map<String, String>? extraHeaders,
  }) async {
    final response = await downloadWebFile(
      source,
      book,
      imageUrl,
      requestContext: requestContext,
      extraHeaders: extraHeaders,
      allowStructuredAttachment: false,
    );
    return response.bytes;
  }

  /// Executes the current chapter's ContentRule.payAction rule.
  Future<dynamic> executePayAction(
    BookSource source,
    Book book,
    BookChapter chapter, {
    BookSourceRequestContext? requestContext,
  }) async {
    final payAction = source.ruleContent?.payAction?.trim();
    if (payAction == null || payAction.isEmpty) return null;

    final directUri = Uri.tryParse(payAction);
    if (directUri != null &&
        (directUri.scheme == 'http' || directUri.scheme == 'https') &&
        directUri.host.isNotEmpty &&
        !payAction.contains('{{')) {
      return payAction;
    }

    final isExplicitJsRule =
        payAction.startsWith('@js:') ||
        (payAction.startsWith('<js>') && payAction.endsWith('</js>'));
    final usesTemplate = payAction.contains('{{');
    if (!isExplicitJsRule && !usesTemplate) {
      final relativeUrl = _resolveRelativePayActionUrl(payAction, chapter.url);
      if (relativeUrl != null) return relativeUrl;
    }

    final sourceCode = payAction.startsWith('@js:')
        ? payAction.substring(4).trim()
        : (payAction.startsWith('<js>') && payAction.endsWith('</js>'))
        ? payAction.substring(4, payAction.length - 5).trim()
        : payAction;
    final hasReturnStatement = _hasTopLevelReturnStatement(sourceCode);
    final looksLikeUrl = Uri.tryParse(payAction)?.hasScheme == true;
    final rule = looksLikeUrl || usesTemplate
        ? payAction
        : '@js:${hasReturnStatement ? '(function() { $sourceCode })()' : sourceCode}';

    final context = _mergeAnalyzeContext(
      source: source,
      context: _buildJsContext(book: book, chapter: chapter),
    );
    return _ruleAnalyzer.withCancelToken(requestContext?.cancelToken, () async {
      Future<dynamic> runRule() {
        if (_needsTwoPhaseExecution(rule)) {
          return _ruleAnalyzer.analyzeWithTwoPhaseExecution(
            rule,
            '',
            baseUrl: chapter.url,
            context: context,
            httpExecutor: _createHttpExecutor(source, baseUrl: chapter.url),
          );
        }
        if (requestContext == null) {
          return _ruleAnalyzer.analyze(
            rule,
            '',
            baseUrl: chapter.url,
            context: context,
          );
        }
        return _ruleAnalyzer.analyzeWithContext(
          rule,
          '',
          baseUrl: chapter.url,
          context: context,
          ruleContext: requestContext.ruleContext,
        );
      }

      if (requestContext == null) return runRule();

      final initialVariables = requestContext.variableStoreSnapshot;
      final ruleContext = requestContext.ruleContext;
      ruleContext.setVariables(<String, String>{
        for (final entry in initialVariables.entries)
          entry.key: entry.value?.toString() ?? '',
      });
      final result = await _ruleAnalyzer.withRuleContext(ruleContext, runRule);
      for (final entry in ruleContext.variables.entries) {
        if (initialVariables[entry.key]?.toString() != entry.value) {
          requestContext.setStoreVariable(entry.key, entry.value);
        }
      }
      return result;
    });
  }

  String? _resolveRelativePayActionUrl(String value, String baseUrl) {
    if (value.isEmpty || RegExp(r'\s').hasMatch(value)) return null;
    final reference = Uri.tryParse(value);
    if (reference == null || reference.hasScheme) return null;
    final isUrlLike =
        value.startsWith('/') ||
        value.startsWith('./') ||
        value.startsWith('../') ||
        value.startsWith('?') ||
        value.startsWith('#') ||
        value.contains('/') ||
        value.contains('?');
    if (!isUrlLike) return null;

    if (value.startsWith('//') &&
        !reference.host.contains('.') &&
        reference.host != 'localhost' &&
        !RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(reference.host)) {
      return null;
    }

    final base = Uri.tryParse(baseUrl);
    final baseScheme = base?.scheme.toLowerCase();
    if (base == null ||
        base.host.isEmpty ||
        (baseScheme != 'http' && baseScheme != 'https')) {
      return null;
    }

    final resolved = base.resolveUri(reference);
    final resolvedScheme = resolved.scheme.toLowerCase();
    if (resolved.host.isEmpty ||
        (resolvedScheme != 'http' && resolvedScheme != 'https')) {
      return null;
    }
    return resolved.toString();
  }

  bool _hasTopLevelReturnStatement(String code) {
    bool isIdentifierPart(int value) =>
        (value >= 48 && value <= 57) ||
        (value >= 65 && value <= 90) ||
        (value >= 97 && value <= 122) ||
        value == 36 ||
        value == 95;

    bool hasTokenAt(String token, int index) {
      if (!code.startsWith(token, index)) return false;
      final hasLeftBoundary =
          index == 0 || !isIdentifierPart(code.codeUnitAt(index - 1));
      final end = index + token.length;
      final hasRightBoundary =
          end == code.length || !isIdentifierPart(code.codeUnitAt(end));
      return hasLeftBoundary && hasRightBoundary;
    }

    String? identifierBefore(int index) {
      var cursor = index - 1;
      while (cursor >= 0 && code[cursor].trim().isEmpty) {
        cursor--;
      }
      final end = cursor + 1;
      while (cursor >= 0 && isIdentifierPart(code.codeUnitAt(cursor))) {
        cursor--;
      }
      if (cursor + 1 == end) return null;
      return code.substring(cursor + 1, end);
    }

    bool isRegexLiteralStart(int index) {
      var previous = index - 1;
      while (previous >= 0 && code[previous].trim().isEmpty) {
        previous--;
      }
      if (previous < 0) return true;

      final previousChar = code[previous];
      if ('([{,:;=!?&|+-*%^~>/'.contains(previousChar)) return true;
      var wordStart = previous;
      while (wordStart >= 0 && isIdentifierPart(code.codeUnitAt(wordStart))) {
        wordStart--;
      }
      final previousWord = code.substring(wordStart + 1, previous + 1);
      if (const {
        'case',
        'delete',
        'in',
        'of',
        'throw',
        'typeof',
        'void',
        'yield',
        'await',
      }.contains(previousWord)) {
        return true;
      }
      if (previousChar == ')') {
        var depth = 0;
        for (var cursor = previous; cursor >= 0; cursor--) {
          if (code[cursor] == ')') {
            depth++;
          } else if (code[cursor] == '(' && --depth == 0) {
            var keywordEnd = cursor - 1;
            while (keywordEnd >= 0 && code[keywordEnd].trim().isEmpty) {
              keywordEnd--;
            }
            var keywordStart = keywordEnd;
            while (keywordStart >= 0 &&
                isIdentifierPart(code.codeUnitAt(keywordStart))) {
              keywordStart--;
            }
            final keyword = code.substring(keywordStart + 1, keywordEnd + 1);
            return const {
              'if',
              'while',
              'for',
              'with',
              'switch',
              'catch',
            }.contains(keyword);
          }
        }
      }
      return false;
    }

    int regexLiteralEnd(int start) {
      var escaped = false;
      var inCharacterClass = false;
      for (var cursor = start + 1; cursor < code.length; cursor++) {
        final char = code[cursor];
        if (char == '\n' || char == '\r') return start;
        if (escaped) {
          escaped = false;
          continue;
        }
        if (char.codeUnitAt(0) == 92) {
          escaped = true;
          continue;
        }
        if (char == '[') {
          inCharacterClass = true;
          continue;
        }
        if (char == ']') {
          inCharacterClass = false;
          continue;
        }
        if (char == '/' && !inCharacterClass) {
          var end = cursor;
          while (end + 1 < code.length &&
              isIdentifierPart(code.codeUnitAt(end + 1))) {
            end++;
          }
          return end;
        }
      }
      return start;
    }

    final functionBodies = <bool>[];
    String? quote;
    var escaped = false;
    var inLineComment = false;
    var inBlockComment = false;
    var pendingFunctionBody = false;
    var pendingArrowBody = false;
    final parenthesisWords = <String?>[];
    var parenthesisDepth = 0;
    var functionDepth = 0;
    String? lastClosedParenthesisWord;

    for (var index = 0; index < code.length; index++) {
      final char = code[index];
      if (inLineComment) {
        if (char == '\n') inLineComment = false;
        continue;
      }
      if (inBlockComment) {
        if (code.startsWith('*/', index)) {
          inBlockComment = false;
          index++;
        }
        continue;
      }
      if (quote != null) {
        if (escaped) {
          escaped = false;
        } else if (char.codeUnitAt(0) == 92) {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }

      if (code.startsWith('//', index)) {
        inLineComment = true;
        index++;
        continue;
      }
      if (code.startsWith('/*', index)) {
        inBlockComment = true;
        index++;
        continue;
      }
      if (lastClosedParenthesisWord != null &&
          char.trim().isNotEmpty &&
          char != '{') {
        lastClosedParenthesisWord = null;
      }
      if (char == '"' || char == "'" || char == '`') {
        quote = char;
        continue;
      }
      if (char == '/' && isRegexLiteralStart(index)) {
        final end = regexLiteralEnd(index);
        if (end > index) {
          index = end;
          continue;
        }
      }
      if (hasTokenAt('function', index)) {
        pendingFunctionBody = true;
        index += 'function'.length - 1;
        continue;
      }
      if (code.startsWith('=>', index)) {
        var next = index + 2;
        while (next < code.length && code[next].trim().isEmpty) {
          next++;
        }
        pendingArrowBody = next < code.length && code[next] == '{';
        index++;
        continue;
      }
      if (char == '(') {
        parenthesisWords.add(identifierBefore(index));
        parenthesisDepth++;
        lastClosedParenthesisWord = null;
        continue;
      }
      if (char == ')') {
        final closedWord = parenthesisWords.isNotEmpty
            ? parenthesisWords.removeLast()
            : null;
        if (parenthesisDepth > 0) parenthesisDepth--;
        lastClosedParenthesisWord = parenthesisDepth == 0 ? closedWord : null;
        continue;
      }
      if (char == '{') {
        const controlBlocks = {'if', 'while', 'for', 'with', 'switch', 'catch'};
        final isMethodBody =
            parenthesisDepth == 0 &&
            lastClosedParenthesisWord != null &&
            !controlBlocks.contains(lastClosedParenthesisWord);
        final isFunctionBody =
            pendingArrowBody ||
            (pendingFunctionBody && parenthesisDepth == 0) ||
            isMethodBody;
        functionBodies.add(isFunctionBody);
        if (isFunctionBody) functionDepth++;
        pendingFunctionBody = false;
        pendingArrowBody = false;
        lastClosedParenthesisWord = null;
        continue;
      }
      if (char == '}') {
        if (functionBodies.isNotEmpty && functionBodies.removeLast()) {
          functionDepth--;
        }
        pendingFunctionBody = false;
        pendingArrowBody = false;
        continue;
      }
      if (functionDepth == 0 && hasTokenAt('return', index)) {
        var previous = index - 1;
        while (previous >= 0 && code[previous].trim().isEmpty) {
          previous--;
        }
        var next = index + 'return'.length;
        while (next < code.length && code[next].trim().isEmpty) {
          next++;
        }
        final isMemberName = previous >= 0 && code[previous] == '.';
        final isObjectKey = next < code.length && code[next] == ':';
        if (!isMemberName && !isObjectKey) return true;
      }
    }
    return false;
  }

  bool _hasExplicitAttachmentFilename(String? contentDisposition) {
    if (contentDisposition == null) return false;
    final header = contentDisposition.trimLeft().toLowerCase();
    final isAttachment = RegExp(r'^attachment(?:\s*;|$)').hasMatch(header);
    return isAttachment &&
        RegExp(r'(?:^|;)\s*filename\*?\s*=').hasMatch(header);
  }

  bool _looksLikeJsonBytesPayload(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 1024 * 1024) return false;
    try {
      final body = utf8.decode(bytes).replaceFirst('\uFEFF', '');
      jsonDecode(body);
      return true;
    } on FormatException {
      return false;
    }
  }

  bool _looksLikeHtmlPayload(Uint8List bytes) {
    final prefix = utf8
        .decode(bytes.take(2048).toList(), allowMalformed: true)
        .replaceFirst('\uFEFF', '')
        .trimLeft()
        .toLowerCase();
    final htmlStart = RegExp(
      r'^(?:<!--.*?-->\s*)*(?:<!doctype\s+html\b|<(?:html|head|body|form|div|script|iframe|meta|title|main|section|h[1-6]|input|p|a|center|table|span|style|link)\b)',
      dotAll: true,
    );
    return htmlStart.hasMatch(prefix);
  }

  /// 获取书籍详情
  ///
  /// [requestContext] 请求上下文，用于变量隔离（推荐）
  Future<Book> getBookInfo(
    BookSource source,
    String bookUrl, {
    BookSourceRequestContext? requestContext,
  }) async {
    try {
      // 注意：不清除变量！
      // 一些书源（如 kanman.com）在 ruleSearch 中使用 @put:{bid} 设置变量，
      // 然后在 ruleBookInfo.tocUrl 中使用 @get:{bid} 来构建章节列表 API URL。
      // 变量应该从搜索阶段保持到书籍信息阶段再到章节列表阶段。
      // 只有在新的搜索开始时才清除变量（见 searchBooks 方法）。
      // _ruleAnalyzer.clearVariables();  // ❌ 已禁用

      DiagnosticLogger.logPhase(
        DiagnosticLogger.bookSourceEngine,
        '获取书籍信息',
        details: {
          '书源': source.bookSourceName,
          'URL': DiagnosticLogger.truncate(bookUrl),
        },
      );

      // 修复空查询参数（如 resourceId=）：
      // 优先从 URL 自身提取数字 ID，失败时再回退到变量上下文（bid/bookId/resourceId）。
      var effectiveBookUrl = bookUrl;
      final bookInfoId = _resolveBestNumericIdForBookInfo(bookUrl);
      if (bookInfoId != null) {
        final repaired = _fillEmptyQueryParamsWithId(
          effectiveBookUrl,
          bookInfoId,
          const [
            'resourceId',
            'resource_id',
            'bookId',
            'bookid',
            'book_id',
            'bid',
            'id',
          ],
        );
        if (repaired != effectiveBookUrl) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '已修复空的查询参数: ${DiagnosticLogger.truncate(effectiveBookUrl)} -> ${DiagnosticLogger.truncate(repaired)}',
          );
          effectiveBookUrl = repaired;
        }
      }

      // 使用AnalyzeUrl解析bookUrl，检查是否需要WebView
      final analyzeUrl = AnalyzeUrl(
        originalUrl: effectiveBookUrl,
        baseUrl: source.bookSourceUrl,
        ruleAnalyzer: _ruleAnalyzer,
        bookSource: source, // 传入书源，支持 source.getKey() 等 JS 调用
        requestContext: requestContext,
      );
      await analyzeUrl.init();

      final headers = await _resolveHeaders(
        source,
        requestUrl: analyzeUrl.getUrl(),
      );
      final requestHeaders = <String, String>{};
      if (headers != null) {
        requestHeaders.addAll(headers);
      }
      if (analyzeUrl.getHeaders() != null) {
        requestHeaders.addAll(analyzeUrl.getHeaders()!);
      }
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '请求头摘要: ${_formatHeadersForLog(requestHeaders)}',
      );

      // 检测是否可以跳过 HTTP 请求（纯 JS init 规则 + 锚点 URL）
      // 某些书源（如 UC小说）使用 SPA 锚点 URL 作为 bookUrl，实际数据需要通过
      // ruleBookInfo.init 中的 JS 代码动态构建 API URL 获取
      // 这种情况下，HTTP 请求锚点 URL 只会得到空壳 HTML，没有实际数据
      final initRule = source.ruleBookInfo?.init;
      final bool canSkipHttpRequest =
          effectiveBookUrl.contains('#') &&
          _isPureJsInitRule(initRule) &&
          !_jsInitNeedsResponseContent(initRule!);

      if (canSkipHttpRequest) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '🔄 检测到纯 JS init 规则 + 锚点 URL，跳过 HTTP 请求，直接执行 init JS',
        );

        // 从 bookUrl 中提取数字 ID 并存储到变量（用于后续 JS 执行）
        final idMatch = RegExp(r'/(\d+)/?$').firstMatch(effectiveBookUrl);
        if (idMatch != null) {
          final bookId = idMatch.group(1)!;
          _ruleAnalyzer.putVariable('bid', bookId);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '从 bookUrl 提取并存储 bid = $bookId',
          );
        }

        // 构造空响应，让 _parseBookInfo 直接执行 init JS
        final emptyResponse = NetworkStrResponse.fromHtml(
          body: '',
          url: effectiveBookUrl,
        );
        final book = await _ruleAnalyzer.withCancelToken(
          requestContext?.cancelToken,
          () => _parseBookInfo(source, emptyResponse, effectiveBookUrl),
        );
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '纯 JS init 模式解析成功: ${book.name} - ${book.author}, tocUrl: ${book.tocUrl}',
        );
        return book;
      }

      final useWebView = await _useWebView(source, analyzeUrl, requestHeaders);
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '📡 发送请求[书籍信息]: ${useWebView ? "WebView模式" : "HTTP模式"} | URL: ${analyzeUrl.getUrl().length > 80 ? "${analyzeUrl.getUrl().substring(0, 80)}..." : analyzeUrl.getUrl()}',
      );
      if (useWebView) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '根据书源规则或网络设置使用 WebView',
        );
      }
      final requestStartTime = DateTime.now();

      late NetworkStrResponse networkResponse;

      if (useWebView) {
        // 检查 WebView 平台是否可用
        if (!await _ensureWebViewRuntimeAvailable()) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'WebView 平台不可用（可能在测试环境中），无法获取书籍信息',
          );
          throw BookSourcePlatformException(
            message: 'WebView 平台不可用：书源需要 JavaScript 渲染，但当前环境不支持',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            missingCapability: 'WebView',
          );
        }

        // 使用 HeadlessWebView 获取页面
        try {
          final htmlContent = await _readWebPage(
            source,
            analyzeUrl,
            analyzeUrl.getUrl(),
            requestHeaders,
            cancelToken: requestContext?.cancelToken,
          );

          // 如果有 webJs，执行 JavaScript（失败忽略，不影响主流程）
          final webJs = analyzeUrl.getWebJs();
          if (webJs != null && webJs.isNotEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '执行 webJs: ${webJs.length}字符',
            );
            try {
              final jsResult = await WebViewFactory.instance.evaluateJavaScript(
                url: analyzeUrl.getUrl(),
                js: webJs,
                headers: requestHeaders.isNotEmpty ? requestHeaders : null,
                timeout: kWebViewJsExecuteTimeout,
                cancelToken: requestContext?.cancelToken,
              );
              final jsResultStr = jsResult?.toString();
              final preview = jsResultStr == null
                  ? 'null'
                  : jsResultStr.substring(
                      0,
                      jsResultStr.length > 100 ? 100 : jsResultStr.length,
                    );
              DiagnosticLogger.log(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行成功，返回: $preview',
              );
            } catch (e) {
              if (requestContext?.isCancelled == true) rethrow;
              DiagnosticLogger.logError(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行失败（忽略）',
                error: e,
              );
            }
          }

          if (htmlContent == null || htmlContent.isEmpty) {
            throw BookSourceNetworkException(
              message: 'WebView返回空内容',
              bookSourceName: source.bookSourceName,
              bookSourceUrl: source.bookSourceUrl,
            );
          }

          final mockRequest = RequestOptions(path: analyzeUrl.getUrl());
          final mockResponse = Response(
            requestOptions: mockRequest,
            statusCode: 200,
            statusMessage: 'OK',
            data: htmlContent,
          );
          networkResponse = NetworkStrResponse.fromResponse(mockResponse);

          // 同步WebView提取的Cookies到HTTP客户端（仅当启用Cookie管理时）
          if (source.enabledCookieJar) {
            final extractedCookies =
                WebViewFactory.instance.lastExtractedCookies;
            if (extractedCookies != null && extractedCookies.isNotEmpty) {
              try {
                await _httpClient.saveCookiesFromWebView(
                  analyzeUrl.getUrl(),
                  extractedCookies,
                );
                DiagnosticLogger.log(
                  DiagnosticLogger.bookSourceEngine,
                  '✓ 已同步WebView的Cookies到HTTP客户端',
                );
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'Cookie同步失败（忽略）: $e',
                  error: e,
                );
              }
            }
          }

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取完成，耗时: ${requestDuration.inMilliseconds}ms',
          );
        } catch (e) {
          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.logError(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取失败（耗时${requestDuration.inMilliseconds}ms）: $e',
            error: e,
          );
          rethrow;
        }
      } else {
        // data: URL 属于书源“内部协议”，不走 HTTP，直接解码为响应体交给规则解析
        if (_isDataUrl(analyzeUrl.getUrl())) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '检测到 data: URL，跳过网络请求，直接解码 (${DiagnosticLogger.truncate(analyzeUrl.getUrl())})',
          );
          networkResponse = _buildDataUrlResponse(
            analyzeUrl.getUrl(),
            encodeBytesAsHex: analyzeUrl.hasResponseType(),
          );
        } else {
          // 使用传统HTTP请求
          final response = await _readHttpPage(
            source,
            analyzeUrl,
            analyzeUrl.getUrl(),
            requestHeaders,
            cancelToken: requestContext?.cancelToken,
          );

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'HTTP请求完成，耗时: ${requestDuration.inMilliseconds}ms',
          );

          networkResponse = NetworkStrResponse.fromResponse(
            response,
            encodeBytesAsHex: analyzeUrl.hasResponseType(),
          );

          // 检测 WAF 探针页面，自动切换到 WebView 模式重试
          final responseBody = networkResponse.body ?? '';
          if (!source.useProxy && _isWafChallengePage(responseBody)) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '🔄 [FALLBACK] 检测到WAF/Cloudflare探针页面，HTTP请求被拦截，自动切换到WebView模式重试',
            );

            if (await _ensureWebViewRuntimeAvailable()) {
              try {
                final htmlContent = await _readWebPage(
                  source,
                  analyzeUrl,
                  analyzeUrl.getUrl(),
                  requestHeaders,
                  cancelToken: requestContext?.cancelToken,
                );

                if (htmlContent != null && htmlContent.isNotEmpty) {
                  if (source.enabledCookieJar) {
                    final extractedCookies =
                        WebViewFactory.instance.lastExtractedCookies;
                    if (extractedCookies != null &&
                        extractedCookies.isNotEmpty) {
                      try {
                        await _httpClient.saveCookiesFromWebView(
                          analyzeUrl.getUrl(),
                          extractedCookies,
                        );
                      } catch (_) {}
                    }
                  }

                  final mockRequest = RequestOptions(path: analyzeUrl.getUrl());
                  final mockResponse = Response(
                    requestOptions: mockRequest,
                    statusCode: 200,
                    statusMessage: 'OK',
                    data: htmlContent,
                  );
                  networkResponse = NetworkStrResponse.fromResponse(
                    mockResponse,
                  );

                  DiagnosticLogger.log(
                    DiagnosticLogger.bookSourceEngine,
                    '✓ WebView回退成功，内容长度: ${htmlContent.length}',
                  );
                }
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'WebView回退失败: $e',
                  error: e,
                );
              }
            }
          }
        }
      }

      networkResponse = await _executeLoginCheckJsIfNeeded(
        source: source,
        response: networkResponse,
        requestUrl: analyzeUrl.getUrl(),
        phaseLabel: '书籍信息',
      );

      _logApiEnvelopeIfPresent('书籍信息', networkResponse);
      if (!networkResponse.isSuccess) {
        final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
          source: source,
          operation: '获取书籍信息失败',
          antiBotError: networkResponse.antiBotError,
          fallbackError: networkResponse.error,
          requestUrl: analyzeUrl.getUrl(),
          responseUrl: networkResponse.url,
        );
        if (needsLogin != null) {
          throw needsLogin;
        }

        throw BookSourceNetworkException(
          message: '获取书籍信息失败: ${networkResponse.error}',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: networkResponse.statusCode,
          requestUrl: effectiveBookUrl,
        );
      }

      final apiBusinessError = _detectApiBusinessError(networkResponse);
      if (apiBusinessError != null) {
        _throwBusinessError(
          error: apiBusinessError,
          source: source,
          response: networkResponse,
          operationName: '获取书籍信息失败',
        );
      }

      // 从 bookUrl 中提取数字 ID 并存储到变量（用于后续章节列表请求）
      // 例如：https://m.kanman.com/17745/ -> bid = 17745
      // 这解决了 Explore 阶段每个书籍都覆盖 bid 变量的问题
      final idMatch = RegExp(r'/(\d+)/?$').firstMatch(effectiveBookUrl);
      if (idMatch != null) {
        final bookId = idMatch.group(1)!;
        _ruleAnalyzer.putVariable('bid', bookId);
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '从 bookUrl 提取并存储 bid = $bookId',
        );
      }

      // 解析书籍信息
      final book = await _ruleAnalyzer.withCancelToken(
        requestContext?.cancelToken,
        () => _parseBookInfo(source, networkResponse, effectiveBookUrl),
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '书籍信息解析成功: ${book.name} - ${book.author}',
      );

      return book;
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '获取书籍信息失败 [${source.bookSourceName}]: ${DiagnosticLogger.truncate(bookUrl)}',
        error: e,
      );
      rethrow;
    }
  }

  /// 获取书籍目录
  ///
  /// [requestContext] 请求上下文，用于变量隔离（推荐）
  /// [maxTocPages] 目录页数上限（含首页），限制在 1 到 1000 页。
  Future<List<BookChapter>> getBookChapters(
    BookSource source,
    Book book, {
    bool allowFallback = true,
    BookSourceRequestContext? requestContext,
    int maxTocPages = 1000,
  }) async {
    try {
      // 注意：不清除变量！
      // 一些书源（如 kanman.com）在 ruleSearch 中使用 @put:{bid} 设置变量，
      // 然后在 ruleBookInfo.tocUrl 中使用 @get:{bid} 来构建章节列表 API URL。
      // 如果在这里清除变量，会导致 @get:{bid} 无法解析，章节列表为空。
      // 变量应该在整个书籍生命周期（从搜索到获取章节）中保持。
      // _ruleAnalyzer.clearVariables();  // ❌ 已禁用

      // 从 bookUrl 中提取数字 ID 并存储到变量（用于章节 URL 构建）
      // 这是必要的，因为 ReaderPage 可能使用新的 RuleAnalyzer 实例，
      // 之前在 getBookInfo 中存储的变量会丢失。
      // 支持两种格式：
      // 1. 路径格式：https://m.kanman.com/17745/ -> bid = 17745
      // 2. 查询参数格式：https://...?bookid=810800416 -> bookId = 810800416
      String? extractedId;
      String? extractedIdName;

      // 先清理 bookUrl：移除 ,{...} 选项后缀（如 "url,{headers:...}"）
      String cleanBookUrl = book.bookUrl;
      final optionSuffixIndex = cleanBookUrl.indexOf(',{');
      if (optionSuffixIndex > 0) {
        cleanBookUrl = cleanBookUrl.substring(0, optionSuffixIndex);
      }

      // 使用 Uri 解析 URL，更可靠
      final bookUri = Uri.tryParse(cleanBookUrl);
      if (bookUri != null) {
        // 尝试从路径中提取 ID（如 /17745/ 或 /17745?x=1）
        final pathIdMatch = RegExp(r'/(\d+)/?$').firstMatch(bookUri.path);
        if (pathIdMatch != null) {
          extractedId = pathIdMatch.group(1)!;
          extractedIdName = 'bid';
        }

        // 尝试从查询参数中提取 ID
        if (extractedId == null) {
          final idParams = [
            'bookid',
            'bookId',
            'book_id',
            'id',
            'bid',
            'novelId',
            'novel_id',
          ];
          for (final param in idParams) {
            final value = bookUri.queryParameters[param];
            if (value != null && value.isNotEmpty) {
              extractedId = value;
              // 根据参数名设置变量名
              extractedIdName = param == 'bookid' || param == 'book_id'
                  ? 'bookId'
                  : param;
              break;
            }
          }
        }
      } else {
        // 兼容：Uri 无法解析时，回退到旧的路径末尾数字提取
        final urlWithoutQuery = cleanBookUrl.split(RegExp(r'[?#]')).first;
        final legacyMatch = RegExp(r'/(\d+)/?$').firstMatch(urlWithoutQuery);
        if (legacyMatch != null) {
          extractedId = legacyMatch.group(1)!;
          extractedIdName = 'bid';
        }
      }

      // 仅接受纯数字 ID，避免把 `${url}` 之类未替换模板污染到变量与后续目录请求
      if (extractedId != null && !_isStrictNumericId(extractedId)) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          'bookUrl 中提取到非数字 ID，已忽略: $extractedId',
          details: {
            '书源': source.bookSourceName,
            'bookUrl': DiagnosticLogger.truncate(book.bookUrl),
          },
        );
        extractedId = null;
        extractedIdName = null;
      }

      // 若 bookUrl 无法提取有效数字 ID，回退使用 book.kind 中的数字（常见于 JSON API 搜索结果）
      if (extractedId == null) {
        final kindId = _extractNumericIdFromKind(book.kind);
        if (kindId != null) {
          extractedId = kindId;
          extractedIdName = 'bookId';
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'getBookChapters: 从 book.kind 回退提取 bookId = $kindId',
          );
        }
      }

      // 存储提取到的 ID（仅在变量未设置时才写入，避免覆盖 @put 设置的值）
      if (extractedId != null && extractedIdName != null) {
        // 写入原始变量名
        final existingValue = _ruleAnalyzer.getVariable(extractedIdName);
        if (existingValue == null || existingValue.isEmpty) {
          _ruleAnalyzer.putVariable(extractedIdName, extractedId);
        }
        // 写入 bid 别名（仅作为兜底）
        if (extractedIdName != 'bid') {
          final existingBid = _ruleAnalyzer.getVariable('bid');
          if (existingBid == null || existingBid.isEmpty) {
            _ruleAnalyzer.putVariable('bid', extractedId);
          }
        }
        // 写入 bookId 别名（仅作为兜底）
        if (extractedIdName != 'bookId') {
          final existingBookId = _ruleAnalyzer.getVariable('bookId');
          if (existingBookId == null || existingBookId.isEmpty) {
            _ruleAnalyzer.putVariable('bookId', extractedId);
          }
        }
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'getBookChapters: 从 bookUrl 提取 $extractedIdName = $extractedId (兜底设置 bid/bookId)',
        );
      }

      // 对齐 Kotlin: 在目录请求前先执行 preUpdateJs
      // 允许 preUpdateJs 修改 book.bookUrl/tocUrl 或调用 refreshTocUrl/reGetBook
      final preUpdateExecution = await _executeTocPreUpdateBeforeRequest(
        source: source,
        book: book,
        requestContext: requestContext,
      );
      final effectiveBook = preUpdateExecution.effectiveBook;
      final shouldRunResponsePreUpdate =
          preUpdateExecution.shouldRunResponsePreUpdate;

      // preUpdateJs 可能更新 kind，若此前仍未拿到有效 ID，这里再尝试一次
      if (extractedId == null) {
        final kindId = _extractNumericIdFromKind(effectiveBook.kind);
        if (kindId != null) {
          extractedId = kindId;
          extractedIdName = 'bookId';
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'getBookChapters: preUpdate 后从 book.kind 回退提取 bookId = $kindId',
          );
        }
      }

      // preUpdateJs 可能修改 bookUrl，后续逻辑统一使用修改后的值
      cleanBookUrl = effectiveBook.bookUrl;
      final effectiveOptionSuffixIndex = cleanBookUrl.indexOf(',{');
      if (effectiveOptionSuffixIndex > 0) {
        cleanBookUrl = cleanBookUrl.substring(0, effectiveOptionSuffixIndex);
      }

      String tocUrl = effectiveBook.tocUrl.isNotEmpty
          ? effectiveBook.tocUrl
          : effectiveBook.bookUrl;

      // 兜底：部分 API 书源的 tocUrl 由模板拼接而来，若模板变量缺失可能出现 /novel//chapters
      // 此时尝试从 bookUrl 中提取 novelId 进行修复，避免后续目录请求直接失败。
      final repairedTocUrl = _repairTocUrlIfPossible(
        tocUrl,
        effectiveBook.bookUrl,
      );
      if (repairedTocUrl != tocUrl) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '已修复目录URL: ${DiagnosticLogger.truncate(tocUrl)} -> ${DiagnosticLogger.truncate(repairedTocUrl)}',
        );
        tocUrl = repairedTocUrl;
      }

      // 修复空的查询参数（如 ?bookId= 或 &bookId= 或 ?bookId=&）
      // 使用之前从 bookUrl 提取的 ID 来填充
      if (extractedId != null) {
        // 对 ID 进行 URL 编码，避免特殊字符破坏 query 结构
        final encodedId = Uri.encodeQueryComponent(extractedId);
        final paramNames = ['bookId', 'bookid', 'book_id', 'id', 'bid'];
        for (final paramName in paramNames) {
          // 检查是否有空的参数（按优先级排序）
          final emptyPatterns = [
            RegExp('([?&])$paramName=\$'), // URL 结尾的空参数：?param=
            RegExp('([?&])$paramName=&\$'), // URL 结尾带尾随&：?param=&
            RegExp('([?&])$paramName=&(?=\\w)'), // URL 中间的空参数：?param=&next=
          ];
          for (int i = 0; i < emptyPatterns.length; i++) {
            final pattern = emptyPatterns[i];
            if (pattern.hasMatch(tocUrl)) {
              final oldTocUrl = tocUrl;
              tocUrl = tocUrl.replaceFirstMapped(pattern, (m) {
                final prefix = m.group(1)!;
                if (i == 0) {
                  // 模式1：?param= -> ?param=ID
                  return '$prefix$paramName=$encodedId';
                } else if (i == 1) {
                  // 模式2：?param=&$ -> ?param=ID（移除尾随&）
                  return '$prefix$paramName=$encodedId';
                } else {
                  // 模式3：?param=&next= -> ?param=ID&next=
                  return '$prefix$paramName=$encodedId&';
                }
              });
              DiagnosticLogger.log(
                DiagnosticLogger.bookSourceEngine,
                '已修复空的查询参数 $paramName: ${DiagnosticLogger.truncate(oldTocUrl)} -> ${DiagnosticLogger.truncate(tocUrl)}',
              );
              break;
            }
          }
        }
      }

      // 处理锚点 URL：某些书源使用 "#Catalog" 等锚点表示目录在书籍详情页中
      // 例如：tocUrl = "https://www.readnovel.com#Catalog"
      // 这种情况下应该使用 bookUrl 作为实际请求地址
      bool useBookUrlContent = false;
      if (tocUrl.contains('#')) {
        final uri = Uri.tryParse(tocUrl);
        if (uri != null && uri.fragment.isNotEmpty) {
          // 检查路径是否为空或只有根路径
          // 例如 "https://www.readnovel.com#Catalog" 或 "https://www.readnovel.com/#Catalog"
          final bookUri = Uri.tryParse(effectiveBook.bookUrl);
          if (bookUri != null) {
            // 如果 tocUrl 去除锚点后是站点根路径或与 bookUrl 的主机相同但路径不同
            // 则使用 bookUrl 作为实际请求地址
            if (uri.path.isEmpty || uri.path == '/') {
              // UC 等 SPA 书源可能使用 hashbang（#!/...）作为 bookUrl/tocUrl，
              // 此类 URL 的 fragment 不会参与 HTTP 请求，直接请求会拿到空壳 HTML。
              // 若存在“纯 JS init 规则”可生成真实目录 API URL，则优先尝试生成。
              if (uri.fragment.startsWith('!')) {
                final computedTocUrl = await _tryBuildTocUrlFromPureJsInit(
                  source,
                  cleanBookUrl,
                );
                if (computedTocUrl != null &&
                    computedTocUrl.isNotEmpty &&
                    !computedTocUrl.contains('#')) {
                  DiagnosticLogger.log(
                    DiagnosticLogger.bookSourceEngine,
                    '📌 检测到 hashbang tocUrl，已通过纯 JS init 生成真实目录URL: ${DiagnosticLogger.truncate(computedTocUrl)}',
                  );
                  tocUrl = computedTocUrl;
                }
              }

              // 若仍是锚点 URL，回退为使用 bookUrl 获取目录（传统 #Catalog 场景）
              if (tocUrl.contains('#')) {
                DiagnosticLogger.log(
                  DiagnosticLogger.bookSourceEngine,
                  '📌 检测到锚点 URL: $tocUrl，锚点: ${uri.fragment}，将使用 bookUrl 作为目录请求地址',
                );
                tocUrl = effectiveBook.bookUrl;
                useBookUrlContent = true;
              }
            }
          }
        }
      }

      DiagnosticLogger.logPhase(
        DiagnosticLogger.bookSourceEngine,
        '获取书籍目录',
        details: {
          '书源': source.bookSourceName,
          '书名': effectiveBook.name,
          '作者': effectiveBook.author,
          '目录URL': DiagnosticLogger.truncate(tocUrl),
          '使用bookUrl': useBookUrlContent.toString(),
        },
      );

      // 使用AnalyzeUrl解析tocUrl，检查是否需要WebView
      // 对齐 Android: getChapterListAwait 使用 book.bookUrl 作为 baseUrl
      final analyzeUrl = AnalyzeUrl(
        originalUrl: tocUrl,
        baseUrl: effectiveBook.bookUrl,
        ruleAnalyzer: _ruleAnalyzer,
        bookSource: source, // 传入书源，支持 source.getKey() 等 JS 调用
        book: effectiveBook,
        requestContext: requestContext,
      );
      await analyzeUrl.init();

      final headers = await _resolveHeaders(
        source,
        requestUrl: analyzeUrl.getUrl(),
      );
      final requestHeaders = <String, String>{};
      if (headers != null) {
        requestHeaders.addAll(headers);
      }
      if (analyzeUrl.getHeaders() != null) {
        requestHeaders.addAll(analyzeUrl.getHeaders()!);
      }

      final useWebView = await _useWebView(source, analyzeUrl, requestHeaders);
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '📡 发送请求[目录]: ${useWebView ? "WebView模式" : "HTTP模式"} | URL: ${analyzeUrl.getUrl().length > 80 ? "${analyzeUrl.getUrl().substring(0, 80)}..." : analyzeUrl.getUrl()}',
      );
      if (useWebView) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '根据书源规则或网络设置使用 WebView',
        );
      }
      final requestStartTime = DateTime.now();

      late NetworkStrResponse networkResponse;

      if (useWebView) {
        // 检查 WebView 平台是否可用
        if (!await _ensureWebViewRuntimeAvailable()) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'WebView 平台不可用（可能在测试环境中），无法获取书籍目录',
          );
          throw BookSourcePlatformException(
            message: 'WebView 平台不可用：书源需要 JavaScript 渲染，但当前环境不支持',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            missingCapability: 'WebView',
          );
        }

        // 使用 HeadlessWebView 获取页面
        try {
          final htmlContent = await _readWebPage(
            source,
            analyzeUrl,
            analyzeUrl.getUrl(),
            requestHeaders,
            cancelToken: requestContext?.cancelToken,
          );

          // 如果有 webJs，执行 JavaScript（失败忽略，不影响主流程）
          final webJs = analyzeUrl.getWebJs();
          if (webJs != null && webJs.isNotEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '执行 webJs: ${webJs.length}字符',
            );
            try {
              final jsResult = await WebViewFactory.instance.evaluateJavaScript(
                url: analyzeUrl.getUrl(),
                js: webJs,
                headers: requestHeaders.isNotEmpty ? requestHeaders : null,
                timeout: kWebViewJsExecuteTimeout,
                cancelToken: requestContext?.cancelToken,
              );
              final jsResultStr = jsResult?.toString();
              final preview = jsResultStr == null
                  ? 'null'
                  : jsResultStr.substring(
                      0,
                      jsResultStr.length > 100 ? 100 : jsResultStr.length,
                    );
              DiagnosticLogger.log(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行成功，返回: $preview',
              );
            } catch (e) {
              if (requestContext?.isCancelled == true) rethrow;
              DiagnosticLogger.logError(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行失败（忽略）',
                error: e,
              );
            }
          }

          if (htmlContent == null || htmlContent.isEmpty) {
            throw BookSourceNetworkException(
              message: 'WebView返回空内容',
              bookSourceName: source.bookSourceName,
              bookSourceUrl: source.bookSourceUrl,
            );
          }

          final mockRequest = RequestOptions(path: analyzeUrl.getUrl());
          final mockResponse = Response(
            requestOptions: mockRequest,
            statusCode: 200,
            statusMessage: 'OK',
            data: htmlContent,
          );
          networkResponse = NetworkStrResponse.fromResponse(mockResponse);

          // 同步WebView提取的Cookies到HTTP客户端（仅当启用Cookie管理时）
          if (source.enabledCookieJar) {
            final extractedCookies =
                WebViewFactory.instance.lastExtractedCookies;
            if (extractedCookies != null && extractedCookies.isNotEmpty) {
              try {
                await _httpClient.saveCookiesFromWebView(
                  analyzeUrl.getUrl(),
                  extractedCookies,
                );
                DiagnosticLogger.log(
                  DiagnosticLogger.bookSourceEngine,
                  '✓ 已同步WebView的Cookies到HTTP客户端',
                );
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'Cookie同步失败（忽略）: $e',
                  error: e,
                );
              }
            }
          }

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取完成，耗时: ${requestDuration.inMilliseconds}ms',
          );
        } catch (e) {
          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.logError(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取失败（耗时${requestDuration.inMilliseconds}ms）: $e',
            error: e,
          );
          rethrow;
        }
      } else {
        // data: URL 属于书源“内部协议”，不走 HTTP，直接解码为响应体交给规则解析
        if (_isDataUrl(analyzeUrl.getUrl())) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '检测到 data: URL，跳过网络请求，直接解码 (${DiagnosticLogger.truncate(analyzeUrl.getUrl())})',
          );
          networkResponse = _buildDataUrlResponse(
            analyzeUrl.getUrl(),
            encodeBytesAsHex: analyzeUrl.hasResponseType(),
          );
        } else {
          // 使用传统HTTP请求
          final response = await _readHttpPage(
            source,
            analyzeUrl,
            analyzeUrl.getUrl(),
            requestHeaders,
            cancelToken: requestContext?.cancelToken,
          );

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'HTTP请求完成，耗时: ${requestDuration.inMilliseconds}ms',
          );

          networkResponse = NetworkStrResponse.fromResponse(
            response,
            encodeBytesAsHex: analyzeUrl.hasResponseType(),
          );

          // 检测 WAF 探针页面，自动切换到 WebView 模式重试
          final responseBody = networkResponse.body ?? '';
          if (!source.useProxy && _isWafChallengePage(responseBody)) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '🔄 [FALLBACK] 检测到WAF/Cloudflare探针页面，HTTP请求被拦截，自动切换到WebView模式重试',
            );

            if (await _ensureWebViewRuntimeAvailable()) {
              try {
                final htmlContent = await _readWebPage(
                  source,
                  analyzeUrl,
                  analyzeUrl.getUrl(),
                  requestHeaders,
                  cancelToken: requestContext?.cancelToken,
                );

                if (htmlContent != null && htmlContent.isNotEmpty) {
                  if (source.enabledCookieJar) {
                    final extractedCookies =
                        WebViewFactory.instance.lastExtractedCookies;
                    if (extractedCookies != null &&
                        extractedCookies.isNotEmpty) {
                      try {
                        await _httpClient.saveCookiesFromWebView(
                          analyzeUrl.getUrl(),
                          extractedCookies,
                        );
                      } catch (_) {}
                    }
                  }

                  final mockRequest = RequestOptions(path: analyzeUrl.getUrl());
                  final mockResponse = Response(
                    requestOptions: mockRequest,
                    statusCode: 200,
                    statusMessage: 'OK',
                    data: htmlContent,
                  );
                  networkResponse = NetworkStrResponse.fromResponse(
                    mockResponse,
                  );

                  DiagnosticLogger.log(
                    DiagnosticLogger.bookSourceEngine,
                    '✓ WebView回退成功，内容长度: ${htmlContent.length}',
                  );
                }
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'WebView回退失败: $e',
                  error: e,
                );
              }
            }
          }
        }
      }

      // 对齐 Kotlin: 每次请求后执行 loginCheckJs（允许脚本解密/重组响应）
      networkResponse = await _executeLoginCheckJsIfNeeded(
        source: source,
        response: networkResponse,
        requestUrl: analyzeUrl.getUrl(),
        phaseLabel: '目录',
      );

      _logApiEnvelopeIfPresent('目录', networkResponse);
      if (!networkResponse.isSuccess) {
        final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
          source: source,
          operation: '获取目录失败',
          antiBotError: networkResponse.antiBotError,
          fallbackError: networkResponse.error,
          requestUrl: tocUrl,
          responseUrl: networkResponse.url,
        );
        if (needsLogin != null) {
          throw needsLogin;
        }

        // 根据状态码提供更友好的错误提示
        final statusCode = networkResponse.statusCode;
        String errorMsg;

        if (statusCode == 404) {
          // 如果目录URL返回404且与书籍URL不同，回退到书籍URL重试一次
          if (allowFallback && tocUrl != effectiveBook.bookUrl) {
            DiagnosticLogger.logWarning(
              DiagnosticLogger.bookSourceEngine,
              '目录请求404，尝试回退到书籍URL重新获取目录',
              details: {
                '目录URL': DiagnosticLogger.truncate(tocUrl),
                '书籍URL': DiagnosticLogger.truncate(effectiveBook.bookUrl),
              },
            );
            final fallback = await getBookChapters(
              source,
              effectiveBook.copyWith(tocUrl: effectiveBook.bookUrl),
              allowFallback: false,
              requestContext: requestContext,
              maxTocPages: maxTocPages,
            );
            if (effectiveBook.bookUrl != book.bookUrl) {
              _recordTocEvidence(source, book, fallback, requestContext);
            }
            return fallback;
          }
          errorMsg = '书源地址失效(404)，请尝试更新书源或使用其他书源';
        } else if (statusCode >= 500 && statusCode < 600) {
          errorMsg = '服务器错误($statusCode)，请稍后重试或联系书源维护者';
        } else if (statusCode == 403) {
          errorMsg = '访问被拒绝(403)，可能需要特殊权限或已被反爬虫拦截';
        } else if (networkResponse.error != null &&
            networkResponse.error!.isNotEmpty) {
          errorMsg = networkResponse.error!;
        } else {
          errorMsg = 'HTTP错误($statusCode)';
        }

        throw BookSourceNetworkException(
          message: '获取目录失败: $errorMsg',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: networkResponse.statusCode,
          requestUrl: tocUrl,
        );
      }

      final apiBusinessError = _detectApiBusinessError(networkResponse);
      if (apiBusinessError != null) {
        _throwBusinessError(
          error: apiBusinessError,
          source: source,
          response: networkResponse,
          operationName: '获取目录失败',
        );
      }

      // 对齐 Kotlin: 仅在规则依赖 result/src 时，才在目录响应后执行 preUpdateJs 二次预处理
      // 这样既兼容“响应改写”书源，也避免大多数 preUpdateJs 被重复执行。
      var tocResponseForParse = networkResponse;
      final preUpdateJs = source.ruleToc?.preUpdateJs;
      final tocBody = networkResponse.body ?? '';
      if (shouldRunResponsePreUpdate &&
          preUpdateJs != null &&
          preUpdateJs.isNotEmpty &&
          tocBody.isNotEmpty) {
        try {
          final jsRule =
              preUpdateJs.startsWith('@js:') || preUpdateJs.startsWith('<js>')
              ? preUpdateJs
              : '@js:$preUpdateJs';
          final processed = await _ruleAnalyzer.analyze(
            jsRule,
            tocBody,
            baseUrl: networkResponse.url,
            context: {
              'book': effectiveBook.toJson(),
              'source': source.toRuleJson(),
            },
          );
          final processedBody = processed?.toString() ?? '';
          if (processedBody.isNotEmpty && processedBody != tocBody) {
            tocResponseForParse = NetworkStrResponse(
              raw: networkResponse.raw,
              body: processedBody,
              errorMessage: networkResponse.errorMessage,
              antiBotError: networkResponse.antiBotError,
              updatedVariableStore: networkResponse.updatedVariableStore,
              usedWebView: networkResponse.usedWebView,
            );
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              'preUpdateJs 执行完成，目录内容已更新：${tocBody.length} -> ${processedBody.length}',
            );
          }
        } catch (e) {
          if (requestContext?.isCancelled == true) rethrow;
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'preUpdateJs 执行失败（忽略继续解析）：$e',
          );
        }
      }

      // 解析章节列表
      final chapters = await _ruleAnalyzer.withCancelToken(
        requestContext?.cancelToken,
        () => _parseChapters(
          source,
          tocResponseForParse,
          effectiveBook.bookUrl,
          book: effectiveBook,
          maxPages: maxTocPages.clamp(1, 1000).toInt(),
          requestContext: requestContext,
          context: {'book': effectiveBook.toJson()},
          currentTocRequest: tocUrl,
        ),
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '找到 ${chapters.length} 个章节',
      );

      if (chapters.isEmpty) {
        throw BookSourceParseException(
          message: '目录解析为空，请检查目录规则或登录状态',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          phase: 'toc',
          rule: source.ruleToc?.chapterList,
        );
      }

      // 对齐 Kotlin: 执行 formatJs 格式化章节标题
      // formatJs 在章节列表完成后执行，可访问 index、chapter、title、gInt 变量
      final formatJs = source.ruleToc?.formatJs;
      if (formatJs != null && formatJs.isNotEmpty && chapters.isNotEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '执行 formatJs 格式化章节标题...',
        );

        // gInt 是一个全局计数器，在所有章节间共享
        int gInt = 0;

        for (int i = 0; i < chapters.length; i++) {
          try {
            final chapter = chapters[i];
            final jsContext = <String, dynamic>{
              'index': i,
              'chapter': {
                'title': chapter.title,
                'url': chapter.url,
                'index': chapter.index,
                'isVolume': chapter.isVolume,
                'isVip': chapter.isVip,
                'isPay': chapter.isPay,
              },
              'title': chapter.title,
              'gInt': gInt,
            };

            // formatJs 可能不带 @js: 前缀，需要包装
            final jsRule =
                formatJs.startsWith('@js:') || formatJs.startsWith('<js>')
                ? formatJs
                : '@js:$formatJs';

            final result = await _ruleAnalyzer.analyze(
              jsRule,
              chapter.title,
              baseUrl: effectiveBook.bookUrl,
              context: jsContext,
            );

            if (result != null && result.toString().isNotEmpty) {
              // 更新章节标题
              final title = BookChapter.titleWithFallback(result.toString(), i);
              chapters[i] = chapter.copyWith(
                title: title,
                url: chapter.isVolume && chapter.url.startsWith(chapter.title)
                    ? '$title$i'
                    : null,
              );
            }

            // 更新 gInt（JS 代码可能会修改它）
            // 注意：简单实现，不支持 JS 修改 gInt 后回传
            gInt++;
          } catch (e) {
            if (requestContext?.isCancelled == true ||
                (e is DioException && CancelToken.isCancel(e))) {
              rethrow;
            }
            DiagnosticLogger.logWarning(
              DiagnosticLogger.bookSourceEngine,
              'formatJs 执行失败 (章节$i): $e',
            );
            // 失败时保持原标题，继续处理其他章节
          }
        }

        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'formatJs 执行完成',
        );
      }

      _recordTocEvidence(source, book, chapters, requestContext);
      return chapters;
    } catch (e) {
      final failure = _evidenceFailure(e, requestContext);
      if (failure != null) {
        SourceEvidence.instance.recordToc(
          source,
          book.bookUrl,
          failure: failure,
        );
      }
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '获取目录失败 [${source.bookSourceName}] ${book.name}: ${DiagnosticLogger.truncate(book.bookUrl)}',
        error: e,
      );
      if (e is BookSourceException ||
          e is NeedsLoginException ||
          requestContext?.isCancelled == true ||
          (e is DioException && CancelToken.isCancel(e))) {
        rethrow;
      }
      throw BookSourceNetworkException(
        message: '获取目录失败: $e',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        requestUrl: book.tocUrl,
        cause: e,
      );
    }
  }

  /// 获取章节内容
  ///
  /// [book] 书籍对象，用于注入JS上下文（可选）
  /// [nextChapterUrl] 下一章节URL，用于多页内容边界检测（可选）
  /// [requestContext] 请求上下文，用于变量隔离（推荐）
  Future<String> getChapterContent(
    BookSource source,
    BookChapter chapter, {
    Book? book,
    String? nextChapterUrl,
    BookSourceRequestContext? requestContext,
  }) async {
    try {
      // ❌ 不要在这里清除变量！
      // 章节内容 URL 可能包含变量占位符（如 {{comic_id}}、{{chapter_newid}}）
      // 这些变量在 GetBookInfo 或 GetChapterList 阶段存储，需要在这里使用。
      // 如果清除变量，会导致章节内容 URL 中的参数为空。
      // _ruleAnalyzer.clearVariables();

      DiagnosticLogger.logPhase(
        DiagnosticLogger.bookSourceEngine,
        '获取章节内容',
        details: {
          '书源': source.bookSourceName,
          '章节': chapter.title,
          '章节索引': chapter.index,
          'URL': DiagnosticLogger.truncate(chapter.url),
        },
      );

      // 无独立链接的卷头只显示卷简介，不将内部标识当成正文或请求地址。
      if (chapter.isVolume && chapter.url.startsWith(chapter.title)) {
        return chapter.tag ?? '';
      }

      // 对齐 legado Android：正文规则为空时，直接返回章节链接
      final contentRule = source.ruleContent;
      if (contentRule == null ||
          contentRule.content == null ||
          contentRule.content!.isEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '正文规则为空，直接返回章节链接: ${DiagnosticLogger.truncate(chapter.url)}',
        );
        return chapter.url;
      }

      // 使用AnalyzeUrl解析章节URL，检查是否需要WebView
      // 对齐 Android: getContentAwait 使用 book.tocUrl 作为 baseUrl
      final analyzeUrl = AnalyzeUrl(
        originalUrl: chapter.url,
        baseUrl: book?.tocUrl.isNotEmpty == true
            ? book!.tocUrl
            : (book?.bookUrl.isNotEmpty == true
                  ? book!.bookUrl
                  : source.bookSourceUrl),
        ruleAnalyzer: _ruleAnalyzer,
        requestContext: requestContext,
        bookSource: source, // 传入书源，支持 source.getKey() 等 JS 调用
        book: book,
        chapter: chapter,
      );
      await analyzeUrl.init();

      final headers = await _resolveHeaders(
        source,
        requestUrl: analyzeUrl.getUrl(),
      );
      final requestHeaders = <String, String>{};
      if (headers != null) {
        requestHeaders.addAll(headers);
      }
      if (analyzeUrl.getHeaders() != null) {
        requestHeaders.addAll(analyzeUrl.getHeaders()!);
      }

      final useWebView = await _useWebView(source, analyzeUrl, requestHeaders);
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '📡 发送请求[章节内容]: ${useWebView ? "WebView模式" : "HTTP模式"} | URL: ${analyzeUrl.getUrl().length > 80 ? "${analyzeUrl.getUrl().substring(0, 80)}..." : analyzeUrl.getUrl()}',
      );
      if (useWebView) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '根据书源规则或网络设置使用 WebView',
        );
      }
      final requestStartTime = DateTime.now();

      late NetworkStrResponse networkResponse;

      if (useWebView) {
        // 检查 WebView 平台是否可用
        if (!await _ensureWebViewRuntimeAvailable()) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'WebView 平台不可用（可能在测试环境中），无法获取章节内容',
          );
          throw BookSourcePlatformException(
            message: 'WebView 平台不可用：书源需要 JavaScript 渲染，但当前环境不支持',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            missingCapability: 'WebView',
          );
        }

        // 使用 HeadlessWebView 获取页面
        try {
          final webJs = analyzeUrl.getWebJs();
          final plainChapter =
              BookType.isText(source.bookSourceType) &&
              !chapter.isVolume &&
              !chapter.isVip &&
              !chapter.isPay &&
              (webJs == null || webJs.isEmpty) &&
              [
                contentRule.webJs,
                contentRule.nextContentUrl,
                contentRule.sourceRegex,
                contentRule.title,
                contentRule.replaceRegex,
                source.loginCheckJs,
                contentRule.payAction,
                contentRule.imageDecode,
              ].every((rule) => rule == null || rule.isEmpty);
          final htmlContent = await _readWebPage(
            source,
            analyzeUrl,
            analyzeUrl.getUrl(),
            requestHeaders,
            cancelToken: requestContext?.cancelToken,
            chapterContentRule: plainChapter ? contentRule.content : null,
          );

          // 如果有 webJs，执行 JavaScript（失败忽略，不影响主流程）
          if (webJs != null && webJs.isNotEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '执行 webJs: ${webJs.length}字符',
            );
            try {
              final jsResult = await WebViewFactory.instance.evaluateJavaScript(
                url: analyzeUrl.getUrl(),
                js: webJs,
                headers: requestHeaders.isNotEmpty ? requestHeaders : null,
                timeout: kWebViewJsExecuteTimeout,
                cancelToken: requestContext?.cancelToken,
              );
              final jsResultStr = jsResult?.toString();
              final preview = jsResultStr == null
                  ? 'null'
                  : jsResultStr.substring(
                      0,
                      jsResultStr.length > 100 ? 100 : jsResultStr.length,
                    );
              DiagnosticLogger.log(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行成功，返回: $preview',
              );
            } catch (e) {
              if (requestContext?.isCancelled == true) rethrow;
              DiagnosticLogger.logError(
                DiagnosticLogger.bookSourceEngine,
                'webJs 执行失败（忽略）',
                error: e,
              );
            }
          }

          if (htmlContent == null || htmlContent.isEmpty) {
            throw BookSourceNetworkException(
              message: 'WebView返回空内容',
              bookSourceName: source.bookSourceName,
              bookSourceUrl: source.bookSourceUrl,
            );
          }

          final mockRequest = RequestOptions(path: analyzeUrl.getUrl());
          final mockResponse = Response(
            requestOptions: mockRequest,
            statusCode: 200,
            statusMessage: 'OK',
            data: htmlContent,
          );
          networkResponse = NetworkStrResponse.fromResponse(mockResponse);

          // 同步WebView提取的Cookies到HTTP客户端（仅当启用Cookie管理时）
          if (source.enabledCookieJar) {
            final extractedCookies =
                WebViewFactory.instance.lastExtractedCookies;
            if (extractedCookies != null && extractedCookies.isNotEmpty) {
              try {
                await _httpClient.saveCookiesFromWebView(
                  analyzeUrl.getUrl(),
                  extractedCookies,
                );
                DiagnosticLogger.log(
                  DiagnosticLogger.bookSourceEngine,
                  '✓ 已同步WebView的Cookies到HTTP客户端',
                );
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'Cookie同步失败（忽略）: $e',
                  error: e,
                );
              }
            }
          }

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取完成，耗时: ${requestDuration.inMilliseconds}ms',
          );
        } catch (e) {
          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.logError(
            DiagnosticLogger.bookSourceEngine,
            'WebView获取失败（耗时${requestDuration.inMilliseconds}ms）: $e',
            error: e,
          );
          rethrow;
        }
      } else {
        // data: URL 属于书源“内部协议”，不走 HTTP，直接解码为响应体交给规则解析
        if (_isDataUrl(analyzeUrl.getUrl())) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '检测到 data: URL，跳过网络请求，直接解码 (${DiagnosticLogger.truncate(analyzeUrl.getUrl())})',
          );
          networkResponse = _buildDataUrlResponse(
            analyzeUrl.getUrl(),
            encodeBytesAsHex: analyzeUrl.hasResponseType(),
          );
        } else {
          // 使用传统HTTP请求
          final response = await _readHttpPage(
            source,
            analyzeUrl,
            analyzeUrl.getUrl(),
            requestHeaders,
            cancelToken: requestContext?.cancelToken,
          );

          final requestDuration = DateTime.now().difference(requestStartTime);
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'HTTP请求完成，耗时: ${requestDuration.inMilliseconds}ms',
          );

          networkResponse = NetworkStrResponse.fromResponse(
            response,
            encodeBytesAsHex: analyzeUrl.hasResponseType(),
          );

          // 检测 WAF 探针页面，自动切换到 WebView 模式重试
          final responseBody = networkResponse.body ?? '';
          if (!source.useProxy && _isWafChallengePage(responseBody)) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '🔄 [FALLBACK] 检测到WAF/Cloudflare探针页面，HTTP请求被拦截，自动切换到WebView模式重试',
            );

            if (await _ensureWebViewRuntimeAvailable()) {
              try {
                final htmlContent = await _readWebPage(
                  source,
                  analyzeUrl,
                  analyzeUrl.getUrl(),
                  requestHeaders,
                  cancelToken: requestContext?.cancelToken,
                );

                if (htmlContent != null && htmlContent.isNotEmpty) {
                  if (source.enabledCookieJar) {
                    final extractedCookies =
                        WebViewFactory.instance.lastExtractedCookies;
                    if (extractedCookies != null &&
                        extractedCookies.isNotEmpty) {
                      try {
                        await _httpClient.saveCookiesFromWebView(
                          analyzeUrl.getUrl(),
                          extractedCookies,
                        );
                      } catch (_) {}
                    }
                  }

                  final mockRequest = RequestOptions(path: analyzeUrl.getUrl());
                  final mockResponse = Response(
                    requestOptions: mockRequest,
                    statusCode: 200,
                    statusMessage: 'OK',
                    data: htmlContent,
                  );
                  networkResponse = NetworkStrResponse.fromResponse(
                    mockResponse,
                  );

                  DiagnosticLogger.log(
                    DiagnosticLogger.bookSourceEngine,
                    '✓ WebView回退成功，内容长度: ${htmlContent.length}',
                  );
                }
              } catch (e) {
                DiagnosticLogger.logError(
                  DiagnosticLogger.bookSourceEngine,
                  'WebView回退失败: $e',
                  error: e,
                );
              }
            }
          }
        }
      }

      networkResponse = await _executeLoginCheckJsIfNeeded(
        source: source,
        response: networkResponse,
        requestUrl: analyzeUrl.getUrl(),
        phaseLabel: '章节内容',
      );

      _logApiEnvelopeIfPresent('章节内容', networkResponse);
      if (!networkResponse.isSuccess) {
        final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
          source: source,
          operation: '获取章节内容失败',
          antiBotError: networkResponse.antiBotError,
          fallbackError: networkResponse.error,
          requestUrl: analyzeUrl.getUrl(),
          responseUrl: networkResponse.url,
        );
        if (needsLogin != null) {
          throw needsLogin;
        }

        throw BookSourceNetworkException(
          message: '获取章节内容失败: ${networkResponse.error}',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          statusCode: networkResponse.statusCode,
          requestUrl: chapter.url,
        );
      }

      // === 预处理阶段 ===
      String processedBody = networkResponse.body ?? '';

      // 构建 JS 上下文（book/chapter/nextChapterUrl）
      final jsContext = _buildJsContext(
        book: book,
        chapter: chapter,
        nextChapterUrl: nextChapterUrl,
      );

      // 1. 执行 webJs 预处理（在规则解析前执行JS代码修改响应体）
      final webJs = source.ruleContent?.webJs;
      if (webJs != null && webJs.isNotEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '执行 webJs 预处理...',
        );
        try {
          final jsResult = await _ruleAnalyzer.analyze(
            '@js:$webJs',
            processedBody,
            baseUrl: chapter.url,
            context: _mergeAnalyzeContext(source: source, context: jsContext),
          );
          if (jsResult is String && jsResult.isNotEmpty) {
            processedBody = jsResult;
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              'webJs 执行成功，处理后内容长度: ${processedBody.length}',
            );
          }
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'webJs 执行失败（忽略）: $e',
          );
        }
      }

      // 2. 执行 sourceRegex 预处理（对原始HTML进行正则替换）
      final sourceRegex = source.ruleContent?.sourceRegex;
      if (sourceRegex != null && sourceRegex.isNotEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '执行 sourceRegex 预处理...',
        );
        try {
          // 格式: regex###replacement 或单纯 regex（替换为空）
          final parts = sourceRegex.split('###');
          final pattern = parts[0];
          final replacement = parts.length > 1 ? parts[1] : '';
          processedBody = processedBody.replaceAll(
            RegExp(pattern),
            replacement,
          );
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'sourceRegex 执行成功，处理后内容长度: ${processedBody.length}',
          );
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'sourceRegex 执行失败（忽略）: $e',
          );
        }
      }

      // 更新 networkResponse 以使用处理后的内容
      if (processedBody != (networkResponse.body ?? '')) {
        final mockRequest = RequestOptions(path: chapter.url);
        final mockResponse = Response(
          requestOptions: mockRequest,
          statusCode: networkResponse.statusCode,
          statusMessage: networkResponse.statusMessage,
          data: processedBody,
        );
        networkResponse = NetworkStrResponse.fromResponse(mockResponse);
      }

      // 解析章节内容（传递上下文和下一章URL）
      final content = await _parseChapterContent(
        source,
        networkResponse,
        chapter.url,
        nextChapterUrl: nextChapterUrl,
        book: book,
        chapter: chapter,
        requestContext: requestContext,
        jsContext: jsContext,
      );
      // 与 Legado 一致：正文规则提取到任何非空内容（包括付费章节的预览片段）
      // 都可以显示；只有整章为空时才报解析错误，不设置最小长度。
      if (content.trim().isEmpty && !chapter.isVolume) {
        throw BookSourceParseException(
          message: '正文规则未提取到可读内容',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          phase: 'content',
          rule: contentRule.content,
        );
      }
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '章节内容获取成功: ${content.length} 字符',
      );

      if (!chapter.isVolume &&
          requestContext?.isCancelled != true &&
          requestContext?.isTimedOut != true) {
        SourceEvidence.instance.recordContent(
          source,
          book?.bookUrl ?? chapter.bookUrl,
          chapter.url,
          failure: ChapterBodyIssue.detect(
            source.bookSourceType,
            chapter.url,
            content,
          )?.reason,
        );
      }
      return content;
    } catch (e) {
      final failure = _evidenceFailure(e, requestContext);
      if (!chapter.isVolume && failure != null) {
        SourceEvidence.instance.recordContent(
          source,
          book?.bookUrl ?? chapter.bookUrl,
          chapter.url,
          failure: failure,
        );
      }
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '获取章节内容失败 [${source.bookSourceName}] ${chapter.title}: ${DiagnosticLogger.truncate(chapter.url)}',
        error: e,
      );
      rethrow;
    }
  }

  static void _recordTocEvidence(
    BookSource source,
    Book book,
    List<BookChapter> chapters,
    BookSourceRequestContext? context,
  ) {
    if (context?.isCancelled == true || context?.isTimedOut == true) return;
    final valid = chapters.any(
      (chapter) =>
          !chapter.isVolume &&
          chapter.title.trim().isNotEmpty &&
          chapter.url.trim().isNotEmpty,
    );
    SourceEvidence.instance.recordToc(
      source,
      book.bookUrl,
      failure: valid ? null : '解析失败',
    );
  }

  static String? _evidenceFailure(
    Object error,
    BookSourceRequestContext? context,
  ) {
    if (context?.isCancelled == true ||
        (error is DioException && CancelToken.isCancel(error))) {
      return null;
    }
    if (error is NeedsLoginException) return '需登录';
    if (error is TimeoutException || context?.isTimedOut == true) return '请求超时';
    if (error is DioException) {
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '请求超时',
        _ => error.response?.statusCode == 401 ? '需登录' : '网络错误',
      };
    }
    if (error is BookSourceParseException ||
        error is BookSourceTocPageLimitException) {
      return '解析失败';
    }
    if (error is BookSourceConfigException) return '配置错误';
    if (error is BookSourceNetworkException) {
      return error.statusCode == 401 ? '需登录' : '网络错误';
    }
    return '请求失败';
  }

  /// 解析请求头
  /// 支持非标准JSON（单引号、无引号键名等）
  Map<String, String>? _parseHeaders(String? headerString) {
    if (headerString == null || headerString.isEmpty) {
      return null;
    }

    final headers = LenientJsonDecoder.decodeMap(headerString);
    if (headers == null) {
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '头部解析失败: ${_sanitizeHeaderStringForLog(headerString)}',
      );
      return null;
    }
    return headers.map((k, v) => MapEntry(k, v.toString()));
  }

  /// 解析并构建请求头（支持 @js: 动态头部）
  Future<Map<String, String>?> _resolveHeaders(
    BookSource source, {
    String? requestUrl,
    Map<String, dynamic>? context,
  }) async {
    final headerString = source.header;
    final trimmed = headerString?.trim() ?? '';
    final baseUrl = (requestUrl != null && requestUrl.isNotEmpty)
        ? _getBaseUrl(requestUrl)
        : _getBaseUrl(source.bookSourceUrl);

    dynamic evaluated = trimmed;
    Map<String, String>? resolved;

    // 1) 处理 @js: / <js> 动态头部
    if (trimmed.isNotEmpty && _isJavaScriptHeader(trimmed)) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '检测到动态头部规则（JS），开始执行: ${_sanitizeHeaderStringForLog(trimmed)}',
      );
      try {
        evaluated = await _ruleAnalyzer.analyze(
          trimmed,
          '',
          baseUrl: baseUrl,
          context: {
            // 注入 source，支持少量书源在 header 中调用 source.getVariable()/getLoginHeader()
            'source': {
              'bookSourceUrl': source.bookSourceUrl,
              'bookSourceName': source.bookSourceName,
            },
            if (context != null) ...context,
          },
        );
      } catch (e, stackTrace) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          '头部JS执行失败 [${source.bookSourceName}]',
          error: e,
          stackTrace: stackTrace,
        );
        resolved = null;
      }
    } else if (trimmed.isNotEmpty) {
      // 2) 静态头部
      resolved = _parseHeaders(trimmed);
    }

    // 2) 将 JS 结果统一转为 Map<String, String>
    if (trimmed.isNotEmpty && _isJavaScriptHeader(trimmed)) {
      if (evaluated is Map) {
        resolved = evaluated.map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        );
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '动态头部执行结果(Map)，key=${resolved.keys.join(", ")}',
        );
      } else if (evaluated != null) {
        resolved = _parseHeaders(evaluated.toString());
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '动态头部执行结果(String)，解析${resolved == null ? "失败" : "成功"}，内容: ${_sanitizeHeaderStringForLog(evaluated.toString())}',
        );
      }
    }

    // 3) 统一附加登录头（与 Android getHeaderMap(true) 行为对齐）
    final merged = await SourceAuthHeaderResolver.mergeWithLoginHeader(
      sourceUrl: source.bookSourceUrl,
      baseHeaders: resolved,
    );
    return merged.isEmpty ? null : merged;
  }

  bool _isJavaScriptHeader(String headerString) {
    final trimmed = headerString.trimLeft();
    return trimmed.startsWith('@js:') ||
        (trimmed.startsWith('<js>') && trimmed.endsWith('</js>'));
  }

  String _sanitizeHeaderStringForLog(String text) {
    var sanitized = text;

    // JSON 形式："Authorization":"xxx"
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'("Authorization"\s*:\s*")[^"]*(")', caseSensitive: false),
      (m) => '${m.group(1)}***${m.group(2)}',
    );
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'("Cookie"\s*:\s*")[^"]*(")', caseSensitive: false),
      (m) => '${m.group(1)}***${m.group(2)}',
    );

    // JS 对象形式：'Authorization': 'xxx'
    sanitized = sanitized.replaceAllMapped(
      RegExp(r"('Authorization'\s*:\s*')[^']*(')", caseSensitive: false),
      (m) => "${m.group(1)}***${m.group(2)}",
    );
    sanitized = sanitized.replaceAllMapped(
      RegExp(r"('Cookie'\s*:\s*')[^']*(')", caseSensitive: false),
      (m) => "${m.group(1)}***${m.group(2)}",
    );

    // 头部行形式：Authorization: xxx
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'(Authorization\s*:\s*)([^\r\n,}]+)', caseSensitive: false),
      (m) => '${m.group(1)}***',
    );
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'(Cookie\s*:\s*)([^\r\n,}]+)', caseSensitive: false),
      (m) => '${m.group(1)}***',
    );

    return DiagnosticLogger.truncate(sanitized, maxLength: 400);
  }

  String _formatHeadersForLog(Map<String, String> headers) {
    if (headers.isEmpty) return '无';

    bool isSensitiveKey(String key) {
      final k = key.toLowerCase();
      return k == 'authorization' ||
          k == 'cookie' ||
          k == 'set-cookie' ||
          k.endsWith('token') ||
          k.contains('auth');
    }

    final entries = headers.entries.toList();
    final maxEntries = 12;
    final shown = entries.take(maxEntries);

    final parts = <String>[];
    for (final e in shown) {
      final key = e.key;
      final value = e.value.trim();
      if (isSensitiveKey(key)) {
        parts.add('$key=<已设置,len=${value.length}>');
      } else {
        parts.add('$key=${DiagnosticLogger.truncate(value, maxLength: 60)}');
      }
    }

    final suffix = entries.length > maxEntries ? '…(共${entries.length}项)' : '';
    return '${parts.join(', ')}$suffix';
  }

  void _logApiEnvelopeIfPresent(String phase, NetworkStrResponse response) {
    final body = response.body;
    if (body == null || body.isEmpty) return;

    // 仅对较小响应做 JSON 业务字段探测，避免解析大文本影响性能
    if (body.length > 20000) return;

    final trimmed = body.trimLeft();
    if (!trimmed.startsWith('{')) return;

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return;

      final code = decoded['code'];
      final msg = decoded['msg'];
      final data = decoded['data'];

      if (code == null && msg == null) return;

      int? dataLen;
      if (data is List) dataLen = data.length;

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '[$phase] 响应业务字段: code=$code, msg=${msg == null ? "null" : DiagnosticLogger.truncate(msg.toString(), maxLength: 120)}, dataType=${data?.runtimeType}, dataLen=${dataLen ?? "-"}',
      );
    } catch (_) {
      // 不是标准 JSON，忽略
    }
  }

  /// 检测"HTTP 成功但业务失败"的 API 包装错误
  ///
  /// 常见于 JSON API：HTTP 200，但返回 `{code: 4005, msg: "认证失败", data: []}`。
  /// 这种情况下继续按规则解析会得到空字段/空目录，最终在 UI 层表现为"找不到目录"等误导性错误。
  ///
  /// 返回值：
  /// - `null`：未检测到明确的业务失败
  /// - 非空 [_ApiBusinessError]：业务失败信息（包含 code 和 message）
  _ApiBusinessError? _detectApiBusinessError(NetworkStrResponse response) {
    final body = response.body;
    if (body == null || body.isEmpty) return null;
    // 避免解析超大正文影响性能
    if (body.length > 20000) return null;

    final decoded = LenientJsonDecoder.decode(body);
    if (decoded is! Map) return null;

    final rawCode = decoded['code'];
    int? code;
    if (rawCode is int) {
      code = rawCode;
    } else if (rawCode is String) {
      code = int.tryParse(rawCode.trim());
    }
    if (code == null) return null;

    // 常见成功码：0/1/200（不同书源差异很大，保持保守）
    const successCodes = {0, 1, 200};
    if (successCodes.contains(code)) return null;

    final msg =
        (decoded['msg'] ??
                decoded['message'] ??
                decoded['error'] ??
                decoded['error_msg'])
            ?.toString()
            .trim();

    final data = decoded['data'];
    final dataCode = data is Map ? data['code']?.toString().trim() : null;
    final dataErrors = data is Map && data['errors'] is List
        ? (data['errors'] as List)
        : const [];

    String? validationDetail;
    if (dataErrors.isNotEmpty) {
      final firstError = dataErrors.first;
      if (firstError is Map) {
        final field = firstError['field']?.toString().trim();
        final message = firstError['message']?.toString().trim();
        if (field != null &&
            field.isNotEmpty &&
            message != null &&
            message.isNotEmpty) {
          validationDetail = '$field: $message';
        } else {
          validationDetail = message?.isNotEmpty == true
              ? message
              : firstError.toString();
        }
      } else {
        validationDetail = firstError.toString();
      }
    }

    // 兼容参数校验失败场景（如 code=422 + data.code=invalid_param），即使 data 非空也应视为业务失败
    final isValidationLike =
        (msg?.contains('Validation Failed') ?? false) ||
        ((dataCode?.toLowerCase() ?? '') == 'invalid_param') ||
        dataErrors.isNotEmpty;
    if (code >= 400 && code < 500 && isValidationLike) {
      final mergedMsg = [
        msg,
        validationDetail,
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join('; ');
      return _ApiBusinessError(
        code: code,
        message: mergedMsg.isNotEmpty ? mergedMsg : '请求参数非法',
      );
    }

    final bool dataEmpty =
        data == null ||
        (data is List && data.isEmpty) ||
        (data is Map && data.isEmpty) ||
        (data is String && data.trim().isEmpty);

    // 仅在 data 为空时认为是"业务失败"，避免误伤"非 0/200 但仍有数据"的接口
    if (!dataEmpty) return null;

    return _ApiBusinessError(code: code, message: msg ?? '业务请求失败');
  }

  /// 判断业务错误码是否表示认证/授权失败
  ///
  /// 常见认证失败错误码：
  /// - 4005: 猫眼看书等 API 的认证失败
  /// - 401, 403: 标准 HTTP 认证错误码（有些 API 会在业务层返回）
  /// - 1001, 1002, 1003: 常见自定义认证失败码
  /// - 10001: 部分 API 的 token 过期码
  bool _isAuthenticationError(int code) {
    // 精确匹配已知的认证失败码
    const authErrorCodes = {
      401, // Unauthorized
      403, // Forbidden
      1001, // 常见自定义：未登录
      1002, // 常见自定义：token 无效
      1003, // 常见自定义：token 过期
      4005, // 猫眼看书：认证失败
      10001, // 部分 API：token 过期
    };
    if (authErrorCodes.contains(code)) return true;

    // 4000-4099 范围通常为认证/授权相关错误
    if (code >= 4000 && code < 4100) return true;

    return false;
  }

  /// 根据业务错误抛出适当的异常
  ///
  /// 对于认证类错误抛出 [NeedsLoginException]，其他错误抛出 [BookSourceNetworkException]
  Never _throwBusinessError({
    required _ApiBusinessError error,
    required BookSource source,
    required NetworkStrResponse response,
    required String operationName,
  }) {
    if (_isAuthenticationError(error.code)) {
      throw NeedsLoginException.tokenExpired(
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        authErrorCode: error.code,
        authErrorMessage: error.message,
        loginUrl: source.loginUrl,
        message: '$operationName: ${error.message} (code=${error.code})',
      );
    }

    throw BookSourceNetworkException(
      message: '$operationName: ${error.message} (code=${error.code})',
      bookSourceName: source.bookSourceName,
      bookSourceUrl: source.bookSourceUrl,
      statusCode: response.statusCode,
      requestUrl: response.url,
    );
  }

  /// 请求完成后执行 loginCheckJs（对齐 Kotlin: 每次请求后都可执行）
  ///
  /// 脚本失败交给请求方处理，避免将未验证的响应继续解析为正文。
  Future<NetworkStrResponse> _executeLoginCheckJsIfNeeded({
    required BookSource source,
    required NetworkStrResponse response,
    required String requestUrl,
    required String phaseLabel,
  }) async {
    final loginCheckJs = source.loginCheckJs;
    if (loginCheckJs == null ||
        loginCheckJs.trim().isEmpty ||
        !response.isSuccess ||
        response.body == null ||
        response.body!.isEmpty) {
      return response;
    }

    try {
      final processed = await _antiBotHandler.executeLoginCheckJs(
        source: source,
        response: response,
        requestUrl: requestUrl,
      );
      if (processed.body != response.body) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '$phaseLabel loginCheckJs 执行完成，响应内容已更新: ${response.body?.length ?? 0} -> ${processed.body?.length ?? 0}',
        );
      }
      return processed;
    } on NeedsLoginException {
      rethrow;
    } catch (e) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '$phaseLabel loginCheckJs 执行失败: $e',
      );
      rethrow;
    }
  }

  /// 在目录请求前执行 preUpdateJs（对齐 Android runPreUpdateJs 语义）
  Future<_TocPreUpdateExecutionResult> _executeTocPreUpdateBeforeRequest({
    required BookSource source,
    required Book book,
    BookSourceRequestContext? requestContext,
  }) async {
    final preUpdateJs = source.ruleToc?.preUpdateJs;
    if (preUpdateJs == null || preUpdateJs.trim().isEmpty) {
      return _TocPreUpdateExecutionResult(effectiveBook: book);
    }

    final shouldRunResponsePreUpdate = _preUpdateNeedsResponseBody(preUpdateJs);
    final jsBody = _extractJsBody(preUpdateJs);
    final wrappedScript =
        '''
(function() {
  var __tocHookFlags = {
    refreshTocUrl: false,
    refreshBookUrl: false,
    reGetBook: false
  };
  var __originRefreshTocUrl = java.refreshTocUrl;
  var __originRefreshBookUrl = java.refreshBookUrl;
  var __originReGetBook = java.reGetBook;

  java.refreshTocUrl = function() {
    __tocHookFlags.refreshTocUrl = true;
    return '';
  };
  java.refreshBookUrl = function() {
    __tocHookFlags.refreshBookUrl = true;
    return '';
  };
  java.reGetBook = function() {
    __tocHookFlags.reGetBook = true;
    return '';
  };

  var __userResult = null;
  try {
    __userResult = (function() {
$jsBody
    })();
  } catch (e) {
    if (typeof console !== 'undefined' && console.log) {
      console.log('[preUpdateJs] 执行异常: ' + e);
    }
  } finally {
    java.refreshTocUrl = __originRefreshTocUrl;
    java.refreshBookUrl = __originRefreshBookUrl;
    java.reGetBook = __originReGetBook;
  }

  var __bookData = (typeof book === 'object' && book) ? book : {};

  return JSON.stringify({
    flags: __tocHookFlags,
    book: __bookData,
    result: __userResult
  });
})()
''';

    Book effectiveBook = book;
    bool shouldRefreshBookInfo = false;

    try {
      final rawResult = await _ruleAnalyzer.analyze(
        '@js:$wrappedScript',
        '',
        baseUrl: book.bookUrl,
        context: {'book': book.toJson(), 'source': source.toRuleJson()},
      );

      final decoded = LenientJsonDecoder.decode(rawResult?.toString() ?? '');
      if (decoded is Map) {
        final resultMap = decoded.map((k, v) => MapEntry(k.toString(), v));

        final flagsMap = _asDynamicMap(resultMap['flags']);
        final bookMap = _asDynamicMap(resultMap['book']);

        final patchedBook = _patchBookByPreUpdateMap(effectiveBook, bookMap);
        if (patchedBook.bookUrl != effectiveBook.bookUrl ||
            patchedBook.tocUrl != effectiveBook.tocUrl) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'preUpdateJs 更新了书籍链接: bookUrl=${DiagnosticLogger.truncate(effectiveBook.bookUrl)} -> ${DiagnosticLogger.truncate(patchedBook.bookUrl)}, tocUrl=${DiagnosticLogger.truncate(effectiveBook.tocUrl)} -> ${DiagnosticLogger.truncate(patchedBook.tocUrl)}',
          );
        }
        effectiveBook = patchedBook;

        final requestedRefreshTocUrl =
            _parseBooleanValue(flagsMap?['refreshTocUrl']?.toString()) ||
            _parseBooleanValue(flagsMap?['refreshBookUrl']?.toString());
        final requestedReGetBook = _parseBooleanValue(
          flagsMap?['reGetBook']?.toString(),
        );

        shouldRefreshBookInfo = requestedRefreshTocUrl || requestedReGetBook;
      }
    } catch (e) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        'preUpdateJs 前置执行失败（忽略继续）: $e',
      );
      return _TocPreUpdateExecutionResult(
        effectiveBook: book,
        shouldRunResponsePreUpdate: shouldRunResponsePreUpdate,
      );
    }

    if (shouldRefreshBookInfo) {
      final refreshBookUrl = effectiveBook.bookUrl.isNotEmpty
          ? effectiveBook.bookUrl
          : book.bookUrl;
      if (refreshBookUrl.isNotEmpty) {
        try {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'preUpdateJs 请求刷新书籍详情以更新目录链接: ${DiagnosticLogger.truncate(refreshBookUrl)}',
          );
          final refreshedBook = await getBookInfo(
            source,
            refreshBookUrl,
            requestContext: requestContext,
          );
          effectiveBook = effectiveBook.copyWith(
            bookUrl: refreshedBook.bookUrl,
            tocUrl: refreshedBook.tocUrl,
            canUpdate: refreshedBook.canUpdate,
            variable: refreshedBook.variable,
          );
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'preUpdateJs 刷新书籍详情失败（忽略，继续使用当前链接）: $e',
          );
        }
      }
    }

    return _TocPreUpdateExecutionResult(
      effectiveBook: effectiveBook,
      shouldRunResponsePreUpdate: shouldRunResponsePreUpdate,
    );
  }

  /// preUpdateJs 是否依赖响应体（result/src）
  bool _preUpdateNeedsResponseBody(String script) {
    final js = _extractJsBody(script);
    return RegExp(r'(^|[^a-zA-Z0-9_])(result|src)\b').hasMatch(js) ||
        RegExp(r'\bres\s*\.\s*body\s*\(').hasMatch(js) ||
        js.contains('java.getStrResponse');
  }

  /// 提取可直接执行的 JS 代码体（去除 `@js:` / `<js>...</js>` 包裹）
  String _extractJsBody(String script) {
    final trimmed = script.trim();
    if (trimmed.startsWith('@js:')) {
      return trimmed.substring(4).trim();
    }
    if (trimmed.startsWith('<js>') && trimmed.endsWith('</js>')) {
      return trimmed.substring(4, trimmed.length - 5).trim();
    }
    return trimmed;
  }

  Map<String, dynamic>? _asDynamicMap(dynamic value) {
    if (value is! Map) return null;
    return value.map((k, v) => MapEntry(k.toString(), v));
  }

  Book _patchBookByPreUpdateMap(Book original, Map<String, dynamic>? patch) {
    if (patch == null || patch.isEmpty) return original;

    final patchedBookUrl =
        _pickNonEmptyString(patch, const ['bookUrl', 'book_url']) ??
        original.bookUrl;
    final patchedTocUrl =
        _pickNonEmptyString(patch, const ['tocUrl', 'toc_url']) ??
        original.tocUrl;
    final patchedCanUpdate = _pickBool(patch, const [
      'canUpdate',
      'can_update',
    ]);
    final hasVariableField = patch.containsKey('variable');

    return original.copyWith(
      bookUrl: patchedBookUrl,
      tocUrl: patchedTocUrl,
      canUpdate: patchedCanUpdate ?? original.canUpdate,
      variable: hasVariableField
          ? patch['variable']?.toString()
          : original.variable,
    );
  }

  String? _pickNonEmptyString(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;
      final str = value.toString().trim();
      if (str.isNotEmpty) {
        return str;
      }
    }
    return null;
  }

  bool? _pickBool(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;
      if (value is bool) {
        return value;
      }
      if (value is num) {
        return value != 0;
      }
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isEmpty) continue;
        return _parseBooleanValue(trimmed);
      }
    }
    return null;
  }

  String _repairTocUrlIfPossible(String tocUrl, String bookUrl) {
    try {
      final novelIdMatch = RegExp(r'/novel/([^/?#]+)').firstMatch(bookUrl);
      final novelId = novelIdMatch?.group(1);
      if (novelId == null || novelId.isEmpty) {
        return tocUrl;
      }

      if (tocUrl.contains('/novel//chapters')) {
        return tocUrl.replaceAll(
          '/novel//chapters',
          '/novel/$novelId/chapters',
        );
      }
      if (tocUrl.endsWith('/novel/chapters')) {
        return tocUrl.replaceAll('/novel/chapters', '/novel/$novelId/chapters');
      }
      return tocUrl;
    } catch (_) {
      return tocUrl;
    }
  }

  /// 尝试通过 ruleBookInfo.init（纯 JS）生成目录 URL
  ///
  /// 用于兜底处理 hashbang（#!/...）类 SPA URL：fragment 不会参与 HTTP 请求，
  /// 直接请求得到的往往是空壳 HTML，需要通过 init JS 动态构建 API tocUrl。
  Future<String?> _tryBuildTocUrlFromPureJsInit(
    BookSource source,
    String bookUrl,
  ) async {
    final bookInfoRule = source.ruleBookInfo;
    final initRule = bookInfoRule?.init;
    final tocRule = bookInfoRule?.tocUrl;
    if (initRule == null ||
        initRule.isEmpty ||
        tocRule == null ||
        tocRule.isEmpty ||
        !_isPureJsInitRule(initRule) ||
        _jsInitNeedsResponseContent(initRule)) {
      return null;
    }

    final baseUrl = _getBaseUrl(bookUrl);
    try {
      final initResult = await _ruleAnalyzer.analyze(
        initRule,
        '',
        baseUrl: baseUrl,
        context: _mergeAnalyzeContext(source: source),
      );
      if (initResult == null) return null;

      final initContent = (initResult is Map || initResult is List)
          ? _sanitizeForJson(initResult)
          : initResult;

      final tocValue = await _ruleAnalyzer.analyze(
        tocRule,
        initContent,
        baseUrl: baseUrl,
        context: _mergeAnalyzeContext(source: source),
      );
      if (tocValue == null) return null;

      final tocUrlStr = tocValue.toString().trim();
      if (tocUrlStr.isEmpty) return null;

      final resolved = _resolveUrl(tocUrlStr, baseUrl);
      if (!resolved.startsWith('http://') && !resolved.startsWith('https://')) {
        return null;
      }
      return resolved;
    } catch (e) {
      return null;
    }
  }

  @visibleForTesting
  Future<String?> tryBuildTocUrlFromPureJsInitForTesting(
    BookSource source,
    String bookUrl,
  ) {
    return _tryBuildTocUrlFromPureJsInit(source, bookUrl);
  }

  /// 粗略判断响应体是否为 JSON
  bool _isLikelyJsonPayload(String content) {
    final trimmed = content.trimLeft();
    return trimmed.startsWith('{') || trimmed.startsWith('[');
  }

  /// 判断规则是否在读取 JSON 字段
  bool _usesJsonFieldRule(String? rule) {
    if (rule == null || rule.isEmpty) return false;
    final normalized = rule.replaceAll(' ', '');
    return normalized.contains(r'$.') || normalized.contains('@json:');
  }

  /// 解析搜索结果
  ///
  /// [maxResults] 最大返回书籍数量，0 表示不限制
  /// [requestContext] 请求上下文，用于变量隔离
  Future<List<SearchBook>> _parseSearchResults(
    BookSource source,
    NetworkStrResponse response,
    String keyword, {
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) {
    return _ruleAnalyzer.withCancelToken(requestContext?.cancelToken, () {
      return _parseSearchResultsInCancellationScope(
        source,
        response,
        keyword,
        maxResults: maxResults,
        requestContext: requestContext,
      );
    });
  }

  Future<List<SearchBook>> _parseSearchResultsInCancellationScope(
    BookSource source,
    NetworkStrResponse response,
    String keyword, {
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    final startTime = DateTime.now();
    final results = <SearchBook>[];

    DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '--- 开始解析搜索结果 ---');
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      'HTML长度: ${response.body?.length ?? 0} 字符',
    );

    if (response.body == null || response.body!.isEmpty) {
      DiagnosticLogger.logWarning(DiagnosticLogger.bookSourceEngine, '响应体为空');
      return results;
    }

    // 检测网站是否返回错误页面，静默跳过
    if (_isWebsiteErrorResponse(response.body!)) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '网站返回错误页面，静默跳过: ${source.bookSourceName}',
      );
      return results;
    }

    try {
      // [对齐 legado Android: BookList.kt:62-81]
      // 检测响应URL是否匹配 bookUrlPattern，若匹配则说明搜索直接返回了详情页
      // 某些书源的搜索会直接跳转到书籍详情页（只有一个结果时）
      if (source.bookUrlPattern != null && source.bookUrlPattern!.isNotEmpty) {
        try {
          final pattern = RegExp(source.bookUrlPattern!);
          if (pattern.hasMatch(response.url)) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '≡链接为详情页: URL匹配bookUrlPattern',
            );
            final detailResult = await _parseSearchResultAsDetailPage(
              source,
              response,
              keyword,
            );
            if (detailResult != null) {
              results.add(detailResult);
              DiagnosticLogger.log(
                DiagnosticLogger.bookSourceEngine,
                '从详情页解析成功: ${detailResult.name} - ${detailResult.author}',
              );
            }
            return results;
          }
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'bookUrlPattern正则解析失败: $e',
          );
        }
      }

      final rule = source.ruleSearch;
      if (rule == null) {
        if (source.bookUrlPattern?.isNotEmpty != true &&
            source.ruleBookInfo != null) {
          final detail = await _parseSearchResultAsDetailPage(
            source,
            response,
            keyword,
          );
          if (detail != null) results.add(detail);
        }
        return results;
      }
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '搜索规则 - bookList: ${DiagnosticLogger.truncate(rule.bookList ?? '')}',
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '搜索规则 - name: ${DiagnosticLogger.truncate(rule.name ?? '')}',
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '搜索规则 - author: ${DiagnosticLogger.truncate(rule.author ?? '')}',
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '搜索规则 - bookUrl: ${DiagnosticLogger.truncate(rule.bookUrl ?? '')}',
      );

      // 获取书籍列表
      // 关键修复：处理 bookList 的 -/+ 前缀标志
      var bookListRule = rule.bookList;
      if (bookListRule == null || bookListRule.isEmpty) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          'bookList规则为空',
        );
        return results;
      }

      bool reverse = false;

      // 检查并处理倒序标志 (-)
      if (bookListRule.startsWith('-')) {
        reverse = true;
        bookListRule = bookListRule.substring(1);
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '检测到倒序标志 (-)，结果将反转',
        );
      }

      // 检查并处理正序标志 (+)
      if (bookListRule.startsWith('+')) {
        bookListRule = bookListRule.substring(1);
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '检测到正序标志 (+)，结果保持原序',
        );
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '执行bookList规则解析...',
      );
      final bookElements = await _ruleAnalyzer.analyze(
        bookListRule,
        response.body!,
        baseUrl: response.url,
        context: _mergeAnalyzeContext(source: source),
      );

      // 处理单元素返回的情况（RuleAnalyzer 在只有一个匹配时返回单个元素而非列表）
      List<dynamic> bookElementsList;
      if (bookElements is List) {
        bookElementsList = bookElements;
      } else if (bookElements != null) {
        // 单个元素，包装成列表
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'bookList返回单个元素，包装为列表: ${bookElements.runtimeType}',
        );
        bookElementsList = [bookElements];
      } else {
        bookElementsList = [];
      }

      // 应用倒序标志（在列表非空时）
      if (reverse && bookElementsList.isNotEmpty) {
        bookElementsList = bookElementsList.reversed.toList();
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '列表已倒序，共 ${bookElementsList.length} 项',
        );
      }

      // JSON 场景下过滤明显无效的标量元素（如 code/msg），避免误触发后续字段解析报错日志
      final shouldFilterInvalidElements =
          _isLikelyJsonPayload(response.body!) &&
          (_usesJsonFieldRule(rule.name) || _usesJsonFieldRule(rule.bookUrl));
      bool hasFilteredInvalidElements = false;
      if (shouldFilterInvalidElements && bookElementsList.isNotEmpty) {
        final originalCount = bookElementsList.length;
        bookElementsList = bookElementsList
            .where((element) => element is Map || element is List)
            .toList();
        final removedCount = originalCount - bookElementsList.length;
        if (removedCount > 0) {
          hasFilteredInvalidElements = true;
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'bookList过滤无效JSON标量: $originalCount -> ${bookElementsList.length} (移除 $removedCount 项)',
          );
        }
      }

      // [对齐 legado Android: BookList.kt:100-108]
      // 当bookList解析结果为空，且未配置bookUrlPattern时，尝试当作详情页解析
      // 这是一种回退机制，处理某些书源搜索直接返回详情页但没有配置bookUrlPattern的情况
      if (bookElementsList.isEmpty) {
        if (hasFilteredInvalidElements) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'bookList仅包含无效元素，返回空结果',
          );
          return results;
        }
        if (source.bookUrlPattern == null || source.bookUrlPattern!.isEmpty) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '└列表为空,按详情页解析（回退模式）',
          );
          final detailResult = await _parseSearchResultAsDetailPage(
            source,
            response,
            keyword,
          );
          if (detailResult != null) {
            results.add(detailResult);
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '从详情页解析成功: ${detailResult.name} - ${detailResult.author}',
            );
          } else {
            DiagnosticLogger.logWarning(
              DiagnosticLogger.bookSourceEngine,
              '详情页解析失败，返回空结果',
            );
          }
          return results;
        } else {
          DiagnosticLogger.logError(
            DiagnosticLogger.bookSourceEngine,
            'bookList解析结果为空',
          );
          return results;
        }
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '找到 ${bookElementsList.length} 个书籍元素',
      );

      // 解析每个书籍
      int successCount = 0;
      int failureCount = 0;

      for (int i = 0; i < bookElementsList.length; i++) {
        // 保存变量快照，保证每一本书解析过程的变量互不干扰
        final variableSnapshot = _ruleAnalyzer.snapshotVariables();
        try {
          final bookElement = bookElementsList[i];
          final jsContext = _buildMutableBookJsContext(bookElement);
          final bookContext = jsContext['book'] as Map<String, dynamic>;
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '解析第 $i 个书籍...',
          );

          // 直接传递 DOM 元素而不是转换为字符串
          // 这样规则解析器可以在 DOM 结构中正确查找元素
          // 对齐 Legado 原版 BookList：先解析 kind，再解析依赖 kind 的 bookUrl。
          final rawName =
              await _extractValueFromElement(
                rule.name,
                bookElement,
                response.url,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawName.isNotEmpty) {
            bookContext['name'] = rawName;
          }

          final rawAuthor =
              await _extractValueFromElement(
                rule.author,
                bookElement,
                response.url,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawAuthor.isNotEmpty) {
            bookContext['author'] = rawAuthor;
          }

          final rawKind = await _extractValueFromElement(
            rule.kind,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawKind != null && rawKind.isNotEmpty) {
            bookContext['kind'] = rawKind;
          }

          final rawWordCount = await _extractValueFromElement(
            rule.wordCount,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawWordCount != null && rawWordCount.isNotEmpty) {
            bookContext['wordCount'] = rawWordCount;
          }

          final rawLastChapter = await _extractValueFromElement(
            rule.lastChapter,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawLastChapter != null && rawLastChapter.isNotEmpty) {
            bookContext['latestChapterTitle'] = rawLastChapter;
          }

          final rawIntro = await _extractValueFromElement(
            rule.intro,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawIntro != null && rawIntro.isNotEmpty) {
            bookContext['intro'] = rawIntro;
          }

          final rawCoverUrl = await _extractValueFromElement(
            rule.coverUrl,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawCoverUrl != null && rawCoverUrl.isNotEmpty) {
            bookContext['coverUrl'] = rawCoverUrl;
          }

          final rawBookUrl =
              await _extractBookUrlFromElementWithFallback(
                rule.bookUrl,
                bookElement,
                response.url,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawBookUrl.isNotEmpty) {
            bookContext['bookUrl'] = rawBookUrl;
          }

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  原始数据 - 书名: ${DiagnosticLogger.truncate(rawName)}',
          );
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  原始数据 - 作者: ${DiagnosticLogger.truncate(rawAuthor)}',
          );
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  原始数据 - URL: ${DiagnosticLogger.truncate(rawBookUrl)}',
          );

          // Skip if name or bookUrl is empty
          if (rawName.isEmpty || rawBookUrl.isEmpty) {
            failureCount++;
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.bookSourceEngine,
              '  跳过: 书名或URL为空',
            );
            continue;
          }

          // Resolve URLs to absolute paths
          final bookUrl = _resolveUrl(rawBookUrl, response.url);
          final coverUrl = rawCoverUrl != null && rawCoverUrl.isNotEmpty
              ? _resolveUrl(rawCoverUrl, response.url)
              : null;

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  解析后URL: ${DiagnosticLogger.truncate(bookUrl)}',
          );

          // Format text fields
          final name = _formatBookName(rawName);
          final author = _formatBookAuthor(rawAuthor);
          final intro = rawIntro != null ? _formatIntro(rawIntro) : null;

          // Optional metadata runs last, inside this item's variable snapshot.
          final updated = rule.updateTime == null
              ? null
              : await _extractValueFromElement(
                  rule.updateTime,
                  bookElement,
                  response.url,
                  context: jsContext,
                  source: source,
                );
          final rawResult = SearchBook(
            name: name,
            author: author,
            kind: _formatKind(rawKind),
            intro: intro,
            coverUrl: coverUrl,
            bookUrl: bookUrl,
            latestChapterTitle: rawLastChapter,
            latestChapterTime: _chapterTimestamp(updated),
            wordCount: rawWordCount,
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            type: source.bookSourceType,
          );

          // 清洗元数据,过滤占位符
          final result = BookMetadataSanitizer.sanitizeSearchBook(rawResult);

          results.add(result);
          successCount++;

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  成功: ${result.name} - ${result.author}',
          );

          // 检查是否达到最大结果数量限制
          if (maxResults > 0 && results.length >= maxResults) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '已达到最大结果数量限制 ($maxResults)，停止解析',
            );
            break;
          }
        } catch (e, stackTrace) {
          failureCount++;
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  解析失败 [$i]: $e',
          );
          if (i < 3) {
            // 只打印前3个错误的完整堆栈
            DiagnosticLogger.logError(
              DiagnosticLogger.bookSourceEngine,
              '  书籍解析错误 [$i]',
              error: e,
              stackTrace: stackTrace,
            );
          }
        } finally {
          // 恢复变量快照，避免 @put 副作用污染下一本书
          _ruleAnalyzer.restoreVariables(variableSnapshot);
        }
      }

      final duration = DateTime.now().difference(startTime);
      DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '--- 解析结果统计 ---');
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '成功: $successCount, 失败: $failureCount',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '总耗时: ${duration.inMilliseconds}ms',
      );

      // checkKeyWord过滤
      if (rule.checkKeyWord != null &&
          rule.checkKeyWord!.isNotEmpty &&
          keyword.isNotEmpty) {
        final beforeFilterCount = results.length;
        final keywords = keyword.toLowerCase().split(RegExp(r'\s+'));
        results.retainWhere((book) {
          final searchText = '${book.name} ${book.author}'.toLowerCase();
          return keywords.any((kw) => searchText.contains(kw));
        });
        final afterFilterCount = results.length;
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'checkKeyWord过滤: $beforeFilterCount → $afterFilterCount (移除 ${beforeFilterCount - afterFilterCount} 本)',
        );
      }
    } catch (e, stackTrace) {
      final duration = DateTime.now().difference(startTime);
      DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '--- 解析失败 ---');
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '搜索结果解析失败',
        error: e,
        stackTrace: stackTrace,
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '耗时: ${duration.inMilliseconds}ms',
      );
    }

    return results;
  }

  static final _datePattern = RegExp(
    r'^(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})日?'
    r'(?:[ T](\d{1,2}):(\d{2})(?::(\d{2})(\.\d+)?)?'
    r'\s*(Z|[+-](?:[01]\d|2[0-3]):?[0-5]\d)?)?$',
  );

  // Only absolute dates and Unix timestamps are comparable across sources.
  // Do not substitute the search time for an absent or unparseable value.
  static int? _chapterTimestamp(String? value) {
    if (value == null || value.isEmpty) return null;
    if (value.length == 10 || value.length == 13) {
      final epoch = int.tryParse(value, radix: 10);
      if (epoch != null && epoch > 0) {
        return value.length == 10 ? epoch * 1000 : epoch;
      }
    }
    final match = _datePattern.firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    // DateTime.parse normalizes overflows (e.g. February 30) instead of failing.
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > DateTime.utc(year, month + 1, 0).day) {
      return null;
    }
    final hour = int.parse(match[4] ?? '0');
    final minute = int.parse(match[5] ?? '0');
    final second = int.parse(match[6] ?? '0');
    if (hour > 23 || minute > 59 || second > 59) return null;
    String pad(int field) => field.toString().padLeft(2, '0');
    return DateTime.tryParse(
      '${match[1]}-${pad(month)}-${pad(day)}T${pad(hour)}:${pad(minute)}:'
      '${pad(second)}${match[7] ?? ''}${match[8] ?? ''}',
    )?.millisecondsSinceEpoch;
  }

  /// 将搜索结果页面作为详情页解析（对齐 legado Android: BookList.getInfoItem）
  ///
  /// 某些书源的搜索URL直接返回书籍详情页（不是列表页），需要用书籍信息规则解析
  /// [keyword] 用于过滤，如果书名/作者不包含关键词则返回null
  Future<SearchBook?> _parseSearchResultAsDetailPage(
    BookSource source,
    NetworkStrResponse response,
    String keyword,
  ) async {
    try {
      // 必须有书籍信息规则才能解析详情页
      if (source.ruleBookInfo == null) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          '书源未配置书籍信息规则，无法作为详情页解析',
        );
        return null;
      }

      if (response.body == null || response.body!.isEmpty) {
        return null;
      }

      final bookUrl = response.url;
      final baseUrl = _getBaseUrl(bookUrl);
      final rule = source.ruleBookInfo!;

      // 执行初始化规则（如 $.data.bookVo）
      String processedContent = response.body!;
      if (rule.init != null && rule.init!.isNotEmpty) {
        final initResult = await _ruleAnalyzer.analyze(
          rule.init!,
          processedContent,
          baseUrl: baseUrl,
          context: _mergeAnalyzeContext(source: source),
        );
        if (initResult != null) {
          if (initResult is Map || initResult is List) {
            // 安全序列化，处理可能包含 HTML Element 的情况
            processedContent = jsonEncode(_sanitizeForJson(initResult));
          } else if (initResult is dom.Element) {
            // HTML Element 对象，转换为其文本内容
            processedContent = initResult.text;
          } else {
            processedContent = initResult.toString();
          }
        }
      }

      // 构建可变 book 上下文，支持 {{book.xxx}} 模板
      final bookContext = <String, dynamic>{'bookUrl': bookUrl};
      final jsContext = <String, dynamic>{'book': bookContext};

      // 解析书籍名称
      final rawName = await _extractValue(
        rule.name,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawName == null || rawName.isEmpty) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          '详情页解析失败：书名为空',
        );
        return null;
      }

      final name = _formatBookName(rawName);
      bookContext['name'] = name;

      // 解析作者
      final rawAuthor = await _extractValue(
        rule.author,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      final author = _formatBookAuthor(rawAuthor ?? '');
      bookContext['author'] = author;

      // [对齐 legado Android: BookList.kt:184-186]
      // 精确搜索过滤：书名或作者必须包含关键词
      if (keyword.isNotEmpty) {
        final nameLower = name.toLowerCase();
        final authorLower = author.toLowerCase();
        final keywordLower = keyword.toLowerCase();
        if (!nameLower.contains(keywordLower) &&
            !authorLower.contains(keywordLower)) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '详情页书籍被过滤：书名"$name"和作者"$author"都不包含关键词"$keyword"',
          );
          return null;
        }
      }

      // 解析其他字段
      final rawKind = await _extractValue(
        rule.kind,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawKind != null) {
        bookContext['kind'] = rawKind;
      }
      final rawWordCount = await _extractValue(
        rule.wordCount,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawWordCount != null) {
        bookContext['wordCount'] = rawWordCount;
      }
      final rawLastChapter = await _extractValue(
        rule.lastChapter,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawLastChapter != null) {
        bookContext['latestChapterTitle'] = rawLastChapter;
      }
      final rawIntro = await _extractValue(
        rule.intro,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawIntro != null) {
        bookContext['intro'] = rawIntro;
      }
      final rawCoverUrl = await _extractValue(
        rule.coverUrl,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawCoverUrl != null) {
        bookContext['coverUrl'] = rawCoverUrl;
      }
      final rawTocUrl = await _extractValue(
        rule.tocUrl,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      if (rawTocUrl != null) {
        bookContext['tocUrl'] = rawTocUrl;
      }

      final coverUrl = rawCoverUrl != null && rawCoverUrl.isNotEmpty
          ? _resolveUrl(rawCoverUrl, baseUrl)
          : null;
      final tocUrl = rawTocUrl != null && rawTocUrl.isNotEmpty
          ? _resolveUrl(rawTocUrl, baseUrl)
          : null;

      final updated = await _extractValue(
        rule.updateTime,
        processedContent,
        baseUrl,
        context: jsContext,
        source: source,
      );
      final rawResult = SearchBook(
        name: name,
        author: author,
        kind: _formatKind(rawKind),
        intro: rawIntro != null ? _formatIntro(rawIntro) : null,
        coverUrl: coverUrl,
        bookUrl: bookUrl,
        tocUrl: tocUrl,
        latestChapterTitle: rawLastChapter,
        latestChapterTime: _chapterTimestamp(updated),
        wordCount: rawWordCount,
        origin: source.bookSourceUrl,
        originName: source.bookSourceName,
        type: source.bookSourceType,
      );

      // 清洗元数据,过滤占位符
      return BookMetadataSanitizer.sanitizeSearchBook(rawResult);
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '详情页解析异常',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// 解析发现结果
  Future<List<SearchBook>> _parseExploreResults(
    BookSource source,
    NetworkStrResponse response,
  ) async {
    final startTime = DateTime.now();
    final results = <SearchBook>[];

    DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '--- 开始解析发现结果 ---');
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      'HTML长度: ${response.body?.length ?? 0} 字符',
    );

    if (source.ruleExplore == null) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '书源未配置发现规则',
      );
      return results;
    }

    if (response.body == null || response.body!.isEmpty) {
      DiagnosticLogger.logWarning(DiagnosticLogger.bookSourceEngine, '响应体为空');
      return results;
    }

    try {
      final rule = source.ruleExplore!;
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '发现规则 - bookList: ${DiagnosticLogger.truncate(rule.bookList ?? '')}',
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '发现规则 - name: ${DiagnosticLogger.truncate(rule.name ?? '')}',
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '发现规则 - author: ${DiagnosticLogger.truncate(rule.author ?? '')}',
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '发现规则 - bookUrl: ${DiagnosticLogger.truncate(rule.bookUrl ?? '')}',
      );

      // 获取书籍列表
      final bookListRule = rule.bookList;
      if (bookListRule == null || bookListRule.isEmpty) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          'bookList规则为空',
        );
        return results;
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '执行bookList规则解析...',
      );
      final bookElements = await _ruleAnalyzer.analyze(
        bookListRule,
        response.body!,
        baseUrl: response.url,
        context: _mergeAnalyzeContext(source: source),
      );

      // 处理单元素返回的情况（RuleAnalyzer 在只有一个匹配时返回单个元素而非列表）
      List<dynamic> bookElementsList;
      if (bookElements is List) {
        bookElementsList = bookElements;
      } else if (bookElements != null) {
        // 单个元素，包装成列表
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'bookList返回单个元素，包装为列表: ${bookElements.runtimeType}',
        );
        bookElementsList = [bookElements];
      } else {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          'bookList解析结果为空',
        );
        return results;
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '找到 ${bookElementsList.length} 个书籍元素',
      );

      // 解析每个书籍
      int successCount = 0;
      int failureCount = 0;

      for (int i = 0; i < bookElementsList.length; i++) {
        try {
          final bookElement = bookElementsList[i];
          final jsContext = _buildMutableBookJsContext(bookElement);
          final bookContext = jsContext['book'] as Map<String, dynamic>;
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '解析第 $i 个书籍...',
          );

          // 直接传递 DOM 元素而不是转换为字符串
          // 对齐 Legado 原版 BookList：先解析 kind，再解析依赖 kind 的 bookUrl。
          final rawName =
              await _extractValueFromElement(
                rule.name,
                bookElement,
                response.url,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawName.isNotEmpty) {
            bookContext['name'] = rawName;
          }

          final rawAuthor =
              await _extractValueFromElement(
                rule.author,
                bookElement,
                response.url,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawAuthor.isNotEmpty) {
            bookContext['author'] = rawAuthor;
          }

          final rawKind = await _extractValueFromElement(
            rule.kind,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawKind != null && rawKind.isNotEmpty) {
            bookContext['kind'] = rawKind;
          }

          final rawWordCount = await _extractValueFromElement(
            rule.wordCount,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawWordCount != null && rawWordCount.isNotEmpty) {
            bookContext['wordCount'] = rawWordCount;
          }

          final rawLastChapter = await _extractValueFromElement(
            rule.lastChapter,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawLastChapter != null && rawLastChapter.isNotEmpty) {
            bookContext['latestChapterTitle'] = rawLastChapter;
          }

          final rawIntro = await _extractValueFromElement(
            rule.intro,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawIntro != null && rawIntro.isNotEmpty) {
            bookContext['intro'] = rawIntro;
          }

          final rawCoverUrl = await _extractValueFromElement(
            rule.coverUrl,
            bookElement,
            response.url,
            context: jsContext,
            source: source,
          );
          if (rawCoverUrl != null && rawCoverUrl.isNotEmpty) {
            bookContext['coverUrl'] = rawCoverUrl;
          }

          final rawBookUrl =
              await _extractValueFromElement(
                rule.bookUrl,
                bookElement,
                response.url,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawBookUrl.isNotEmpty) {
            bookContext['bookUrl'] = rawBookUrl;
          }

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  原始数据 - 书名: ${DiagnosticLogger.truncate(rawName)}',
          );
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  原始数据 - 作者: ${DiagnosticLogger.truncate(rawAuthor)}',
          );
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  原始数据 - URL: ${DiagnosticLogger.truncate(rawBookUrl)}',
          );

          // 跳过书名或URL为空的项
          if (rawName.isEmpty || rawBookUrl.isEmpty) {
            failureCount++;
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.bookSourceEngine,
              '  跳过: 书名或URL为空',
            );
            continue;
          }

          // 将相对URL转换为绝对URL
          final bookUrl = _resolveUrl(rawBookUrl, response.url);
          final coverUrl = rawCoverUrl != null && rawCoverUrl.isNotEmpty
              ? _resolveUrl(rawCoverUrl, response.url)
              : null;

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  解析后URL: ${DiagnosticLogger.truncate(bookUrl)}',
          );

          // 格式化文本字段
          final name = _formatBookName(rawName);
          final author = _formatBookAuthor(rawAuthor);
          final intro = rawIntro != null ? _formatIntro(rawIntro) : null;

          final result = SearchBook(
            name: name,
            author: author,
            kind: _formatKind(rawKind),
            intro: intro,
            coverUrl: coverUrl,
            bookUrl: bookUrl,
            latestChapterTitle: rawLastChapter,
            wordCount: rawWordCount,
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            type: source.bookSourceType,
          );

          results.add(result);
          successCount++;

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  成功: ${result.name} - ${result.author}',
          );
        } catch (e, stackTrace) {
          failureCount++;
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  解析失败 [$i]: $e',
          );
          if (i < 3) {
            // 只打印前3个错误的完整堆栈
            DiagnosticLogger.logError(
              DiagnosticLogger.bookSourceEngine,
              '  书籍解析错误 [$i]',
              error: e,
              stackTrace: stackTrace,
            );
          }
        }
      }

      final duration = DateTime.now().difference(startTime);
      DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '--- 解析结果统计 ---');
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '成功: $successCount, 失败: $failureCount',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '总耗时: ${duration.inMilliseconds}ms',
      );
    } catch (e, stackTrace) {
      final duration = DateTime.now().difference(startTime);
      DiagnosticLogger.log(DiagnosticLogger.bookSourceEngine, '--- 解析失败 ---');
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '发现结果解析失败',
        error: e,
        stackTrace: stackTrace,
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '耗时: ${duration.inMilliseconds}ms',
      );
    }

    return results;
  }

  /// 解析书籍信息
  Future<Book> _parseBookInfo(
    BookSource source,
    NetworkStrResponse response,
    String bookUrl,
  ) async {
    if (source.ruleBookInfo == null || response.body == null) {
      throw BookSourceConfigException(
        message: '书源没有配置书籍信息规则',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        fieldName: 'ruleBookInfo',
      );
    }

    final rule = source.ruleBookInfo!;
    // 解析用 baseUrl 必须使用“实际请求URL”，否则当 bookUrl 为相对路径时会变成 "://"
    // 并导致 coverUrl/tocUrl 等相对地址无法正确解析（目录解析为空等问题）。
    final baseUrl = response.url;

    // 执行初始化规则（如 $.data.bookVo）
    // init 规则用于设置后续规则解析的上下文
    String processedContent = response.body!;
    if (rule.init != null && rule.init!.isNotEmpty) {
      final initResult = await _ruleAnalyzer.analyze(
        rule.init!,
        processedContent,
        baseUrl: baseUrl,
        context: _mergeAnalyzeContext(source: source),
      );
      if (initResult != null) {
        // 重要：如果 init 规则返回的是 Map 或 List，必须使用 jsonEncode() 转换
        // 而不是 toString()，否则 {{$.xxx}} 模板变量无法正确解析
        // 例如：Map.toString() 产生 "{key: value}" 格式，不是有效 JSON
        // 而 jsonEncode(Map) 产生 '{"key":"value"}' 格式，可以被 JSONPath 解析
        if (initResult is Map || initResult is List) {
          // 安全序列化，处理可能包含 HTML Element 的情况
          processedContent = jsonEncode(_sanitizeForJson(initResult));
        } else if (initResult is dom.Element) {
          // HTML Element 对象，转换为其文本内容
          processedContent = initResult.text;
        } else {
          processedContent = initResult.toString();
        }
      }
    }

    // 构建可变 book 上下文，支持 {{book.xxx}} 模板
    final bookContext = <String, dynamic>{'bookUrl': bookUrl};
    final jsContext = <String, dynamic>{'book': bookContext};

    // 按 Legado 顺序解析字段，确保后续模板可引用 book 已解析字段
    final rawName =
        await _extractValue(
          rule.name,
          processedContent,
          baseUrl,
          context: jsContext,
          source: source,
        ) ??
        '';
    bookContext['name'] = rawName;

    final rawAuthor =
        await _extractValue(
          rule.author,
          processedContent,
          baseUrl,
          context: jsContext,
          source: source,
        ) ??
        '';
    bookContext['author'] = rawAuthor;

    final rawKind = await _extractValue(
      rule.kind,
      processedContent,
      baseUrl,
      context: jsContext,
      source: source,
    );
    if (rawKind != null) {
      bookContext['kind'] = rawKind;
    }

    final wordCount = await _extractValue(
      rule.wordCount,
      processedContent,
      baseUrl,
      context: jsContext,
      source: source,
    );
    if (wordCount != null) {
      bookContext['wordCount'] = wordCount;
    }

    final rawLastChapter = await _extractValue(
      rule.lastChapter,
      processedContent,
      baseUrl,
      context: jsContext,
      source: source,
    );
    if (rawLastChapter != null) {
      bookContext['latestChapterTitle'] = rawLastChapter;
    }

    final rawIntro = await _extractValue(
      rule.intro,
      processedContent,
      baseUrl,
      context: jsContext,
      source: source,
    );
    if (rawIntro != null) {
      bookContext['intro'] = rawIntro;
    }

    final coverUrl = await _extractValue(
      rule.coverUrl,
      processedContent,
      baseUrl,
      context: jsContext,
      source: source,
    );
    if (coverUrl != null) {
      bookContext['coverUrl'] = coverUrl;
    }

    final tocUrl = await _extractValue(
      rule.tocUrl,
      processedContent,
      baseUrl,
      context: jsContext,
      source: source,
    );
    if (tocUrl != null) {
      bookContext['tocUrl'] = tocUrl;
    }

    List<String>? downloadUrls;
    if (rule.downloadUrls?.trim().isNotEmpty == true) {
      final downloadUrlRule = rule.downloadUrls!;
      final downloadUrlContext = _mergeAnalyzeContext(
        source: source,
        context: jsContext,
      );
      final needsTwoPhase = _needsTwoPhaseExecution(downloadUrlRule);
      final dynamic downloadUrlResult = needsTwoPhase
          ? await _ruleAnalyzer.analyzeWithTwoPhaseExecution(
              downloadUrlRule,
              processedContent,
              baseUrl: baseUrl,
              context: downloadUrlContext,
              httpExecutor: _createHttpExecutor(source, baseUrl: baseUrl),
            )
          : await _ruleAnalyzer.analyze(
              downloadUrlRule,
              processedContent,
              baseUrl: baseUrl,
              context: downloadUrlContext,
            );
      final rawDownloadUrls = downloadUrlResult is List
          ? downloadUrlResult
          : downloadUrlResult is String
          ? downloadUrlResult.split('\n')
          : downloadUrlResult == null
          ? const <dynamic>[]
          : [downloadUrlResult];
      final uniqueDownloadUrls = <String>{};
      for (final rawUrl in rawDownloadUrls) {
        final url = rawUrl?.toString().trim() ?? '';
        if (url.isEmpty) continue;
        final absoluteUrl = _resolveUrl(url, baseUrl).trim();
        if (absoluteUrl.isNotEmpty) uniqueDownloadUrls.add(absoluteUrl);
      }
      if (uniqueDownloadUrls.isNotEmpty) {
        downloadUrls = uniqueDownloadUrls.toList();
      }
    }

    if (BookType.isFile(source.bookSourceType) &&
        downloadUrls?.isNotEmpty != true) {
      throw BookSourceParseException(
        message: '文件型书源未解析到有效下载链接',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        phase: 'bookInfo',
        rule: rule.downloadUrls,
      );
    }

    final rawBook = Book(
      bookUrl: bookUrl,
      name: rawName,
      author: rawAuthor,
      kind: rawKind,
      intro: rawIntro,
      coverUrl: coverUrl != null ? _resolveUrl(coverUrl, baseUrl) : null,
      tocUrl: tocUrl != null ? _resolveUrl(tocUrl, baseUrl) : bookUrl,
      wordCount: wordCount,
      downloadUrls: downloadUrls,
      latestChapterTitle: rawLastChapter,
      origin: source.bookSourceUrl,
      originName: source.bookSourceName,
      type: source.bookSourceType,
      lastCheckTime: DateTime.now().millisecondsSinceEpoch,
    );

    // 清洗元数据,过滤占位符
    return BookMetadataSanitizer.sanitizeBook(rawBook, fallbackUrl: bookUrl);
  }

  (String, bool) _chapterListRule(BookSource source) {
    var rule = source.ruleToc?.chapterList?.trim() ?? '';
    final reverse = rule.startsWith('-');
    if (reverse) rule = rule.substring(1);
    if (rule.startsWith('+')) rule = rule.substring(1);
    return (rule, reverse);
  }

  static final _capturedUrlSyntax = RegExp(
    r'@(?=js[:(]|get:\{|webView|result)|[{}<>]|(?<=#)#|'
    r'(?<=eval|getCookie|getKey)\(|(?<=cookie)\[',
    caseSensitive: false,
  );
  static final _authoredUrlSyntax = RegExp(
    r'@js[:(]|<js>|\{\{|@get:\{|@webView|<webView>',
    caseSensitive: false,
  );

  static final _urlScript = RegExp(
    r'@js:.*|<js>.*?</js>|@js\(.*?\)|\{\{.*?\}\}',
    dotAll: true,
    caseSensitive: false,
  );
  static final _scriptToken = RegExp(
    r'''(['"`])(?:\\.|(?!\1).)*?\1|\$\d+''',
    dotAll: true,
  );
  static final _groupRef = RegExp(r'\$(\d+)');

  String _legacyChapterUrl(
    String rule,
    List<String> captures,
    Map<String, String> bindings,
  ) {
    // Compile only the author's script. Captured strings travel with the
    // chapter and are bound by AnalyzeUrl, never pasted into JavaScript.
    String urlData(String value) =>
        AnalyzeUrl.decodeHtmlEntities(value).replaceAllMapped(
          _capturedUrlSyntax,
          (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}',
        );
    String bindScript(
      String script, {
      bool web = false,
      bool urlValue = false,
    }) => script.replaceAllMapped(_scriptToken, (token) {
      final text = token[0]!;
      final quote = token[1];
      if (!_groupRef.hasMatch(text)) return text;
      final expression = text.replaceAllMapped(_groupRef, (ref) {
        final index = int.tryParse(ref[1]!);
        final value = index != null && index < captures.length
            ? captures[index]
            : '';
        String binding;
        if (web) {
          // WebView has no Dart bindings. A JS string of escaped code units
          // cannot introduce quotes, template delimiters or script syntax.
          final units = value.codeUnits.map(
            (u) => '\\u${u.toRadixString(16).padLeft(4, '0')}',
          );
          binding = '"${units.join()}"';
        } else {
          binding = '__tocGroup${urlValue ? 'Url' : ''}${ref[1]}';
          bindings[binding] = urlValue ? urlData(value) : value;
        }
        return quote == null ? binding : '$quote + $binding + $quote';
      });
      return quote == null ? expression : '($expression)';
    });

    final (urlRule, optionsRule) = _splitUrlAndOptions(rule);
    final compiled = urlRule.replaceAllMapped(
      _urlScript,
      (m) => bindScript(m[0]!, urlValue: true),
    );
    final url =
        _ruleAnalyzer.legacyCaptureValue(
          compiled,
          captures.map(urlData).toList(growable: false),
        ) ??
        (optionsRule != null || _authoredUrlSyntax.hasMatch(compiled)
            ? compiled
            : '');
    if (optionsRule == null) return url.trim();

    var template = optionsRule;
    if (_groupRef.hasMatch(template)) {
      template = template.replaceAllMapped(
        RegExp(r'\{\{.*?\}\}', dotAll: true),
        (m) => bindScript(m[0]!),
      );
      final fields = LenientJsonDecoder.decodeMap(template);
      if (fields != null) {
        for (final name in ['js', 'webJs']) {
          final script = fields[name];
          if (script is String && _groupRef.hasMatch(script)) {
            fields[name] = bindScript(script, web: name == 'webJs');
            template = jsonEncode(fields);
          }
        }
      }
    }
    // JSON escapes keep captured delimiters inert until after author-defined
    // variables have been expanded. Decoding restores the original headers.
    final options = template.replaceAllMapped(_groupRef, (ref) {
      final index = int.tryParse(ref[1]!);
      if (index == null || index >= captures.length) return '';
      final encoded = jsonEncode(captures[index]);
      return encoded
          .substring(1, encoded.length - 1)
          .replaceAll('@', r'\u0040')
          .replaceAll('{', r'\u007b')
          .replaceAll('}', r'\u007d');
    });
    return '$url,$options'.trim();
  }

  /// 解析章节列表（支持多页递归）
  Future<List<BookChapter>> _parseChapters(
    BookSource source,
    NetworkStrResponse firstResponse,
    String bookUrl, {
    required Book book,
    required int maxPages,
    required String currentTocRequest,
    BookSourceRequestContext? requestContext,
    Map<String, dynamic>? context,
  }) async {
    final (chapterListRule, shouldReverse) = _chapterListRule(source);
    if (chapterListRule.isEmpty) {
      throw BookSourceParseException(
        message: '章节列表规则为空',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        phase: 'toc',
      );
    }

    final parseContext = _mergeAnalyzeContext(source: source, context: context);
    final chapters = <BookChapter>[];
    final visited = {_buildTocVisitKey(currentTocRequest)};
    String? previousPageKey;
    var consecutiveRepeats = 0;
    final requests = <String>[currentTocRequest];
    var listedPages = false;

    for (var i = 0; i < requests.length; i++) {
      final request = requests[i];
      final page = i + 1;
      final start = chapters.length;
      try {
        final response = i == 0
            ? firstResponse
            : await _fetchPage(
                request,
                source,
                book: book,
                requestContext: requestContext,
                phaseLabel: '目录分页',
              );
        final cancellation = requestContext?.cancelToken.cancelError;
        if (cancellation != null) throw cancellation;
        if (!response.isSuccess || response.statusCode >= 300) {
          final needsLogin = AntiBotLoginHelper.mapToNeedsLogin(
            source: source,
            operation: '获取目录第$page页失败',
            antiBotError: response.antiBotError,
            fallbackError: response.error,
            requestUrl: request,
            responseUrl: response.url,
          );
          if (needsLogin != null) throw needsLogin;
          final error = _detectApiBusinessError(response);
          if (error != null && _isAuthenticationError(error.code)) {
            _throwBusinessError(
              error: error,
              source: source,
              response: response,
              operationName: '获取目录第$page页失败',
            );
          }
          throw BookSourceNetworkException(
            message:
                '获取目录第$page页失败: ${response.error ?? 'HTTP ${response.statusCode}'}',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            requestUrl: request,
            statusCode: response.statusCode,
          );
        }
        if (i != 0) {
          final error = _detectApiBusinessError(response);
          if (error != null) {
            _throwBusinessError(
              error: error,
              source: source,
              response: response,
              operationName: '获取目录第$page页失败',
            );
          }
        }

        await _parseTocPage(
          source,
          response,
          bookUrl,
          chapterListRule,
          parseContext,
          chapters,
          requestContext,
        );
        final empty = chapters.length == start;
        // When the rule enumerates pages, its list determines the order.
        if (listedPages && !empty) continue;

        final nextUrls = await _parseNextTocUrls(
          source,
          response,
          parseContext,
        );
        final nextCancellation = requestContext?.cancelToken.cancelError;
        if (nextCancellation != null) throw nextCancellation;
        final nextRequests = <String>[];
        for (final url in nextUrls) {
          final key = _buildTocVisitKey(url);
          if (key.isNotEmpty && visited.add(key)) nextRequests.add(url);
        }
        if (empty) {
          if (i == 0 || page < requests.length || nextRequests.isNotEmpty) {
            throw const FormatException('未解析到章节');
          }
          break; // 允许空尾页
        }
        if (nextRequests.isEmpty) break;

        // A repeated pinned block can still lead to new chapters. Only
        // abort a stalled chain, and never report a prefix as a full TOC.
        final pageKey = jsonEncode([
          for (var n = start; n < chapters.length; n++)
            [chapters[n].url, chapters[n].title, chapters[n].variable],
        ]);
        consecutiveRepeats = previousPageKey == pageKey
            ? consecutiveRepeats + 1
            : 0;
        previousPageKey = pageKey;
        if (consecutiveRepeats >= 2 && nextRequests.length == 1) {
          throw const FormatException('目录连续重复，未能完整加载');
        }

        if (requests.length + nextRequests.length > maxPages) {
          throw BookSourceTocPageLimitException(
            message: '目录超过 $maxPages 页，未能完整加载',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            maxPages: maxPages,
          );
        }
        listedPages = nextRequests.length > 1;
        requests.addAll(nextRequests);
      } catch (error, stackTrace) {
        if (error is BookSourceException ||
            error is NeedsLoginException ||
            requestContext?.isCancelled == true ||
            (error is DioException && CancelToken.isCancel(error))) {
          rethrow;
        }
        if (error is DioException) {
          throw BookSourceNetworkException(
            message: '请求目录第$page页失败: ${error.message ?? error.type.name}',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            statusCode: error.response?.statusCode,
            requestUrl: request,
            cause: error,
            stackTrace: stackTrace,
          );
        }
        throw BookSourceParseException(
          message: '解析目录第$page页失败: $error',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          phase: 'toc',
          rule: chapterListRule,
          cause: error,
          stackTrace: stackTrace,
        );
      }
    }
    return _finalizeToc(chapters, source, shouldReverse);
  }

  Future<void> _parseTocPage(
    BookSource source,
    NetworkStrResponse response,
    String bookUrl,
    String chapterListRule,
    Map<String, dynamic>? parseContext,
    List<BookChapter> chapters,
    BookSourceRequestContext? requestContext,
  ) async {
    final body = response.body;
    if (body == null || body.trim().isEmpty) return;
    final rule = source.ruleToc!;
    final baseUrl = response.url;
    final start = chapters.length;
    {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '解析章节列表，规则: $chapterListRule',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '响应内容前500字符: ${body.length > 500 ? body.substring(0, 500) : body}',
      );

      Future<dynamic> executeChapterListRule(String ruleToRun) async {
        if (ruleToRun.startsWith(':')) {
          return _ruleAnalyzer.analyzeLegacyAllInOne(
            ruleToRun,
            body,
            allMatches: true,
            baseUrl: baseUrl,
          );
        }
        // A bare field normally returns text. For a chapter list keep the
        // original JSON objects instead of stringifying Dart maps.
        if (_isLikelyJsonPayload(body) &&
            RegExp(r'^[a-zA-Z_]\w*$').hasMatch(ruleToRun)) {
          ruleToRun = '\$.$ruleToRun';
        }
        final needsTwoPhase = _needsTwoPhaseExecution(ruleToRun);
        if (needsTwoPhase) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '检测到 JS 规则包含 java.ajax，使用两阶段执行模式',
          );
          return _ruleAnalyzer.analyzeWithTwoPhaseExecution(
            ruleToRun,
            body,
            baseUrl: baseUrl,
            context: parseContext,
            httpExecutor: _createHttpExecutor(source, baseUrl: baseUrl),
          );
        }
        return _ruleAnalyzer.analyze(
          ruleToRun,
          body,
          baseUrl: baseUrl,
          context: parseContext,
        );
      }

      dynamic chapterElements = await _ruleAnalyzer.withCancelToken(
        requestContext?.cancelToken,
        () => executeChapterListRule(chapterListRule),
      );

      // 目录规则为空结果兜底：
      // 某些历史 XPath 规则带固定位置谓词（如 [2]），站点结构轻微变化后会返回空。
      // 仅在“结果为空 + 规则为 XPath + 存在数字谓词”时，去掉数字谓词重试一次。
      if (_isRuleResultEmpty(chapterElements) &&
          _isXPathLikeRule(chapterListRule)) {
        final relaxedRule = _relaxXPathNumericPredicates(chapterListRule);
        if (relaxedRule != chapterListRule) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            '目录 XPath 结果为空，使用宽松规则重试',
            details: {
              '原规则': DiagnosticLogger.truncate(chapterListRule),
              '重试规则': DiagnosticLogger.truncate(relaxedRule),
            },
          );
          final relaxedResult = await _ruleAnalyzer.withCancelToken(
            requestContext?.cancelToken,
            () => executeChapterListRule(relaxedRule),
          );
          if (!_isRuleResultEmpty(relaxedResult)) {
            chapterElements = relaxedResult;
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '目录 XPath 宽松重试成功',
            );
          }
        }
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '章节列表解析结果类型: ${chapterElements.runtimeType}',
      );

      // 处理不同类型的返回结果
      List<dynamic> chapterElementsList;

      // 如果是JSON字符串（来自JS），先尝试解析
      // 支持非标准JSON（单引号、无引号键名等）
      if (chapterElements is String &&
          (chapterElements.startsWith('[') ||
              chapterElements.startsWith('{'))) {
        final parsed = LenientJsonDecoder.decode(chapterElements);
        if (parsed is List) {
          chapterElementsList = parsed;
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '成功解析JSON数组，共 ${chapterElementsList.length} 个元素',
          );
        } else if (parsed is Map) {
          // JSON对象，包装成列表
          chapterElementsList = [parsed];
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '成功解析JSON对象，包装为单元素列表',
          );
        } else {
          // JSON解析失败，当作HTML处理
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            'JSON解析失败，将作为HTML处理',
          );
          chapterElementsList = [chapterElements];
        }
      } else if (chapterElements is List) {
        // 已经是列表（来自CSS/XPath）
        chapterElementsList = chapterElements;
      } else if (!_isRuleResultEmpty(chapterElements)) {
        chapterElementsList = [chapterElements];
      } else {
        return;
      }

      // A long directory can occupy the UI isolate for several frames.
      // Yield by elapsed time, not once per chapter, and recheck cancellation.
      final slice = Stopwatch()..start();
      final pageVariables = _ruleAnalyzer.snapshotVariables();
      final simpleLinks = _simpleTocAnchor(rule);
      for (final chapterElement in chapterElementsList) {
        if (slice.elapsedMilliseconds >= 8) {
          await Future<void>.delayed(Duration.zero);
          slice.reset();
        }
        final cancellation = requestContext?.cancelToken.cancelError;
        if (cancellation != null) throw cancellation;
        // Some JSON feeds end their array with an empty sentinel. A URL
        // template alone could turn it into a phantom numbered chapter.
        if (chapterElement == null ||
            (chapterElement is Map && chapterElement.isEmpty)) {
          continue;
        }

        // The common text/href pair needs neither a JS scope nor two selector
        // evaluations. Fall through for ambiguous anchors or extra fields.
        if (simpleLinks != null && chapterElement is dom.Element) {
          final anchor = simpleLinks == _TocAnchor.onlyChild
              ? (chapterElement.children.length == 1
                    ? chapterElement.children.first
                    : null)
              : chapterElement;
          if (anchor != null && anchor.localName == 'a') {
            final name = anchor.text.trim();
            final href = anchor.attributes['href']?.trim() ?? '';
            if (!BookChapter.needsTitleFallback(name) && href.isNotEmpty) {
              chapters.add(
                BookChapter(
                  bookUrl: bookUrl,
                  url: _resolveUrl(href, baseUrl),
                  title: _cleanTocTitle(name),
                  index: chapters.length,
                ),
              );
              continue;
            }
          }
        }

        // Every chapter inherits the page variables, but @put changes stay
        // local to that chapter, including those made by access and date rules.
        final chapterContext = RuleContext(
          cancelToken: requestContext?.cancelToken,
        )..setVariables(pageVariables);
        await _ruleAnalyzer.withRuleContext(chapterContext, () async {
          Future<String?> extract(String? field, {bool preserveEmpty = false}) {
            if (chapterListRule.startsWith(':') &&
                chapterElement is List<String>) {
              return Future.value(
                _ruleAnalyzer
                    .legacyCaptureValue(field ?? '', chapterElement)
                    ?.trim(),
              );
            }
            if (chapterElement is Map || chapterElement is dom.Element) {
              return _extractValueFromElement(
                field,
                chapterElement,
                baseUrl,
                source: source,
                context: parseContext,
                preserveEmpty: preserveEmpty,
              );
            }
            return _extractValue(
              field,
              chapterElement.toString(),
              baseUrl,
              source: source,
              context: parseContext,
              preserveEmpty: preserveEmpty,
            );
          }

          final extractedTitle = await _ruleAnalyzer.distinguishErasedTitle(
            () => extract(rule.chapterName, preserveEmpty: true),
          );
          if (extractedTitle == '') return;
          var title = extractedTitle ?? '';
          final captureUrl =
              chapterListRule.startsWith(':') && chapterElement is List<String>;
          var url = captureUrl
              ? _legacyChapterUrl(
                  rule.chapterUrl ?? '',
                  chapterElement,
                  chapterContext.mutableVariables,
                )
              : await extract(rule.chapterUrl) ?? '';
          if (url.isEmpty &&
              chapterElement is dom.Element &&
              (rule.chapterUrl == 'href' || rule.chapterUrl == '@href')) {
            final links = chapterElement.querySelectorAll('a[href]');
            if (links.length == 1) {
              url = links.single.attributes['href']!.trim();
            }
          }
          final hasNoLink =
              url.isEmpty ||
              url == baseUrl ||
              url == '$baseUrl#' ||
              _isDisabledPlaceholderUrl(url) ||
              url.startsWith('javascript:');
          final isVolume = rule.isVolume?.isNotEmpty == true
              ? _parseBooleanValue(await extract(rule.isVolume))
              : hasNoLink &&
                    chapterElement is dom.Element &&
                    _standaloneVolume.hasMatch(title) &&
                    chapterElement.localName != 'a' &&
                    chapterElement.querySelector('a[href]') == null;
          final isVip =
              rule.isVip?.isNotEmpty == true &&
              _parseBooleanValue(await extract(rule.isVip));
          final isPay =
              rule.isPay?.isNotEmpty == true &&
              _parseBooleanValue(await extract(rule.isPay));
          final chapterTag = rule.updateTime?.isNotEmpty == true
              ? await extract(rule.updateTime)
              : null;

          if (BookChapter.needsTitleFallback(title)) {
            if (BookChapter.isMissingTitle(title) && (isVolume || hasNoLink)) {
              return;
            }
            title = _alternateTocTitle(chapterElement) ?? title;
          }

          final cleanTitle = _cleanTocTitle(title);
          // Volume identifiers must keep their title prefix. Resolving them
          // as relative URLs turns them into spurious HTTP requests.
          // Let AnalyzeUrl run authored URL rules before URI resolution.
          final deferResolution =
              captureUrl &&
              _authoredUrlSyntax.hasMatch(_splitUrlAndOptions(url).$1);
          final finalUrl = isVolume && hasNoLink
              ? '$cleanTitle${chapters.length}'
              : deferResolution
              ? url
              : _resolveUrl(url.isEmpty ? baseUrl : url, baseUrl);
          final variables = chapterContext.mutableVariables;
          final changedKeys = [
            for (final entry in variables.entries)
              if (pageVariables[entry.key] != entry.value) entry.key,
          ];
          final variable = changedKeys.isEmpty
              ? null
              : jsonEncode({
                  for (final key in changedKeys..sort()) key: variables[key],
                });
          chapters.add(
            BookChapter(
              bookUrl: bookUrl,
              url: finalUrl,
              variable: variable,
              title: cleanTitle,
              index: chapters.length,
              isVolume: isVolume,
              isVip: isVip,
              isPay: isPay,
              tag: chapterTag,
            ),
          );
        });
      }
      if (chapterElementsList.isNotEmpty && chapters.length == start) {
        throw const FormatException('章节元素中没有有效的章节名称');
      }
    }
  }

  static final _standaloneVolume = RegExp(
    r'^第\s*[0-9０-９零〇一二两三四五六七八九十百千万]+\s*卷$',
  );

  _TocAnchor? _simpleTocAnchor(TocRule rule) {
    if ([
      rule.isVolume,
      rule.isVip,
      rule.isPay,
      rule.updateTime,
    ].any((field) => field?.isNotEmpty == true)) {
      return null;
    }
    return switch ((rule.chapterName, rule.chapterUrl)) {
      ('text', 'href') || ('@text', '@href') => _TocAnchor.current,
      ('a@text', 'a@href') ||
      ('tag.a@text', 'tag.a@href') => _TocAnchor.onlyChild,
      _ => null,
    };
  }

  String _cleanTocTitle(String title) {
    final clean = BookMetadataSanitizer.sanitizeChapterTitle(title);
    return clean.isEmpty ? title : clean;
  }

  String? _alternateTocTitle(dynamic element) {
    Iterable<dynamic> candidates() sync* {
      if (element is Map) {
        for (final key in const [
          'chapterName',
          'chapter_name',
          'chapterTitle',
          'chapter_title',
          'title',
          'name',
        ]) {
          yield element[key];
        }
      } else if (element is dom.Element) {
        final anchor = element.localName == 'a'
            ? element
            : element.querySelector('a');
        for (final node in [
          if (anchor != null && anchor != element) anchor,
          element,
        ]) {
          yield node.attributes['title'];
          yield node.attributes['data-title'];
          yield node.attributes['aria-label'];
        }
        yield anchor?.text;
      }
    }

    for (final value in candidates()) {
      if (value is String && !BookChapter.needsTitleFallback(value)) {
        return value.trim();
      }
    }
    return null;
  }

  Future<List<String>> _parseNextTocUrls(
    BookSource source,
    NetworkStrResponse response,
    Map<String, dynamic>? parseContext,
  ) async {
    final rule = source.ruleToc?.nextTocUrl;
    final body = response.body;
    if (rule == null || rule.isEmpty || body == null || body.trim().isEmpty) {
      return const [];
    }
    final baseUrl = response.url;
    final result = _needsTwoPhaseExecution(rule)
        ? await _ruleAnalyzer.analyzeWithTwoPhaseExecution(
            rule,
            body,
            baseUrl: baseUrl,
            context: parseContext,
            httpExecutor: _createHttpExecutor(source, baseUrl: baseUrl),
          )
        : await _ruleAnalyzer.analyze(
            rule,
            body,
            baseUrl: baseUrl,
            context: parseContext,
          );
    final urls = <String>[];
    for (final item in result is List ? result : [result]) {
      if (item == null) continue;
      for (final part in item.toString().split('\n')) {
        final url = part.trim();
        if (url.isNotEmpty) urls.add(_resolveUrl(url, baseUrl));
      }
    }
    return urls;
  }

  List<BookChapter> _finalizeToc(
    List<BookChapter> chapters,
    BookSource source,
    bool shouldReverse,
  ) {
    // 对齐 Kotlin: 去重章节列表（使用 LinkedHashSet 保持顺序）
    // Android 代码: val lh = LinkedHashSet(chapterList); val list = ArrayList(lh)
    final seen = <(String, String?, String?)>{};
    final deduplicatedChapters = <BookChapter>[];
    final uniqueUrlCount = chapters.map((e) => e.url).toSet().length;
    final useTitleAwareDedup =
        source.bookSourceType == 2 &&
        chapters.length > 1 &&
        uniqueUrlCount == 1;

    if (useTitleAwareDedup) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '检测到漫画目录章节URL全部相同，启用标题感知去重，避免章节被折叠为1章',
        details: {
          '章节数': chapters.length.toString(),
          '唯一URL数': uniqueUrlCount.toString(),
          '示例URL': chapters.first.url,
        },
      );
    }

    // Some sites prefix the full TOC with a latest-chapters block. Keep
    // the copies in the full TOC so next/previous follow its original order.
    // A title alone never authorizes removing a chapter (e.g. volume resets).
    var start = 0;
    if (!useTitleAwareDedup && uniqueUrlCount < chapters.length) {
      final repeated = <(String, String, String?)>{};
      final visited = <(String, String, String?)>{};
      for (final chapter in chapters) {
        final key = (chapter.url, chapter.title.trim(), chapter.variable);
        if (!visited.add(key)) repeated.add(key);
      }
      while (start < chapters.length) {
        final chapter = chapters[start];
        if (chapter.isVolume ||
            chapter.url.isEmpty ||
            !repeated.remove((
              chapter.url,
              chapter.title.trim(),
              chapter.variable,
            ))) {
          break;
        }
        start++;
      }
    }
    for (var i = start; i < chapters.length; i++) {
      final chapter = chapters[i];
      // 正常场景保持 Android 对齐：按 bookUrl + url 去重。
      // 漫画场景若所有章节 URL 都相同，改为 title 感知去重，避免章节被全部折叠。
      final key = (
        chapter.url,
        chapter.variable,
        useTitleAwareDedup ? chapter.title : null,
      );
      if (seen.add(key)) {
        deduplicatedChapters.add(chapter);
      }
    }

    if (deduplicatedChapters.length < chapters.length) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '章节去重: ${chapters.length} -> ${deduplicatedChapters.length} (移除 ${chapters.length - deduplicatedChapters.length} 个重复)',
      );
    }

    // 对齐 Kotlin: 先按规则反转，再统一重建索引（即使未反转也要重建，避免去重后索引断裂）
    var orderedChapters = deduplicatedChapters;
    if (shouldReverse && deduplicatedChapters.isNotEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '应用章节列表反转，共 ${deduplicatedChapters.length} 章',
      );
      orderedChapters = deduplicatedChapters.reversed.toList();
    }

    var readingIndex = 0;
    for (int i = 0; i < orderedChapters.length; i++) {
      final chapter = orderedChapters[i];
      final title = BookChapter.titleWithFallback(chapter.title, readingIndex);
      if (!chapter.isSectionHeader) readingIndex++;
      if (chapter.index != i || title != chapter.title) {
        orderedChapters[i] = chapter.copyWith(index: i, title: title);
      }
    }

    return orderedChapters;
  }

  /// 解析章节内容（支持多页获取）
  ///
  /// [nextChapterUrl] 下一章节URL，用于边界检测
  /// [jsContext] JS执行上下文（book/chapter等变量）
  /// [maxConcurrent] 多页并发获取时的并发数
  /// [maxPages] 单章节最大页数限制（防止无限循环）
  Future<String> _parseChapterContent(
    BookSource source,
    NetworkStrResponse response,
    String baseUrl, {
    String? nextChapterUrl,
    Book? book,
    BookChapter? chapter,
    BookSourceRequestContext? requestContext,
    Map<String, dynamic>? jsContext,
    int maxConcurrent = 3,
    int maxPages = 50,
  }) async {
    if (source.ruleContent == null || response.body == null) {
      throw BookSourceConfigException(
        message: '书源没有配置内容规则',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        fieldName: 'ruleContent',
      );
    }

    // 解析第一页内容和下一页URL列表
    final (firstContent, nextUrls, _) = await _parseChapterContentInternal(
      source,
      response,
      baseUrl,
      jsContext: jsContext,
      chapter: chapter,
    );

    // 如果没有下一页规则或没有下一页URL，直接返回
    if (nextUrls.isEmpty) {
      return firstContent;
    }

    final contentList = <String>[firstContent];
    final visitedUrls = <String>{baseUrl};

    // 单页循环模式：nextUrls 只有一个URL
    if (nextUrls.length == 1) {
      var nextUrl = nextUrls[0];
      var pageCount = 1;

      while (nextUrl.isNotEmpty &&
          !visitedUrls.contains(nextUrl) &&
          pageCount < maxPages) {
        // 检查是否到达下一章节
        if (nextChapterUrl != null && nextChapterUrl.isNotEmpty) {
          final normalizedNext = _normalizeUrl(nextUrl, source.bookSourceUrl);
          final normalizedChapter = _normalizeUrl(
            nextChapterUrl,
            source.bookSourceUrl,
          );
          if (normalizedNext == normalizedChapter) {
            DiagnosticLogger.log(
              DiagnosticLogger.bookSourceEngine,
              '检测到下一章节URL，停止获取下一页',
            );
            break;
          }
        }

        visitedUrls.add(nextUrl);
        pageCount++;

        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '获取第 $pageCount 页内容: ${DiagnosticLogger.truncate(nextUrl)}',
        );

        try {
          final pageResponse = await _fetchPage(
            nextUrl,
            source,
            book: book,
            chapter: chapter,
            requestContext: requestContext,
            phaseLabel: '章节分页',
          );
          final (
            pageContent,
            pageNextUrls,
            _,
          ) = await _parseChapterContentInternal(
            source,
            pageResponse,
            pageResponse.url,
            jsContext: jsContext,
            chapter: chapter,
          );

          if (pageContent.isNotEmpty) {
            contentList.add(pageContent);
          }

          nextUrl = pageNextUrls.isNotEmpty ? pageNextUrls[0] : '';
        } catch (e) {
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            '获取第 $pageCount 页失败: $e',
          );
          break;
        }
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '本章共 $pageCount 页',
      );
    }
    // 多页并发模式：nextUrls 有多个URL
    else {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '并发获取 ${nextUrls.length} 页内容',
      );

      // 过滤已访问的URL
      final urlsToFetch = nextUrls
          .where((url) => !visitedUrls.contains(url))
          .toList();

      // 并发获取，但控制并发数
      final results = await _fetchPagesWithConcurrency(
        urlsToFetch,
        source,
        book: book,
        chapter: chapter,
        requestContext: requestContext,
        jsContext: jsContext,
        maxConcurrent: maxConcurrent,
      );

      contentList.addAll(results);

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '并发获取完成，共 ${contentList.length} 页',
      );
    }

    return contentList.join('\n');
  }

  /// 解析单页章节内容（内部方法）
  ///
  /// 返回 (内容, 下一页URL列表, 提取的标题)
  Future<(String content, List<String> nextUrls, String? title)>
  _parseChapterContentInternal(
    BookSource source,
    NetworkStrResponse response,
    String baseUrl, {
    Map<String, dynamic>? jsContext,
    BookChapter? chapter,
  }) async {
    final responseBody = response.body!;
    final effectiveJsContext = _prepareChapterContentJsContext(
      jsContext: jsContext,
      responseBody: responseBody,
    );

    // 先检测 WAF 拦截页面
    if (_isWafChallengePage(responseBody)) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '⚠️ 检测到 WAF 拦截页面',
      );
      throw BookSourceAntiBotException(
        message: '网站验证失败，请在浏览器中访问该网站完成验证后重试',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        antiBotType: 'WAF',
        needsWebView: true,
      );
    }

    final rule = source.ruleContent!;
    String? extractedTitle;

    // 调试日志：输出规则和响应体信息
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '解析章节内容 - 规则: ${DiagnosticLogger.truncate(rule.content ?? "null", maxLength: 200)}',
    );
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '解析章节内容 - 响应体长度: ${responseBody.length} 字符',
    );
    DiagnosticLogger.logVerbose(
      DiagnosticLogger.bookSourceEngine,
      '解析章节内容 - 响应体前500字符: ${DiagnosticLogger.truncate(responseBody, maxLength: 500)}',
    );

    // 提取标题（如果有标题规则）
    if (rule.title != null && rule.title!.isNotEmpty) {
      try {
        final titleResult = await _extractValue(
          rule.title,
          responseBody,
          baseUrl,
          context: effectiveJsContext,
          source: source,
        );
        if (titleResult != null && titleResult.isNotEmpty) {
          extractedTitle = titleResult;
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '提取到标题: $extractedTitle',
          );
        }
      } catch (e) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          '标题提取失败: $e',
        );
      }
    }

    // 提取正文内容
    String chapterContent =
        await _extractValue(
          rule.content,
          responseBody,
          baseUrl,
          context: effectiveJsContext,
          source: source,
        ) ??
        '';

    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '解析章节内容 - _extractValue 返回: ${chapterContent.length} 字符',
    );
    if (chapterContent.isNotEmpty) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '解析章节内容 - 提取结果前500字符: ${DiagnosticLogger.truncate(chapterContent, maxLength: 500)}',
      );
    }

    // 对齐 legado 的“正文优先”思路：当规则执行后得到空内容时，提供统一兜底，
    // 避免出现“流程成功但正文为空”的假成功状态。
    // 仅在漫画源或 JS 主导的正文规则下启用，降低对普通文本源的干扰。
    if (chapterContent.trim().isEmpty &&
        _shouldApplyChapterContentFallback(source, rule.content, chapter)) {
      final fallbackContent = _buildChapterContentFallback(
        source: source,
        responseBody: responseBody,
        baseUrl: baseUrl,
        contentRule: rule.content ?? '',
      );
      if (fallbackContent.isNotEmpty) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          '正文主规则结果为空，已使用兜底解析（长度: ${fallbackContent.length}）',
        );
        chapterContent = fallbackContent;
      }
    }

    // 提取下一页URL列表
    final nextUrls = <String>[];
    if (rule.nextContentUrl != null && rule.nextContentUrl!.isNotEmpty) {
      try {
        final nextResult = await _ruleAnalyzer.analyze(
          rule.nextContentUrl!,
          responseBody,
          baseUrl: baseUrl,
          context: _mergeAnalyzeContext(
            source: source,
            context: effectiveJsContext,
          ),
        );

        if (nextResult is String && nextResult.isNotEmpty) {
          final absoluteUrl = _normalizeUrl(nextResult, baseUrl);
          if (absoluteUrl.isNotEmpty) {
            nextUrls.add(absoluteUrl);
          }
        } else if (nextResult is List) {
          for (final url in nextResult) {
            if (url != null && url.toString().isNotEmpty) {
              final absoluteUrl = _normalizeUrl(url.toString(), baseUrl);
              if (absoluteUrl.isNotEmpty) {
                nextUrls.add(absoluteUrl);
              }
            }
          }
        }

        if (nextUrls.isNotEmpty) {
          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '检测到下一页URL: ${nextUrls.length} 个',
          );
        }
      } catch (e) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          '下一页URL提取失败: $e',
        );
      }
    }

    // 不再使用“页面关键词 + 内容长度”的启发式 VIP 判定。
    // 该策略会把规则执行失败、反爬拦截、漫画/视频正文等场景误判为 VIP。

    // 应用替换规则（修复：支持 ##regex##replacement 格式）
    // 应用替换规则，若替换后为空则回退到原始提取结果，避免误删内容
    final extractedBeforeReplace = chapterContent;
    chapterContent = await _applyReplaceRegex(
      chapterContent,
      rule.replaceRegex,
      baseUrl: baseUrl,
      context: _mergeAnalyzeContext(
        source: source,
        context: effectiveJsContext,
      ),
    );
    if (chapterContent.isEmpty && extractedBeforeReplace.isNotEmpty) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        'replaceRegex 结果为空，回退到原始内容',
      );
      chapterContent = extractedBeforeReplace;
    }

    if (HtmlFormatter.isFullDocument(chapterContent)) {
      final document = html_parser.parse(chapterContent);
      if (_isChapterInterstitial(document)) {
        return ('', const <String>[], extractedTitle);
      }
      final body = document.body;
      if (body != null) {
        for (final element in body.querySelectorAll(
          'script, style, template',
        )) {
          element.remove();
        }
      }
      chapterContent = body?.innerHtml ?? '';
    }

    // 格式化内容 - 对齐 Kotlin 版本的 HtmlFormatter 实现
    // 根据书源类型使用不同策略:
    // - bookSourceType == 2 表示漫画，使用 formatKeepImg 保留图片标签
    // - 智能检测：如果内容包含 <img> 标签，也当作漫画处理
    final containsImgTag = chapterContent.contains('<img');
    final isManga = source.bookSourceType == 2 || containsImgTag;

    if (containsImgTag && source.bookSourceType != 2) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '检测到 <img> 标签但 bookSourceType=${source.bookSourceType}，自动切换为漫画模式',
      );
    }

    final formatter = HtmlFormatter();
    if (isManga) {
      // 漫画/图片内容：使用 formatKeepImg 保留图片标签并规范化
      chapterContent = formatter.formatKeepImg(
        chapterContent,
        baseUrl: baseUrl,
      );
    } else {
      // 文本内容：使用标准 format 方法（移除所有HTML标签）
      chapterContent = formatter.format(chapterContent);
    }

    // HTML实体解码（对齐 Kotlin 的 StringEscapeUtils.unescapeHtml4）
    if (chapterContent.contains('&')) {
      chapterContent = HtmlFormatter.fullUnescape(chapterContent);
    }

    // 章节正文段首缩进：
    // Dart 的 trim/trimLeft 会把全角空格（\u3000）当作空白删除，
    // 这会造成“每章第一段”缩进消失；这里对章节正文做一次兜底补齐。
    if (!isManga) {
      chapterContent = ChapterTextFormatter.ensureFirstParagraphIndent(
        chapterContent,
      );
    }

    return (chapterContent, nextUrls, extractedTitle);
  }

  /// 判断章节正文是否应启用兜底解析。
  ///
  /// 兜底仅对漫画源或 JS 主导规则生效，避免影响普通文本源。
  bool _shouldApplyChapterContentFallback(
    BookSource source,
    String? contentRule,
    BookChapter? chapter,
  ) {
    // VIP/付费章节只采用正文规则实际提取到的内容，避免把整张拦截页兜底成正文。
    // 非空预览片段会原样进入后续格式化，不要求达到特定长度。
    if (chapter?.isVip == true || chapter?.isPay == true) {
      return false;
    }
    if (source.bookSourceType == 2) {
      return true;
    }
    return _isJavaScriptDrivenRule(contentRule);
  }

  bool _isJavaScriptDrivenRule(String? contentRule) {
    final rule = contentRule?.trim() ?? '';
    if (rule.isEmpty) {
      return false;
    }
    return rule.startsWith('<js>') ||
        rule.startsWith('@js:') ||
        rule.contains('<js>') ||
        rule.contains('@js:');
  }

  /// 构建章节正文兜底内容。
  ///
  /// 按漫画格式（保留 img）或文本格式进行 HTML 清洗。
  String _buildChapterContentFallback({
    required BookSource source,
    required String responseBody,
    required String baseUrl,
    required String contentRule,
  }) {
    // A failed rule provides no basis for treating whole-page images as panels.
    if (responseBody.trim().isEmpty ||
        HtmlFormatter.isFullDocument(responseBody)) {
      return '';
    }

    final isJsonPayload = _looksLikeJsonPayload(responseBody);
    if (isJsonPayload) {
      // 漫画/JS 正文场景下，JSON 响应不应直接回退为整段文本（会在阅读器显示原始 JSON）。
      // 先尝试提取图片链接；提取不到时返回空，避免把 JSON 当正文展示。
      final imageHtml = _extractImageHtmlFromPayload(
        responseBody,
        baseUrl: baseUrl,
      );
      if (imageHtml.trim().isNotEmpty) {
        return imageHtml.trim();
      }
      if (source.bookSourceType == 2 || _isJavaScriptDrivenRule(contentRule)) {
        return '';
      }
    }

    final formatter = HtmlFormatter();
    final containsImgTag = responseBody.contains('<img');
    final useMangaFormatter = source.bookSourceType == 2 || containsImgTag;

    var fallback = useMangaFormatter
        ? formatter.formatKeepImg(responseBody, baseUrl: baseUrl)
        : formatter.format(responseBody);

    if (fallback.contains('&')) {
      fallback = HtmlFormatter.fullUnescape(fallback);
    }

    return fallback.trim();
  }

  static final _interstitialHeading = RegExp(
    r'^(?:(?:(?:site|website|system|server)\s+(?:is\s+)?)?(?:undergoing|under)\s+maintenance\b'
    r'|(?:scheduled\s+)?maintenance\b|service unavailable\b|access denied\b'
    r'|just a moment\b|attention required\b|checking your browser\b'
    r'|verify (?:that )?you are human\b|security check\b'
    r'|(?:网站|站点|系统|服务器)(?:正在|暂时)?维护|正在维护|暂停服务|访问受限|请完成安全验证)',
    caseSensitive: false,
  );

  bool _isChapterInterstitial(dom.Document document) {
    return document.querySelector(
              '#cf-browser-verification, #challenge-form',
            ) !=
            null ||
        document
            .querySelectorAll('meta[http-equiv]')
            .any(
              (meta) =>
                  meta.attributes['http-equiv']?.trim().toLowerCase() ==
                  'refresh',
            ) ||
        document
            .querySelectorAll('title, h1')
            .any(
              (heading) => _interstitialHeading.hasMatch(heading.text.trim()),
            );
  }

  bool _looksLikeJsonPayload(String payload) {
    final trimmed = payload.trimLeft();
    return trimmed.startsWith('{') || trimmed.startsWith('[');
  }

  String _extractImageHtmlFromPayload(
    String payload, {
    required String baseUrl,
  }) {
    if (payload.isEmpty) return '';

    var normalized = payload;
    normalized = normalized.replaceAll(r'\/', '/');
    normalized = normalized.replaceAll(r'\u002F', '/');

    final imageUrlRegex = RegExp(
      r'''(?:https?:\/\/|\/\/|\/)[^\s"'\\<>]+?\.(?:jpg|jpeg|png|webp|gif|bmp)(?:\?[^\s"'\\<>]*)?''',
      caseSensitive: false,
    );

    final urls = <String>{};
    for (final match in imageUrlRegex.allMatches(normalized)) {
      final rawUrl = match.group(0);
      if (rawUrl == null || rawUrl.isEmpty) continue;
      final normalizedUrl = rawUrl.startsWith('//')
          ? 'https:$rawUrl'
          : _normalizeUrl(rawUrl, baseUrl);
      if (normalizedUrl.isNotEmpty) {
        urls.add(normalizedUrl);
      }
      if (urls.length >= 300) break;
    }

    if (urls.isEmpty) {
      return '';
    }

    final buffer = StringBuffer();
    for (final url in urls) {
      buffer.writeln('<img src="$url">');
    }
    return buffer.toString();
  }

  /// 应用替换规则（支持 JS 与正则组合）
  Future<String> _applyReplaceRegex(
    String content,
    String? replaceRegex, {
    String? baseUrl,
    Map<String, dynamic>? context,
  }) async {
    if (replaceRegex == null || replaceRegex.isEmpty) {
      return content;
    }

    var processed = content;

    // 多个替换规则用 && 分隔，逐条执行
    final rules = replaceRegex.split('&&');
    for (final rule in rules) {
      final trimmedRule = rule.trim();
      if (trimmedRule.isEmpty) continue;

      final needsRuleAnalyzer = _looksLikeRuleSyntax(trimmedRule);
      final probablyJsRule =
          trimmedRule.toLowerCase().startsWith('@js:') ||
          trimmedRule.contains('<js>');

      if (needsRuleAnalyzer) {
        // 使用通用规则解析器执行 JS/复杂规则，与 Android 版行为保持一致
        try {
          final result = await _ruleAnalyzer.analyze(
            trimmedRule,
            processed,
            baseUrl: baseUrl,
            context: context,
          );
          processed = _stringifyRuleResult(result, processed);
          continue;
        } catch (e) {
          if (probablyJsRule) {
            // JS 解析失败时保持原内容，避免误替换
            DiagnosticLogger.logWarning(
              DiagnosticLogger.bookSourceEngine,
              'replaceRegex(JS) 执行失败，保持原内容: $e',
            );
            continue;
          }
          // 对非 JS 规则，回退到正则兜底，避免遗漏替换
          DiagnosticLogger.logWarning(
            DiagnosticLogger.bookSourceEngine,
            'replaceRegex(规则解析) 执行失败，尝试正则兜底: $e',
          );
        }
      }

      // 兜底：保持原有的简单正则替换逻辑
      try {
        final parts = trimmedRule.split('##');

        String pattern;
        String replacement = '';

        if (parts.length == 1) {
          pattern = parts[0];
        } else if (parts.length == 2) {
          pattern = parts[0].isEmpty ? parts[1] : parts[0];
        } else {
          pattern = parts[0].isEmpty ? parts[1] : parts[0];
          replacement = parts.length > 2 ? parts[2] : '';
        }

        if (pattern.isNotEmpty) {
          processed = processed.replaceAll(RegExp(pattern), replacement);
        }
      } catch (e) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          'replaceRegex 执行失败: $e (规则: ${DiagnosticLogger.truncate(trimmedRule)})',
        );
      }
    }

    return processed;
  }

  /// 将规则执行结果安全转为字符串
  String _stringifyRuleResult(dynamic result, String fallback) {
    if (result == null) return fallback;
    if (result is String) return result;
    if (result is List) {
      return result.map((e) => e?.toString() ?? '').join('\n');
    }
    return result.toString();
  }

  /// 判断是否需要走规则解析器（而非简单正则替换）
  ///
  /// 参考 Android AnalyzeRule：出现 JS、XPath/JSONPath、@get/@put/{{}} 等规则语法时，
  /// 应交给规则引擎处理，以支持书源内的动态解码/变量替换。
  bool _looksLikeRuleSyntax(String rule) {
    final r = rule.trim();
    if (r.isEmpty) return false;

    final lower = r.toLowerCase();
    if (lower.startsWith('@js:') || r.contains('<js>')) return true;
    if (lower.startsWith('@css:') ||
        lower.startsWith('@xpath:') ||
        lower.startsWith('@json:')) {
      return true;
    }
    if (r.startsWith(r'$.') || r.startsWith(r'$[') || r.startsWith('//')) {
      return true;
    }
    if (r.startsWith(':')) return true; // Kotlin all-in-one 前缀
    if (lower.startsWith('@') && !lower.startsWith('@@')) return true;
    if (r.contains('{{') ||
        lower.contains('@get:') ||
        lower.contains('@put:')) {
      return true;
    }
    return false;
  }

  bool _isDataUrl(String url) => url.trimLeft().startsWith('data:');

  bool _isDisabledPlaceholderUrl(String rawUrl) {
    const placeholders = <String>{
      '-',
      '#',
      'null',
      'undefined',
      '[]',
      '[object Object]',
    };
    return placeholders.contains(rawUrl);
  }

  /// 解码 data: URL 的内容为原始字节。
  ///
  /// 说明：
  /// - 第三方书源常用 `data:;base64,...` 作为“内部协议”，承载 ID/JSON 等内容
  /// - 这类 URL 不应走 HTTP 请求，而应在本地解码后交给规则引擎继续处理
  Uint8List _decodeDataUrlToBytes(String dataUrl) {
    try {
      final uriData = UriData.parse(dataUrl);
      return uriData.contentAsBytes();
    } catch (_) {
      // 兜底：手动解析 `data:...,...` 结构
      try {
        final commaIndex = dataUrl.indexOf(',');
        if (commaIndex < 0) return Uint8List(0);
        final meta = dataUrl.substring(0, commaIndex);
        final payload = dataUrl.substring(commaIndex + 1);
        if (meta.contains(';base64')) {
          return Uint8List.fromList(base64Decode(payload));
        }
        return Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
      } catch (_) {
        return Uint8List(0);
      }
    }
  }

  NetworkStrResponse _buildDataUrlResponse(
    String dataUrl, {
    bool encodeBytesAsHex = false,
  }) {
    final bytes = _decodeDataUrlToBytes(dataUrl);
    final response = Response<Uint8List>(
      requestOptions: RequestOptions(path: dataUrl),
      statusCode: 200,
      statusMessage: 'OK',
      data: bytes,
    );
    return NetworkStrResponse.fromResponse(
      response,
      encodeBytesAsHex: encodeBytesAsHex,
    );
  }

  /// 构建可变的书籍 JS 上下文
  ///
  /// 用于支持 `{{book.xxx}}` 模板在搜索/发现列表场景下的字段回填。
  /// 当元素本身是 JSON 对象时，先把其字段作为初始 book 上下文，后续字段解析结果再持续写回。
  Map<String, dynamic> _buildMutableBookJsContext(dynamic bookElement) {
    final bookContext = <String, dynamic>{};
    if (bookElement is Map) {
      for (final entry in bookElement.entries) {
        final key = entry.key?.toString();
        if (key == null || key.isEmpty) continue;
        bookContext[key] = _sanitizeForJson(entry.value);
      }
    }
    return <String, dynamic>{'book': bookContext};
  }

  /// 获取单页内容（用于多页获取）
  Future<NetworkStrResponse> _fetchPage(
    String url,
    BookSource source, {
    Book? book,
    BookChapter? chapter,
    BookSourceRequestContext? requestContext,
    String phaseLabel = '多页抓取',
  }) async {
    // 对齐 Android: getContentAwait 使用 book.tocUrl 作为 baseUrl
    final pageBaseUrl = book?.tocUrl.isNotEmpty == true
        ? book!.tocUrl
        : (book?.bookUrl.isNotEmpty == true
              ? book!.bookUrl
              : source.bookSourceUrl);
    final analyzeUrl = AnalyzeUrl(
      originalUrl: url,
      baseUrl: pageBaseUrl,
      ruleAnalyzer: _ruleAnalyzer,
      bookSource: source, // 传入书源，支持 source.getKey() 等 JS 调用
      book: book,
      chapter: chapter,
      requestContext: requestContext,
    );
    await analyzeUrl.init();

    final headers = await _resolveHeaders(
      source,
      requestUrl: analyzeUrl.getUrl(),
    );
    final requestHeaders = <String, String>{};
    if (headers != null) {
      requestHeaders.addAll(headers);
    }
    if (analyzeUrl.getHeaders() != null) {
      requestHeaders.addAll(analyzeUrl.getHeaders()!);
    }
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '[多页抓取] 请求头摘要: ${_formatHeadersForLog(requestHeaders)}',
    );

    final NetworkStrResponse networkResponse;
    if (_isDataUrl(analyzeUrl.getUrl())) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '[多页抓取] 检测到 data: URL，跳过网络请求，直接解码',
      );
      networkResponse = _buildDataUrlResponse(
        analyzeUrl.getUrl(),
        encodeBytesAsHex: analyzeUrl.hasResponseType(),
      );
    } else {
      final response = await _readHttpPage(
        source,
        analyzeUrl,
        analyzeUrl.getUrl(),
        requestHeaders,
        cancelToken: requestContext?.cancelToken,
      );
      networkResponse = NetworkStrResponse.fromResponse(
        response,
        encodeBytesAsHex: analyzeUrl.hasResponseType(),
      );
    }
    final processedResponse = await _executeLoginCheckJsIfNeeded(
      source: source,
      response: networkResponse,
      requestUrl: analyzeUrl.getUrl(),
      phaseLabel: phaseLabel,
    );
    _logApiEnvelopeIfPresent(phaseLabel, processedResponse);
    return processedResponse;
  }

  /// 并发获取多页内容（带并发限制）
  Future<List<String>> _fetchPagesWithConcurrency(
    List<String> urls,
    BookSource source, {
    Book? book,
    BookChapter? chapter,
    BookSourceRequestContext? requestContext,
    Map<String, dynamic>? jsContext,
    int maxConcurrent = 3,
  }) async {
    if (urls.isEmpty) return [];

    final results = <String>[];
    final urlQueue = List<String>.from(urls);
    final activeFutures = <Future<String?>>[];
    final futureToUrl = <Future<String?>, String>{};

    while (urlQueue.isNotEmpty || activeFutures.isNotEmpty) {
      // 填充到最大并发数
      while (activeFutures.length < maxConcurrent && urlQueue.isNotEmpty) {
        final url = urlQueue.removeAt(0);
        final future = _fetchAndParseContentOnly(
          url,
          source,
          book: book,
          chapter: chapter,
          requestContext: requestContext,
          jsContext: jsContext,
        );
        activeFutures.add(future);
        futureToUrl[future] = url;
      }

      if (activeFutures.isNotEmpty) {
        // 等待任意一个完成
        final completed = await Future.any(activeFutures);

        // 找到完成的 future
        Future<String?>? completedFuture;
        for (final f in activeFutures) {
          try {
            // 尝试获取结果，如果能立即获取说明是完成的
            await f.timeout(Duration.zero);
            completedFuture = f;
            break;
          } catch (_) {
            // 超时说明未完成，继续
          }
        }

        if (completedFuture != null) {
          activeFutures.remove(completedFuture);
          if (completed != null && completed.isNotEmpty) {
            results.add(completed);
          }
        }
      }
    }

    return results;
  }

  /// 获取并解析单页内容（仅返回内容，用于并发获取）
  Future<String?> _fetchAndParseContentOnly(
    String url,
    BookSource source, {
    Book? book,
    BookChapter? chapter,
    BookSourceRequestContext? requestContext,
    Map<String, dynamic>? jsContext,
  }) async {
    try {
      final response = await _fetchPage(
        url,
        source,
        book: book,
        chapter: chapter,
        requestContext: requestContext,
        phaseLabel: '章节分页',
      );
      if (!response.isSuccess || response.body == null) {
        return null;
      }

      final (content, _, _) = await _parseChapterContentInternal(
        source,
        response,
        response.url,
        jsContext: jsContext,
        chapter: chapter,
      );
      return content;
    } catch (e) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '获取页面失败: ${DiagnosticLogger.truncate(url)}, 错误: $e',
      );
      return null;
    }
  }

  /// URL 标准化（相对URL转绝对URL）
  String _normalizeUrl(String url, String baseUrl) {
    if (url.isEmpty) return '';

    // 已经是绝对URL
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    // 协议相对URL
    if (url.startsWith('//')) {
      final baseUri = Uri.tryParse(baseUrl);
      if (baseUri != null) {
        return '${baseUri.scheme}:$url';
      }
      return 'https:$url';
    }

    // 相对URL
    final baseUri = Uri.tryParse(baseUrl);
    if (baseUri != null) {
      return baseUri.resolve(url).toString();
    }

    return url;
  }

  /// 提取规则值（从 DOM 元素）
  Future<String?> _extractValueFromElement(
    String? rule,
    dynamic element,
    String baseUrl, {
    Map<String, dynamic>? context,
    BookSource? source,
    bool preserveEmpty = false,
  }) async {
    if (rule == null || rule.isEmpty) {
      return null;
    }

    try {
      // 合并 context，确保 source 被注入到 JS 环境
      final mergedContext = _mergeAnalyzeContext(
        source: source,
        context: context,
      );

      final result = await _ruleAnalyzer.analyze(
        rule,
        element, // 直接传递元素，可以是字符串或 DOM 元素
        baseUrl: baseUrl,
        context: mergedContext,
      );

      if (result == null) {
        return null;
      }

      // 处理不同的返回类型
      if (result is List) {
        if (result.isEmpty) return preserveEmpty ? '' : null;
        // 与 _extractValue 行为保持一致：列表取首个有效文本
        final first = result.first;
        if (first is dom.Element) {
          final text = first.text.trim();
          return text.isEmpty ? null : text;
        }
        final text = first?.toString().trim();
        return !preserveEmpty && text == '' ? null : text;
      }

      if (result is dom.Element) {
        final text = result.text.trim();
        return text.isEmpty ? null : text;
      }

      final text = result.toString().trim();
      return !preserveEmpty && text.isEmpty ? null : text;
    } catch (e) {
      if (_ruleAnalyzer.activeCancelToken?.isCancelled == true) rethrow;
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '规则值提取失败 (元素)',
        error: e,
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '规则: ${DiagnosticLogger.truncate(rule)}',
      );
      return null;
    }
  }

  /// 提取书籍 URL（对复合 `prefix@js:` 规则提供最小影响回退）
  ///
  /// 某些书源会先用 `@href` 取相对链接，再通过 `@js:` 用正则提取/改写。
  /// 当 JS 规则因为站点结构变化失败时，换源搜索最关键的损失是 bookUrl 为空，
  /// 进而整条结果被跳过。这里仅对 `bookUrl` 字段做窄范围回退：
  /// 若规则属于 URL 属性型复合规则，且主规则返回空，则回退到前缀规则结果。
  Future<String?> _extractBookUrlFromElementWithFallback(
    String? rule,
    dynamic element,
    String baseUrl, {
    Map<String, dynamic>? context,
    BookSource? source,
  }) async {
    final primaryResult = await _extractValueFromElement(
      rule,
      element,
      baseUrl,
      context: context,
      source: source,
    );
    if (primaryResult != null && primaryResult.isNotEmpty) {
      return primaryResult;
    }

    final prefixFallback = await _extractCompositeUrlPrefixFallback(
      rule,
      element,
      baseUrl,
      context: context,
      source: source,
      fieldName: 'bookUrl',
    );
    if (prefixFallback != null && prefixFallback.isNotEmpty) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        'bookUrl 复合规则 JS 处理失败，已回退到前缀规则结果: '
        '${DiagnosticLogger.truncate(prefixFallback)}',
      );
    }
    return prefixFallback;
  }

  /// 对 URL 属性型复合规则提取前缀部分并尝试回退。
  Future<String?> _extractCompositeUrlPrefixFallback(
    String? rule,
    dynamic content,
    String baseUrl, {
    Map<String, dynamic>? context,
    BookSource? source,
    required String fieldName,
  }) async {
    final prefixRule = _extractCompositeUrlPrefixRule(rule);
    if (prefixRule == null) {
      return null;
    }

    try {
      final mergedContext = _mergeAnalyzeContext(
        source: source,
        context: context,
      );
      final prefixResult = await _ruleAnalyzer.analyze(
        prefixRule,
        content,
        baseUrl: baseUrl,
        context: mergedContext,
      );
      final text = _stringifyRuleResult(prefixResult, '').trim();
      if (text.isEmpty) {
        return null;
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '$fieldName 复合规则前缀回退命中: '
        '${DiagnosticLogger.truncate(prefixRule)}',
      );
      return text;
    } catch (e) {
      if (_ruleAnalyzer.activeCancelToken?.isCancelled == true) rethrow;
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '$fieldName 复合规则前缀回退失败: $e',
      );
      return null;
    }
  }

  /// 提取适合回退的复合 URL 前缀规则。
  ///
  /// 仅对 `...@href@js:` / `...@src@js:` 这类“先取 URL 属性，再 JS 处理”的规则生效，
  /// 避免把更广义的复合规则误判为可安全回退。
  String? _extractCompositeUrlPrefixRule(String? rule) {
    if (rule == null) return null;
    final trimmedRule = rule.trim();
    if (!trimmedRule.contains('@js:') ||
        trimmedRule.startsWith('@js:') ||
        trimmedRule.startsWith('<js>')) {
      return null;
    }

    final jsIndex = trimmedRule.indexOf('@js:');
    if (jsIndex <= 0) {
      return null;
    }

    final prefixRule = trimmedRule.substring(0, jsIndex).trim();
    if (prefixRule.isEmpty) {
      return null;
    }

    final lowerPrefixRule = prefixRule.toLowerCase();
    final isUrlAttributeRule =
        lowerPrefixRule.contains('@href') || lowerPrefixRule.contains('@src');
    if (!isUrlAttributeRule) {
      return null;
    }

    return prefixRule;
  }

  /// 提取规则值（原有方法，用于字符串内容）
  ///
  /// 对齐 Kotlin 版本的 AnalyzeByJSoup.getString 行为：
  /// - 当结果为列表时，所有元素的文本用换行符连接
  /// - 当结果为单个元素时，直接返回其文本
  Future<String?> _extractValue(
    String? rule,
    String content,
    String baseUrl, {
    Map<String, dynamic>? context,
    BookSource? source,
    bool preserveEmpty = false,
  }) async {
    if (rule == null || rule.isEmpty) {
      return null;
    }

    final usesTwoPhase = source != null && _needsTwoPhaseExecution(rule);

    try {
      // 合并 context，确保 source 被注入到 JS 环境
      final mergedContext = _mergeAnalyzeContext(
        source: source,
        context: context,
      );

      final result = usesTwoPhase
          ? await _ruleAnalyzer.analyzeWithTwoPhaseExecution(
              rule,
              content,
              baseUrl: baseUrl,
              context: mergedContext,
              httpExecutor: _createHttpExecutor(source, baseUrl: baseUrl),
            )
          : await _ruleAnalyzer.analyze(
              rule,
              content,
              baseUrl: baseUrl,
              context: mergedContext,
            );

      // 处理空值情况
      if (result == null) {
        return null;
      }

      // 处理列表结果
      // 对齐 Kotlin 版本 AnalyzeByJSoup.getString：多个结果用换行符连接
      if (result is List) {
        if (result.isEmpty) {
          return preserveEmpty ? '' : null;
        }

        // 提取所有元素的文本内容
        final textList = <String>[];
        for (final item in result) {
          if (item == null) continue;

          String? text;
          if (item is dom.Element) {
            // DOM 元素：提取其文本内容
            text = item.text.trim();
          } else {
            // 其他类型：转换为字符串
            text = item.toString().trim();
          }

          if (text.isNotEmpty) {
            textList.add(text);
          }
        }

        if (textList.isEmpty) {
          return preserveEmpty ? '' : null;
        }

        // 单个结果直接返回，多个结果用换行符连接
        if (textList.length == 1) {
          return textList.first;
        }
        return textList.join('\n');
      }

      // 如果是单个 DOM 元素，提取其文本内容
      if (result is dom.Element) {
        return result.text.trim();
      }

      // 转换为字符串并清理
      final stringValue = result.toString().trim();

      // 如果字符串为空,返回null
      return !preserveEmpty && stringValue.isEmpty ? null : stringValue;
    } catch (e, stackTrace) {
      if (_ruleAnalyzer.activeCancelToken?.isCancelled == true) rethrow;
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        '规则值提取失败',
        error: e,
        stackTrace: stackTrace,
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        '规则: ${DiagnosticLogger.truncate(rule)}',
      );
      if (usesTwoPhase) {
        throw BookSourceJsException(
          message: '同步 JS HTTP 回放失败',
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          jsCode: DiagnosticLogger.truncate(rule, maxLength: 300),
          jsErrorType: 'jsReplay',
          cause: e,
          stackTrace: stackTrace,
        );
      }
      return null;
    }
  }

  /// 获取基础URL
  String _getBaseUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return '${uri.scheme}://${uri.host}';
    } catch (e) {
      return url;
    }
  }

  /// 解析URL - 将相对URL转换为绝对URL
  String _resolveUrl(String url, String baseUrl) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return trimmed;
    }

    // 兼容 legado Android：url,{options} 语法
    // 说明：
    // - 章节/正文 URL 也可能带 URL 选项（如 charset、type、js 等）
    // - 直接 Uri.parse() 解析带 `{...}` 的 URL 会抛异常
    // - data:;base64,...,{...} 会触发 Dart 对 data URI 的 base64 校验，导致 Invalid base64 data
    final (urlPart, optionsPart) = _splitUrlAndOptions(trimmed);
    final fixedUrlPart = _fixConcatenatedAbsoluteUrl(urlPart);
    if (fixedUrlPart != urlPart) {
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '修复异常拼接URL: ${DiagnosticLogger.truncate(urlPart)} -> ${DiagnosticLogger.truncate(fixedUrlPart)}',
      );
    }
    String recombine(String resolved) {
      if (optionsPart == null || optionsPart.isEmpty) return resolved;
      return '$resolved,$optionsPart';
    }

    // data: 视为绝对 URL，且不要交给 Uri.parse 做 base64 校验（Android 侧更宽松）
    if (fixedUrlPart.startsWith('data:')) {
      return recombine(fixedUrlPart);
    }

    // Already absolute URL
    if (fixedUrlPart.startsWith('http://') ||
        fixedUrlPart.startsWith('https://')) {
      return recombine(fixedUrlPart);
    }

    // 其它 scheme（如 ftp:, magnet:, about: 等）也视为绝对 URL，直接返回
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(fixedUrlPart)) {
      return recombine(fixedUrlPart);
    }

    try {
      // baseUrl 也可能携带 `,{options}`，先剥离选项避免 Uri.parse 失败
      final (baseUrlPart, _) = _splitUrlAndOptions(baseUrl);
      final base = Uri.parse(baseUrlPart);
      final resolved = base.resolve(fixedUrlPart);
      return recombine(resolved.toString());
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        'URL解析失败',
        error: e,
      );
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.bookSourceEngine,
        'URL: ${DiagnosticLogger.truncate(trimmed)}, 基础URL: ${DiagnosticLogger.truncate(baseUrl)}',
      );
      return recombine(fixedUrlPart);
    }
  }

  /// 修复异常拼接的绝对 URL（例如 `https://a.comhttp://b.com/path`）
  ///
  /// 仅在第二个 `http(s)` scheme 出现在 host 段（第一个 `/` 之前）时才修复，避免误伤
  /// query/path 中的 `http://...` 字符串。
  String _fixConcatenatedAbsoluteUrl(String url) {
    final trimmed = url.trim();
    final lower = trimmed.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return trimmed;
    }

    final schemeSep = lower.indexOf('://');
    if (schemeSep < 0) return trimmed;
    final authorityStart = schemeSep + 3;
    // authority 结束位置：第一个出现的 / ? # 之一
    int authorityEnd = trimmed.length;
    for (final sep in const ['/', '?', '#']) {
      final idx = trimmed.indexOf(sep, authorityStart);
      if (idx != -1 && idx < authorityEnd) {
        authorityEnd = idx;
      }
    }

    int secondIndex = lower.indexOf('http://', authorityStart);
    final secondHttps = lower.indexOf('https://', authorityStart);
    if (secondIndex == -1 || (secondHttps != -1 && secondHttps < secondIndex)) {
      secondIndex = secondHttps;
    }
    if (secondIndex == -1) {
      // 兼容缺少冒号的畸形 scheme：http// 或 https//
      int secondNoColon = lower.indexOf('http//', authorityStart);
      final secondNoColonHttps = lower.indexOf('https//', authorityStart);
      if (secondNoColon == -1 ||
          (secondNoColonHttps != -1 && secondNoColonHttps < secondNoColon)) {
        secondNoColon = secondNoColonHttps;
      }
      secondIndex = secondNoColon;
    }

    if (secondIndex <= 0 || secondIndex >= authorityEnd) return trimmed;

    final prefix = trimmed.substring(0, secondIndex);
    final prefixUri = Uri.tryParse(prefix);
    if (prefixUri == null || !prefixUri.hasScheme || prefixUri.host.isEmpty) {
      return trimmed;
    }

    var secondPart = trimmed.substring(secondIndex);
    final secondLower = secondPart.toLowerCase();
    if (secondLower.startsWith('http//')) {
      secondPart = 'http://${secondPart.substring(6)}';
    } else if (secondLower.startsWith('https//')) {
      secondPart = 'https://${secondPart.substring(7)}';
    }

    final secondUri = Uri.tryParse(secondPart);
    if (secondUri == null || !secondUri.hasScheme || secondUri.host.isEmpty) {
      return trimmed;
    }

    final path = secondUri.path.isNotEmpty ? secondUri.path : '/';
    final query = secondUri.hasQuery ? '?${secondUri.query}' : '';
    final fragment = secondUri.hasFragment ? '#${secondUri.fragment}' : '';
    return '${prefixUri.origin}$path$query$fragment';
  }

  /// 分离 `url,{options}` 结构（仅用于避免 Uri.parse 解析失败）
  ///
  /// 返回：(urlPart, optionsPart?)
  (String, String?) _splitUrlAndOptions(String raw) =>
      AnalyzeUrl.splitRawRequestOptions(raw);

  /// 生成目录分页去重签名（用于识别“同 URL 不同 body”的分页请求）
  ///
  /// 设计目标：
  /// - GET：以 URL 去重
  /// - POST/PUT 等：以 method + URL + body 去重
  /// - 解析失败时退回到 `GET + URL + options`，保证稳定且可调试
  String _buildTocVisitKey(String raw) {
    final (urlPart, optionsPart) = _splitUrlAndOptions(raw);
    final normalizedUrl = _fixConcatenatedAbsoluteUrl(urlPart.trim());
    if (normalizedUrl.isEmpty) return '';

    if (optionsPart == null || optionsPart.isEmpty) {
      return 'GET|$normalizedUrl';
    }

    final parsed = LenientJsonDecoder.decode(optionsPart);
    if (parsed is! Map) {
      return 'GET|$normalizedUrl|${optionsPart.trim()}';
    }

    final options = Map<String, dynamic>.from(parsed);
    final method =
        (options['method']?.toString().trim().toUpperCase() ?? 'GET');

    String body = '';
    if (options.containsKey('body') && options['body'] != null) {
      final rawBody = options['body'];
      if (rawBody is String) {
        body = rawBody.trim();
      } else if (rawBody is Map || rawBody is List) {
        body = jsonEncode(_sanitizeForJson(rawBody));
      } else {
        body = rawBody.toString().trim();
      }
    }

    return '$method|$normalizedUrl|$body';
  }

  /// 判断规则执行结果是否为空
  bool _isRuleResultEmpty(dynamic result) {
    if (result == null) return true;
    if (result is String) return result.trim().isEmpty;
    if (result is List) return result.isEmpty;
    return false;
  }

  /// 判断是否是 XPath 规则
  bool _isXPathLikeRule(String rule) {
    final trimmed = rule.trim();
    final lower = trimmed.toLowerCase();
    return lower.startsWith('@xpath:') ||
        trimmed.startsWith('//') ||
        trimmed.startsWith('/');
  }

  /// 去掉 XPath 中的数字位置谓词（如 `[2]`）
  ///
  /// 仅用于空结果兜底场景，避免因站点结构调整导致目录完全为空。
  String _relaxXPathNumericPredicates(String rule) {
    final trimmed = rule.trim();
    final lower = trimmed.toLowerCase();
    final hasPrefix = lower.startsWith('@xpath:');
    final xpathBody = hasPrefix ? trimmed.substring(7).trim() : trimmed;

    final relaxedBody = xpathBody.replaceAll(RegExp(r'\[\s*\d+\s*\]'), '');
    if (relaxedBody == xpathBody) {
      return trimmed;
    }

    return hasPrefix ? '@xpath:$relaxedBody' : relaxedBody;
  }

  /// 是否为严格数字 ID（仅允许 0-9）
  bool _isStrictNumericId(String value) {
    return RegExp(r'^\d+$').hasMatch(value.trim());
  }

  /// 为 URL 中空的查询参数补齐 ID（如 `?resourceId=`）
  String _fillEmptyQueryParamsWithId(
    String url,
    String id,
    List<String> paramNames,
  ) {
    var result = url;
    final encodedId = Uri.encodeQueryComponent(id.trim());
    for (final paramName in paramNames) {
      final emptyPatterns = [
        RegExp('([?&])$paramName=\$'), // URL 结尾的空参数：?param=
        RegExp('([?&])$paramName=&\$'), // URL 结尾带尾随&：?param=&
        RegExp('([?&])$paramName=&(?=\\w)'), // URL 中间空参数：?param=&next=
      ];
      for (int i = 0; i < emptyPatterns.length; i++) {
        final pattern = emptyPatterns[i];
        if (!pattern.hasMatch(result)) continue;
        result = result.replaceFirstMapped(pattern, (m) {
          final prefix = m.group(1)!;
          if (i == 2) {
            return '$prefix$paramName=$encodedId&';
          }
          return '$prefix$paramName=$encodedId';
        });
      }
    }
    return result;
  }

  /// 解析书籍信息前用于补齐 query 参数的 ID
  ///
  /// 优先级：
  /// 1. URL query 中已存在的数字 ID（resourceId/bookId/bid/id）
  /// 2. URL 路径末尾数字
  /// 3. 变量上下文中的数字 ID（resourceId/bookId/bid/id）
  String? _resolveBestNumericIdForBookInfo(String url) {
    try {
      final uri = Uri.parse(url);
      const queryKeys = [
        'resourceId',
        'resource_id',
        'bookId',
        'bookid',
        'book_id',
        'bid',
        'id',
      ];
      for (final key in queryKeys) {
        final value = uri.queryParameters[key];
        if (value != null && _isStrictNumericId(value)) {
          return value.trim();
        }
      }
    } catch (_) {}

    final urlWithoutQuery = url.split(RegExp(r'[?#]')).first;
    final tailMatch = RegExp(r'/(\d+)/?$').firstMatch(urlWithoutQuery);
    if (tailMatch != null) {
      final pathId = tailMatch.group(1);
      if (pathId != null && _isStrictNumericId(pathId)) {
        return pathId;
      }
    }

    const contextKeys = [
      'resourceId',
      'resource_id',
      'bookId',
      'bookid',
      'book_id',
      'bid',
      'id',
    ];
    for (final key in contextKeys) {
      final value = _ruleAnalyzer.getVariable(key);
      if (value != null && _isStrictNumericId(value)) {
        return value.trim();
      }
    }
    return null;
  }

  /// 从 kind 字段中提取可用数字 ID
  ///
  /// 常见输入：
  /// - `1151747895`
  /// - `1151747895,玄幻`
  /// - `novel_1151747895`
  String? _extractNumericIdFromKind(String? kind) {
    if (kind == null) return null;
    final trimmed = kind.trim();
    if (trimmed.isEmpty) return null;

    // 先尝试逗号分隔 token 中的纯数字
    for (final token in trimmed.split(RegExp(r'[,，\s]+'))) {
      final t = token.trim();
      if (_isStrictNumericId(t)) {
        return t;
      }
    }

    // 回退：在整体字符串中提取第一个数字片段
    final match = RegExp(r'\d+').firstMatch(trimmed);
    return match?.group(0);
  }

  /// 格式化书名 - 移除特殊字符和多余空格
  String _formatBookName(String name) {
    return name
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[\r\n\t]+'), '');
  }

  /// 格式化作者名 - 移除"作者:"等前缀
  String _formatBookAuthor(String author) {
    return author
        .trim()
        .replaceAll(
          RegExp(r'^(作者|著者|by|author)[:\s：]+', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[\r\n\t]+'), '');
  }

  /// 格式化简介 - 移除HTML标签和多余空格
  String _formatIntro(String intro) {
    return intro
        .trim()
        .replaceAll(RegExp(r'<[^>]*>'), '') // Remove HTML tags
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'&nbsp;'), ' ')
        .replaceAll(RegExp(r'&[a-z]+;'), '') // Remove HTML entities
        .trim();
  }

  /// 格式化分类信息
  ///
  /// 清理 kind 字段中的无效字符：
  /// - 移除 HTML 标签
  /// - 移除零宽字符和其他不可见 Unicode 字符
  /// - 移除控制字符
  /// - 标准化空白字符
  String? _formatKind(String? kind) {
    if (kind == null || kind.isEmpty) {
      return null;
    }

    String cleaned = kind
        .trim()
        .replaceAll(RegExp(r'<[^>]*>'), '') // 移除 HTML 标签
        .replaceAll(RegExp(r'&nbsp;'), ' ')
        .replaceAll(RegExp(r'&[a-z]+;'), '') // 移除 HTML 实体
        // 移除零宽字符（包括零宽空格、零宽连接符等）
        .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF\u00AD]'), '')
        // 移除其他不可见的 Unicode 控制字符
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F-\u009F]'), '')
        // 移除私用区字符（可能显示为方框）
        .replaceAll(RegExp(r'[\uE000-\uF8FF]'), '')
        // 标准化空白字符
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // 如果清理后为空或只剩下标点符号，返回 null
    if (cleaned.isEmpty ||
        RegExp(r'^[\s\p{P}]+$', unicode: true).hasMatch(cleaned)) {
      return null;
    }

    return cleaned;
  }

  /// 确保 WebView 运行时可用
  ///
  /// 与启动阶段预初始化解耦：
  /// - 已初始化直接返回 true
  /// - 未初始化时尝试懒初始化
  /// - 初始化失败返回 false，由上层决定降级或抛错
  Future<bool> _ensureWebViewRuntimeAvailable() async {
    if (WebViewFactory.isInitialized) {
      return true;
    }
    try {
      await WebViewFactory.initialize();
      return true;
    } catch (e) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        'WebView 运行时不可用: $e',
      );
      return false;
    }
  }

  /// 判断搜索错误类型
  ///
  /// 根据响应特征区分错误原因:
  /// - 优先检查 AntiBot 语义错误(Cloudflare/登录/探针页)
  /// - 其次检查网络超时错误
  /// - 最后归类为未知错误
  String _determineSearchErrorType(NetworkStrResponse response) {
    // 1. 优先检查 AntiBot 语义错误
    if (response.antiBotError != null && response.antiBotError!.isNotEmpty) {
      return 'antiBotBlocked';
    }

    // 2. 检查是否为网络/超时错误
    final errorMsg = response.error?.toLowerCase() ?? '';
    if (errorMsg.contains('navigator context not available') ||
        errorMsg.contains('webview 运行时不可用') ||
        errorMsg.contains('webview 平台不可用')) {
      return 'webViewUnavailable';
    }
    if (errorMsg.contains('反爬验证') ||
        errorMsg.contains('cloudflare') ||
        errorMsg.contains('waf')) {
      return 'antiBotBlocked';
    }
    if (errorMsg.contains('timeout') ||
        errorMsg.contains('超时') ||
        errorMsg.contains('connection') ||
        errorMsg.contains('连接') ||
        response.statusCode == 408 ||
        response.statusCode == 504) {
      return 'networkError';
    }

    // 3. 其他 HTTP 错误默认为未知类型
    return 'unknown';
  }

  /// 格式化搜索错误消息
  ///
  /// 根据错误类型返回用户友好的错误提示
  String _formatSearchError(NetworkStrResponse response, String errorType) {
    switch (errorType) {
      case 'antiBotBlocked':
        return '搜索失败: 站点防爬验证未通过 (${response.antiBotError ?? 'Cloudflare/登录验证'})';

      case 'webViewUnavailable':
        return '搜索失败: 当前环境无法使用 WebView（请在应用界面内重试或先完成初始化）';

      case 'networkError':
        return '搜索失败: 网络连接超时或中断 (${response.error ?? '请检查网络连接'})';

      case 'unknown':
      default:
        // 提供更详细的错误信息
        final statusCode = response.statusCode;
        final errorMsg = response.error ?? '未知错误';

        if (statusCode >= 400) {
          return '搜索失败: HTTP $statusCode - $errorMsg';
        }
        return '搜索失败: $errorMsg';
    }
  }

  /// 安全序列化对象为 JSON 兼容格式
  ///
  /// 递归处理 Map/List 中可能包含的 HTML Element 对象，
  /// 将其转换为文本字符串，确保可以被 jsonEncode() 正确序列化
  dynamic _sanitizeForJson(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is dom.Element) {
      // HTML Element 转换为其文本内容
      return value.text;
    }
    if (value is dom.Node) {
      // 其他 DOM 节点也转换为文本
      return value.text;
    }
    if (value is Map) {
      // 递归处理 Map 中的所有值
      return value.map((k, v) => MapEntry(k.toString(), _sanitizeForJson(v)));
    }
    if (value is List) {
      // 递归处理 List 中的所有元素
      return value.map((e) => _sanitizeForJson(e)).toList();
    }
    // 基本类型直接返回
    if (value is String || value is num || value is bool) {
      return value;
    }
    // 其他类型转换为字符串
    return value.toString();
  }

  /// 解析布尔值 - 将字符串转换为布尔值
  bool _parseBooleanValue(String? value) {
    if (value == null || value.trim().isEmpty || value == 'null') {
      return false;
    }

    // Legado 的 String.isTrue 仅将 false/no/not/0 作为假值；
    // 其他非空标记（例如 VIP 文本、等级数字）均视为真。
    return !RegExp(
      r'^(false|no|not|0)$',
      caseSensitive: false,
    ).hasMatch(value.trim());
  }

  /// 检测是否为JavaScript自请求模式
  ///
  /// 特征：规则以 `<js>` 开头，且包含 java.ajax 调用
  /// 这种模式下，JavaScript代码会自己发起HTTP请求，系统不应该预先请求exploreUrl
  bool _isJsSelfRequestMode(String rule) {
    if (rule.isEmpty) return false;

    // 检测规则是否以 <js> 开头
    final trimmedRule = rule.trim();
    if (!trimmedRule.startsWith('<js>')) {
      return false;
    }

    // 检测是否包含 java.ajax 调用（JavaScript内部发起HTTP请求的特征）
    if (!trimmedRule.contains('java.ajax')) {
      return false;
    }

    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '检测到JS自请求模式: 规则以<js>开头且包含java.ajax',
    );

    return true;
  }

  /// 处理JavaScript自请求模式的发现结果解析
  ///
  /// 在这种模式下，JavaScript代码会自己构造URL并发起HTTP请求
  /// 系统只需要将exploreUrl作为baseUrl传递，让JavaScript从中提取参数
  Future<List<SearchBook>> _parseExploreResultsWithJsSelfRequest(
    BookSource source,
    String exploreUrl,
    String sourceBaseUrl,
  ) async {
    final results = <SearchBook>[];

    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      '--- 开始JS自请求模式解析 ---',
    );
    DiagnosticLogger.log(
      DiagnosticLogger.bookSourceEngine,
      'exploreUrl作为baseUrl: ${DiagnosticLogger.truncate(exploreUrl)}',
    );

    if (source.ruleExplore == null) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '书源未配置发现规则',
      );
      return results;
    }

    try {
      final rule = source.ruleExplore!;
      final bookListRule = rule.bookList;

      if (bookListRule == null || bookListRule.isEmpty) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          'bookList规则为空',
        );
        return results;
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '执行JS自请求bookList规则（两阶段执行模式）...',
      );

      // 使用两阶段执行模式处理JavaScript自请求
      // 第一阶段：JavaScript执行时捕获所有java.ajax请求
      // 中间阶段：Dart侧执行HTTP请求并缓存响应
      // 第二阶段：重新执行JavaScript，从缓存获取HTTP响应
      final bookElements = await _ruleAnalyzer.analyzeWithTwoPhaseExecution(
        bookListRule,
        exploreUrl, // 将exploreUrl作为内容传递
        baseUrl: exploreUrl, // 也作为baseUrl，让JavaScript可以解析参数
        httpExecutor: _createHttpExecutor(source, baseUrl: exploreUrl),
      );

      // 处理返回结果
      List<dynamic> bookElementsList;
      if (bookElements is List) {
        bookElementsList = bookElements;
      } else if (bookElements != null) {
        // 单个元素，包装成列表
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          'bookList返回单个元素，包装为列表: ${bookElements.runtimeType}',
        );
        bookElementsList = [bookElements];
      } else {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          'bookList解析结果为空',
        );
        return results;
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '找到 ${bookElementsList.length} 个书籍元素',
      );

      // 解析每个书籍
      int successCount = 0;
      int failureCount = 0;

      for (int i = 0; i < bookElementsList.length; i++) {
        try {
          final bookElement = bookElementsList[i];
          final jsContext = _buildMutableBookJsContext(bookElement);
          final bookContext = jsContext['book'] as Map<String, dynamic>;

          // 对齐 Legado 原版 BookList：先解析 kind，再解析依赖 kind 的 bookUrl。
          final rawName =
              await _extractValueFromElement(
                rule.name,
                bookElement,
                sourceBaseUrl,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawName.isNotEmpty) {
            bookContext['name'] = rawName;
          }

          final rawAuthor =
              await _extractValueFromElement(
                rule.author,
                bookElement,
                sourceBaseUrl,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawAuthor.isNotEmpty) {
            bookContext['author'] = rawAuthor;
          }

          final rawKind = await _extractValueFromElement(
            rule.kind,
            bookElement,
            sourceBaseUrl,
            context: jsContext,
            source: source,
          );
          if (rawKind != null && rawKind.isNotEmpty) {
            bookContext['kind'] = rawKind;
          }

          final rawWordCount = await _extractValueFromElement(
            rule.wordCount,
            bookElement,
            sourceBaseUrl,
            context: jsContext,
            source: source,
          );
          if (rawWordCount != null && rawWordCount.isNotEmpty) {
            bookContext['wordCount'] = rawWordCount;
          }

          final rawLastChapter = await _extractValueFromElement(
            rule.lastChapter,
            bookElement,
            sourceBaseUrl,
            context: jsContext,
            source: source,
          );
          if (rawLastChapter != null && rawLastChapter.isNotEmpty) {
            bookContext['latestChapterTitle'] = rawLastChapter;
          }

          final rawIntro = await _extractValueFromElement(
            rule.intro,
            bookElement,
            sourceBaseUrl,
            context: jsContext,
            source: source,
          );
          if (rawIntro != null && rawIntro.isNotEmpty) {
            bookContext['intro'] = rawIntro;
          }

          final rawCoverUrl = await _extractValueFromElement(
            rule.coverUrl,
            bookElement,
            sourceBaseUrl,
            context: jsContext,
            source: source,
          );
          if (rawCoverUrl != null && rawCoverUrl.isNotEmpty) {
            bookContext['coverUrl'] = rawCoverUrl;
          }

          final rawBookUrl =
              await _extractValueFromElement(
                rule.bookUrl,
                bookElement,
                sourceBaseUrl,
                context: jsContext,
                source: source,
              ) ??
              '';
          if (rawBookUrl.isNotEmpty) {
            bookContext['bookUrl'] = rawBookUrl;
          }

          // 跳过书名或URL为空的项
          if (rawName.isEmpty) {
            failureCount++;
            DiagnosticLogger.logVerbose(
              DiagnosticLogger.bookSourceEngine,
              '  跳过: 书名为空',
            );
            continue;
          }

          // 处理书籍URL
          String bookUrl = rawBookUrl;
          if (bookUrl.isEmpty) {
            // 如果bookUrl为空，尝试从元素中获取id字段构造URL
            if (bookElement is Map && bookElement.containsKey('id')) {
              bookUrl = '${sourceBaseUrl}book/${bookElement['id']}';
            }
          }
          if (bookUrl.isNotEmpty && !bookUrl.startsWith('http')) {
            bookUrl = _resolveUrl(bookUrl, sourceBaseUrl);
          }

          // 处理封面URL
          final coverUrl = rawCoverUrl != null && rawCoverUrl.isNotEmpty
              ? (rawCoverUrl.startsWith('http')
                    ? rawCoverUrl
                    : _resolveUrl(rawCoverUrl, sourceBaseUrl))
              : null;

          // 格式化文本字段
          final name = _formatBookName(rawName);
          final author = _formatBookAuthor(rawAuthor);
          final intro = rawIntro != null ? _formatIntro(rawIntro) : null;

          final result = SearchBook(
            name: name,
            author: author,
            kind: _formatKind(rawKind),
            intro: intro,
            coverUrl: coverUrl,
            bookUrl: bookUrl.isNotEmpty ? bookUrl : sourceBaseUrl,
            latestChapterTitle: rawLastChapter,
            wordCount: rawWordCount,
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            type: source.bookSourceType,
          );

          results.add(result);
          successCount++;

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  成功: ${result.name} - ${result.author}',
          );
        } catch (e, stackTrace) {
          failureCount++;
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.bookSourceEngine,
            '  解析失败 [$i]: $e',
          );
          if (i < 3) {
            DiagnosticLogger.logError(
              DiagnosticLogger.bookSourceEngine,
              '  书籍解析错误 [$i]',
              error: e,
              stackTrace: stackTrace,
            );
          }
        }
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '--- JS自请求模式解析结果统计 ---',
      );
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '成功: $successCount, 失败: $failureCount',
      );
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        DiagnosticLogger.bookSourceEngine,
        'JS自请求模式解析失败',
        error: e,
        stackTrace: stackTrace,
      );
    }

    return results;
  }

  /// 构建 JS 执行上下文
  ///
  /// 包含 book、chapter、nextChapterUrl 等变量，供 JS 规则使用
  Map<String, dynamic> _buildJsContext({
    Book? book,
    BookChapter? chapter,
    String? nextChapterUrl,
  }) {
    final context = <String, dynamic>{};

    // 注入 book 对象
    if (book != null) {
      context['book'] = _buildBookJsObject(book);
      // 兼容部分规则直接访问全局 bookName
      context['bookName'] = book.name;
    }

    // 注入 chapter 对象
    if (chapter != null) {
      context['chapter'] = _buildChapterJsObject(chapter);
      // 便捷变量：直接访问标题
      context['title'] = chapter.title;
    }

    // 注入下一章节URL
    if (nextChapterUrl != null && nextChapterUrl.isNotEmpty) {
      context['nextChapterUrl'] = nextChapterUrl;
    }

    return context;
  }

  /// 构建 Book 的 JS 对象（同时提供 snake_case 与 camelCase 字段）
  ///
  /// 对齐 legado Android：JS 规则可直接访问 `book.totalChapterNum`、
  /// `book.durChapterIndex` 等属性。
  Map<String, dynamic> _buildBookJsObject(Book book) {
    final context = <String, dynamic>{};

    final raw = _sanitizeForJson(book.toJson());
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key.toString();
        context[key] = entry.value;
      }
    }

    _putJsAlias(context, 'bookUrl', book.bookUrl);
    _putJsAlias(context, 'tocUrl', book.tocUrl);
    _putJsAlias(context, 'origin', book.origin);
    _putJsAlias(context, 'originName', book.originName);
    _putJsAlias(context, 'name', book.name);
    _putJsAlias(context, 'author', book.author);
    _putJsAlias(context, 'kind', book.kind);
    _putJsAlias(context, 'customTag', book.customTag);
    _putJsAlias(context, 'coverUrl', book.coverUrl);
    _putJsAlias(context, 'customCoverUrl', book.customCoverUrl);
    _putJsAlias(context, 'intro', book.intro);
    _putJsAlias(context, 'customIntro', book.customIntro);
    _putJsAlias(context, 'charset', book.charset);
    _putJsAlias(context, 'type', book.type);
    _putJsAlias(context, 'group', book.group);
    _putJsAlias(context, 'latestChapterTitle', book.latestChapterTitle);
    _putJsAlias(context, 'latestChapterTime', book.latestChapterTime);
    _putJsAlias(context, 'lastCheckTime', book.lastCheckTime);
    _putJsAlias(context, 'lastCheckCount', book.lastCheckCount);
    _putJsAlias(context, 'totalChapterNum', book.totalChapterNum);
    _putJsAlias(context, 'durChapterTitle', book.durChapterTitle);
    _putJsAlias(context, 'durChapterIndex', book.durChapterIndex);
    _putJsAlias(context, 'durChapterPos', book.durChapterPos);
    _putJsAlias(context, 'durChapterTime', book.durChapterTime);
    _putJsAlias(context, 'wordCount', book.wordCount);
    _putJsAlias(context, 'canUpdate', book.canUpdate);
    _putJsAlias(context, 'order', book.order);
    _putJsAlias(context, 'originOrder', book.originOrder);
    _putJsAlias(context, 'variable', book.variable);
    _putJsAlias(context, 'syncTime', book.syncTime);
    _putJsAlias(context, 'tocRule', book.tocRule);

    return context;
  }

  /// 构建 Chapter 的 JS 对象（同时提供 snake_case 与 camelCase 字段）
  Map<String, dynamic> _buildChapterJsObject(BookChapter chapter) {
    final context = <String, dynamic>{};

    final raw = _sanitizeForJson(chapter.toJson());
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key.toString();
        context[key] = entry.value;
      }
    }

    _putJsAlias(context, 'bookUrl', chapter.bookUrl);
    _putJsAlias(context, 'url', chapter.url);
    _putJsAlias(context, 'title', chapter.title);
    _putJsAlias(context, 'index', chapter.index);
    _putJsAlias(context, 'chapterSize', chapter.chapterSize);
    _putJsAlias(context, 'isCached', chapter.isCached);
    _putJsAlias(context, 'isVip', chapter.isVip);
    _putJsAlias(context, 'isPay', chapter.isPay);
    _putJsAlias(context, 'tag', chapter.tag);
    _putJsAlias(context, 'time', chapter.time);
    _putJsAlias(context, 'isVolume', chapter.isVolume);
    _putJsAlias(context, 'baseUrl', chapter.baseUrl);
    _putJsAlias(context, 'resourceUrl', chapter.resourceUrl);
    _putJsAlias(context, 'wordCount', chapter.wordCount);
    _putJsAlias(context, 'start', chapter.start);
    _putJsAlias(context, 'end', chapter.end);
    _putJsAlias(context, 'startFragmentId', chapter.startFragmentId);
    _putJsAlias(context, 'endFragmentId', chapter.endFragmentId);
    _putJsAlias(context, 'variable', chapter.variable);
    _putJsAlias(context, 'updateTime', chapter.updateTime);
    _putJsAlias(context, 'bookName', chapter.bookName);
    _putJsAlias(context, 'bookAuthor', chapter.bookAuthor);

    return context;
  }

  void _putJsAlias(Map<String, dynamic> target, String key, dynamic value) {
    if (value == null) return;
    target[key] = _sanitizeForJson(value);
  }

  /// 章节正文阶段对 JS 上下文做补全。
  ///
  /// 目标：当 `book.totalChapterNum` 缺失/为0时，从响应体中推断章节总数，
  /// 避免漫画 JS 规则因索引越界失败。
  Map<String, dynamic>? _prepareChapterContentJsContext({
    required Map<String, dynamic>? jsContext,
    required String responseBody,
  }) {
    if (jsContext == null || jsContext.isEmpty) {
      return jsContext;
    }

    final normalized = Map<String, dynamic>.from(jsContext);
    final rawBook = normalized['book'];
    final bookMap = _asMutableStringKeyMap(rawBook);
    if (bookMap == null) {
      return normalized;
    }
    final chapterMap = _asMutableStringKeyMap(normalized['chapter']);
    final chapterIndex =
        _parseIntDynamic(chapterMap?['index']) ??
        _parseIntDynamic(chapterMap?['chapterIndex']) ??
        _parseIntDynamic(chapterMap?['chapter_index']);

    var totalChapterNum =
        _parseIntDynamic(bookMap['totalChapterNum']) ??
        _parseIntDynamic(bookMap['total_chapter_num']) ??
        0;
    final inferredChapterCount = _inferChapterCountFromResponse(responseBody);
    var useInferred = false;
    var inferredReason = '';

    if (inferredChapterCount != null && inferredChapterCount > 0) {
      if (totalChapterNum <= 0) {
        useInferred = true;
        inferredReason = '缺失';
      } else if (chapterIndex != null) {
        final projectedIndex = totalChapterNum - (chapterIndex + 1);
        if (projectedIndex < 0 || projectedIndex >= inferredChapterCount) {
          useInferred = true;
          inferredReason = '越界';
        }
      }
    }

    if (useInferred && inferredChapterCount != null) {
      totalChapterNum = inferredChapterCount;
      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        'JS上下文纠偏 totalChapterNum=$inferredChapterCount（来自章节响应推断，原因:$inferredReason）',
      );
    }

    // 统一补齐 camel/snake 两种字段名，提升规则兼容性
    bookMap['totalChapterNum'] = totalChapterNum;
    bookMap['total_chapter_num'] = totalChapterNum;

    normalized['book'] = bookMap;
    return normalized;
  }

  Map<String, dynamic>? _asMutableStringKeyMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return Map<String, dynamic>.from(value);
    }
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        result[entry.key.toString()] = entry.value;
      }
      return result;
    }
    return null;
  }

  int? _parseIntDynamic(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  int? _inferChapterCountFromResponse(String responseBody) {
    final trimmed = responseBody.trimLeft();
    if (trimmed.isEmpty ||
        (!trimmed.startsWith('{') && !trimmed.startsWith('['))) {
      return null;
    }

    final decoded = LenientJsonDecoder.decode(trimmed);
    if (decoded == null) return null;
    return _findChapterListCount(decoded);
  }

  int? _findChapterListCount(dynamic node) {
    if (node is List) {
      if (_looksLikeChapterList(node)) {
        return node.length;
      }
      for (final item in node) {
        final nested = _findChapterListCount(item);
        if (nested != null && nested > 0) {
          return nested;
        }
      }
      return null;
    }

    if (node is Map) {
      final map = <String, dynamic>{};
      for (final entry in node.entries) {
        map[entry.key.toString()] = entry.value;
      }

      for (final entry in map.entries) {
        final key = entry.key.toLowerCase();
        final value = entry.value;
        if (key.contains('chapter') &&
            value is List &&
            _looksLikeChapterList(value)) {
          return value.length;
        }
      }

      for (final value in map.values) {
        final nested = _findChapterListCount(value);
        if (nested != null && nested > 0) {
          return nested;
        }
      }
    }

    return null;
  }

  bool _looksLikeChapterList(List<dynamic> list) {
    if (list.isEmpty) return false;
    for (final item in list) {
      if (item is! Map) continue;
      final keys = item.keys.map((k) => k.toString().toLowerCase()).toSet();
      if (keys.contains('chapter_id') ||
          keys.contains('chapterid') ||
          keys.contains('chapter_name') ||
          keys.contains('chaptername') ||
          keys.contains('title') ||
          keys.contains('url')) {
        return true;
      }
    }
    return false;
  }

  /// 合并规则执行上下文
  ///
  /// 统一注入 source，避免各调用点遗漏导致与 Android 行为不一致。
  Map<String, dynamic>? _mergeAnalyzeContext({
    BookSource? source,
    Map<String, dynamic>? context,
  }) {
    final merged = <String, dynamic>{};
    if (source != null && context?.containsKey('source') != true) {
      merged['source'] = source.toRuleJson();
    }
    if (context != null && context.isNotEmpty) {
      merged.addAll(context);
    }
    return merged.isEmpty ? null : merged;
  }

  /// 检测页面是否是 WAF 挑战/探针页面
  ///
  /// WAF (Web Application Firewall) 通常会在首次访问时返回一个
  /// JavaScript 挑战页面来验证访问者不是机器人。
  ///
  /// 支持检测的 WAF 类型：
  /// - 腾讯云 WAF (Lego Server) - probe.js
  /// - Cloudflare - cf-browser-verification, _cf_chl
  /// - 其他常见 WAF 特征
  bool _isWafChallengePage(String html) {
    final lowerHtml = html.toLowerCase();

    // 先检测页面是否包含正常内容的特征
    // 如果页面包含这些特征，说明是正常页面而非 WAF 挑战页面
    final hasNormalContent =
        lowerHtml.contains('<main') ||
        lowerHtml.contains('class="content"') ||
        lowerHtml.contains('id="content"') ||
        lowerHtml.contains('class="chapter"') ||
        lowerHtml.contains('class="book-') ||
        lowerHtml.contains('class="novel') ||
        lowerHtml.contains('pagecontext') || // 起点等网站使用的 SSR 数据
        html.length > 50000; // 正常内容页面通常较长

    if (hasNormalContent) {
      return false;
    }

    // 腾讯云 WAF (Lego Server) 特征 - 真正的探针页面通常很短
    // 且不包含正常页面内容
    if ((lowerHtml.contains('probe.js') || lowerHtml.contains('var buid')) &&
        html.length < 10000) {
      return true;
    }

    // Cloudflare 特征
    if (lowerHtml.contains('cf-browser-verification') ||
        lowerHtml.contains('_cf_chl') ||
        (lowerHtml.contains('cloudflare') && lowerHtml.contains('challenge'))) {
      return true;
    }

    // 通用 WAF 挑战特征 - 需要更严格的检测
    // 排除正常页面中引用验证 SDK 的情况（如 captcha.qcloud.com）
    final hasCaptchaChallenge =
        (lowerHtml.contains('captcha') &&
            !lowerHtml.contains('captcha.qcloud.com') && // 排除腾讯云验证 SDK 引用
            !lowerHtml.contains('x-waf-captcha-referer') && // 排除正常 Cookie
            lowerHtml.contains('请输入验证码')) || // 真正的验证码挑战
        lowerHtml.contains('security check') ||
        lowerHtml.contains('verify you are human') ||
        lowerHtml.contains('checking your browser') ||
        lowerHtml.contains('请完成安全验证') ||
        lowerHtml.contains('访问验证');

    if (hasCaptchaChallenge) {
      return true;
    }

    return false;
  }

  /// 检测响应是否是网站返回的错误页面
  ///
  /// 某些网站会返回各种错误消息页面，这些情况应该静默跳过，
  /// 返回空结果，而不是弹窗提示用户。
  bool _isWebsiteErrorResponse(String html) {
    if (html.isEmpty || html.length > 5000) {
      // 空响应或正常内容页面（较长）不是错误页面
      return false;
    }

    final lowerHtml = html.toLowerCase();

    // 检测常见的网站错误消息
    final errorPatterns = [
      // 禁止搜索类
      '禁止搜索',
      '本站禁止',
      '搜索功能已关闭',
      '搜索功能暂时关闭',
      '暂不支持搜索',
      '不支持搜索',
      '搜索已禁用',
      '禁止使用搜索',
      // 访问限制类
      '访问过于频繁',
      '请求太频繁',
      '操作太频繁',
      '请稍后再试',
      '请稍候再试',
      '频率限制',
      '访问受限',
      '暂时无法访问',
      // 维护/关闭类
      '网站维护',
      '系统维护',
      '正在维护',
      '暂停服务',
      '服务暂停',
      '网站已关闭',
      '站点已关闭',
      // 权限/登录类（非需要登录的正常提示）
      '无权访问',
      '权限不足',
      '拒绝访问',
      // IP/地区限制类
      'ip被封',
      'ip封禁',
      '地区限制',
      '区域限制',
      '不在服务范围',
      // 通用错误类
      '对不起',
      '抱歉',
      '出错了',
      '发生错误',
      '请求失败',
      '加载失败',
      '数据异常',
      // 反爬虫类（补充 WAF 检测）
      '人机验证',
      '验证码',
      '安全验证',
      '请完成验证',
    ];

    for (final pattern in errorPatterns) {
      if (lowerHtml.contains(pattern)) {
        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '⚠️ 检测到网站错误响应: 包含 "$pattern"',
        );
        return true;
      }
    }

    return false;
  }

  /// 检测是否为纯 JS init 规则
  ///
  /// 纯 JS init 规则以 `<js>` 或 `@js:` 开头，用于动态生成书籍信息上下文
  /// 这类规则可能不依赖 HTTP 响应内容，而是从变量中获取数据
  bool _isPureJsInitRule(String? rule) {
    if (rule == null || rule.isEmpty) return false;
    final trimmed = rule.trim();
    return trimmed.startsWith('<js>') || trimmed.startsWith('@js:');
  }

  /// 检测纯 JS init 规则是否依赖 HTTP 响应内容
  ///
  /// 如果 JS 代码中使用了 `result` 变量或直接的 JSONPath 选择器（如 `$.data`），
  /// 则需要 HTTP 响应内容作为输入；否则可以跳过 HTTP 请求
  ///
  /// 例如 UC小说书源的 init 规则：
  /// ```javascript
  /// var bookId=java.get('bid');
  /// var list={'turl':'https://api.example.com?bookId='+bookId};
  /// list
  /// ```
  /// 这种规则只从变量获取数据，不需要 HTTP 响应内容
  bool _jsInitNeedsResponseContent(String rule) {
    // 提取 JS 代码
    String jsCode = rule.trim();
    if (jsCode.startsWith('<js>') && jsCode.endsWith('</js>')) {
      jsCode = jsCode.substring(4, jsCode.length - 5);
    } else if (jsCode.startsWith('@js:')) {
      jsCode = jsCode.substring(4);
    }

    // 检测是否使用了 result 变量（依赖 HTTP 响应内容）
    // result 是 JS 执行时注入的响应内容
    if (RegExp(r'\bresult\b').hasMatch(jsCode)) {
      return true;
    }

    // 检测是否有直接的 JSONPath 选择器（非字符串内的 $.xxx）
    // 例如：$.data.bookInfo 需要响应内容
    // 但 java.getString('$.data') 是从变量获取，不需要响应内容
    // 简化策略：检测 $. 出现的位置，排除在字符串内的情况
    final jsonPathMatches = RegExp(r'\$\.').allMatches(jsCode);
    for (final match in jsonPathMatches) {
      // 检查这个 $. 是否在字符串内
      // 通过检查前面的引号数量来判断（奇数个引号表示在字符串内）
      final beforeMatch = jsCode.substring(0, match.start);
      final singleQuotes = "'".allMatches(beforeMatch).length;
      final doubleQuotes = '"'.allMatches(beforeMatch).length;
      // 如果单引号和双引号都是偶数，说明不在字符串内，需要响应内容
      if (singleQuotes % 2 == 0 && doubleQuotes % 2 == 0) {
        return true;
      }
    }

    return false;
  }

  /// 检测规则是否需要两阶段执行
  ///
  /// 当规则是 JS 规则且包含 java.ajax() 调用时，需要使用两阶段执行模式：
  /// - 第一阶段：捕获 JS 中的 HTTP 请求
  /// - 中间阶段：Dart 侧执行 HTTP 请求并缓存响应
  /// - 第二阶段：重新执行 JS，从缓存获取 HTTP 响应
  bool _needsTwoPhaseExecution(String rule) {
    // 检测是否是 JS 规则
    final isJsRule =
        rule.startsWith('<js>') ||
        rule.startsWith('@js:') ||
        rule.contains('<js>');

    if (!isJsRule) {
      return false;
    }

    // 检测函数调用，排除 $.ajax() / fooajax() 等误匹配
    bool containsFunctionCall(String name) {
      final needle = '$name(';
      var index = rule.indexOf(needle);
      while (index != -1) {
        if (index == 0) return true;
        final prev = rule[index - 1];
        // 排除前缀为标识符字符或 . 或 $ 的情况
        if (!RegExp(r'[A-Za-z0-9_$.]').hasMatch(prev)) {
          return true;
        }
        index = rule.indexOf(needle, index + needle.length);
      }
      return false;
    }

    // 检测是否包含 java.ajax 调用
    // 支持多种调用形式：java.ajax()、java.get()、java.post() 等
    // ajax() 需要排除 $.ajax() 等误匹配
    final hasAjaxCall =
        RegExp(r'\bjava\s*\.\s*(?:ajax|get|post)\s*\(').hasMatch(rule) ||
        containsFunctionCall('ajax');

    return hasAjaxCall;
  }

  /// 创建两阶段执行的 HTTP 执行器
  ///
  /// 用于 analyzeWithTwoPhaseExecution 的 httpExecutor 参数
  /// [baseUrl] 用于解析相对路径 URL
  Future<String> Function(String url, Map<String, dynamic>? options)
  _createHttpExecutor(BookSource source, {required String baseUrl}) {
    // 解析 headers，支持 Map、JSON 字符串、嵌套结构
    Map<String, dynamic>? parseHeaders(dynamic rawHeaders) {
      if (rawHeaders == null) return null;
      if (rawHeaders is Map) {
        return Map<String, dynamic>.from(rawHeaders);
      }
      if (rawHeaders is String && rawHeaders.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawHeaders);
          if (decoded is Map) {
            // 支持 {"headers": {...}} 的嵌套结构
            final inner = decoded['headers'];
            if (inner is Map) return Map<String, dynamic>.from(inner);
            return Map<String, dynamic>.from(decoded);
          }
        } catch (_) {
          return null;
        }
      }
      return null;
    }

    return (String rawUrl, Map<String, dynamic>? options) async {
      final cancelToken = _ruleAnalyzer.activeCancelToken;
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: rawUrl),
              reason: 'Source request cancelled before two-phase HTTP replay',
            );
      }
      // 解析相对路径 URL
      final resolvedUrl = _resolveUrl(rawUrl, baseUrl);

      // 校验 URL scheme
      final uri = Uri.tryParse(resolvedUrl);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          '两阶段执行 - 无效的 URL: $rawUrl (resolved: $resolvedUrl)',
        );
        throw ArgumentError('Invalid ajax url: $rawUrl');
      }

      DiagnosticLogger.log(
        DiagnosticLogger.bookSourceEngine,
        '两阶段执行 - HTTP请求: ${DiagnosticLogger.truncate(resolvedUrl, maxLength: 100)}',
      );

      try {
        // 解析请求参数
        // 阅读3.0格式的options: {"headers": {...}, "method": "GET/POST", "body": ...}
        String method = 'GET';
        Map<String, dynamic>? headers;
        dynamic data;

        if (options != null && options.isNotEmpty) {
          method = (options['method'] ?? 'GET').toString().toUpperCase();
          // 仅支持 GET/POST，其他方法降级为 GET
          if (method != 'GET' && method != 'POST') {
            DiagnosticLogger.logWarning(
              DiagnosticLogger.bookSourceEngine,
              '两阶段执行 - 不支持的 method，降级为 GET: $method',
            );
            method = 'GET';
          }
          headers = parseHeaders(options['headers']);
          data = options['body'] ?? options['data'];

          DiagnosticLogger.log(
            DiagnosticLogger.bookSourceEngine,
            '两阶段执行 - 请求参数: method=$method, headers=${headers?.keys.join(",")}',
          );
        }

        // 执行HTTP请求
        final response = await _httpClient.request(
          enableProxy: source.useProxy,
          url: resolvedUrl,
          method: method,
          headers: headers,
          data: data,
          enableCookieJar: source.enabledCookieJar,
          cancelToken: cancelToken,
        );

        // 从 Response 提取字符串内容。java.get/java.post 需要 Legado
        // StrResponse 形态，java.ajax 则直接返回响应体字符串。
        final responseBody = response.data?.toString() ?? '';
        final legadoApi = options?['_legadoApi']?.toString();
        if (legadoApi == 'get' || legadoApi == 'post') {
          final responseHeaders = <String, dynamic>{};
          for (final entry in response.headers.map.entries) {
            responseHeaders[entry.key] = entry.value.length == 1
                ? entry.value.first
                : entry.value;
          }
          return jsonEncode({
            'body': responseBody,
            'url': response.realUri.toString(),
            'statusCode': response.statusCode ?? 0,
            'headers': responseHeaders,
          });
        }

        DiagnosticLogger.log(
          DiagnosticLogger.bookSourceEngine,
          '两阶段执行 - HTTP响应长度: ${responseBody.length}',
        );

        return responseBody;
      } catch (e, stackTrace) {
        DiagnosticLogger.logError(
          DiagnosticLogger.bookSourceEngine,
          '两阶段执行 - HTTP请求失败: $resolvedUrl',
          error: e,
          stackTrace: stackTrace,
        );
        // 抛出异常让 analyzeWithTwoPhaseExecution 处理（缓存空响应）
        rethrow;
      }
    };
  }
}
