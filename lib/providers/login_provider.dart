import 'package:legado_ios/models/source_credential_state.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/login/login_ui.dart';
import 'package:legado_ios/services/login/login_service.dart';

/// 登录状态管理Provider
///
/// 管理书源登录相关的状态和操作
class LoginProvider with ChangeNotifier {
  final LoginService _loginService = LoginService();

  LoginProvider() {
    SourceCredentialStore.instance.addListener(checkLoginStatus);
  }

  bool _disposed = false;
  int _readGeneration = 0;
  SourceCredentialState _credentialState = SourceCredentialState.none;
  SourceCredentialState get credentialState => _credentialState;
  bool get hasSavedCredentials =>
      _credentialState == SourceCredentialState.saved;

  // 当前书源
  BookSource? _currentSource;

  // 登录UI配置
  LoginUi? _loginUi;

  // 登录状态
  LoginStatus _loginStatus = LoginStatus.notLoggedIn;

  // 表单数据
  final Map<String, String> _formData = {};

  // 错误信息
  String? _error;

  // 是否正在加载
  bool _isLoading = false;

  // 登录结果
  LoginResult? _loginResult;

  // 兼容缓存（书源URL -> 是否存在已保存凭据）
  final Map<String, bool> _loginStatusCache = {};

  // Getters
  BookSource? get currentSource => _currentSource;

  LoginUi? get loginUi => _loginUi;

  LoginStatus get loginStatus => _loginStatus;

  Map<String, String> get formData => _formData;

  String? get error => _error;

  bool get isLoading => _isLoading;

  LoginResult? get loginResult => _loginResult;

  /// Compatibility alias for local credential presence.
  bool get isLoggedIn => hasSavedCredentials;

  bool get needsLogin =>
      _currentSource != null &&
      SourceCredentialStore.canLogin(_currentSource!) &&
      !hasSavedCredentials;

  /// 初始化登录
  ///
  /// [source] 需要登录的书源
  Future<void> initLogin(BookSource source) async {
    _currentSource = source;
    _credentialState = SourceCredentialState.none;
    _error = null;
    _loginResult = null;

    // 解析 loginUi，若未配置则回退到 loginUrl 的 WebView 登录
    _loginUi =
        _loginService.parseLoginUi(source.loginUi) ??
        _loginService.parseLoginUi(source.loginUrl);

    // 检查登录状态
    await checkLoginStatus();

    notifyListeners();
  }

  /// Refreshes credential presence independently of a running login operation.
  Future<void> checkLoginStatus() async {
    final source = _currentSource;
    if (source == null || _disposed) return;
    final generation = ++_readGeneration;
    final state = await _loginService.readCredentialState(source);
    if (_disposed || _currentSource != source || generation != _readGeneration) {
      return;
    }
    _credentialState = state;
    if (!_isLoading) {
      _loginStatus = switch (state) {
        SourceCredentialState.none => LoginStatus.notLoggedIn,
        SourceCredentialState.saved => LoginStatus.loggedIn,
        SourceCredentialState.readFailed => LoginStatus.failed,
      };
    }
    if (state == SourceCredentialState.readFailed) {
      _error ??= '读取登录信息失败，请重试';
    } else {
      _loginStatusCache[source.bookSourceUrl] = hasSavedCredentials;
    }
    notifyListeners();
  }

  /// 更新表单字段值
  void updateFormField(String fieldName, String value) {
    _formData[fieldName] = value;
    _error = null;
    notifyListeners();
  }

  /// 批量更新表单数据
  void updateFormData(Map<String, String> data) {
    _formData.addAll(data);
    _error = null;
    notifyListeners();
  }

  /// 清空表单数据
  void clearFormData() {
    _formData.clear();
    _error = null;
    notifyListeners();
  }

  /// 执行登录
  Future<bool> login() async {
    if (_currentSource == null || _loginUi == null) {
      _error = '登录配置错误';
      notifyListeners();
      return false;
    }

    try {
      _loginStatus = LoginStatus.loggingIn;
      _isLoading = true;
      _error = null;
      notifyListeners();

      LoginResult result;

      if (_loginUi!.isForm) {
        // 表单登录
        result = await _loginService.executeFormLogin(
          _currentSource!,
          _loginUi!,
          _formData,
        );
      } else {
        // WebView登录需要在UI层完成
        _error = 'WebView登录需要在网页中完成';
        _loginStatus = LoginStatus.notLoggedIn;
        _isLoading = false;
        notifyListeners();
        return false;
      }

      _loginResult = result;

      await checkLoginStatus();
      if (result.success) {
        _loginStatus = LoginStatus.loggedIn;
        _loginStatusCache[_currentSource!.bookSourceUrl] = true;
        _error = null;
      } else {
        _loginStatus = result.status;
        _error = result.error ?? result.message;
      }

      _isLoading = false;
      notifyListeners();

      return result.success;
    } catch (e) {
      _error = e.toString();
      _loginStatus = LoginStatus.failed;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// 保存WebView登录结果
  Future<bool> saveWebViewLogin(String cookie) async {
    if (_currentSource == null) {
      _error = '书源信息错误';
      notifyListeners();
      return false;
    }

    try {
      _loginStatus = LoginStatus.loggingIn;
      _isLoading = true;
      _error = null;
      notifyListeners();

      final result = await _loginService.saveWebViewLogin(
        _currentSource!,
        cookie,
      );

      _loginResult = result;

      await checkLoginStatus();
      if (result.success) {
        _loginStatus = LoginStatus.loggedIn;
        _loginStatusCache[_currentSource!.bookSourceUrl] = true;
        _error = null;
      } else {
        _loginStatus = LoginStatus.failed;
        _error = result.error ?? result.message;
      }

      _isLoading = false;
      notifyListeners();

      return result.success;
    } catch (e) {
      _error = e.toString();
      _loginStatus = LoginStatus.failed;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Returns false on partial cleanup; never report a failed cleanup as logout.
  Future<bool> logout() async {
    if (_currentSource == null || _isLoading) return false;
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      await _loginService.logout(_currentSource!);
      _formData.clear();
      _loginResult = null;
      _loginStatus = LoginStatus.notLoggedIn;
      return true;
    } catch (e) {
      _error = e.toString();
      return false;
    } finally {
      await checkLoginStatus();
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 获取Cookie
  Future<String?> getCookie() async {
    if (_currentSource == null) return null;

    try {
      return await _loginService.getCookie(_currentSource!);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// 批量检查登录状态
  Future<void> checkMultipleLoginStatus(List<BookSource> sources) async {
    try {
      _isLoading = true;
      notifyListeners();

      final results = await _loginService.checkMultipleLoginStatus(sources);

      // 更新缓存
      _loginStatusCache.addAll(results);

      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 获取书源的登录状态（从缓存）
  bool? getSourceLoginStatus(String sourceUrl) {
    return _loginStatusCache[sourceUrl];
  }

  /// 清除登录状态缓存
  void clearLoginStatusCache() {
    _loginStatusCache.clear();
    notifyListeners();
  }

  /// 测试登录配置
  Future<Map<String, dynamic>> testLoginConfig(
    Map<String, String> testData,
  ) async {
    if (_currentSource == null) {
      return {'success': false, 'error': '书源信息错误'};
    }

    try {
      _isLoading = true;
      notifyListeners();

      final result = await _loginService.testLoginConfig(
        _currentSource!,
        testData,
      );

      _isLoading = false;
      notifyListeners();

      return result;
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();

      return {'success': false, 'error': e.toString()};
    }
  }

  /// 重置状态
  void reset() {
    _currentSource = null;
    _credentialState = SourceCredentialState.none;
    _loginUi = null;
    _loginStatus = LoginStatus.notLoggedIn;
    _formData.clear();
    _error = null;
    _isLoading = false;
    _loginResult = null;
    notifyListeners();
  }

  /// 清空错误信息
  void clearError() {
    _error = null;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    SourceCredentialStore.instance.removeListener(checkLoginStatus);
    _formData.clear();
    _loginStatusCache.clear();
    super.dispose();
  }
}
