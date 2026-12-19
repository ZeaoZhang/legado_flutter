import 'package:legado_ios/models/source_credential_state.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:legado_ios/apis/network/http_client.dart' as app_http;
import 'package:legado_ios/apis/network/cookie_manager.dart' as app_cookie;
import 'package:legado_ios/services/javascript/source_login_policy.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/login/login_ui.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';

/// 登录服务
///
/// 负责处理书源登录相关的所有操作
/// - 解析loginUi配置
/// - 执行登录请求
/// - 管理Cookie
/// - 在实际请求流程执行登录校验；状态查询只检查已保存凭据
class LoginService {
  LoginService({app_http.HttpClient? httpClient}) : _httpClient = httpClient;

  final app_http.HttpClient? _httpClient;
  final CookieRepository _cookieRepository = CookieRepository();
  final JsEngine _jsEngine = JsEngine.instance;

  /// 解析loginUi字段
  ///
  /// 支持JSON对象和字符串格式
  LoginUi? parseLoginUi(String? loginUiStr) {
    if (loginUiStr == null || loginUiStr.isEmpty) {
      return null;
    }

    try {
      // 尝试解析为JSON
      final json = jsonDecode(loginUiStr);
      if (json is Map<String, dynamic>) {
        return LoginUi.fromJson(json);
      }
    } catch (e) {
      // 可能是简单字符串格式，使用默认配置
      return LoginUi(type: 'webview', webviewUrl: loginUiStr, title: '登录');
    }

    return null;
  }

  /// 执行表单登录
  ///
  /// [bookSource] 书源信息
  /// [loginUi] 登录UI配置
  /// [formData] 表单数据
  Future<LoginResult> executeFormLogin(
    BookSource bookSource,
    LoginUi loginUi,
    Map<String, String> formData,
  ) {
    final attempt = JsBridge.beginLoginAttempt(bookSource.bookSourceUrl);
    return JsBridge.withLoginAttempt(
      attempt,
      () => _executeFormLogin(bookSource, loginUi, formData, attempt),
    );
  }

  Future<LoginResult> _executeFormLogin(
    BookSource bookSource,
    LoginUi loginUi,
    Map<String, String> formData,
    SourceLoginAttempt attempt,
  ) async {
    try {
      if (!JsBridge.acceptsLoginAttempt(attempt)) {
        return LoginResult.failure(error: '登录已失效，请重试');
      }
      if (!loginUi.isForm || loginUi.submitUrl == null) {
        return LoginResult.failure(
          error: '登录配置无效',
          message: '表单登录需要提供submitUrl',
        );
      }

      // 验证表单数据
      final validationError = _validateFormData(loginUi, formData);
      if (validationError != null) {
        return LoginResult.failure(error: validationError);
      }

      // 构建请求URL
      final url = _buildUrl(bookSource, loginUi.submitUrl!);

      final headers = _buildHeaders(bookSource);
      final sourceUri = Uri.tryParse(bookSource.bookSourceUrl);
      final targetUri = Uri.parse(url);
      if (sourceUri?.origin == targetUri.origin) {
        headers.addAll(
          await SourceAuthHeaderResolver.resolveSourceHeaders(
            sourceUrl: bookSource.bookSourceUrl,
            sourceHeader: bookSource.header,
          ),
        );
      } else {
        headers.removeWhere(
          (key, _) =>
              key.toLowerCase() != 'user-agent' &&
              key.toLowerCase() != 'accept' &&
              key.toLowerCase() != 'accept-language',
        );
      }
      final isGet = loginUi.submitMethod?.toUpperCase() == 'GET';
      final requestUrl = isGet
          ? targetUri
                .replace(
                  queryParameters: {...targetUri.queryParameters, ...formData},
                )
                .toString()
          : url;
      if (!isGet) headers['Content-Type'] = 'application/x-www-form-urlencoded';
      final response = await (_httpClient ?? app_http.HttpClient()).request(
        url: requestUrl,
        method: isGet ? 'GET' : 'POST',
        headers: headers,
        data: isGet ? null : formData,
        enableCookieJar: true,
      );
      if (!JsBridge.acceptsLoginAttempt(attempt)) {
        return LoginResult.failure(error: '登录已失效，请重试');
      }
      if (response.statusCode != 200) {
        return LoginResult.failure(
          error: '登录失败',
          message: 'HTTP ${response.statusCode}: ${response.statusMessage}',
        );
      }
      final cookieManager = app_cookie.CookieManager();
      final cookie = cookieManager.getCookie(response.realUri.toString());

      // 使用verifyJs验证登录
      if (loginUi.verifyJs != null) {
        final isValid = await _verifyLogin(
          bookSource,
          response.data?.toString() ?? '',
          cookie,
          loginUi.verifyJs!,
        );

        if (!isValid) {
          return LoginResult.failure(
            error: '登录验证失败',
            message: '登录可能未成功，请检查账号密码',
          );
        }
      }

      await JsBridge.flushLoginHeaderWrites(bookSource.bookSourceUrl);
      final loginHeader = await CacheRepository().getLoginHeader(
        bookSource.bookSourceUrl,
      );
      if (!JsBridge.acceptsLoginAttempt(attempt)) {
        return LoginResult.failure(error: '登录已失效，请重试');
      }
      if ((cookieManager.getCookie(response.realUri.toString()) ?? '')
              .isEmpty &&
          SourceAuthHeaderResolver.parseHeaderString(loginHeader).isEmpty) {
        return LoginResult.failure(error: '未读取到登录凭据', message: '请检查账号密码和登录配置');
      }
      SourceCredentialStore.instance.credentialsChanged();
      return LoginResult.success(
        cookie: cookie,
        message: '登录信息已保存，请通过实际访问确认',
        data: {'statusCode': response.statusCode},
      );
    } catch (e) {
      return LoginResult.failure(error: e.toString(), message: '登录过程发生错误');
    }
  }

  /// 执行WebView登录
  ///
  /// WebView登录需要在UI层完成，此方法用于保存登录结果
  Future<LoginResult> saveWebViewLogin(
    BookSource bookSource,
    String cookie, {
    SourceLoginAttempt? attempt,
  }) async {
    final loginAttempt =
        attempt ?? JsBridge.beginLoginAttempt(bookSource.bookSourceUrl);
    try {
      if (cookie.trim().isEmpty) {
        return LoginResult.failure(error: 'Cookie为空');
      }

      final saved = await SourceLoginFlowHelper.persistLoginResult(
        SourceLoginResult(
          attempt: loginAttempt,
          cookiesByUrl: {bookSource.bookSourceUrl: cookie},
        ),
        sourceUrl: bookSource.bookSourceUrl,
      );
      if (!saved) return LoginResult.failure(error: '登录信息保存失败');

      return LoginResult.success(cookie: cookie, message: '登录信息已保存');
    } catch (e) {
      return LoginResult.failure(error: e.toString());
    }
  }

  /// Reads local credentials only; actual content requests establish validity.
  Future<SourceCredentialState> readCredentialState(BookSource source) =>
      SourceCredentialStore.instance.read(source);

  /// Compatibility API. A read failure must not be reported as no credentials.
  Future<bool> checkLoginStatus(BookSource bookSource) async {
    final state = await readCredentialState(bookSource);
    if (state == SourceCredentialState.readFailed) {
      throw StateError('读取登录信息失败');
    }
    return state == SourceCredentialState.saved;
  }

  /// 获取书源的Cookie
  Future<String?> getCookie(BookSource bookSource) async {
    try {
      return await _loadPersistedCookie(bookSource);
    } catch (e) {
      AppLogger.instance.debug('获取Cookie失败: $e');
      return null;
    }
  }

  /// 清除书源登录状态
  Future<void> logout(BookSource bookSource) async {
    try {
      final result = await SourceLoginFlowHelper.clearSourceCookies(
        source: bookSource,
      );
      if (!result.success) throw StateError(result.errors.join('；'));
    } catch (e) {
      AppLogger.instance.debug('清除登录状态失败: $e');
      rethrow;
    }
  }

  /// 批量检查登录状态
  Future<Map<String, bool>> checkMultipleLoginStatus(
    List<BookSource> bookSources,
  ) async {
    final results = <String, bool>{};

    for (final source in bookSources) {
      if (SourceCredentialStore.canLogin(source)) {
        results[source.bookSourceUrl] = await checkLoginStatus(source);
      }
    }

    return results;
  }

  // 私有辅助方法

  Future<String?> _loadPersistedCookie(BookSource bookSource) async {
    final exact = await _cookieRepository.getCookieByUrl(
      bookSource.bookSourceUrl,
    );
    if (exact?.hasCookie == true) {
      return exact!.cookie;
    }

    return null;
  }

  /// 验证表单数据
  String? _validateFormData(LoginUi loginUi, Map<String, String> formData) {
    if (loginUi.fields == null) return null;

    for (final field in loginUi.fields!) {
      final value = formData[field.name];
      final error = field.validate(value);
      if (error != null) {
        return error;
      }
    }

    return null;
  }

  /// 构建完整URL
  String _buildUrl(BookSource bookSource, String relativeUrl) {
    if (relativeUrl.startsWith('http://') ||
        relativeUrl.startsWith('https://')) {
      return relativeUrl;
    }

    // 使用书源URL作为基础URL
    final baseUri = Uri.parse(bookSource.bookSourceUrl);
    return '${baseUri.scheme}://${baseUri.host}$relativeUrl';
  }

  /// 构建请求头
  Map<String, String> _buildHeaders(BookSource bookSource) {
    final headers = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    };

    // 解析书源的header字段
    if (bookSource.header != null && bookSource.header!.isNotEmpty) {
      try {
        final customHeaders = jsonDecode(bookSource.header!);
        if (customHeaders is Map) {
          customHeaders.forEach((key, value) {
            headers[key.toString()] = value.toString();
          });
        }
      } catch (e) {
        // 忽略解析错误
      }
    }

    return headers;
  }

  /// 验证登录
  Future<bool> _verifyLogin(
    BookSource bookSource,
    String responseBody,
    String? cookie,
    String verifyJs,
  ) async {
    try {
      final result = await SourceLoginPolicy.interactive(
        () => _jsEngine.evaluateWithContext(
          verifyJs,
          context: {
            'response': responseBody,
            'cookie': cookie ?? '',
            'bookSource': bookSource.toRuleJson(),
          },
        ),
      );

      if (result is bool) {
        return result;
      } else if (result is String) {
        return result.toLowerCase() == 'true';
      }

      return false;
    } catch (e) {
      AppLogger.instance.debug('验证登录失败: $e');
      return false;
    }
  }

  /// 测试登录配置
  ///
  /// 用于在书源编辑时测试登录配置是否正确
  Future<Map<String, dynamic>> testLoginConfig(
    BookSource bookSource,
    Map<String, String> testData,
  ) async {
    final result = <String, dynamic>{
      'success': false,
      'steps': <Map<String, dynamic>>[],
    };

    try {
      // 步骤1: 解析loginUi
      result['steps'].add({'name': '解析登录配置', 'status': 'running'});

      final loginUi = parseLoginUi(bookSource.loginUi);
      if (loginUi == null || !loginUi.isValid) {
        result['steps'].last['status'] = 'failed';
        result['steps'].last['error'] = '登录配置无效';
        return result;
      }

      result['steps'].last['status'] = 'success';
      result['steps'].last['data'] = loginUi.toJson();

      // 步骤2: 验证表单数据
      if (loginUi.isForm) {
        result['steps'].add({'name': '验证表单数据', 'status': 'running'});

        final validationError = _validateFormData(loginUi, testData);
        if (validationError != null) {
          result['steps'].last['status'] = 'failed';
          result['steps'].last['error'] = validationError;
          return result;
        }

        result['steps'].last['status'] = 'success';
      }

      // 步骤3: 执行登录
      result['steps'].add({'name': '执行登录', 'status': 'running'});

      final loginResult = await executeFormLogin(bookSource, loginUi, testData);
      if (!loginResult.success) {
        result['steps'].last['status'] = 'failed';
        result['steps'].last['error'] = loginResult.error;
        return result;
      }

      result['steps'].last['status'] = 'success';
      result['steps'].last['data'] = {
        'cookie': loginResult.cookie,
        'message': loginResult.message,
      };

      // This diagnostic reports persisted data, never website authentication.
      result['steps'].add({'name': '读取已保存登录信息', 'status': 'running'});
      final credentials = await readCredentialState(bookSource);
      final saved = credentials == SourceCredentialState.saved;
      result['steps'].last['status'] = saved ? 'success' : 'failed';
      result['steps'].last['data'] = {'credentialState': credentials.name};
      if (!saved) {
        result['steps'].last['error'] =
            credentials == SourceCredentialState.readFailed
            ? '读取登录信息失败'
            : '未读取到已保存的登录信息';
        return result;
      }

      result['success'] = true;
      return result;
    } catch (e) {
      if (result['steps'].isNotEmpty) {
        result['steps'].last['status'] = 'failed';
        result['steps'].last['error'] = e.toString();
      }
      return result;
    }
  }
}
