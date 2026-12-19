import 'dart:convert';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'dart:developer' as developer;
import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/web/webview_factory.dart';
import 'package:legado_ios/services/web/webview_concurrency_controller.dart';

/// 防爬/验证页检测结果
enum AntiBotDetectionResult {
  /// 正常页面，无需处理
  normalPage,

  /// Cloudflare 挑战页
  cloudflareChallenge,

  /// 需要登录验证
  loginRequired,

  /// 空白探针页
  probePage,

  /// 页面需要 JavaScript 渲染（HTTP 直连拿到的是占位/降级内容）
  ///
  /// 典型特征：HTML 中出现大量 `href=""` / `src=""` 之类的空属性，
  /// 真实内容在页面 JS 执行后才会被填充。
  jsRequired,

  /// 未知类型（可能需要进一步分析）
  unknown,
}

/// 反爬处理结果
class AntiBotHandleResult {
  /// 最终的响应
  final NetworkStrResponse response;

  /// 是否经过了 AntiBot 处理
  final bool wasProcessed;

  /// 检测到的防爬类型
  final AntiBotDetectionResult detectionResult;

  /// 检测理由（包含检测到的具体信号）
  final String? detectionReason;

  /// 是否触发了 WebView 验证
  final bool webViewTriggered;

  /// 处理过程中的错误信息（如有）
  final String? error;

  AntiBotHandleResult({
    required this.response,
    this.wasProcessed = false,
    this.detectionResult = AntiBotDetectionResult.normalPage,
    this.detectionReason,
    this.webViewTriggered = false,
    this.error,
  });
}

/// 书源反爬处理器
///
/// 负责：
/// - 检测响应是否为防爬/验证页
/// - 执行 loginCheckJs
/// - 调用 WebView 验证
/// - Cookie 回写与二次请求
///
/// [PHASE: add-explore-anti-bot-support] AntiBot 检测与 loginCheckJs 管道
class BookSourceAntiBotHandler {
  static final BookSourceAntiBotHandler _instance =
      BookSourceAntiBotHandler._internal();
  static BookSourceAntiBotHandler get instance => _instance;

  final HttpClient _httpClient;
  final RuleJsExecutor _jsExecutor;

  BookSourceAntiBotHandler._internal()
    : _httpClient = HttpClient(),
      _jsExecutor = RuleJsExecutor.instance;

  /// Cloudflare 挑战页关键字（需要组合判断，单个关键字可能误判）
  /// 分为两组：标识符 + 挑战特征，需要同时匹配才能确认
  static const List<String> _cloudflareIdentifiers = [
    '_cf_chl_opt',
    'cf-browser-verification',
    'cf-turnstile',
    'cloudflare',
    '__cf_bm', // Cloudflare bot management cookie
  ];

  static const List<String> _challengeMarkers = [
    'just a moment',
    'checking your browser',
    'ddos protection',
    'challenge-platform',
    'challenge-running',
    'please wait while we verify',
    '正在验证您的浏览器',
    '请稍候',
  ];

  /// 验证码服务关键字（需要组合判断）
  static const List<String> _captchaKeywords = [
    'hcaptcha',
    'h-captcha',
    'turnstile',
    'recaptcha',
    'geetest', // 极验
    'verify.baidu.com',
    'captcha',
  ];

  /// 登录验证页关键字（需要配合页面结构判断）
  static const List<String> _loginKeywords = [
    '请登录',
    '用户登录',
    '登录后',
    '需要登录',
    '请先登录',
    '登录账号',
    'please login',
    'sign in to continue',
  ];

  /// 探针页关键字
  static const List<String> _probeKeywords = [
    'probe.js',
    'challenge.js',
    'acw_sc__v2', // 某些 WAF 的验证脚本
    'acw_sc__v3',
    '_jsl_clearance', // 加速乐
  ];

  /// WAF 服务提供商标识（需要组合判断）
  /// [P0-3] 扩展 WAF 检测覆盖
  static const List<String> _wafIdentifiers = [
    'akamai_', // Akamai
    'sucuri', // Sucuri
    'incapsula', // Imperva Incapsula
    '360wzws', // 360 网站卫士
    'baiduyunjiasu', // 百度云加速
    'yunsuo', // 云锁
    'qianxin', // 奇安信
    'safedog', // 安全狗
    'jiasule', // 加速乐
    'yundun', // 云盾
    'aliyun-waf', // 阿里云 WAF
    'tencent-waf', // 腾讯云 WAF
  ];

  /// 空内容页面标记
  /// [P0-3] 检测空白/极简 HTML 页面
  static const List<String> _emptyPageMarkers = [
    '<html></html>',
    '<html><head></head><body></body></html>',
    '<!doctype html><html><head></head><body></body></html>',
  ];

  /// JavaScript 验证标记
  /// [P0-3] 检测需要 JS 执行的验证页面
  static const List<String> _jsVerifyMarkers = [
    'navigator.webdriver',
    'window.__phantomas',
    'window.callPhantom',
    'headless',
    'selenium',
    'webdriver',
  ];

  /// [P0-4] 检测“需要 JS 渲染”的占位页面
  ///
  /// 一些站点会在 HTTP 响应中返回“可见但不可用”的降级 HTML：
  /// - 列表/标题等文本存在
  /// - 但关键链接/图片等属性为空（例如 `href=""`、`src=""`）
  /// 真实链接由外部 JS 在浏览器环境中动态填充，导致纯 HTTP 解析永远得不到 bookUrl。
  ///
  /// 这种场景不一定是传统 WAF/验证码拦截页，但同样需要升级到 WebView 才能获取完整 DOM。
  bool _isLikelyJsRenderedPlaceholderPage(String body) {
    // 快速排除：非 HTML 或没有明显空属性信号
    final lower = body.toLowerCase();
    final hasHtml = lower.contains('<html') || lower.contains('<!doctype html');
    if (!hasHtml) return false;

    final hasEmptyAttrSignal =
        lower.contains('href=""') ||
        lower.contains("href=''") ||
        lower.contains('src=""') ||
        lower.contains("src=''");
    if (!hasEmptyAttrSignal) return false;

    // 统计空属性数量（避免对极大页面做高成本扫描）
    // 经验阈值：href 空值通常很少见，成批出现基本可以判定为“占位/降级页”
    final emptyHrefCount = RegExp(
      r'''href\s*=\s*(["'])\s*\1''',
      caseSensitive: false,
    ).allMatches(body).length;
    final emptySrcCount = RegExp(
      r'''src\s*=\s*(["'])\s*\1''',
      caseSensitive: false,
    ).allMatches(body).length;

    // 站点常见的“JS 动态填充”加载器标记（可选增强命中率）
    final hasKnownDynamicLoader =
        body.contains('/WordPress/Plugins/App.js') ||
        lower.contains('app.js?id=');

    // 两段式判定：
    // - 强信号：空 href + 空 src 都达到一定数量
    // - 弱信号：命中动态加载器 + 空 href 达到较低阈值
    if (emptyHrefCount >= 6 && emptySrcCount >= 2) return true;
    if (hasKnownDynamicLoader && emptyHrefCount >= 3) return true;

    return false;
  }

  /// 仅检测是否为防爬页面（不做处理）
  ///
  /// 用于快速判断是否需要降级到 WebView
  AntiBotDetectionResult detectOnly(NetworkStrResponse response) {
    return _detectAntiBotPage(response);
  }

  /// 检查并处理防爬响应
  ///
  /// [source] 书源对象
  /// [response] HTTP 响应
  /// [requestUrl] 请求 URL（用于二次请求）
  /// [headers] 请求头（用于二次请求）
  /// [enableCookieJar] 是否启用 Cookie 管理
  /// [timeout] 超时时间
  ///
  /// 返回处理后的响应
  Future<AntiBotHandleResult> checkAndHandle({
    required BookSource source,
    required NetworkStrResponse response,
    required String requestUrl,
    Map<String, String>? headers,
    bool enableCookieJar = true,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
  }) async {
    developer.log(
      '[ANTIBOT] 开始检测响应: URL=${response.url}, 状态码=${response.statusCode}, 大小=${response.body?.length ?? 0}字节',
      name: 'BookSourceAntiBotHandler',
    );

    // 1. 检测是否为防爬/验证页
    final detectionResult = _detectAntiBotPage(response);
    final detectionReason = _lastDetectionReason;

    developer.log(
      '[ANTIBOT] 检测结果: $detectionResult${detectionReason != null ? ", 理由: $detectionReason" : ""}',
      name: 'BookSourceAntiBotHandler',
    );

    // 如果是正常页面，直接返回
    if (detectionResult == AntiBotDetectionResult.normalPage) {
      return AntiBotHandleResult(
        response: response,
        wasProcessed: false,
        detectionResult: detectionResult,
        detectionReason: detectionReason,
      );
    }

    // 2. 检查书源是否配置了 loginCheckJs
    if (source.loginCheckJs != null && source.loginCheckJs!.isNotEmpty) {
      developer.log(
        '[ANTIBOT] 执行 loginCheckJs...',
        name: 'BookSourceAntiBotHandler',
      );

      try {
        final jsResult = await _executeLoginCheckJs(
          source: source,
          response: response,
          requestUrl: requestUrl,
        );

        if (jsResult != null) {
          developer.log(
            '[ANTIBOT] loginCheckJs 返回结果，长度: ${jsResult.length}',
            name: 'BookSourceAntiBotHandler',
          );

          // 如果 JS 返回了 HTML，直接使用
          if (jsResult.isNotEmpty && jsResult.contains('<')) {
            return AntiBotHandleResult(
              response: _createMockResponse(jsResult, response.url),
              wasProcessed: true,
              detectionResult: detectionResult,
              detectionReason: detectionReason,
            );
          }
        }
      } on NeedsLoginException {
        rethrow;
      } catch (e) {
        developer.log(
          '[ANTIBOT] loginCheckJs 执行失败: $e',
          name: 'BookSourceAntiBotHandler',
          error: e,
          level: 1000, // Warning
        );
        rethrow;
      }
    }

    // 3. 尝试 WebView 验证（扩展到 probePage/jsRequired 和 unknown）
    if (detectionResult == AntiBotDetectionResult.cloudflareChallenge ||
        detectionResult == AntiBotDetectionResult.loginRequired ||
        detectionResult == AntiBotDetectionResult.probePage ||
        detectionResult == AntiBotDetectionResult.jsRequired ||
        detectionResult == AntiBotDetectionResult.unknown) {
      developer.log(
        '[ANTIBOT] 尝试 WebView 验证（类型: $detectionResult）...',
        name: 'BookSourceAntiBotHandler',
      );

      try {
        final webViewResult = await _triggerWebViewVerification(
          url: requestUrl,
          headers: headers,
          enableCookieJar: enableCookieJar,
          timeout: timeout,
          delayTime: delayTime,
        );

        if (webViewResult != null) {
          developer.log(
            '[ANTIBOT] WebView 验证成功，内容长度: ${webViewResult.body?.length ?? 0}',
            name: 'BookSourceAntiBotHandler',
          );

          return AntiBotHandleResult(
            response: webViewResult,
            wasProcessed: true,
            detectionResult: detectionResult,
            detectionReason: detectionReason,
            webViewTriggered: true,
          );
        }
      } catch (e) {
        developer.log(
          '[ANTIBOT] WebView 验证失败: $e',
          name: 'BookSourceAntiBotHandler',
          error: e,
          level: 1000, // Warning
        );
      }
    }

    // 4. 如果所有处理都失败，返回带有 AntiBot 语义错误的响应，避免被误判为"成功但空内容"
    developer.log(
      '[ANTIBOT] 反爬处理失败，将响应标记为 AntiBot 错误',
      name: 'BookSourceAntiBotHandler',
      level: 1000, // Warning
    );

    // 根据检测类型生成更友好的错误提示
    String antiBotErrorMessage;
    if (detectionResult == AntiBotDetectionResult.probePage ||
        detectionResult == AntiBotDetectionResult.cloudflareChallenge) {
      // WAF/探针页面 - 需要用户手动验证
      antiBotErrorMessage =
          '检测到网站防护(WAF)，请在浏览器中访问该网站完成验证后重试。'
          '${detectionReason != null ? " 检测信号: $detectionReason" : ""}';
    } else if (detectionResult == AntiBotDetectionResult.jsRequired) {
      antiBotErrorMessage =
          '检测到页面需要 JavaScript 渲染（HTTP 直连拿到的是占位内容），'
          '已尝试使用 WebView 仍未获取到完整页面。'
          '${detectionReason != null ? " 线索: $detectionReason" : ""}'
          ' 可尝试：提高书源 webViewDelayTime、检查站点是否加强反爬/限流。';
    } else if (detectionResult == AntiBotDetectionResult.loginRequired) {
      antiBotErrorMessage = '该页面需要登录，请先在浏览器中登录后重试。';
    } else {
      antiBotErrorMessage =
          '检测到防爬页面但无法绕过: $detectionResult'
          '${detectionReason != null ? " ($detectionReason)" : ""}';
    }

    return AntiBotHandleResult(
      response: NetworkStrResponse.withAntiBotError(
        base: response,
        antiBotError: antiBotErrorMessage,
      ),
      wasProcessed: true,
      detectionResult: detectionResult,
      detectionReason: detectionReason,
      error: antiBotErrorMessage,
    );
  }

  static bool _hasCaptchaForm(String body) => html_parser
      .parse(body)
      .querySelector(
        'form .cf-turnstile, form .h-captcha, form .g-recaptcha, '
        'form input[name="captcha"], form input[name="captcha_code"], '
        'form [name="cf-turnstile-response"], '
        'form [name="h-captcha-response"], form [name="g-recaptcha-response"]',
      ) != null;

  /// 最后一次检测的理由
  String? _lastDetectionReason;

  /// 检测是否为防爬/验证页（多信号检测）
  AntiBotDetectionResult _detectAntiBotPage(NetworkStrResponse response) {
    final body = response.body;
    final statusCode = response.statusCode;
    final List<String> reasons = [];

    // 重置检测理由
    _lastDetectionReason = null;

    if (response.headers['cf-mitigated']?.any(
          (value) => value.trim().toLowerCase() == 'challenge',
        ) ==
        true) {
      _lastDetectionReason = 'cf-mitigated: challenge';
      return AntiBotDetectionResult.cloudflareChallenge;
    }

    // 检测空内容响应（状态码 200 但 body 为空或极短）
    if (statusCode == 200 && (body == null || body.trim().isEmpty)) {
      _lastDetectionReason = '状态码200但响应体为空';
      return AntiBotDetectionResult.probePage;
    }

    if (body == null || body.isEmpty) {
      return AntiBotDetectionResult.normalPage;
    }

    // 检测重定向到验证页（URL 包含 verify、captcha 等）
    final responseUrl = response.url.toLowerCase();
    if (responseUrl.contains('captcha') ||
        responseUrl.contains('challenge') ||
        responseUrl.contains('turnstile')) {
      _lastDetectionReason = '重定向到验证页: ${response.url}';
      return AntiBotDetectionResult.cloudflareChallenge;
    }

    // 信号1: 检查状态码
    if (statusCode == 403 || statusCode == 503) {
      reasons.add('状态码=$statusCode');
    }

    final bodyLower = body.toLowerCase();

    // 信号2: 检查 Cloudflare 挑战页（需要组合判断）
    bool hasCloudflareId = false;
    for (final id in _cloudflareIdentifiers) {
      if (bodyLower.contains(id.toLowerCase())) {
        hasCloudflareId = true;
        break;
      }
    }

    bool hasChallengeMarker = false;
    for (final marker in _challengeMarkers) {
      if (bodyLower.contains(marker.toLowerCase())) {
        hasChallengeMarker = true;
        break;
      }
    }

    // 必须同时包含 Cloudflare 标识 + 挑战特征
    if (hasCloudflareId && hasChallengeMarker) {
      reasons.add('Cloudflare挑战页');
      _lastDetectionReason = reasons.join(', ');
      return AntiBotDetectionResult.cloudflareChallenge;
    }

    // The ordinary Turnstile script URL contains both "challenge" and
    // "turnstile". Require a separate signal that this is a verification page.
    final captcha = _captchaKeywords.where(bodyLower.contains).firstOrNull;
    if (captcha != null &&
        (hasChallengeMarker ||
            bodyLower.contains('data-challenge=') ||
            _hasCaptchaForm(body))) {
      reasons.add('验证码页面: $captcha');
      _lastDetectionReason = reasons.join(', ');
      return AntiBotDetectionResult.cloudflareChallenge;
    }

    // 信号4: 检查登录关键字（需要配合页面结构判断）
    for (final keyword in _loginKeywords) {
      if (bodyLower.contains(keyword.toLowerCase())) {
        // 额外检查：确保不是正常页面中的登录链接
        if (_isLikelyLoginPage(body)) {
          reasons.add('登录关键字: $keyword');
          _lastDetectionReason = reasons.join(', ');
          return AntiBotDetectionResult.loginRequired;
        }
      }
    }

    // 信号5: 检查探针脚本（不依赖 body 长度）
    for (final keyword in _probeKeywords) {
      if (body.contains(keyword)) {
        final shortBody = body.length < 5000;
        final hasProbeContext =
            hasChallengeMarker ||
            statusCode == 403 ||
            statusCode == 503 ||
            bodyLower.contains('verify') ||
            bodyLower.contains('验证') ||
            bodyLower.contains('forbidden') ||
            bodyLower.contains('denied') ||
            bodyLower.contains('waf');

        // 仅在“短页”或“带挑战上下文”时判定为探针页，避免正常页面误判。
        if (shortBody || hasProbeContext) {
          reasons.add('探针脚本: $keyword');
          _lastDetectionReason = reasons.join(', ');
          return AntiBotDetectionResult.probePage;
        }
      }
    }

    // [P0-3] 信号6: 检查 WAF 服务提供商
    for (final waf in _wafIdentifiers) {
      if (bodyLower.contains(waf.toLowerCase())) {
        // WAF 标识 + 挑战特征 = 确认为验证页
        if (hasChallengeMarker || reasons.isNotEmpty) {
          reasons.add('WAF检测: $waf');
          _lastDetectionReason = reasons.join(', ');
          return AntiBotDetectionResult.cloudflareChallenge;
        }
      }
    }

    // [P0-3] 信号7: 检查空白/极简 HTML 页面
    final bodyTrimmed = body.trim().toLowerCase();
    for (final marker in _emptyPageMarkers) {
      if (bodyTrimmed == marker.toLowerCase() ||
          bodyTrimmed.replaceAll(RegExp(r'\s+'), '') ==
              marker.toLowerCase().replaceAll(RegExp(r'\s+'), '')) {
        reasons.add('空白页面');
        _lastDetectionReason = reasons.join(', ');
        return AntiBotDetectionResult.probePage;
      }
    }

    // [P0-3] 信号8: 检查 JS 验证标记（短页面 + JS 验证关键字）
    // 仅对短页面生效，避免误判正常页面
    if (body.length < 5000) {
      for (final marker in _jsVerifyMarkers) {
        if (bodyLower.contains(marker.toLowerCase())) {
          reasons.add('JS验证: $marker');
          _lastDetectionReason = reasons.join(', ');
          return AntiBotDetectionResult.probePage;
        }
      }
    }

    // [P0-4] 信号10: 需要 JS 渲染的占位/降级页面（HTTP 直连缺失关键链接/图片）
    if (statusCode == 200 && _isLikelyJsRenderedPlaceholderPage(body)) {
      final emptyHrefCount = RegExp(
        r'''href\s*=\s*(["'])\s*\1''',
        caseSensitive: false,
      ).allMatches(body).length;
      final emptySrcCount = RegExp(
        r'''src\s*=\s*(["'])\s*\1''',
        caseSensitive: false,
      ).allMatches(body).length;
      reasons.add('JS渲染占位页');
      _lastDetectionReason =
          '空href=$emptyHrefCount, 空src=$emptySrcCount（疑似 JS 动态填充）';
      return AntiBotDetectionResult.jsRequired;
    }

    return AntiBotDetectionResult.normalPage;
  }

  /// 判断是否可能是登录页面（而非包含登录链接的正常页面）
  bool _isLikelyLoginPage(String body) {
    // 检查是否包含登录表单特征
    final hasForm =
        body.contains('<form') &&
        (body.contains('password') || body.contains('密码'));
    return hasForm;
  }

  /// 执行 loginCheckJs 并返回可能被修改的响应
  ///
  /// [对齐 legado Android: WebBook.kt:71-75]
  /// loginCheckJs 在每次请求后无条件执行，允许 JS 修改响应内容
  /// 用途包括：解密响应、重组数据、登录状态检测等
  ///
  /// 返回修改后的 [NetworkStrResponse]，脚本异常交给请求方处理
  Future<NetworkStrResponse> executeLoginCheckJs({
    required BookSource source,
    required NetworkStrResponse response,
    required String requestUrl,
  }) async {
    final loginCheckJs = source.loginCheckJs;
    if (loginCheckJs == null || loginCheckJs.isEmpty) {
      return response;
    }

    try {
      final result = await _executeLoginCheckJs(
        source: source,
        response: response,
        requestUrl: requestUrl,
      );

      // loginCheckJs 可能修改了响应内容，从返回的 res 对象中提取 body
      if (result != null && result.isNotEmpty) {
        // 尝试从 JS 返回值中提取 body
        // 如果返回的是字符串且不是 '[object Object]'，使用该字符串作为新 body
        // 否则保持原响应不变
        if (result != '[object Object]' && result != response.body) {
          return NetworkStrResponse(
            raw: response.raw,
            body: result,
            errorMessage: response.errorMessage,
            antiBotError: response.antiBotError,
          );
        }
      }

      return response;
    } on NeedsLoginException {
      rethrow;
    } catch (e) {
      developer.log(
        '[ANTIBOT] executeLoginCheckJs 失败: $e',
        name: 'BookSourceAntiBotHandler',
        level: 900,
      );
      rethrow;
    }
  }

  /// 内部执行 loginCheckJs
  Future<String?> _executeLoginCheckJs({
    required BookSource source,
    required NetworkStrResponse response,
    required String requestUrl,
  }) async {
    final loginCheckJs = source.loginCheckJs;
    if (loginCheckJs == null || loginCheckJs.isEmpty) {
      return null;
    }

    try {
      final responseUri = response.raw.realUri;
      final responseUrl = responseUri.hasScheme && responseUri.host.isNotEmpty
          ? responseUri.toString()
          : requestUrl;
      final responseHeaders = Map<String, String>.fromEntries(
        response.raw.headers.map.entries.map(
          (entry) => MapEntry(entry.key.toLowerCase(), entry.value.join(', ')),
        ),
      );
      final hasRedirected = response.raw.redirects.isNotEmpty;
      // Keep Legado's response-transform semantics; authentication requests
      // from the bridge propagate as NeedsLoginException to the caller.
      final jsScript =
          '''
        (function() {
          // 模拟 Android 的响应对象
          var res = {
            body: function() { return ${_escapeJsString(response.body ?? '')}; },
            code: function() { return ${response.statusCode}; },
            url: function() { return ${_escapeJsString(responseUrl)}; },
            headers: function() {
              var values = ${jsonEncode(responseHeaders)};
              return { get: function(name) { return values[String(name).toLowerCase()] || null; } };
            },
            raw: function() {
              return { priorResponse: function() {
                return ${hasRedirected ? '{ isRedirect: function() { return true; } }' : 'null'};
              } };
            }
          };

          // Legado exposes the current HTTP response as the global `result`.
          // Sources commonly inspect it and may replace it with the result of
          // java.startBrowserAwait before returning it.
          var result = res;
          var checked = eval(${_escapeJsString(loginCheckJs)});
          var response = checked !== undefined && checked !== null ? checked : result;
          if (response === res && result !== res) response = result;
          if (typeof response.body === 'function') return response.body();
          if (typeof response.body === 'string') return response.body;
          if (typeof response === 'string') {
            try {
              var parsed = JSON.parse(response);
              if (parsed && typeof parsed.body === 'string') return parsed.body;
            } catch (_) {}
            if (response !== '[object Object]') return response;
          }
          return res.body();
        })()
      ''';

      // 创建 RuleContext
      final context = RuleContext(
        baseUrl: source.bookSourceUrl,
        source: source,
        src: response.body,
      );

      final result = await _jsExecutor.execute(
        jsScript,
        context,
        timeout: const Duration(seconds: 10),
      );

      return result?.toString();
    } on NeedsLoginException {
      rethrow;
    } catch (e) {
      developer.log(
        '[ANTIBOT] loginCheckJs 执行异常: $e',
        name: 'BookSourceAntiBotHandler',
        error: e,
      );
      rethrow;
    }
  }

  /// 触发 WebView 验证
  Future<NetworkStrResponse?> _triggerWebViewVerification({
    required String url,
    Map<String, String>? headers,
    required bool enableCookieJar,
    required Duration timeout,
    Duration delayTime = Duration.zero,
  }) async {
    // 检查 WebView 是否已初始化（放宽判定，仅记录警告）
    if (!WebViewFactory.isInitialized) {
      developer.log(
        '[ANTIBOT] ⚠️ WebView 未初始化，降级处理：可能是测试环境或平台限制',
        name: 'BookSourceAntiBotHandler',
        level: 900, // Warning
      );
      // 不再直接返回 null，继续尝试执行
    }

    // 使用并发控制器限制 WebView 实例数量
    return WebViewConcurrencyController.instance.execute(() async {
      final startTime = DateTime.now();

      try {
        // 记录延迟时间
        if (delayTime > Duration.zero) {
          developer.log(
            '[ANTIBOT] 使用 delayTime: ${delayTime.inMilliseconds}ms',
            name: 'BookSourceAntiBotHandler',
          );
        }

        // 使用 WebViewFactory 池化版本加载页面（性能优化）
        final sourceResult = await WebViewFactory.instance.getSourcePooled(
          url: url,
          headers: headers,
          timeout: timeout,
          delayTime: delayTime,
        );

        final duration = DateTime.now().difference(startTime);
        developer.log(
          '[ANTIBOT] WebView 获取页面耗时: ${duration.inMilliseconds}ms',
          name: 'BookSourceAntiBotHandler',
        );

        // 从 SourceResult 中提取 HTML 内容
        final htmlContent = sourceResult?.source;
        if (htmlContent == null || htmlContent.isEmpty) {
          developer.log(
            '[ANTIBOT] WebView 返回空内容',
            name: 'BookSourceAntiBotHandler',
            level: 900, // Warning
          );
          return null;
        }

        // 同步 Cookie
        if (enableCookieJar) {
          final extractedCookies = WebViewFactory.instance.lastExtractedCookies;
          if (extractedCookies != null && extractedCookies.isNotEmpty) {
            await _httpClient.saveCookiesFromWebView(url, extractedCookies);
            developer.log(
              '[ANTIBOT] ✓ 已同步 WebView Cookie 到 HTTP 客户端',
              name: 'BookSourceAntiBotHandler',
            );
          }
        }

        // 获取重定向信息（优先从 SourceResult 获取）
        final redirectInfo =
            sourceResult?.redirectInfo ??
            WebViewFactory.instance.lastRedirectInfo;
        if (redirectInfo != null && redirectInfo.isRedirect) {
          developer.log(
            '[ANTIBOT] ✓ 检测到重定向: ${redirectInfo.initialUrl} -> ${redirectInfo.finalUrl}',
            name: 'BookSourceAntiBotHandler',
          );
        }

        // 返回包装后的响应（包含重定向信息）
        return _createMockResponse(htmlContent, redirectInfo?.finalUrl ?? url);
      } on NeedsLoginException {
        rethrow;
      } catch (e) {
        final duration = DateTime.now().difference(startTime);
        developer.log(
          '[ANTIBOT] WebView 验证失败（耗时 ${duration.inMilliseconds}ms）: $e',
          name: 'BookSourceAntiBotHandler',
          error: e,
        );
        return null;
      }
    }); // WebViewConcurrencyController.execute 结束
  }

  /// 创建模拟的 NetworkStrResponse
  NetworkStrResponse _createMockResponse(String body, String url) {
    final mockRequest = RequestOptions(path: url);
    final mockResponse = Response(
      requestOptions: mockRequest,
      statusCode: 200,
      statusMessage: 'OK',
      data: body,
    );

    return NetworkStrResponse(raw: mockResponse, body: body);
  }

  /// 转义 JS 字符串
  String _escapeJsString(String value) {
    return "'${value.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll('\n', '\\n').replaceAll('\r', '\\r').replaceAll('\t', '\\t')}'";
  }
}
