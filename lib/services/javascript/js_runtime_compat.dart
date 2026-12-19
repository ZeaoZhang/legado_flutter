// JavaScript 运行时兼容层
//
// - 非 Web 平台：转发到 flutter_js 原生实现
// - Web 平台：使用空实现，避免编译到 dart:ffi 相关代码
export 'js_runtime_web_stub.dart' if (dart.library.io) 'js_runtime_native.dart';
