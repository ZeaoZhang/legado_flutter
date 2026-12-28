import 'dart:async';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'dart:convert';
import 'dart:math' as math;

import 'package:html/dom.dart' as dom;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:charset/charset.dart' show gbk;
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/apis/network/network_response.dart';
import 'package:legado_ios/apis/network/network_service.dart';
import 'package:legado_ios/apis/network/network_service_interface.dart';
import 'package:legado_ios/apis/network/charset_recognizer.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/crypto/symmetric_crypto.dart';
import 'package:legado_ios/services/crypto/digest_utils.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:legado_ios/services/crypto/asymmetric_crypto.dart';
import 'package:legado_ios/services/javascript/start_browser_service.dart';
import 'package:legado_ios/services/script/analyze_by_jsoup.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/services/web/webview_factory.dart';
import 'package:legado_ios/services/web/webview_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/chinese_converter.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:uuid/uuid.dart';

/// Ajax 请求返回模式
enum _AjaxReturnMode {
  /// 仅返回响应体字符串（ajax 方法）
  bodyOnly,

  /// 返回完整 JSON 对象（get/post/put/head 方法）
  fullResponse,
}

/// Legado-compatible JavaScript bridge providing java.* APIs
///
/// This class implements the bridge between JavaScript and Dart, exposing
/// native capabilities to book source JavaScript rules, matching the Android
/// implementation's JsExtensions functionality.
///
/// 支持依赖注入：可通过构造函数注入 [INetworkService] 实现，
/// 用于测试时替换为 MockNetworkService 以实现离线测试。
class JsBridge {
  final INetworkService _networkService;
  final CookieRepository? _cookieRepository;
  final CacheRepository? _cacheRepository;
  final WebViewService _webViewService;
  final StartBrowserService _startBrowserService;
  final RuleAnalyzer _ruleAnalyzer = RuleAnalyzer();
  CancelToken? _activeRequestCancelToken;
  bool allowInteractiveLogin = false;
  Map<String, dynamic> loginSourceContext = const {};
  SourceLoginAttempt? runtimeLoginAttempt;
  NeedsLoginException? blockedLoginRequest;

  bool _allowBrowser(String url) {
    if (allowInteractiveLogin) return true;
    blockedLoginRequest ??= NeedsLoginException(
      bookSourceName:
          (loginSourceContext['bookSourceName'] ??
                  loginSourceContext['sourceName'])
              ?.toString() ??
          '',
      bookSourceUrl:
          (loginSourceContext['bookSourceUrl'] ??
                  loginSourceContext['sourceUrl'])
              ?.toString() ??
          url,
      domain: Uri.tryParse(url)?.host ?? '',
      cookieKey: '',
      loginUrl: url,
      message: '书源请求打开登录网页，请通过换源提示或手动登录完成认证',
    );
    return false;
  }

  static final Map<String, Future<void>> _sourceCacheWrites = {};
  static final Map<String, int> _sourceCacheWriteBlockCounts = {};
  static final Map<String, int> _credentialGenerations = {};
  static final _loginAttemptScope = Object();
  // JS sees its submitted values immediately; the HTTP jar only sees commits.
  final _pendingScriptCookies = <List<app_cookie.CookieData>, String>{};

  static SourceLoginAttempt? get activeLoginAttempt =>
      Zone.current[_loginAttemptScope] as SourceLoginAttempt?;

  static SourceLoginAttempt beginLoginAttempt(String sourceUrl) => (
    sourceUrl: sourceUrl,
    generation: isSourceCacheWriteBlocked(sourceUrl)
        ? -1
        : (_credentialGenerations[sourceUrl] ?? 0),
  );

  static bool acceptsLoginAttempt(SourceLoginAttempt attempt) =>
      !isSourceCacheWriteBlocked(attempt.sourceUrl) &&
      attempt.generation == (_credentialGenerations[attempt.sourceUrl] ?? 0);

  static T withLoginAttempt<T>(SourceLoginAttempt attempt, T Function() run) =>
      runZoned(
        () => app_cookie.CookieManager.withResponseCookieWriter((
          url,
          save,
        ) async {
          final saved = await enqueueLoginWrite(attempt, () async {
            await save(
              (scopes) => registerLoginCookieUrls(
                CacheRepository(),
                attempt.sourceUrl,
                [url],
                scopes: scopes,
              ),
            );
            return true;
          });
          if (!saved) throw StateError('登录已失效，请重试');
        }, run),
        zoneValues: {_loginAttemptScope: attempt},
      );

  static Future<bool> enqueueLoginWrite(
    SourceLoginAttempt attempt,
    Future<bool> Function() write,
  ) async {
    if (!acceptsLoginAttempt(attempt)) return false;
    // Admission and queue insertion happen before the first await, so logout
    // waits for admitted writes and rejects writes from earlier generations.
    late bool result;
    await _enqueueSourceCacheWrite(attempt.sourceUrl, () async {
      result = await write();
    });
    return result;
  }

  static Future<void> registerLoginCookieUrls(
    CacheRepository cache,
    String sourceUrl,
    Iterable<String> newUrls, {
    Iterable<app_cookie.CookieScope> scopes = const [],
  }) async {
    String? sanitize(String raw) {
      final uri = Uri.tryParse(raw);
      if (uri == null ||
          uri.host.isEmpty ||
          (uri.scheme != 'https' && uri.scheme != 'http')) {
        return null;
      }
      return Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.port,
        path: uri.path,
      ).toString();
    }

    final urls = {...newUrls.map(sanitize).nonNulls};
    final identities = scopes.toSet();
    if (urls.isEmpty && identities.isEmpty) return;
    final key = 'loginCookieUrls_$sourceUrl';
    final previous = await cache.getCacheValue(key);
    if (previous != null) {
      try {
        final decoded = jsonDecode(previous);
        if (decoded is List) {
          urls.addAll(decoded.whereType<String>().map(sanitize).nonNulls);
          identities.addAll(decoded.map(_decodeCookieScope).nonNulls);
        }
      } on FormatException {
        // Invalid legacy registry data must not prevent a new login.
      }
    }
    await cache.putCacheValue(
      key,
      jsonEncode([
        ...urls,
        for (final scope in identities) [scope.domain, scope.path, scope.name],
      ]),
    );
  }

  static app_cookie.CookieScope? _decodeCookieScope(dynamic value) =>
      switch (value) {
        [String domain, String path, String name] => (
          domain: domain,
          path: path,
          name: name,
        ),
        _ => null,
      };

  static Set<app_cookie.CookieScope> readLoginCookieScopes(
    List<dynamic> index,
  ) => index.map(_decodeCookieScope).nonNulls.toSet();

  SourceLoginAttempt? get _loginAttempt =>
      runtimeLoginAttempt ?? activeLoginAttempt;

  bool _canWriteCredentials(String sourceUrl) {
    final attempt = _loginAttempt;
    return attempt == null
        ? !isSourceCacheWriteBlocked(sourceUrl)
        : attempt.sourceUrl == sourceUrl && acceptsLoginAttempt(attempt);
  }

  static bool isSourceCacheWriteBlocked(String sourceUrl) =>
      (_sourceCacheWriteBlockCounts[sourceUrl] ?? 0) > 0;

  static Future<void> runSourceCacheWriteBarrier(
    String sourceUrl,
    Future<void> Function() operation,
  ) async {
    _credentialGenerations.update(
      sourceUrl,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    _sourceCacheWriteBlockCounts[sourceUrl] =
        (_sourceCacheWriteBlockCounts[sourceUrl] ?? 0) + 1;
    try {
      await _enqueueSourceCacheWrite(sourceUrl, operation);
    } finally {
      final blockCount = _sourceCacheWriteBlockCounts[sourceUrl] ?? 0;
      if (blockCount <= 1) {
        _sourceCacheWriteBlockCounts.remove(sourceUrl);
      } else {
        _sourceCacheWriteBlockCounts[sourceUrl] = blockCount - 1;
      }
    }
  }

  /// Flushes pending source-variable and login-header persistence writes.
  static Future<void> flushLoginHeaderWrites(String sourceUrl) async {
    while (true) {
      final pending = _sourceCacheWrites[sourceUrl];
      if (pending == null) return;
      try {
        await pending;
      } finally {
        _removeCompletedSourceCacheWrite(sourceUrl, pending);
      }
    }
  }

  static Future<void> _enqueueSourceCacheWrite(
    String sourceUrl,
    Future<void> Function() writeOperation,
  ) {
    final previous = _sourceCacheWrites[sourceUrl] ?? Future<void>.value();
    final write = previous
        .catchError((Object _) {})
        .then((_) => writeOperation());
    _sourceCacheWrites[sourceUrl] = write;
    unawaited(
      write.then<void>(
        (_) => _removeCompletedSourceCacheWrite(sourceUrl, write),
        onError: (Object error, StackTrace stackTrace) {
          _removeCompletedSourceCacheWrite(sourceUrl, write);
        },
      ),
    );
    return write;
  }

  static void _removeCompletedSourceCacheWrite(
    String sourceUrl,
    Future<void> write,
  ) {
    if (identical(_sourceCacheWrites[sourceUrl], write)) {
      _sourceCacheWrites.remove(sourceUrl);
    }
  }

  Future<void> _saveLoginHeader(
    String sourceUrl,
    String header,
    int writeVersion,
  ) {
    final repository = _cacheRepository;
    final headerMap = LenientJsonDecoder.decodeMap(header);
    final cookie = (headerMap?['Cookie'] ?? headerMap?['cookie'])
        ?.toString()
        .trim();
    bool isCurrent() =>
        _sourceLoginHeaderWriteVersions[sourceUrl] == writeVersion;

    final url = _normalizeCookieUrl(sourceUrl);
    final preview = cookie == null || cookie.isEmpty
        ? null
        : _previewScriptCookie(sourceUrl, url, cookie);

    return _enqueueSourceCacheWrite(sourceUrl, () async {
      Future<void> writeHeader() async {
        await repository?.setLoginHeader(sourceUrl, header);
        if (isCurrent()) _sourceLoginHeaderCache[sourceUrl] = header;
      }

      await Future.wait<void>([
        writeHeader(),
        if (cookie != null && cookie.isNotEmpty)
          _commitScriptCookie(sourceUrl, url, cookie, preview),
      ]);
    });
  }

  static void clearLoginHeaderCache(String sourceUrl) {
    _nextWriteVersion(_sourceLoginHeaderWriteVersions, sourceUrl);
    _sourceLoginHeaderCache.remove(sourceUrl);
  }

  static void clearLoginInfoCache(String sourceUrl) {
    final cacheKey = '$sourceUrl\n__loginInfo__';
    _nextWriteVersion(_sourceVariableWriteVersions, cacheKey);
    _sourceKeyValueCache.remove(cacheKey);
  }

  /// Sets the token used by network calls made during the active JS evaluation.
  /// Returns the previous token so the caller can restore nested scopes.
  CancelToken? setActiveRequestCancelToken(CancelToken? cancelToken) {
    final previous = _activeRequestCancelToken;
    _activeRequestCancelToken = cancelToken;
    return previous;
  }

  CancelToken _createLinkedRequestCancelToken() {
    final requestToken = CancelToken();
    final sourceToken = _activeRequestCancelToken;
    if (sourceToken == null) return requestToken;

    if (sourceToken.isCancelled) {
      requestToken.cancel(sourceToken.cancelError);
    } else {
      unawaited(
        sourceToken.whenCancel.then((error) {
          if (!requestToken.isCancelled) requestToken.cancel(error);
        }),
      );
    }
    return requestToken;
  }

  void _throwIfSourceRequestCancelled() {
    final sourceToken = _activeRequestCancelToken;
    if (sourceToken?.isCancelled != true) return;
    throw sourceToken?.cancelError ??
        DioException.requestCancelled(
          requestOptions: RequestOptions(path: ''),
          reason: 'Source request cancelled',
        );
  }

  Future<NetworkResponse> _requestWithCancellation(
    String url, {
    String method = 'GET',
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final cancelToken = _createLinkedRequestCancelToken();
    try {
      return await _networkService
          .request(
            url,
            method: method,
            timeout: timeout,
            cancelToken: cancelToken,
          )
          .timeout(
            timeout,
            onTimeout: () {
              if (!cancelToken.isCancelled) {
                cancelToken.cancel('JavaScript request timeout');
              }
              throw TimeoutException(
                'Request timeout after ${timeout.inSeconds} seconds',
              );
            },
          );
    } finally {
      _throwIfSourceRequestCancelled();
    }
  }

  static final Map<String, String> _sourceVariableConfigCache = {};
  static final Map<String, String> _sourceLoginHeaderCache = {};
  static final Map<String, String> _sourceKeyValueCache = {};
  static final Map<String, int> _sourceLoginHeaderWriteVersions = {};
  static final Map<String, int> _sourceVariableWriteVersions = {};

  static int _nextWriteVersion(Map<String, int> versions, String key) {
    final version = (versions[key] ?? 0) + 1;
    versions[key] = version;
    return version;
  }

  // ============================================================================
  // 变量上下文管理（对齐原版 Legado 架构）
  // 变量存储在 Dart 侧，JS 通过 sendMessage 桥接访问
  // ============================================================================

  /// 变量上下文映射：contextId -> 变量存储引用
  static final Map<String, Map<String, String>> _variableContexts = {};

  /// 注册变量上下文，返回唯一 ID
  static String registerVariableContext(Map<String, String> variables) {
    final contextId = const Uuid().v4();
    _variableContexts[contextId] = variables;
    return contextId;
  }

  /// 注销变量上下文
  static void unregisterVariableContext(String contextId) {
    _variableContexts.remove(contextId);
  }

  /// 处理 java.getString 同步调用
  String _handleGetStringSync(dynamic args) {
    if (args is! List || args.isEmpty) return '';
    try {
      final rule = args[0]?.toString() ?? '';
      var content = args.length > 1 ? args[1] : null;
      final baseUrl = args.length > 2 ? args[2]?.toString() : null;

      if (content is String &&
          (content.contains('<') || !content.trim().startsWith('{'))) {
        try {
          content = html_parser.parse(content).body;
        } catch (_) {}
      }

      final result = _ruleAnalyzer.analyzeSync(rule, content, baseUrl: baseUrl);

      if (result == null) return '';
      if (result is List) {
        return result.isNotEmpty ? result.first.toString() : '';
      }
      return result.toString();
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.warning('[JsBridge] getStringSync error: $e');
      }
      return '';
    }
  }

  /// 处理 java.getStringList 同步调用
  List<String> _handleGetStringListSync(dynamic args) {
    if (args is! List || args.isEmpty) return [];
    try {
      final rule = args[0]?.toString() ?? '';
      var content = args.length > 1 ? args[1] : null;
      final baseUrl = args.length > 2 ? args[2]?.toString() : null;

      if (content is String &&
          (content.contains('<') || !content.trim().startsWith('{'))) {
        try {
          content = html_parser.parse(content).body;
        } catch (_) {}
      }

      final result = _ruleAnalyzer.analyzeSync(rule, content, baseUrl: baseUrl);

      if (result == null) return [];
      if (result is List) return result.map((e) => e.toString()).toList();
      return [result.toString()];
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.warning('[JsBridge] getStringListSync error: $e');
      }
      return [];
    }
  }

  // Child-index paths identify the same node when selected from overlapping
  // roots, without confusing distinct siblings with identical markup.
  List<Map<String, dynamic>> _elementsData(
    Iterable<dom.Element> elements, {
    dom.Element? root,
  }) {
    final paths = <dom.Node, String>{};
    final indexedParents = <dom.Node>{};
    if (root != null) paths[root] = '';
    var treeCount = 0;

    String pathOf(dom.Node node) {
      final parent = node.parentNode;
      if (parent == null) return paths[node] = '${treeCount++}';
      if (indexedParents.add(parent)) {
        final prefix = paths[parent] ?? pathOf(parent);
        final children = parent.children;
        for (var i = 0; i < children.length; i++) {
          final child = children[i];
          if (!identical(child, root)) paths[child] = '$prefix/$i';
        }
      }
      return paths[node]!;
    }

    return [
      for (final element in elements)
        {..._elementData(element), 'path': paths[element] ?? pathOf(element)},
    ];
  }

  static final _jsoupWhitespace = RegExp(r'[\t\n\f\r \u00a0]+');

  String _jsoupText(dom.Element element) {
    // jsoup 1.16.2 block tags plus br (a text boundary, despite being inline).
    const blockTags = {
      'html',
      'head',
      'body',
      'frameset',
      'noscript',
      'meta',
      'link',
      'title',
      'frame',
      'noframes',
      'section',
      'nav',
      'aside',
      'hgroup',
      'header',
      'footer',
      'p',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'ul',
      'ol',
      'pre',
      'div',
      'blockquote',
      'hr',
      'address',
      'figure',
      'figcaption',
      'form',
      'fieldset',
      'ins',
      'del',
      'dl',
      'dt',
      'dd',
      'li',
      'table',
      'caption',
      'thead',
      'tfoot',
      'tbody',
      'colgroup',
      'col',
      'tr',
      'th',
      'td',
      'video',
      'audio',
      'canvas',
      'details',
      'menu',
      'plaintext',
      'template',
      'article',
      'main',
      'svg',
      'math',
      'center',
      'dir',
      'applet',
      'marquee',
      'listing',
      'br',
    };
    final text = StringBuffer();
    var needsSpace = false;

    void append(dom.Node node, bool preserveWhitespace) {
      if (node is dom.Text) {
        final value = node.text;
        if (preserveWhitespace) {
          if (needsSpace && value.isNotEmpty) text.write(' ');
          text.write(value);
          needsSpace = false;
        } else {
          var start = 0;
          for (final match in _jsoupWhitespace.allMatches(value)) {
            if (start < match.start) {
              if (needsSpace) text.write(' ');
              text.write(value.substring(start, match.start));
            }
            needsSpace = text.isNotEmpty;
            start = match.end;
          }
          if (start < value.length) {
            if (needsSpace) text.write(' ');
            text.write(value.substring(start));
            needsSpace = false;
          }
        }
      } else if (node is dom.Element) {
        final tag = node.localName;
        if (tag == 'script' || tag == 'style') return;
        final block = blockTags.contains(tag);
        if (block && text.isNotEmpty) needsSpace = true;
        final preserve =
            preserveWhitespace ||
            tag == 'pre' ||
            tag == 'textarea' ||
            tag == 'title' ||
            tag == 'plaintext';
        for (final child in node.nodes) {
          append(child, preserve);
        }
        if (block && text.isNotEmpty) needsSpace = true;
      }
    }

    append(element, false);
    return text.toString().trim();
  }

  Map<String, dynamic> _elementData(dom.Element element) => {
    'html': element.outerHtml,
    'text': _jsoupText(element),
    'tagName': element.localName ?? '',
    'attrs': element.attributes.map(
      (key, value) => MapEntry(key.toString(), value),
    ),
  };

  /// 处理 java.getElement 同步调用
  dynamic _handleGetElementSync(dynamic args) {
    if (args is! List || args.isEmpty) return null;
    try {
      final rule = args[0]?.toString() ?? '';
      if (rule.isEmpty) return null;
      var content = args.length > 1 ? args[1] : null;
      if (content == null) return null;
      final baseUrl = args.length > 2 ? args[2]?.toString() : null;
      final legacyRegex = rule.trimLeft().startsWith(':');

      if (content is String &&
          (content.contains('<') || !content.trim().startsWith('{'))) {
        try {
          content = html_parser.parse(content).body;
        } catch (_) {}
      }

      if (legacyRegex) {
        return _ruleAnalyzer.analyzeLegacyAllInOneSync(rule, content);
      }

      // Android's HTML branch returns Jsoup Elements even for zero or one hit.
      final result = _ruleAnalyzer.analyzeSync(rule, content, baseUrl: baseUrl);
      if (result is List && result.every((element) => element is dom.Element)) {
        return _elementsData(result.cast<dom.Element>());
      }
      if (result is dom.Element) return _elementsData([result]);
      if (result == null && content is dom.Element) return const [];
      return null;
    } catch (e) {
      return null;
    }
  }

  /// 处理 java.get 调用
  /// 参数格式: [contextId, key]
  static String handleJavaGet(dynamic args) {
    try {
      final List<dynamic> argList = args is String ? jsonDecode(args) : args;
      if (argList.length < 2) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[JsBridge] java_get: invalid args length=${argList.length}',
          );
        }
        return '';
      }
      // 使用 toString() 而非 as String，避免类型错误静默失败
      final contextId = argList[0]?.toString() ?? '';
      final key = argList[1]?.toString() ?? '';

      if (contextId.isEmpty) return '';

      final context = _variableContexts[contextId];
      if (context == null) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[JsBridge] java_get: context not found for id=$contextId',
          );
        }
        return '';
      }
      return context[key] ?? '';
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] java_get error: $e');
      }
      return '';
    }
  }

  /// 处理 java.put 调用
  /// 参数格式: [contextId, key, value]
  static String handleJavaPut(dynamic args) {
    try {
      final List<dynamic> argList = args is String ? jsonDecode(args) : args;
      if (argList.length < 2) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[JsBridge] java_put: invalid args length=${argList.length}',
          );
        }
        return '';
      }
      // 使用 toString() 而非 as String，避免类型错误静默失败
      final contextId = argList[0]?.toString() ?? '';
      final key = argList[1]?.toString() ?? '';
      final value = argList.length > 2 ? argList[2]?.toString() : null;

      if (contextId.isEmpty) return value ?? '';

      final context = _variableContexts[contextId];
      if (context == null) {
        if (kDebugMode) {
          AppLogger.instance.warning(
            '[JsBridge] java_put: context not found for id=$contextId',
          );
        }
        return value ?? '';
      }

      // 对齐原版 Legado: null 值移除键，非 null 值存储
      if (value == null) {
        context.remove(key);
      } else {
        context[key] = value;
      }
      return value ?? '';
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] java_put error: $e');
      }
      return '';
    }
  }

  JsBridge({
    INetworkService? networkService,
    CookieRepository? cookieRepository,
    CacheRepository? cacheRepository,
    WebViewService? webViewService,
    StartBrowserService? startBrowserService,
  }) : _networkService = networkService ?? NetworkService(),
       _cookieRepository = cookieRepository,
       _cacheRepository = cacheRepository,
       _webViewService = webViewService ?? WebViewFactory.instance,
       _startBrowserService =
           startBrowserService ??
           StartBrowserService(
             webViewService: webViewService ?? WebViewFactory.instance,
           );

  /// Handle bridge method calls from JavaScript
  ///
  /// This is the main dispatcher for all java.* API calls
  Future<dynamic> handleCall(String method, dynamic args) async {
    if (kDebugMode) {
      AppLogger.instance.debug('[JsBridge] Method: $method, Args: $args');
    }

    try {
      switch (method) {
        // Network methods
        case 'ajax':
          return await _handleAjax(args);
        case 'get':
          return await _handleGet(args);
        case 'post':
          return await _handlePost(args);
        case 'put':
          return await _handlePut(args);
        case 'head':
          return await _handleHead(args);
        case 'ajaxAll':
          return await _handleAjaxAll(args);

        // Encoding/Decoding methods
        case 'md5':
          return _handleMd5(args);
        case 'base64Encode':
          return _handleBase64Encode(args);
        case 'base64Decode':
          return _handleBase64Decode(args);
        case 'urlEncode':
          return _handleUrlEncode(args);
        case 'urlDecode':
          return _handleUrlDecode(args);
        case 'htmlDecode':
          return _handleHtmlDecode(args);
        case 'htmlEncode':
          return _handleHtmlEncode(args);

        // Extended encoding methods (对齐 legado Android)
        case 'md5Encode':
          return _handleMd5(args);
        case 'md5Encode16':
          return _handleMd5Encode16(args);
        case 'hexEncode':
        case 'hexEncodeToString':
          return _handleHexEncode(args);
        case 'hexDecode':
        case 'hexDecodeToString':
          return _handleHexDecode(args);
        case 'hexDecodeToByteArray':
          return _handleHexDecodeToByteArray(args);
        case 'base64DecodeToByteArray':
          return _handleBase64DecodeToByteArray(args);
        case 'strToBytes':
          return _handleStrToBytes(args);
        case 'bytesToStr':
          return _handleBytesToStr(args);

        // Encoding detection methods (对齐 legado Android)
        case 'getEncode':
          return _handleGetEncode(args);
        case 'getHtmlEncode':
          return _handleGetHtmlEncode(args);

        // Crypto methods (对齐 legado Android)
        case 'createSymmetricCrypto':
          return _handleCreateSymmetricCrypto(args);
        case 'symmetricEncrypt':
          return _handleSymmetricEncrypt(args);
        case 'symmetricDecrypt':
          return _handleSymmetricDecrypt(args);
        case 'digestHex':
          return _handleDigestHex(args);
        case 'digestBase64Str':
          return _handleDigestBase64(args);
        case 'HMacHex':
          return _handleHmacHex(args);
        case 'HMacBase64':
          return _handleHmacBase64(args);

        // Asymmetric crypto methods (对齐 legado Android)
        case 'createAsymmetricCrypto':
          return _handleCreateAsymmetricCrypto(args);
        case 'asymmetricEncrypt':
          return _handleAsymmetricEncrypt(args);
        case 'asymmetricDecrypt':
          return _handleAsymmetricDecrypt(args);
        case 'createSign':
          return _handleCreateSign(args);
        case 'sign':
          return _handleSign(args);
        case 'verifySign':
          return _handleVerifySign(args);

        // Utility methods
        case 'sleep':
          return await _handleSleep(args);
        case 'now':
          return _handleNow(args);
        case 'randomUUID':
          return _handleRandomUUID(args);
        case 'randomInt':
          return _handleRandomInt(args);
        case 'randomDouble':
          return _handleRandomDouble(args);

        // Time formatting methods (对齐 legado Android)
        case 'timeFormat':
          return _handleTimeFormat(args);
        case 'timeFormatUTC':
          return _handleTimeFormatUTC(args);

        // Additional utility methods (对齐 legado Android)
        case 'log':
          return _handleLog(args);
        case 'toast':
          return _handleToast(args);
        case 'longToast':
          return _handleLongToast(args);
        case 'toNumChapter':
          return _handleToNumChapter(args);
        case 'androidId':
          return _handleAndroidId(args);
        case 'deviceID':
          return _handleDeviceID(args);

        // Cookie methods
        case 'getCookie':
          return await _handleGetCookie(args);
        case 'setCookie':
          return await _handleSetCookie(args);
        case 'removeCookie':
          return await _handleRemoveCookie(args);

        // Cache/File methods
        case 'cacheFile':
          return await _handleCacheFile(args);
        case 'downloadFile':
          return await _handleDownloadFile(args);
        case 'importScript':
          return await _handleDownloadFile(args);

        // WebView methods
        case 'webView':
          return await _handleWebView(args);
        case 'webViewGetSource':
          return await _handleWebViewGetSource(args);
        case 'webViewGetOverrideUrl':
          return await _handleWebViewGetOverrideUrl(args);
        case 'startBrowser':
          return await _handleStartBrowser(args);
        case 'startBrowserAwait':
          return await _handleStartBrowserAwait(args);

        // Chinese conversion methods (繁简转换)
        case 't2s':
          return _handleT2s(args);
        case 's2t':
          return _handleS2t(args);

        // Source variable methods (书源变量方法)
        case 'source_getVariable':
          return await _handleSourceGetVariable(args);
        case 'source_setVariable':
          return await _handleSourceSetVariable(args);
        case 'source_getLoginHeader':
          return await _handleSourceGetLoginHeader(args);
        case 'source_putLoginHeader':
          return await _handleSourcePutLoginHeader(args);
        case 'source_put':
          return await _handleSourcePut(args);
        case 'source_get':
          return await _handleSourceGet(args);

        // 规则解析方法（对齐 legado Android java.getElements）
        case 'getElements':
          return await _handleGetElements(args);

        default:
          throw UnsupportedError('Unsupported method: $method');
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] Error in $method: $e');
      }
      rethrow;
    }
  }

  /// 同步处理 JS bridge 调用（用于 sendMessage 需要同步返回值的场景）
  ///
  /// 说明：
  /// - 部分 JS 运行时（特别是 JavaScriptCore）对 `sendMessage` 的返回值是同步的，
  ///   若 Dart 侧返回 Future，则 JS 侧会拿到 `undefined`，导致规则执行失败。
  /// - 仅允许在此处理“纯同步”方法（不做网络/IO/数据库 await）。
  dynamic handleCallSync(String method, dynamic args) {
    if (kDebugMode) {
      AppLogger.instance.debug('[JsBridge] Sync Method: $method, Args: $args');
    }

    switch (method) {
      // Encoding/Decoding methods
      case 'md5':
        return _handleMd5(args);
      case 'base64Encode':
        return _handleBase64Encode(args);
      case 'base64Decode':
        return _handleBase64Decode(args);

      // AnalyzeRule methods (Sync)
      case 'java.getString':
        return _handleGetStringSync(args);
      case 'java.getStringList':
        return _handleGetStringListSync(args);
      case 'java.getElement':
        return _handleGetElementSync(args);

      // Phase 4 methods
      case 'java.getUserAgent':
        return _handleGetUserAgent(args);
      case 'java.refreshTocUrl':
        return _handleRefreshTocUrl(args);
      case 'java.refreshBookUrl':
        return _handleRefreshBookUrl(args);
      case 'java.getStrResponse':
        return _handleGetStrResponse(args);
      case 'java.base64Decoder':
        return _handleBase64Decoder(args);

      case 'urlEncode':
        return _handleUrlEncode(args);
      case 'urlDecode':
        return _handleUrlDecode(args);
      case 'htmlDecode':
        return _handleHtmlDecode(args);
      case 'htmlEncode':
        return _handleHtmlEncode(args);

      // Extended encoding methods
      case 'md5Encode16':
        return _handleMd5Encode16(args);
      case 'hexEncode':
      case 'hexEncodeToString':
        return _handleHexEncode(args);
      case 'hexDecode':
      case 'hexDecodeToString':
        return _handleHexDecode(args);
      case 'hexDecodeToByteArray':
        return _handleHexDecodeToByteArray(args);
      case 'base64DecodeToByteArray':
        return _handleBase64DecodeToByteArray(args);
      case 'strToBytes':
        return _handleStrToBytes(args);
      case 'bytesToStr':
        return _handleBytesToStr(args);

      // Encoding detection methods
      case 'getEncode':
        return _handleGetEncode(args);
      case 'getHtmlEncode':
        return _handleGetHtmlEncode(args);

      // Utility methods
      case 'now':
        return _handleNow(args);
      case 'randomUUID':
        return _handleRandomUUID(args);
      case 'randomInt':
        return _handleRandomInt(args);
      case 'randomDouble':
        return _handleRandomDouble(args);

      // Time formatting methods (对齐 legado Android)
      case 'timeFormat':
        return _handleTimeFormat(args);
      case 'timeFormatUTC':
        return _handleTimeFormatUTC(args);

      // Additional utility methods (对齐 legado Android)
      case 'log':
        return _handleLog(args);
      case 'toast':
        return _handleToast(args);
      case 'longToast':
        return _handleLongToast(args);
      case 'toNumChapter':
        return _handleToNumChapter(args);
      case 'androidId':
        return _handleAndroidId(args);
      case 'deviceID':
        return _handleDeviceID(args);

      // Cookie methods（同步返回，避免 JavaScriptCore 拿到 undefined）
      case 'getCookie':
        return _handleGetCookieSync(args);
      case 'setCookie':
        return _handleSetCookieSync(args);
      case 'removeCookie':
        return _handleRemoveCookieSync(args);

      // Source variable methods. JS 侧会同步调用这些方法，返回 Future 会让
      // JavaScriptCore 构造 Promise 并在后续 runloop 回调中再次 evaluate，容易破坏
      // 长时间搜索中的 JSC heap 状态。
      case 'source_getVariable':
        return _handleSourceGetVariableSync(args);
      case 'source_setVariable':
        return _handleSourceSetVariableSync(args);
      case 'source_getLoginHeader':
        return _handleSourceGetLoginHeaderSync(args);
      case 'source_putLoginHeader':
        return _handleSourcePutLoginHeaderSync(args);
      case 'source_put':
        return _handleSourcePutSync(args);
      case 'source_get':
        return _handleSourceGetSync(args);

      // Crypto methods
      case 'createSymmetricCrypto':
        return _handleCreateSymmetricCrypto(args);
      case 'symmetricEncrypt':
        return _handleSymmetricEncrypt(args);
      case 'symmetricDecrypt':
        return _handleSymmetricDecrypt(args);
      case 'digestHex':
        return _handleDigestHex(args);
      case 'digestBase64Str':
        return _handleDigestBase64(args);
      case 'HMacHex':
        return _handleHmacHex(args);
      case 'HMacBase64':
        return _handleHmacBase64(args);
      case 'aesBase64DecodeToString':
        return _handleAesBase64DecodeToString(args);
      case 'desEncodeToBase64String':
        return _handleDesEncodeToBase64String(args);

      // Asymmetric crypto methods
      case 'createAsymmetricCrypto':
        return _handleCreateAsymmetricCrypto(args);
      case 'asymmetricEncrypt':
        return _handleAsymmetricEncrypt(args);
      case 'asymmetricDecrypt':
        return _handleAsymmetricDecrypt(args);
      case 'createSign':
        return _handleCreateSign(args);
      case 'sign':
        return _handleSign(args);
      case 'verifySign':
        return _handleVerifySign(args);

      // Chinese conversion methods
      case 't2s':
        return _handleT2s(args);
      case 's2t':
        return _handleS2t(args);

      // Java variable bridge methods（对齐原版 Legado 架构）
      case 'java_get':
        return handleJavaGet(args);
      case 'java_put':
        return handleJavaPut(args);
      // 规则解析方法（同步版本，仅用于 JS 侧需要同步返回值的场景）
      case 'getElements':
        return _handleGetElementsSync(args);

      default:
        throw UnsupportedError('Unsupported sync method: $method');
    }
  }

  // Keep JSON objects intact. Going through HTML parsing first strips fields
  // containing markup, and would turn the selected rows into DOM nodes.
  String? _jsonElements(String rule, String content) {
    if (!rule.startsWith(r'$.') &&
        !rule.startsWith(r'$[') &&
        !rule.toLowerCase().startsWith('@json:')) {
      return null;
    }
    final rows = _ruleAnalyzer.analyzeSync(rule, content);
    if (rows == null) return '[]';
    return jsonEncode(rows is List ? rows : [rows]);
  }

  /// 同步版 getElements（供 JS 侧 sendMessage 同步取值）
  ///
  /// 说明：
  /// - 在部分运行时（尤其是 JavaScriptCore）中，Dart async handler 会让 JS 侧拿到 Promise/undefined，
  ///   导致 `JSON.parse(sendMessage(...))` 失败；
  /// - Jsoup.select 只解析 CSS。java.getElements 还支持 JSONPath 和阅读规则。
  String _handleGetElementsSync(dynamic args) {
    if (args is! List || args.length < 2) {
      return '[]';
    }

    final content = args[0]?.toString() ?? '';
    final rule = args[1]?.toString() ?? '';

    if (content.isEmpty || rule.isEmpty) {
      return '[]';
    }

    try {
      final trimmedRule = rule.trim();
      final lowerRule = trimmedRule.toLowerCase();
      final cssRule = lowerRule.startsWith('@css:')
          ? trimmedRule.substring(5).trim()
          : trimmedRule;
      final mode = args.length > 2 ? args[2] : null;
      final cssOnly = mode == 'css' || mode == 'element';
      if (!cssOnly) {
        final rows = _jsonElements(trimmedRule, content);
        if (rows != null) return rows;
      }
      final document = html_parser.parse(content);
      final body = document.body;
      if (body == null) return '[]';

      if (mode == 'element') {
        final tag = args[3];
        final root = tag == 'body'
            ? body
            : tag == 'html'
            ? document.documentElement
            : document.querySelector(tag as String);
        final parent = root?.parentNode;
        if (root == null || parent == null) return '[]';

        bool withinRoot(dom.Element element) {
          for (dom.Node? node = element; node != null; node = node.parentNode) {
            if (identical(node, root)) return true;
          }
          return false;
        }

        final matches = _ruleAnalyzer.querySelectorAllWithJsoupExtensions(
          parent,
          cssRule,
        );
        return jsonEncode(_elementsData(matches.where(withinRoot), root: root));
      }

      if (!cssOnly && trimmedRule.startsWith(':')) {
        final regexElements = _ruleAnalyzer.analyzeLegacyAllInOneSync(
          trimmedRule,
          body,
          allMatches: true,
        );
        return jsonEncode(regexElements ?? []);
      }

      if (lowerRule.startsWith('@xpath:')) {
        return '[]';
      }

      // java.getElements 使用 Legado 规则；Jsoup.select 仍按原生 CSS 查询。
      final Iterable<dom.Element> elements;
      if (!cssOnly &&
          (trimmedRule.startsWith('@@') ||
              trimmedRule.startsWith('id.') ||
              trimmedRule.startsWith('class.') ||
              trimmedRule.startsWith('tag.'))) {
        final nodes = _ruleAnalyzer.analyzeSync(trimmedRule, body);
        if (nodes is dom.Element) {
          elements = [nodes];
        } else if (nodes is List) {
          elements = nodes.whereType<dom.Element>();
        } else {
          return '[]';
        }
      } else {
        elements = _ruleAnalyzer.querySelectorAllWithJsoupExtensions(
          cssOnly ? document : body,
          cssRule,
        );
      }

      return jsonEncode(_elementsData(elements));
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] getElementsSync error: $e');
      }
      return '[]';
    }
  }

  // ============================================================================
  // Cookie Methods (Sync)
  // ============================================================================

  /// 同步读取 Cookie（对齐 Android：cookie.getKey / cookie.getCookie）
  ///
  /// 说明：
  /// - JS 侧大量规则以同步方式调用 cookie.getKey()，在 JavaScriptCore 下若返回 Future 会变成 undefined
  /// - 这里改为读取 [app_cookie.CookieManager] 的内存缓存，保证同步返回
  String _handleGetCookieSync(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('getCookie requires a tag argument');
    }

    final tag = args[0].toString().trim();
    final key = args.length > 1 ? args[1]?.toString().trim() : null;

    if (tag.isEmpty) return '';

    final url = _normalizeCookieUrl(tag);
    final cookieManager = app_cookie.CookieManager();
    final uri = Uri.parse(url);
    final source = _loginAttempt?.sourceUrl;
    final visible = {
      for (final cookie in cookieManager.cookiesForUrl(url))
        cookie.scope: cookie,
    };
    for (final entry in _pendingScriptCookies.entries) {
      if ((source != null && source != entry.value) ||
          isSourceCacheWriteBlocked(entry.value)) {
        continue;
      }
      for (final cookie in entry.key) {
        if (cookie.matches(uri)) visible[cookie.scope] = cookie;
      }
    }
    final cookies = visible.values.toList()
      ..sort((a, b) => b.path.length.compareTo(a.path.length));
    final cookieHeader = cookieManager.limitCookieSize(
      cookies.map((cookie) => cookie.toCookieString()).join('; '),
      maxSize: app_cookie.CookieManager.maxRequestCookieSize,
      preferAuthCookies: true,
    );

    if (key != null && key.isNotEmpty) {
      final cookieMap = cookieManager.cookieToMap(cookieHeader);
      return cookieMap[key] ?? '';
    }

    return cookieHeader;
  }

  List<app_cookie.CookieData> _previewScriptCookie(
    String sourceUrl,
    String url,
    String value,
  ) {
    final preview = app_cookie.CookieManager().previewCookieUpdate(
      url,
      value,
      pending: _pendingScriptCookies.entries
          .where((entry) => entry.value == sourceUrl)
          .expand((entry) => entry.key),
    );
    _pendingScriptCookies[preview] = sourceUrl;
    return preview;
  }

  Future<void> _commitScriptCookie(
    String sourceUrl,
    String url,
    String value,
    List<app_cookie.CookieData>? preview,
  ) async {
    try {
      await app_cookie.CookieManager().replaceCookie(
        url,
        value,
        record: (scopes) => registerLoginCookieUrls(
          _cacheRepository ?? CacheRepository(),
          sourceUrl,
          [url],
          scopes: scopes,
        ),
      );
    } finally {
      _pendingScriptCookies.remove(preview);
    }
  }

  /// 同步写入 Cookie（异步持久化，不阻塞 JS 执行）
  String _handleSetCookieSync(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError('setCookie requires tag and cookie arguments');
    }

    final tag = args[0].toString().trim();
    final cookieString = args[1].toString();
    if (tag.isEmpty || cookieString.isEmpty) return 'ok';

    final url = _normalizeCookieUrl(tag);
    final attempt = _loginAttempt;
    if (attempt != null && !acceptsLoginAttempt(attempt)) return 'ok';

    final Future<void> queued;
    if (attempt == null) {
      queued = Future<void>.sync(
        () => app_cookie.CookieManager().replaceCookieSync(url, cookieString),
      );
    } else {
      final preview = _previewScriptCookie(
        attempt.sourceUrl,
        url,
        cookieString,
      );
      queued = _enqueueSourceCacheWrite(
        attempt.sourceUrl,
        () =>
            _commitScriptCookie(attempt.sourceUrl, url, cookieString, preview),
      );
    }
    unawaited(
      queued.catchError((Object error) {
        AppLogger.instance.warning('[JsBridge] 保存 Cookie 失败: $error');
      }),
    );
    return 'ok';
  }

  /// 同步清理 Cookie（异步持久化，不阻塞 JS 执行）
  String _handleRemoveCookieSync(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('removeCookie requires a URL argument');
    }

    final tag = args[0].toString().trim();
    if (tag.isEmpty) return 'ok';

    final host = _extractHost(tag);
    if (host.isEmpty) return 'ok';

    final cookieManager = app_cookie.CookieManager();
    cookieManager.clearCookiesForDomainSync(host);
    return 'ok';
  }

  /// 将 tag 归一化为可解析的 URL（CookieManager 以 URL -> host 的方式索引）
  String _normalizeCookieUrl(String tagOrUrl) {
    final trimmed = tagOrUrl.trim();
    if (trimmed.isEmpty) return '';

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    // 书源里经常直接传 domain，例如 fanqienovel.com / www.qidian.com
    return 'https://$trimmed';
  }

  /// 从 tag/url 中提取 host
  String _extractHost(String tagOrUrl) {
    final trimmed = tagOrUrl.trim();
    if (trimmed.isEmpty) return '';

    try {
      final uri =
          trimmed.startsWith('http://') || trimmed.startsWith('https://')
          ? Uri.parse(trimmed)
          : Uri.parse('https://$trimmed');
      if (uri.host.isNotEmpty) return uri.host;
    } catch (_) {
      // ignore
    }

    // 兜底：按 / 分割取首段
    return trimmed.replaceAll(RegExp(r'^https?://'), '').split('/').first;
  }

  // ============================================================================
  // Network Methods
  // ============================================================================

  /// Handle ajax call - supports both simple URL and options object
  ///
  /// 返回响应体字符串,与 Android 版 JsExtensions.ajax() 行为一致
  Future<String> _handleAjax(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('ajax requires at least a URL argument');
    }

    final firstArg = args[0];

    // If first arg is a string, treat as simple URL
    if (firstArg is String) {
      final url = firstArg;
      final method = args.length > 1 ? args[1].toString().toUpperCase() : 'GET';
      final headers = args.length > 2 && args[2] is Map
          ? Map<String, dynamic>.from(args[2])
          : <String, dynamic>{};
      final body = args.length > 3 ? args[3] : null;

      return await _executeAjaxRequest(
        url,
        method,
        headers,
        body,
        returnMode: _AjaxReturnMode.bodyOnly,
      );
    }

    // If first arg is a map/object, treat as options
    if (firstArg is Map) {
      final options = Map<String, dynamic>.from(firstArg);
      final url = options['url']?.toString() ?? '';
      final method = (options['method']?.toString() ?? 'GET').toUpperCase();
      final headers = options['headers'] is Map
          ? Map<String, dynamic>.from(options['headers'])
          : <String, dynamic>{};
      final body = options['body'];

      return await _executeAjaxRequest(
        url,
        method,
        headers,
        body,
        returnMode: _AjaxReturnMode.bodyOnly,
      );
    }

    throw ArgumentError(
      'ajax first argument must be URL string or options object',
    );
  }

  Future<String> _handleGet(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('get requires a URL argument');
    }
    return await _executeAjaxRequest(
      args[0].toString(),
      'GET',
      {},
      null,
      returnMode: _AjaxReturnMode.fullResponse,
    );
  }

  Future<String> _handlePost(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('post requires at least a URL argument');
    }
    final url = args[0].toString();
    final body = args.length > 1 ? args[1] : null;
    final headers = args.length > 2 && args[2] is Map
        ? Map<String, dynamic>.from(args[2])
        : <String, dynamic>{};
    return await _executeAjaxRequest(
      url,
      'POST',
      headers,
      body,
      returnMode: _AjaxReturnMode.fullResponse,
    );
  }

  Future<String> _handlePut(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('put requires at least a URL argument');
    }
    final url = args[0].toString();
    final body = args.length > 1 ? args[1] : null;
    final headers = args.length > 2 && args[2] is Map
        ? Map<String, dynamic>.from(args[2])
        : <String, dynamic>{};
    return await _executeAjaxRequest(
      url,
      'PUT',
      headers,
      body,
      returnMode: _AjaxReturnMode.fullResponse,
    );
  }

  Future<String> _handleHead(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('head requires a URL argument');
    }
    return await _executeAjaxRequest(
      args[0].toString(),
      'HEAD',
      {},
      null,
      returnMode: _AjaxReturnMode.fullResponse,
    );
  }

  /// Execute an AJAX request and return response based on returnMode
  ///
  /// - [_AjaxReturnMode.bodyOnly]: 返回响应体字符串（用于 ajax 方法,与 Android 行为一致）
  /// - [_AjaxReturnMode.fullResponse]: 返回完整 JSON 对象（用于 get/post/put/head 方法）
  Future<String> _executeAjaxRequest(
    String url,
    String method,
    Map<String, dynamic> headers,
    dynamic body, {
    _AjaxReturnMode returnMode = _AjaxReturnMode.fullResponse,
    Duration? timeout,
  }) async {
    final startTime = DateTime.now();
    AppLogger.instance.debug('[JsBridge] $method $url');

    try {
      final requestCancelToken = CancelToken();
      final upstreamCancelToken = _activeRequestCancelToken;
      final upstreamCancellation = upstreamCancelToken?.whenCancel.then((e) {
        if (!requestCancelToken.isCancelled) {
          requestCancelToken.cancel(
            e.error?.toString() ?? 'Source request cancelled',
          );
        }
      });
      unawaited(upstreamCancellation ?? Future<void>.value());
      if (upstreamCancelToken?.isCancelled == true &&
          !requestCancelToken.isCancelled) {
        requestCancelToken.cancel('Source request already cancelled');
      }

      final response = await _networkService
          .request(
            url,
            method: method,
            headers: headers,
            data: body,
            timeout: timeout ?? const Duration(seconds: 30),
            cancelToken: requestCancelToken,
          )
          .timeout(
            timeout ?? const Duration(seconds: 30),
            onTimeout: () {
              if (!requestCancelToken.isCancelled) {
                requestCancelToken.cancel('JavaScript request timeout');
              }
              throw TimeoutException(
                'Request timeout after ${timeout?.inSeconds ?? 30} seconds',
              );
            },
          );
      _throwIfSourceRequestCancelled();

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.debug(
        '[JsBridge] $method $url completed in ${duration.inMilliseconds}ms',
      );

      // 根据返回模式决定返回值格式
      if (returnMode == _AjaxReturnMode.bodyOnly) {
        // ajax 方法: 直接返回响应体字符串
        return response.data.toString();
      } else {
        // get/post/put/head 方法: 返回完整 JSON 对象
        // Headers 是 Dio 的 Headers 类型，需要转换为 Map 才能序列化
        final headersMap = <String, String>{};
        response.headers.forEach((name, values) {
          headersMap[name] = values.join(', ');
        });
        final result = {
          'body': response.data,
          'statusCode': response.statusCode,
          'headers': headersMap,
          'url':
              (response.redirectUrls != null &&
                  response.redirectUrls!.isNotEmpty)
              ? response.redirectUrls!.last
              : url,
        };
        return jsonEncode(result);
      }
    } on TimeoutException catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      AppLogger.instance.error('[JsBridge] Request timeout: $url - $e');
      if (returnMode == _AjaxReturnMode.bodyOnly) {
        return 'error: ${e.toString()}';
      } else {
        return jsonEncode({
          'error': e.toString(),
          'statusCode': 408, // Request Timeout
        });
      }
    } catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      AppLogger.instance.error('[JsBridge] $method $url error: $e', e);
      if (returnMode == _AjaxReturnMode.bodyOnly) {
        // ajax 方法错误时返回堆栈信息字符串
        return 'error: ${e.toString()}';
      } else {
        // get/post/put/head 方法错误时返回 JSON
        return jsonEncode({'error': e.toString(), 'statusCode': 500});
      }
    }
  }

  /// Handle ajaxAll - execute multiple AJAX requests concurrently
  ///
  /// 返回 StrResponse 数组格式,与 Android 行为一致
  Future<String> _handleAjaxAll(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('ajaxAll requires an array of URLs');
    }

    final urls = args[0] is List ? List<String>.from(args[0]) : <String>[];
    if (urls.isEmpty) {
      return jsonEncode([]);
    }

    AppLogger.instance.debug('[JsBridge] ajaxAll: ${urls.length} URLs');

    // Execute all requests concurrently with timeout control
    final results = await Future.wait(
      urls.map((url) async {
        try {
          final response = await _requestWithCancellation(url);
          _throwIfSourceRequestCancelled();

          // 返回与 Android StrResponse 一致的格式
          return {
            'body': response.data.toString(),
            'url':
                (response.redirectUrls != null &&
                    response.redirectUrls!.isNotEmpty)
                ? response.redirectUrls!.last
                : url,
          };
        } catch (e) {
          if (_activeRequestCancelToken?.isCancelled == true) rethrow;
          AppLogger.instance.error('[JsBridge] ajaxAll error for $url: $e');
          return {'body': 'error: ${e.toString()}', 'url': url};
        }
      }),
    );

    return jsonEncode(results);
  }

  // ============================================================================
  // Encoding/Decoding Methods
  // ============================================================================

  String _handleMd5(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('md5 requires a string argument');
    }

    final input = args[0].toString();
    final bytes = utf8.encode(input);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  String _handleBase64Encode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('base64Encode requires a string argument');
    }

    final input = args[0].toString();
    final bytes = utf8.encode(input);
    return base64Encode(bytes);
  }

  String _handleBase64Decode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('base64Decode requires a string argument');
    }

    try {
      final input = args[0].toString();
      final bytes = base64Decode(input);
      return utf8.decode(bytes);
    } catch (e) {
      throw ArgumentError('Invalid base64 string: $e');
    }
  }

  String _handleUrlEncode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('urlEncode requires a string argument');
    }

    final input = args[0].toString();
    return Uri.encodeComponent(input);
  }

  String _handleUrlDecode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('urlDecode requires a string argument');
    }

    try {
      final input = args[0].toString();
      return Uri.decodeComponent(input);
    } catch (e) {
      throw ArgumentError('Invalid URL-encoded string: $e');
    }
  }

  String _handleHtmlDecode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('htmlDecode requires a string argument');
    }

    final input = args[0].toString();
    return _decodeHtmlEntities(input);
  }

  String _handleHtmlEncode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('htmlEncode requires a string argument');
    }

    final input = args[0].toString();
    return _encodeHtmlEntities(input);
  }

  /// Decode HTML entities (对齐 legado Android)
  /// 支持命名实体和数字实体 (&#nnnn; 和 &#xnnnn;)
  String _decodeHtmlEntities(String text) {
    var result = text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&copy;', '©')
        .replaceAll('&reg;', '®')
        .replaceAll('&trade;', '™')
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&lsquo;', ''')
        .replaceAll('&rsquo;', ''')
        .replaceAll('&ldquo;', '"')
        .replaceAll('&rdquo;', '"')
        .replaceAll('&hellip;', '…');

    // 处理十进制数字实体 &#nnnn;
    result = result.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      try {
        final code = int.parse(match.group(1)!);
        return String.fromCharCode(code);
      } catch (_) {
        return match.group(0)!;
      }
    });

    // 处理十六进制数字实体 &#xnnnn;
    result = result.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (match) {
      try {
        final code = int.parse(match.group(1)!, radix: 16);
        return String.fromCharCode(code);
      } catch (_) {
        return match.group(0)!;
      }
    });

    return result;
  }

  /// Encode HTML entities (basic implementation)
  String _encodeHtmlEntities(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  // ============================================================================
  // Extended Encoding Methods (对齐 legado Android)
  // ============================================================================

  /// MD5 编码 (16位) - 截取中间16位
  /// 对齐 legado Android: MD5Utils.md5Encode16()
  String _handleMd5Encode16(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('md5Encode16 requires a string argument');
    }

    final fullMd5 = _handleMd5(args);
    // 截取中间16位 (索引8到24)
    return fullMd5.substring(8, 24);
  }

  /// Hex 编码 - 字符串转十六进制
  /// 对齐 legado Android: HexUtil.encodeHexStr()
  String _handleHexEncode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('hexEncode requires a string argument');
    }

    final input = args[0].toString();
    final bytes = utf8.encode(input);
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Hex 解码 - 十六进制转字符串
  /// 对齐 legado Android: HexUtil.decodeHexStr()
  String _handleHexDecode(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('hexDecode requires a string argument');
    }

    try {
      final hex = args[0].toString();
      final bytes = _hexToBytes(hex);
      return utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      throw ArgumentError('Invalid hex string: $e');
    }
  }

  /// Hex 解码到字节数组 - 返回 JSON 数组
  /// 对齐 legado Android: HexUtil.decodeHex()
  String _handleHexDecodeToByteArray(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('hexDecodeToByteArray requires a string argument');
    }

    try {
      final hex = args[0].toString();
      final bytes = _hexToBytes(hex);
      return jsonEncode(bytes);
    } catch (e) {
      throw ArgumentError('Invalid hex string: $e');
    }
  }

  /// Base64 解码到字节数组 - 返回 JSON 数组
  /// 对齐 legado Android: EncoderUtils.base64DecodeToByteArray()
  String _handleBase64DecodeToByteArray(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('base64DecodeToByteArray requires a string argument');
    }

    try {
      final input = args[0].toString();
      // 标准化 Base64 字符串
      final normalized = _normalizeBase64(input);
      final bytes = base64Decode(normalized);
      return jsonEncode(bytes.toList());
    } catch (e) {
      throw ArgumentError('Invalid base64 string: $e');
    }
  }

  /// 字符串转字节数组
  /// 对齐 legado Android: JsExtensions.strToBytes()
  String _handleStrToBytes(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('strToBytes requires a string argument');
    }

    final str = args[0].toString();
    final charset = args.length > 1
        ? args[1].toString().toUpperCase()
        : 'UTF-8';

    List<int> bytes;
    if (charset == 'GBK' || charset == 'GB2312' || charset == 'GB18030') {
      bytes = gbk.encode(str);
    } else {
      bytes = utf8.encode(str);
    }
    return jsonEncode(bytes);
  }

  /// 字节数组转字符串
  /// 对齐 legado Android: JsExtensions.bytesToStr()
  String _handleBytesToStr(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('bytesToStr requires a bytes argument');
    }

    final bytesArg = args[0];
    final charset = args.length > 1
        ? args[1].toString().toUpperCase()
        : 'UTF-8';

    List<int> bytes;
    if (bytesArg is List) {
      bytes = List<int>.from(bytesArg);
    } else if (bytesArg is String) {
      // 支持 JSON 数组字符串
      try {
        bytes = List<int>.from(jsonDecode(bytesArg));
      } catch (_) {
        throw ArgumentError(
          'Invalid bytes argument: expected array or JSON array string',
        );
      }
    } else {
      throw ArgumentError(
        'Invalid bytes argument: expected array or JSON array string',
      );
    }

    if (charset == 'GBK' || charset == 'GB2312' || charset == 'GB18030') {
      return gbk.decode(Uint8List.fromList(bytes), allowMalformed: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// 十六进制字符串转字节数组
  List<int> _hexToBytes(String hex) {
    // 移除可能的空格和换行
    final cleanHex = hex.replaceAll(RegExp(r'\s'), '');

    if (cleanHex.length % 2 != 0) {
      throw ArgumentError('Hex string must have even length');
    }

    final bytes = <int>[];
    for (var i = 0; i < cleanHex.length; i += 2) {
      bytes.add(int.parse(cleanHex.substring(i, i + 2), radix: 16));
    }
    return bytes;
  }

  /// 标准化 Base64 字符串
  String _normalizeBase64(String input) {
    // 移除空白字符
    var normalized = input.replaceAll(RegExp(r'\s'), '');

    // 处理 URL-safe Base64
    normalized = normalized.replaceAll('-', '+').replaceAll('_', '/');

    // 添加缺失的填充
    final remainder = normalized.length % 4;
    if (remainder > 0) {
      normalized += '=' * (4 - remainder);
    }

    return normalized;
  }

  // ============================================================================
  // Encoding Detection Methods (对齐 legado Android)
  // ============================================================================

  /// 检测字节数组的编码
  ///
  /// java.getEncode(bytes) -> 返回检测到的编码名称
  String _handleGetEncode(dynamic args) {
    if (args is! List || args.isEmpty) {
      return 'UTF-8';
    }

    final bytes = _parseBytes(args[0]);
    if (bytes.isEmpty) {
      return 'UTF-8';
    }

    final recognizer = CharsetRecognizer();
    final match = recognizer.detect(Uint8List.fromList(bytes));

    return match?.name ?? 'UTF-8';
  }

  /// 检测 HTML 内容的编码
  ///
  /// java.getHtmlEncode(bytes) -> 返回检测到的编码名称
  /// 优先从 HTML meta 标签中获取，否则使用统计检测
  String _handleGetHtmlEncode(dynamic args) {
    if (args is! List || args.isEmpty) {
      return 'UTF-8';
    }

    final bytes = _parseBytes(args[0]);
    if (bytes.isEmpty) {
      return 'UTF-8';
    }

    final recognizer = CharsetRecognizer();
    return recognizer.getHtmlEncode(Uint8List.fromList(bytes)) ?? 'UTF-8';
  }

  /// 解析字节数组参数
  List<int> _parseBytes(dynamic arg) {
    if (arg is List<int>) {
      return arg;
    }
    if (arg is List) {
      return arg.map((e) => (e as num).toInt()).toList();
    }
    if (arg is String) {
      // 尝试作为 JSON 数组解析
      try {
        final parsed = jsonDecode(arg);
        if (parsed is List) {
          return parsed.map((e) => (e as num).toInt()).toList();
        }
      } catch (_) {}
      // 作为 Base64 解码
      try {
        return base64Decode(_normalizeBase64(arg)).toList();
      } catch (_) {}
      // 作为 Hex 解码
      try {
        return _hexToBytes(arg);
      } catch (_) {}
      // 作为普通字符串
      return utf8.encode(arg);
    }
    return [];
  }

  // ============================================================================
  // Utility Methods
  // ============================================================================

  Future<String> _handleSleep(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('sleep requires a milliseconds argument');
    }

    final ms = args[0] is int ? args[0] : int.tryParse(args[0].toString()) ?? 0;
    await Future.delayed(Duration(milliseconds: ms));
    return 'ok';
  }

  int _handleNow(dynamic args) {
    return DateTime.now().millisecondsSinceEpoch;
  }

  String _handleRandomUUID(dynamic args) {
    return const Uuid().v4();
  }

  int _handleRandomInt(dynamic args) {
    if (args is! List || args.length < 2) {
      // Default range [0, 100)
      return math.Random().nextInt(100);
    }

    final min = args[0] is int
        ? args[0]
        : int.tryParse(args[0].toString()) ?? 0;
    final max = args[1] is int
        ? args[1]
        : int.tryParse(args[1].toString()) ?? 100;

    if (min >= max) {
      throw ArgumentError('min must be less than max');
    }

    return min + math.Random().nextInt(max - min);
  }

  double _handleRandomDouble(dynamic args) {
    return math.Random().nextDouble();
  }

  /// 格式化时间戳（对齐 legado Android JsExtensions.timeFormat）
  ///
  /// 参数: [timestamp, format]
  /// - timestamp: 时间戳（毫秒）
  /// - format: 时间格式字符串（可选，默认 'yyyy-MM-dd HH:mm:ss'）
  ///
  /// 示例: java.timeFormat(1640000000000, 'yyyy-MM-dd HH:mm:ss')
  String _handleTimeFormat(dynamic args) {
    if (args is! List || args.isEmpty) {
      return '';
    }

    // 解析时间戳
    final timestamp = args[0];
    int timestampMs;
    if (timestamp is int) {
      timestampMs = timestamp;
    } else if (timestamp is String) {
      timestampMs = int.tryParse(timestamp) ?? 0;
    } else {
      timestampMs = 0;
    }

    if (timestampMs == 0) return '';

    // 解析格式字符串
    final format = args.length > 1
        ? (args[1]?.toString() ?? 'yyyy-MM-dd HH:mm:ss')
        : 'yyyy-MM-dd HH:mm:ss';

    // 创建 DateTime 对象
    final dateTime = DateTime.fromMillisecondsSinceEpoch(timestampMs);

    // 格式化
    return _formatDateTime(dateTime, format);
  }

  /// 格式化 UTC 时间戳（对齐 legado Android JsExtensions.timeFormatUTC）
  ///
  /// 参数: [timestamp, format, offset]
  /// - timestamp: 时间戳（毫秒）
  /// - format: 时间格式字符串
  /// - offset: 时区偏移（毫秒），例如 UTC+8 = 28800000
  ///
  /// 示例: java.timeFormatUTC(1640000000000, 'yyyy-MM-dd HH:mm:ss', 28800000)
  String _handleTimeFormatUTC(dynamic args) {
    if (args is! List || args.isEmpty) {
      return '';
    }

    // 解析时间戳
    final timestamp = args[0];
    int timestampMs;
    if (timestamp is int) {
      timestampMs = timestamp;
    } else if (timestamp is String) {
      timestampMs = int.tryParse(timestamp) ?? 0;
    } else {
      timestampMs = 0;
    }

    if (timestampMs == 0) return '';

    // 解析格式字符串和时区偏移
    // 解析格式字符串和时区偏移
    final format = args.length > 1
        ? (args[1]?.toString() ?? 'yyyy-MM-dd HH:mm:ss')
        : 'yyyy-MM-dd HH:mm:ss';
    final offsetMs = args.length > 2
        ? (args[2] is int
              ? args[2]
              : int.tryParse(args[2]?.toString() ?? '0') ?? 0)
        : 0;

    // 创建 UTC DateTime 对象并应用时区偏移
    final dateTime = DateTime.fromMillisecondsSinceEpoch(
      timestampMs,
      isUtc: true,
    ).add(Duration(milliseconds: offsetMs));

    // 格式化
    return _formatDateTime(dateTime, format);
  }

  /// 格式化 DateTime 为指定格式的字符串
  ///
  /// 支持的格式占位符（对齐 Android SimpleDateFormat）:
  /// - yyyy: 4位年份
  /// - yy: 2位年份
  /// - MM: 2位月份
  /// - M: 月份（不补零）
  /// - dd: 2位日期
  /// - d: 日期（不补零）
  /// - HH: 2位小时（24小时制）
  /// - H: 小时（24小时制，不补零）
  /// - mm: 2位分钟
  /// - m: 分钟（不补零）
  /// - ss: 2位秒
  /// - s: 秒（不补零）
  /// - SSS: 毫秒
  String _formatDateTime(DateTime dateTime, String format) {
    var result = format;

    // 年份（先处理 yyyy，再处理 yy，避免冲突）
    result = result.replaceAll(
      'yyyy',
      dateTime.year.toString().padLeft(4, '0'),
    );
    result = result.replaceAll(
      'yy',
      (dateTime.year % 100).toString().padLeft(2, '0'),
    );

    // 月份（先处理 MM，再处理 M，避免冲突）
    result = result.replaceAll('MM', dateTime.month.toString().padLeft(2, '0'));
    result = result.replaceAll('M', dateTime.month.toString());

    // 日期（先处理 dd，再处理 d，避免冲突）
    result = result.replaceAll('dd', dateTime.day.toString().padLeft(2, '0'));
    result = result.replaceAll('d', dateTime.day.toString());

    // 小时（先处理 HH，再处理 H，避免冲突）
    result = result.replaceAll('HH', dateTime.hour.toString().padLeft(2, '0'));
    result = result.replaceAll('H', dateTime.hour.toString());

    // 分钟（先处理 mm，再处理 m，避免冲突）
    result = result.replaceAll(
      'mm',
      dateTime.minute.toString().padLeft(2, '0'),
    );
    result = result.replaceAll('m', dateTime.minute.toString());

    // 秒（先处理 ss，再处理 s，避免冲突）
    result = result.replaceAll(
      'ss',
      dateTime.second.toString().padLeft(2, '0'),
    );
    result = result.replaceAll('s', dateTime.second.toString());

    // 毫秒
    result = result.replaceAll(
      'SSS',
      dateTime.millisecond.toString().padLeft(3, '0'),
    );

    return result;
  }

  /// 日志输出（对齐 legado Android JsExtensions.log）
  ///
  /// 参数: [message]
  /// 示例: java.log("调试信息")
  String _handleLog(dynamic args) {
    if (args is! List || args.isEmpty) return '';

    final message = args[0]?.toString() ?? '';
    if (kDebugMode) {
      AppLogger.instance.debug('[BookSource JS] $message');
    }

    return message;
  }

  /// 显示短提示（对齐 legado Android JsExtensions.toast）
  ///
  /// 参数: [message]
  /// 示例: java.toast("提示信息")
  /// 显示短提示（对齐 legado Android JsExtensions.toast）
  ///
  /// 参数: [message]
  /// 示例: java.toast("提示信息")
  String _handleToast(dynamic args) {
    if (args is! List || args.isEmpty) return '';

    final message = args[0]?.toString() ?? '';

    if (kDebugMode) {
      AppLogger.instance.info('[BookSource Toast] $message');
    }

    // 集成 fluttertoast (flutter_easyloading) 包显示实际 Toast
    if (message.isNotEmpty) {
      EasyLoading.showToast(
        message,
        duration: const Duration(seconds: 2),
        toastPosition: EasyLoadingToastPosition.bottom,
      );
    }

    return message;
  }

  /// 显示长提示（对齐 legado Android JsExtensions.longToast）
  ///
  /// 参数: [message]
  /// 示例: java.longToast("长提示信息")
  String _handleLongToast(dynamic args) {
    if (args is! List || args.isEmpty) return '';

    final message = args[0]?.toString() ?? '';

    if (kDebugMode) {
      AppLogger.instance.info('[BookSource LongToast] $message');
    }

    // 集成 fluttertoast 包显示实际 Toast
    if (message.isNotEmpty) {
      EasyLoading.showToast(
        message,
        duration: const Duration(seconds: 4),
        toastPosition: EasyLoadingToastPosition.bottom,
      );
    }

    return message;
  }
  //   msg: message,
  //   toastLength: Toast.LENGTH_LONG,
  //   gravity: ToastGravity.BOTTOM,
  // );

  /// 从章节名提取章节号（对齐 legado Android JsExtensions.toNumChapter）
  ///
  /// 参数: [chapterName]
  /// 示例: java.toNumChapter("第123章 标题") → "123"
  String _handleToNumChapter(dynamic args) {
    if (args is! List || args.isEmpty) return '0';

    final chapterName = args[0]?.toString() ?? '';
    if (chapterName.isEmpty) return '0';

    return (chapterNumberFromTitle(chapterName, allowUnmarked: true) ?? 0)
        .toString();
  }

  /// 获取 Android 设备 ID（对齐 legado Android JsExtensions.androidId）
  ///
  /// iOS 实现：返回设备的 identifierForVendor 或生成的 UUID
  String _handleAndroidId(dynamic args) {
    // iOS 没有 Android ID，返回一个稳定的设备标识
    // 实际应用中应该使用 device_info_plus 包获取 identifierForVendor
    // 这里返回一个固定的占位符
    return 'ios_device_id_placeholder';
  }

  /// 获取设备 ID（对齐 legado Android JsExtensions.deviceID）
  ///
  /// 这是 androidId 的别名
  String _handleDeviceID(dynamic args) {
    return _handleAndroidId(args);
  }

  // ============================================================================
  // Cookie Methods
  // ============================================================================

  Future<String> _handleGetCookie(dynamic args) async {
    if (_cookieRepository == null) {
      return '';
    }

    if (args is! List || args.isEmpty) {
      throw ArgumentError('getCookie requires a tag argument');
    }

    final tag = args[0].toString();
    final key = args.length > 1 ? args[1]?.toString() : null;

    try {
      // Try to get cookie by URL first, fallback to domain search
      final cookie = await _cookieRepository.getCookieByUrl(tag);
      if (cookie != null && cookie.cookie.isNotEmpty) {
        if (key != null) {
          // Parse cookie string and find specific key
          final cookieMap = cookie.cookieMap;
          return cookieMap[key] ?? '';
        } else {
          // Return all cookies as string
          return cookie.cookie;
        }
      }

      // Fallback: search by domain
      final cookies = await _cookieRepository.getCookiesByDomain(tag);
      if (cookies.isNotEmpty) {
        final allCookies = cookies.map((c) => c.cookie).join('; ');
        if (key != null) {
          // Parse and find specific key across all cookies
          for (final c in cookies) {
            final cookieMap = c.cookieMap;
            if (cookieMap.containsKey(key)) {
              return cookieMap[key] ?? '';
            }
          }
          return '';
        } else {
          return allCookies;
        }
      }

      return '';
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] getCookie error: $e');
      }
      return '';
    }
  }

  Future<String> _handleSetCookie(dynamic args) async {
    final attempt = _loginAttempt;
    if (attempt == null && _cookieRepository == null) {
      return 'error: cookie repository not available';
    }

    if (args is! List || args.length < 2) {
      throw ArgumentError('setCookie requires tag and cookie arguments');
    }

    final tag = args[0].toString();
    final cookieString = args[1].toString();

    try {
      if (attempt == null) {
        await _cookieRepository!.mergeCookie(tag, cookieString);
      } else {
        final url = _normalizeCookieUrl(tag);
        await enqueueLoginWrite(attempt, () async {
          await _commitScriptCookie(attempt.sourceUrl, url, cookieString, null);
          return true;
        });
      }
      return 'ok';
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] setCookie error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  Future<String> _handleRemoveCookie(dynamic args) async {
    if (_cookieRepository == null) {
      return 'ok'; // 如果没有cookie仓库，返回成功（无操作）
    }

    if (args is! List || args.isEmpty) {
      throw ArgumentError('removeCookie requires a URL argument');
    }

    final url = args[0].toString();

    try {
      // 删除指定URL的cookie
      await _cookieRepository.deleteCookie(url);
      return 'ok';
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] removeCookie error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  // ============================================================================
  // Cache/File Methods
  // ============================================================================

  Future<String> _handleCacheFile(dynamic args) async {
    if (_cacheRepository == null) {
      return 'error: cache repository not available';
    }

    if (args is! List || args.isEmpty) {
      throw ArgumentError('cacheFile requires a URL argument');
    }

    final url = args[0].toString();
    final saveTime = args.length > 1 && args[1] is int
        ? args[1] as int
        : 3600; // Default 1 hour

    try {
      // Fetch file content
      final response = await _requestWithCancellation(url);
      _throwIfSourceRequestCancelled();
      final content = response.data.toString();

      // Cache it using putCacheValue
      await _cacheRepository.putCacheValue(
        'file:$url',
        content,
        ttl: Duration(seconds: saveTime),
      );

      return content;
    } catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] cacheFile error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  Future<String> _handleDownloadFile(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('downloadFile requires a URL argument');
    }

    final url = args[0].toString();

    try {
      final response = await _requestWithCancellation(url);
      _throwIfSourceRequestCancelled();
      return response.data.toString();
    } catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] downloadFile error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  // ============================================================================
  // WebView Methods
  // ============================================================================

  /// Handle webView call - load content in WebView and execute JavaScript
  Future<String> _handleWebView(dynamic args) async {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'webView requires at least html/url and js arguments',
      );
    }

    final content = args[0]?.toString();
    final js = args[1]?.toString();

    if (content == null || js == null) {
      throw ArgumentError('webView: html/url and js cannot be null');
    }

    try {
      // Determine if content is URL or HTML
      String? html;
      String? url;

      if (content.startsWith('http://') || content.startsWith('https://')) {
        url = content;
      } else {
        html = content;
      }

      // Execute JavaScript in WebView
      final result = await _webViewService.executeJs(
        html: html,
        url: url,
        js: js,
        cancelToken: _activeRequestCancelToken,
      );

      _throwIfSourceRequestCancelled();
      return result ?? '';
    } catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] webView error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  /// Handle startBrowser call (对齐 Android JsExtensions.startBrowser)
  ///
  /// 语义对齐：
  /// - 打开“可见”的应用内浏览器页面（等价 Android WebViewActivity）
  /// - 不阻塞 JS 执行流程（调用后立即返回）
  Future<String> _handleStartBrowser(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('startBrowser requires at least url argument');
    }

    final url = args[0]?.toString() ?? '';
    final title = args.length > 1 ? (args[1]?.toString() ?? '') : '';
    if (url.isEmpty) {
      return '';
    }

    final resolvedUrl = _normalizeStartBrowserUrl(url);
    final uri = Uri.tryParse(resolvedUrl);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return '';
    }

    if (!_allowBrowser(resolvedUrl)) return '';
    try {
      unawaited(
        _startBrowserService.open(
          url: resolvedUrl,
          title: title,
          allowInteractiveLogin: allowInteractiveLogin,
        ),
      );
      return '';
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] startBrowser error: $e');
      }
      return '';
    }
  }

  /// Handle startBrowserAwait call (对齐 Android JsExtensions.startBrowserAwait)
  ///
  /// 返回 JSON 字符串，结构与 HTTP fullResponse 一致，供 JS 侧包装为 StrResponse。
  Future<String> _handleStartBrowserAwait(dynamic args) async {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('startBrowserAwait requires at least url argument');
    }

    final url = args[0]?.toString() ?? '';
    final title = args.length > 1 ? (args[1]?.toString() ?? '') : '';
    final refetchAfterSuccess = args.length > 2
        ? (args[2] == true || args[2]?.toString().toLowerCase() == 'true')
        : true;
    if (url.isEmpty) {
      return jsonEncode({
        'url': '',
        'body': '',
        'statusCode': 0,
        'headers': <String, String>{},
      });
    }

    try {
      final resolvedUrl = _normalizeStartBrowserUrl(url);
      if (!_allowBrowser(resolvedUrl)) {
        return jsonEncode({
          'url': resolvedUrl,
          'body': '',
          'statusCode': 401,
          'headers': <String, String>{},
        });
      }
      final body = await _startBrowserService.openAndAwait(
        url: resolvedUrl,
        title: title,
        refetchAfterSuccess: refetchAfterSuccess,
        allowInteractiveLogin: allowInteractiveLogin,
      );
      return jsonEncode({
        'url': url,
        'body': body,
        'statusCode': 200,
        'headers': <String, String>{},
      });
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] startBrowserAwait error: $e');
      }
      return jsonEncode({
        'url': url,
        'body': '',
        'statusCode': 500,
        'headers': <String, String>{},
      });
    }
  }

  /// 归一化 startBrowser URL（容错无 scheme 场景）
  String _normalizeStartBrowserUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return trimmed;
  }

  /// Handle webViewGetSource call - get page source after JavaScript execution
  Future<String> _handleWebViewGetSource(dynamic args) async {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'webViewGetSource requires at least html/url and js arguments',
      );
    }

    final content = args[0]?.toString();
    final js = args[1]?.toString();
    final sourceRegex = args.length > 2 ? args[2]?.toString() : null;

    if (content == null || js == null) {
      throw ArgumentError('webViewGetSource: html/url and js cannot be null');
    }

    try {
      // Determine if content is URL or HTML
      String? html;
      String? url;

      if (content.startsWith('http://') || content.startsWith('https://')) {
        url = content;
      } else {
        html = content;
      }

      // Get page source after JavaScript execution
      final result = await _webViewService.getSource(
        html: html,
        url: url,
        js: js,
        sourceRegex: sourceRegex,
        cancelToken: _activeRequestCancelToken,
      );

      _throwIfSourceRequestCancelled();
      return result ?? '';
    } catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] webViewGetSource error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  /// Handle webViewGetOverrideUrl call - get redirect URL after JavaScript execution
  Future<String> _handleWebViewGetOverrideUrl(dynamic args) async {
    if (args is! List || args.length < 3) {
      throw ArgumentError(
        'webViewGetOverrideUrl requires html/url, js, and overrideUrlRegex arguments',
      );
    }

    final content = args[0]?.toString();
    final js = args[1]?.toString();
    final overrideUrlRegex = args[2]?.toString();

    if (content == null || js == null || overrideUrlRegex == null) {
      throw ArgumentError(
        'webViewGetOverrideUrl: all arguments cannot be null',
      );
    }

    try {
      // Determine if content is URL or HTML
      String? html;
      String? url;

      if (content.startsWith('http://') || content.startsWith('https://')) {
        url = content;
      } else {
        html = content;
      }

      // Get override URL after JavaScript execution
      final result = await _webViewService.getOverrideUrl(
        html: html,
        url: url,
        js: js,
        overrideUrlRegex: overrideUrlRegex,
        cancelToken: _activeRequestCancelToken,
      );

      _throwIfSourceRequestCancelled();
      return result ?? '';
    } catch (e) {
      if (_activeRequestCancelToken?.isCancelled == true) rethrow;
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] webViewGetOverrideUrl error: $e');
      }
      return 'error: ${e.toString()}';
    }
  }

  // ============================================================================
  // Crypto Methods (对齐 legado Android)
  // ============================================================================

  /// 存储加密实例的 Map (用于持久化加密对象)
  final Map<String, SymmetricCrypto> _cryptoInstances = {};
  int _cryptoIdCounter = 0;

  /// 创建对称加密实例
  /// 对齐 legado Android: java.createSymmetricCrypto(transformation, key, iv)
  /// 返回实例 ID，后续通过 ID 调用加解密
  String _handleCreateSymmetricCrypto(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'createSymmetricCrypto requires transformation and key arguments',
      );
    }

    final transformation = args[0].toString();
    final keyArg = args[1];
    final ivArg = args.length > 2 ? args[2] : null;

    // 解析 key
    Uint8List key;
    if (keyArg is String) {
      key = Uint8List.fromList(utf8.encode(keyArg));
    } else if (keyArg is List) {
      key = Uint8List.fromList(List<int>.from(keyArg));
    } else {
      throw ArgumentError('Key must be string or byte array');
    }

    // 解析 iv
    Uint8List? iv;
    if (ivArg != null) {
      if (ivArg is String) {
        iv = Uint8List.fromList(utf8.encode(ivArg));
      } else if (ivArg is List) {
        iv = Uint8List.fromList(List<int>.from(ivArg));
      }
    }

    // 创建加密实例
    final crypto = SymmetricCrypto(transformation, key, iv);

    // 存储并返回 ID
    final id = 'crypto_${++_cryptoIdCounter}';
    _cryptoInstances[id] = crypto;

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[JsBridge] Created SymmetricCrypto: $id ($transformation)',
      );
    }

    return id;
  }

  /// 对称加密
  /// 对齐 legado Android: SymmetricCryptoAndroid.encryptBase64/encryptHex
  String _handleSymmetricEncrypt(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'symmetricEncrypt requires cryptoId and data arguments',
      );
    }

    final cryptoId = args[0].toString();
    final data = args[1].toString();
    final outputFormat = args.length > 2
        ? args[2].toString().toLowerCase()
        : 'base64';

    final crypto = _cryptoInstances[cryptoId];
    if (crypto == null) {
      throw ArgumentError('Invalid crypto instance ID: $cryptoId');
    }

    try {
      if (outputFormat == 'hex') {
        return crypto.encryptHex(data);
      } else {
        return crypto.encryptBase64(data);
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] symmetricEncrypt error: $e');
      }
      throw ArgumentError('Encryption failed: $e');
    }
  }

  /// 对称解密
  /// 对齐 legado Android: SymmetricCryptoAndroid.decryptStr
  String _handleSymmetricDecrypt(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'symmetricDecrypt requires cryptoId and data arguments',
      );
    }

    final cryptoId = args[0].toString();
    final data = args[1].toString();

    final crypto = _cryptoInstances[cryptoId];
    if (crypto == null) {
      throw ArgumentError('Invalid crypto instance ID: $cryptoId');
    }

    try {
      return crypto.decryptStr(data);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] symmetricDecrypt error: $e');
      }
      throw ArgumentError('Decryption failed: $e');
    }
  }

  /// 摘要哈希 (Hex)
  /// 对齐 legado Android: DigestUtil.digester(algorithm).digestHex(data)
  String _handleDigestHex(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError('digestHex requires data and algorithm arguments');
    }

    final data = args[0].toString();
    final algorithm = args[1].toString();

    try {
      return DigestUtils.digestHex(data, algorithm);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] digestHex error: $e');
      }
      throw ArgumentError('Digest failed: $e');
    }
  }

  /// 摘要哈希 (Base64)
  /// 对齐 legado Android: Base64.encodeToString(DigestUtil.digester(algorithm).digest(data))
  String _handleDigestBase64(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'digestBase64Str requires data and algorithm arguments',
      );
    }

    final data = args[0].toString();
    final algorithm = args[1].toString();

    try {
      return DigestUtils.digestBase64(data, algorithm);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] digestBase64Str error: $e');
      }
      throw ArgumentError('Digest failed: $e');
    }
  }

  /// HMAC (Hex)
  /// 对齐 legado Android: HMac(algorithm, key.toByteArray()).digestHex(data)
  String _handleHmacHex(dynamic args) {
    if (args is! List || args.length < 3) {
      throw ArgumentError('HMacHex requires data, algorithm and key arguments');
    }

    final data = args[0].toString();
    final algorithm = args[1].toString();
    final key = args[2].toString();

    try {
      return DigestUtils.hmacHex(data, algorithm, key);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] HMacHex error: $e');
      }
      throw ArgumentError('HMAC failed: $e');
    }
  }

  /// HMAC (Base64)
  /// 对齐 legado Android: Base64.encodeToString(HMac(algorithm, key.toByteArray()).digest(data))
  String _handleHmacBase64(dynamic args) {
    if (args is! List || args.length < 3) {
      throw ArgumentError(
        'HMacBase64 requires data, algorithm and key arguments',
      );
    }

    final data = args[0].toString();
    final algorithm = args[1].toString();
    final key = args[2].toString();

    try {
      return DigestUtils.hmacBase64(data, algorithm, key);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] HMacBase64 error: $e');
      }
      throw ArgumentError('HMAC failed: $e');
    }
  }

  /// AES Base64 解密为字符串（对齐 legado Android JsEncodeUtils.aesBase64DecodeToString）
  String _handleAesBase64DecodeToString(dynamic args) {
    if (args is! List || args.length < 4) {
      throw ArgumentError(
        'aesBase64DecodeToString requires str, key, transformation, iv arguments',
      );
    }

    final str = args[0].toString();
    final key = args[1].toString();
    final transformation = args[2].toString();
    final iv = args[3].toString();

    final cryptoId = _handleCreateSymmetricCrypto([transformation, key, iv]);
    return _handleSymmetricDecrypt([cryptoId, str]);
  }

  /// DES 加密为 Base64 字符串（对齐 legado Android JsEncodeUtils.desEncodeToBase64String）
  String _handleDesEncodeToBase64String(dynamic args) {
    if (args is! List || args.length < 4) {
      throw ArgumentError(
        'desEncodeToBase64String requires data, key, transformation, iv arguments',
      );
    }

    final data = args[0].toString();
    final key = args[1].toString();
    final transformation = args[2].toString();
    final iv = args[3].toString();

    final cryptoId = _handleCreateSymmetricCrypto([transformation, key, iv]);
    return _handleSymmetricEncrypt([cryptoId, data, 'base64']);
  }

  // ============================================================================
  // Phase 4: Low Priority Methods (Stubs/Simple implementations)
  // ============================================================================

  /// java.getUserAgent(): 返回 User Agent
  String _handleGetUserAgent(dynamic args) {
    // Return a default iOS UserAgent (simulating iPhone/Safari)
    return 'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148';
  }

  /// java.refreshTocUrl(): 刷新目录 URL
  String _handleRefreshTocUrl(dynamic args) {
    return '';
  }

  /// java.refreshBookUrl(): 刷新详情页 URL
  String _handleRefreshBookUrl(dynamic args) {
    return '';
  }

  /// java.getStrResponse(response, charset): 获取响应字符串
  String _handleGetStrResponse(dynamic args) {
    if (args is List && args.isNotEmpty) {
      return args[0]?.toString() ?? '';
    }
    return '';
  }

  /// java.base64Decoder(str): Base64 解码
  String _handleBase64Decoder(dynamic args) {
    return _handleBase64Decode(args);
  }

  // ============================================================================
  // Asymmetric Crypto Methods (对齐 legado Android)
  // ============================================================================

  /// 存储非对称加密实例的 Map
  final Map<String, AsymmetricCrypto> _asymmetricInstances = {};
  final Map<String, Sign> _signInstances = {};
  int _asymmetricIdCounter = 0;
  int _signIdCounter = 0;

  /// 创建非对称加密实例 (RSA)
  /// 对齐 legado Android: java.createAsymmetricCrypto(transformation)
  String _handleCreateAsymmetricCrypto(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError(
        'createAsymmetricCrypto requires transformation argument',
      );
    }

    final transformation = args[0].toString();
    final publicKeyBase64 = args.length > 1 ? args[1]?.toString() : null;
    final privateKeyBase64 = args.length > 2 ? args[2]?.toString() : null;

    final crypto = AsymmetricCrypto.fromBase64(
      transformation,
      publicKeyBase64,
      privateKeyBase64,
    );

    final id = 'asymmetric_${++_asymmetricIdCounter}';
    _asymmetricInstances[id] = crypto;

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[JsBridge] Created AsymmetricCrypto: $id ($transformation)',
      );
    }

    return id;
  }

  /// 非对称加密 (使用公钥)
  String _handleAsymmetricEncrypt(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'asymmetricEncrypt requires cryptoId and data arguments',
      );
    }

    final cryptoId = args[0].toString();
    final data = args[1].toString();
    final outputFormat = args.length > 2
        ? args[2].toString().toLowerCase()
        : 'base64';

    final crypto = _asymmetricInstances[cryptoId];
    if (crypto == null) {
      throw ArgumentError('Invalid asymmetric crypto instance ID: $cryptoId');
    }

    try {
      if (outputFormat == 'hex') {
        return crypto.encryptHex(data);
      } else {
        return crypto.encryptBase64(data);
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] asymmetricEncrypt error: $e');
      }
      throw ArgumentError('Asymmetric encryption failed: $e');
    }
  }

  /// 非对称解密 (使用私钥)
  String _handleAsymmetricDecrypt(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError(
        'asymmetricDecrypt requires cryptoId and data arguments',
      );
    }

    final cryptoId = args[0].toString();
    final data = args[1].toString();

    final crypto = _asymmetricInstances[cryptoId];
    if (crypto == null) {
      throw ArgumentError('Invalid asymmetric crypto instance ID: $cryptoId');
    }

    try {
      return crypto.decryptStr(data);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] asymmetricDecrypt error: $e');
      }
      throw ArgumentError('Asymmetric decryption failed: $e');
    }
  }

  /// 创建签名实例
  /// 对齐 legado Android: java.createSign(algorithm)
  String _handleCreateSign(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('createSign requires algorithm argument');
    }

    final algorithm = args[0].toString();
    final privateKeyBase64 = args.length > 1 ? args[1]?.toString() : null;
    final publicKeyBase64 = args.length > 2 ? args[2]?.toString() : null;

    final sign = Sign.fromBase64(algorithm, privateKeyBase64, publicKeyBase64);

    final id = 'sign_${++_signIdCounter}';
    _signInstances[id] = sign;

    if (kDebugMode) {
      AppLogger.instance.debug('[JsBridge] Created Sign: $id ($algorithm)');
    }

    return id;
  }

  /// 数字签名
  String _handleSign(dynamic args) {
    if (args is! List || args.length < 2) {
      throw ArgumentError('sign requires signId and data arguments');
    }

    final signId = args[0].toString();
    final data = args[1].toString();
    final outputFormat = args.length > 2
        ? args[2].toString().toLowerCase()
        : 'base64';

    final sign = _signInstances[signId];
    if (sign == null) {
      throw ArgumentError('Invalid sign instance ID: $signId');
    }

    try {
      if (outputFormat == 'hex') {
        return sign.signHex(data);
      } else {
        return sign.signBase64(data);
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] sign error: $e');
      }
      throw ArgumentError('Signing failed: $e');
    }
  }

  /// 验证签名
  String _handleVerifySign(dynamic args) {
    if (args is! List || args.length < 3) {
      throw ArgumentError(
        'verifySign requires signId, data and signature arguments',
      );
    }

    final signId = args[0].toString();
    final data = args[1].toString();
    final signature = args[2].toString();

    final sign = _signInstances[signId];
    if (sign == null) {
      throw ArgumentError('Invalid sign instance ID: $signId');
    }

    try {
      final result = sign.verify(data, signature);
      return result.toString();
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] verifySign error: $e');
      }
      throw ArgumentError('Signature verification failed: $e');
    }
  }

  // ============================================================================
  // Chinese Conversion Methods (繁简转换)
  // ============================================================================

  /// 繁体转简体
  /// 对齐 legado Android: StringUtils.t2s()
  String _handleT2s(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('t2s requires a string argument');
    }

    final text = args[0].toString();
    return ChineseConverter.t2s(text);
  }

  /// 简体转繁体
  /// 对齐 legado Android: StringUtils.s2t()
  String _handleS2t(dynamic args) {
    if (args is! List || args.isEmpty) {
      throw ArgumentError('s2t requires a string argument');
    }

    final text = args[0].toString();
    return ChineseConverter.s2t(text);
  }

  // ============================================================================
  // Source Variable Methods (书源变量方法)
  // 对齐 legado Android BaseSource 的变量存储功能
  // ============================================================================

  /// 获取书源变量
  /// args: [sourceKey]
  /// 对齐 legado Android: BaseSource.getVariable()
  /// 注意：这是获取整个源的变量配置（对应 sourceVariable_{sourceKey}）
  Future<String> _handleSourceGetVariable(dynamic args) async {
    if (args is! List || args.isEmpty) {
      return '';
    }

    final sourceKey = args[0]?.toString() ?? '';
    if (sourceKey.isEmpty || _cacheRepository == null) {
      return '';
    }

    try {
      final value = await _cacheRepository.getSourceVariableConfig(sourceKey);
      if (value != null) {
        _sourceVariableConfigCache[sourceKey] = value;
      } else {
        _sourceVariableConfigCache.remove(sourceKey);
      }
      return value ?? '';
    } catch (e) {
      AppLogger.instance.error('[JsBridge] getSourceVariable error: $e');
      return '';
    }
  }

  /// 设置书源变量
  /// args: [sourceKey, value]
  /// 对齐 legado Android: BaseSource.setVariable()
  Future<String> _handleSourceSetVariable(dynamic args) async {
    if (args is! List || args.length < 2) {
      return '';
    }

    final sourceKey = args[0]?.toString() ?? '';
    final value = args[1]?.toString() ?? '';

    if (sourceKey.isEmpty || _cacheRepository == null) {
      return '';
    }

    try {
      await _cacheRepository.setSourceVariableConfig(sourceKey, value);
      _sourceVariableConfigCache[sourceKey] = value;
      return value;
    } catch (e) {
      AppLogger.instance.error('[JsBridge] setSourceVariable error: $e');
      return '';
    }
  }

  /// 获取登录头信息
  /// args: [sourceKey]
  /// 对齐 legado Android: BaseSource.getLoginHeader()
  Future<String> _handleSourceGetLoginHeader(dynamic args) async {
    if (args is! List || args.isEmpty) {
      return '';
    }

    final sourceKey = args[0]?.toString() ?? '';
    final repository = _cacheRepository;
    if (sourceKey.isEmpty || repository == null) {
      return '';
    }

    try {
      var version = _sourceLoginHeaderWriteVersions[sourceKey] ?? 0;
      while (true) {
        await flushLoginHeaderWrites(sourceKey);
        final currentVersion = _sourceLoginHeaderWriteVersions[sourceKey] ?? 0;
        if (currentVersion == version) break;
        version = currentVersion;
      }
      final value = await repository.getLoginHeader(sourceKey);
      if ((_sourceLoginHeaderWriteVersions[sourceKey] ?? 0) != version) {
        return _sourceLoginHeaderCache[sourceKey] ?? '';
      }
      if (value != null) {
        _sourceLoginHeaderCache[sourceKey] = value;
      } else {
        _sourceLoginHeaderCache.remove(sourceKey);
      }
      return value ?? '';
    } catch (e) {
      AppLogger.instance.error('[JsBridge] getLoginHeader error: $e');
      return '';
    }
  }

  /// 保存登录头信息
  /// args: [sourceKey, header]
  /// 对齐 legado Android: BaseSource.putLoginHeader()
  Future<String> _handleSourcePutLoginHeader(dynamic args) async {
    if (args is! List || args.length < 2) {
      return '';
    }

    final sourceKey = args[0]?.toString() ?? '';
    final header = args[1]?.toString() ?? '';

    if (sourceKey.isEmpty || _cacheRepository == null) {
      return '';
    }
    if (!_canWriteCredentials(sourceKey)) return header;

    final writeVersion = _nextWriteVersion(
      _sourceLoginHeaderWriteVersions,
      sourceKey,
    );
    try {
      await _saveLoginHeader(sourceKey, header, writeVersion);

      return header;
    } catch (e) {
      AppLogger.instance.error('[JsBridge] putLoginHeader error: $e');
      return '';
    }
  }

  /// 保存键值对到书源配置
  /// args: [sourceKey, key, value]
  /// 对齐 legado Android: BaseSource.put()
  Future<String> _handleSourcePut(dynamic args) async {
    if (args is! List || args.length < 3) {
      return '';
    }

    final sourceKey = args[0]?.toString() ?? '';
    final key = args[1]?.toString() ?? '';
    final value = args[2]?.toString() ?? '';

    final repository = _cacheRepository;
    if (sourceKey.isEmpty || key.isEmpty || repository == null) {
      return '';
    }
    if (key == '__loginInfo__' && !_canWriteCredentials(sourceKey)) {
      return value;
    }

    final cacheKey = _sourceKeyValueCacheKey(sourceKey, key);
    final writeVersion = _nextWriteVersion(
      _sourceVariableWriteVersions,
      cacheKey,
    );
    try {
      await _enqueueSourceCacheWrite(
        sourceKey,
        () => repository.setSourceVariable(sourceKey, key, value),
      );
      if (_sourceVariableWriteVersions[cacheKey] == writeVersion) {
        _sourceKeyValueCache[cacheKey] = value;
      }
      return value;
    } catch (e) {
      AppLogger.instance.error('[JsBridge] source_put error: $e');
      return '';
    }
  }

  /// 从书源配置获取键值对
  /// args: [sourceKey, key]
  /// 对齐 legado Android: BaseSource.get()
  Future<String> _handleSourceGet(dynamic args) async {
    if (args is! List || args.length < 2) {
      return '';
    }

    final sourceKey = args[0]?.toString() ?? '';
    final key = args[1]?.toString() ?? '';

    final repository = _cacheRepository;
    if (sourceKey.isEmpty || key.isEmpty || repository == null) {
      return '';
    }

    final cacheKey = _sourceKeyValueCacheKey(sourceKey, key);
    try {
      var version = _sourceVariableWriteVersions[cacheKey] ?? 0;
      while (true) {
        await flushLoginHeaderWrites(sourceKey);
        final currentVersion = _sourceVariableWriteVersions[cacheKey] ?? 0;
        if (currentVersion == version) break;
        version = currentVersion;
      }
      final value = await repository.getSourceVariable(sourceKey, key);
      if ((_sourceVariableWriteVersions[cacheKey] ?? 0) != version) {
        return _sourceKeyValueCache[cacheKey] ?? '';
      }
      if (value != null) {
        _sourceKeyValueCache[cacheKey] = value;
      } else {
        _sourceKeyValueCache.remove(cacheKey);
      }
      return value ?? '';
    } catch (e) {
      AppLogger.instance.error('[JsBridge] source_get error: $e');
      return '';
    }
  }

  String _sourceKeyValueCacheKey(String sourceKey, String key) {
    return '$sourceKey\n$key';
  }

  String _handleSourceGetVariableSync(dynamic args) {
    if (args is! List || args.isEmpty) {
      return '';
    }
    final sourceKey = args[0]?.toString() ?? '';
    if (sourceKey.isEmpty) {
      return '';
    }
    return _sourceVariableConfigCache[sourceKey] ?? '';
  }

  String _handleSourceSetVariableSync(dynamic args) {
    if (args is! List || args.length < 2) {
      return '';
    }
    final sourceKey = args[0]?.toString() ?? '';
    final value = args[1]?.toString() ?? '';
    if (sourceKey.isEmpty) {
      return '';
    }
    _sourceVariableConfigCache[sourceKey] = value;
    if (_cacheRepository != null) {
      unawaited(_cacheRepository.setSourceVariableConfig(sourceKey, value));
    }
    return value;
  }

  String _handleSourceGetLoginHeaderSync(dynamic args) {
    if (args is! List || args.isEmpty) {
      return '';
    }
    final sourceKey = args[0]?.toString() ?? '';
    if (sourceKey.isEmpty) {
      return '';
    }
    return _sourceLoginHeaderCache[sourceKey] ?? '';
  }

  String _handleSourcePutLoginHeaderSync(dynamic args) {
    if (args is! List || args.length < 2) {
      return '';
    }
    final sourceKey = args[0]?.toString() ?? '';
    final header = args[1]?.toString() ?? '';
    if (sourceKey.isEmpty) {
      return '';
    }
    if (!_canWriteCredentials(sourceKey)) return header;
    final writeVersion = _nextWriteVersion(
      _sourceLoginHeaderWriteVersions,
      sourceKey,
    );
    _sourceLoginHeaderCache[sourceKey] = header;
    unawaited(
      _saveLoginHeader(sourceKey, header, writeVersion).catchError((
        Object error,
      ) {
        AppLogger.instance.warning('[JsBridge] 保存登录头失败: $error');
      }),
    );

    return header;
  }

  String _handleSourcePutSync(dynamic args) {
    if (args is! List || args.length < 3) {
      return '';
    }
    final sourceKey = args[0]?.toString() ?? '';
    final key = args[1]?.toString() ?? '';
    final value = args[2]?.toString() ?? '';
    if (sourceKey.isEmpty || key.isEmpty) {
      return '';
    }
    if (key == '__loginInfo__' && !_canWriteCredentials(sourceKey)) {
      return value;
    }
    final cacheKey = _sourceKeyValueCacheKey(sourceKey, key);
    _nextWriteVersion(_sourceVariableWriteVersions, cacheKey);
    _sourceKeyValueCache[cacheKey] = value;
    final repository = _cacheRepository;
    if (repository != null) {
      unawaited(
        _enqueueSourceCacheWrite(
          sourceKey,
          () => repository.setSourceVariable(sourceKey, key, value),
        ).catchError((Object error) {
          AppLogger.instance.warning('[JsBridge] source_put保存变量失败: $error');
        }),
      );
    }
    return value;
  }

  String _handleSourceGetSync(dynamic args) {
    if (args is! List || args.length < 2) {
      return '';
    }
    final sourceKey = args[0]?.toString() ?? '';
    final key = args[1]?.toString() ?? '';
    if (sourceKey.isEmpty || key.isEmpty) {
      return '';
    }
    return _sourceKeyValueCache[_sourceKeyValueCacheKey(sourceKey, key)] ?? '';
  }

  // ============================================================================
  // 规则解析方法（对齐 legado Android java.getElements）
  // ============================================================================

  /// 使用规则从 HTML 内容中提取元素列表
  ///
  /// args: [content, rule]
  /// - content: HTML 字符串
  /// - rule: Legado 规则字符串（支持 JSOUP/CSS/XPath/JSONPath 语法）
  ///
  /// 返回 JSON 字符串，包含元素数组，每个元素有 html/text/attrs/tagName 属性
  /// 对齐 legado Android: AnalyzeRule.getElements()
  Future<String> _handleGetElements(dynamic args) async {
    if (args is! List || args.length < 2) {
      return '[]';
    }

    final content = args[0]?.toString() ?? '';
    final rule = args[1]?.toString() ?? '';

    if (content.isEmpty || rule.isEmpty) {
      return '[]';
    }

    try {
      final rows = _jsonElements(rule.trim(), content);
      if (rows != null) return rows;
      // 解析 HTML 内容
      final document = html_parser.parse(content);
      final body = document.body;
      if (body == null) {
        return '[]';
      }

      if (rule.trimLeft().startsWith(':')) {
        final regexElements = _ruleAnalyzer.analyzeLegacyAllInOneSync(
          rule,
          body,
          allMatches: true,
        );
        return jsonEncode(regexElements ?? []);
      }

      // 使用 AnalyzeByJSoup 解析规则
      final analyzer = AnalyzeByJSoup(body);
      final elements = await analyzer.getElements(rule);

      return jsonEncode(elements.map(_elementData).toList());
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[JsBridge] getElements error: $e');
      }
      return '[]';
    }
  }
}
