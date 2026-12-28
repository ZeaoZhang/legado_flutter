import 'package:html/dom.dart' as dom;

class _CssPseudoConstraint {
  _CssPseudoConstraint(this.name, this.argument, this.marker);

  final String name;
  final String? argument;
  String marker;
}

typedef _CssResultFilters = ({String selector, List<String> filters});

/// CSS 选择器工具类
///
/// 处理 Flutter html 包不支持的 CSS 伪类选择器，包括：
/// - :nth-of-type(n) - 选择同类型的第n个元素
/// - :nth-child(n) - 选择父元素的第n个子元素
/// - :first-child / :first-of-type - 第一个元素
/// - :last-child / :last-of-type - 最后一个元素
class CssSelectorUtils {
  // Jsoup accepts [data-id=0], while the CSS parser requires a quoted value.
  static final _numericAttribute = RegExp(r'(\[[\w:-]+\s*=\s*)(-?\d+)(\s*\])');

  static _CssResultFilters _extractResultFilters(String selector) {
    final base = StringBuffer();
    String? quote;
    var escaped = false;
    var bracketDepth = 0;
    var parenthesisDepth = 0;
    final filters = <String>[];

    for (var index = 0; index < selector.length; index++) {
      final char = selector[index];
      if (quote != null) {
        base.write(char);
        if (escaped) {
          escaped = false;
        } else if (char.codeUnitAt(0) == 92) {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
        base.write(char);
        continue;
      }
      if (char == '[') {
        final numeric = _numericAttribute.matchAsPrefix(selector, index);
        if (numeric != null) {
          base.write('${numeric[1]}"${numeric[2]}"${numeric[3]}');
          index = numeric.end - 1;
          continue;
        }
        bracketDepth++;
        base.write(char);
        continue;
      }
      if (char == ']') {
        if (bracketDepth > 0) bracketDepth--;
        base.write(char);
        continue;
      }
      if (bracketDepth == 0 && char == '(') {
        parenthesisDepth++;
        base.write(char);
        continue;
      }
      if (bracketDepth == 0 && char == ')') {
        if (parenthesisDepth > 0) parenthesisDepth--;
        base.write(char);
        continue;
      }
      if (bracketDepth == 0 && parenthesisDepth == 0 && char == ':') {
        final match = _resultPseudoPattern.matchAsPrefix(
          selector.substring(index),
        );
        if (match != null) {
          filters.add(match.group(1)!.toLowerCase());
          index += match.end - 1;
          continue;
        }
      }
      base.write(char);
    }

    return (selector: base.toString(), filters: filters);
  }

  static bool _hasResultFilters(_CssResultFilters filters) =>
      filters.filters.isNotEmpty;

  static List<dom.Element> _applyResultFilters(
    List<dom.Element> elements,
    _CssResultFilters filters,
  ) {
    var result = elements;
    for (final filter in filters.filters) {
      if (filter == 'first' && result.isNotEmpty) {
        result = [result.first];
      } else if (filter == 'last' && result.isNotEmpty) {
        result = [result.last];
      }
    }
    return result;
  }

  /// 使用 CSS 选择器从元素中选择子元素
  ///
  /// 自动处理 html 包不支持的伪类选择器
  /// [root] 父元素
  /// [selector] CSS 选择器
  /// 返回匹配的元素列表
  static List<dom.Element> querySelectorAllSafe(
    dom.Element root,
    String selector,
  ) {
    final filters = _extractResultFilters(selector);
    if (_hasResultFilters(filters)) {
      final baseSelector = filters.selector.trim().isEmpty
          ? '*'
          : filters.selector;
      return _applyResultFilters(
        querySelectorAllSafe(root, baseSelector),
        filters,
      );
    }

    // 先检查是否包含不支持的伪类选择器
    selector = filters.selector;
    if (containsLegacyPseudoClass(selector)) {
      return _handlePseudoClassSelector(root, selector);
    }

    // 尝试使用标准 CSS 选择器
    try {
      return root.querySelectorAll(selector).toList();
    } catch (e) {
      // 如果失败，尝试手动处理伪类选择器
      final result = _handlePseudoClassSelector(root, selector);
      if (result.isNotEmpty) {
        return result;
      }
      // 最后尝试作为标签名
      try {
        return root.getElementsByTagName(selector).toList();
      } catch (_) {
        return [];
      }
    }
  }

  static List<dom.Element> queryDocumentSelectorAllSafe(
    dom.Document root,
    String selector,
  ) {
    final filters = _extractResultFilters(selector);
    if (_hasResultFilters(filters)) {
      final baseSelector = filters.selector.trim().isEmpty
          ? '*'
          : filters.selector;
      return _applyResultFilters(
        queryDocumentSelectorAllSafe(root, baseSelector),
        filters,
      );
    }

    selector = filters.selector;
    if (containsLegacyPseudoClass(selector)) {
      return _handlePseudoClassSelector(root, selector);
    }
    try {
      return root.querySelectorAll(selector).toList();
    } catch (_) {
      return [];
    }
  }

  /// 检查选择器是否包含 html 包不支持的伪类
  static bool containsLegacyPseudoClass(String selector) {
    final normalized = selector.toLowerCase();
    return normalized.contains(':nth-of-type') ||
        normalized.contains(':nth-child') ||
        normalized.contains(':first-of-type') ||
        normalized.contains(':last-of-type') ||
        normalized.contains(':first-child') ||
        normalized.contains(':last-child') ||
        normalized.contains(':eq(') ||
        normalized.contains(':gt(') ||
        normalized.contains(':lt(') ||
        normalized.contains(':contains(') ||
        normalized.contains(':containsown(') ||
        normalized.contains(':matches(') ||
        normalized.contains(':matchesown(') ||
        selector.contains('~=');
  }

  static int _pseudoMarkerId = 0;
  static String _newPseudoMarker() => 'data-legado-pseudo-${_pseudoMarkerId++}';

  /// A Legado row rule can select the row itself. Limit this fallback to a
  /// single attribute expression so combinators still require descendants.
  static bool matchesOwnRegexAttribute(dom.Element element, String selector) {
    final bracket = selector.indexOf('[');
    if (bracket < 0 ||
        _findMatchingBracket(selector, bracket) != selector.length - 1) {
      return false;
    }
    final tag = selector.substring(0, bracket).toLowerCase();
    if (tag.isNotEmpty && tag != '*' && element.localName != tag) return false;
    final constraints = _extractPseudoClasses(selector).constraints;
    if (constraints.length != 1) return false;
    final constraint = constraints.single;
    return constraint.name.startsWith('attribute-regex:') &&
        _matchesPseudoClass(element, element, constraint);
  }

  static final RegExp _notPseudoClassPattern = RegExp(
    r':not\(',
    caseSensitive: false,
  );
  static final RegExp _containsPseudoClassPattern = RegExp(
    r':(containsOwn|contains)\(',
    caseSensitive: false,
  );
  static final RegExp _matchesPseudoClassPattern = RegExp(
    r':(matchesOwn|matches)\(',
    caseSensitive: false,
  );

  static final RegExp _legacyPseudoClassPattern = RegExp(
    r':(?:(nth-child|nth-of-type|eq|gt|lt)\(([^()]*)\)|(first-child|last-child|first-of-type|last-of-type))',
    caseSensitive: false,
  );
  // Legacy Jsoup does not define these aliases; retain them as iOS extensions.
  static final RegExp _resultPseudoPattern = RegExp(
    r'^:(first|last)(?![\w-])',
    caseSensitive: false,
  );

  /// Handles supported pseudo classes while preserving their selector compound.
  static List<dom.Element> _handlePseudoClassSelector(
    dynamic root,
    String selector,
  ) {
    final results = <dom.Element>[];
    final seen = <dom.Element>{};
    final scopeSet = <dom.Element>{};
    if (root is dom.Element) {
      scopeSet.add(root);
    } else {
      final documentRoot = (root as dom.Document).documentElement;
      if (documentRoot != null) scopeSet.add(documentRoot);
    }
    scopeSet.addAll(root.querySelectorAll('*'));
    final scopeElements = scopeSet.toList();
    final documentOrder = <dom.Element, int>{
      for (var index = 0; index < scopeElements.length; index++)
        scopeElements[index]: index,
    };

    for (final selectorGroup in _splitTopLevelSelectorList(selector)) {
      final parsed = _extractPseudoClasses(selectorGroup);
      List<dom.Element> matches;
      if (parsed.constraints.isEmpty) {
        try {
          matches = root.querySelectorAll(selectorGroup).toList();
        } catch (_) {
          continue;
        }
      } else {
        var selectorForQuery = parsed.selector;
        final markersToRemove = <String>[];
        try {
          for (final constraint in parsed.constraints) {
            var marker = constraint.marker;
            while (scopeElements.any(
              (element) => element.attributes.containsKey(marker),
            )) {
              final replacement = _newPseudoMarker();
              selectorForQuery = selectorForQuery.replaceAll(
                '[$marker="true"]',
                '[$replacement="true"]',
              );
              marker = replacement;
              constraint.marker = replacement;
            }
            markersToRemove.add(marker);

            for (final element in scopeElements) {
              if (_matchesPseudoClass(root, element, constraint)) {
                element.attributes[marker] = 'true';
              }
            }
          }
          matches = root.querySelectorAll(selectorForQuery).toList();
        } catch (_) {
          matches = [];
        } finally {
          for (final marker in markersToRemove) {
            for (final element in scopeElements) {
              element.attributes.remove(marker);
            }
          }
        }
      }

      for (final element in matches) {
        if (seen.add(element)) results.add(element);
      }
    }
    results.sort(
      (left, right) => documentOrder[left]!.compareTo(documentOrder[right]!),
    );
    return results;
  }

  static List<String> _splitTopLevelSelectorList(String selector) {
    final parts = <String>[];
    final buffer = StringBuffer();
    String? quote;
    var escaped = false;
    var bracketDepth = 0;
    var parenthesisDepth = 0;

    for (var index = 0; index < selector.length; index++) {
      final char = selector[index];
      if (quote != null) {
        buffer.write(char);
        if (escaped) {
          escaped = false;
        } else if (char.codeUnitAt(0) == 92) {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
        buffer.write(char);
      } else if (char == '[') {
        bracketDepth++;
        buffer.write(char);
      } else if (char == ']') {
        if (bracketDepth > 0) bracketDepth--;
        buffer.write(char);
      } else if (bracketDepth == 0 && char == '(') {
        parenthesisDepth++;
        buffer.write(char);
      } else if (bracketDepth == 0 && char == ')') {
        if (parenthesisDepth > 0) parenthesisDepth--;
        buffer.write(char);
      } else if (bracketDepth == 0 && parenthesisDepth == 0 && char == ',') {
        final part = buffer.toString().trim();
        if (part.isNotEmpty) parts.add(part);
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }

    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) parts.add(tail);
    return parts;
  }

  static ({String selector, List<_CssPseudoConstraint> constraints})
  _extractPseudoClasses(String selector) {
    final base = StringBuffer();
    final constraints = <_CssPseudoConstraint>[];
    String? quote;
    var escaped = false;
    var bracketDepth = 0;
    var parenthesisDepth = 0;

    for (var index = 0; index < selector.length; index++) {
      final char = selector[index];
      if (quote != null) {
        base.write(char);
        if (escaped) {
          escaped = false;
        } else if (char.codeUnitAt(0) == 92) {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
        base.write(char);
        continue;
      }
      if (char == '[' && bracketDepth == 0) {
        final end = _findMatchingBracket(selector, index);
        if (end != null) {
          final attributeRule = selector.substring(index + 1, end);
          final operatorIndex = _findUnquotedToken(attributeRule, '~=');
          if (operatorIndex != null) {
            final attributeName = attributeRule
                .substring(0, operatorIndex)
                .trim()
                .toLowerCase();
            var pattern = attributeRule.substring(operatorIndex + 2).trim();
            if (pattern.length >= 2 &&
                ((pattern.startsWith('"') && pattern.endsWith('"')) ||
                    (pattern.startsWith("'") && pattern.endsWith("'")))) {
              pattern = pattern.substring(1, pattern.length - 1);
            }
            final marker = _newPseudoMarker();
            constraints.add(
              _CssPseudoConstraint(
                'attribute-regex:$attributeName',
                pattern,
                marker,
              ),
            );
            base.write('[$marker="true"]');
            index = end;
            continue;
          }
        }
        bracketDepth++;
        base.write(char);
        continue;
      }
      if (char == '[') {
        bracketDepth++;
        base.write(char);
        continue;
      }
      if (char == ']') {
        if (bracketDepth > 0) bracketDepth--;
        base.write(char);
        continue;
      }
      if (bracketDepth == 0 && char == '(') {
        parenthesisDepth++;
        base.write(char);
        continue;
      }
      if (bracketDepth == 0 && char == ')') {
        if (parenthesisDepth > 0) parenthesisDepth--;
        base.write(char);
        continue;
      }

      if (bracketDepth == 0 && parenthesisDepth == 0 && char == ':') {
        final notMatch = _notPseudoClassPattern.matchAsPrefix(selector, index);
        if (notMatch != null) {
          final openParen = index + notMatch.group(0)!.lastIndexOf('(');
          final end = _findMatchingParenthesis(selector, openParen);
          if (end != null) {
            final argument = selector.substring(openParen + 1, end).trim();
            final marker = _newPseudoMarker();
            constraints.add(_CssPseudoConstraint('not', argument, marker));
            base.write('[$marker="true"]');
            index = end;
            continue;
          }
        }

        final containsMatch = _containsPseudoClassPattern.matchAsPrefix(
          selector,
          index,
        );
        if (containsMatch != null) {
          final openParen = index + containsMatch.group(0)!.lastIndexOf('(');
          final end = _findMatchingParenthesis(selector, openParen);
          if (end != null) {
            final name = containsMatch.group(1)!.toLowerCase();
            final argument = selector.substring(openParen + 1, end).trim();
            final marker = _newPseudoMarker();
            constraints.add(_CssPseudoConstraint(name, argument, marker));
            base.write('[$marker="true"]');
            index = end;
            continue;
          }
        }

        final matchesMatch = _matchesPseudoClassPattern.matchAsPrefix(
          selector,
          index,
        );
        if (matchesMatch != null) {
          final openParen = index + matchesMatch.group(0)!.lastIndexOf('(');
          final end = _findMatchingParenthesis(selector, openParen);
          if (end != null) {
            final name = matchesMatch.group(1)!.toLowerCase();
            final pattern = selector.substring(openParen + 1, end).trim();
            final marker = _newPseudoMarker();
            constraints.add(_CssPseudoConstraint(name, pattern, marker));
            base.write('[$marker="true"]');
            index = end;
            continue;
          }
        }

        final match = _legacyPseudoClassPattern.matchAsPrefix(selector, index);
        if (match != null) {
          final name = (match.group(1) ?? match.group(3)!).toLowerCase();
          final marker = _newPseudoMarker();
          constraints.add(_CssPseudoConstraint(name, match.group(2), marker));
          base.write('[$marker="true"]');
          index = match.end - 1;
          continue;
        }
      }
      base.write(char);
    }

    return (selector: base.toString(), constraints: constraints);
  }

  static int? _findMatchingBracket(String input, int openBracket) {
    var depth = 0;
    String? quote;
    var escaped = false;

    for (var index = openBracket; index < input.length; index++) {
      final char = input[index];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (char.codeUnitAt(0) == 92) {
        escaped = true;
        continue;
      }
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
      } else if (char == '[') {
        depth++;
      } else if (char == ']') {
        depth--;
        if (depth == 0) return index;
      }
    }
    return null;
  }

  static int? _findUnquotedToken(String input, String token) {
    String? quote;
    var escaped = false;

    for (var index = 0; index < input.length; index++) {
      final char = input[index];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (char.codeUnitAt(0) == 92) {
        escaped = true;
        continue;
      }
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
      } else if (input.startsWith(token, index)) {
        return index;
      }
    }
    return null;
  }

  static int? _findMatchingParenthesis(String input, int openParen) {
    var depth = 0;
    var bracketDepth = 0;
    String? quote;
    var escaped = false;

    for (var index = openParen; index < input.length; index++) {
      final char = input[index];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (char.codeUnitAt(0) == 92) {
        escaped = true;
        continue;
      }
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
      } else if (char == '[') {
        bracketDepth++;
      } else if (char == ']') {
        if (bracketDepth > 0) bracketDepth--;
      } else if (bracketDepth == 0 && char == '(') {
        depth++;
      } else if (bracketDepth == 0 && char == ')') {
        depth--;
        if (depth == 0) return index;
      }
    }
    return null;
  }

  static bool _matchesPseudoClass(
    dynamic root,
    dom.Element element,
    _CssPseudoConstraint constraint,
  ) {
    if (constraint.name == 'not') {
      final innerSelector = constraint.argument;
      if (innerSelector == null || innerSelector.isEmpty) return false;
      final innerMatches = root is dom.Document
          ? queryDocumentSelectorAllSafe(root, innerSelector)
          : querySelectorAllSafe(root as dom.Element, innerSelector);
      return !innerMatches.contains(element);
    }

    if (constraint.name == 'matches' || constraint.name == 'matchesown') {
      final pattern = _unquoteContainsArgument(constraint.argument);
      final text = constraint.name == 'matchesown'
          ? _elementOwnText(element)
          : element.text;
      try {
        return RegExp(pattern).hasMatch(text);
      } catch (_) {
        return false;
      }
    }
    if (constraint.name.startsWith('attribute-regex:')) {
      final attributeName = constraint.name.substring(
        'attribute-regex:'.length,
      );
      final value = element.attributes[attributeName];
      if (value == null) return false;
      try {
        return RegExp(constraint.argument ?? '').hasMatch(value);
      } catch (_) {
        return false;
      }
    }

    if (root is dom.Document && identical(root.documentElement, element)) {
      switch (constraint.name) {
        case 'nth-child':
        case 'nth-of-type':
          return _matchesAnPlusB(1, constraint.argument);
        case 'eq':
          return int.tryParse(constraint.argument ?? '') == 0;
        case 'gt':
          final index = int.tryParse(constraint.argument ?? '');
          return index != null && 0 > index;
        case 'lt':
          final index = int.tryParse(constraint.argument ?? '');
          return index != null && 0 < index;
        case 'first-child':
        case 'last-child':
        case 'first-of-type':
        case 'last-of-type':
          return true;
      }
    }

    final parent = element.parent;
    if (parent == null) return false;
    final siblings = parent.children;
    final childPosition = siblings.indexOf(element) + 1;
    final siblingIndex = childPosition - 1;
    final sameTypeSiblings = siblings
        .where((sibling) => sibling.localName == element.localName)
        .toList();
    final typePosition = sameTypeSiblings.indexOf(element) + 1;

    switch (constraint.name) {
      case 'eq':
        return siblingIndex == int.tryParse(constraint.argument ?? '');
      case 'gt':
        final index = int.tryParse(constraint.argument ?? '');
        return index != null && siblingIndex > index;
      case 'lt':
        final index = int.tryParse(constraint.argument ?? '');
        return index != null && siblingIndex < index;
      case 'nth-child':
        return _matchesAnPlusB(childPosition, constraint.argument);
      case 'nth-of-type':
        return _matchesAnPlusB(typePosition, constraint.argument);
      case 'first-child':
        return childPosition == 1;
      case 'last-child':
        return childPosition == siblings.length;
      case 'first-of-type':
        return typePosition == 1;
      case 'last-of-type':
        return typePosition == sameTypeSiblings.length;
      case 'contains':
        return element.text.toLowerCase().contains(
          _unquoteContainsArgument(constraint.argument).toLowerCase(),
        );
      case 'containsown':
        return _elementOwnText(element).toLowerCase().contains(
          _unquoteContainsArgument(constraint.argument).toLowerCase(),
        );
      default:
        return false;
    }
  }

  static String _unquoteContainsArgument(String? source) {
    final value = source?.trim() ?? '';
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }

  static String _elementOwnText(dom.Element element) => element.nodes
      .whereType<dom.Text>()
      .map((node) => node.text.trim())
      .where((text) => text.isNotEmpty)
      .join(' ');

  static bool _matchesAnPlusB(int position, String? source) {
    if (source == null) return false;
    final expression = source.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (expression == 'odd') return position.isOdd;
    if (expression == 'even') return position.isEven;

    final nIndex = expression.indexOf('n');
    if (nIndex == -1) {
      final exact = int.tryParse(expression);
      return exact != null && position == exact;
    }

    final aText = expression.substring(0, nIndex);
    final a = aText.isEmpty || aText == '+'
        ? 1
        : aText == '-'
        ? -1
        : int.tryParse(aText);
    final bText = expression.substring(nIndex + 1);
    final b = bText.isEmpty ? 0 : int.tryParse(bText);
    if (a == null || b == null) return false;
    if (a == 0) return position == b;

    final difference = position - b;
    return difference % a == 0 && difference ~/ a >= 0;
  }
}
