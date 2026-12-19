import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/apis/network/request_options.dart';
import 'package:legado_ios/utils/logger.dart';

/// 网络请求工具类（对应Android中的AnalyzeUrl）
class NetworkUrlAnalyzer {
  static final RegExp _paramPattern = RegExp(r'\s*,\s*(?=\{)');
  static final RegExp _pagePattern = RegExp(r'<(.*?)>');
  static final RegExp _jsPattern = RegExp(
    r'<js>([\s\S]*?)</js>|@js:(.*?)(?=\s|$)',
    multiLine: true,
  );

  final String originalUrl;
  final Map<String, String> headerMap = {};
  final RuleJsExecutor _jsExecutor = RuleJsExecutor.instance;
  final BookSource? _source; // Optional book source for jsLib injection

  String _processedUrl = '';
  RequestMethod _method = RequestMethod.get;
  String? _body;
  String? _charset;
  String? _proxy;
  int _retry = 0;
  bool _useWebView = false;
  String? _webJs;
  UrlOption? _urlOption;
  Future<void>? _processingFuture;

  NetworkUrlAnalyzer({
    required this.originalUrl,
    Map<String, String>? headers,
    String? baseUrl,
    int? page,
    String? key,
    BookSource? source, // Add source parameter for jsLib support
  }) : _source = source {
    if (headers != null) {
      headerMap.addAll(headers);
    }

    // 处理代理设置
    if (headerMap.containsKey('proxy')) {
      _proxy = headerMap.remove('proxy');
    }

    _processingFuture = _processUrl(baseUrl, page, key);
  }

  /// Wait for URL processing to complete
  Future<void> waitForReady() async {
    await _processingFuture;
  }

  /// 处理URL
  Future<void> _processUrl(String? baseUrl, int? page, String? key) async {
    String ruleUrl = originalUrl;

    // 执行JS代码
    ruleUrl = await _analyzeJs(ruleUrl, baseUrl, page, key);

    // 替换关键词和页数
    ruleUrl = _replaceKeyPage(ruleUrl, key, page);

    // 解析URL选项（包括执行 js 参数）
    await _analyzeUrlOptions(ruleUrl, baseUrl, page, key);
  }

  /// 执行JS代码
  Future<String> _analyzeJs(
    String url,
    String? baseUrl,
    int? page,
    String? key,
  ) async {
    String resultUrl = url;
    final jsMatches = _jsPattern.allMatches(url);

    for (final match in jsMatches) {
      final jsCode = match.group(2) ?? match.group(1);
      if (jsCode != null) {
        // Create RuleContext with all necessary variables
        final context = RuleContext(
          baseUrl: baseUrl,
          page: page,
          key: key,
          result: resultUrl, // Pass current resultUrl to JS
          source: _source, // Pass source for jsLib injection
        );

        try {
          // Use RuleJsExecutor.evaluate for simple expressions
          final jsResult = await _jsExecutor.evaluate(jsCode, context);
          if (jsResult != null) {
            resultUrl = jsResult.toString();
          }
        } catch (e) {
          AppLogger.instance.error(
            '[NetworkUrlAnalyzer] JS execution error: $e',
          );
        }
      }
    }
    return resultUrl;
  }

  /// 替换关键词和页数
  String _replaceKeyPage(String url, String? key, int? page) {
    String result = url;

    // 替换关键词
    if (key != null) {
      result = result.replaceAll('{{key}}', Uri.encodeComponent(key));
      result = result.replaceAll('{{keyword}}', Uri.encodeComponent(key));
    }

    // 替换页数 - 简单替换 {{page}}
    if (page != null) {
      result = result.replaceAll('{{page}}', page.toString());

      // 替换页数 - 高级模式 <1,2,3>
      final pageMatches = _pagePattern.allMatches(result);
      for (final match in pageMatches) {
        final pages = match.group(1)?.split(',') ?? [];
        if (pages.isNotEmpty) {
          final pageValue = page <= pages.length
              ? pages[page - 1].trim()
              : pages.last.trim();
          result = result.replaceAll(match.group(0)!, pageValue);
        }
      }
    }

    return result;
  }

  /// 解析URL选项
  /// 与 Legado 对齐: AnalyzeUrl.kt:230-252
  Future<void> _analyzeUrlOptions(
    String url,
    String? baseUrl,
    int? page,
    String? key,
  ) async {
    final paramMatch = _paramPattern.firstMatch(url);

    if (paramMatch == null) {
      _processedUrl = _resolveUrl(url, baseUrl);
      return;
    }

    // 分离URL和选项
    final urlPart = url.substring(0, paramMatch.start);
    final optionPart = url.substring(paramMatch.end);

    _processedUrl = _resolveUrl(urlPart, baseUrl);

    // 解析选项JSON
    try {
      final optionMap = jsonDecode(optionPart) as Map<String, dynamic>;
      _urlOption = UrlOption.fromJson(optionMap);

      if (_urlOption != null) {
        // 应用选项
        _method = _urlOption!.method ?? RequestMethod.get;
        _body = _urlOption!.body?.toString();
        _charset = _urlOption!.charset;
        _retry = _urlOption!.retry ?? 0;
        _useWebView = _urlOption!.useWebView;
        _webJs = _urlOption!.webJs;

        // 添加额外的请求头
        if (_urlOption!.headers != null) {
          _urlOption!.headers!.forEach((key, value) {
            headerMap[key.toString()] = value.toString();
          });
        }

        // 执行 js 参数修改 URL
        // 与 Legado 对齐: AnalyzeUrl.kt:245-249
        // option.getJs()?.let { jsStr -> evalJS(jsStr, url)?.toString()?.let { url = it } }
        if (_urlOption!.js != null && _urlOption!.js!.isNotEmpty) {
          final context = RuleContext(
            baseUrl: baseUrl,
            page: page,
            key: key,
            result: _processedUrl, // 传递当前 URL 作为 result
            source: _source,
          );

          try {
            final jsResult = await _jsExecutor.evaluate(
              _urlOption!.js!,
              context,
            );
            if (jsResult != null) {
              _processedUrl = jsResult.toString();
              if (kDebugMode) {
                AppLogger.instance.debug(
                  '[NetworkUrlAnalyzer] js 参数执行后 URL: $_processedUrl',
                );
              }
            }
          } catch (e) {
            AppLogger.instance.error('[NetworkUrlAnalyzer] js 参数执行失败: $e');
          }
        }
      }
    } catch (e) {
      AppLogger.instance.error(
        '[URL ANALYZER] Failed to parse URL options: $e',
      );
    }
  }

  /// 解析完整URL
  String _resolveUrl(String url, String? baseUrl) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    if (baseUrl == null || baseUrl.isEmpty) {
      return url;
    }

    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(url);
      return resolved.toString();
    } catch (e) {
      return url;
    }
  }

  /// 获取处理后的NetworkRequestOptions
  NetworkRequestOptions getRequestOptions() {
    Map<String, dynamic>? queryParameters;
    dynamic requestData = _body;

    if (_method == RequestMethod.get && _body != null) {
      // GET请求将body转换为查询参数
      try {
        if (_body!.startsWith('{') && _body!.endsWith('}')) {
          queryParameters = jsonDecode(_body!) as Map<String, dynamic>;
          requestData = null;
        } else {
          // 解析form格式的查询参数
          queryParameters = _parseFormData(_body!);
          requestData = null;
        }
      } catch (e) {
        // 解析失败，保持原样
      }
    }

    return NetworkRequestOptions(
      method: _method,
      url: _processedUrl,
      headers: Map<String, dynamic>.from(headerMap),
      queryParameters: queryParameters,
      data: requestData,
      proxy: _proxy,
      retry: _retry,
      encoding: _charset,
      responseType: ResponseType.plain,
    );
  }

  /// 解析form数据为Map
  Map<String, dynamic> _parseFormData(String formData) {
    final result = <String, dynamic>{};
    final pairs = formData.split('&');

    for (final pair in pairs) {
      final kv = pair.split('=');
      if (kv.length == 2) {
        final key = Uri.decodeComponent(kv[0]);
        final value = Uri.decodeComponent(kv[1]);
        result[key] = value;
      }
    }

    return result;
  }

  /// 是否使用WebView
  bool get useWebView => _useWebView;

  /// 获取WebView JS代码
  String? get webJs => _webJs;

  /// 获取处理后的URL
  String get url => _processedUrl;

  /// 获取请求方法
  RequestMethod get method => _method;

  /// 获取请求体
  String? get body => _body;

  /// 获取字符编码
  String? get charset => _charset;

  /// 获取代理设置
  String? get proxy => _proxy;

  /// 获取重试次数
  int get retry => _retry;

  @override
  String toString() {
    return 'NetworkUrlAnalyzer(url: $_processedUrl, method: ${_method.name}, useWebView: $_useWebView)';
  }
}
