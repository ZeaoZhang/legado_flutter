// ignore_for_file: unnecessary_string_escapes

import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

/// jsLib 预处理器
///
/// 处理 Android Rhino/Nashorn 引擎特有的 Java 互操作代码，
/// 使其能在 QuickJS/JavaScriptCore 中正常执行。
///
/// 处理策略：
/// 1. 剥离无法模拟的 Android 特有代码
/// 2. 替换可用纯 JS 实现的功能
/// 3. 注入必要的 Polyfill
class JsLibPreprocessor {
  static final JsLibPreprocessor instance = JsLibPreprocessor._();

  JsLibPreprocessor._();

  /// Android 特有代码检测模式
  static final List<RegExp> _androidPatterns = [
    RegExp(r'new\s+JavaImporter\s*\('),
    RegExp(r'Packages\.'),
    RegExp(r'com\.jayway\.jsonpath'),
    RegExp(r'io\.legado\.app'),
    RegExp(r'new\s+java\.lang\.String'),
  ];

  /// 检查 jsLib 是否包含 Android 特有代码
  bool containsAndroidCode(String jsLib) {
    for (final pattern in _androidPatterns) {
      if (pattern.hasMatch(jsLib)) {
        return true;
      }
    }
    return false;
  }

  /// 预处理 jsLib
  ///
  /// 返回处理后的代码，可在 QuickJS 中安全执行
  String preprocess(String jsLib) {
    if (jsLib.isEmpty) return jsLib;

    String processed = jsLib;

    // 注意：QuickJS 完全支持 ES6 箭头函数，无需转换。
    // 之前的箭头函数转换代码会破坏多行箭头表达式（如返回数组），已移除。

    // Repeated var declarations are valid JavaScript. Removing one by name
    // can drop locals from another function, including all names in its list.
    processed = _convertTopLevelLetToVar(processed);

    // 检测是否需要处理 Android 特有代码
    if (!containsAndroidCode(processed)) {
      if (kDebugMode) {
        AppLogger.instance.debug('[JsLibPreprocessor] 仅处理变量声明，无 Android 特有代码');
        // 输出处理后代码的前 500 字符用于调试
        final preview = processed.length > 500
            ? processed.substring(0, 500)
            : processed;
        AppLogger.instance.debug('[JsLibPreprocessor] 处理后代码预览: $preview...');
      }
      return processed;
    }

    if (kDebugMode) {
      AppLogger.instance.debug('[JsLibPreprocessor] 检测到 Android 特有代码，开始预处理');
    }

    // 1. 处理 JavaImporter 模式
    processed = _processJavaImporter(processed);

    // 2. 处理 Packages.* 调用
    processed = _processPackages(processed);

    // 3. 处理 com.jayway.jsonpath
    processed = _processJsonPath(processed);

    // 4. 处理 io.legado.app 调用
    processed = _processLegadoApp(processed);

    // 5. 处理 java.lang.String 直接使用
    processed = _processJavaLangString(processed);

    // 6. 注入 Polyfill（放在代码开头）
    final polyfill = _generatePolyfill();
    processed = '$polyfill\n\n// ===== 原始 jsLib（已预处理）=====\n$processed';

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[JsLibPreprocessor] 预处理完成，代码长度: ${processed.length}',
      );
    }

    return processed;
  }

  /// 将顶层 let 声明转换为 var
  ///
  /// 通过跟踪花括号嵌套深度来识别顶层声明
  /// 只有深度为 0 时的 let 声明才会被转换
  String _convertTopLevelLetToVar(String code) {
    final result = StringBuffer();
    int braceDepth = 0;
    int i = 0;

    while (i < code.length) {
      // 跟踪花括号深度
      if (code[i] == '{') {
        braceDepth++;
        result.write(code[i]);
        i++;
        continue;
      }
      if (code[i] == '}') {
        braceDepth--;
        result.write(code[i]);
        i++;
        continue;
      }

      // 检查是否是 let 关键字（只在顶层处理）
      if (braceDepth == 0 &&
          i + 3 <= code.length &&
          code.substring(i, i + 3) == 'let') {
        // 确保 let 是一个完整的关键字（前后是边界字符）
        final beforeOk = i == 0 || !_isIdentifierChar(code[i - 1]);
        final afterOk = i + 3 >= code.length || !_isIdentifierChar(code[i + 3]);

        if (beforeOk && afterOk) {
          // 转换 let 为 var
          result.write('var');
          i += 3;
          continue;
        }
      }

      result.write(code[i]);
      i++;
    }

    return result.toString();
  }

  /// 检查字符是否可以作为标识符的一部分
  bool _isIdentifierChar(String char) {
    if (char.isEmpty) return false;
    final c = char.codeUnitAt(0);
    return (c >= 65 && c <= 90) || // A-Z
        (c >= 97 && c <= 122) || // a-z
        (c >= 48 && c <= 57) || // 0-9
        c == 95 || // _
        c == 36; // $
  }

  /// 处理 JavaImporter 模式
  ///
  /// 输入:
  /// ```javascript
  /// var javaImport = new JavaImporter();
  /// javaImport.importClass(Packages.android.util.Base64, ...);
  /// with (javaImport) {
  ///   function foo() { ... }
  /// }
  /// ```
  ///
  /// 输出:
  /// ```javascript
  /// var javaImport = {};
  /// // javaImport.importClass removed
  /// // with block extracted:
  /// function foo() { ... }
  /// ```
  String _processJavaImporter(String code) {
    // 替换 new JavaImporter() 为空对象
    code = code.replaceAllMapped(
      RegExp(r'(var\s+\w+\s*=\s*)new\s+JavaImporter\s*\(\s*\)'),
      (match) => '${match.group(1)}{}',
    );

    // 删除 importClass 调用
    code = code.replaceAll(
      RegExp(r'\w+\.importClass\s*\([^)]*\)\s*;?', multiLine: true),
      '// [已移除] importClass 调用',
    );

    // 删除 importPackage 调用（支持多行参数）
    // 匹配模式: javaImport.importPackage(\n  Packages.xxx,\n  Packages.yyy\n)
    code = code.replaceAll(
      RegExp(
        r'\w+\.importPackage\s*\([^)]*\)\s*;?',
        multiLine: true,
        dotAll: true,
      ),
      '// [已移除] importPackage 调用',
    );

    // 处理 with (javaImport) { ... } 块 - 提取内部代码
    code = _extractWithBlock(code);

    return code;
  }

  /// 提取 with 块内部代码
  String _extractWithBlock(String code) {
    // 匹配 with (变量名) { ... }
    final withPattern = RegExp(r'with\s*\(\s*\w+\s*\)\s*\{', multiLine: true);

    final matches = withPattern.allMatches(code).toList();
    if (matches.isEmpty) return code;

    // 从后往前处理，避免索引偏移
    for (int i = matches.length - 1; i >= 0; i--) {
      final match = matches[i];
      final startIndex = match.start;
      final braceStart = match.end - 1; // { 的位置

      // 找到匹配的 }
      int braceCount = 1;
      int endIndex = braceStart + 1;
      while (endIndex < code.length && braceCount > 0) {
        if (code[endIndex] == '{') {
          braceCount++;
        } else if (code[endIndex] == '}') {
          braceCount--;
        }
        endIndex++;
      }

      if (braceCount == 0) {
        // 提取 with 块内部内容
        final innerContent = code.substring(braceStart + 1, endIndex - 1);
        // 替换整个 with 块为内部内容
        code =
            '${code.substring(0, startIndex)}// [with 块已展开]\n$innerContent${code.substring(endIndex)}';
      }
    }

    return code;
  }

  /// 处理 Packages.* 调用
  String _processPackages(String code) {
    // Packages.java.lang.System.currentTimeMillis() -> Date.now()
    code = code.replaceAll(
      RegExp(r'Packages\.java\.lang\.System\.currentTimeMillis\s*\(\s*\)'),
      'Date.now()',
    );

    // Packages.java.lang.System.err.println(...) -> console.error(...)
    code = code.replaceAllMapped(
      RegExp(r'Packages\.java\.lang\.System\.err\.println\s*\(([^)]*)\)'),
      (match) => 'console.error(${match.group(1)})',
    );

    // Packages.android.util.Base64.encodeToString(bytes, flags) -> __polyfill_base64Encode(bytes)
    code = code.replaceAllMapped(
      RegExp(
        r'Packages\.android\.util\.Base64\.encodeToString\s*\(\s*([^,]+)\s*,\s*[^)]+\s*\)',
      ),
      (match) => '__polyfill_base64Encode(${match.group(1)})',
    );

    // Packages.android.util.Base64.decode(str, flags) -> __polyfill_base64Decode(str)
    code = code.replaceAllMapped(
      RegExp(
        r'Packages\.android\.util\.Base64\.decode\s*\(\s*([^,]+)\s*,\s*[^)]+\s*\)',
      ),
      (match) => '__polyfill_base64Decode(${match.group(1)})',
    );

    // Packages.android.util.Base64.NO_WRAP -> 2
    code = code.replaceAll(
      RegExp(r'Packages\.android\.util\.Base64\.NO_WRAP'),
      '2',
    );

    // 处理剩余的 Packages.* 调用 - 添加警告注释
    code = code.replaceAllMapped(RegExp(r'Packages\.([a-zA-Z0-9_.]+)'), (
      match,
    ) {
      final fullPath = match.group(1) ?? '';
      // 如果是已经处理过的模式，跳过
      if (fullPath.startsWith('java.lang.System') ||
          fullPath.startsWith('android.util.Base64')) {
        return match.group(0)!;
      }
      return '/* [不支持] Packages.$fullPath */ undefined';
    });

    return code;
  }

  /// 处理 com.jayway.jsonpath
  String _processJsonPath(String code) {
    // com.jayway.jsonpath.JsonPath.read(json, path) -> __polyfill_jsonPath(json, path)
    code = code.replaceAllMapped(
      RegExp(
        r'com\.jayway\.jsonpath\.JsonPath\.read\s*\(\s*([^,]+)\s*,\s*([^)]+)\s*\)',
      ),
      (match) => '__polyfill_jsonPath(${match.group(1)}, ${match.group(2)})',
    );

    return code;
  }

  /// 处理 io.legado.app 调用
  String _processLegadoApp(String code) {
    // Packages.io.legado.app.model.analyzeRule.AnalyzeRule() -> 警告
    code = code.replaceAll(
      RegExp(r'Packages\.io\.legado\.app\.[a-zA-Z0-9_.()]+'),
      '/* [不支持] Legado Android API */ null',
    );

    return code;
  }

  /// 处理 java.lang.String 直接使用
  String _processJavaLangString(String code) {
    // new java.lang.String(str).getBytes(charset) -> __polyfill_strToBytes(str, charset)
    code = code.replaceAllMapped(
      RegExp(
        r'new\s+java\.lang\.String\s*\(\s*([^)]+)\s*\)\.getBytes\s*\(\s*([^)]*)\s*\)',
      ),
      (match) {
        final str = match.group(1) ?? '';
        final charset = match.group(2)?.trim();
        if (charset != null && charset.isNotEmpty) {
          return '__polyfill_strToBytes($str, $charset)';
        } else {
          return '__polyfill_strToBytes($str, "UTF-8")';
        }
      },
    );

    return code;
  }

  /// 生成 Polyfill 代码
  String _generatePolyfill() {
    return '''
// ===== Android API Polyfill (自动生成) =====

// Base64 编码 (bytes -> string)
function __polyfill_base64Encode(bytes) {
  if (typeof java !== 'undefined' && java.base64Encode) {
    // 如果是字节数组，先转为字符串
    if (Array.isArray(bytes)) {
      var str = java.bytesToStr(JSON.stringify(bytes), 'UTF-8');
      return java.base64Encode(str);
    }
    return java.base64Encode(bytes);
  }
  // 降级：使用内置 btoa（如果可用）
  if (typeof btoa === 'function') {
    return btoa(String(bytes));
  }
  console.error('[Polyfill] base64Encode 不可用');
  return '';
}

// Base64 解码 (string -> bytes)
function __polyfill_base64Decode(str) {
  if (typeof java !== 'undefined' && java.base64DecodeToByteArray) {
    return java.base64DecodeToByteArray(str);
  }
  if (typeof java !== 'undefined' && java.base64Decode) {
    return java.base64Decode(str);
  }
  // 降级：使用内置 atob（如果可用）
  if (typeof atob === 'function') {
    return atob(str);
  }
  console.error('[Polyfill] base64Decode 不可用');
  return '';
}

// 字符串转字节数组
function __polyfill_strToBytes(str, charset) {
  if (typeof java !== 'undefined' && java.strToBytes) {
    return java.strToBytes(str, charset || 'UTF-8');
  }
  // 降级：简单 UTF-8 编码
  var bytes = [];
  for (var i = 0; i < str.length; i++) {
    var code = str.charCodeAt(i);
    if (code < 128) {
      bytes.push(code);
    } else if (code < 2048) {
      bytes.push(192 | (code >> 6));
      bytes.push(128 | (code & 63));
    } else {
      bytes.push(224 | (code >> 12));
      bytes.push(128 | ((code >> 6) & 63));
      bytes.push(128 | (code & 63));
    }
  }
  return bytes;
}

// 简易 JSONPath 实现
function __polyfill_jsonPath(json, path) {
  try {
    // 解析 JSON（如果是字符串）
    var data = typeof json === 'string' ? JSON.parse(json) : json;

    // 简单路径解析: \$.key1.key2[0].key3
    // 移除开头的 \$ 和可选的 .
    var cleanPath = path.replace(/^\$\.?/, '');
    // 按 . 分割，但忽略方括号内的 .
    var parts = cleanPath.split('.');

    var result = data;
    for (var i = 0; i < parts.length && result != null; i++) {
      var part = parts[i];
      if (!part) continue;

      // 处理数组索引: key[0] 或 key[0:4]
      var bracketIdx = part.indexOf('[');
      if (bracketIdx > 0) {
        var key = part.substring(0, bracketIdx);
        result = result[key];
        if (result == null) continue;

        // 提取索引部分
        var indexPart = part.substring(bracketIdx);
        var colonIdx = indexPart.indexOf(':');
        if (colonIdx > 0) {
          // 切片: [0:4]
          var startIdx = parseInt(indexPart.substring(1, colonIdx));
          var endIdx = parseInt(indexPart.substring(colonIdx + 1, indexPart.length - 1));
          result = Array.isArray(result) ? result.slice(startIdx, endIdx) : result;
        } else {
          // 单个索引: [0]
          var idx = parseInt(indexPart.substring(1, indexPart.length - 1));
          result = result[idx];
        }
      } else if (bracketIdx === 0) {
        // 纯索引如 [0]
        var idx = parseInt(part.substring(1, part.length - 1));
        result = result[idx];
      } else {
        // 普通键
        result = result[part];
      }
    }

    return result;
  } catch (e) {
    console.error('[Polyfill] jsonPath 错误:', error: e);
    return null;
  }
}

// 模拟 JavaImporter（空实现）
function JavaImporter() {
  this.importClass = function() {};
  this.importPackage = function() {};
}

// ===== Hutool 工具类 Polyfill =====

// DigestUtil - 摘要工具类
// 对齐 cn.hutool.crypto.digest.DigestUtil
var DigestUtil = {
  // MD5 十六进制
  md5Hex: function(str) {
    if (typeof java !== 'undefined' && java.md5Hex) {
      return java.md5Hex(String(str));
    }
    // 降级：使用纯 JS MD5 实现
    return __polyfill_md5(String(str));
  },
  // SHA1 十六进制
  sha1Hex: function(str) {
    if (typeof java !== 'undefined' && java.sha1Hex) {
      return java.sha1Hex(String(str));
    }
    console.error('[Polyfill] sha1Hex 不可用');
    return '';
  },
  // SHA256 十六进制
  sha256Hex: function(str) {
    if (typeof java !== 'undefined' && java.sha256Hex) {
      return java.sha256Hex(String(str));
    }
    console.error('[Polyfill] sha256Hex 不可用');
    return '';
  }
};

// StrUtil - 字符串工具类
// 对齐 cn.hutool.core.util.StrUtil
var StrUtil = {
  // 字符串反转
  reverse: function(str) {
    if (str == null) return '';
    return String(str).split('').reverse().join('');
  },
  // 判断是否为空
  isEmpty: function(str) {
    return str == null || String(str).length === 0;
  },
  // 判断是否不为空
  isNotEmpty: function(str) {
    return !this.isEmpty(str);
  },
  // 判断是否为空白
  isBlank: function(str) {
    return str == null || String(str).trim().length === 0;
  },
  // 判断是否不为空白
  isNotBlank: function(str) {
    return !this.isBlank(str);
  }
};

// Base64 - Base64 编解码
// 对齐 cn.hutool.core.codec.Base64
var Base64 = {
  // 编码
  encode: function(data) {
    return __polyfill_base64Encode(data);
  },
  // 解码
  decode: function(str) {
    return __polyfill_base64Decode(str);
  }
};

// 纯 JS MD5 实现（降级方案）
function __polyfill_md5(string) {
  function md5cycle(x, k) {
    var a = x[0], b = x[1], c = x[2], d = x[3];
    a = ff(a, b, c, d, k[0], 7, -680876936);
    d = ff(d, a, b, c, k[1], 12, -389564586);
    c = ff(c, d, a, b, k[2], 17, 606105819);
    b = ff(b, c, d, a, k[3], 22, -1044525330);
    a = ff(a, b, c, d, k[4], 7, -176418897);
    d = ff(d, a, b, c, k[5], 12, 1200080426);
    c = ff(c, d, a, b, k[6], 17, -1473231341);
    b = ff(b, c, d, a, k[7], 22, -45705983);
    a = ff(a, b, c, d, k[8], 7, 1770035416);
    d = ff(d, a, b, c, k[9], 12, -1958414417);
    c = ff(c, d, a, b, k[10], 17, -42063);
    b = ff(b, c, d, a, k[11], 22, -1990404162);
    a = ff(a, b, c, d, k[12], 7, 1804603682);
    d = ff(d, a, b, c, k[13], 12, -40341101);
    c = ff(c, d, a, b, k[14], 17, -1502002290);
    b = ff(b, c, d, a, k[15], 22, 1236535329);
    a = gg(a, b, c, d, k[1], 5, -165796510);
    d = gg(d, a, b, c, k[6], 9, -1069501632);
    c = gg(c, d, a, b, k[11], 14, 643717713);
    b = gg(b, c, d, a, k[0], 20, -373897302);
    a = gg(a, b, c, d, k[5], 5, -701558691);
    d = gg(d, a, b, c, k[10], 9, 38016083);
    c = gg(c, d, a, b, k[15], 14, -660478335);
    b = gg(b, c, d, a, k[4], 20, -405537848);
    a = gg(a, b, c, d, k[9], 5, 568446438);
    d = gg(d, a, b, c, k[14], 9, -1019803690);
    c = gg(c, d, a, b, k[3], 14, -187363961);
    b = gg(b, c, d, a, k[8], 20, 1163531501);
    a = gg(a, b, c, d, k[13], 5, -1444681467);
    d = gg(d, a, b, c, k[2], 9, -51403784);
    c = gg(c, d, a, b, k[7], 14, 1735328473);
    b = gg(b, c, d, a, k[12], 20, -1926607734);
    a = hh(a, b, c, d, k[5], 4, -378558);
    d = hh(d, a, b, c, k[8], 11, -2022574463);
    c = hh(c, d, a, b, k[11], 16, 1839030562);
    b = hh(b, c, d, a, k[14], 23, -35309556);
    a = hh(a, b, c, d, k[1], 4, -1530992060);
    d = hh(d, a, b, c, k[4], 11, 1272893353);
    c = hh(c, d, a, b, k[7], 16, -155497632);
    b = hh(b, c, d, a, k[10], 23, -1094730640);
    a = hh(a, b, c, d, k[13], 4, 681279174);
    d = hh(d, a, b, c, k[0], 11, -358537222);
    c = hh(c, d, a, b, k[3], 16, -722521979);
    b = hh(b, c, d, a, k[6], 23, 76029189);
    a = hh(a, b, c, d, k[9], 4, -640364487);
    d = hh(d, a, b, c, k[12], 11, -421815835);
    c = hh(c, d, a, b, k[15], 16, 530742520);
    b = hh(b, c, d, a, k[2], 23, -995338651);
    a = ii(a, b, c, d, k[0], 6, -198630844);
    d = ii(d, a, b, c, k[7], 10, 1126891415);
    c = ii(c, d, a, b, k[14], 15, -1416354905);
    b = ii(b, c, d, a, k[5], 21, -57434055);
    a = ii(a, b, c, d, k[12], 6, 1700485571);
    d = ii(d, a, b, c, k[3], 10, -1894986606);
    c = ii(c, d, a, b, k[10], 15, -1051523);
    b = ii(b, c, d, a, k[1], 21, -2054922799);
    a = ii(a, b, c, d, k[8], 6, 1873313359);
    d = ii(d, a, b, c, k[15], 10, -30611744);
    c = ii(c, d, a, b, k[6], 15, -1560198380);
    b = ii(b, c, d, a, k[13], 21, 1309151649);
    a = ii(a, b, c, d, k[4], 6, -145523070);
    d = ii(d, a, b, c, k[11], 10, -1120210379);
    c = ii(c, d, a, b, k[2], 15, 718787259);
    b = ii(b, c, d, a, k[9], 21, -343485551);
    x[0] = add32(a, x[0]);
    x[1] = add32(b, x[1]);
    x[2] = add32(c, x[2]);
    x[3] = add32(d, x[3]);
  }
  function cmn(q, a, b, x, s, t) {
    a = add32(add32(a, q), add32(x, t));
    return add32((a << s) | (a >>> (32 - s)), b);
  }
  function ff(a, b, c, d, x, s, t) {
    return cmn((b & c) | ((~b) & d), a, b, x, s, t);
  }
  function gg(a, b, c, d, x, s, t) {
    return cmn((b & d) | (c & (~d)), a, b, x, s, t);
  }
  function hh(a, b, c, d, x, s, t) {
    return cmn(b ^ c ^ d, a, b, x, s, t);
  }
  function ii(a, b, c, d, x, s, t) {
    return cmn(c ^ (b | (~d)), a, b, x, s, t);
  }
  function md51(s) {
    var n = s.length,
      state = [1732584193, -271733879, -1732584194, 271733878], i;
    for (i = 64; i <= s.length; i += 64) {
      md5cycle(state, md5blk(s.substring(i - 64, i)));
    }
    s = s.substring(i - 64);
    var tail = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    for (i = 0; i < s.length; i++)
      tail[i >> 2] |= s.charCodeAt(i) << ((i % 4) << 3);
    tail[i >> 2] |= 0x80 << ((i % 4) << 3);
    if (i > 55) {
      md5cycle(state, tail);
      for (i = 0; i < 16; i++) tail[i] = 0;
    }
    tail[14] = n * 8;
    md5cycle(state, tail);
    return state;
  }
  function md5blk(s) {
    var md5blks = [], i;
    for (i = 0; i < 64; i += 4) {
      md5blks[i >> 2] = s.charCodeAt(i) + (s.charCodeAt(i + 1) << 8) +
        (s.charCodeAt(i + 2) << 16) + (s.charCodeAt(i + 3) << 24);
    }
    return md5blks;
  }
  var hex_chr = '0123456789abcdef'.split('');
  function rhex(n) {
    var s = '', j = 0;
    for (; j < 4; j++)
      s += hex_chr[(n >> (j * 8 + 4)) & 0x0F] + hex_chr[(n >> (j * 8)) & 0x0F];
    return s;
  }
  function hex(x) {
    for (var i = 0; i < x.length; i++) x[i] = rhex(x[i]);
    return x.join('');
  }
  function add32(a, b) {
    return (a + b) & 0xFFFFFFFF;
  }
  if (string == null) return '';
  // 将 UTF-8 字符串转为字节
  var utf8 = unescape(encodeURIComponent(string));
  return hex(md51(utf8));
}

// ===== Polyfill 结束 =====
''';
  }

  /// 获取预处理统计信息
  Map<String, dynamic> getProcessingStats(String original, String processed) {
    return {
      'originalLength': original.length,
      'processedLength': processed.length,
      'containsAndroidCode': containsAndroidCode(original),
      'hasJavaImporter': RegExp(r'new\s+JavaImporter').hasMatch(original),
      'hasPackages': RegExp(r'Packages\.').hasMatch(original),
      'hasJsonPath': RegExp(r'com\.jayway\.jsonpath').hasMatch(original),
      'hasLegadoApp': RegExp(r'io\.legado\.app').hasMatch(original),
    };
  }
}
