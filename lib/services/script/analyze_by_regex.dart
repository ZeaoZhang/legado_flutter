/// Regex analyzer for Legado book sources
/// This is the Dart/Flutter equivalent of Android's AnalyzeByRegex.kt
///
/// Supports regex matching with group extraction and replacement
library;

import 'package:legado_ios/utils/logger.dart';

/// Analyze content using regular expressions
class AnalyzeByRegex {
  /// Get element using regex
  static dynamic getElement(String content, List<String> rules) {
    if (rules.isEmpty) {
      return null;
    }

    try {
      String currentContent = content;

      for (final ruleStr in rules) {
        final result = _applyRule(currentContent, ruleStr);
        if (result == null) {
          return null;
        }
        currentContent = result.toString();
      }

      return currentContent;
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Get element error: $e');
      return null;
    }
  }

  /// Get elements using regex (returns list)
  static List<dynamic> getElements(String content, List<String> rules) {
    if (rules.isEmpty) {
      return [];
    }

    try {
      final results = <dynamic>[];
      String currentContent = content;

      // Apply all but last rule to narrow down content
      for (int i = 0; i < rules.length - 1; i++) {
        final result = _applyRule(currentContent, rules[i]);
        if (result == null) {
          return [];
        }
        currentContent = result.toString();
      }

      // Last rule might return multiple matches
      final lastRule = rules.last;
      final pattern = _extractPattern(lastRule);

      if (pattern == null) {
        return [currentContent];
      }

      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      final matches = regex.allMatches(currentContent);

      if (matches.isEmpty) {
        return [];
      }

      // Check if we should extract groups
      final groups = _extractGroups(lastRule);

      for (final match in matches) {
        if (groups.isNotEmpty) {
          // Extract specific groups
          final matchResults = <String>[];
          for (final groupIndex in groups) {
            if (groupIndex >= 0 && groupIndex <= match.groupCount) {
              final groupValue = match.group(groupIndex);
              if (groupValue != null) {
                matchResults.add(groupValue);
              }
            }
          }

          if (matchResults.isNotEmpty) {
            if (matchResults.length == 1) {
              results.add(matchResults[0]);
            } else {
              results.add(matchResults);
            }
          }
        } else {
          // Return full match
          final fullMatch = match.group(0);
          if (fullMatch != null) {
            results.add(fullMatch);
          }
        }
      }

      return results;
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Get elements error: $e');
      return [];
    }
  }

  /// Get string using regex
  static String? getString(String content, List<String> rules) {
    final result = getElement(content, rules);
    return result?.toString();
  }

  /// Get string list using regex
  static List<String> getStringList(String content, List<String> rules) {
    final results = getElements(content, rules);
    return results.map((e) => e.toString()).toList();
  }

  /// Apply a single regex rule
  static dynamic _applyRule(String content, String rule) {
    try {
      final pattern = _extractPattern(rule);
      if (pattern == null) {
        return content;
      }

      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      final match = regex.firstMatch(content);

      if (match == null) {
        return null;
      }

      // Check if specific groups are requested
      final groups = _extractGroups(rule);

      if (groups.isEmpty) {
        // Return full match
        return match.group(0);
      }

      // Return specific groups
      if (groups.length == 1) {
        final groupIndex = groups[0];
        if (groupIndex >= 0 && groupIndex <= match.groupCount) {
          return match.group(groupIndex);
        }
        return null;
      }

      // Multiple groups - return as list
      final results = <String>[];
      for (final groupIndex in groups) {
        if (groupIndex >= 0 && groupIndex <= match.groupCount) {
          final groupValue = match.group(groupIndex);
          if (groupValue != null) {
            results.add(groupValue);
          }
        }
      }

      return results;
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Apply rule error: $e');
      return null;
    }
  }

  /// Extract regex pattern from rule
  /// Rules can be:
  /// - `<pattern>` - just the pattern
  /// - `<pattern>`$`<group>` - pattern with group extraction
  /// - `<pattern>`##`<replacement>` - pattern with replacement
  static String? _extractPattern(String rule) {
    // Split by ## for replacement rules
    final replacementSplit = rule.split('##');
    String patternPart = replacementSplit[0];

    // Split by $ for group extraction
    final groupSplit = patternPart.split('\$');
    if (groupSplit.isNotEmpty) {
      return groupSplit[0];
    }

    return rule;
  }

  /// Extract group numbers from rule
  /// Supports: $1, $2, $0, etc.
  static List<int> _extractGroups(String rule) {
    final groups = <int>[];

    // Find all $n patterns
    final pattern = RegExp(r'\$(\d+)');
    final matches = pattern.allMatches(rule);

    for (final match in matches) {
      final groupStr = match.group(1);
      if (groupStr != null) {
        final groupNum = int.tryParse(groupStr);
        if (groupNum != null && !groups.contains(groupNum)) {
          groups.add(groupNum);
        }
      }
    }

    return groups;
  }

  /// Replace using regex
  static String replace(
    String content,
    String pattern,
    String replacement, {
    bool replaceAll = true,
  }) {
    try {
      final regex = RegExp(pattern, multiLine: true, dotAll: true);

      if (replaceAll) {
        return content.replaceAll(regex, replacement);
      } else {
        return content.replaceFirst(regex, replacement);
      }
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Replace error: $e');
      return content;
    }
  }

  /// Match regex and return groups
  static List<String>? match(String content, String pattern) {
    try {
      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      final match = regex.firstMatch(content);

      if (match == null) {
        return null;
      }

      final groups = <String>[];
      for (int i = 0; i <= match.groupCount; i++) {
        final group = match.group(i);
        if (group != null) {
          groups.add(group);
        }
      }

      return groups.isEmpty ? null : groups;
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Match error: $e');
      return null;
    }
  }

  /// Match all occurrences
  static List<List<String>> matchAll(String content, String pattern) {
    final allMatches = <List<String>>[];

    try {
      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      final matches = regex.allMatches(content);

      for (final match in matches) {
        final groups = <String>[];
        for (int i = 0; i <= match.groupCount; i++) {
          final group = match.group(i);
          if (group != null) {
            groups.add(group);
          }
        }

        if (groups.isNotEmpty) {
          allMatches.add(groups);
        }
      }
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Match all error: $e');
    }

    return allMatches;
  }

  /// Test if pattern matches
  static bool test(String content, String pattern) {
    try {
      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      return regex.hasMatch(content);
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Test error: $e');
      return false;
    }
  }

  /// Extract text between two markers
  static String? extractBetween(
    String content,
    String startMarker,
    String endMarker, {
    bool greedy = false,
  }) {
    try {
      final escapedStart = RegExp.escape(startMarker);
      final escapedEnd = RegExp.escape(endMarker);

      final pattern = greedy
          ? '$escapedStart(.*?)$escapedEnd'
          : '$escapedStart(.*?)$escapedEnd';

      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      final match = regex.firstMatch(content);

      return match?.group(1);
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByRegex] Extract between error: $e');
      return null;
    }
  }

  /// Extract all text between markers
  static List<String> extractAllBetween(
    String content,
    String startMarker,
    String endMarker, {
    bool greedy = false,
  }) {
    final results = <String>[];

    try {
      final escapedStart = RegExp.escape(startMarker);
      final escapedEnd = RegExp.escape(endMarker);

      final pattern = greedy
          ? '$escapedStart(.*?)$escapedEnd'
          : '$escapedStart(.*?)$escapedEnd';

      final regex = RegExp(pattern, multiLine: true, dotAll: true);
      final matches = regex.allMatches(content);

      for (final match in matches) {
        final group = match.group(1);
        if (group != null) {
          results.add(group);
        }
      }
    } catch (e) {
      AppLogger.instance.debug(
        '[AnalyzeByRegex] Extract all between error: $e',
      );
    }

    return results;
  }
}
