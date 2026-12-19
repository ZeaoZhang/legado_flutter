typedef BalancedTemplate = ({
  int start,
  int end,
  String source,
  String expression,
});

/// Finds `{{...}}` templates while respecting JavaScript lexical boundaries.
class BalancedTemplateScanner {
  // JavaScript identifiers here intentionally retain the old ASCII grammar.
  static bool _letter(int unit) {
    final lower = unit | 0x20;
    return lower >= 0x61 && lower <= 0x7a;
  }

  static bool _digit(int unit) => unit >= 0x30 && unit <= 0x39;
  static bool _identifierStart(int unit) =>
      _letter(unit) || unit == 0x5f || unit == 0x24;

  // Only control headers need a lookbehind. Avoid copying the entire
  // expression prefix once per identifier in long scripts.
  static bool _afterDot(String text, int start, int index) {
    for (var i = index - 1; i >= start; i--) {
      if (text[i].trim().isNotEmpty) return text[i] == '.';
    }
    return false;
  }

  static List<BalancedTemplate> find(String text) {
    final templates = <BalancedTemplate>[];
    var searchFrom = 0;

    while (searchFrom < text.length - 1) {
      final start = text.indexOf('{{', searchFrom);
      if (start < 0) break;

      var braceDepth = 0;
      String? quote;
      var escaped = false;
      var lineComment = false;
      var blockComment = false;
      var inRegex = false;
      var regexCharacterClass = false;
      var regexEscaped = false;
      var canStartRegex = true;
      var pendingControlParen = false;
      var pendingControlBody = false;
      final controlParenStack = <bool>[];
      final statementBlockStack = <bool>[];
      var end = -1;

      for (var index = start + 2; index < text.length; index++) {
        final current = text[index];
        final next = index + 1 < text.length ? text[index + 1] : '';

        if (inRegex) {
          if (regexEscaped) {
            regexEscaped = false;
            continue;
          }
          if (current.codeUnitAt(0) == 92) {
            regexEscaped = true;
            continue;
          }
          if (current == '[' && !regexCharacterClass) {
            regexCharacterClass = true;
            continue;
          }
          if (current == ']' && regexCharacterClass) {
            regexCharacterClass = false;
            continue;
          }
          if (current == '/' && !regexCharacterClass) {
            inRegex = false;
            canStartRegex = false;
            while (index + 1 < text.length &&
                _letter(text.codeUnitAt(index + 1))) {
              index++;
            }
          }
          continue;
        }

        if (lineComment) {
          if (current == '\n') lineComment = false;
          continue;
        }
        if (blockComment) {
          if (current == '*' && next == '/') {
            blockComment = false;
            index++;
          }
          continue;
        }
        if (quote != null) {
          if (escaped) {
            escaped = false;
          } else if (current.codeUnitAt(0) == 92) {
            escaped = true;
          } else if (current == quote) {
            quote = null;
            canStartRegex = false;
          }
          continue;
        }
        if (current == '/' && next == '/') {
          lineComment = true;
          index++;
          continue;
        }
        if (current == '/' && next == '*') {
          blockComment = true;
          index++;
          continue;
        }
        if (current == '/') {
          pendingControlParen = false;
          pendingControlBody = false;
          if (canStartRegex) {
            inRegex = true;
            regexCharacterClass = false;
            regexEscaped = false;
          } else {
            canStartRegex = true;
          }
          continue;
        }
        if (_identifierStart(text.codeUnitAt(index))) {
          var tokenEnd = index + 1;
          while (tokenEnd < text.length) {
            final unit = text.codeUnitAt(tokenEnd);
            if (!_identifierStart(unit) && !_digit(unit)) break;
            tokenEnd++;
          }
          final token = text.substring(index, tokenEnd);
          const controlHeaderKeywords = {
            'if',
            'while',
            'for',
            'switch',
            'catch',
            'with',
          };
          final isControlHeader = controlHeaderKeywords.contains(token);
          pendingControlParen =
              isControlHeader && !_afterDot(text, start + 2, index);
          pendingControlBody = const {
            'else',
            'do',
            'try',
            'finally',
          }.contains(token);
          canStartRegex = const {
            'return',
            'throw',
            'case',
            'delete',
            'void',
            'typeof',
            'instanceof',
            'in',
            'of',
            'yield',
            'await',
            'else',
            'do',
            'if',
            'while',
            'for',
            'switch',
            'catch',
            'with',
          }.contains(token);
          index = tokenEnd - 1;
          continue;
        }
        if (_digit(text.codeUnitAt(index))) {
          pendingControlParen = false;
          pendingControlBody = false;
          canStartRegex = false;
          continue;
        }
        if (current == '"' || current == "'" || current == '`') {
          pendingControlParen = false;
          pendingControlBody = false;
          quote = current;
          continue;
        }
        if (current == '{') {
          final isStatementBlock =
              pendingControlBody ||
              _isFunctionDeclarationBody(text, start + 2, index) ||
              _isStandaloneStatementBlock(text, start + 2, index);
          statementBlockStack.add(isStatementBlock);
          pendingControlParen = false;
          pendingControlBody = false;
          braceDepth++;
          canStartRegex = true;
          continue;
        }
        if (current == '}') {
          pendingControlParen = false;
          pendingControlBody = false;
          if (braceDepth > 0) {
            braceDepth--;
            final closesStatementBlock =
                statementBlockStack.isNotEmpty &&
                statementBlockStack.removeLast();
            canStartRegex = closesStatementBlock;
            continue;
          }
          if (next == '}') {
            end = index + 2;
            break;
          }
          canStartRegex = false;
          continue;
        }
        if (current == '(') {
          pendingControlBody = false;
          controlParenStack.add(pendingControlParen);
          pendingControlParen = false;
          canStartRegex = true;
          continue;
        }
        if (current == '[') {
          pendingControlParen = false;
          pendingControlBody = false;
          canStartRegex = true;
          continue;
        }
        if (current == ')') {
          final closesControlHeader =
              controlParenStack.isNotEmpty && controlParenStack.removeLast();
          pendingControlParen = false;
          pendingControlBody = closesControlHeader;
          canStartRegex = closesControlHeader;
          continue;
        }
        if (current == ']') {
          pendingControlParen = false;
          pendingControlBody = false;
          canStartRegex = false;
          continue;
        }
        if (',:;?=+-*!&|%^~<>'.contains(current)) {
          pendingControlParen = false;
          pendingControlBody = false;
          canStartRegex = true;
          continue;
        }
        if (current.trim().isNotEmpty) {
          pendingControlParen = false;
          pendingControlBody = false;
          canStartRegex = false;
        }
      }

      if (end < 0) {
        searchFrom = start + 2;
        continue;
      }
      templates.add((
        start: start,
        end: end,
        source: text.substring(start, end),
        expression: text.substring(start + 2, end - 2),
      ));
      searchFrom = end;
    }

    return templates;
  }

  static bool _isStandaloneStatementBlock(
    String text,
    int expressionStart,
    int braceStart,
  ) {
    final prefix = text.substring(expressionStart, braceStart).trimRight();
    return prefix.isEmpty || prefix.endsWith(';') || prefix.endsWith('}');
  }

  static bool _isFunctionDeclarationBody(
    String text,
    int expressionStart,
    int braceStart,
  ) {
    final prefix = text.substring(expressionStart, braceStart).trimRight();
    final functionIndex = prefix.lastIndexOf('function');
    if (functionIndex < 0) return false;

    final beforeFunction = prefix.substring(0, functionIndex).trimRight();
    final functionHeader = prefix
        .substring(functionIndex + 'function'.length)
        .trim();
    if (!functionHeader.endsWith(')')) return false;

    bool isStatementBoundary(String value) {
      final trimmed = value.trimRight();
      return trimmed.isEmpty ||
          trimmed.endsWith(';') ||
          trimmed.endsWith('{') ||
          trimmed.endsWith('}') ||
          trimmed.endsWith(')');
    }

    if (isStatementBoundary(beforeFunction)) return true;
    for (final keyword in const ['async', 'default', 'export']) {
      if (beforeFunction.endsWith(keyword)) {
        final beforeKeyword = beforeFunction
            .substring(0, beforeFunction.length - keyword.length)
            .trimRight();
        if (isStatementBoundary(beforeKeyword) ||
            beforeKeyword.endsWith('export')) {
          return true;
        }
      }
    }
    return false;
  }
}
