// ignore_for_file: directives_ordering

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_js/javascriptcore/jscore_bindings.dart';
import 'package:flutter_js/javascriptcore/jscore_runtime.dart';

// 非 Web 平台继续对外暴露 flutter_js 原始 API，兼容现有调用点。
export 'package:flutter_js/flutter_js.dart';

/// Whether the native JavaScript runtime can be safely replaced mid-process.
///
/// JavaScriptCore contexts on Apple platforms are retained for process lifetime
/// because releasing them while native JSC work is still unwinding can crash the
/// host process outside Dart's exception boundary.
bool allowNativeRuntimeReplacement() => !(Platform.isMacOS || Platform.isIOS);

/// Legado 运行时工厂。
///
/// E2E 长跑场景下，默认的 flutter_js 工厂会额外挂上 fetch / promise 处理扩展。
/// 这些扩展会把更多异步状态留在共享的 JavaScriptCore runtime 里，不利于长时间稳定性验证。
/// 因此允许按需切到更“裸”的 JavaScriptCore runtime，只保留 JsEngine 自己注入的 bridge。
JavascriptRuntime createLegadoJavascriptRuntime({
  bool minimal = false,
  bool xhr = true,
  Map<String, dynamic>? extraArgs = const {},
}) {
  final useMinimalJavaScriptCore =
      Platform.isMacOS || Platform.isIOS || minimal;
  if (useMinimalJavaScriptCore && (Platform.isMacOS || Platform.isIOS)) {
    return _LegadoJavaScriptCoreRuntime();
  }
  return getJavascriptRuntime(xhr: xhr, extraArgs: extraArgs);
}

JsEvalResult? evaluateInAppleSourceScope(
  JavascriptRuntime runtime,
  String key,
  String library,
  Iterable<String> bindings,
  String script,
) => runtime is _LegadoJavaScriptCoreRuntime
    ? runtime._evaluateInSourceScope(key, library, bindings, script)
    : null;

class _LegadoJavaScriptCoreRuntime extends JavascriptCoreRuntime {
  static const _bindingSlot = '__legadoRuleBindings__';
  final _sourceContexts = <String, Pointer>{};
  Pointer _result = nullptr;

  JsEvalResult _evaluateInSourceScope(
    String key,
    String library,
    Iterable<String> bindings,
    String script,
  ) {
    final parent = context.pointer;
    final parentGlobal = jSContextGetGlobalObject(parent);
    var scope = _sourceContexts[key];
    if (scope == null) {
      scope = jSGlobalContextCreateInGroup(jSContextGetGroup(parent), nullptr);
      // JSC's global proxy does not inherit a prototype assigned through the
      // C API. Forward bridge globals explicitly, keeping native builtins local.
      final parentSlot = _makeString('__legadoParent__');
      jSObjectSetProperty(
        scope,
        jSContextGetGlobalObject(scope),
        parentSlot,
        parentGlobal,
        0,
        nullptr,
      );
      jSStringRelease(parentSlot);
      final initialized = _evaluate(scope, '''
(function(parent) {
  delete globalThis.__legadoParent__;
  for (const name of Object.getOwnPropertyNames(parent)) {
    if (name in globalThis) continue;
    Object.defineProperty(globalThis, name, {
      configurable: true,
      get() { return parent[name]; },
      set(value) {
        Object.defineProperty(globalThis, name, {
          configurable: true, writable: true, value
        });
      }
    });
  }
})(globalThis.__legadoParent__);
$library
;void 0;
''');
      if (initialized.isError) {
        jSGlobalContextRelease(scope);
        return initialized;
      }
      _sourceContexts[key] = scope;
    }

    // The extra environment shadows library declarations for the rule only.
    // JSEvaluateScript still computes the last statement's completion value.
    final global = jSContextGetGlobalObject(scope);
    final slot = _makeString(_bindingSlot);
    final locals = jSObjectMake(scope, nullptr, nullptr);
    jSObjectSetProperty(scope, global, slot, locals, 0, nullptr);
    jSObjectSetPrototype(scope, locals, jSValueMakeNull(scope));
    try {
      for (final binding in bindings) {
        final name = _makeString(binding);
        try {
          final value = jSObjectGetProperty(parent, parentGlobal, name, nullptr);
          jSObjectSetProperty(scope, locals, name, value, 0, nullptr);
        } finally {
          jSStringRelease(name);
        }
      }
      return _evaluate(scope, 'with (globalThis.$_bindingSlot) {\n$script\n}');
    } finally {
      jSObjectDeleteProperty(scope, global, slot, nullptr);
      jSStringRelease(slot);
    }
  }

  Pointer _makeString(String value) {
    final bytes = value.toNativeUtf8();
    try {
      return jSStringCreateWithUTF8CString(bytes);
    } finally {
      malloc.free(bytes);
    }
  }

  String _consumeString(Pointer value) {
    if (value == nullptr) return '';
    try {
      final chars = jSStringGetCharactersPtr(value);
      return String.fromCharCodes(
        chars.cast<Uint16>().asTypedList(jSStringGetLength(value)),
      );
    } finally {
      jSStringRelease(value);
    }
  }

  @override
  JsEvalResult evaluate(String js, {String? sourceUrl}) =>
      _evaluate(context.pointer, js, sourceUrl: sourceUrl);

  JsEvalResult _evaluate(Pointer ctx, String js, {String? sourceUrl}) {
    final script = _makeString(js);
    final url = sourceUrl == null ? nullptr : _makeString(sourceUrl);
    final exception = calloc<Pointer>();
    try {
      final value = jSEvaluateScript(ctx, script, nullptr, url, 1, exception);
      final error = exception.value;
      final next = error == nullptr ? value : error;
      // The FFI result lives on the Dart heap between JSC calls. Root it
      // through conversion, including JSON serialization by the caller.
      if (next != nullptr) jSValueProtect(ctx, next);
      if (_result != nullptr) jSValueUnprotect(ctx, _result);
      _result = next;
      if (next == nullptr) {
        return JsEvalResult(
          'ERROR: JavaScript returned no value',
          null,
          isError: true,
        );
      }
      final text = _consumeString(jSValueToStringCopy(ctx, next, nullptr));
      return JsEvalResult(
        error == nullptr ? text : 'ERROR: $text',
        next,
        isError: error != nullptr,
        isPromise: error == nullptr && _isPromise(ctx, next, exception),
      );
    } finally {
      calloc.free(exception);
      jSStringRelease(script);
      if (url != nullptr) jSStringRelease(url);
    }
  }

  bool _isPromise(Pointer ctx, Pointer value, Pointer<Pointer> exception) {
    if (jSValueIsObject(ctx, value) == 0) return false;

    bool hasMethod(String name) {
      final property = _makeString(name);
      try {
        final method = jSObjectGetProperty(ctx, value, property, exception);
        return exception.value == nullptr &&
            method != nullptr &&
            jSValueIsObject(ctx, method) != 0 &&
            jSObjectIsFunction(ctx, method) != 0;
      } finally {
        jSStringRelease(property);
      }
    }

    return hasMethod('then') && hasMethod('catch');
  }

  @override
  String jsonStringify(JsEvalResult jsValue) => _consumeString(
    jSValueCreateJSONString(
      context.pointer,
      jsValue.rawResult as Pointer,
      0,
      nullptr,
    ),
  );

  @override
  void dispose() {
    if (_result != nullptr) {
      jSValueUnprotect(context.pointer, _result);
      _result = nullptr;
    }
    for (final scope in _sourceContexts.values) {
      jSGlobalContextRelease(scope);
    }
    _sourceContexts.clear();
    super.dispose();
  }
}
