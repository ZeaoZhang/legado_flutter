import 'package:legado_ios/services/javascript/js_runtime_compat.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:developer' as developer;
import 'package:html/dom.dart' as dom;

/// JavaScript 执行器
///
/// 使用 flutter_js 执行 Legado 书源规则中的 JavaScript 代码
class JavaScriptExecutor {
  static JavaScriptExecutor? _instance;
  late JavascriptRuntime _runtime;

  static JavaScriptExecutor get instance {
    _instance ??= JavaScriptExecutor._();
    return _instance!;
  }

  JavaScriptExecutor._() {
    _runtime = getJavascriptRuntime();
  }

  /// 执行JS代码
  ///
  /// [jsCode] - JavaScript代码
  /// [variables] - 传入的变量（如 result, baseUrl 等）
  ///
  /// 返回执行结果
  String? executeJs(String jsCode, Map<String, dynamic> variables) {
    developer.log(
      '[JS_EXECUTOR] === Executing JavaScript ===',
      name: 'JavaScriptExecutor',
    );
    developer.log(
      '[JS_EXECUTOR] Variables: ${variables.keys}',
      name: 'JavaScriptExecutor',
    );

    try {
      // 1. 清理和准备JS代码
      final cleanedCode = _cleanJsCode(jsCode);

      // 2. 构建完整的JS代码（注入变量）
      final fullCode = _buildFullJsCode(cleanedCode, variables);

      final previewLength = math.min(100, cleanedCode.length);
      developer.log(
        '[JS_EXECUTOR] Executing: ${cleanedCode.substring(0, previewLength)}...',
        name: 'JavaScriptExecutor',
      );

      // 3. 执行JS
      final result = _runtime.evaluate(fullCode);

      // 4. 处理结果
      if (result.isError) {
        developer.log(
          '[JS_EXECUTOR] JS Error: ${result.stringResult}',
          name: 'JavaScriptExecutor',
          level: 1000,
        );
        return null;
      }

      final resultStr = result.stringResult;
      developer.log(
        '[JS_EXECUTOR] Result: $resultStr',
        name: 'JavaScriptExecutor',
      );

      return resultStr;
    } catch (e, stackTrace) {
      developer.log(
        '[JS_EXECUTOR] Error executing JS',
        name: 'JavaScriptExecutor',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// 清理JS代码（移除 `<js>` 标签等）
  String _cleanJsCode(String code) {
    var cleaned = code.trim();

    // 移除 <js> 和 </js> 标签
    if (cleaned.startsWith('<js>')) {
      cleaned = cleaned.substring(4);
    }
    if (cleaned.endsWith('</js>')) {
      cleaned = cleaned.substring(0, cleaned.length - 5);
    }

    return cleaned.trim();
  }

  /// 构建完整的JS代码（注入变量）
  String _buildFullJsCode(String code, Map<String, dynamic> variables) {
    final buffer = StringBuffer();

    // 1. 注入 JSoup API 模拟函数
    buffer.writeln(_getJSoupHelpers());

    // 2. 注入变量
    variables.forEach((key, value) {
      if (value is String) {
        buffer.writeln("var $key = '${_escapeJsString(value)}';");
      } else if (value is num) {
        buffer.writeln("var $key = $value;");
      } else if (value is bool) {
        buffer.writeln("var $key = $value;");
      } else if (value is List &&
          value.isNotEmpty &&
          value.first is dom.Element) {
        // Element 列表：转换为 JavaScript 对象数组
        final jsArray = _convertElementsToJsObjects(value.cast<dom.Element>());
        buffer.writeln("var $key = $jsArray;");
      } else {
        buffer.writeln("var $key = ${jsonEncode(value)};");
      }
    });

    // 3. 添加用户代码
    buffer.writeln(code);

    return buffer.toString();
  }

  /// 将 Element 列表转换为 JavaScript 对象数组的字符串表示
  String _convertElementsToJsObjects(List<dom.Element> elements) {
    final List<Map<String, dynamic>> jsObjects = [];

    for (final element in elements) {
      jsObjects.add(_elementToJsObject(element));
    }

    return jsonEncode(jsObjects);
  }

  /// 将单个 Element 转换为 JavaScript 对象
  Map<String, dynamic> _elementToJsObject(dom.Element element) {
    return {
      '_type': 'Element',
      'tagName': element.localName,
      'text': element.text,
      'html': element.outerHtml,
      'attributes': Map<String, String>.from(
        element.attributes.map((key, value) => MapEntry(key.toString(), value)),
      ),
      'className': element.className,
      'id': element.id,
      // 递归转换子元素
      'children': element.children
          .map((child) => _elementToJsObject(child))
          .toList(),
    };
  }

  /// 获取 JSoup API 模拟的 JavaScript 辅助函数
  String _getJSoupHelpers() {
    return r'''
// JSoup API 模拟函数（用于支持 @css: + @js: 复合规则）
function _selectFromElement(element, selector) {
  if (!element || !element._type || element._type !== 'Element') {
    return [];
  }

  // 简化的 CSS 选择器匹配
  const results = [];

  // 标签选择器（如 "td", "a", "i"）
  if (/^[a-z]+$/i.test(selector)) {
    const tagName = selector.toLowerCase();
    if (element.tagName === tagName) {
      results.push(element);
    }
    // 递归搜索子元素
    if (element.children) {
      for (const child of element.children) {
        results.push(..._selectFromElement(child, selector));
      }
    }
  }
  // 类选择器（如 ".className"）
  else if (selector.startsWith('.')) {
    const className = selector.substring(1);
    if (element.className && element.className.split(/\\s+/).includes(className)) {
      results.push(element);
    }
    if (element.children) {
      for (const child of element.children) {
        results.push(..._selectFromElement(child, selector));
      }
    }
  }
  // ID 选择器（如 "#id"）
  else if (selector.startsWith('#')) {
    const id = selector.substring(1);
    if (element.id === id) {
      results.push(element);
    }
    if (element.children) {
      for (const child of element.children) {
        results.push(..._selectFromElement(child, selector));
      }
    }
  }

  return results;
}

// 为 Element 对象注入 select() 方法
Object.defineProperty(Object.prototype, 'select', {
  value: function(selector) {
    if (this._type === 'Element') {
      return _selectFromElement(this, selector);
    }
    return [];
  },
  writable: true,
  configurable: true,
  enumerable: false
});

// 为 Element 对象注入 text() 方法
Object.defineProperty(Object.prototype, 'text', {
  value: function() {
    if (this._type === 'Element') {
      return this.text || '';
    }
    return '';
  },
  writable: true,
  configurable: true,
  enumerable: false
});

// 为 Element 对象注入 attr() 方法
Object.defineProperty(Object.prototype, 'attr', {
  value: function(name) {
    if (this._type === 'Element' && this.attributes) {
      return this.attributes[name] || '';
    }
    return '';
  },
  writable: true,
  configurable: true,
  enumerable: false
});
''';
  }

  /// 转义JS字符串
  String _escapeJsString(String str) {
    return str
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll('"', '\\"')
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '\\r')
        .replaceAll('\t', '\\t');
  }

  /// 释放资源
  void dispose() {
    // flutter_js 会自动管理资源
  }
}
