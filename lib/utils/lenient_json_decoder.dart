/// 宽松 JSON 解析器
///
/// Legado 书源/RSS源的配置经常使用非标准 JSON 格式：
/// - 单引号代替双引号: {'key': 'value'}
/// - 无引号键名: {key: "value"}
/// - 末尾多余逗号: {"key": "value",}
///
/// 此工具类提供宽松解析能力，兼容这些非标准格式。
/// 对应 Android Legado 中 GSON 的宽松模式。
library;

import 'dart:convert';

/// 宽松 JSON 解码器
class LenientJsonDecoder {
  /// 解析 JSON 字符串（宽松模式）
  ///
  /// 先尝试标准解析，失败后自动尝试宽松解析
  /// 返回解析结果，解析失败返回 null
  static dynamic decode(String json) {
    if (json.isEmpty) return null;

    final trimmed = json.trim();

    // 先尝试标准 JSON 解析
    try {
      return jsonDecode(trimmed);
    } catch (_) {
      // 标准解析失败，尝试宽松解析
    }

    // 宽松解析
    try {
      final normalized = normalize(trimmed);
      return jsonDecode(normalized);
    } catch (_) {
      return null;
    }
  }

  /// 解析 JSON 字符串为 Map（宽松模式）
  static Map<String, dynamic>? decodeMap(String json) {
    final result = decode(json);
    if (result is Map<String, dynamic>) {
      return result;
    }
    if (result is Map) {
      return result.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  /// 解析 JSON 字符串为 List（宽松模式）
  static List<dynamic>? decodeList(String json) {
    final result = decode(json);
    if (result is List) {
      return result;
    }
    return null;
  }

  /// 将非标准 JSON 规范化为标准 JSON
  ///
  /// 处理：
  /// - 单引号 -> 双引号
  /// - 无引号键名 -> 有引号键名
  /// - 末尾多余逗号 -> 移除
  /// - BOM 标记 -> 移除
  static String normalize(String json) {
    if (json.isEmpty) return json;

    String fixed = json.trim();

    // 1. 移除 BOM 标记
    if (fixed.startsWith('\uFEFF')) {
      fixed = fixed.substring(1);
    }

    // 2. 转换单引号为双引号，同时处理无引号键名
    fixed = _normalizeQuotesAndKeys(fixed);

    // 3. 移除末尾多余逗号
    fixed = fixed.replaceAll(RegExp(r',\s*}'), '}');
    fixed = fixed.replaceAll(RegExp(r',\s*]'), ']');

    return fixed;
  }

  /// 规范化引号和键名
  ///
  /// 将单引号转为双引号，为无引号键名添加引号
  static String _normalizeQuotesAndKeys(String json) {
    final buffer = StringBuffer();
    bool inString = false;
    String? stringDelimiter;
    bool escaped = false;

    for (int i = 0; i < json.length; i++) {
      final char = json[i];

      // 处理转义字符
      if (escaped) {
        buffer.write(char);
        escaped = false;
        continue;
      }

      if (char == '\\') {
        buffer.write(char);
        escaped = true;
        continue;
      }

      if (!inString) {
        if (char == '"' || char == "'") {
          // 进入字符串，统一使用双引号
          inString = true;
          stringDelimiter = char;
          buffer.write('"');
        } else if (_isIdentifierStart(char)) {
          // 可能是无引号的键名
          final keyEnd = _findIdentifierEnd(json, i);
          if (keyEnd > i) {
            final key = json.substring(i, keyEnd);
            // 检查后面是否是冒号（键名）
            final afterKey = json.substring(keyEnd).trimLeft();
            if (afterKey.startsWith(':')) {
              // 是键名，添加引号
              buffer.write('"$key"');
              i = keyEnd - 1;
              continue;
            }
          }
          buffer.write(char);
        } else {
          buffer.write(char);
        }
      } else {
        // 在字符串内部
        if (char == stringDelimiter) {
          // 字符串结束
          inString = false;
          stringDelimiter = null;
          buffer.write('"');
        } else if (char == '"' && stringDelimiter == "'") {
          // 单引号字符串内的双引号需要转义
          buffer.write('\\"');
        } else {
          buffer.write(char);
        }
      }
    }

    return buffer.toString();
  }

  /// 检查字符是否是标识符起始字符
  static bool _isIdentifierStart(String char) {
    if (char.isEmpty) return false;
    final code = char.codeUnitAt(0);
    return (code >= 65 && code <= 90) || // A-Z
        (code >= 97 && code <= 122) || // a-z
        char == '_' ||
        char == r'$';
  }

  /// 检查字符是否是标识符字符
  static bool _isIdentifierChar(String char) {
    if (char.isEmpty) return false;
    final code = char.codeUnitAt(0);
    return (code >= 65 && code <= 90) || // A-Z
        (code >= 97 && code <= 122) || // a-z
        (code >= 48 && code <= 57) || // 0-9
        char == '_' ||
        char == r'$';
  }

  /// 查找标识符结束位置
  static int _findIdentifierEnd(String json, int start) {
    int i = start;
    while (i < json.length && _isIdentifierChar(json[i])) {
      i++;
    }
    return i;
  }
}
