import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:legado_ios/services/javascript/js_security_config.dart';
import 'package:legado_ios/services/web/headless_webview_service.dart';

// 导出 SecurityException 供使用方统一引用
export 'package:legado_ios/services/javascript/rule_js_executor.dart'
    show SecurityException;

/// WebView 服务抽象接口
///
/// 定义 WebView 相关操作的统一接口。
/// 全平台统一使用 RealWebViewService（真实 WebView），绕过 headless 检测。
///
/// 与 Kotlin 版 BackstageWebView 对齐，提供浏览器环境下的 JS 执行能力
abstract class WebViewService {
  /// 获取页面源码
  ///
  /// 加载 HTML 或 URL 并获取页面源码，可选执行 JS 后再获取
  ///
  /// 参数：
  /// - [html]: 直接加载的 HTML 内容
  /// - [url]: 要加载的 URL（html 为空时使用）
  /// - [js]: 加载完成后执行的 JavaScript
  /// - [sourceRegex]: 用于匹配资源 URL 的正则（嗅探模式）
  /// - [headers]: 请求头
  /// - [timeout]: 超时时间
  /// - [delayTime]: JS 执行前的延迟时间
  /// - [trackRedirect]: 是否跟踪重定向信息
  /// - [chapterContentRule]: 可选的纯文本段落规则，用于确认正文已稳定
  ///
  /// 返回：页面 HTML 源码
  Future<String?> getSource({
    String? html,
    String? url,
    String? js,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    String? chapterContentRule,
    CancelToken? cancelToken,
  });

  /// 执行 JavaScript 并返回结果
  ///
  /// 加载 HTML 或 URL，然后执行指定的 JavaScript 代码
  ///
  /// 参数：
  /// - [html]: 直接加载的 HTML 内容
  /// - [url]: 要加载的 URL
  /// - [js]: 要执行的 JavaScript 代码
  /// - [headers]: 请求头
  /// - [timeout]: 超时时间
  /// - [delayTime]: 延迟时间
  /// - [trackRedirect]: 是否跟踪重定向
  ///
  /// 返回：JavaScript 执行结果字符串
  Future<String?> executeJs({
    String? html,
    String? url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  });

  /// 获取重定向后的 URL（嗅探模式）
  ///
  /// 加载页面并监听 URL 跳转，返回匹配 overrideUrlRegex 的 URL
  /// 用于检测反爬虫重定向或 API 调用
  ///
  /// 参数：
  /// - [html]: 直接加载的 HTML 内容
  /// - [url]: 要加载的 URL
  /// - [js]: 加载后执行的 JavaScript
  /// - [overrideUrlRegex]: 匹配目标 URL 的正则表达式
  /// - [headers]: 请求头
  /// - [timeout]: 超时时间
  ///
  /// 返回：匹配到的 URL，超时未匹配则返回 null
  Future<String?> getOverrideUrl({
    String? html,
    String? url,
    String? js,
    required String overrideUrlRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  });

  /// 获取页面加载的资源列表（嗅探模式）
  ///
  /// 加载页面并监听所有资源加载事件，返回匹配 sourceRegex 的资源 URL
  /// 用于检测反爬虫脚本或 API 调用
  ///
  /// 参数：
  /// - [url]: 要加载的 URL
  /// - [sourceRegex]: 匹配资源 URL 的正则表达式
  /// - [headers]: 请求头
  /// - [timeout]: 超时时间
  /// - [delayTime]: 等待资源加载的延迟时间
  ///
  /// 返回：匹配到的资源 URL 列表
  Future<List<String>> getLoadedResources({
    required String url,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = const Duration(seconds: 1),
  });

  /// 池化获取页面源码
  ///
  /// 使用 WebView 池优化并发性能
  Future<SourceResult?> getSourcePooled({
    String? html,
    String? url,
    String? js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
  });

  /// 获取最后一次提取的 Cookies
  ///
  /// 格式：name1=value1; name2=value2
  String? get lastExtractedCookies;

  /// 获取最后一次的重定向信息
  RedirectInfo? get lastRedirectInfo;

  /// 获取当前安全配置
  JsSecurityConfig get securityConfig;

  /// 更新安全配置
  void updateSecurityConfig(JsSecurityConfig config);

  /// 清除缓存
  void clearCache();

  /// 清除过期缓存
  void clearExpiredCache();

  /// 获取缓存统计信息
  Map<String, dynamic> getCacheStats();

  /// 执行 JavaScript 并返回结果（独立加载流程）
  ///
  /// 加载 URL 后执行指定的 JavaScript 代码，返回执行结果
  ///
  /// 参数：
  /// - [url]: 要加载的 URL
  /// - [js]: 要执行的 JavaScript 代码
  /// - [headers]: 请求头
  /// - [timeout]: 超时时间
  /// - [delayTime]: 延迟时间
  /// - [trackRedirect]: 是否跟踪重定向
  ///
  /// 返回：JavaScript 执行结果
  Future<Object?> evaluateJavaScript({
    required String url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  });

  /// 释放资源
  Future<void> dispose();

  /// 检查平台是否可用
  ///
  /// 返回：
  /// - true: 平台已初始化，可以安全使用 WebView
  /// - false: 平台未初始化（如测试环境）
  bool isPlatformAvailable();
}
