import 'dart:async';
import 'package:legado_ios/services/javascript/source_login_policy.dart';
import 'package:legado_ios/services/network/cookie_sync_manager.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, OneSequenceGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/js_lib_cache.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';

@visibleForTesting
typedef SourceLoginWebResourceErrorCallback =
    void Function(String description, {bool? isForMainFrame});

@visibleForTesting
typedef SourceLoginWebViewBuilder =
    Widget Function({
      required Uri initialUri,
      required ValueChanged<String> onPageStarted,
      required ValueChanged<String> onPageFinished,
      required SourceLoginWebResourceErrorCallback onWebResourceError,
    });

/// 从 loginUrl 中解析出实际的登录 URL
///
/// loginUrl 可能是：
/// 1. 普通 URL（以 http:// 或 https:// 开头）
/// 2. JavaScript 代码（包含 startBrowserAwait 或 startBrowser 调用）
///
/// 对于 JS 代码，尝试提取其中的 URL 参数
String resolveLoginUrl(String loginUrl, String? baseUrl) {
  final trimmed = loginUrl.trim();

  // 如果已经是有效的 HTTP URL，直接返回
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }

  final loginFunctionMatch = RegExp(
    r'function\s+login\w*\s*\([^)]*\)\s*\{([\s\S]*?)\}',
    multiLine: true,
  ).firstMatch(trimmed);

  final candidateScripts = <String>[
    if (loginFunctionMatch != null) loginFunctionMatch.group(1) ?? '',
    trimmed,
  ];

  for (final script in candidateScripts) {
    final extractedUrl = _extractPreferredBrowserUrl(script);
    if (extractedUrl != null) {
      AppLogger.instance.debug(
        '[resolveLoginUrl] 从 JS 代码中提取到 URL: $extractedUrl',
      );
      return extractedUrl;
    }
  }

  // 如果 loginUrl 是相对路径（以 / 开头，但不是 // 开头），拼接 baseUrl
  if (trimmed.startsWith('/') && !trimmed.startsWith('//') && baseUrl != null) {
    try {
      final uri = Uri.parse(baseUrl.replaceAll('#', '').trim());
      if (uri.hasScheme && uri.host.isNotEmpty) {
        final portPart = uri.hasPort ? ':${uri.port}' : '';
        final resolvedUrl = '${uri.scheme}://${uri.host}$portPart$trimmed';
        AppLogger.instance.debug('[resolveLoginUrl] 拼接相对路径: $resolvedUrl');
        return resolvedUrl;
      }
    } catch (e) {
      // ignore
    }
  }

  // 最后的兜底：使用 baseUrl 域名
  if (baseUrl != null && baseUrl.isNotEmpty) {
    try {
      final uri = Uri.parse(baseUrl.replaceAll('#', '').trim());
      if (uri.hasScheme && uri.host.isNotEmpty) {
        final portPart = uri.hasPort ? ':${uri.port}' : '';
        final fallbackUrl = '${uri.scheme}://${uri.host}$portPart';
        AppLogger.instance.debug(
          '[resolveLoginUrl] 无法解析 loginUrl，使用 baseUrl 域名: $fallbackUrl',
        );
        return fallbackUrl;
      }
    } catch (e) {
      AppLogger.instance.debug('[resolveLoginUrl] 解析 baseUrl 失败: $e');
    }
  }

  final displayLength = trimmed.length > 100 ? 100 : trimmed.length;
  AppLogger.instance.warning(
    '[resolveLoginUrl] 无法解析 loginUrl: ${trimmed.substring(0, displayLength)}...',
  );
  // 返回原始值，让调用方处理错误
  return trimmed;
}

String? _extractPreferredBrowserUrl(String script) {
  if (script.trim().isEmpty) {
    return null;
  }

  final browserCallPattern = RegExp(
    r"""(?:java\.)?startBrowser(?:Await)?\s*\(\s*["'`]?([^"'`\n\r]+)["'`]?""",
    multiLine: true,
  );
  final extractedUrls = <String>[];

  for (final match in browserCallPattern.allMatches(script)) {
    final candidate = match.group(1)?.trim();
    if (candidate == null || candidate.isEmpty) {
      continue;
    }

    final urlMatch = RegExp(r"""https?://[^,\s"'`]+""").firstMatch(candidate);
    final url = urlMatch?.group(0);
    if (url != null && url.isNotEmpty) {
      extractedUrls.add(url);
    }
  }

  if (extractedUrls.isEmpty) {
    return null;
  }

  for (final url in extractedUrls) {
    final lower = url.toLowerCase();
    if (lower.contains('logout') || lower.contains('signout')) {
      continue;
    }
    if (lower.contains('login') ||
        lower.contains('signin') ||
        lower.contains('auth')) {
      return url;
    }
  }

  for (final url in extractedUrls) {
    final lower = url.toLowerCase();
    if (lower.contains('logout') || lower.contains('signout')) {
      continue;
    }
    return url;
  }

  return extractedUrls.first;
}

/// 书源登录页面
class SourceLoginPage extends StatefulWidget {
  final String loginUrl;

  /// 书源的 baseUrl，用于在无法解析 loginUrl 时作为兜底
  final String? baseUrl;

  /// 书源对象（用于显示来源信息与辅助解析）
  final BookSource? source;
  final SourceLoginAttempt? attempt;
  final bool forceWebView;

  /// Allows compatibility routes to persist credentials and return their own result type.
  final Future<void> Function(BuildContext context, SourceLoginResult result)?
  onLoginCompleted;

  @visibleForTesting
  final JsEngine? jsEngineOverride;

  @visibleForTesting
  final CacheRepository? cacheRepositoryOverride;

  @visibleForTesting
  final SourceLoginWebViewBuilder? webViewBuilderOverride;

  @visibleForTesting
  final Future<List<app_cookie.CookieData>> Function(String url)?
  cookieReaderOverride;

  const SourceLoginPage({
    super.key,
    required this.loginUrl,
    this.baseUrl,
    this.source,
    this.attempt,
    this.forceWebView = false,
    this.onLoginCompleted,
    this.jsEngineOverride,
    this.cacheRepositoryOverride,
    this.webViewBuilderOverride,
    this.cookieReaderOverride,
  });

  @override
  State<SourceLoginPage> createState() => _SourceLoginPageState();
}

class _SourceLoginPageState extends State<SourceLoginPage> {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );

  late final JsEngine _jsEngine = widget.jsEngineOverride ?? JsEngine.instance;
  late final CacheRepository _cacheRepository =
      widget.cacheRepositoryOverride ?? CacheRepository();
  late final RuleAnalyzer _ruleAnalyzer = RuleAnalyzer(jsEngine: _jsEngine);
  final HttpClient _httpClient = HttpClient();
  final List<_LegacyLoginUiRow> _legacyRows = [];
  final Map<int, TextEditingController> _inputControllers = {};

  WebViewController? _controller;
  Widget? _webViewOverride;
  bool _isLoading = true;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _isActionLoading = false;
  bool _useLegacyLoginUi = false;
  String? _resolvedUrl;
  final Set<String> _visitedLoginUrls = <String>{};
  final Set<String> _legacyLoginRequestUrls = <String>{};
  SourceLoginAttempt? _loginAttempt;
  String? _errorMessage;
  String? _webViewErrorMessage;
  String? _debugCurrentUrl;
  String? _debugLastError;
  int? _debugCookieLength;
  bool? _debugHasCsrfToken;
  int _debugCompleteAttempts = 0;
  int? _debugLastCompleteCookieLength;

  @override
  void initState() {
    super.initState();
    _loginAttempt = widget.attempt;
    if (_loginAttempt == null && widget.source != null) {
      _loginAttempt = JsBridge.beginLoginAttempt(widget.source!.bookSourceUrl);
    }
    _useLegacyLoginUi = !widget.forceWebView && _initLegacyLoginUiMode();
    if (_useLegacyLoginUi) {
      _loadLegacyLoginInfo();
    } else {
      _initWebViewMode();
    }
  }

  // ignore: unused_element
  bool _initLegacyLoginUiMode() {
    final source = widget.source;
    if (source == null || source.loginUi == null || source.loginUi!.isEmpty) {
      return false;
    }

    final rows = _parseLegacyLoginUi(source.loginUi);
    if (rows.isEmpty) {
      return false;
    }

    _legacyRows
      ..clear()
      ..addAll(rows);

    for (final row in _legacyRows) {
      if (!row.isInput) continue;
      _inputControllers[row.id] = TextEditingController();
    }

    return true;
  }

  // ignore: unused_element
  Future<void> _loadLegacyLoginInfo() async {
    final source = widget.source;
    if (source == null) return;

    try {
      // 优先读取 source.putLoginInfo() 的缓存键
      var rawLoginInfo = await _cacheRepository.getSourceVariable(
        source.bookSourceUrl,
        '__loginInfo__',
      );

      // 兼容历史实现可能使用的 userInfo_ 缓存键
      rawLoginInfo ??= await _cacheRepository.getUserInfo(source.bookSourceUrl);

      final loginInfoMap = LenientJsonDecoder.decodeMap(rawLoginInfo ?? '');
      if (loginInfoMap == null || loginInfoMap.isEmpty) {
        return;
      }

      for (final row in _legacyRows) {
        if (!row.isInput) continue;
        final controller = _inputControllers[row.id];
        if (controller == null) continue;
        final value = loginInfoMap[row.name]?.toString();
        if (value != null && value.isNotEmpty) {
          controller.text = value;
        }
      }

      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      AppLogger.instance.debug('[SourceLoginPage] 加载 loginInfo 失败: $e');
    }
  }

  void _initWebViewMode() {
    _resolvedUrl = resolveLoginUrl(widget.loginUrl, widget.baseUrl);

    if (!_resolvedUrl!.startsWith('http://') &&
        !_resolvedUrl!.startsWith('https://')) {
      _errorMessage =
          '无法解析登录地址：loginUrl 不是有效的 URL，也无法从 JS 代码中提取登录地址。\n\n'
          '原始 loginUrl: ${widget.loginUrl.substring(0, widget.loginUrl.length > 200 ? 200 : widget.loginUrl.length)}...';
      return;
    }

    AppLogger.instance.debug('[SourceLoginPage] 解析后的登录 URL: $_resolvedUrl');

    void onPageStarted(String url) {
      _visitedLoginUrls.add(url);
      if (!mounted) return;
      setState(() {
        _isLoading = true;
        _debugCurrentUrl = url;
        _debugLastError = null;
        _webViewErrorMessage = null;
      });
    }

    void onPageFinished(String url) {
      _visitedLoginUrls.add(url);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _debugCurrentUrl = url;
      });
      unawaited(_preparePageForLogin());
      unawaited(_refreshNavigationState());
      _refreshE2eCookieDiagnostics();
    }

    void onWebResourceError(String description, {bool? isForMainFrame}) {
      AppLogger.instance.debug('WebView error: $description');
      if (!mounted) return;
      if (isForMainFrame == false) {
        setState(() {
          _debugLastError = description;
        });
        return;
      }
      setState(() {
        _isLoading = false;
        _debugLastError = description;
        _webViewErrorMessage = '网页加载失败：$description';
      });
    }

    final webViewBuilderOverride = widget.webViewBuilderOverride;
    if (webViewBuilderOverride != null) {
      _webViewOverride = webViewBuilderOverride(
        initialUri: Uri.parse(_resolvedUrl!),
        onPageStarted: onPageStarted,
        onPageFinished: onPageFinished,
        onWebResourceError: onWebResourceError,
      );
      return;
    }

    final controller = WebViewController();
    _controller = controller;

    unawaited(
      _configureWebView(
        controller,
        onPageStarted: onPageStarted,
        onPageFinished: onPageFinished,
        onWebResourceError: onWebResourceError,
      ),
    );
  }

  Future<void> _configureWebView(
    WebViewController controller, {
    required ValueChanged<String> onPageStarted,
    required ValueChanged<String> onPageFinished,
    required SourceLoginWebResourceErrorCallback onWebResourceError,
  }) async {
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.scheme != 'http' && uri.scheme != 'https') {
              unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
              return NavigationDecision.prevent;
            }
            _visitedLoginUrls.add(request.url);
            return NavigationDecision.navigate;
          },
          onPageStarted: onPageStarted,
          onPageFinished: onPageFinished,
          onWebResourceError: (WebResourceError error) {
            onWebResourceError(
              error.description,
              isForMainFrame: error.isForMainFrame,
            );
          },
        ),
      );
      try {
        await controller.enableZoom(true);
      } catch (_) {
        // The page viewport script below provides zoom support where the
        // platform controller does not expose a native zoom switch.
      }

      // macOS does not implement setBackgroundColor (setOpaque).
      if (!Platform.isMacOS) {
        try {
          await controller.setBackgroundColor(const Color(0x00000000));
        } catch (_) {
          // Background color is cosmetic and must not prevent login navigation.
        }
      }

      final headers = <String, String>{};
      final source = widget.source;
      final sourceUrl = source?.bookSourceUrl.split('\n').first.trim();
      if (source != null &&
          sourceUrl != null &&
          _hasSameOrigin(sourceUrl, _resolvedUrl)) {
        try {
          headers.addAll(
            await SourceAuthHeaderResolver.resolveSourceHeaders(
              sourceUrl: source.bookSourceUrl,
              sourceHeader: source.header,
            ),
          );
        } catch (error) {
          AppLogger.instance.debug(
            '[SourceLoginPage] 读取登录请求头失败，继续打开页面: $error',
          );
        }
      } else if (source != null) {
        AppLogger.instance.debug('[SourceLoginPage] 登录地址跨域，未转发书源认证请求头');
      }

      final uaHeaders = SourceAuthHeaderResolver.parseHeaderString(
        source?.header,
      );
      final userAgent = {...uaHeaders, ...headers}.entries
          .where((entry) => entry.key.toLowerCase() == 'user-agent')
          .map((entry) => entry.value)
          .firstOrNull;
      if (userAgent?.isNotEmpty == true) {
        await controller.setUserAgent(userAgent);
      }
      await CookieSyncManager.instance.applyToWebView(
        _resolvedUrl!,
        preferExisting: true,
      );

      await controller.loadRequest(Uri.parse(_resolvedUrl!), headers: headers);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _webViewErrorMessage = '登录页面初始化失败：$error';
      });
    }
  }

  static const String _loginViewportScript = r'''(() => {
    const ensureZoom = () => {
      if (!document.head) return;
      let viewport = document.querySelector('meta[name="viewport"]');
      if (!viewport) {
        viewport = document.createElement('meta');
        viewport.name = 'viewport';
        document.head.appendChild(viewport);
      }
      const directives = (viewport.content || 'width=device-width, initial-scale=1')
        .split(',')
        .map((part) => part.trim())
        .filter((part) => part && !/^(minimum-scale|maximum-scale|user-scalable)\s*=/i.test(part));
      if (!directives.some((part) => /^width\s*=/i.test(part))) {
        directives.push('width=device-width');
      }
      if (!directives.some((part) => /^initial-scale\s*=/i.test(part))) {
        directives.push('initial-scale=1.0');
      }
      directives.push('minimum-scale=0.5', 'maximum-scale=5.0', 'user-scalable=yes');
      const content = directives.join(', ');
      if (viewport.content !== content) viewport.content = content;
    };
    ensureZoom();
    if (!window.__legadoLoginZoomObserver) {
      window.__legadoLoginZoomObserver = new MutationObserver(ensureZoom);
      window.__legadoLoginZoomObserver.observe(document.head, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['content']
      });
    }
  })();''';

  Future<void> _preparePageForLogin() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.runJavaScript(_loginViewportScript);
    } catch (_) {
      // Some error/interstitial pages block script execution; keep browsing.
    }
  }

  Future<void> _refreshNavigationState() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final canGoBack = await controller.canGoBack();
      final canGoForward = await controller.canGoForward();
      if (!mounted) return;
      setState(() {
        _canGoBack = canGoBack;
        _canGoForward = canGoForward;
      });
    } catch (_) {
      // Navigation controls remain disabled if the platform cannot report state.
    }
  }

  Widget _buildWebViewToolbar() {
    final controller = _controller;
    return SafeArea(
      top: false,
      child: Material(
        elevation: 8,
        color: Theme.of(context).colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
              IconButton(
                tooltip: '后退',
                onPressed: controller != null && _canGoBack
                    ? () => controller.goBack()
                    : null,
                icon: const Icon(Icons.arrow_back),
              ),
              IconButton(
                tooltip: '前进',
                onPressed: controller != null && _canGoForward
                    ? () => controller.goForward()
                    : null,
                icon: const Icon(Icons.arrow_forward),
              ),
              IconButton(
                tooltip: '刷新',
                onPressed: controller == null
                    ? null
                    : () => controller.reload(),
                icon: const Icon(Icons.refresh),
              ),
                ],
              ),
              FilledButton.icon(
                onPressed: _isActionLoading
                    ? null
                    : _handleWebViewLoginComplete,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('保存登录信息'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refreshE2eCookieDiagnostics() async {
    if (!_isE2eMode || !mounted) return;
    try {
      final mergedCookies = await _collectMergedCookies();
      if (!mounted) return;
      setState(() {
        _debugCookieLength = mergedCookies.length;
        _debugHasCsrfToken = mergedCookies.contains('_csrfToken=');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _debugCookieLength = null;
        _debugHasCsrfToken = null;
      });
    }
  }

  Future<void> _retryWebView() async {
    setState(() {
      _isLoading = true;
      _webViewErrorMessage = null;
      _debugLastError = null;
    });

    final controller = _controller;
    if (controller != null) {
      try {
        await controller.reload();
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _debugLastError = error.toString();
          _webViewErrorMessage = '网页重新加载失败：$error';
        });
      }
      return;
    }

    _webViewOverride = null;
    _initWebViewMode();
  }

  @override
  void dispose() {
    for (final controller in _inputControllers.values) {
      controller.dispose();
    }

    final controller = _controller;
    if (controller != null) {
      controller.loadRequest(Uri.parse('about:blank'));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_useLegacyLoginUi) {
      return _buildLegacyLoginPage();
    }

    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('登录')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 64, color: scheme.error),
                const SizedBox(height: 16),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final sourceName = widget.source?.bookSourceName;
    final title = (sourceName != null && sourceName.isNotEmpty)
        ? '登录 - $sourceName'
        : '登录';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Stack(
        children: [
          Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                color: scheme.secondaryContainer,
                child: Text(
                  '可上下滑动、双指缩放网页；完成网页登录后点下方按钮保存。',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              if (_isE2eMode)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  color: scheme.surfaceContainer,
                  child: Text(
                    [
                      'resolved: ${_resolvedUrl ?? '-'}',
                      'current: ${_debugCurrentUrl ?? '-'}',
                      'loading: $_isLoading',
                      'cookieLength: ${_debugCookieLength?.toString() ?? '-'}',
                      'hasCsrfToken: ${_debugHasCsrfToken?.toString() ?? '-'}',
                      'completeAttempts: $_debugCompleteAttempts',
                      'lastCompleteCookieLength: ${_debugLastCompleteCookieLength?.toString() ?? '-'}',
                      if (_debugLastError != null &&
                          _debugLastError!.isNotEmpty)
                        'error: $_debugLastError',
                    ].join('\n'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              if (_isE2eMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                      onPressed: _isActionLoading
                          ? null
                          : _handleWebViewLoginComplete,
                      child: const Text('E2E 完成登录'),
                    ),
                  ),
                ),
              if (_webViewErrorMessage != null)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 56,
                            color: scheme.error,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _webViewErrorMessage!,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          Wrap(
                            spacing: 12,
                            children: [
                              OutlinedButton(
                                onPressed: () => Navigator.maybePop(context),
                                child: const Text('返回'),
                              ),
                              FilledButton(
                                onPressed: _retryWebView,
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_webViewOverride != null)
                Expanded(child: _webViewOverride!)
              else if (_controller != null)
                Expanded(
                  child: WebViewWidget(
                    controller: _controller!,
                    gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                      Factory<EagerGestureRecognizer>(
                        () => EagerGestureRecognizer(),
                      ),
                    },
                  ),
                ),
            ],
          ),
          if (_isLoading)
            const IgnorePointer(
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
      bottomNavigationBar: _webViewErrorMessage == null
          ? _buildWebViewToolbar()
          : null,
    );
  }

  Widget _buildLegacyLoginPage() {
    final sourceName = widget.source?.bookSourceName;
    final title = (sourceName != null && sourceName.isNotEmpty)
        ? '登录 - $sourceName'
        : '登录';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: _isActionLoading ? null : _saveLegacyCredentials,
            child: const Text('保存登录信息'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_legacyRows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text('未找到可用的登录控件配置'),
            ),
          ..._legacyRows.map(_buildLegacyRow),
        ],
      ),
      bottomNavigationBar: _legacyRows.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton.icon(
                  onPressed: _isActionLoading ? null : _handleScriptLogin,
                  icon: _isActionLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login),
                  label: Text(_isActionLoading ? '执行中...' : '执行登录'),
                ),
              ),
            ),
    );
  }

  Widget _buildLegacyRow(_LegacyLoginUiRow row) {
    if (row.isButton) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: _isActionLoading ? null : () => _handleLegacyButton(row),
            child: Text(row.name),
          ),
        ),
      );
    }

    final controller = _inputControllers[row.id];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        obscureText: row.isPassword,
        enabled: !_isActionLoading,
        decoration: InputDecoration(
          labelText: row.name,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Future<void> _handleLegacyButton(_LegacyLoginUiRow row) async {
    final action = row.action?.trim();
    if (action == null || action.isEmpty) {
      return;
    }

    if (_isAbsoluteHttpUrl(action)) {
      final uri = Uri.tryParse(action);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }

    final source = widget.source;
    if (source == null) {
      return;
    }

    final loginData = _collectLoginData();
    final loginJs = _extractLoginJs(source.loginUrl ?? widget.loginUrl);
    if (loginJs.isEmpty) {
      _showMessage('登录脚本为空，无法执行按钮动作');
      return;
    }

    final script =
        '''
var result = ${jsonEncode(loginData)};
if (typeof source !== 'undefined' && source && typeof source.putLoginInfo === 'function') {
  source.putLoginInfo(JSON.stringify(result));
}
$loginJs
$action
''';

    setState(() {
      _isActionLoading = true;
    });
    try {
      _legacyLoginRequestUrls.clear();
      await _runLegacyScript(script: script, loginData: loginData);
      if (!mounted) return;
      if (action == _resolvePrimaryLoginAction()) {
        final result = await _collectLegacyLoginResult();
        if (!mounted) return;
        if (result.hasCredentials) {
          await _completeLogin(result);
        } else {
          _showMessage('登录脚本未读取到 Cookie 或登录头，请检查登录状态。');
        }
      } else {
        _showMessage('操作完成');
      }
    } catch (e) {
      if (!mounted) return;
      AppLogger.instance.error('[SourceLoginPage] 按钮动作执行失败: $e');
      _showMessage('执行失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isActionLoading = false;
        });
      }
    }
  }

  /// Custom buttons can save credentials without invoking login() again.
  Future<void> _saveLegacyCredentials() async {
    if (_isActionLoading) return;
    setState(() => _isActionLoading = true);
    try {
      final result = await _collectLegacyLoginResult();
      if (!mounted) return;
      if (!result.hasCredentials) {
        _showMessage('没有读取到 Cookie 或登录请求头，请先执行登录操作。');
        return;
      }
      await _completeLogin(result);
    } catch (_) {
      if (mounted) _showMessage('保存登录信息失败，请重试。');
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  Future<SourceLoginResult> _collectLegacyLoginResult() async {
    final source = widget.source!;
    final loginHeader = await _readLoginHeaderForSource();
    final headers = _parseLegacyHeaders(loginHeader);
    final hasLoginHeader =
        loginHeader.isNotEmpty && headers?.isNotEmpty == true;
    String? cookieHeader;
    if (headers != null) {
      for (final entry in headers.entries) {
        if (entry.key.toLowerCase() == 'cookie') {
          cookieHeader = entry.value?.toString();
          break;
        }
      }
    }
    final cookieManager = app_cookie.CookieManager();
    await cookieManager.initialize();
    final cookiesByUrl = <String, String>{};
    final cookieDataByUrl = <String, List<app_cookie.CookieData>>{};
    final cookieUrls = <String>{
      source.bookSourceUrl,
      ..._legacyLoginRequestUrls,
    };
    for (final cookieUrl in cookieUrls) {
      final normalizedUrl = _normalizeCookieUrl(cookieUrl);
      final nativeCookies = cookieManager.cookiesForUrl(normalizedUrl);
      if (nativeCookies.isNotEmpty) {
        cookieDataByUrl[normalizedUrl] = nativeCookies;
      }
      final cookies = _parseCookieMap(cookieManager.getCookie(normalizedUrl));
      if (cookies.isNotEmpty) {
        cookiesByUrl[normalizedUrl] = cookies.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join('; ');
      }
    }

    final sourceCookieUrl = _normalizeCookieUrl(source.bookSourceUrl);
    final sourceCookieMap = _parseCookieMap(cookiesByUrl[sourceCookieUrl]);
    if (hasLoginHeader && cookieHeader?.trim().isNotEmpty == true) {
      cookieDataByUrl.remove(sourceCookieUrl);
      sourceCookieMap.addAll(_parseCookieMap(cookieHeader));
      cookiesByUrl[sourceCookieUrl] = sourceCookieMap.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }

    return SourceLoginResult(
      attempt: _loginAttempt,
      cookiesByUrl: cookiesByUrl,
      cookieDataByUrl: cookieDataByUrl,
      hasLoginHeader: hasLoginHeader,
    );
  }

  Future<void> _handleScriptLogin() async {
    final source = widget.source;
    if (source == null) {
      _showMessage('缺少书源上下文，无法执行脚本登录');
      return;
    }

    final loginJs = _extractLoginJs(source.loginUrl ?? widget.loginUrl);
    if (loginJs.isEmpty) {
      _showMessage('登录脚本为空');
      return;
    }

    final loginData = _collectLoginData();
    final loginAction = _resolvePrimaryLoginAction();
    final script =
        '''
var result = ${jsonEncode(loginData)};
if (typeof source !== 'undefined' && source && typeof source.putLoginInfo === 'function') {
  source.putLoginInfo(JSON.stringify(result));
}
$loginJs
if (${jsonEncode(loginAction)} !== '') {
  eval(${jsonEncode(loginAction)});
} else if (typeof login === 'function') {
  login.apply(this);
} else if (typeof Login === 'function') {
  Login.apply(this);
} else {
  throw('Function login/Login not implements!!!');
}
''';

    setState(() {
      _isActionLoading = true;
    });
    try {
      _legacyLoginRequestUrls.clear();
      await _runLegacyScript(script: script, loginData: loginData);
      if (!mounted) return;
      final result = await _collectLegacyLoginResult();
      if (!result.hasCredentials) {
        _showMessage('登录脚本未读取到 Cookie 或登录头，请检查登录状态和书源配置。');
        return;
      }
      if (!mounted) return;
      await _completeLogin(result);
    } catch (e) {
      if (!mounted) return;
      AppLogger.instance.error('[SourceLoginPage] 执行登录脚本失败: $e');
      _showMessage('登录失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isActionLoading = false;
        });
      }
    }
  }

  Future<dynamic> _runLegacyScript({
    required String script,
    required Map<String, String> loginData,
  }) {
    final source = widget.source;
    if (source == null) return Future<dynamic>.value();
    final attempt = JsBridge.beginLoginAttempt(source.bookSourceUrl);
    _loginAttempt = attempt;
    return JsBridge.withLoginAttempt(
      attempt,
      () => SourceLoginPolicy.interactive(
        () => _runLegacyScriptInteractive(script: script, loginData: loginData),
      ),
    );
  }

  Future<dynamic> _runLegacyScriptInteractive({
    required String script,
    required Map<String, String> loginData,
  }) async {
    final source = widget.source;
    if (source == null) return null;

    await _injectJsLibIfNeeded(source, loginData);

    final sourceMap = _buildSourceContext(source);
    final context = <String, dynamic>{
      'source': sourceMap,
      'baseUrl': source.bookSourceUrl,
      'result': loginData,
    };

    if (!_containsSynchronousHttp(script)) {
      return await _jsEngine.evaluateWithContext(
        script,
        context: context,
        isolate: false,
      );
    }

    return await _ruleAnalyzer.analyzeWithTwoPhaseExecution(
      '@js:\n$script',
      loginData,
      baseUrl: source.bookSourceUrl,
      context: context,
      httpExecutor: (url, options) => _executeLegacyHttp(source, url, options),
    );
  }

  bool _containsSynchronousHttp(String script) {
    return RegExp(r'\bjava\s*\.\s*(?:ajax|get|post)\s*\(').hasMatch(script);
  }

  Future<String> _executeLegacyHttp(
    BookSource source,
    String rawUrl,
    Map<String, dynamic>? options,
  ) async {
    final rawUri = Uri.tryParse(rawUrl);
    final baseUri = Uri.tryParse(source.bookSourceUrl);
    final resolvedUrl = rawUri?.hasScheme == true
        ? rawUri.toString()
        : baseUri?.resolve(rawUrl).toString();
    if (resolvedUrl == null ||
        !(resolvedUrl.startsWith('http://') ||
            resolvedUrl.startsWith('https://'))) {
      throw ArgumentError('无效的登录脚本请求地址: $rawUrl');
    }
    _legacyLoginRequestUrls.add(resolvedUrl);

    final method = (options?['method'] ?? 'GET').toString().toUpperCase();
    final headers = <String, dynamic>{};
    final sourceUrl = source.bookSourceUrl.split('\n').first.trim();
    if (_hasSameOrigin(sourceUrl, resolvedUrl)) {
      headers.addAll(
        await SourceAuthHeaderResolver.resolveSourceHeaders(
          sourceUrl: source.bookSourceUrl,
          sourceHeader: source.header,
        ),
      );
    }
    final optionHeaders = _parseLegacyHeaders(options?['headers']);
    if (optionHeaders != null) {
      headers.addAll(optionHeaders);
    }
    final response = await _httpClient.request(
      url: resolvedUrl,
      method: method == 'POST' ? 'POST' : 'GET',
      headers: headers.isEmpty ? null : headers,
      data: options?['body'] ?? options?['data'],
      enableCookieJar: true,
    );
    _legacyLoginRequestUrls.add(response.realUri.toString());
    final body = response.data?.toString() ?? '';
    final api = options?['_legadoApi']?.toString();
    if (api == 'get' || api == 'post') {
      return jsonEncode({
        'body': body,
        'url': response.realUri.toString(),
        'statusCode': response.statusCode ?? 0,
        'headers': response.headers.map,
      });
    }
    return body;
  }

  Map<String, dynamic>? _parseLegacyHeaders(dynamic rawHeaders) {
    if (rawHeaders is Map) {
      return Map<String, dynamic>.from(rawHeaders);
    }
    if (rawHeaders is String && rawHeaders.trim().isNotEmpty) {
      final decoded = LenientJsonDecoder.decodeMap(rawHeaders);
      if (decoded != null) {
        final nested = decoded['headers'];
        return nested is Map
            ? Map<String, dynamic>.from(nested)
            : Map<String, dynamic>.from(decoded);
      }
    }
    return null;
  }

  Future<void> _injectJsLibIfNeeded(
    BookSource source,
    Map<String, String> loginData,
  ) async {
    final jsLibRule = source.jsLib?.trim();
    if (jsLibRule == null || jsLibRule.isEmpty) {
      return;
    }

    try {
      final jsLib = await JsLibCache.instance.load(jsLibRule);
      if (jsLib.trim().isEmpty) {
        return;
      }

      final key =
          'source_login_jslib_${source.bookSourceUrl}_${jsLib.hashCode}';
      await _jsEngine.evaluateGlobalOnce(
        jsLib,
        key: key,
        context: {
          'source': _buildSourceContext(source),
          'baseUrl': source.bookSourceUrl,
          'result': loginData,
        },
      );
    } catch (e) {
      AppLogger.instance.debug('[SourceLoginPage] 注入 jsLib 失败: $e');
    }
  }

  Map<String, dynamic> _buildSourceContext(BookSource source) {
    final sourceMap = source.toRuleJson();
    sourceMap.putIfAbsent('bookSourceUrl', () => source.bookSourceUrl);
    sourceMap.putIfAbsent('bookSourceName', () => source.bookSourceName);
    sourceMap.putIfAbsent('key', () => source.bookSourceUrl);
    sourceMap.putIfAbsent('sourceUrl', () => source.bookSourceUrl);
    return sourceMap;
  }

  Map<String, String> _collectLoginData() {
    final data = <String, String>{};
    for (final row in _legacyRows) {
      if (!row.isInput) continue;
      final controller = _inputControllers[row.id];
      if (controller == null) continue;
      data[row.name] = controller.text;
    }
    return data;
  }

  String _resolvePrimaryLoginAction() {
    for (final row in _legacyRows) {
      if (!row.isButton) continue;
      final action = row.action?.trim();
      if (action == null || action.isEmpty || _isAbsoluteHttpUrl(action)) {
        continue;
      }

      final lowerName = row.name.toLowerCase().replaceAll(RegExp(r'\s'), '');
      final lowerAction = action.toLowerCase();
      if ((lowerName.contains('登录') || lowerName.contains('login')) &&
          !lowerName.contains('登出') &&
          !lowerName.contains('退出') &&
          !lowerAction.contains('logout') &&
          !lowerAction.contains('loginout')) {
        return action;
      }
    }
    return '';
  }

  String _extractLoginJs(String rawLoginUrl) {
    final trimmed = rawLoginUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('@js:')) {
      return trimmed.substring(4).trim();
    }
    if (trimmed.startsWith('<js>') && trimmed.endsWith('</js>')) {
      return trimmed.substring(4, trimmed.length - 5).trim();
    }
    return trimmed;
  }

  Future<String> _readLoginHeaderForSource() async {
    final source = widget.source;
    if (source == null) return '';
    await JsBridge.flushLoginHeaderWrites(source.bookSourceUrl);
    final header = await _cacheRepository.getLoginHeader(source.bookSourceUrl);
    if (header == null || header.trim().isEmpty) {
      return '';
    }

    return header.trim();
  }

  String _normalizeCookieUrl(String sourceUrl) {
    final firstLine = sourceUrl.split('\n').first.trim();
    if (firstLine.isEmpty) {
      return 'https://localhost/';
    }

    Uri? uri;
    try {
      uri = Uri.parse(firstLine);
    } catch (_) {
      uri = null;
    }

    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      try {
        uri = Uri.parse('https://$firstLine');
      } catch (_) {
        return 'https://$firstLine/';
      }
    }

    return uri
        .removeFragment()
        .replace(path: uri.path.isEmpty ? '/' : uri.path)
        .toString();
  }

  bool _isAbsoluteHttpUrl(String value) {
    final lower = value.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  List<_LegacyLoginUiRow> _parseLegacyLoginUi(String? rawLoginUi) {
    if (rawLoginUi == null || rawLoginUi.trim().isEmpty) {
      return const <_LegacyLoginUiRow>[];
    }

    final decoded = LenientJsonDecoder.decodeList(rawLoginUi);
    if (decoded == null || decoded.isEmpty) {
      return const <_LegacyLoginUiRow>[];
    }

    final rows = <_LegacyLoginUiRow>[];
    for (var index = 0; index < decoded.length; index++) {
      final item = decoded[index];
      if (item is! Map) continue;
      final map = item.map((k, v) => MapEntry(k.toString(), v));
      final row = _LegacyLoginUiRow.fromMap(index: index, json: map);
      if (row != null) {
        rows.add(row);
      }
    }
    return rows;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, String> _parseCookieMap(String? rawCookie) {
    final result = <String, String>{};
    if (rawCookie == null || rawCookie.trim().isEmpty) {
      return result;
    }

    final pairs = rawCookie.split(';');
    for (final pair in pairs) {
      final trimmed = pair.trim();
      if (trimmed.isEmpty) continue;
      final index = trimmed.indexOf('=');
      if (index <= 0) continue;
      final key = trimmed.substring(0, index).trim();
      final value = trimmed.substring(index + 1).trim();
      if (key.isEmpty) continue;
      result[key] = value;
    }
    return result;
  }

  String _decodeJavaScriptString(Object value) {
    final raw = value.toString();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is String) return decoded;
    } catch (_) {}
    return raw;
  }

  Future<SourceLoginResult> _collectLoginResult() async {
    final controller = _controller;
    if (controller == null && widget.cookieReaderOverride == null) {
      return const SourceLoginResult();
    }
    String? currentUrl;
    try {
      currentUrl = _decodeJavaScriptString(
        await controller!.runJavaScriptReturningResult('location.href'),
      );
    } catch (_) {}
    final candidates = <String>{
      ..._visitedLoginUrls,
      if (currentUrl?.isNotEmpty == true) currentUrl!,
      if (_resolvedUrl?.isNotEmpty == true) _resolvedUrl!,
      if (widget.baseUrl?.isNotEmpty == true) widget.baseUrl!,
      if (widget.source != null) widget.source!.bookSourceUrl,
    };
    final cookieDataByUrl = <String, List<app_cookie.CookieData>>{};
    final cookiesByUrl = <String, String>{};
    for (final candidate in candidates) {
      final url = _normalizeCookieUrl(candidate);
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.host.isEmpty ||
          (uri.scheme != 'https' && uri.scheme != 'http')) {
        continue;
      }
      final reader =
          widget.cookieReaderOverride ??
          CookieSyncManager.instance.readCookieData;
      final cookies = (await reader(
        url,
      )).where((cookie) => cookie.matches(uri)).toList();
      // An empty snapshot also removes cookies deleted by the website.
      cookieDataByUrl[url] = cookies;
      if (cookies.isNotEmpty) {
        cookiesByUrl[url] = cookies.map((c) => c.toCookieString()).join('; ');
      }
    }
    return SourceLoginResult(
      attempt: _loginAttempt,
      cookiesByUrl: cookiesByUrl,
      cookieDataByUrl: cookieDataByUrl,
      hasLoginHeader:
          widget.source != null &&
          _parseLegacyHeaders(await _readLoginHeaderForSource())?.isNotEmpty ==
              true,
    );
  }

  Future<Map<String, String>> _collectCookiesByUrl() async =>
      (await _collectLoginResult()).cookiesByUrl;

  Future<String> _collectMergedCookies() async {
    final merged = <String, String>{};
    final cookiesByUrl = await _collectCookiesByUrl();
    for (final cookies in cookiesByUrl.values) {
      merged.addAll(_parseCookieMap(cookies));
    }
    return merged.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }

  bool _hasSameOrigin(String? first, String? second) {
    if (first == null || second == null) return false;
    final firstUri = Uri.tryParse(first);
    final secondUri = Uri.tryParse(second);
    return firstUri != null &&
        secondUri != null &&
        firstUri.scheme == secondUri.scheme &&
        firstUri.host == secondUri.host &&
        firstUri.port == secondUri.port;
  }

  Future<void> _completeLogin(SourceLoginResult result) async {
    final attempt = result.attempt;
    if (attempt != null && !JsBridge.acceptsLoginAttempt(attempt)) {
      if (mounted) _showMessage('登录已失效，请重新打开登录页。');
      return;
    }
    final onCompleted = widget.onLoginCompleted;
    if (onCompleted != null) {
      await onCompleted(context, result);
    } else if (mounted) {
      Navigator.pop(context, result);
    }
  }

  Future<void> _handleWebViewLoginComplete() async {
    if (_isActionLoading) return;
    setState(() => _isActionLoading = true);
    try {
      if (mounted && _isE2eMode) {
        setState(() {
          _debugCompleteAttempts += 1;
        });
      }
      AppLogger.instance.debug('[SOURCE_LOGIN][DEBUG] 正在汇总登录 Cookie...');

      if (!mounted) return;
      final loginResult = await _collectLoginResult();
      final cookiesByUrl = loginResult.cookiesByUrl;
      final cleanedCookies = cookiesByUrl.values.join('; ');
      AppLogger.instance.debug(
        '[SOURCE_LOGIN][DEBUG] cookies 长度: ${cleanedCookies.length}',
      );

      if (mounted && _isE2eMode) {
        setState(() {
          _debugLastCompleteCookieLength = cleanedCookies.length;
        });
      }

      if (cleanedCookies.contains('_csrfToken=')) {
        AppLogger.instance.debug(
          '[SOURCE_LOGIN][DEBUG] ✓ cookies 中包含 _csrfToken',
        );
      }

      if (!mounted) return;
      if (!loginResult.hasCredentials) {
        _showMessage('没有读取到 Cookie 或登录请求头。请完成登录后重试。');
        return;
      }
      await _completeLogin(loginResult);
    } catch (e) {
      AppLogger.instance.debug('[SOURCE_LOGIN][DEBUG] 获取 cookies 失败: $e');
      if (!mounted) return;
      _showMessage('读取登录信息失败，请重试。');
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }
}

class _LegacyLoginUiRow {
  final int id;
  final String name;
  final String type;
  final String? action;

  const _LegacyLoginUiRow({
    required this.id,
    required this.name,
    required this.type,
    this.action,
  });

  bool get isText => type == 'text';

  bool get isPassword => type == 'password';

  bool get isButton => type == 'button';

  bool get isInput => isText || isPassword;

  static _LegacyLoginUiRow? fromMap({
    required int index,
    required Map<String, dynamic> json,
  }) {
    final name = json['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;

    var type = (json['type']?.toString().trim().toLowerCase() ?? 'text');
    final action = json['action']?.toString();

    if (type != 'text' && type != 'password' && type != 'button') {
      type = (action != null && action.trim().isNotEmpty) ? 'button' : 'text';
    }

    return _LegacyLoginUiRow(
      id: index + 1000,
      name: name,
      type: type,
      action: action,
    );
  }
}
