// Web 平台 JavaScript 运行时空实现。
//
// 目的：
// - 让依赖 `flutter_js` 的业务代码在 Web 编译阶段可通过类型检查；
// - 运行时返回“未支持”错误，避免误用。

/// 与 flutter_js 的结果对象保持同名字段，兼容现有调用。
class JsEvalResult {
  final bool isError;
  final String stringResult;
  final dynamic rawResult;

  const JsEvalResult({
    required this.isError,
    required this.stringResult,
    this.rawResult,
  });
}

/// Web 端兼容运行时（空实现）。
class JavascriptRuntime {
  JsEvalResult evaluate(String script) {
    return const JsEvalResult(
      isError: true,
      stringResult: 'flutter_js is not supported on web',
      rawResult: null,
    );
  }

  void onMessage(String method, dynamic Function(dynamic args) callback) {
    // Web 空实现：不注册桥接方法。
  }

  String jsonStringify(JsEvalResult result) {
    final raw = result.rawResult;
    if (raw == null) return '';
    return raw.toString();
  }

  void dispose() {
    // Web 空实现：无资源可释放。
  }
}

/// 与 flutter_js 保持同名工厂方法。
JavascriptRuntime getJavascriptRuntime() => JavascriptRuntime();


JsEvalResult? evaluateInAppleSourceScope(
  JavascriptRuntime runtime,
  String key,
  String library,
  Iterable<String> bindings,
  String script,
) => null;

/// Web stub has no native JavaScriptCore context to retain.
bool allowNativeRuntimeReplacement() => true;
/// Web 端兼容 Legado 自定义工厂。
JavascriptRuntime createLegadoJavascriptRuntime({
  bool minimal = false,
  bool xhr = true,
  Map<String, dynamic>? extraArgs,
}) => JavascriptRuntime();
