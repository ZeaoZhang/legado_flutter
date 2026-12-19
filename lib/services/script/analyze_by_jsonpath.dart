/// JSONPath analyzer for Legado book sources
/// This is the Dart/Flutter equivalent of Android's AnalyzeByJSonPath.kt
///
/// Supports JSONPath expressions:
/// - $.store.book[*].author - All authors
/// - $..author - Recursive descent
/// - $.store.book[0] - First book
/// - $.store.book[-1] - Last book
/// - $.store.book[0,1] - First two books
/// - $.store.book[0:2] - First two books (slice)
/// - $.store.book[?(@.price < 10)] - Filter (simplified)
library;

import 'dart:convert';

import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';
import 'package:legado_ios/utils/logger.dart';

/// Analyze JSON content using JSONPath expressions
/// Marker class to indicate path was not found (vs finding a null value)
class _PathNotFound {
  const _PathNotFound();
}

const _pathNotFound = _PathNotFound();

class AnalyzeByJSONPath {
  late dynamic _json;

  /// Constructor
  AnalyzeByJSONPath(dynamic content) {
    _json = _parse(content);
  }

  /// Parse content into JSON
  dynamic _parse(dynamic content) {
    if (content is Map || content is List) {
      return content;
    }

    try {
      final jsonString = content.toString().trim();
      return jsonDecode(jsonString);
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByJSONPath] JSON parse error: $e');
      return null;
    }
  }

  /// Get string from JSONPath
  Future<String?> getString(String path) async {
    if (path.isEmpty || _json == null) {
      return null;
    }

    final ruleAnalyzer = AnalyzeRuleAnalyzer(path);
    final rules = ruleAnalyzer.splitRule(['||']);

    if (rules.length == 1) {
      return _getStringSingleRule(path);
    }

    for (final rl in rules) {
      final result = _getStringSingleRule(rl);
      if (result != null && result.isNotEmpty) {
        return result;
      }
    }

    return null;
  }

  String? _getStringSingleRule(String path) {
    // Evaluate path directly to check for _PathNotFound
    final result = _evaluatePath(_json, path);

    // Check if path was not found
    if (result is _PathNotFound) {
      return null;
    }

    // Handle null value from JSON (convert to string "null")
    if (result == null) {
      return 'null';
    }

    if (result is String) {
      return result;
    }

    if (result is List) {
      return result.map((e) => e?.toString() ?? 'null').join('\n');
    }

    return result.toString();
  }

  /// Get string list from JSONPath
  Future<List<String>> getStringList(String path) async {
    if (path.isEmpty || _json == null) {
      return [];
    }

    final result = await getList(path);
    if (result == null || result.isEmpty) {
      return [];
    }

    return result.map((e) {
      if (e is String) {
        return e;
      }
      return e.toString();
    }).toList();
  }

  /// Get list from JSONPath
  Future<List<dynamic>?> getList(String path) async {
    if (path.isEmpty || _json == null) {
      return null;
    }

    final ruleAnalyzer = AnalyzeRuleAnalyzer(path);
    final rules = ruleAnalyzer.splitRule(['||']);

    if (rules.length == 1) {
      return _getListSingleRule(path);
    }

    for (final rl in rules) {
      final result = await _getListSingleRule(rl);
      if (result != null && result.isNotEmpty) {
        return result;
      }
    }

    return null;
  }

  Future<List<dynamic>?> _getListSingleRule(String path) async {
    final result = await _getObjectSingleRule(path);
    if (result == null) {
      return null;
    }

    if (result is List) {
      return result;
    }

    return [result];
  }

  /// Get object from JSONPath
  Future<dynamic> getObject(String path) async {
    if (path.isEmpty || _json == null) {
      return null;
    }

    final ruleAnalyzer = AnalyzeRuleAnalyzer(path);
    final rules = ruleAnalyzer.splitRule(['||']);

    if (rules.length == 1) {
      return _getObjectSingleRule(path);
    }

    for (final rl in rules) {
      final result = await _getObjectSingleRule(rl);
      if (result != null) {
        return result;
      }
    }

    return null;
  }

  Future<dynamic> _getObjectSingleRule(String path) async {
    try {
      final result = _evaluatePath(_json, path);
      return result is _PathNotFound ? null : result;
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByJSONPath] Path evaluation error: $e');
      return null;
    }
  }

  /// Evaluate JSONPath expression
  dynamic _evaluatePath(dynamic data, String path) {
    // Normalize path
    String normalizedPath = path.trim();

    // Remove leading $
    if (normalizedPath.startsWith('\$')) {
      normalizedPath = normalizedPath.substring(1);
    }

    // Remove leading .
    if (normalizedPath.startsWith('.')) {
      normalizedPath = normalizedPath.substring(1);
    }

    if (normalizedPath.isEmpty) {
      return data;
    }

    // Handle recursive descent: ..key
    if (normalizedPath.startsWith('.')) {
      return _recursiveDescent(data, normalizedPath.substring(1));
    }

    // Split path into segments
    final segments = _splitPath(normalizedPath);
    dynamic current = data;

    for (final segment in segments) {
      if (current == null || current is _PathNotFound) {
        return _pathNotFound;
      }

      // If current is a list and we're applying a property access (not array notation),
      // apply the segment to each element
      if (current is List && !segment.startsWith('[') && segment != '*') {
        final results = [];
        for (final item in current) {
          final result = _evaluateSegment(item, segment);
          if (result is! _PathNotFound) {
            if (result is List) {
              results.addAll(result);
            } else {
              results.add(result);
            }
          }
        }
        current = results.isEmpty ? _pathNotFound : results;
      } else {
        current = _evaluateSegment(current, segment);
      }
    }

    return current;
  }

  /// Split JSONPath into segments
  List<String> _splitPath(String path) {
    final segments = <String>[];
    final buffer = StringBuffer();
    bool inBracket = false;

    for (int i = 0; i < path.length; i++) {
      final char = path[i];

      if (char == '[') {
        if (buffer.isNotEmpty) {
          segments.add(buffer.toString());
          buffer.clear();
        }
        inBracket = true;
        buffer.write(char);
      } else if (char == ']') {
        buffer.write(char);
        if (inBracket) {
          segments.add(buffer.toString());
          buffer.clear();
          inBracket = false;
        }
      } else if (char == '.' && !inBracket) {
        if (buffer.isNotEmpty) {
          segments.add(buffer.toString());
          buffer.clear();
        }
      } else {
        buffer.write(char);
      }
    }

    if (buffer.isNotEmpty) {
      segments.add(buffer.toString());
    }

    return segments;
  }

  /// Evaluate a single path segment
  dynamic _evaluateSegment(dynamic data, String segment) {
    // Handle array notation: [index], [start:end], [*], etc.
    if (segment.startsWith('[')) {
      return _evaluateArrayNotation(data, segment);
    }

    // Handle wildcard: *
    if (segment == '*') {
      if (data is List) {
        return data;
      } else if (data is Map) {
        return data.values.toList();
      }
      return _pathNotFound;
    }

    // Handle property access
    if (data is Map) {
      // Check if key exists to distinguish between "key not found" and "key exists with null value"
      if (data.containsKey(segment)) {
        return data[segment]; // May return null if value is null
      } else {
        return _pathNotFound; // Key does not exist
      }
    }

    return _pathNotFound;
  }

  /// Evaluate array notation: [index], [start:end], [*], etc.
  dynamic _evaluateArrayNotation(dynamic data, String notation) {
    if (data is! List) {
      return _pathNotFound;
    }

    final list = data;

    // Remove brackets
    final content = notation.substring(1, notation.length - 1).trim();

    // Handle wildcard: [*]
    if (content == '*') {
      return list;
    }

    // Handle multiple indexes: [0,2,4]
    if (content.contains(',')) {
      final indexes = content.split(',').map((s) => s.trim()).toList();
      final result = [];

      for (final indexStr in indexes) {
        if (indexStr.contains(':')) {
          // Slice notation within comma list
          final sliceResult = _evaluateSlice(list, indexStr);
          if (sliceResult is List) {
            result.addAll(sliceResult);
          }
        } else {
          // Single index
          final index = int.tryParse(indexStr);
          if (index != null) {
            final actualIndex = index < 0 ? list.length + index : index;
            if (actualIndex >= 0 && actualIndex < list.length) {
              result.add(list[actualIndex]);
            }
          }
        }
      }

      return result.isEmpty ? _pathNotFound : result;
    }

    // Handle slice notation: [start:end] or [start:end:step]
    if (content.contains(':')) {
      return _evaluateSlice(list, content);
    }

    // Handle filter expression: [?(@.price < 10)]
    if (content.startsWith('?(')) {
      return _evaluateFilter(list, content);
    }

    // Handle single index: [0], [-1], etc.
    final index = int.tryParse(content);
    if (index != null) {
      final actualIndex = index < 0 ? list.length + index : index;
      if (actualIndex >= 0 && actualIndex < list.length) {
        return list[actualIndex];
      }
    }

    return _pathNotFound;
  }

  /// Evaluate slice notation: start:end:step
  List<dynamic>? _evaluateSlice(List<dynamic> list, String sliceStr) {
    final parts = sliceStr.split(':');

    int? start;
    int? end;
    int step = 1;

    if (parts.isNotEmpty && parts[0].isNotEmpty) {
      start = int.tryParse(parts[0].trim());
    }

    if (parts.length > 1 && parts[1].isNotEmpty) {
      end = int.tryParse(parts[1].trim());
    }

    if (parts.length > 2 && parts[2].isNotEmpty) {
      step = int.tryParse(parts[2].trim()) ?? 1;
    }

    if (step == 0) {
      return null;
    }

    // Normalize start and end
    start ??= 0;
    end ??= list.length;

    if (start < 0) {
      start = list.length + start;
    }
    if (end < 0) {
      end = list.length + end;
    }

    start = start.clamp(0, list.length);
    end = end.clamp(0, list.length);

    // Extract slice
    final result = <dynamic>[];

    if (step > 0) {
      for (int i = start; i < end; i += step) {
        result.add(list[i]);
      }
    } else {
      for (int i = start; i > end; i += step) {
        result.add(list[i]);
      }
    }

    // Return empty list as-is (not _pathNotFound) since an empty slice is valid
    return result;
  }

  /// Evaluate filter expression (simplified)
  List<dynamic>? _evaluateFilter(List<dynamic> list, String filterExpr) {
    // Very simplified filter implementation
    // Only supports basic comparisons like: ?(@.price < 10)

    try {
      // Extract the condition
      final match = RegExp(
        r'\?\(@\.(\w+)\s*([<>=!]+)\s*([^\)]+)\)',
      ).firstMatch(filterExpr);
      if (match == null) {
        return list; // If we can't parse, return all
      }

      final property = match.group(1)!;
      final operator = match.group(2)!;
      final valueStr = match.group(3)!.trim();

      // Parse value (try as number first, then string)
      dynamic compareValue;
      final numValue = num.tryParse(valueStr);
      if (numValue != null) {
        compareValue = numValue;
      } else {
        // Remove quotes if present
        compareValue = valueStr.replaceAll(RegExp(r'''['"]'''), '');
      }

      // Filter items
      final result = <dynamic>[];

      for (final item in list) {
        if (item is! Map) {
          continue;
        }

        final itemValue = item[property];
        if (itemValue == null) {
          continue;
        }

        bool matches = false;

        switch (operator) {
          case '<':
            if (itemValue is num && compareValue is num) {
              matches = itemValue < compareValue;
            }
            break;
          case '<=':
            if (itemValue is num && compareValue is num) {
              matches = itemValue <= compareValue;
            }
            break;
          case '>':
            if (itemValue is num && compareValue is num) {
              matches = itemValue > compareValue;
            }
            break;
          case '>=':
            if (itemValue is num && compareValue is num) {
              matches = itemValue >= compareValue;
            }
            break;
          case '==':
          case '=':
            matches = itemValue.toString() == compareValue.toString();
            break;
          case '!=':
            matches = itemValue.toString() != compareValue.toString();
            break;
        }

        if (matches) {
          result.add(item);
        }
      }

      // Return empty list as-is (not null) since an empty filter result is valid
      return result;
    } catch (e) {
      AppLogger.instance.debug(
        '[AnalyzeByJSONPath] Filter evaluation error: $e',
      );
      return list; // Return all on error
    }
  }

  /// Recursive descent: find all matching properties at any depth
  dynamic _recursiveDescent(dynamic data, String key) {
    final results = [];

    void search(dynamic current) {
      if (current is Map) {
        if (current.containsKey(key)) {
          results.add(current[key]);
        }
        for (final value in current.values) {
          search(value);
        }
      } else if (current is List) {
        for (final item in current) {
          search(item);
        }
      }
    }

    search(data);

    if (results.isEmpty) {
      return _pathNotFound;
    }

    if (results.length == 1) {
      return results[0];
    }

    return results;
  }
}
