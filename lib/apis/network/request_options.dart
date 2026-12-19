import 'package:dio/dio.dart';

/// 网络请求方法枚举
enum RequestMethod { get, post, put, delete, head, patch }

/// 网络请求选项
class NetworkRequestOptions {
  final RequestMethod method;
  final String url;
  final Map<String, dynamic>? headers;
  final Map<String, dynamic>? queryParameters;
  final dynamic data;
  final Duration? connectTimeout;
  final Duration? receiveTimeout;
  final Duration? sendTimeout;
  final String? contentType;
  final ResponseType responseType;
  final bool followRedirects;
  final int maxRedirects;
  final String? proxy;
  final int retry;
  final bool useCache;
  final String? encoding;

  const NetworkRequestOptions({
    required this.method,
    required this.url,
    this.headers,
    this.queryParameters,
    this.data,
    this.connectTimeout,
    this.receiveTimeout,
    this.sendTimeout,
    this.contentType,
    this.responseType = ResponseType.plain,
    this.followRedirects = true,
    this.maxRedirects = 5,
    this.proxy,
    this.retry = 0,
    this.useCache = false,
    this.encoding,
  });

  NetworkRequestOptions copyWith({
    RequestMethod? method,
    String? url,
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
    dynamic data,
    Duration? connectTimeout,
    Duration? receiveTimeout,
    Duration? sendTimeout,
    String? contentType,
    ResponseType? responseType,
    bool? followRedirects,
    int? maxRedirects,
    String? proxy,
    int? retry,
    bool? useCache,
    String? encoding,
  }) {
    return NetworkRequestOptions(
      method: method ?? this.method,
      url: url ?? this.url,
      headers: headers ?? this.headers,
      queryParameters: queryParameters ?? this.queryParameters,
      data: data ?? this.data,
      connectTimeout: connectTimeout ?? this.connectTimeout,
      receiveTimeout: receiveTimeout ?? this.receiveTimeout,
      sendTimeout: sendTimeout ?? this.sendTimeout,
      contentType: contentType ?? this.contentType,
      responseType: responseType ?? this.responseType,
      followRedirects: followRedirects ?? this.followRedirects,
      maxRedirects: maxRedirects ?? this.maxRedirects,
      proxy: proxy ?? this.proxy,
      retry: retry ?? this.retry,
      useCache: useCache ?? this.useCache,
      encoding: encoding ?? this.encoding,
    );
  }
}

/// URL选项（对应Android中的UrlOption）
class UrlOption {
  final RequestMethod? method;
  final String? charset;
  final Map<String, dynamic>? headers;
  final dynamic body;
  final String? origin;
  final int? retry;
  final String? type;
  final bool useWebView;
  final String? webJs;
  final String? js;
  final String? serverID;
  final int? webViewDelayTime;

  const UrlOption({
    this.method,
    this.charset,
    this.headers,
    this.body,
    this.origin,
    this.retry,
    this.type,
    this.useWebView = false,
    this.webJs,
    this.js,
    this.serverID,
    this.webViewDelayTime,
  });

  static UrlOption? fromJson(Map<String, dynamic> json) {
    try {
      return UrlOption(
        method: json['method'] != null
            ? RequestMethod.values.firstWhere(
                (m) =>
                    m.name.toLowerCase() ==
                    json['method'].toString().toLowerCase(),
                orElse: () => RequestMethod.get,
              )
            : null,
        charset: json['charset'],
        headers: json['headers'] is Map
            ? Map<String, dynamic>.from(json['headers'])
            : null,
        body: json['body'],
        origin: json['origin'],
        retry: json['retry'],
        type: json['type'],
        useWebView: json['webView'] == true || json['webView'] == 'true',
        webJs: json['webJs'],
        js: json['js'],
        serverID: json['serverID']?.toString(),
        webViewDelayTime: json['webViewDelayTime'],
      );
    } catch (e) {
      return null;
    }
  }

  Map<String, dynamic> toJson() {
    return {
      if (method != null) 'method': method!.name.toUpperCase(),
      if (charset != null) 'charset': charset,
      if (headers != null) 'headers': headers,
      if (body != null) 'body': body,
      if (origin != null) 'origin': origin,
      if (retry != null) 'retry': retry,
      if (type != null) 'type': type,
      if (useWebView) 'webView': useWebView,
      if (webJs != null) 'webJs': webJs,
      if (js != null) 'js': js,
      if (serverID != null) 'serverID': serverID,
      if (webViewDelayTime != null) 'webViewDelayTime': webViewDelayTime,
    };
  }
}
