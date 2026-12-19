import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:legado_ios/models/browser/browser_config.dart';
import 'package:legado_ios/models/browser/console_message.dart';
import 'package:legado_ios/models/browser/network_request.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 浏览器服务
///
/// 负责WebView的管理、调试和功能扩展
class BrowserService {
  final CookieRepository _cookieRepository;

  /// 构造函数
  BrowserService({required DatabaseService databaseService})
    : _cookieRepository = CookieRepository(databaseService: databaseService);

  /// 控制台消息流
  final StreamController<ConsoleMessage> _consoleStreamController =
      StreamController<ConsoleMessage>.broadcast();

  /// 网络请求流
  final StreamController<NetworkRequest> _networkStreamController =
      StreamController<NetworkRequest>.broadcast();

  /// 获取控制台消息流
  Stream<ConsoleMessage> get consoleStream => _consoleStreamController.stream;

  /// 获取网络请求流
  Stream<NetworkRequest> get networkStream => _networkStreamController.stream;

  /// 创建WebView控制器
  Future<WebViewController> createWebViewController(
    BrowserConfig config,
  ) async {
    final WebViewController controller = WebViewController();

    // 配置WebView
    await _configureWebView(controller, config);

    // 设置JavaScript消息处理器
    if (config.enableJsDebug || config.enableConsoleLog) {
      await _setupJavaScriptHandlers(controller);
    }

    // 设置导航拦截器
    if (config.enableNetworkLog) {
      await _setupNavigationDelegate(controller);
    }

    return controller;
  }

  /// 配置WebView
  Future<void> _configureWebView(
    WebViewController controller,
    BrowserConfig config,
  ) async {
    await controller.setJavaScriptMode(
      config.enableJavaScript
          ? JavaScriptMode.unrestricted
          : JavaScriptMode.disabled,
    );

    // macOS 不支持 setBackgroundColor，跳过此调用
    if (!Platform.isMacOS) {
      await controller.setBackgroundColor(const Color(0xFFFFFFFF));
    }

    // 设置UserAgent
    await controller.setUserAgent(config.getEffectiveUserAgent());

    // 设置导航代理
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (int progress) {
          // 页面加载进度
        },
        onPageStarted: (String url) {
          // 页面开始加载
        },
        onPageFinished: (String url) {
          // 页面加载完成
        },
        onWebResourceError: (WebResourceError error) {
          // 资源加载错误
          _handleResourceError(error);
        },
        onNavigationRequest: (NavigationRequest request) {
          // 导航请求拦截
          return NavigationDecision.navigate;
        },
      ),
    );
  }

  /// 设置JavaScript消息处理器
  Future<void> _setupJavaScriptHandlers(WebViewController controller) async {
    // 注入控制台日志拦截器
    await controller.addJavaScriptChannel(
      'FlutterConsole',
      onMessageReceived: (JavaScriptMessage message) {
        _handleConsoleMessage(message.message);
      },
    );

    // 注入控制台拦截脚本
    await _injectConsoleInterceptor(controller);
  }

  /// 注入控制台拦截器
  Future<void> _injectConsoleInterceptor(WebViewController controller) async {
    const String script = '''
      (function() {
        const originalLog = console.log;
        const originalWarn = console.warn;
        const originalError = console.error;
        const originalDebug = console.debug;
        const originalInfo = console.info;

        function sendToFlutter(level, args) {
          const message = Array.from(args).map(arg => {
            try {
              return typeof arg === 'object' ? JSON.stringify(arg) : String(arg);
            } catch (e) {
              return String(arg);
            }
          }).join(' ');

          const data = {
            level: level,
            message: message,
            timestamp: new Date().toISOString(),
            url: window.location.href,
          };

          if (window.FlutterConsole) {
            FlutterConsole.postMessage(JSON.stringify(data));
          }
        }

        console.log = function() {
          originalLog.apply(console, arguments);
          sendToFlutter('log', arguments);
        };

        console.warn = function() {
          originalWarn.apply(console, arguments);
          sendToFlutter('warning', arguments);
        };

        console.error = function() {
          originalError.apply(console, arguments);
          sendToFlutter('error', arguments);
        };

        console.debug = function() {
          originalDebug.apply(console, arguments);
          sendToFlutter('debug', arguments);
        };

        console.info = function() {
          originalInfo.apply(console, arguments);
          sendToFlutter('log', arguments);
        };

        // 捕获未处理的错误
        window.addEventListener('error', function(event) {
          sendToFlutter('error', [
            'Uncaught ' + event.error?.toString() || event.message,
            'at ' + event.filename + ':' + event.lineno + ':' + event.colno
          ]);
        });

        // 捕获未处理的Promise拒绝
        window.addEventListener('unhandledrejection', function(event) {
          sendToFlutter('error', ['Unhandled Promise Rejection:', event.reason]);
        });
      })();
    ''';

    await controller.runJavaScript(script);
  }

  /// 设置导航代理
  Future<void> _setupNavigationDelegate(WebViewController controller) async {
    // 这里可以添加网络请求拦截逻辑
    // 由于webview_flutter的限制，网络拦截功能受限
  }

  /// 处理控制台消息
  void _handleConsoleMessage(String messageJson) {
    try {
      final Map<String, dynamic> data = json.decode(messageJson);

      final ConsoleMessageLevel level = _parseConsoleLevel(
        data['level'] as String,
      );

      final ConsoleMessage message = ConsoleMessage(
        message: data['message'] as String,
        level: level,
        timestamp: DateTime.parse(data['timestamp'] as String),
        sourceUrl: data['url'] as String?,
      );

      _consoleStreamController.add(message);
    } catch (e) {
      // 解析失败，忽略
    }
  }

  /// 解析控制台日志级别
  ConsoleMessageLevel _parseConsoleLevel(String level) {
    switch (level.toLowerCase()) {
      case 'debug':
        return ConsoleMessageLevel.debug;
      case 'log':
        return ConsoleMessageLevel.log;
      case 'warning':
      case 'warn':
        return ConsoleMessageLevel.warning;
      case 'error':
        return ConsoleMessageLevel.error;
      default:
        return ConsoleMessageLevel.log;
    }
  }

  /// 处理资源错误
  void _handleResourceError(WebResourceError error) {
    final ConsoleMessage message = ConsoleMessage(
      message: 'Resource Error: ${error.description}',
      level: ConsoleMessageLevel.error,
      timestamp: DateTime.now(),
    );

    _consoleStreamController.add(message);
  }

  /// 注入Cookie
  Future<void> injectCookies(WebViewController controller, String url) async {
    final cookie = await _cookieRepository.getCookieByUrl(url);

    if (cookie != null && cookie.hasCookie) {
      // 注入Cookie到WebView
      final String script =
          '''
        document.cookie = "${cookie.cookie}";
      ''';

      await controller.runJavaScript(script);
    }
  }

  /// 获取当前页面的Cookie
  Future<String?> extractCookies(WebViewController controller) async {
    try {
      final String result =
          await controller.runJavaScriptReturningResult('document.cookie')
              as String;

      // 移除引号
      return result.replaceAll('"', '');
    } catch (e) {
      return null;
    }
  }

  /// 保存Cookie
  Future<void> saveCookies(String url, String cookie) async {
    await _cookieRepository.mergeCookie(url, cookie);
  }

  /// 执行JavaScript并返回结果
  Future<String?> executeJavaScript(
    WebViewController controller,
    String script,
  ) async {
    try {
      final Object result = await controller.runJavaScriptReturningResult(
        script,
      );
      return result.toString();
    } catch (e) {
      return null;
    }
  }

  /// 获取页面HTML源码
  Future<String?> getPageSource(WebViewController controller) async {
    try {
      final String result =
          await controller.runJavaScriptReturningResult(
                'document.documentElement.outerHTML',
              )
              as String;

      return result;
    } catch (e) {
      return null;
    }
  }

  /// 获取页面标题
  Future<String?> getPageTitle(WebViewController controller) async {
    try {
      final String result =
          await controller.runJavaScriptReturningResult('document.title')
              as String;

      // 移除引号
      return result.replaceAll('"', '');
    } catch (e) {
      return null;
    }
  }

  /// 清除控制台消息
  void clearConsoleMessages() {
    // 清除流中的所有消息
    // Stream本身不保存历史消息，这个方法主要用于提示
  }

  /// 清除网络请求记录
  void clearNetworkRequests() {
    // 清除流中的所有请求
    // Stream本身不保存历史记录，这个方法主要用于提示
  }

  /// 释放资源
  void dispose() {
    _consoleStreamController.close();
    _networkStreamController.close();
  }
}
