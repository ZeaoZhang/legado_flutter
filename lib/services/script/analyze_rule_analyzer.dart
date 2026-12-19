/// Simple rule analyzer for JSoup and XPath parsing
/// This is separate from the main RuleAnalyzer which handles complex JavaScript execution
class AnalyzeRuleAnalyzer {
  String _rule = '';
  String elementsType = ''; // Default to no operator

  AnalyzeRuleAnalyzer(String rule) {
    _rule = rule;
  }

  /// Trim whitespace
  void trim() {
    _rule = _rule.trim();
  }

  /// Split rule by separators and determine logic type
  List<String> splitRule(List<String> separators) {
    elementsType = '';
    if (separators.isEmpty) return [_rule];

    final scan = _scanSeparators(separators);
    final separator = scan.separator;
    if (separator == null) return [_rule];

    elementsType = separator;
    final parts = <String>[];
    var start = 0;
    for (final position in scan.positions) {
      final part = _rule.substring(start, position).trim();
      if (part.isNotEmpty) parts.add(part);
      start = position + separator.length;
    }

    final tail = _rule.substring(start).trim();
    if (tail.isNotEmpty) parts.add(tail);
    return parts.isEmpty ? [_rule] : parts;
  }

  ({String? separator, List<int> positions}) _scanSeparators(
    List<String> separators,
  ) {
    final positions = <int>[];
    final groups = <String>[];
    String? selectedSeparator;
    String? quote;
    var inJsBlock = false;

    for (var i = 0; i < _rule.length; i++) {
      final char = _rule[i];
      if (quote != null) {
        if (char.codeUnitAt(0) == 92) {
          i++;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }

      if (inJsBlock) {
        if (char.codeUnitAt(0) == 92) {
          i++;
        } else if (char == '"' || char == "'" || char == '`') {
          quote = char;
        } else if (_rule.startsWith('</js>', i)) {
          inJsBlock = false;
          i += 4;
        }
        continue;
      }

      if (char.codeUnitAt(0) == 92) {
        i++;
        continue;
      }
      if (_rule.startsWith('<js>', i) || _rule.startsWith('@js:', i)) {
        inJsBlock = true;
        i += 3;
        continue;
      }

      if (_startsWithDirective(i)) {
        i += 4;
        continue;
      }

      if (char == '"' || char == "'") {
        quote = char;
        continue;
      }

      if (char == '[') {
        groups.add(']');
        continue;
      }
      if (char == '(') {
        groups.add(')');
        continue;
      }
      if (char == '{') {
        groups.add('}');
        continue;
      }
      if (groups.isNotEmpty && char == groups.last) {
        groups.removeLast();
        continue;
      }
      if (groups.isNotEmpty) continue;
      if (_rule.startsWith('##', i)) break;

      // The text after `##` is a replacement rule payload; delimiters there
      // belong to the regex/replacement rather than the outer rule chain.
      if (_rule.startsWith('##', i)) break;

      final candidate = selectedSeparator;
      if (candidate != null) {
        if (_rule.startsWith(candidate, i)) {
          positions.add(i);
          i += candidate.length - 1;
        }
        continue;
      }

      for (final separator in separators) {
        if (separator.isNotEmpty && _rule.startsWith(separator, i)) {
          selectedSeparator = separator;
          positions.add(i);
          i += separator.length - 1;
          break;
        }
      }
    }

    return (separator: selectedSeparator, positions: positions);
  }

  bool _startsWithDirective(int index) =>
      _rule.startsWith('@css:', index) ||
      _rule.startsWith('@get:', index) ||
      _rule.startsWith('@put:', index);
}
