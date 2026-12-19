import 'package:legado_ios/services/javascript/js_runtime_compat.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS JavaScript 拦截器
///
/// 用于执行 `RssSource.shouldOverrideUrlLoading` 中的 JavaScript 规则，
/// 判断是否应该拦截 URL 加载。
///
/// 设计要点：
/// - 使用 `flutter_js` 执行 JavaScript
/// - 向 JS 注入 `url` 变量供规则使用
/// - 捕获所有异常，默认不拦截（返回 false）
/// - 单例模式复用 JS 运行时，避免重复创建开销
class RssJsInterceptor {
  static final RssJsInterceptor _instance = RssJsInterceptor._internal();

  factory RssJsInterceptor() => _instance;

  RssJsInterceptor._internal();

  JavascriptRuntime? _jsRuntime;

  /// 确保 JS 运行时已初始化
  Future<void> _ensureJsRuntime() async {
    if (_jsRuntime != null) return;

    try {
      _jsRuntime = getJavascriptRuntime();
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssJsInterceptor] JS 运行时初始化失败', e, stackTrace);
      rethrow;
    }
  }

  /// 执行 URL 拦截 JavaScript 规则
  ///
  /// [jsCode] JavaScript 代码（可使用 `url` 变量）
  /// [url] 要检查的 URL
  ///
  /// 返回 `true` 表示应该拦截此 URL。
  Future<bool> shouldInterceptUrl(String jsCode, String url) async {
    if (jsCode.trim().isEmpty) {
      return false; // 无规则，不拦截
    }

    try {
      await _ensureJsRuntime();
      final jsRuntime = _jsRuntime;

      if (jsRuntime == null) {
        AppLogger.instance.debug('[RssJsInterceptor] JS 运行时不可用');
        return false;
      }

      // 构造完整的 JavaScript 代码，并注入 url 变量。
      final wrappedCode =
          '''
        (function() {
          var url = ${_escapeJsString(url)};
          try {
            return $jsCode;
          } catch (e) {
            return false;
          }
        })();
      ''';

      final result = jsRuntime.evaluate(wrappedCode);
      final resultValue = result.stringResult;

      // 解析结果：兼容 JS 返回 true / 1
      if (resultValue == 'true' || resultValue == '1') {
        AppLogger.instance.debug('[RssJsInterceptor] URL 被 JS 规则拦截: $url');
        return true;
      }

      return false;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssJsInterceptor] 执行 JS 规则失败', e, stackTrace);
      return false; // 出错时默认不拦截
    }
  }

  /// 转义 JavaScript 字符串（用于安全注入到 JS 代码中）
  String _escapeJsString(String str) {
    return '"${str.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\n').replaceAll('\r', '\\r')}"';
  }

  /// 释放资源
  void dispose() {
    _jsRuntime?.dispose();
    _jsRuntime = null;
  }
}
