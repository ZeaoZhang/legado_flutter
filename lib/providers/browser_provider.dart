import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:legado_ios/models/browser/browser_config.dart';
import 'package:legado_ios/models/browser/browser_history.dart';
import 'package:legado_ios/models/browser/console_message.dart';
import 'package:legado_ios/models/browser/network_request.dart';
import 'package:legado_ios/services/browser/browser_service.dart';

/// 浏览器状态管理Provider
///
/// 管理浏览器的各种状态和操作
class BrowserProvider with ChangeNotifier {
  final BrowserService _browserService;

  /// 构造函数
  BrowserProvider({required BrowserService browserService})
    : _browserService = browserService {
    _initializeStreams();
  }

  // WebView控制器
  WebViewController? _controller;

  // 浏览器配置
  BrowserConfig _config = const BrowserConfig();

  // 当前URL
  String _currentUrl = '';

  // 页面标题
  String _pageTitle = '';

  // 加载进度
  int _loadingProgress = 0;

  // 是否正在加载
  bool _isLoading = false;

  // 是否可以后退
  bool _canGoBack = false;

  // 是否可以前进
  bool _canGoForward = false;

  // 控制台消息列表
  final List<ConsoleMessage> _consoleMessages = <ConsoleMessage>[];

  // 网络请求列表
  final List<NetworkRequest> _networkRequests = <NetworkRequest>[];

  // 浏览历史
  final List<BrowserHistory> _history = <BrowserHistory>[];

  // 错误信息
  String? _error;

  // 是否显示调试面板
  bool _showDebugPanel = false;

  // 当前调试标签页 (console, network, html, cookies)
  String _debugTab = 'console';

  // Stream订阅
  StreamSubscription<ConsoleMessage>? _consoleSubscription;
  StreamSubscription<NetworkRequest>? _networkSubscription;

  // Getters
  WebViewController? get controller => _controller;

  BrowserConfig get config => _config;

  String get currentUrl => _currentUrl;

  String get pageTitle => _pageTitle;

  int get loadingProgress => _loadingProgress;

  bool get isLoading => _isLoading;

  bool get canGoBack => _canGoBack;

  bool get canGoForward => _canGoForward;

  List<ConsoleMessage> get consoleMessages =>
      List.unmodifiable(_consoleMessages);

  List<NetworkRequest> get networkRequests =>
      List.unmodifiable(_networkRequests);

  List<BrowserHistory> get history => List.unmodifiable(_history);

  String? get error => _error;

  bool get showDebugPanel => _showDebugPanel;

  String get debugTab => _debugTab;

  /// 初始化浏览器
  Future<void> initialize({String? initialUrl, BrowserConfig? config}) async {
    try {
      AppLogger.instance.debug('[BrowserProvider] 开始初始化浏览器');
      AppLogger.instance.debug('[BrowserProvider] 初始URL: $initialUrl');
      _error = null;

      if (config != null) {
        _config = config;
        AppLogger.instance.debug('[BrowserProvider] 应用自定义配置');
      }

      AppLogger.instance.debug('[BrowserProvider] 创建WebViewController');
      _controller = await _browserService.createWebViewController(_config);

      // 设置导航代理
      AppLogger.instance.debug('[BrowserProvider] 设置导航代理');
      await _setupNavigationDelegate();

      // 加载初始URL
      if (initialUrl != null && initialUrl.isNotEmpty) {
        AppLogger.instance.debug('[BrowserProvider] 加载初始URL: $initialUrl');
        await loadUrl(initialUrl);
      }

      AppLogger.instance.debug('[BrowserProvider] 初始化完成');
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('[BrowserProvider] 初始化失败: $e');
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 初始化Stream订阅
  void _initializeStreams() {
    _consoleSubscription = _browserService.consoleStream.listen((
      ConsoleMessage message,
    ) {
      _consoleMessages.add(message);
      notifyListeners();
    });

    _networkSubscription = _browserService.networkStream.listen((
      NetworkRequest request,
    ) {
      _networkRequests.add(request);
      notifyListeners();
    });
  }

  /// 设置导航代理
  Future<void> _setupNavigationDelegate() async {
    if (_controller == null) return;

    await _controller!.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (int progress) {
          _loadingProgress = progress;
          if (progress % 25 == 0) {
            AppLogger.instance.debug('[BrowserProvider] 加载进度: $progress%');
          }
          notifyListeners();
        },
        onPageStarted: (String url) {
          AppLogger.instance.debug('[BrowserProvider] 页面开始加载: $url');
          _currentUrl = url;
          _isLoading = true;
          _loadingProgress = 0;
          notifyListeners();
        },
        onPageFinished: (String url) async {
          AppLogger.instance.debug('[BrowserProvider] 页面加载完成: $url');
          _isLoading = false;
          _loadingProgress = 100;

          // 更新导航状态
          await _updateNavigationState();

          // 获取页面标题
          await _updatePageTitle();

          // 注入Cookie
          if (_config.enableCookies) {
            await _browserService.injectCookies(_controller!, url);
          }

          // 添加到历史记录
          _addToHistory(url);

          AppLogger.instance.debug('[BrowserProvider] 页面完全加载，标题: $_pageTitle');
          notifyListeners();
        },
        onWebResourceError: (WebResourceError error) {
          AppLogger.instance.debug(
            '[BrowserProvider] 资源加载错误: ${error.description}',
          );
          AppLogger.instance.debug(
            '[BrowserProvider] 错误类型: ${error.errorType}',
          );
          AppLogger.instance.debug('[BrowserProvider] 错误URL: ${error.url}');
          _error = error.description;
          notifyListeners();
        },
      ),
    );
  }

  /// 加载URL
  Future<void> loadUrl(String url) async {
    if (_controller == null) {
      AppLogger.instance.debug('[BrowserProvider] 错误：WebView控制器未初始化');
      return;
    }

    try {
      AppLogger.instance.debug('[BrowserProvider] 收到加载URL请求: $url');
      _error = null;

      // 确保URL有协议
      String finalUrl = url;
      if (!url.startsWith('http://') && !url.startsWith('https://')) {
        finalUrl = 'https://$url';
        AppLogger.instance.debug(
          '[BrowserProvider] URL缺少协议，自动添加https: $finalUrl',
        );
      }

      AppLogger.instance.debug('[BrowserProvider] 开始加载: $finalUrl');
      await _controller!.loadRequest(Uri.parse(finalUrl));
      AppLogger.instance.debug('[BrowserProvider] loadRequest调用成功');
    } catch (e) {
      AppLogger.instance.debug('[BrowserProvider] 加载URL失败: $e');
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 后退
  Future<void> goBack() async {
    if (_controller == null || !_canGoBack) return;

    try {
      await _controller!.goBack();
      await _updateNavigationState();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 前进
  Future<void> goForward() async {
    if (_controller == null || !_canGoForward) return;

    try {
      await _controller!.goForward();
      await _updateNavigationState();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 刷新页面
  Future<void> reload() async {
    if (_controller == null) return;

    try {
      _error = null;
      await _controller!.reload();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 停止加载
  Future<void> stopLoading() async {
    if (_controller == null) return;

    try {
      // WebView Flutter可能不支持停止加载
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 更新导航状态
  Future<void> _updateNavigationState() async {
    if (_controller == null) return;

    try {
      _canGoBack = await _controller!.canGoBack();
      _canGoForward = await _controller!.canGoForward();
      notifyListeners();
    } catch (e) {
      // 忽略错误
    }
  }

  /// 更新页面标题
  Future<void> _updatePageTitle() async {
    if (_controller == null) return;

    try {
      final String? title = await _browserService.getPageTitle(_controller!);
      if (title != null) {
        _pageTitle = title;
        notifyListeners();
      }
    } catch (e) {
      // 忽略错误
    }
  }

  /// 添加到历史记录
  void _addToHistory(String url) {
    final BrowserHistory historyItem = BrowserHistory(
      url: url,
      title: _pageTitle.isEmpty ? url : _pageTitle,
      timestamp: DateTime.now(),
    );

    _history.insert(0, historyItem);

    // 限制历史记录数量
    if (_history.length > 100) {
      _history.removeLast();
    }
  }

  /// 更新配置
  Future<void> updateConfig(BrowserConfig newConfig) async {
    _config = newConfig;

    // 重新创建WebView控制器
    if (_controller != null) {
      final String currentUrl = _currentUrl;
      await initialize(
        initialUrl: currentUrl.isEmpty ? null : currentUrl,
        config: newConfig,
      );
    }

    notifyListeners();
  }

  /// 切换桌面模式
  Future<void> toggleDesktopMode() async {
    await updateConfig(
      _config.copyWith(enableDesktopMode: !_config.enableDesktopMode),
    );
  }

  /// 切换JavaScript调试
  void toggleJsDebug() {
    _config = _config.copyWith(enableJsDebug: !_config.enableJsDebug);
    notifyListeners();
  }

  /// 切换网络日志
  void toggleNetworkLog() {
    _config = _config.copyWith(enableNetworkLog: !_config.enableNetworkLog);
    notifyListeners();
  }

  /// 切换调试面板
  void toggleDebugPanel() {
    _showDebugPanel = !_showDebugPanel;
    notifyListeners();
  }

  /// 切换调试标签页
  void setDebugTab(String tab) {
    _debugTab = tab;
    notifyListeners();
  }

  /// 清除控制台消息
  void clearConsoleMessages() {
    _consoleMessages.clear();
    notifyListeners();
  }

  /// 清除网络请求记录
  void clearNetworkRequests() {
    _networkRequests.clear();
    notifyListeners();
  }

  /// 清除历史记录
  void clearHistory() {
    _history.clear();
    notifyListeners();
  }

  /// 执行JavaScript
  Future<String?> executeJavaScript(String script) async {
    if (_controller == null) return null;

    try {
      return await _browserService.executeJavaScript(_controller!, script);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// 获取页面HTML源码
  Future<String?> getPageSource() async {
    if (_controller == null) return null;

    try {
      return await _browserService.getPageSource(_controller!);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// 获取并保存Cookie
  Future<void> extractAndSaveCookies() async {
    if (_controller == null || _currentUrl.isEmpty) return;

    try {
      final String? cookies = await _browserService.extractCookies(
        _controller!,
      );
      if (cookies != null && cookies.isNotEmpty) {
        await _browserService.saveCookies(_currentUrl, cookies);
      }
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  /// 清除错误信息
  void clearError() {
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _consoleSubscription?.cancel();
    _networkSubscription?.cancel();
    _browserService.dispose();
    _consoleMessages.clear();
    _networkRequests.clear();
    _history.clear();
    super.dispose();
  }
}
