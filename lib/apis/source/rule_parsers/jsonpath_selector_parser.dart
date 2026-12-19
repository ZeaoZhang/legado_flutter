import 'package:json_path/json_path.dart';
import 'dart:convert';
import 'dart:developer' as developer;

/// JSONPath 选择器解析器
///
/// 使用 json_path 包实现 JSONPath 查询功能
class JsonPathSelectorParser {
  /// 执行 JSONPath 查询（向后兼容版本）
  ///
  /// [jsonString] - JSON字符串
  /// [jsonPath] - JSONPath表达式（支持阅读3.0格式，如 -$.data.[*]）
  ///
  /// 返回匹配的结果字符串列表（为了向后兼容，将对象转换为 JSON 字符串）
  List<String> executeJsonPath(String jsonString, String jsonPath) {
    final rawResults = executeJsonPathRaw(jsonString, jsonPath);

    // 将结果转换为字符串列表（向后兼容）
    final results = <String>[];
    if (rawResults is List) {
      for (final value in rawResults) {
        if (value is String) {
          results.add(value);
        } else if (value is num || value is bool) {
          results.add(value.toString());
        } else if (value is Map || value is List) {
          results.add(jsonEncode(value));
        } else {
          results.add(value.toString());
        }
      }
    }

    return results;
  }

  /// 执行 JSONPath 查询（原始结果版本）
  ///
  /// [jsonString] - JSON字符串
  /// [jsonPath] - JSONPath表达式（支持阅读3.0格式，如 -$.data.[*]）
  ///
  /// 返回匹配的原始结果列表（对象、字符串、数字等，不转换为字符串）
  dynamic executeJsonPathRaw(String jsonString, String jsonPath) {
    developer.log(
      '[JSONPATH_PARSER] === Executing JSONPath ===',
      name: 'JsonPathSelectorParser',
    );
    developer.log(
      '[JSONPATH_PARSER] Original JSONPath: $jsonPath',
      name: 'JsonPathSelectorParser',
    );

    try {
      // 1. 检测是否需要反转数组（- 前缀）
      bool shouldReverse = false;
      String actualPath = jsonPath;
      if (jsonPath.startsWith('-')) {
        shouldReverse = true;
        actualPath = jsonPath.substring(1);
        developer.log(
          '[JSONPATH_PARSER] Array reversal requested',
          name: 'JsonPathSelectorParser',
        );
      }

      // 2. 转换阅读3.0 JSONPath 语法为标准语法
      //    阅读3.0: $.data.[*]  →  标准: $.data[*]
      //    阅读3.0: $.data.[0]  →  标准: $.data[0]
      actualPath = actualPath.replaceAll('.[', '[');

      // 3. 关键修复：自动添加 $ 前缀（如果缺失）
      // Legado 原版支持 result.xxx 格式的 JSONPath（不带 $ 前缀）
      // json_path 包要求标准 JSONPath 格式（必须以 $ 开头）
      if (!actualPath.startsWith(r'$')) {
        actualPath = '\$.$actualPath';
        developer.log(
          '[JSONPATH_PARSER] Added missing \$ prefix',
          name: 'JsonPathSelectorParser',
        );
      }

      developer.log(
        '[JSONPATH_PARSER] Normalized JSONPath: $actualPath',
        name: 'JsonPathSelectorParser',
      );

      // 3. 解析JSON
      final jsonData = jsonDecode(jsonString);

      // 4. 执行JSONPath查询
      final path = JsonPath(actualPath);
      final matches = path.read(jsonData);

      // 5. 提取结果值
      final results = <dynamic>[];
      for (final match in matches) {
        results.add(match.value);
      }

      // 6. 如果需要反转数组
      if (shouldReverse && results.isNotEmpty) {
        developer.log(
          '[JSONPATH_PARSER] Reversing array',
          name: 'JsonPathSelectorParser',
        );
        return results.reversed.toList();
      }

      developer.log(
        '[JSONPATH_PARSER] Found ${results.length} results',
        name: 'JsonPathSelectorParser',
      );

      return results;
    } catch (e, stackTrace) {
      developer.log(
        '[JSONPATH_PARSER] Error executing JSONPath',
        name: 'JsonPathSelectorParser',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// 获取单个结果（第一个匹配项）
  ///
  /// 返回第一个匹配的值（字符串格式，向后兼容）
  String? executeJsonPathSingle(String jsonString, String jsonPath) {
    final results = executeJsonPath(jsonString, jsonPath);
    return results.isNotEmpty ? results.first : null;
  }

  /// 获取单个结果（第一个匹配项，原始类型）
  ///
  /// 返回第一个匹配的原始值（对象、字符串、数字等）
  dynamic executeJsonPathSingleRaw(String jsonString, String jsonPath) {
    final results = executeJsonPathRaw(jsonString, jsonPath);
    if (results is List && results.isNotEmpty) {
      return results.first;
    }
    return null;
  }
}
