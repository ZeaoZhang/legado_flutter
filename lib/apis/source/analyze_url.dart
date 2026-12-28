import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:gbk_codec/gbk_codec.dart';
import 'package:http/http.dart' as http;
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/cookie_prefetch_result.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';
import 'package:legado_ios/utils/cookie_utils.dart';
import 'package:legado_ios/apis/source/ajax_pre_request_engine.dart';
import 'package:legado_ios/apis/source/ajax_fetcher.dart';

/// URL分析器 - 处理书源规则中的URL
///
/// 功能：
/// 1. 执行JavaScript表达式（`<js>...</js>`、@js(...)）
/// 2. 替换变量 ({{key}}, {{page}}, {{js...}})
/// 3. 解析URL选项 (url,{method:"POST", body:"..."})
/// 4. 解析相对URL为绝对URL
class AnalyzeUrl {
  final String originalUrl;
  String baseUrl;
  final Map<String, dynamic> variables;
  final RuleAnalyzer? ruleAnalyzer;
  final BookSource? bookSource;
  final Book? book;
  final BookChapter? chapter;
  final CookieRepository? _cookieRepository;
  final JsEngine _jsEngine = JsEngine.instance;
  final http.Client _httpClient;

  String processedUrl = '';
  String method = 'GET';
  String? body;
  String? charset;
  Map<String, String>? headers;
  bool webView = false;
  int retry = 0;
  int webViewDelayTime = -1; // WebView延迟时间(毫秒)，-1表示未设置
  String? webJs; // WebView执行的JavaScript代码
  String? type; // body 类型（json/form）
  String? _rawType;
  int? serverID; // 服务器ID（用于 WebDAV 远程书籍）

  /// 编码后的表单数据 (POST 请求)
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:102
  String? encodedForm;

  /// Java桥接对象的变量存储
  /// 用于支持书源规则中的 java.put() 和 java.get() 方法
  /// 变量在同一个 AnalyzeUrl 实例的多次 JS 执行间保持持久化
  final Map<String, String> _variableStorage = {};

  /// 跟踪 source.setVariable() 的变更
  /// 用于在 URL 解析完成后持久化到 BookSource
  bool _variableStoreUpdated = false;

  /// 请求上下文（可选，用于请求间隔离）
  /// 当提供时，变量读写将通过 requestContext 进行，实现并发隔离
  final BookSourceRequestContext? requestContext;

  /// Captured request options must not be scanned as part of the URL script.
  static final _captureList = RegExp(r'^-?\+?:');
  static final _captureBinding = RegExp(r'__tocGroup(?:Url)?\d+');

  static bool usesCaptureUrls(BookSource? source) =>
      _captureList.hasMatch(source?.ruleToc?.chapterList?.trim() ?? '');
  final bool hasSeparateRequestOptions;

  // 静态正则表达式缓存 (避免重复编译)
  static final RegExp _wordOnlyPattern = RegExp(r'^\w+$');
  static final RegExp _trailingCommaInObjectPattern = RegExp(r',\s*}');
  static final RegExp _trailingCommaInArrayPattern = RegExp(r',\s*]');
  static final RegExp _multipleSlashesPattern = RegExp(r'/+');
  static final RegExp _optionsPattern = RegExp(
    r',\s*(\{.*\})\s*$',
    dotAll: true,
  );

  AnalyzeUrl({
    required this.originalUrl,
    required this.baseUrl,
    Map<String, dynamic>? variables,
    this.ruleAnalyzer,
    this.bookSource,
    this.book,
    this.chapter,
    CookieRepository? cookieRepository,
    http.Client? httpClient,
    this.requestContext,
    bool? hasSeparateRequestOptions,
  }) : hasSeparateRequestOptions =
           hasSeparateRequestOptions ??
           (chapter != null &&
               originalUrl == chapter.url &&
               usesCaptureUrls(bookSource)),
       variables = variables ?? {},
       _cookieRepository = cookieRepository ?? CookieRepository(),
       _httpClient = httpClient ?? http.Client() {
    // 优先从 requestContext 加载变量，否则从 BookSource 加载
    if (requestContext != null) {
      // 使用请求上下文中的 variableStore
      final storeSnapshot = requestContext!.variableStoreSnapshot;
      if (storeSnapshot.isNotEmpty) {
        _variableStorage.addAll(
          storeSnapshot.map((k, v) => MapEntry(k.toString(), v.toString())),
        );
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '从 requestContext 加载 ${_variableStorage.length} 个变量 (traceId: ${requestContext!.traceId})',
        );
      }
    } else if (bookSource?.variableStore != null &&
        bookSource!.variableStore!.isNotEmpty) {
      // 向后兼容：从 BookSource 加载初始变量
      try {
        final stored =
            jsonDecode(bookSource!.variableStore!) as Map<String, dynamic>;
        _variableStorage.addAll(
          stored.map((k, v) => MapEntry(k.toString(), v.toString())),
        );
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '从 BookSource 加载 ${_variableStorage.length} 个变量',
        );
      } catch (e) {
        DiagnosticLogger.logError(
          DiagnosticLogger.analyzeUrl,
          '加载 BookSource.variableStore 失败',
          error: e,
        );
      }
    }
  }

  bool _scriptDeclaresIdentifier(String script, String identifier) {
    final escaped = RegExp.escape(identifier);
    final declarationPattern = RegExp(
      '(?:^|[^\\w\$])(let|const|var|function|class)\\s+$escaped(?=\\b)',
      multiLine: true,
    );
    return declarationPattern.hasMatch(script);
  }

  Future<void> _injectJsContextVariables(
    Map<String, dynamic> context,
    String processedJsCode,
  ) async {
    for (final entry in context.entries) {
      if (entry.key != 'source') {
        continue;
      }

      if (_scriptDeclaresIdentifier(processedJsCode, entry.key)) {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.analyzeUrl,
          '脚本已声明变量 ${entry.key}，跳过全局注入避免冲突',
        );
        continue;
      }

      if (entry.key == 'source') {
        final sourceData = entry.value as Map<String, dynamic>;
        final variableStore = bookSource?.variableStore ?? '{}';
        const loginHeader = '';
        final sourceKey =
            (sourceData['bookSourceUrl'] ??
                    sourceData['sourceUrl'] ??
                    sourceData['key'])
                ?.toString() ??
            '';
        final sourceSetupCode =
            '''
          var source = ${jsonEncode(sourceData)};
          var __sourceKey__ = ${jsonEncode(sourceKey)};
          var __loginHeader__ = ${jsonEncode(loginHeader)};
          var __variableStore__ = ${jsonEncode(variableStore)};

          source.getKey = function() {
            return this.bookSourceUrl || this.sourceUrl || this.key || '';
          };
          source.getLoginUrl = function() {
            return this.loginUrl || '';
          };
          source.getHeader = function() {
            return this.header || '';
          };

          source.getVariable = function() {
            if (typeof sendMessage === 'function') {
              try {
                var result = sendMessage('source_getVariable', [__sourceKey__]);
                if (result) return result;
              } catch (e) {}
            }
            return __variableStore__;
          };

          source.setVariable = function(value) {
            if (typeof value === 'object') {
              value = JSON.stringify(value);
            }
            if (typeof sendMessage === 'function') {
              try {
                sendMessage('source_setVariable', [__sourceKey__, value]);
              } catch (e) {}
            }
            __variableStore__ = value;
            if (typeof __dart_variable_updates === 'undefined') {
              __dart_variable_updates = {};
            }
            __dart_variable_updates = value;
            return value;
          };

          source.getLoginHeader = function() {
            if (typeof sendMessage === 'function') {
              try {
                var result = sendMessage('source_getLoginHeader', [__sourceKey__]);
                if (result) return result;
              } catch (e) {}
            }
            return __loginHeader__;
          };

          source.getLoginHeaderMap = function() {
            var header = this.getLoginHeader();
            if (!header) return null;
            try {
              return JSON.parse(header);
            } catch (e) {
              return null;
            }
          };

          source.putLoginHeader = function(header) {
            if (typeof header === 'object') {
              header = JSON.stringify(header);
            }
            if (typeof sendMessage === 'function') {
              try {
                sendMessage('source_putLoginHeader', [__sourceKey__, header]);
              } catch (e) {}
            }
            __loginHeader__ = header;
            return header;
          };

          source.put = function(key, value) {
            if (typeof sendMessage === 'function') {
              try {
                return sendMessage('source_put', [__sourceKey__, key, value]);
              } catch (e) {}
            }
            return value;
          };

          source.get = function(key) {
            if (typeof sendMessage === 'function') {
              try {
                return sendMessage('source_get', [__sourceKey__, key]);
              } catch (e) {}
            }
            return null;
          };
        ''';
        await _jsEngine.evaluateWithContext(sourceSetupCode, globalScope: true);
      }
    }
  }

  /// 初始化并处理URL（异步）
  Future<void> init() async {
    await _jsEngine.initialize();
    await _processUrl();
  }

  /// 处理URL的主流程（异步）
  Future<void> _processUrl() async {
    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      'URL解析开始',
      details: {
        '原始URL': _redactedDiagnosticSnippet(originalUrl),
        '基础URL': _redactedDiagnosticSnippet(baseUrl),
        '变量': _redactedVariablesSummary(),
      },
    );

    var (url, separateOptions) = hasSeparateRequestOptions
        ? splitRawRequestOptions(originalUrl)
        : (originalUrl, null);

    // 预取必要的 cookies 并检测是否需要登录
    final prefetchResult = await _prefetchRequiredCookies(url);
    if (prefetchResult.needsLogin) {
      // 抛出需要登录异常，携带完整上下文信息
      throw NeedsLoginException(
        bookSourceName: bookSource?.bookSourceName ?? 'Unknown',
        bookSourceUrl: bookSource?.bookSourceUrl ?? baseUrl,
        domain: prefetchResult.domain!,
        cookieKey: prefetchResult.cookieKey!,
        loginUrl: prefetchResult.loginUrl,
        message:
            'Cookie "${prefetchResult.cookieKey}" is required for ${prefetchResult.domain}',
      );
    }

    // -1. 解码 URL 中的 HTML 实体
    // 从 HTML 属性（如 href）提取的 URL 可能包含 HTML 实体编码
    // 例如: &amp; -> &, &lt; -> <, &gt; -> >
    // 这是必要的，因为 Dart 的 html 库不会自动解码属性值中的实体
    // Captures have already been decoded before escaping rule delimiters.
    if (!hasSeparateRequestOptions) url = decodeHtmlEntities(url);

    // 0. 检测URL中的WebView标记
    // 支持Android端的标记格式: @webView 或 <webView>
    if (url.contains('@webView')) {
      webView = true;
      url = url.replaceAll('@webView', '').trim();
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '检测到 @webView 标记，已启用WebView模式',
      );
    }

    if (url.contains('<webView>') || url.contains('</webView>')) {
      webView = true;
      url = url.replaceAll('<webView>', '').replaceAll('</webView>', '').trim();
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '检测到 <webView> 标记，已启用WebView模式',
      );
    }

    // 1. 执行JavaScript表达式
    DiagnosticLogger.logStep(DiagnosticLogger.analyzeUrl, 1, '执行JavaScript表达式');
    url = await _evaluateJavaScript(url);
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      'JavaScript处理后: ${_redactedDiagnosticSnippet(url)}',
    );

    // 2. 替换变量
    DiagnosticLogger.logStep(DiagnosticLogger.analyzeUrl, 2, '替换变量占位符');
    url = await _replaceVariables(url);
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '变量替换后: ${_redactedDiagnosticSnippet(url)}',
    );

    // 2.5. 处理正则替换标记 (##pattern##replacement##)
    url = _processRegexReplace(url);

    // 3. 分离URL和选项
    DiagnosticLogger.logStep(DiagnosticLogger.analyzeUrl, 3, '分离URL和选项');
    final (urlPart, generatedOptions) = hasSeparateRequestOptions
        ? splitRawRequestOptions(url)
        : _splitUrlAndOptions(url);
    final sanitizedUrlPart = _sanitizeUrlCandidate(urlPart);
    final optionsPart = separateOptions ?? generatedOptions;
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      'URL部分: ${_redactedDiagnosticSnippet(sanitizedUrlPart)}',
    );
    if (sanitizedUrlPart != urlPart) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '检测到异常 URL 片段，已自动修复: '
        '${_redactedDiagnosticSnippet(urlPart)} -> ${_redactedDiagnosticSnippet(sanitizedUrlPart)}',
      );
    }
    if (optionsPart != null) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '选项部分: ${_redactedDiagnosticSnippet(optionsPart)}',
      );
    }

    // URL 中仍残留 JS 标记，说明规则执行失败，直接中断避免发起 `.../@js:` 错误请求
    if (_containsScriptMarker(urlPart) ||
        _containsScriptMarker(sanitizedUrlPart)) {
      throw StateError(
        'URL规则执行失败：解析结果仍包含脚本标记，原始片段=${DiagnosticLogger.truncate(urlPart)}',
      );
    }

    // 4. 解析相对URL为绝对URL
    DiagnosticLogger.logStep(DiagnosticLogger.analyzeUrl, 4, '解析为绝对URL');
    processedUrl = _resolveUrl(sanitizedUrlPart);
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '绝对URL: ${_redactedDiagnosticSnippet(processedUrl)}',
    );

    // 更新 baseUrl 为解析后的域名，保证 Cookie/Referer 跨域跳转后的域名一致
    try {
      final uri = Uri.parse(processedUrl);
      if (uri.scheme.isNotEmpty && uri.host.isNotEmpty) {
        baseUrl =
            '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '更新baseUrl为: $baseUrl',
        );
      } else {
        DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, '解析baseUrl域名失败，保持原值');
      }
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.analyzeUrl,
        '更新baseUrl失败',
        error: e,
      );
    }

    // 5. 解析选项
    if (optionsPart != null && optionsPart.isNotEmpty) {
      DiagnosticLogger.logStep(DiagnosticLogger.analyzeUrl, 5, '解析选项JSON');
      final optionTemplate = bookSource?.ruleToc?.chapterUrl;
      final expandOptions =
          separateOptions != null &&
          optionTemplate != null &&
          (optionTemplate.contains('{{') || optionTemplate.contains('@get:'));
      await _parseOptions(
        expandOptions
            ? await _replaceVariables(optionsPart, jsonOptions: true)
            : optionsPart,
      );
    }

    // 6. 如果 webViewDelayTime 没有在 URL 选项中设置（-1表示未设置），尝试使用 BookSource 的默认值
    if (webViewDelayTime == -1 &&
        bookSource?.webViewDelayTime != null &&
        bookSource!.webViewDelayTime! > 0) {
      webViewDelayTime = bookSource!.webViewDelayTime!;
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '使用webViewDelayTime(BookSource默认值): ${webViewDelayTime}ms',
      );
    } else if (webViewDelayTime == -1) {
      // 如果仍然是 -1，设置为 0（表示不延迟）
      webViewDelayTime = 0;
    }

    // 7. 编码处理 - 与 legado Android 原版对齐: AnalyzeUrl.kt:255-269
    // 根据请求方法处理 URL 和 body 的编码
    DiagnosticLogger.logStep(DiagnosticLogger.analyzeUrl, 7, '参数编码处理');
    _processUrlEncoding();

    // 完成阶段
    final resultDetails = <String, dynamic>{
      '最终URL': _redactedDiagnosticSnippet(processedUrl),
      '方法': method,
    };
    if (body != null) resultDetails['请求体'] = '${body!.length}字符';
    if (charset != null) resultDetails['字符集'] = charset;
    if (headers != null) resultDetails['额外头部'] = headers!.keys.join(", ");
    if (webView) resultDetails['使用WebView'] = true;
    if (retry > 0) resultDetails['重试次数'] = retry;

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      'URL解析完成',
      details: resultDetails,
    );
  }

  /// 执行JavaScript表达式（异步）
  /// 支持: `<js>code</js>`, `@js(code)`, `@js: code`, `{{js code}}`
  ///
  /// 与 Android 原版 AnalyzeUrl.analyzeJs 语义对齐：
  /// - 将 URL 视为“文本片段 + JS片段”的流水线
  /// - 文本片段会覆盖当前 result（并将其中的 `@result` 替换为上一次 result）
  /// - JS 片段执行结果会替换当前 result（JS 通过 `result` 变量读取上一次结果）
  Future<String> _evaluateJavaScript(String url) async {
    if (url.isEmpty) return url;

    // Dart RegExp 使用单行匹配：[\s\S]，以支持跨行 JS。
    // 注意：`@js:` 采用"匹配到字符串末尾"的策略（与 Android 的 JS_PATTERN 一致）。
    final jsPattern = RegExp(
      r'<js>([\s\S]*?)</js>|@js:([\s\S]*)|@js\(([\s\S]*?)\)',
      multiLine: true,
      caseSensitive: false,
    );

    // 如果没有 JS 片段，直接返回
    if (!jsPattern.hasMatch(url)) {
      return url;
    }

    final sw = Stopwatch()..start();
    var start = 0;
    var result = url;

    for (final match in jsPattern.allMatches(url)) {
      // 1) 处理 JS 片段前的普通文本：覆盖 result，并替换 @result 占位符
      if (match.start > start) {
        final textPart = url.substring(start, match.start).trim();
        if (textPart.isNotEmpty) {
          result = textPart.replaceAll('@result', result);
        }
      }

      // 2) 执行 JS：执行结果替换 result（JS 中通过 result 读取上一次结果）
      final rawCode = match.group(1) ?? match.group(2) ?? match.group(3) ?? '';
      final jsCode = rawCode.trim();
      if (jsCode.isNotEmpty) {
        try {
          result = await _evalJS(jsCode, result);
        } catch (e) {
          sw.stop();
          DiagnosticLogger.logError(
            DiagnosticLogger.analyzeUrl,
            'JS evaluation error in url_js phase',
            error: e,
            details: _buildDiagnostic(
              phase: 'url_js',
              elapsedMs: sw.elapsedMilliseconds,
              fingerprintSource: jsCode,
              ruleLength: jsCode.length,
              snippet: jsCode,
            ),
            includeErrorDetails: true,
          );
          throw StateError('URL规则中的JavaScript执行失败: $e');
        }
      }

      start = match.end;
    }

    // 3) 处理末尾普通文本（若存在）
    if (url.length > start) {
      final textPart = url.substring(start).trim();
      if (textPart.isNotEmpty) {
        result = textPart.replaceAll('@result', result);
      }
    }

    sw.stop();
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      'JS evaluation completed (url_js)',
      level: LogLevel.debug,
      details: _buildDiagnostic(
        phase: 'url_js',
        elapsedMs: sw.elapsedMilliseconds,
        fingerprintSource: url,
        ruleLength: url.length,
        snippet: url,
      ),
    );

    return result;
  }

  /// 评估JavaScript代码（异步，使用完整JS引擎）
  Future<String> _evalJS(String jsCode, String currentResult) async {
    try {
      // 预处理 java.importScript() 调用
      final processedJsCode = await _preprocessImportScript(jsCode);

      // 检测是否包含 java.ajax() 调用
      final hasAjaxCall = processedJsCode.contains('java.ajax');

      // 准备JavaScript上下文 - 与Android AnalyzeUrl对齐
      final context = <String, dynamic>{
        'baseUrl': baseUrl,
        'page': variables['page'] ?? 1,
        'key': variables['key'] ?? '',
        'result': currentResult,
        // 添加所有自定义变量
        ...variables,
      };

      if (book != null) {
        context['book'] = book!.toJson();
      }
      if (chapter != null) {
        context['chapter'] = chapter!.toJson();
        if (hasSeparateRequestOptions &&
            processedJsCode.contains('__tocGroup')) {
          final bindings = chapter!.variableMap;
          for (final ref in _captureBinding.allMatches(processedJsCode)) {
            final key = ref[0]!;
            context[key] = bindings[key] ?? '';
          }
        }
      }

      if (bookSource?.jsLib?.isNotEmpty != true) {
        context.removeWhere(
          (key, _) =>
              key != 'source' &&
              _scriptDeclaresIdentifier(processedJsCode, key),
        );
      }

      // 注入 source 对象（如果 bookSource 不为空）
      if (bookSource != null) {
        final sourceUrl = bookSource!.bookSourceUrl;
        final sourceObj = {
          'bookSourceUrl': sourceUrl,
          'sourceUrl': sourceUrl,
          'key': sourceUrl,
          'bookSourceName': bookSource!.bookSourceName,
          'bookSourceGroup': bookSource!.bookSourceGroup ?? '',
          'bookSourceType': bookSource!.bookSourceType,
          'loginUrl': bookSource!.loginUrl ?? '',
          'header': bookSource!.header ?? '',
          'jsLib': bookSource!.jsLib,
        };
        context['source'] = sourceObj;
      }

      // 如果包含 ajax 调用,使用预请求引擎
      if (hasAjaxCall) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '✓ 检测到 java.ajax() 调用,使用预请求引擎执行',
        );
        final preRequestResult = await _evalJSWithPreRequest(
          processedJsCode,
          currentResult,
          context,
        );
        final trimmedPreRequestResult = preRequestResult.trim();
        final shouldFallbackToDirectExecution =
            trimmedPreRequestResult.isEmpty ||
            (_containsScriptMarker(trimmedPreRequestResult) &&
                _containsScriptMarker(currentResult));

        if (!shouldFallbackToDirectExecution) {
          return preRequestResult;
        }

        DiagnosticLogger.logWarning(
          DiagnosticLogger.analyzeUrl,
          '预请求引擎未能解析出最终结果，回退到直接 JS 执行',
        );
      }

      // 注入 java 桥接对象定义
      // 由于 flutter_js 限制,无法直接注入 Dart 对象,因此采用纯 JS 实现 + 状态同步方案

      // 获取多域名的 cookies（支持 cookie.getKey 的 URL 参数）
      final cookieMap = await _collectCookiesForDomains(processedJsCode);
      if (cookieMap.isNotEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          'Cookie domains collected: ${cookieMap.length} domain(s)',
          level: LogLevel.debug,
          details: _buildDiagnostic(
            phase: 'cookie_collect',
            elapsedMs: 0,
            fingerprintSource: cookieMap.keys.join(','),
            ruleLength: cookieMap.length,
          ),
        );
      }

      // 获取当前域名的 cookie 作为默认值
      String cookieValue = '';
      if (_cookieRepository != null && baseUrl.isNotEmpty) {
        try {
          final cookieData = await _cookieRepository.getCookieByUrl(baseUrl);
          if (cookieData != null && cookieData.cookie.isNotEmpty) {
            cookieValue = cookieData.cookie;
          } else {
            // 尝试通过域名获取
            final cookies = await _cookieRepository.getCookiesByDomain(
              Uri.parse(baseUrl).host,
            );
            if (cookies.isNotEmpty) {
              cookieValue = cookies.map((c) => c.cookie).join('; ');
            }
          }
        } catch (e) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.analyzeUrl,
            '获取 cookie 失败: $e',
          );
        }
      }

      final javaSetupCode =
          '''
        // Polyfill: 让 match 返回 null 时改为返回空数组，避免 [index] 访问报错
        (function() {
          var originalMatch = String.prototype.match;
          String.prototype.match = function(regexp) {
            var result = originalMatch.call(this, regexp);
            return result === null ? [] : result;
          };
        })();

        // 初始化变量存储(从 Dart 同步)
        var __javaStorage__ = ${jsonEncode(_variableStorage)};

        // 多域名 cookie 映射（支持 cookie.getKey 的 URL 参数）
        var __cookieMap__ = ${jsonEncode(cookieMap)};

        // 混淆敏感信息用于调试日志
        function __redact__(str) {
          if (!str || str.length <= 8) return '***';
          return str.substring(0, 4) + '...' + str.substring(str.length - 4);
        }

        // 注入 cookie 对象（支持多域名查询）
        var cookie = {
          _value: ${jsonEncode(cookieValue)},
          _getDomainFromUrl: function(url) {
            // 从 URL 中提取域名
            if (!url) return '';
            try {
              // 处理各种 URL 格式
              var match = url.match(/^(?:https?:\\/\\/)?([^\\/:]+)/i);
              if (match && match[1]) {
                var host = match[1].toLowerCase();
                // 移除 www. 前缀和 m. 前缀以获取主域名
                host = host.replace(/^(www\\.|m\\.)/i, '');
                return host;
              }
            } catch (e) {}
            return '';
          },
          getCookie: function(url, key) {
            console.log('[DEBUG cookie.getCookie] url=' + url + ', key=' + key);
            console.log('[DEBUG cookie.getCookie] __cookieMap__ keys: ' + Object.keys(__cookieMap__).join(', '));
            console.log('[DEBUG cookie.getCookie] this._value: ' + __redact__(this._value || ''));

            // 确定要使用的 cookie 值
            var cookieStr = this._value;

            // 如果提供了 URL，尝试从对应域名获取 cookie
            if (url && typeof url === 'string') {
              var domain = this._getDomainFromUrl(url);
              console.log('[DEBUG cookie.getCookie] 提取的域名: ' + domain);
              if (domain && __cookieMap__[domain]) {
                cookieStr = __cookieMap__[domain];
                console.log('[DEBUG cookie.getCookie] 从 __cookieMap__ 找到 cookie: ' + __redact__(cookieStr));
              } else {
                console.log('[DEBUG cookie.getCookie] __cookieMap__[' + domain + '] 不存在!');
              }
            }

            // 如果没有指定 key，返回完整的 cookie 字符串
            if (!key) return cookieStr;

            // 查找指定的 key
            var cookies = cookieStr.split(';');
            for (var i = 0; i < cookies.length; i++) {
              var parts = cookies[i].trim().split('=');
              if (parts.length >= 2 && parts[0] === key) {
                var foundValue = parts.slice(1).join('=');
                console.log('[DEBUG cookie.getCookie] 找到 key=' + key + ', value=' + __redact__(foundValue));
                return foundValue;
              }
            }
            console.log('[DEBUG cookie.getCookie] 未找到 key=' + key);
            return '';
          },
          setCookie: function(url, value) {
            this._value = value;
            return value;
          },
          removeCookie: function(url) {
            this._value = '';
            return '';
          },
          getKey: function(url, key) {
            return this.getCookie(url, key);
          }
        };

        // MD5 工具函数（纯JavaScript实现，用于java.md5Encode）
        function __md5__(string) {
          function rotateLeft(value, shift) {
            return (value << shift) | (value >>> (32 - shift));
          }
          function addUnsigned(x, y) {
            var lsw = (x & 0xFFFF) + (y & 0xFFFF);
            var msw = (x >> 16) + (y >> 16) + (lsw >> 16);
            return (msw << 16) | (lsw & 0xFFFF);
          }
          function F(x, y, z) { return (x & y) | ((~x) & z); }
          function G(x, y, z) { return (x & z) | (y & (~z)); }
          function H(x, y, z) { return x ^ y ^ z; }
          function I(x, y, z) { return y ^ (x | (~z)); }
          function FF(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(F(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }
          function GG(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(G(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }
          function HH(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(H(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }
          function II(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(I(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }

          function convertToWordArray(string) {
            var lWordCount, lMessageLength = string.length, lNumberOfWords_temp1 = lMessageLength + 8;
            var lNumberOfWords_temp2 = (lNumberOfWords_temp1 - (lNumberOfWords_temp1 % 64)) / 64;
            var lNumberOfWords = (lNumberOfWords_temp2 + 1) * 16;
            var lWordArray = Array(lNumberOfWords - 1);
            var lBytePosition = 0, lByteCount = 0;
            while (lByteCount < lMessageLength) {
              lWordCount = (lByteCount - (lByteCount % 4)) / 4;
              lBytePosition = (lByteCount % 4) * 8;
              lWordArray[lWordCount] = (lWordArray[lWordCount] | (string.charCodeAt(lByteCount) << lBytePosition));
              lByteCount++;
            }
            lWordCount = (lByteCount - (lByteCount % 4)) / 4;
            lBytePosition = (lByteCount % 4) * 8;
            lWordArray[lWordCount] = lWordArray[lWordCount] | (0x80 << lBytePosition);
            lWordArray[lNumberOfWords - 2] = lMessageLength << 3;
            lWordArray[lNumberOfWords - 1] = lMessageLength >>> 29;
            return lWordArray;
          }

          function wordToHex(lValue) {
            var wordToHexValue = "", wordToHexValue_temp = "", lByte, lCount;
            for (lCount = 0; lCount <= 3; lCount++) {
              lByte = (lValue >>> (lCount * 8)) & 255;
              wordToHexValue_temp = "0" + lByte.toString(16);
              wordToHexValue = wordToHexValue + wordToHexValue_temp.substr(wordToHexValue_temp.length - 2, 2);
            }
            return wordToHexValue;
          }

          var x = [], k, AA, BB, CC, DD, a, b, c, d;
          var S11=7, S12=12, S13=17, S14=22, S21=5, S22=9, S23=14, S24=20;
          var S31=4, S32=11, S33=16, S34=23, S41=6, S42=10, S43=15, S44=21;

          x = convertToWordArray(string);
          a = 0x67452301; b = 0xEFCDAB89; c = 0x98BADCFE; d = 0x10325476;

          for (k = 0; k < x.length; k += 16) {
            AA = a; BB = b; CC = c; DD = d;
            a = FF(a, b, c, d, x[k+0],  S11, 0xD76AA478); d = FF(d, a, b, c, x[k+1],  S12, 0xE8C7B756);
            c = FF(c, d, a, b, x[k+2],  S13, 0x242070DB); b = FF(b, c, d, a, x[k+3],  S14, 0xC1BDCEEE);
            a = FF(a, b, c, d, x[k+4],  S11, 0xF57C0FAF); d = FF(d, a, b, c, x[k+5],  S12, 0x4787C62A);
            c = FF(c, d, a, b, x[k+6],  S13, 0xA8304613); b = FF(b, c, d, a, x[k+7],  S14, 0xFD469501);
            a = FF(a, b, c, d, x[k+8],  S11, 0x698098D8); d = FF(d, a, b, c, x[k+9],  S12, 0x8B44F7AF);
            c = FF(c, d, a, b, x[k+10], S13, 0xFFFF5BB1); b = FF(b, c, d, a, x[k+11], S14, 0x895CD7BE);
            a = FF(a, b, c, d, x[k+12], S11, 0x6B901122); d = FF(d, a, b, c, x[k+13], S12, 0xFD987193);
            c = FF(c, d, a, b, x[k+14], S13, 0xA679438E); b = FF(b, c, d, a, x[k+15], S14, 0x49B40821);
            a = GG(a, b, c, d, x[k+1],  S21, 0xF61E2562); d = GG(d, a, b, c, x[k+6],  S22, 0xC040B340);
            c = GG(c, d, a, b, x[k+11], S23, 0x265E5A51); b = GG(b, c, d, a, x[k+0],  S24, 0xE9B6C7AA);
            a = GG(a, b, c, d, x[k+5],  S21, 0xD62F105D); d = GG(d, a, b, c, x[k+10], S22, 0x2441453);
            c = GG(c, d, a, b, x[k+15], S23, 0xD8A1E681); b = GG(b, c, d, a, x[k+4],  S24, 0xE7D3FBC8);
            a = GG(a, b, c, d, x[k+9],  S21, 0x21E1CDE6); d = GG(d, a, b, c, x[k+14], S22, 0xC33707D6);
            c = GG(c, d, a, b, x[k+3],  S23, 0xF4D50D87); b = GG(b, c, d, a, x[k+8],  S24, 0x455A14ED);
            a = GG(a, b, c, d, x[k+13], S21, 0xA9E3E905); d = GG(d, a, b, c, x[k+2],  S22, 0xFCEFA3F8);
            c = GG(c, d, a, b, x[k+7],  S23, 0x676F02D9); b = GG(b, c, d, a, x[k+12], S24, 0x8D2A4C8A);
            a = HH(a, b, c, d, x[k+5],  S31, 0xFFFA3942); d = HH(d, a, b, c, x[k+8],  S32, 0x8771F681);
            c = HH(c, d, a, b, x[k+11], S33, 0x6D9D6122); b = HH(b, c, d, a, x[k+14], S34, 0xFDE5380C);
            a = HH(a, b, c, d, x[k+1],  S31, 0xA4BEEA44); d = HH(d, a, b, c, x[k+4],  S32, 0x4BDECFA9);
            c = HH(c, d, a, b, x[k+7],  S33, 0xF6BB4B60); b = HH(b, c, d, a, x[k+10], S34, 0xBEBFBC70);
            a = HH(a, b, c, d, x[k+13], S31, 0x289B7EC6); d = HH(d, a, b, c, x[k+0],  S32, 0xEAA127FA);
            c = HH(c, d, a, b, x[k+3],  S33, 0xD4EF3085); b = HH(b, c, d, a, x[k+6],  S34, 0x4881D05);
            a = HH(a, b, c, d, x[k+9],  S31, 0xD9D4D039); d = HH(d, a, b, c, x[k+12], S32, 0xE6DB99E5);
            c = HH(c, d, a, b, x[k+15], S33, 0x1FA27CF8); b = HH(b, c, d, a, x[k+2],  S34, 0xC4AC5665);
            a = II(a, b, c, d, x[k+0],  S41, 0xF4292244); d = II(d, a, b, c, x[k+7],  S42, 0x432AFF97);
            c = II(c, d, a, b, x[k+14], S43, 0xAB9423A7); b = II(b, c, d, a, x[k+5],  S44, 0xFC93A039);
            a = II(a, b, c, d, x[k+12], S41, 0x655B59C3); d = II(d, a, b, c, x[k+3],  S42, 0x8F0CCC92);
            c = II(c, d, a, b, x[k+10], S43, 0xFFEFF47D); b = II(b, c, d, a, x[k+1],  S44, 0x85845DD1);
            a = II(a, b, c, d, x[k+8],  S41, 0x6FA87E4F); d = II(d, a, b, c, x[k+15], S42, 0xFE2CE6E0);
            c = II(c, d, a, b, x[k+6],  S43, 0xA3014314); b = II(b, c, d, a, x[k+13], S44, 0x4E0811A1);
            a = II(a, b, c, d, x[k+4],  S41, 0xF7537E82); d = II(d, a, b, c, x[k+11], S42, 0xBD3AF235);
            c = II(c, d, a, b, x[k+2],  S43, 0x2AD7D2BB); b = II(b, c, d, a, x[k+9],  S44, 0xEB86D391);
            a = addUnsigned(a, AA); b = addUnsigned(b, BB); c = addUnsigned(c, CC); d = addUnsigned(d, DD);
          }
          return (wordToHex(a) + wordToHex(b) + wordToHex(c) + wordToHex(d)).toLowerCase();
        }

        // Base64 编解码函数
        function __base64Encode__(str) {
          try {
            // 处理 Unicode 字符
            var utf8Bytes = unescape(encodeURIComponent(String(str)));
            var base64 = '';
            var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
            var i = 0;
            while (i < utf8Bytes.length) {
              var b1 = utf8Bytes.charCodeAt(i++) & 0xFF;
              var b2 = i < utf8Bytes.length ? utf8Bytes.charCodeAt(i++) & 0xFF : 0;
              var b3 = i < utf8Bytes.length ? utf8Bytes.charCodeAt(i++) & 0xFF : 0;
              var triplet = (b1 << 16) | (b2 << 8) | b3;
              base64 += chars[(triplet >> 18) & 0x3F];
              base64 += chars[(triplet >> 12) & 0x3F];
              base64 += (i > utf8Bytes.length + 1) ? '=' : chars[(triplet >> 6) & 0x3F];
              base64 += (i > utf8Bytes.length) ? '=' : chars[triplet & 0x3F];
            }
            return base64;
          } catch (e) {
            console.error('[base64Encode] 编码失败: ' + e);
            return '';
          }
        }

        function __base64Decode__(str) {
          try {
            var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
            var output = '';
            str = String(str).replace(/[^A-Za-z0-9+/]/g, '');
            for (var i = 0; i < str.length; i += 4) {
              var b1 = chars.indexOf(str.charAt(i));
              var b2 = chars.indexOf(str.charAt(i + 1));
              var b3 = chars.indexOf(str.charAt(i + 2));
              var b4 = chars.indexOf(str.charAt(i + 3));
              output += String.fromCharCode((b1 << 2) | (b2 >> 4));
              if (b3 !== -1 && str.charAt(i + 2) !== '=') {
                output += String.fromCharCode(((b2 & 0x0F) << 4) | (b3 >> 2));
              }
              if (b4 !== -1 && str.charAt(i + 3) !== '=') {
                output += String.fromCharCode(((b3 & 0x03) << 6) | b4);
              }
            }
            // 解码 UTF-8
            return decodeURIComponent(escape(output));
          } catch (e) {
            console.error('[base64Decode] 解码失败: ' + e);
            return '';
          }
        }

        // HMAC-SHA256 实现 (基于 crypto-js 的标准实现)
        function __hmacSha256__(message, key) {
          // SHA-256 核心实现
          function sha256(message) {
            function rightRotate(value, amount) {
              return (value >>> amount) | (value << (32 - amount));
            }

            var mathPow = Math.pow;
            var maxWord = mathPow(2, 32);
            var i, j;
            var result = '';

            var words = [];
            var asciiBitLength = message.length * 8;

            var hash = sha256.h = sha256.h || [];
            var k = sha256.k = sha256.k || [];
            var primeCounter = k.length;

            var isComposite = {};
            for (var candidate = 2; primeCounter < 64; candidate++) {
              if (!isComposite[candidate]) {
                for (i = 0; i < 313; i += candidate) {
                  isComposite[i] = candidate;
                }
                hash[primeCounter] = (mathPow(candidate, .5) * maxWord) | 0;
                k[primeCounter++] = (mathPow(candidate, 1 / 3) * maxWord) | 0;
              }
            }

            message += '\\x80';
            while (message.length % 64 - 56) message += '\\x00';
            for (i = 0; i < message.length; i++) {
              j = message.charCodeAt(i);
              if (j >> 8) return;
              words[i >> 2] |= j << ((3 - i) % 4) * 8;
            }
            words[words.length] = ((asciiBitLength / maxWord) | 0);
            words[words.length] = (asciiBitLength);

            for (j = 0; j < words.length;) {
              var w = words.slice(j, j += 16);
              var oldHash = hash;
              hash = hash.slice(0, 8);

              for (i = 0; i < 64; i++) {
                var w15 = w[i - 15], w2 = w[i - 2];

                var a = hash[0], e = hash[4];
                var temp1 = hash[7]
                  + (rightRotate(e, 6) ^ rightRotate(e, 11) ^ rightRotate(e, 25))
                  + ((e & hash[5]) ^ ((~e) & hash[6]))
                  + k[i]
                  + (w[i] = (i < 16) ? w[i] : (
                      w[i - 16]
                      + (rightRotate(w15, 7) ^ rightRotate(w15, 18) ^ (w15 >>> 3))
                      + w[i - 7]
                      + (rightRotate(w2, 17) ^ rightRotate(w2, 19) ^ (w2 >>> 10))
                    ) | 0
                  );
                var temp2 = (rightRotate(a, 2) ^ rightRotate(a, 13) ^ rightRotate(a, 22))
                  + ((a & hash[1]) ^ (a & hash[2]) ^ (hash[1] & hash[2]));

                hash = [(temp1 + temp2) | 0].concat(hash);
                hash[4] = (hash[4] + temp1) | 0;
              }

              for (i = 0; i < 8; i++) {
                hash[i] = (hash[i] + oldHash[i]) | 0;
              }
            }

            for (i = 0; i < 8; i++) {
              for (j = 3; j + 1; j--) {
                var b = (hash[i] >> (j * 8)) & 255;
                result += ((b < 16) ? 0 : '') + b.toString(16);
              }
            }
            return result;
          }

          // HMAC 实现
          function hmac(key, message) {
            if (key.length > 64) {
              key = sha256(key);
            }

            var opad = '', ipad = '';
            for (var i = 0; i < 64; i++) {
              var keyByte = key.charCodeAt(i) || 0;
              opad += String.fromCharCode(keyByte ^ 0x5c);
              ipad += String.fromCharCode(keyByte ^ 0x36);
            }

            return sha256(opad + sha256(ipad + message));
          }

          return hmac(key, message);
        }

        // 扩展 java 对象,兼容 legado Android 的 AnalyzeUrl.put/get 方法
        // 注意: 不要完全覆盖 java 对象,否则会丢失 JsEngine.initialize() 中注入的 java.ajax 桥接
        // 使用条件赋值方式,只添加缺失的方法
        if (typeof java === 'undefined' || java === null || typeof java !== 'object') {
          var java = {};
        }

        // AnalyzeUrl 的 put/get 必须使用当前 URL 解析上下文自己的变量存储，
        // 不能复用 JsEngine 全局桥接版本，否则会错误写到书源变量上下文。
        java.put = function(key, value) {
          var strValue = String(value);
          __javaStorage__[String(key)] = strValue;
          return strValue;
        };
        java.get = function(key) {
          return __javaStorage__[String(key)] || '';
        };
        function __normalizeConnectUrl__(value) {
          if (value === null || value === undefined) return '';
          var text = String(value).trim();
          if (!text) return '';
          if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\\/\\/[^\\/?#]+\\/?\$/.test(text)) {
            return text.charAt(text.length - 1) === '/' ? text : text + '/';
          }
          return text;
        }
        function __createConnectShim__(value) {
          var normalizedUrl = __normalizeConnectUrl__(value);
          var emptyHeaders = { get: function() { return ''; } };
          return {
            raw: function() { return this; },
            request: function() { return this; },
            response: function() { return this; },
            execute: function() { return this; },
            get: function() { return this; },
            post: function() { return this; },
            url: function() { return normalizedUrl; },
            body: function() { return ''; },
            text: function() { return ''; },
            header: function() { return ''; },
            headers: function() { return emptyHeaders; },
            statusCode: function() { return 200; },
            status: function() { return 200; },
            code: function() { return 200; }
          };
        }
        java.connect = java.connect || function(url) {
          return __createConnectShim__(url);
        };
        java.getCookie = java.getCookie || function(url, key) {
          return cookie.getCookie(url, key);
        };
        java.putCookie = java.putCookie || function(url, cookieStr) {
          // 注意: 此方法仅更新 JS 上下文中的 cookie 对象
          // 实际持久化需要通过 Dart 端的 CookieRepository
          return cookie.setCookie(url, cookieStr);
        };
        java.md5Encode = java.md5Encode || function(str) {
          // MD5加密方法,使用纯JavaScript实现
          return __md5__(String(str));
        };
        java.base64Encode = java.base64Encode || function(str) {
          return __base64Encode__(String(str));
        };
        java.base64Decode = java.base64Decode || function(str) {
          return __base64Decode__(String(str));
        };
        java.base64DecodeToByteArray = java.base64DecodeToByteArray || function(str) {
          // 返回解码后的字符串(JS中没有真正的字节数组)
          return __base64Decode__(String(str));
        };
        java.HMacHex = java.HMacHex || function(data, key, algorithm) {
          // 简化实现,返回 HMAC 签名的十六进制字符串
          // algorithm 可以是 HmacMD5, HmacSHA1, HmacSHA256 等
          console.log('[java.HMacHex] algorithm=' + algorithm + ', data长度=' + data.length);
          return __hmacSha256__(String(data), String(key));
        };
        java.encodeURI = java.encodeURI || function(str) {
          return encodeURIComponent(String(str));
        };
        java.decodeURI = java.decodeURI || function(str) {
          return decodeURIComponent(String(str));
        };
        java.timeFormat = java.timeFormat || function(timestamp, format) {
          var d = new Date(timestamp);
          if (!format) format = 'yyyy-MM-dd HH:mm:ss';
          var year = d.getFullYear();
          var month = String(d.getMonth() + 1).padStart(2, '0');
          var day = String(d.getDate()).padStart(2, '0');
          var hours = String(d.getHours()).padStart(2, '0');
          var minutes = String(d.getMinutes()).padStart(2, '0');
          var seconds = String(d.getSeconds()).padStart(2, '0');
          return format
            .replace('yyyy', year)
            .replace('MM', month)
            .replace('dd', day)
            .replace('HH', hours)
            .replace('mm', minutes)
            .replace('ss', seconds);
        };
        // 注意: 不要覆盖 java.ajax! 它在 JsEngine.initialize() 中已经正确实现,
        // 支持通过 onMessage('__ajax__') 桥接到 Dart 端进行 HTTP 请求

        // 日志和提示方法（条件赋值，不覆盖已有实现）
        java.toast = java.toast || function(msg) {
          if (msg === null || msg === undefined) return;
          console.log('[TOAST] ' + String(msg));
        };
        java.longToast = java.longToast || function(msg) {
          if (msg === null || msg === undefined) return;
          console.log('[LONG_TOAST] ' + String(msg));
        };
        java.log = java.log || function(msg) {
          console.log('[LOG] ' + (msg === null || msg === undefined ? 'null' : String(msg)));
          return msg;
        };
        java.logType = java.logType || function(any) {
          var type = typeof any;
          if (any === null) type = 'null';
          else if (Array.isArray(any)) type = 'array';
          console.log('[LOG_TYPE] ' + type);
        };

        // URL编解码函数
        function urlEncode(str) {
          return encodeURIComponent(String(str));
        }
        function urlDecode(str) {
          return decodeURIComponent(String(str));
        }

        // 全局函数别名,兼容书源中直接调用
        var base64Encode = java.base64Encode;
        var base64Decode = java.base64Decode;
      ''';

      // 使用 globalScope: true 确保变量在全局作用域声明
      await _jsEngine.evaluateWithContext(javaSetupCode, globalScope: true);

      // 注入上下文变量（使用 globalScope: true 确保在全局作用域声明）
      await _injectJsContextVariables(context, jsCode);

      // The engine resolves the source library from the rule context.
      final evalResult = await _jsEngine.evaluateWithContext(
        processedJsCode,
        context: context,
        captureErrors: true,
        cancelToken: requestContext?.cancelToken,
      );

      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        'JS执行结果: $evalResult (${evalResult.runtimeType})',
      );

      // 同步变量存储回 Dart
      final storageJson = await _jsEngine.evaluateWithContext(
        'JSON.stringify(__javaStorage__)',
      );

      if (storageJson != null &&
          storageJson is String &&
          storageJson.isNotEmpty) {
        try {
          final Map<String, dynamic> updatedStorage = jsonDecode(storageJson);
          updatedStorage.forEach((key, value) {
            _variableStorage[key] = value?.toString() ?? '';
          });

          DiagnosticLogger.logVerbose(
            DiagnosticLogger.analyzeUrl,
            'Java变量存储已同步: ${_variableStorage.length} entries',
          );
        } catch (e) {
          DiagnosticLogger.logError(
            DiagnosticLogger.analyzeUrl,
            '变量存储同步失败',
            error: e,
          );
        }
      }

      // 提取 source.setVariable() 的更新
      // 检查 __dart_variable_updates 全局变量
      try {
        final varUpdatesJson = await _jsEngine.evaluateWithContext(
          'typeof __dart_variable_updates !== "undefined" ? JSON.stringify(__dart_variable_updates) : null',
        );

        if (varUpdatesJson != null &&
            varUpdatesJson is String &&
            varUpdatesJson != 'null' &&
            varUpdatesJson.isNotEmpty) {
          final Map<String, dynamic> updates = jsonDecode(varUpdatesJson);
          _variableStorage.clear();
          _variableStorage.addAll(
            updates.map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
          );
          _variableStoreUpdated = true;

          // 同步变量更新到 requestContext（如果存在）
          if (requestContext != null) {
            for (final entry in updates.entries) {
              requestContext!.setStoreVariable(entry.key, entry.value);
            }
            DiagnosticLogger.log(
              DiagnosticLogger.analyzeUrl,
              'source.setVariable() 已同步到 requestContext (traceId: ${requestContext!.traceId})',
            );
          }

          DiagnosticLogger.log(
            DiagnosticLogger.analyzeUrl,
            'source.setVariable() 已更新 ${_variableStorage.length} 个变量',
          );
        }
      } catch (e) {
        DiagnosticLogger.logError(
          DiagnosticLogger.analyzeUrl,
          '提取 source.setVariable 更新失败',
          error: e,
        );
      }

      // 处理返回值类型
      if (evalResult == null) {
        return await _resolveJsReturnValue(currentResult: currentResult);
      }

      // 如果是数字且为整数,格式化为整数字符串(与Android一致)
      if (evalResult is double && evalResult % 1.0 == 0.0) {
        return evalResult.toInt().toString();
      }

      final resultStr = evalResult.toString().trim();

      // 检测 Promise 未解析的情况
      // 当 JS 返回 Promise 对象但未被正确 await 时，toString() 会返回 "[object Promise]"
      if (resultStr == '[object Promise]') {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.analyzeUrl,
          '⚠️ JS 执行返回了未解析的 Promise，可能导致 URL 错误。'
          '请检查 JS 代码是否需要使用异步请求模式。',
        );
        // 返回空字符串，避免将 "[object Promise]" 插入 URL
        return '';
      }

      if ((resultStr == 'undefined' || resultStr == 'null') &&
          _containsScriptMarker(currentResult)) {
        return await _resolveJsReturnValue(currentResult: currentResult);
      }

      if (_containsScriptMarker(resultStr) &&
          _containsScriptMarker(currentResult)) {
        return await _resolveJsReturnValue(
          currentResult: currentResult,
          fallbackResult: resultStr,
        );
      }

      return resultStr;
    } catch (e) {
      throw StateError('JavaScript执行失败: $e');
    }
  }

  /// 使用预请求引擎评估包含 java.ajax() 的 JavaScript 代码
  ///
  /// 参数:
  /// - [jsCode]: 待执行的 JavaScript 代码
  /// - [currentResult]: 当前结果值
  /// - [context]: JavaScript 上下文变量
  ///
  /// 返回:
  /// - String: JavaScript 执行结果
  Future<String> _evalJSWithPreRequest(
    String jsCode,
    String currentResult,
    Map<String, dynamic> context,
  ) async {
    try {
      // 获取多域名的 cookies（支持 cookie.getKey 的 URL 参数）
      final cookieMap = await _collectCookiesForDomains(jsCode);

      // 获取当前域名的 cookie 作为默认值
      String cookieValue = '';
      if (_cookieRepository != null && baseUrl.isNotEmpty) {
        try {
          final cookieData = await _cookieRepository.getCookieByUrl(baseUrl);
          if (cookieData != null && cookieData.cookie.isNotEmpty) {
            cookieValue = cookieData.cookie;
          } else {
            // 尝试通过域名获取
            final cookies = await _cookieRepository.getCookiesByDomain(
              Uri.parse(baseUrl).host,
            );
            if (cookies.isNotEmpty) {
              cookieValue = cookies.map((c) => c.cookie).join('; ');
            }
          }
        } catch (e) {
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.analyzeUrl,
            '获取 cookie 失败: $e',
          );
        }
      }

      // 构建完整的 JavaScript 代码（包含上下文和 java 对象）
      final javaSetupCode =
          '''
        // Polyfill: 让 match 返回 null 时改为返回空数组，避免 [index] 访问报错
        (function() {
          var originalMatch = String.prototype.match;
          String.prototype.match = function(regexp) {
            var result = originalMatch.call(this, regexp);
            return result === null ? [] : result;
          };
        })();

        // 初始化变量存储(从 Dart 同步)
        var __javaStorage__ = ${jsonEncode(_variableStorage)};

        // 多域名 cookie 映射（支持 cookie.getKey 的 URL 参数）
        var __cookieMap__ = ${jsonEncode(cookieMap)};

        // 混淆敏感信息用于调试日志
        function __redact__(str) {
          if (!str || str.length <= 8) return '***';
          return str.substring(0, 4) + '...' + str.substring(str.length - 4);
        }

        // 注入 cookie 对象（支持多域名查询）
        var cookie = {
          _value: ${jsonEncode(cookieValue)},
          _getDomainFromUrl: function(url) {
            // 从 URL 中提取域名
            if (!url) return '';
            try {
              // 处理各种 URL 格式
              var match = url.match(/^(?:https?:\\/\\/)?([^\\/:]+)/i);
              if (match && match[1]) {
                var host = match[1].toLowerCase();
                // 移除 www. 前缀和 m. 前缀以获取主域名
                host = host.replace(/^(www\\.|m\\.)/i, '');
                return host;
              }
            } catch (e) {}
            return '';
          },
          getCookie: function(url, key) {
            console.log('[DEBUG cookie.getCookie] url=' + url + ', key=' + key);
            console.log('[DEBUG cookie.getCookie] __cookieMap__ keys: ' + Object.keys(__cookieMap__).join(', '));
            console.log('[DEBUG cookie.getCookie] this._value: ' + __redact__(this._value || ''));

            // 确定要使用的 cookie 值
            var cookieStr = this._value;

            // 如果提供了 URL，尝试从对应域名获取 cookie
            if (url && typeof url === 'string') {
              var domain = this._getDomainFromUrl(url);
              console.log('[DEBUG cookie.getCookie] 提取的域名: ' + domain);
              if (domain && __cookieMap__[domain]) {
                cookieStr = __cookieMap__[domain];
                console.log('[DEBUG cookie.getCookie] 从 __cookieMap__ 找到 cookie: ' + __redact__(cookieStr));
              } else {
                console.log('[DEBUG cookie.getCookie] __cookieMap__[' + domain + '] 不存在!');
              }
            }

            // 如果没有指定 key，返回完整的 cookie 字符串
            if (!key) return cookieStr;

            // 查找指定的 key
            var cookies = cookieStr.split(';');
            for (var i = 0; i < cookies.length; i++) {
              var parts = cookies[i].trim().split('=');
              if (parts.length >= 2 && parts[0] === key) {
                var foundValue = parts.slice(1).join('=');
                console.log('[DEBUG cookie.getCookie] 找到 key=' + key + ', value=' + __redact__(foundValue));
                return foundValue;
              }
            }
            console.log('[DEBUG cookie.getCookie] 未找到 key=' + key);
            return '';
          },
          setCookie: function(url, value) {
            this._value = value;
            return value;
          },
          removeCookie: function(url) {
            this._value = '';
            return '';
          },
          getKey: function(url, key) {
            return this.getCookie(url, key);
          }
        };

        // MD5 工具函数（纯JavaScript实现，用于java.md5Encode）
        function __md5__(string) {
          function rotateLeft(value, shift) {
            return (value << shift) | (value >>> (32 - shift));
          }
          function addUnsigned(x, y) {
            var lsw = (x & 0xFFFF) + (y & 0xFFFF);
            var msw = (x >> 16) + (y >> 16) + (lsw >> 16);
            return (msw << 16) | (lsw & 0xFFFF);
          }
          function F(x, y, z) { return (x & y) | ((~x) & z); }
          function G(x, y, z) { return (x & z) | (y & (~z)); }
          function H(x, y, z) { return x ^ y ^ z; }
          function I(x, y, z) { return y ^ (x | (~z)); }
          function FF(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(F(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }
          function GG(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(G(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }
          function HH(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(H(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }
          function II(a,b,c,d,x,s,ac) { a = addUnsigned(a, addUnsigned(addUnsigned(I(b, c, d), x), ac)); return addUnsigned(rotateLeft(a, s), b); }

          function convertToWordArray(string) {
            var lWordCount, lMessageLength = string.length, lNumberOfWords_temp1 = lMessageLength + 8;
            var lNumberOfWords_temp2 = (lNumberOfWords_temp1 - (lNumberOfWords_temp1 % 64)) / 64;
            var lNumberOfWords = (lNumberOfWords_temp2 + 1) * 16;
            var lWordArray = Array(lNumberOfWords - 1);
            var lBytePosition = 0, lByteCount = 0;
            while (lByteCount < lMessageLength) {
              lWordCount = (lByteCount - (lByteCount % 4)) / 4;
              lBytePosition = (lByteCount % 4) * 8;
              lWordArray[lWordCount] = (lWordArray[lWordCount] | (string.charCodeAt(lByteCount) << lBytePosition));
              lByteCount++;
            }
            lWordCount = (lByteCount - (lByteCount % 4)) / 4;
            lBytePosition = (lByteCount % 4) * 8;
            lWordArray[lWordCount] = lWordArray[lWordCount] | (0x80 << lBytePosition);
            lWordArray[lNumberOfWords - 2] = lMessageLength << 3;
            lWordArray[lNumberOfWords - 1] = lMessageLength >>> 29;
            return lWordArray;
          }

          function wordToHex(lValue) {
            var wordToHexValue = "", wordToHexValue_temp = "", lByte, lCount;
            for (lCount = 0; lCount <= 3; lCount++) {
              lByte = (lValue >>> (lCount * 8)) & 255;
              wordToHexValue_temp = "0" + lByte.toString(16);
              wordToHexValue = wordToHexValue + wordToHexValue_temp.substr(wordToHexValue_temp.length - 2, 2);
            }
            return wordToHexValue;
          }

          var x = [], k, AA, BB, CC, DD, a, b, c, d;
          var S11=7, S12=12, S13=17, S14=22, S21=5, S22=9, S23=14, S24=20;
          var S31=4, S32=11, S33=16, S34=23, S41=6, S42=10, S43=15, S44=21;

          x = convertToWordArray(string);
          a = 0x67452301; b = 0xEFCDAB89; c = 0x98BADCFE; d = 0x10325476;

          for (k = 0; k < x.length; k += 16) {
            AA = a; BB = b; CC = c; DD = d;
            a = FF(a, b, c, d, x[k+0],  S11, 0xD76AA478); d = FF(d, a, b, c, x[k+1],  S12, 0xE8C7B756);
            c = FF(c, d, a, b, x[k+2],  S13, 0x242070DB); b = FF(b, c, d, a, x[k+3],  S14, 0xC1BDCEEE);
            a = FF(a, b, c, d, x[k+4],  S11, 0xF57C0FAF); d = FF(d, a, b, c, x[k+5],  S12, 0x4787C62A);
            c = FF(c, d, a, b, x[k+6],  S13, 0xA8304613); b = FF(b, c, d, a, x[k+7],  S14, 0xFD469501);
            a = FF(a, b, c, d, x[k+8],  S11, 0x698098D8); d = FF(d, a, b, c, x[k+9],  S12, 0x8B44F7AF);
            c = FF(c, d, a, b, x[k+10], S13, 0xFFFF5BB1); b = FF(b, c, d, a, x[k+11], S14, 0x895CD7BE);
            a = FF(a, b, c, d, x[k+12], S11, 0x6B901122); d = FF(d, a, b, c, x[k+13], S12, 0xFD987193);
            c = FF(c, d, a, b, x[k+14], S13, 0xA679438E); b = FF(b, c, d, a, x[k+15], S14, 0x49B40821);
            a = GG(a, b, c, d, x[k+1],  S21, 0xF61E2562); d = GG(d, a, b, c, x[k+6],  S22, 0xC040B340);
            c = GG(c, d, a, b, x[k+11], S23, 0x265E5A51); b = GG(b, c, d, a, x[k+0],  S24, 0xE9B6C7AA);
            a = GG(a, b, c, d, x[k+5],  S21, 0xD62F105D); d = GG(d, a, b, c, x[k+10], S22, 0x2441453);
            c = GG(c, d, a, b, x[k+15], S23, 0xD8A1E681); b = GG(b, c, d, a, x[k+4],  S24, 0xE7D3FBC8);
            a = GG(a, b, c, d, x[k+9],  S21, 0x21E1CDE6); d = GG(d, a, b, c, x[k+14], S22, 0xC33707D6);
            c = GG(c, d, a, b, x[k+3],  S23, 0xF4D50D87); b = GG(b, c, d, a, x[k+8],  S24, 0x455A14ED);
            a = GG(a, b, c, d, x[k+13], S21, 0xA9E3E905); d = GG(d, a, b, c, x[k+2],  S22, 0xFCEFA3F8);
            c = GG(c, d, a, b, x[k+7],  S23, 0x676F02D9); b = GG(b, c, d, a, x[k+12], S24, 0x8D2A4C8A);
            a = HH(a, b, c, d, x[k+5],  S31, 0xFFFA3942); d = HH(d, a, b, c, x[k+8],  S32, 0x8771F681);
            c = HH(c, d, a, b, x[k+11], S33, 0x6D9D6122); b = HH(b, c, d, a, x[k+14], S34, 0xFDE5380C);
            a = HH(a, b, c, d, x[k+1],  S31, 0xA4BEEA44); d = HH(d, a, b, c, x[k+4],  S32, 0x4BDECFA9);
            c = HH(c, d, a, b, x[k+7],  S33, 0xF6BB4B60); b = HH(b, c, d, a, x[k+10], S34, 0xBEBFBC70);
            a = HH(a, b, c, d, x[k+13], S31, 0x289B7EC6); d = HH(d, a, b, c, x[k+0],  S32, 0xEAA127FA);
            c = HH(c, d, a, b, x[k+3],  S33, 0xD4EF3085); b = HH(b, c, d, a, x[k+6],  S34, 0x4881D05);
            a = HH(a, b, c, d, x[k+9],  S31, 0xD9D4D039); d = HH(d, a, b, c, x[k+12], S32, 0xE6DB99E5);
            c = HH(c, d, a, b, x[k+15], S33, 0x1FA27CF8); b = HH(b, c, d, a, x[k+2],  S34, 0xC4AC5665);
            a = II(a, b, c, d, x[k+0],  S41, 0xF4292244); d = II(d, a, b, c, x[k+7],  S42, 0x432AFF97);
            c = II(c, d, a, b, x[k+14], S43, 0xAB9423A7); b = II(b, c, d, a, x[k+5],  S44, 0xFC93A039);
            a = II(a, b, c, d, x[k+12], S41, 0x655B59C3); d = II(d, a, b, c, x[k+3],  S42, 0x8F0CCC92);
            c = II(c, d, a, b, x[k+10], S43, 0xFFEFF47D); b = II(b, c, d, a, x[k+1],  S44, 0x85845DD1);
            a = II(a, b, c, d, x[k+8],  S41, 0x6FA87E4F); d = II(d, a, b, c, x[k+15], S42, 0xFE2CE6E0);
            c = II(c, d, a, b, x[k+6],  S43, 0xA3014314); b = II(b, c, d, a, x[k+13], S44, 0x4E0811A1);
            a = II(a, b, c, d, x[k+4],  S41, 0xF7537E82); d = II(d, a, b, c, x[k+11], S42, 0xBD3AF235);
            c = II(c, d, a, b, x[k+2],  S43, 0x2AD7D2BB); b = II(b, c, d, a, x[k+9],  S44, 0xEB86D391);
            a = addUnsigned(a, AA); b = addUnsigned(b, BB); c = addUnsigned(c, CC); d = addUnsigned(d, DD);
          }
          return (wordToHex(a) + wordToHex(b) + wordToHex(c) + wordToHex(d)).toLowerCase();
        }

        // Base64 编解码函数
        function __base64Encode__(str) {
          try {
            var utf8Bytes = unescape(encodeURIComponent(String(str)));
            var base64 = '';
            var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
            var i = 0;
            while (i < utf8Bytes.length) {
              var b1 = utf8Bytes.charCodeAt(i++) & 0xFF;
              var b2 = i < utf8Bytes.length ? utf8Bytes.charCodeAt(i++) & 0xFF : 0;
              var b3 = i < utf8Bytes.length ? utf8Bytes.charCodeAt(i++) & 0xFF : 0;
              var triplet = (b1 << 16) | (b2 << 8) | b3;
              base64 += chars[(triplet >> 18) & 0x3F];
              base64 += chars[(triplet >> 12) & 0x3F];
              base64 += (i > utf8Bytes.length + 1) ? '=' : chars[(triplet >> 6) & 0x3F];
              base64 += (i > utf8Bytes.length) ? '=' : chars[triplet & 0x3F];
            }
            return base64;
          } catch (e) { return ''; }
        }

        function __base64Decode__(str) {
          try {
            var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
            var output = '';
            str = String(str).replace(/[^A-Za-z0-9+/]/g, '');
            for (var i = 0; i < str.length; i += 4) {
              var b1 = chars.indexOf(str.charAt(i));
              var b2 = chars.indexOf(str.charAt(i + 1));
              var b3 = chars.indexOf(str.charAt(i + 2));
              var b4 = chars.indexOf(str.charAt(i + 3));
              output += String.fromCharCode((b1 << 2) | (b2 >> 4));
              if (b3 !== -1 && str.charAt(i + 2) !== '=') {
                output += String.fromCharCode(((b2 & 0x0F) << 4) | (b3 >> 2));
              }
              if (b4 !== -1 && str.charAt(i + 3) !== '=') {
                output += String.fromCharCode(((b3 & 0x03) << 6) | b4);
              }
            }
            return decodeURIComponent(escape(output));
          } catch (e) { return ''; }
        }

        // 扩展 java 对象,兼容 legado Android 的 AnalyzeUrl.put/get 方法
        // 注意: 不要完全覆盖 java 对象,保留 JsEngine.initialize() 中注入的方法
        if (typeof java === 'undefined' || java === null || typeof java !== 'object') {
          var java = {};
        }

        // AnalyzeUrl 的 put/get 必须绑定到当前 URL 解析上下文。
        java.put = function(key, value) {
          var strValue = String(value);
          __javaStorage__[String(key)] = strValue;
          return strValue;
        };
        java.get = function(key) {
          return __javaStorage__[String(key)] || '';
        };
        function __normalizeConnectUrl__(value) {
          if (value === null || value === undefined) return '';
          var text = String(value).trim();
          if (!text) return '';
          if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\\/\\/[^\\/?#]+\\/?\$/.test(text)) {
            return text.charAt(text.length - 1) === '/' ? text : text + '/';
          }
          return text;
        }
        function __createConnectShim__(value) {
          var normalizedUrl = __normalizeConnectUrl__(value);
          var emptyHeaders = { get: function() { return ''; } };
          return {
            raw: function() { return this; },
            request: function() { return this; },
            response: function() { return this; },
            execute: function() { return this; },
            get: function() { return this; },
            post: function() { return this; },
            url: function() { return normalizedUrl; },
            body: function() { return ''; },
            text: function() { return ''; },
            header: function() { return ''; },
            headers: function() { return emptyHeaders; },
            statusCode: function() { return 200; },
            status: function() { return 200; },
            code: function() { return 200; }
          };
        }
        java.connect = java.connect || function(url) {
          return __createConnectShim__(url);
        };
        java.getCookie = java.getCookie || function(url, key) {
          return cookie.getCookie(url, key);
        };
        java.putCookie = java.putCookie || function(url, cookieStr) {
          return cookie.setCookie(url, cookieStr);
        };
        java.md5Encode = java.md5Encode || function(str) {
          return __md5__(String(str));
        };
        java.base64Encode = java.base64Encode || function(str) {
          return __base64Encode__(String(str));
        };
        java.base64Decode = java.base64Decode || function(str) {
          return __base64Decode__(String(str));
        };
        java.encodeURI = java.encodeURI || function(str) {
          return encodeURIComponent(String(str));
        };
        java.decodeURI = java.decodeURI || function(str) {
          return decodeURIComponent(String(str));
        };
        // 注意: java.ajax 占位符,将由预请求引擎重写
        // 这里不需要定义,让预请求引擎来处理

        // 日志和提示方法（条件赋值，不覆盖已有实现）
        java.toast = java.toast || function(msg) {
          if (msg === null || msg === undefined) return;
          console.log('[TOAST] ' + String(msg));
        };
        java.longToast = java.longToast || function(msg) {
          if (msg === null || msg === undefined) return;
          console.log('[LONG_TOAST] ' + String(msg));
        };
        java.log = java.log || function(msg) {
          console.log('[LOG] ' + (msg === null || msg === undefined ? 'null' : String(msg)));
          return msg;
        };
        java.logType = java.logType || function(any) {
          var type = typeof any;
          if (any === null) type = 'null';
          else if (Array.isArray(any)) type = 'array';
          console.log('[LOG_TYPE] ' + type);
        };

        // URL编解码函数
        function urlEncode(str) {
          return encodeURIComponent(String(str));
        }
        function urlDecode(str) {
          return decodeURIComponent(String(str));
        }

        // 全局函数别名
        var base64Encode = java.base64Encode;
        var base64Decode = java.base64Decode;
      ''';

      // 使用 globalScope: true 确保变量在全局作用域声明
      await _jsEngine.evaluateWithContext(javaSetupCode, globalScope: true);

      // 注入上下文变量（使用 globalScope: true 确保在全局作用域声明）
      await _injectJsContextVariables(context, jsCode);

      // 如果有 BookSource，使用 BookSourceAjaxFetcher（自适应策略）
      final AjaxPreRequestEngine engine;
      final requestTimeout =
          requestContext?.timeout ?? const Duration(seconds: 30);
      if (bookSource != null) {
        engine = AjaxPreRequestEngine.withFetcher(
          maxIterations: 3,
          timeout: requestTimeout,
          fetcher: BookSourceAjaxFetcher(
            bookSource: bookSource!,
            timeout: requestTimeout,
            maxConcurrent: 5,
            cancelToken: requestContext?.cancelToken,
          ),
        );
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '使用 BookSourceAjaxFetcher（自适应策略）',
        );
      } else {
        engine = AjaxPreRequestEngine(
          httpClient: _httpClient,
          maxIterations: 3,
          timeout: requestTimeout,
          maxConcurrent: 5,
        );
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '使用 SimpleAjaxFetcher（无自适应）',
        );
      }

      final result = await engine.executeWithPreRequest(
        jsCode: jsCode,
        jsEngine: _jsEngine,
        variableStorage: _variableStorage,
        context: context,
        cancelToken: requestContext?.cancelToken,
      );

      // 同步变量存储回 Dart（预请求引擎已经更新了 _variableStorage）
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        'Java变量存储已同步: ${_variableStorage.length} entries',
      );

      // 处理返回值类型
      if (result.isEmpty) {
        return await _resolveJsReturnValue(currentResult: currentResult);
      }

      // 尝试解析为数字
      final numValue = num.tryParse(result);
      if (numValue != null && numValue is double && numValue % 1.0 == 0.0) {
        return numValue.toInt().toString();
      }

      final resultStr = result.trim();
      if (_containsScriptMarker(resultStr) &&
          _containsScriptMarker(currentResult)) {
        return await _resolveJsReturnValue(
          currentResult: currentResult,
          fallbackResult: resultStr,
        );
      }
      return resultStr;
    } catch (e) {
      throw StateError('预请求JavaScript执行失败: $e');
    }
  }

  Future<String> _resolveJsReturnValue({
    required String currentResult,
    String? fallbackResult,
  }) async {
    try {
      final resolved = await _jsEngine.evaluateWithContext('''
(() => {
  if (typeof result !== "undefined" && result !== null && String(result).trim() !== "") {
    return String(result);
  }
  if (typeof ur !== "undefined" && ur !== null && String(ur).trim() !== "") {
    return String(ur);
  }
  if (typeof url !== "undefined" && url !== null && String(url).trim() !== "") {
    return String(url);
  }
  return null;
})()
''');

      final resolvedStr = resolved?.toString().trim() ?? '';
      if (resolvedStr.isNotEmpty &&
          resolvedStr != 'null' &&
          resolvedStr != 'undefined') {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.analyzeUrl,
          'JS 返回值兜底成功: ${DiagnosticLogger.truncate(resolvedStr)}',
        );
        return resolvedStr;
      }
    } catch (e) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        'JS 返回值兜底读取失败: $e',
      );
    }

    if (fallbackResult != null &&
        fallbackResult.isNotEmpty &&
        !_containsScriptMarker(fallbackResult)) {
      return fallbackResult;
    }

    return currentResult;
  }

  /// 替换变量占位符（异步）
  /// 支持: @get:{key}, {{key}}, {{page}}, {{js ...}}
  ///
  /// 实现对齐 Legado 原版 RuleAnalyzer.innerRule 的顺序遍历替换逻辑：
  /// 1. 顺序查找每个 {{...}}
  /// 2. 对每个找到的占位符执行替换
  /// 3. 从替换后的位置继续查找下一个占位符
  /// 这样可以避免使用 replaceAll 导致的重复替换问题
  Future<String> _replaceVariables(
    String url, {
    bool jsonOptions = false,
  }) async {
    String result = url;
    String literal(String value) {
      if (!jsonOptions) return value;
      final encoded = jsonEncode(value);
      return encoded
          .substring(1, encoded.length - 1)
          .replaceAll('{', r'\u007b');
    }

    // 0. 处理 @get:{key} 格式的变量引用（从 RuleAnalyzer 获取存储的变量）
    // 例如：@get:{id}, @get:{bid} 等
    final getPattern = RegExp(r'@get:\{([^}]+)\}', caseSensitive: false);
    result = result.replaceAllMapped(getPattern, (match) {
      final key = match.group(1)!;
      // 优先从 RuleAnalyzer 获取变量
      String? value;
      if (ruleAnalyzer != null) {
        value = ruleAnalyzer!.getVariable(key);
      }
      // 如果 RuleAnalyzer 没有，尝试从本地 variables 获取
      value ??= variables[key]?.toString();
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '变量替换: @get:$key',
        level: LogLevel.debug,
        details: _buildDiagnostic(
          phase: 'template_var',
          elapsedMs: 0,
          fingerprintSource: key,
          snippet: '$key=${value ?? '(null)'}',
        ),
      );
      return literal(value ?? '');
    });

    // 0.5. 快速处理常见的 Cookie 清理片段，避免被当作原文编码进 URL
    //    例如：{{cookie.removeCookie(source.getKey())}}
    //    同时吞掉紧随其后的可选逗号（当后面还有其他JS表达式时）
    final removeCookiePattern = RegExp(
      r'\{\{\s*cookie\.removeCookie\s*\(\s*source\.getKey\s*\(\s*\)\s*\)\s*\}\}[ \t]*,?[ \t]*(?:\r?\n)?',
    );
    result = result.replaceAll(removeCookiePattern, '');

    // 1. 处理变量 {{...}}（包含 {{js ...}} 内嵌 JavaScript）
    // 使用顺序遍历方式，对齐 Legado 原版 RuleAnalyzer.innerRule 的行为
    // 避免 replaceAll 导致的重复替换问题
    result = await _innerRuleReplace(result, '{{', '}}', (content) async {
      var trimmedContent = content.trim();

      // 检查是否以 "js " 开头，如果是则是JavaScript代码
      final isJsCode = trimmedContent.startsWith('js ');
      if (isJsCode) {
        trimmedContent = trimmedContent.substring(3).trim();
      }

      // 如果不是JS代码且是变量名（简单标识符），直接替换
      if (!isJsCode && _wordOnlyPattern.hasMatch(trimmedContent)) {
        final value = variables[trimmedContent];
        if (value != null) {
          return literal(value.toString());
        }
        // 变量不存在时返回空字符串
        return '';
      }

      if (isJsCode || !_wordOnlyPattern.hasMatch(trimmedContent)) {
        final sw = Stopwatch()..start();
        try {
          final evalResult = await _evalJS(trimmedContent, result);
          sw.stop();
          if (evalResult.isEmpty) {
            DiagnosticLogger.log(
              DiagnosticLogger.analyzeUrl,
              '模板JS执行返回空字符串',
              level: LogLevel.debug,
              details: _buildDiagnostic(
                phase: 'template_js',
                elapsedMs: sw.elapsedMilliseconds,
                fingerprintSource: trimmedContent,
                ruleLength: trimmedContent.length,
                snippet: trimmedContent,
              ),
            );
          }
          return literal(evalResult);
        } catch (e) {
          return '';
        }
      }

      return '';
    });

    if (jsonOptions) return result;

    // 2. 处理分页占位符 <...>
    // 格式: <,_1> 表示第1页用空字符串，第2+页用"_1"
    // 格式: <_1,_2,_3> 表示第1页用"_1"，第2页用"_2"，第3+页用"_3"
    final pagePattern = RegExp(r'<(.*?)>');
    final pageValue = variables['page'];
    if (pageValue != null && pageValue is int) {
      result = result.replaceAllMapped(pagePattern, (match) {
        final content = match.group(1) ?? '';
        final parts = content.split(',');

        if (parts.isEmpty) return '';

        // 根据页码选择对应的值
        if (pageValue <= parts.length) {
          return parts[pageValue - 1].trim();
        } else {
          return parts.last.trim();
        }
      });
    }

    // 3. 清理重复斜杠（保留协议分隔符）
    result = _collapsePathSlashes(result);

    // 4. 安全检查：确保 URL 不包含未解析的 Promise 对象
    // 这可能发生在 JS 模板返回了 Promise 但未被正确处理时
    if (result.contains('[object Promise]')) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.analyzeUrl,
        '⚠️ URL 包含未解析的 Promise 对象，已移除: $result',
      );
      result = result.replaceAll('[object Promise]', '');
    }

    // URL/选项本身不应包含首尾空白字符（尤其是多行规则替换后易遗留换行）
    return result.trim();
  }

  /// 顺序遍历替换内嵌规则（对齐 Legado 原版 RuleAnalyzer.innerRule）
  ///
  /// 参数:
  /// - [input]: 输入字符串
  /// - [startStr]: 起始标记，如 "{{"
  /// - [endStr]: 结束标记，如 "}}"
  /// - [fr]: 处理函数，接收内嵌内容，返回替换后的字符串
  ///
  /// 返回:
  /// - 替换后的字符串
  Future<String> _innerRuleReplace(
    String input,
    String startStr,
    String endStr,
    Future<String> Function(String) fr,
  ) async {
    final sb = StringBuffer();
    int startX = 0; // 上次规则起点
    int pos = 0; // 当前位置

    while (true) {
      // 查找起始标记
      final startIdx = input.indexOf(startStr, pos);
      if (startIdx == -1) {
        // 没有更多的起始标记，添加剩余内容
        sb.write(input.substring(startX));
        break;
      }

      // 跳过起始标记
      pos = startIdx + startStr.length;

      // 查找结束标记
      final endIdx = input.indexOf(endStr, pos);
      if (endIdx == -1) {
        // 没有找到结束标记，添加剩余内容
        sb.write(input.substring(startX));
        break;
      }

      // 提取内嵌内容
      final content = input.substring(pos, endIdx);

      // 调用处理函数
      final replacement = await fr(content);

      // 添加起始标记之前的内容 + 替换后的内容
      sb.write(input.substring(startX, startIdx));
      sb.write(replacement);

      // 更新位置
      pos = endIdx + endStr.length;
      startX = pos;
    }

    return sb.toString();
  }

  /// 折叠路径中的重复斜杠，确保不影响协议分隔符（例如 https://）和协议相对路径（//开头）
  String _collapsePathSlashes(String input) {
    // 使用占位符保护协议部分
    const httpPrefix = 'http://';
    const httpsPrefix = 'https://';
    const httpToken = '__HTTP__SLASH__';
    const httpsToken = '__HTTPS__SLASH__';
    // 保护协议相对路径（以 // 开头但不是 http:// 或 https://）
    const protocolRelativeToken = '__PROTOCOL_RELATIVE__';

    var tmp = input;
    tmp = tmp.replaceAll(httpsPrefix, httpsToken);
    tmp = tmp.replaceAll(httpPrefix, httpToken);

    // 保护协议相对路径：以 // 开头的 URL（例如 //www.example.com/path）
    // 只处理字符串开头的 //
    if (tmp.startsWith('//')) {
      tmp = protocolRelativeToken + tmp.substring(2);
    }

    // 折叠剩余位置的重复斜杠
    tmp = tmp.replaceAll(_multipleSlashesPattern, '/');

    // 还原协议相对路径
    if (tmp.startsWith(protocolRelativeToken)) {
      tmp = '//${tmp.substring(protocolRelativeToken.length)}';
    }

    // 还原协议分隔符
    tmp = tmp.replaceAll(httpsToken, httpsPrefix);
    tmp = tmp.replaceAll(httpToken, httpPrefix);

    return tmp;
  }

  /// 分离URL和选项
  /// URL格式: url 或 url,{options}
  (String, String?) _splitUrlAndOptions(String url) {
    // 尝试URL解码以便更好地检测JSON选项
    String decodedUrl = url;
    try {
      if (url.contains('%')) {
        decodedUrl = Uri.decodeComponent(url);
      }
    } catch (e) {
      // 如果解码失败，使用原始URL
      decodedUrl = url;
    }

    final (urlPart, options) = splitRawRequestOptions(decodedUrl);
    return (options == null ? url.trim() : urlPart, options);
  }

  /// Splits an unencoded `,{...}` suffix without decoding the URL or options.
  static (String, String?) splitRawRequestOptions(String raw) {
    final match = _optionsPattern.firstMatch(raw);
    final options = match?.group(1);
    if (match == null || options == null || !_hasBalancedBraces(options)) {
      return (raw.trim(), null);
    }
    return (raw.substring(0, match.start).trim(), options);
  }

  /// 检查候选选项字符串中的大括号是否平衡
  static bool _hasBalancedBraces(String input) {
    int depth = 0;
    String? quote;
    for (int i = 0; i < input.length; i++) {
      final char = input[i];
      if (quote != null) {
        if (char == r'\') {
          i++;
        } else if (char == quote) {
          quote = null;
        }
      } else if (char == '"' || char == "'") {
        quote = char;
      } else if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth < 0) return false;
      }
    }
    return depth == 0 && quote == null;
  }

  /// 解析选项JSON（双层容错策略）
  Future<void> _parseOptions(String optionsJson) async {
    Map<String, dynamic>? options;
    bool usedFallback = false;
    final sw = Stopwatch()..start();

    // 预检查：排除明显不是 JSON 的内容
    final trimmed = optionsJson.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('@js:') ||
        trimmed.startsWith('<js>') ||
        trimmed.startsWith('@css:') ||
        trimmed.startsWith('@xpath:') ||
        trimmed.startsWith('@json:') ||
        trimmed.startsWith('//') ||
        trimmed.startsWith('/*')) {
      sw.stop();
      return;
    }

    try {
      // 尝试URL解码（如果需要）
      String decodedJson = optionsJson;
      if (!hasSeparateRequestOptions && optionsJson.contains('%')) {
        try {
          decodedJson = Uri.decodeComponent(optionsJson);
        } catch (e) {
          decodedJson = optionsJson;
        }
      }

      // 第一层：严格JSON解析
      try {
        options = jsonDecode(decodedJson) as Map<String, dynamic>;
      } catch (e) {
        // 第二层：容错JSON解析
        try {
          final fixed = _fixCommonJsonIssues(decodedJson);
          options = jsonDecode(fixed) as Map<String, dynamic>;
          usedFallback = true;
          sw.stop();
          DiagnosticLogger.log(
            DiagnosticLogger.analyzeUrl,
            'Options JSON parsed via fallback repair',
            level: LogLevel.debug,
            details: _buildDiagnostic(
              phase: 'options_json',
              attempt: 'fallback',
              fallback: 'success',
              elapsedMs: sw.elapsedMilliseconds,
              fingerprintSource: optionsJson,
              ruleLength: optionsJson.length,
              snippet: optionsJson,
            ),
          );
        } catch (e2) {
          sw.stop();
          DiagnosticLogger.logError(
            DiagnosticLogger.analyzeUrl,
            'Options JSON parsing failed after fallback',
            details: _buildDiagnostic(
              phase: 'options_json',
              attempt: 'fallback',
              fallback: 'failure',
              elapsedMs: sw.elapsedMilliseconds,
              fingerprintSource: optionsJson,
              ruleLength: optionsJson.length,
              snippet: optionsJson,
            ),
            includeErrorDetails: false,
          );
          throw BookSourceConfigException(
            message: 'Options JSON parsing failed: unrecoverable format',
            fieldName: 'options',
            cause: e2,
          );
        }
      }

      // 提取各个选项
      if (options.containsKey('method')) {
        method = options['method'].toString().toUpperCase();
      }
      if (options.containsKey('body')) {
        body = options['body'].toString();
      }
      if (options.containsKey('charset')) {
        charset = options['charset'].toString();
      }
      if (options.containsKey('headers')) {
        final headersData = options['headers'];
        if (headersData is String) {
          try {
            final parsed = jsonDecode(headersData);
            if (parsed is Map) {
              headers = Map<String, String>.from(
                parsed.map((k, v) => MapEntry(k.toString(), v.toString())),
              );
            }
          } catch (e) {
            DiagnosticLogger.logError(
              DiagnosticLogger.analyzeUrl,
              'Malformed headers JSON in options',
              details: _buildDiagnostic(
                phase: 'headers_json',
                fingerprintSource: headersData,
                elapsedMs: sw.elapsedMilliseconds,
              ),
              includeErrorDetails: false,
            );
            throw BookSourceConfigException(
              message: 'Malformed headers: ${e.toString()}',
              fieldName: 'headers',
              cause: e,
            );
          }
        } else if (headersData is Map) {
          headers = Map<String, String>.from(
            headersData.map((k, v) => MapEntry(k.toString(), v.toString())),
          );
        }
      }
      if (options.containsKey('webView')) {
        webView = options['webView'] == true || options['webView'] == 'true';
      }
      if (options.containsKey('retry')) {
        retry = int.tryParse(options['retry'].toString()) ?? 0;
      }
      if (options.containsKey('type')) {
        _rawType = options['type'].toString();
        type = _rawType!.toLowerCase();
      }
      if (options.containsKey('webJs')) {
        webJs = options['webJs'].toString();
      }
      if (options.containsKey('serverID')) {
        serverID = int.tryParse(options['serverID'].toString());
      }
      if (options.containsKey('webViewDelayTime')) {
        webViewDelayTime =
            int.tryParse(options['webViewDelayTime'].toString()) ?? 0;
      }

      // js选项：执行后可以修改最终URL
      if (options.containsKey('js')) {
        final jsCode = options['js'].toString();
        try {
          final newUrl = await _evalJS(jsCode, processedUrl);
          final sanitizedNewUrl = _sanitizeUrlCandidate(newUrl);
          if (sanitizedNewUrl.isNotEmpty && sanitizedNewUrl != processedUrl) {
            processedUrl = sanitizedNewUrl;
          }
        } catch (e) {
          DiagnosticLogger.logError(
            DiagnosticLogger.analyzeUrl,
            'Option JS execution failed',
            details: _buildDiagnostic(
              phase: 'options_js',
              fingerprintSource: jsCode,
              ruleLength: jsCode.length,
              snippet: jsCode,
              elapsedMs: sw.elapsedMilliseconds,
            ),
            includeErrorDetails: false,
          );
          throw BookSourceConfigException(
            message: 'Option JS execution failed: ${e.toString()}',
            fieldName: 'js',
            cause: e,
          );
        }
      }

      if (!usedFallback) {
        sw.stop();
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          'Options JSON parsed successfully',
          level: LogLevel.debug,
          details: _buildDiagnostic(
            phase: 'options_json',
            attempt: 'strict',
            elapsedMs: sw.elapsedMilliseconds,
            fingerprintSource: optionsJson,
            ruleLength: optionsJson.length,
            snippet: optionsJson,
          ),
        );
      }
    } catch (e) {
      sw.stop();
      if (e is BookSourceConfigException) {
        rethrow;
      }
      DiagnosticLogger.logError(
        DiagnosticLogger.analyzeUrl,
        'Options parsing threw unexpected error',
        error: e,
        details: _buildDiagnostic(
          phase: 'options_json',
          elapsedMs: sw.elapsedMilliseconds,
          fingerprintSource: optionsJson,
          ruleLength: optionsJson.length,
          snippet: optionsJson,
        ),
        includeErrorDetails: true,
      );
    }
  }

  /// 修复常见的JSON格式问题
  String _fixCommonJsonIssues(String json) {
    String fixed = json.trim();

    // 1. 移除可能存在的BOM标记
    if (fixed.startsWith('\uFEFF')) {
      fixed = fixed.substring(1);
      DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, ' 移除BOM标记');
    }

    // 2. 修复单引号为双引号（JSON标准要求双引号）
    // 使用更智能的替换策略：处理键名和字符串值的单引号
    if (fixed.contains("'") && fixed.startsWith('{')) {
      // 智能替换：将单引号包围的键名和值替换为双引号
      // 模式：'key' 或 'value' （在 JSON 结构中）
      // 需要小心处理字符串值内部可能包含的引号
      fixed = _convertSingleQuotesToDouble(fixed);
      DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, ' 修复单引号为双引号');
    }

    // 3. 移除末尾多余的逗号（JSON不允许）
    fixed = fixed.replaceAllMapped(_trailingCommaInObjectPattern, (match) {
      DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, ' 移除对象末尾多余逗号');
      return '}';
    });
    fixed = fixed.replaceAllMapped(_trailingCommaInArrayPattern, (match) {
      DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, ' 移除数组末尾多余逗号');
      return ']';
    });

    // 4. 修复缺失引号的键名（JavaScript对象风格 -> JSON）
    // 例如：{method:"POST"} -> {"method":"POST"}
    // 关键修复：即使值有双引号，也要为未加引号的键名添加引号
    // 正则说明：匹配 {或, 后面跟着未被引号包围的标识符，然后是冒号
    fixed = fixed.replaceAllMapped(
      // 匹配：{key: 或 ,key: 的形式（键名没有引号）
      // 负向后瞻(?<!") 确保键名前面不是引号
      // 负向前瞻(?!") 确保冒号后面不已经匹配过（但这不是重点）
      RegExp(r'([{,]\s*)(?<!")([a-zA-Z_][a-zA-Z0-9_]*)\s*:'),
      (match) {
        final prefix = match.group(1) ?? '';
        final key = match.group(2) ?? '';
        // 检查键名前是否已有引号（避免重复添加）
        if (prefix.endsWith('"')) {
          return match.group(0) ?? '';
        }
        DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, ' 为键名添加引号: $key');
        return '$prefix"$key":';
      },
    );

    return fixed;
  }

  /// 智能将单引号转换为双引号
  /// 处理 JSON 中使用单引号的情况，如 {'key': 'value'}
  String _convertSingleQuotesToDouble(String json) {
    final buffer = StringBuffer();
    bool inString = false;
    String? stringDelimiter; // 当前字符串使用的引号类型

    for (int i = 0; i < json.length; i++) {
      final char = json[i];
      final prevChar = i > 0 ? json[i - 1] : '';

      if (!inString) {
        if (char == "'" || char == '"') {
          // 进入字符串
          inString = true;
          stringDelimiter = char;
          // 统一输出双引号
          buffer.write('"');
        } else {
          buffer.write(char);
        }
      } else {
        // 在字符串内部
        if (char == stringDelimiter && prevChar != '\\') {
          // 字符串结束
          inString = false;
          stringDelimiter = null;
          // 统一输出双引号
          buffer.write('"');
        } else if (char == '"' && stringDelimiter == "'") {
          // 单引号字符串内的双引号需要转义
          buffer.write('\\"');
        } else {
          buffer.write(char);
        }
      }
    }

    return buffer.toString();
  }

  /// 解析相对URL为绝对URL
  String _resolveUrl(String url) {
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      ' _resolveUrl输入: ${_redactedDiagnosticSnippet(url)}',
    );

    // 已经是绝对URL
    if (url.startsWith('http://') || url.startsWith('https://')) {
      final fixed = _fixConcatenatedAbsoluteUrl(url);
      if (fixed != url) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          ' _resolveUrl: 修复异常拼接URL，结果: ${_redactedDiagnosticSnippet(fixed)}',
        );
        return fixed;
      }
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 已是绝对URL',
      );
      return url;
    }

    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(url)) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 已是非 HTTP 绝对 URL',
      );
      return url;
    }

    // 协议相对路径（以 // 开头，例如 //www.example.com/path）
    // 需要从 baseUrl 继承协议
    if (url.startsWith('//')) {
      final sanitized = _sanitizeBaseUrl(baseUrl);
      final base = Uri.tryParse(sanitized);
      final scheme = base?.scheme ?? 'https';
      final result = '$scheme:$url';
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 协议相对路径，结果: ${_redactedDiagnosticSnippet(result)}',
      );
      return result;
    }

    // 空URL
    if (url.isEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: URL为空，使用baseUrl',
      );
      return baseUrl;
    }

    // Resolve only the path through Uri. Dart's Uri serializer encodes a raw
    // query as UTF-8, which would lose the source-declared charset before the
    // query can be encoded below.
    try {
      final sanitized = _sanitizeBaseUrl(baseUrl);
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 清洗后的baseUrl: ${_redactedDiagnosticSnippet(sanitized)}',
      );

      final base = Uri.parse(sanitized);
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 解析baseUrl成功',
      );

      final fragmentIndex = url.indexOf('#');
      final fragment = fragmentIndex < 0 ? '' : url.substring(fragmentIndex);
      final withoutFragment = fragmentIndex < 0
          ? url
          : url.substring(0, fragmentIndex);
      final queryIndex = withoutFragment.indexOf('?');
      final query = queryIndex < 0 ? '' : withoutFragment.substring(queryIndex);
      final path = queryIndex < 0
          ? withoutFragment
          : withoutFragment.substring(0, queryIndex);

      // 处理从根路径开始的URL（以/开头，但不是//开头）
      if (path.startsWith('/')) {
        final origin =
            '${base.scheme}://${base.host}${base.hasPort ? ':${base.port}' : ''}';
        final result = '$origin$path$query$fragment';
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          ' _resolveUrl: 根路径URL，结果: ${_redactedDiagnosticSnippet(result)}',
        );
        return result;
      }

      // 处理相对路径
      var resolutionBase = base;
      if (path.isEmpty && query.isNotEmpty) {
        var basePathUrl = sanitized;
        final baseFragmentIndex = basePathUrl.indexOf('#');
        if (baseFragmentIndex >= 0) {
          basePathUrl = basePathUrl.substring(0, baseFragmentIndex);
        }
        final baseQueryIndex = basePathUrl.indexOf('?');
        if (baseQueryIndex >= 0) {
          basePathUrl = basePathUrl.substring(0, baseQueryIndex);
        }
        resolutionBase = Uri.parse(basePathUrl);
      }
      final resolved = resolutionBase.resolve(path);
      final result = '${resolved.toString()}$query$fragment';
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 相对路径解析，结果: ${_redactedDiagnosticSnippet(result)}',
      );
      return result;
    } catch (e) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 解析失败: $e',
      );
      // 如果无法解析，尝试简单拼接
      final sanitized = _sanitizeBaseUrl(baseUrl);
      final result = sanitized.endsWith('/')
          ? sanitized + url
          : '$sanitized/$url';
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        ' _resolveUrl: 使用简单拼接，结果: ${_redactedDiagnosticSnippet(result)}',
      );
      return result;
    }
  }

  /// Returns a canonical HTTP URL representation.
  ///
  /// Non-HTTP(S) strings are returned unchanged. HTTP(S) URLs are normalized
  /// through [Uri.parse]→[Uri.toString], which encodes non-ASCII characters
  /// while preserving existing percent escapes, query separators, and fragments.
  /// If parsing fails, the original string is returned so existing downstream
  /// validation still owns malformed-URL errors.
  String _canonicalizeResolvedUrl(String url) {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return url;
    }
    try {
      // Dart's Uri treats JavaScript escape sequences (%uXXXX) as malformed
      // percent escapes and rewrites them to %25uXXXX. Backslash is also a
      // valid Legado query character, so protect both only in the query while
      // canonicalizing the URL path and fragment normally.
      final escapedSequences = <String>[];
      final queryIndex = url.indexOf('?');
      final fragmentIndex = url.indexOf('#');
      final hasQuery =
          queryIndex >= 0 && (fragmentIndex < 0 || queryIndex < fragmentIndex);
      final queryPrefix = hasQuery ? url.substring(0, queryIndex + 1) : '';
      final query = hasQuery
          ? url.substring(
              queryIndex + 1,
              fragmentIndex < 0 ? url.length : fragmentIndex,
            )
          : '';
      final querySuffix = hasQuery && fragmentIndex >= 0
          ? url.substring(fragmentIndex)
          : '';
      final protectedQuery = query.replaceAllMapped(
        RegExp(r'%u[0-9a-fA-F]{4}|\\', caseSensitive: false),
        (match) {
          final token = 'LEGADOESCAPE${escapedSequences.length}TOKEN';
          escapedSequences.add(match.group(0)!);
          return token;
        },
      );
      final protectedUrl = hasQuery
          ? '$queryPrefix$protectedQuery$querySuffix'
          : url;
      var canonicalUrl = Uri.parse(protectedUrl).toString();
      for (var index = 0; index < escapedSequences.length; index++) {
        canonicalUrl = canonicalUrl.replaceAll(
          'LEGADOESCAPE${index}TOKEN',
          escapedSequences[index],
        );
      }
      return canonicalUrl;
    } catch (_) {
      return url;
    }
  }

  /// 修复异常拼接的绝对 URL
  ///
  /// 某些书源规则会把一个绝对 URL 直接拼到另一个绝对 URL 后面，形成类似：
  /// `https://www.example.comhttp://m.example.net/path`
  ///
  /// 这种字符串在 Dart/HTTP 客户端解析时会导致 host 变成 `www.example.comhttp`，
  /// 从而出现 “Failed host lookup” 等错误。
  ///
  /// 修复策略（保守）：
  /// - 仅当检测到第二个 `http(s)` scheme 出现在 host 段内（第一个 `/` 之前）才修复
  /// - 取第一个 URL 的 origin 作为基底，拼接第二个 URL 的 path/query/fragment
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

    // 第二个 scheme 不在 host 段内：不处理，避免误伤 query/path 中的 "http://..."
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

  /// 清洗异常的 baseUrl：
  /// - 仅取第一行以 http(s) 开头的地址
  /// - 去除包含的 @js: 片段
  /// - 移除URL fragment (#及其后面的内容)
  String _sanitizeBaseUrl(String input) {
    var text = input.trim();
    // 去除 @js: 片段
    final jsIndex = text.indexOf('@js:');
    if (jsIndex >= 0) {
      text = text.substring(0, jsIndex).trim();
    }
    // 按行切分，取首个以 http 开头的项
    final lines = text.split(RegExp(r'[\r\n]+'));
    for (final line in lines) {
      final l = line.trim();
      if (l.startsWith('http://') || l.startsWith('https://')) {
        // 移除fragment部分 (#号及后面的内容)
        final fragmentIndex = l.indexOf('#');
        if (fragmentIndex >= 0) {
          return l.substring(0, fragmentIndex);
        }
        return l;
      }
    }
    return lines.isNotEmpty ? lines.first.trim() : text;
  }

  /// 清洗 URL 候选值，修复“URL+脚本片段混入”问题
  ///
  /// 常见异常示例：
  /// - `https://example.com/path\n@js:...`
  /// - `https://example.com/path eval(java.importScript(...))`
  /// - `https://example.com/path <js>...</js>`
  String _sanitizeUrlCandidate(String input) {
    var text = input.trim();
    if (text.isEmpty) return text;
    final original = text;

    // 1. 多行内容：优先取第一条看起来像 URL/路径 的记录
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.length > 1) {
      final candidate = lines.firstWhere(
        (line) =>
            line.startsWith('http://') ||
            line.startsWith('https://') ||
            line.startsWith('//') ||
            line.startsWith('/'),
        orElse: () => lines.first,
      );
      text = candidate;
    } else if (lines.length == 1) {
      text = lines.first;
    }

    // 2. 截断脚本标记之后的噪声
    final lower = text.toLowerCase();
    final markers = <String>[
      '@js:',
      '<js>',
      'eval(',
      'java.importscript',
      'javascript:',
    ];
    var cutIndex = text.length;
    for (final marker in markers) {
      final idx = lower.indexOf(marker);
      if (idx >= 0 && idx < cutIndex) {
        cutIndex = idx;
      }
    }
    final hadScriptMarker = cutIndex < text.length;
    if (hadScriptMarker) {
      text = text.substring(0, cutIndex).trim();
    }

    // 3. 绝对 URL 中若含空白，保留第一个 token
    if ((text.startsWith('http://') ||
            text.startsWith('https://') ||
            text.startsWith('//')) &&
        RegExp(r'\s').hasMatch(text)) {
      text = text.split(RegExp(r'\s+')).first.trim();
    }

    // 4. 去除包裹引号
    if ((text.startsWith('"') && text.endsWith('"')) ||
        (text.startsWith("'") && text.endsWith("'"))) {
      text = text.substring(1, text.length - 1).trim();
    }

    // Emit diagnostic when sanitization changed the URL
    if (original != text) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        'URL candidate sanitized: script marker=$hadScriptMarker, '
        'multiLine=${lines.length > 1}',
        level: LogLevel.debug,
        details: _buildDiagnostic(
          phase: 'url_js',
          elapsedMs: 0,
          fingerprintSource: original,
          ruleLength: original.length,
          snippet: original,
        ),
      );
    }

    return text;
  }

  bool _containsScriptMarker(String input) {
    final lower = input.toLowerCase();
    return lower.contains('@js:') ||
        lower.contains('@js(') ||
        lower.contains('<js>') ||
        lower.contains('</js>');
  }

  /// 获取处理后的URL
  String getUrl() => processedUrl;

  /// 获取请求方法
  String getMethod() => method;

  /// 检查变量存储是否已更新
  ///
  /// 用于判断是否需要持久化到 BookSource
  bool isVariableStoreUpdated() => _variableStoreUpdated;

  /// 获取更新后的变量存储（JSON 格式）
  ///
  /// 返回：
  /// - String?: JSON 字符串，可直接保存到 BookSource.variableStore
  String? getUpdatedVariableStore() {
    if (!_variableStoreUpdated || _variableStorage.isEmpty) {
      return null;
    }

    try {
      return jsonEncode(_variableStorage);
    } catch (e) {
      DiagnosticLogger.logError(
        DiagnosticLogger.analyzeUrl,
        '序列化 variableStorage 失败',
        error: e,
      );
      return null;
    }
  }

  /// 获取请求体（变量替换后的原始数据）
  ///
  /// 注意: 此方法返回原始 body，不包含 URL 编码
  /// 如需获取编码后的表单数据，请使用 getEncodedForm()
  String? getBody() => body;

  /// 获取最终要发送的请求体
  /// 对于 POST 请求，优先返回编码后的表单数据 (encodedForm)
  /// 如果 encodedForm 为空，则返回原始 body
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:447-454
  String? getRequestBody() {
    // POST 请求优先使用编码后的表单数据
    if (method == 'POST' && encodedForm != null && encodedForm!.isNotEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        'getRequestBody: 返回 encodedForm (${encodedForm!.length}字符)',
      );
      return encodedForm;
    }
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      'getRequestBody: 返回 body (${body?.length ?? 0}字符)',
    );
    return body;
  }

  /// 获取字符集
  String? getCharset() => charset;

  /// 获取 URL option 中声明的原始 type 值。
  String? getType() => _rawType;

  /// Android 语义：任意非空 type option 都要求以原始响应字节物化。
  bool hasResponseType() => _rawType?.trim().isNotEmpty == true;

  /// 获取额外的请求头
  Map<String, String>? getHeaders() {
    final result = <String, String>{};

    if (headers != null) {
      result.addAll(headers!);
    }

    // 根据 type 参数自动设置 Content-Type（如果未手动设置）
    if (type != null && !result.containsKey('Content-Type')) {
      if (type == 'json') {
        result['Content-Type'] = 'application/json';
      } else if (type == 'form') {
        result['Content-Type'] = 'application/x-www-form-urlencoded';
      } else if (type == 'xml') {
        result['Content-Type'] = 'application/xml';
      }

      if (result.containsKey('Content-Type')) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '根据 type="$type" 自动设置 Content-Type: ${result['Content-Type']}',
        );
      }
    }

    return result.isNotEmpty ? result : null;
  }

  /// 是否使用WebView
  bool useWebView() => webView;

  /// 获取重试次数
  int getRetry() => retry;

  /// 获取WebView延迟时间(毫秒)
  int getWebViewDelayTime() => webViewDelayTime;

  /// 获取WebView执行的JavaScript代码
  String? getWebJs() => webJs;

  /// 获取服务器ID（用于 WebDAV 远程书籍）
  int? getServerID() => serverID;

  /// 处理 URL 中的正则替换标记 (##pattern##replacement##)
  ///
  /// 格式：
  /// - URL##pattern##replacement## : 在 URL 中用 pattern 匹配并替换为 replacement
  /// - URL##pattern## : 删除匹配的 pattern（replacement 为空）
  ///
  /// 示例：
  /// - https://example.com/page##$## → https://example.com/page (删除$字符)
  /// - https://example.com/##test##demo## → https://example.com/demo (替换test为demo)
  String _processRegexReplace(String url) {
    if (!url.contains('##')) {
      return url;
    }

    try {
      // 查找第一个 ## 标记的位置
      final firstHashPos = url.indexOf('##');
      if (firstHashPos == -1) return url;

      // 分离 URL 主体和正则替换部分
      final urlBody = url.substring(0, firstHashPos);
      final regexPart = url.substring(firstHashPos + 2);

      // 解析正则替换部分: pattern##replacement## 或 pattern##
      String pattern;
      String replacement = '';

      final secondHashPos = regexPart.indexOf('##');
      if (secondHashPos == -1) {
        // 格式: ##pattern (到字符串末尾)
        pattern = regexPart;
      } else {
        // 格式: ##pattern##replacement## 或 ##pattern##
        pattern = regexPart.substring(0, secondHashPos);
        final afterSecondHash = regexPart.substring(secondHashPos + 2);

        // 查找第三个 ##（replacement 的结束标记）
        final thirdHashPos = afterSecondHash.indexOf('##');
        if (thirdHashPos == -1) {
          // 格式: ##pattern##replacement (到字符串末尾)
          replacement = afterSecondHash;
        } else {
          // 格式: ##pattern##replacement##
          replacement = afterSecondHash.substring(0, thirdHashPos);
        }
      }

      // 执行正则替换
      if (pattern.isEmpty) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '警告: 正则替换模式为空，保持 URL 不变',
        );
        return url;
      }

      final regex = RegExp(pattern);
      final result = urlBody.replaceAll(regex, replacement);

      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '正则替换: pattern="$pattern", replacement="$replacement" → 结果: ${DiagnosticLogger.truncate(result)}',
      );

      return result;
    } catch (e) {
      DiagnosticLogger.log(DiagnosticLogger.analyzeUrl, '正则替换失败: $e，保持原 URL');
      return url;
    }
  }

  /// 从代码中提取所有 cookie.getKey/getCookie 调用的 URL，并预先获取这些域名的 cookies
  ///
  /// 返回一个域名到 cookie 字符串的映射
  Future<Map<String, String>> _collectCookiesForDomains(String jsCode) async {
    final cookieMap = <String, String>{};

    final cookieRepository = _cookieRepository;
    if (cookieRepository == null) {
      return cookieMap;
    }

    // 匹配 cookie/java 的 getKey/getCookie 调用
    final pattern = RegExp(
      r'''(?:cookie|java)\.(getKey|getCookie)\s*\(\s*["']([^"']+)["']\s*(?:,|\))''',
      caseSensitive: false,
    );

    // 也检查 originalUrl 中的模板
    final textToSearch = '$jsCode $originalUrl';
    final matches = pattern.allMatches(textToSearch);

    final domains = <String>{};

    for (final match in matches) {
      final url = match.group(2);
      if (url != null && url.isNotEmpty) {
        try {
          final uri = Uri.parse(url.startsWith('http') ? url : 'https://$url');
          var host = uri.host.toLowerCase();
          host = host.replaceFirst(
            RegExp(r'^(www\.|m\.)', caseSensitive: false),
            '',
          );
          if (host.isNotEmpty) {
            domains.add(host);
          }
        } catch (e) {
          // silently skip unparseable URLs
        }
      }
    }

    // 获取每个域名的 cookies
    var totalCookieCount = 0;
    for (final domain in domains) {
      try {
        final cookies = await cookieRepository.getCookiesByDomain(domain);
        if (cookies.isNotEmpty) {
          final cookieStr = cookies.map((c) => c.cookie).join('; ');
          cookieMap[domain] = cookieStr;
          totalCookieCount += cookies.length;
        }
      } catch (e) {
        // silently skip individual domain failures
      }
    }

    if (cookieMap.isNotEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        'Cookie收集完成: ${cookieMap.length} 域名, $totalCookieCount 条记录',
        level: LogLevel.debug,
        details: _buildDiagnostic(
          phase: 'cookie_collect',
          elapsedMs: 0,
          fingerprintSource: domains.join(','),
          ruleLength: cookieMap.length,
        ),
      );
    }

    return cookieMap;
  }

  /// 预取必要的 cookies 并返回结构化结果
  ///
  /// 检测 URL 中是否需要特定的 cookie，如果不存在则返回"需要登录"信号。
  /// 返回 [CookiePrefetchResult]，指示是否需要登录、cookie 预取是否成功等。
  Future<CookiePrefetchResult> _prefetchRequiredCookies(String url) async {
    if (_cookieRepository == null) {
      return CookiePrefetchResult.success();
    }

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      'Cookie 预取检测开始',
      details: {'原始URL': _buildDiagnosticSnippet(originalUrl)},
    );

    // 扫描 URL 中的所有 cookie 模板格式
    // 支持多种格式：
    // 1. cookie/java.getCookie("domain", "key") / getKey("domain","key") - 函数调用格式（双参）
    // 2. cookie/java.getCookie("domain") / getKey("domain") - 函数调用格式（单参，表示需要整段 Cookie）
    // 2. cookie["key"] - 数组访问格式（域名从 bookSource.bookSourceUrl 推断）
    // 支持单引号和双引号
    final cookiePattern = RegExp(
      r'''(?:(?:cookie|java)\.(getKey|getCookie)\s*\(\s*["']([^"']+)["']\s*,\s*["']([^"']+)["']\s*\)|(?:cookie|java)\.(getKey|getCookie)\s*\(\s*["']([^"']+)["']\s*\)|cookie\[["']([^"']+)["']\])''',
      caseSensitive: false,
    );

    final matches = cookiePattern.allMatches(url).toList();

    if (matches.isEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        'Cookie 预取检测: 未检测到 cookie 依赖，返回 success',
      );
      return CookiePrefetchResult.success();
    }

    // 检测第一个匹配的 cookie（当前实现只处理第一个，未来可以扩展为多个）
    final firstMatch = matches.first;

    // 判断匹配的格式类型
    String targetUrl = '';
    String cookieKey = '';
    bool requiresSpecificCookieKey = true;

    // 1) 双参：cookie/java.getCookie("domain","key")
    if (firstMatch.group(1) != null) {
      targetUrl = firstMatch.group(2) ?? '';
      cookieKey = firstMatch.group(3) ?? '';
      requiresSpecificCookieKey = true;
    }
    // 2) 单参：cookie/java.getCookie("domain") —— 表示需要整段 Cookie
    else if (firstMatch.group(4) != null) {
      targetUrl = firstMatch.group(5) ?? '';
      cookieKey = 'Cookie';
      requiresSpecificCookieKey = false;
    }
    // 检查是否为数组访问格式：cookie["key"]
    else if (firstMatch.group(6) != null) {
      // 数组访问格式，从 bookSource.bookSourceUrl 推断域名
      cookieKey = firstMatch.group(6) ?? '';
      targetUrl = bookSource?.bookSourceUrl ?? baseUrl;
      requiresSpecificCookieKey = true;
    }

    if (targetUrl.isEmpty || (requiresSpecificCookieKey && cookieKey.isEmpty)) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        'Cookie 预取检测: 无法提取域名或 cookie 键名，返回 success',
      );
      return CookiePrefetchResult.success();
    }

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      'Cookie 预取检测: 检测到 cookie 要求',
      details: {
        'cookieType': requiresSpecificCookieKey ? 'specificKey' : 'fullCookie',
        'domainCount': 1,
      },
    );

    try {
      // 提取域名
      final uri = Uri.parse(
        targetUrl.startsWith('http') ? targetUrl : 'https://$targetUrl',
      );
      var domain = uri.host.toLowerCase();

      // 移除 www. 和 m. 前缀以获取主域名
      domain = domain.replaceFirst(
        RegExp(r'^(www\.|m\.)', caseSensitive: false),
        '',
      );

      if (domain.isEmpty) {
        return CookiePrefetchResult.failed(
          reason: '无法从 URL "$targetUrl" 中提取有效域名',
        );
      }

      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        'Cookie 预取检测: 规范化域名为 "$domain"',
      );

      // 查询数据库确认 cookie 是否存在
      final cookies = await _cookieRepository.getCookiesByDomain(domain);
      bool hasCookie = false;
      String? foundCookieString;

      if (cookies.isNotEmpty) {
        for (final cookie in cookies) {
          if (requiresSpecificCookieKey) {
            // 双参模式：检查 cookie 字符串中是否包含指定的键名
            if (cookie.cookie.contains('$cookieKey=')) {
              hasCookie = true;
              foundCookieString = cookie.cookie;
              DiagnosticLogger.log(
                DiagnosticLogger.analyzeUrl,
                'Cookie 预取检测: 在数据库中找到 cookie "$cookieKey"',
              );
              break;
            }
          } else {
            // 单参模式：只要求该域名存在任意非空 Cookie
            if (cookie.cookie.trim().isNotEmpty) {
              hasCookie = true;
              foundCookieString = cookie.cookie;
              DiagnosticLogger.log(
                DiagnosticLogger.analyzeUrl,
                'Cookie 预取检测: 在数据库中找到域名 "$domain" 的 Cookie（长度=${cookie.cookie.length}）',
              );
              break;
            }
          }
        }
      }

      if (hasCookie && foundCookieString != null) {
        // Cookie 存在，检查是否过期
        final isExpired = CookieUtils.isExpired(foundCookieString);

        if (isExpired) {
          // Cookie 已过期
          // 优先使用书源配置的 loginUrl，避免丢失“指定书源登录入口”
          final sourceLoginUrl = bookSource?.loginUrl?.trim();
          final loginUrl = (sourceLoginUrl != null && sourceLoginUrl.isNotEmpty)
              ? sourceLoginUrl
              : 'https://$domain/';
          final expiry = CookieUtils.parseExpiry(foundCookieString);
          final expiryDesc = CookieUtils.formatExpiry(expiry);

          DiagnosticLogger.logPhase(
            DiagnosticLogger.analyzeUrl,
            'Cookie 预取检测: Cookie 已过期，需要重新登录',
            details: {
              '域名': domain,
              'Cookie键名': cookieKey,
              '过期时间': expiryDesc,
              '推荐登录URL': loginUrl,
              '决策': 'needsLogin (expired)',
            },
          );

          return CookiePrefetchResult.needsLogin(
            domain: domain,
            cookieKey: cookieKey,
            loginUrl: loginUrl,
            reason: 'Cookie "$cookieKey" for $domain has expired ($expiryDesc)',
          );
        }

        // Cookie 存在且未过期
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          'Cookie 预取检测: Cookie 已存在且未过期，返回 success',
        );
        return CookiePrefetchResult.success();
      }

      // Cookie 不存在，返回需要登录的结果
      // 优先使用书源配置的 loginUrl，避免丢失“指定书源登录入口”
      final sourceLoginUrl = bookSource?.loginUrl?.trim();
      final loginUrl = (sourceLoginUrl != null && sourceLoginUrl.isNotEmpty)
          ? sourceLoginUrl
          : 'https://$domain/';

      DiagnosticLogger.logPhase(
        DiagnosticLogger.analyzeUrl,
        'Cookie 预取检测: Cookie 不存在，需要登录',
        details: {
          '域名': domain,
          'Cookie键名': cookieKey,
          '推荐登录URL': loginUrl,
          '决策': 'needsLogin',
        },
      );

      return CookiePrefetchResult.needsLogin(
        domain: domain,
        cookieKey: cookieKey,
        loginUrl: loginUrl,
        reason: 'Cookie "$cookieKey" is required for $domain',
      );
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        DiagnosticLogger.analyzeUrl,
        'Cookie 预取检测失败',
        error: e,
        stackTrace: stackTrace,
      );
      return CookiePrefetchResult.failed(
        reason: 'Cookie 预取检测异常: ${e.toString()}',
      );
    }
  }

  /// 解码 URL 中的 HTML 实体
  ///
  /// 从 HTML 属性（如 href）提取的 URL 可能包含 HTML 实体编码，
  /// 需要解码才能正确访问。
  ///
  /// 支持的实体:
  /// - &amp; -> &
  /// - &lt; -> <
  /// - &gt; -> >
  /// - &quot; -> "
  /// - &apos; -> '
  /// - &#数字; -> 对应字符
  /// - &#x十六进制; -> 对应字符
  static String decodeHtmlEntities(String text) {
    if (!text.contains('&')) {
      return text;
    }

    String result = text;

    // 命名实体 (必须先处理其他实体，最后处理 &amp;)
    result = result.replaceAll('&lt;', '<');
    result = result.replaceAll('&gt;', '>');
    result = result.replaceAll('&quot;', '"');
    result = result.replaceAll('&apos;', "'");
    result = result.replaceAll('&nbsp;', ' ');
    result = result.replaceAll('&amp;', '&'); // 必须最后处理

    // 数字实体 (&#数字;)
    result = result.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      final code = int.tryParse(match.group(1)!);
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return match.group(0)!;
    });

    // 十六进制实体 (&#x十六进制;)
    result = result.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (match) {
      final code = int.tryParse(match.group(1)!, radix: 16);
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return match.group(0)!;
    });

    return result;
  }

  // ============================================================
  // 参数编码功能 - 与 legado Android 原版对齐
  // 参考: AnalyzeUrl.kt:286-342, NetworkUtils.kt:98-148, EncoderUtils.kt:11-28
  // ============================================================

  /// 处理 URL 和请求体的编码
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:255-269
  ///
  /// POST 请求:
  /// - 如果 body 不是 JSON/XML 且没有自定义 Content-Type，则编码为表单格式
  void _processUrlEncoding() {
    if (method == 'POST') {
      // POST 请求: 处理请求体编码
      if (body != null && body!.isNotEmpty) {
        // 只有在以下条件都满足时才编码:
        // 1. body 不是 JSON 格式
        // 2. body 不是 XML 格式
        // 3. 没有自定义 Content-Type
        final hasCustomContentType =
            headers?.containsKey('Content-Type') ?? false;

        if (!_isJson(body) && !_isXml(body) && !hasCustomContentType) {
          _analyzeFields(body!);
          DiagnosticLogger.log(
            DiagnosticLogger.analyzeUrl,
            'POST 表单数据已编码: ${encodedForm?.length ?? 0}字符',
          );
        } else {
          DiagnosticLogger.log(
            DiagnosticLogger.analyzeUrl,
            'POST body 不需要编码 (JSON/XML/自定义Content-Type)',
          );
        }
      }
    } else if (method == 'GET') {
      processedUrl = _encodeGetQuery(processedUrl, charset);
    }

    // Canonicalize only after GET query encoding so non-UTF-8 source charsets
    // are not prematurely converted to UTF-8 percent escapes.
    processedUrl = _canonicalizeResolvedUrl(processedUrl);
  }

  String _encodeGetQuery(String url, String? charsetName) {
    final fragmentIndex = url.indexOf('#');
    final fragment = fragmentIndex < 0 ? '' : url.substring(fragmentIndex);
    final withoutFragment = fragmentIndex < 0
        ? url
        : url.substring(0, fragmentIndex);
    final queryIndex = withoutFragment.indexOf('?');
    if (queryIndex < 0) return url;

    final prefix = withoutFragment.substring(0, queryIndex + 1);
    final query = withoutFragment.substring(queryIndex + 1);
    return '$prefix${_encodeQueryParameters(query, charsetName)}$fragment';
  }

  String _encodeQueryParameters(String query, String? charsetName) {
    if (query.isEmpty) return query;
    if ((charsetName == null || charsetName.isEmpty) &&
        _isEncodedQuery(query)) {
      return query;
    }
    if (charsetName?.toLowerCase() == 'escape') {
      return _encodeParams(query, charsetName);
    }

    // Legado's query encoder preserves RFC3986 query-reserved characters and
    // percent escapes while encoding only characters outside that set.
    const querySafeCharacters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~'
        r'!$%&()*+,/:;=?@[]^_`{|}'
        '\\';
    final output = StringBuffer();
    final normalizedCharset = charsetName?.toLowerCase();
    final queryEncoding = _queryEncodingForName(normalizedCharset);
    final encodedSegment = StringBuffer();

    void flushEncodedSegment() {
      if (encodedSegment.isEmpty) return;
      final segment = encodedSegment.toString();
      encodedSegment.clear();

      List<int> bytes;
      try {
        bytes = normalizedCharset == 'gbk' || normalizedCharset == 'gb2312'
            ? gbk_bytes.encode(segment)
            : queryEncoding.encode(segment);
      } catch (_) {
        // Java's URLEncoder replaces characters that a declared charset
        // cannot represent with '?'. Do the same instead of emitting UTF-8
        // bytes under a different declared charset.
        bytes = <int>[];
        for (final rune in segment.runes) {
          final character = String.fromCharCode(rune);
          try {
            bytes.addAll(
              normalizedCharset == 'gbk' || normalizedCharset == 'gb2312'
                  ? gbk_bytes.encode(character)
                  : queryEncoding.encode(character),
            );
          } catch (_) {
            bytes.add(0x3F);
          }
        }
      }

      for (final byte in bytes) {
        output.write(
          '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
        );
      }
    }

    for (final rune in query.runes) {
      final character = String.fromCharCode(rune);
      if (rune < 128 && querySafeCharacters.contains(character)) {
        flushEncodedSegment();
        output.write(character);
        continue;
      }
      encodedSegment.write(character);
    }
    flushEncodedSegment();
    return output.toString();
  }

  Encoding _queryEncodingForName(String? charsetName) {
    if (charsetName == null || charsetName.isEmpty) return utf8;
    if (charsetName == 'gbk' || charsetName == 'gb2312') return utf8;
    switch (charsetName.replaceAll('_', '-')) {
      case 'utf8':
      case 'utf-8':
        return utf8;
      case 'ascii':
      case 'us-ascii':
        return ascii;
      case 'latin1':
      case 'latin-1':
      case 'iso-8859-1':
        return latin1;
    }

    final encoding = Encoding.getByName(charsetName);
    if (encoding == null) {
      throw FormatException('Unsupported query charset: $charsetName');
    }
    return encoding;
  }

  bool _isEncodedQuery(String query) {
    const querySafeCharacters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~'
        r'!$%&()*+,/:;=?@[]^_`{|}'
        '\\';
    var index = 0;
    while (index < query.length) {
      final character = query[index];
      if (querySafeCharacters.contains(character)) {
        if (character == '%') {
          if (index + 2 >= query.length ||
              !_isHexDigit(query[index + 1]) ||
              !_isHexDigit(query[index + 2])) {
            return false;
          }
          index += 3;
          continue;
        }
        index++;
        continue;
      }
      return false;
    }
    return true;
  }

  /// 分析并编码表单字段
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:278-280
  void _analyzeFields(String fieldsTxt) {
    encodedForm = _encodeParams(fieldsTxt, charset);
  }

  /// 编码参数
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:286-328
  ///
  /// 参数格式: key1=value1&key2=value2
  /// 支持:
  /// - 空值: name=
  /// - 普通值: name=value
  /// - BASE64值: name=bmFtZQ==
  String _encodeParams(String params, String? charsetName) {
    final checkEncoded = charsetName == null || charsetName.isEmpty;

    // 处理 charset
    // escape 模式: 使用 JavaScript escape 编码
    // 其他: 使用 URL 编码
    final useEscape = charsetName == 'escape';
    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '参数编码: charset=$charsetName, useEscape=$useEscape',
    );

    // 解析并编码表单参数
    final len = params.length;
    final sb = StringBuffer();
    var pos = 0;

    while (pos <= len) {
      if (sb.isNotEmpty) {
        sb.write('&');
      }

      // 查找 & 分隔符
      var ampOffset = params.indexOf('&', pos);
      if (ampOffset == -1) {
        ampOffset = len;
      }

      // 查找 = 分隔符
      final eqOffset = params.indexOf('=', pos);

      String key;
      String? value;

      if (eqOffset == -1 || eqOffset > ampOffset) {
        // 只有 key，没有 value
        key = params.substring(pos, ampOffset);
        value = null;
      } else {
        // key=value 格式
        key = params.substring(pos, eqOffset);
        value = params.substring(eqOffset + 1, ampOffset);
      }

      // 编码 key
      sb.write(_appendEncoded(key, checkEncoded, useEscape, charsetName));

      if (value != null) {
        sb.write('=');
        // 编码 value
        sb.write(_appendEncoded(value, checkEncoded, useEscape, charsetName));
      }

      pos = ampOffset + 1;
    }

    return sb.toString();
  }

  /// 编码单个值
  /// 与 legado Android 原版对齐: AnalyzeUrl.kt:330-342
  String _appendEncoded(
    String value,
    bool checkEncoded,
    bool useEscape,
    String? charset,
  ) {
    if (checkEncoded && _isEncodedForm(value)) {
      // 已经编码，直接返回
      return value;
    } else if (useEscape) {
      // 使用 JavaScript escape 编码
      return _escape(value);
    } else {
      // 根据 charset 选择编码方式
      return _encodeWithCharset(value, charset);
    }
  }

  /// 根据指定字符集编码
  String _encodeWithCharset(String value, String? charset) {
    if (charset == null || charset.isEmpty) {
      return Uri.encodeQueryComponent(value);
    }

    final lowerCharset = charset.toLowerCase();

    if (lowerCharset == 'gbk' || lowerCharset == 'gb2312') {
      try {
        final bytes = gbk_bytes.encode(value);
        final encoded = StringBuffer();
        for (final byte in bytes) {
          encoded.write(
            '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
          );
        }
        return encoded.toString();
      } catch (e, st) {
        DiagnosticLogger.logError(
          DiagnosticLogger.analyzeUrl,
          'GBK 编码失败，fallback 到 UTF-8',
          error: e,
          stackTrace: st,
        );
        return Uri.encodeQueryComponent(value);
      }
    }

    return Uri.encodeQueryComponent(value);
  }

  /// 检查字符串是否已经是 URL 编码的表单数据
  /// 与 legado Android 原版对齐: NetworkUtils.kt:124-148
  ///
  /// 保留字符: 0-9a-zA-Z * - . _
  bool _isEncodedForm(String str) {
    var i = 0;
    while (i < str.length) {
      final c = str[i];
      if (_isFormSafeChar(c)) {
        i++;
        continue;
      }
      // 检查 %XX 格式
      if (c == '%' && i + 2 < str.length) {
        final c1 = str[i + 1];
        final c2 = str[i + 2];
        if (_isHexDigit(c1) && _isHexDigit(c2)) {
          i += 3;
          continue;
        }
      }
      // 需要编码
      return false;
    }
    return true;
  }

  /// 表单数据的安全字符
  bool _isFormSafeChar(String c) {
    final code = c.codeUnitAt(0);
    // 0-9
    if (code >= 48 && code <= 57) return true;
    // A-Z
    if (code >= 65 && code <= 90) return true;
    // a-z
    if (code >= 97 && code <= 122) return true;
    // 特殊字符: * - . _
    return "*-._".contains(c);
  }

  /// 检查是否为十六进制字符
  bool _isHexDigit(String c) {
    final code = c.codeUnitAt(0);
    // 0-9
    if (code >= 48 && code <= 57) return true;
    // A-F
    if (code >= 65 && code <= 70) return true;
    // a-f
    if (code >= 97 && code <= 102) return true;
    return false;
  }

  /// JavaScript escape 编码
  /// 与 legado Android 原版对齐: EncoderUtils.kt:11-28
  ///
  /// 编码规则:
  /// - 0-9, A-Z, a-z 保留
  /// - 其他字符:
  ///   - charCode < 16: %0X
  ///   - charCode < 256: %XX
  ///   - charCode >= 256: %uXXXX
  String _escape(String src) {
    final sb = StringBuffer();
    // Kotlin's String iteration in the Legado implementation visits UTF-16
    // code units. Keep that behavior for supplementary characters too.
    for (final char in src.codeUnits) {
      if ((char >= 48 && char <= 57) || // 0-9
          (char >= 65 && char <= 90) || // A-Z
          (char >= 97 && char <= 122)) {
        // a-z
        sb.writeCharCode(char);
        continue;
      }

      if (char < 16) {
        sb.write('%0');
        sb.write(char.toRadixString(16));
      } else if (char < 256) {
        sb.write('%');
        sb.write(char.toRadixString(16));
      } else {
        sb.write('%u');
        sb.write(char.toRadixString(16).padLeft(4, '0'));
      }
    }
    return sb.toString();
  }

  /// 检查字符串是否为 JSON 格式
  /// 与 legado Android 原版对齐: StringExtensions.kt:46-54
  bool _isJson(String? str) {
    if (str == null) return false;
    final trimmed = str.trim();
    return (trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'));
  }

  /// 检查字符串是否为 XML 格式
  /// 与 legado Android 原版对齐: StringExtensions.kt:68-72
  bool _isXml(String? str) {
    if (str == null) return false;
    final trimmed = str.trim();
    return trimmed.startsWith('<') && trimmed.endsWith('>');
  }

  /// 获取编码后的表单数据
  String? getEncodedForm() => encodedForm;

  /// 预处理 JS 代码中的 java.importScript() 调用
  ///
  /// 将 `java.importScript('url')` 替换为实际下载的脚本内容
  ///
  /// 参数：
  /// - [jsCode]: 原始 JS 代码
  ///
  /// 返回：
  /// - `Future<String>`: 处理后的 JS 代码
  Future<String> _preprocessImportScript(String jsCode) async {
    // 如果没有 importScript 调用，直接返回
    if (!jsCode.contains('java.importScript')) {
      return jsCode;
    }

    if (requestContext?.cancelToken.isCancelled == true) {
      throw requestContext!.cancelToken.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: ''),
            reason: 'Source request cancelled before importScript',
          );
    }

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.analyzeUrl,
      '检测到 java.importScript 调用，开始预处理',
    );

    // 匹配 java.importScript('url') 或 java.importScript("url")
    // 也支持传入变量的情况：java.importScript(url) - 但这种情况无法预处理
    final pattern = RegExp(r'''java\.importScript\s*\(\s*(['"])(.*?)\1\s*\)''');

    String processedCode = jsCode;
    final matches = pattern.allMatches(jsCode).toList();

    if (matches.isEmpty) {
      // 可能是动态 URL（变量），无法预处理
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        'java.importScript 使用动态 URL，跳过预处理',
      );
      return jsCode;
    }

    // 收集所有需要下载的脚本 URL（去重）
    final scriptUrls = <String>{};
    for (final match in matches) {
      final scriptUrl = match.group(2);
      if (scriptUrl != null && scriptUrl.isNotEmpty) {
        scriptUrls.add(scriptUrl);
      }
    }

    // 并行下载所有脚本
    final scriptContents = <String, String>{};
    await Future.wait(
      scriptUrls.map((url) async {
        try {
          final content = await _downloadImportScript(url);
          scriptContents[url] = content;
          DiagnosticLogger.logVerbose(
            DiagnosticLogger.analyzeUrl,
            'importScript 下载成功: $url (${content.length} 字符)',
          );
        } catch (e) {
          if (requestContext?.cancelToken.isCancelled == true) rethrow;
          DiagnosticLogger.logWarning(
            DiagnosticLogger.analyzeUrl,
            'importScript 下载失败: $url - $e',
          );
          // 下载失败时使用空字符串，避免运行时错误
          scriptContents[url] = '';
        }
      }),
    );

    // 替换所有 importScript 调用
    for (final match in matches) {
      final fullMatch = match.group(0)!;
      final scriptUrl = match.group(2)!;
      final scriptContent = scriptContents[scriptUrl] ?? '';

      // 将 importScript 调用替换为内联脚本
      // 使用立即执行函数包裹，避免命名冲突
      String replacement;
      if (scriptContent.isEmpty) {
        replacement = '/* importScript failed: $scriptUrl */';
      } else {
        // 检查脚本是否已经是自执行函数
        final trimmed = scriptContent.trim();
        if (trimmed.startsWith('(function') ||
            trimmed.startsWith('!function')) {
          // 已经是自执行函数，直接使用
          replacement = '\n$scriptContent\n';
        } else {
          // 包裹为立即执行函数
          replacement =
              '''
;(function(){
$scriptContent
})();
''';
        }
      }

      processedCode = processedCode.replaceFirst(fullMatch, replacement);
    }

    DiagnosticLogger.logVerbose(
      DiagnosticLogger.analyzeUrl,
      'importScript 预处理完成，替换了 ${matches.length} 处调用',
    );

    return processedCode;
  }

  /// 下载远程脚本内容
  ///
  /// 优先从缓存获取，缓存未命中则下载
  Future<String> _downloadImportScript(String url) async {
    // 尝试从缓存获取
    final cached = _importScriptCache[url];
    if (cached != null) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        'importScript 从缓存获取: $url',
      );
      return cached;
    }

    // Abort the underlying HTTP request when the source request is cancelled.
    final cancelToken = requestContext?.cancelToken;
    final abortTrigger = Completer<void>();
    if (cancelToken?.isCancelled == true) {
      abortTrigger.complete();
    } else {
      cancelToken?.whenCancel.then((_) {
        if (!abortTrigger.isCompleted) abortTrigger.complete();
      });
    }

    final requestTimeout =
        requestContext?.timeout ?? const Duration(seconds: 30);
    final request = http.AbortableRequest(
      'GET',
      Uri.parse(url),
      abortTrigger: abortTrigger.future,
    );
    final response =
        await (() async {
          final streamed = await _httpClient.send(request);
          final bytes = await streamed.stream.toBytes();
          return http.Response.bytes(
            bytes,
            streamed.statusCode,
            request: streamed.request,
            headers: streamed.headers,
            isRedirect: streamed.isRedirect,
            persistentConnection: streamed.persistentConnection,
            reasonPhrase: streamed.reasonPhrase,
          );
        })().timeout(
          requestTimeout,
          onTimeout: () {
            if (!abortTrigger.isCompleted) abortTrigger.complete();
            throw TimeoutException(
              'importScript request timed out after ${requestTimeout.inSeconds}s',
            );
          },
        );

    if (cancelToken?.isCancelled == true) {
      throw cancelToken!.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: url),
            reason: 'Source request cancelled during importScript',
          );
    }

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final content = response.body;

    // 输入验证: 检查脚本大小 (最大 1MB)
    if (content.length > 1024 * 1024) {
      throw Exception('Script too large: ${content.length} bytes (max 1MB)');
    }

    // 输入验证: 检查 Content-Type (可选，部分服务器可能不返回正确的 MIME 类型)
    final contentType = response.headers['content-type'];
    if (contentType != null &&
        !contentType.contains('javascript') &&
        !contentType.contains('text/plain') &&
        !contentType.contains('application/octet-stream')) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        'Warning: Unexpected content-type for JS script: $contentType',
      );
    }

    // 输入验证: 基本语法检查 (检测明显的恶意模式)
    if (content.contains('eval(') && content.contains('document.cookie')) {
      throw Exception('Suspicious script pattern detected');
    }

    // 缓存脚本（简单的内存缓存）
    // 限制缓存大小，避免内存占用过大
    if (_importScriptCache.length >= _maxCacheSize) {
      // 移除最早的缓存项
      _importScriptCache.remove(_importScriptCache.keys.first);
    }
    _importScriptCache[url] = content;

    return content;
  }

  /// importScript 脚本缓存
  static final Map<String, String> _importScriptCache = {};

  /// 缓存最大条目数
  static const int _maxCacheSize = 50;

  // ─── 结构化诊断辅助 ──────────────────────────────────────────────

  /// 诊断用来源标识（不暴露完整URL）
  String get _sourceName {
    final src = bookSource?.bookSourceUrl ?? baseUrl;
    try {
      final uri = Uri.parse(src);
      return uri.host.isNotEmpty ? uri.host : src;
    } catch (_) {
      return src;
    }
  }

  /// 诊断用 traceId
  String get _traceId {
    if (requestContext != null && requestContext!.traceId.isNotEmpty) {
      return requestContext!.traceId;
    }
    return _fingerprint('$originalUrl|$baseUrl');
  }

  /// SHA-256 指纹，截取前 12 个十六进制字符
  static String _fingerprint(String content) {
    final digest = sha256.convert(utf8.encode(content)).toString();
    return digest.length > 12 ? digest.substring(0, 12) : digest;
  }

  String _redactedVariablesSummary() {
    if (variables.isEmpty) {
      return '{}';
    }
    return '{${variables.keys.map((key) => '$key: ***').join(', ')}}';
  }

  String _redactedDiagnosticSnippet(String raw) {
    var text = _buildDiagnosticSnippet(raw);
    for (final value in variables.values) {
      final valueText = value?.toString();
      if (valueText == null || valueText.isEmpty) {
        continue;
      }
      text = text.replaceAll(valueText, '***');
      text = text.replaceAll(Uri.encodeComponent(valueText), '***');
    }
    return text.length > 160 ? '${text.substring(0, 157)}...' : text;
  }

  /// 生成经脱敏/截断的诊断摘要（≤160 字符）
  static String _buildDiagnosticSnippet(String raw) {
    var text = raw;
    // 折叠控制字符
    text = text.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '');
    // 脱敏 URL user-info
    text = text.replaceAllMapped(
      RegExp(r'(https?://)([^:@/\s]+):([^@/\s]+)@'),
      (m) => '${m[1]}***:***@',
    );
    // 脱敏常见敏感 header 值
    text = _redactSensitiveHeaderText(text);
    // 脱敏 query 参数值
    text = text.replaceAllMapped(
      RegExp(r'([?&])([^=&\s]+)=([^&\s]*)'),
      (m) => '${m[1]}${m[2]}=***',
    );
    // 截断
    if (text.length > 160) {
      text = '${text.substring(0, 157)}...';
    }
    return text;
  }

  static String _redactSensitiveHeaderText(String text) {
    // 脱敏 Cookie / Authorization / Set-Cookie 值（header format and JSON format）
    final patterns = [
      RegExp(r'(Cookie\s*:\s*)[^\r\n]+', caseSensitive: false),
      RegExp(r'(Set-Cookie\s*:\s*)[^\r\n]+', caseSensitive: false),
      RegExp(r'(Authorization\s*:\s*)[^\r\n]+', caseSensitive: false),
      // JSON-embedded: "Cookie":"value", "Set-Cookie":"value", "Authorization":"value"
      RegExp(r'("Cookie"\s*:\s*")[^"]+', caseSensitive: false),
      RegExp(r'("Set-Cookie"\s*:\s*")[^"]+', caseSensitive: false),
      RegExp(r'("Authorization"\s*:\s*")[^"]+', caseSensitive: false),
    ];
    for (final p in patterns) {
      text = text.replaceAllMapped(p, (m) => '${m[1]}***');
    }
    return text;
  }

  /// 统一构建诊断详情 Map
  Map<String, dynamic> _buildDiagnostic({
    required String phase,
    String? attempt,
    String? fallback,
    required int elapsedMs,
    String? fingerprintSource,
    int ruleLength = 0,
    String? snippet,
  }) {
    return {
      'traceId': _traceId,
      'source': _sourceName,
      'phase': phase,
      'attempt': ?attempt,
      'fallback': ?fallback,
      'fingerprint': fingerprintSource != null
          ? _fingerprint(fingerprintSource)
          : _fingerprint(originalUrl),
      'elapsedMs': elapsedMs,
      'ruleLength': ruleLength,
      if (snippet != null && snippet.isNotEmpty)
        'snippet': _redactedDiagnosticSnippet(snippet),
    };
  }
}
