import 'dart:developer' as developer;
import 'package:html/dom.dart' as dom;
import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';
import 'package:legado_ios/utils/css_selector_utils.dart';

class _IndexSelection {
  const _IndexSelection({
    required this.selector,
    required this.exclude,
    required this.expressions,
  });

  final String selector;
  final bool exclude;
  final List<String> expressions;
}

class CssSelectorParser {
  /// Returns selected elements without applying a terminal text/attribute step.
  List<dom.Element> selectElements(dom.Element? root, String? rule) {
    if (root == null || rule == null || rule.trim().isEmpty) return [];

    final normalizedRule = _normalizeRule(rule);
    if (normalizedRule.isEmpty) return [];

    final analyzer = AnalyzeRuleAnalyzer(normalizedRule);
    final parts = analyzer.splitRule(['&&', '||', '%%']);
    if (parts.length == 1) {
      return _resolveSelection(root, parts.single).elements;
    }

    final successful = <List<dom.Element>>[];
    for (final part in parts) {
      final elements = selectElements(root, part);
      if (elements.isEmpty) {
        continue;
      }
      if (analyzer.elementsType == '||') return elements;
      successful.add(elements);
    }

    if (analyzer.elementsType == '%%') return _interleave(successful);
    return successful.expand((elements) => elements).toList();
  }

  /// Executes a selector chain and extracts its terminal value when present.
  List<String> executeRule(dom.Element? root, String? rule) {
    if (root == null || rule == null || rule.trim().isEmpty) return [];

    final normalizedRule = _normalizeRule(rule);
    if (normalizedRule.isEmpty) return [];

    final analyzer = AnalyzeRuleAnalyzer(normalizedRule);
    final parts = analyzer.splitRule(['&&', '||', '%%']);
    final successful = <List<String>>[];
    if (parts.length == 1) {
      return _executeSingleRule(root, parts.single);
    }

    for (final part in parts) {
      final result = executeRule(root, part);
      if (result.isEmpty) continue;
      if (analyzer.elementsType == '||') return result;
      successful.add(result);
    }

    if (analyzer.elementsType == '%%') return _interleave(successful);
    return successful.expand((result) => result).toList();
  }

  List<String> _executeSingleRule(dom.Element root, String rule) {
    final selection = _resolveSelection(root, rule);
    if (selection.attribute == null) {
      return selection.elements.map((element) => element.outerHtml).toList();
    }
    return _extractAttribute(selection.elements, selection.attribute!);
  }

  ({List<dom.Element> elements, String? attribute}) _resolveSelection(
    dom.Element root,
    String rule,
  ) {
    final splitter = AnalyzeRuleAnalyzer(rule);
    splitter.trim();
    final steps = splitter
        .splitRule(['@'])
        .map((step) => step.trim())
        .where((step) => step.isNotEmpty)
        .toList();
    if (steps.isEmpty) return (elements: <dom.Element>[], attribute: null);

    var elements = <dom.Element>[root];
    String? attribute;

    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      final isLast = i == steps.length - 1;
      if (isLast && _isAttributeStep(step)) {
        attribute = step;
        break;
      }
      if (isLast &&
          i > 0 &&
          _isAttributeCandidate(step) &&
          elements.any((element) => element.attributes.containsKey(step))) {
        attribute = step;
        break;
      }

      final selected = <dom.Element>[];
      for (final element in elements) {
        selected.addAll(_selectElements(element, step));
      }
      elements = selected;
      if (elements.isEmpty) break;
    }

    developer.log(
      'Resolved ${steps.length} selector steps to ${elements.length} elements',
      name: 'CssSelectorParser',
    );
    return (elements: elements, attribute: attribute);
  }

  String _normalizeRule(String rule) {
    var normalized = rule.trim();
    if (normalized.toLowerCase().startsWith('@css:')) {
      normalized = normalized.substring(5).trim();
    }
    final jsStart = normalized.indexOf('<js>');
    if (jsStart >= 0) normalized = normalized.substring(0, jsStart).trim();
    return normalized;
  }

  List<dom.Element> _selectElements(dom.Element root, String selector) {
    if (selector.isEmpty) return root.children.toList();

    final indexSelection = _parseIndexSelection(selector);
    if (indexSelection != null) {
      final baseElements = _selectElements(root, indexSelection.selector);
      return _applyIndexSelection(baseElements, indexSelection);
    }

    if (selector == 'children') return root.children.toList();
    if (selector.startsWith('text.')) {
      final text = selector.substring(5);
      return root
          .querySelectorAll('*')
          .where((element) => _ownText(element).contains(text))
          .toList();
    }
    if (selector.startsWith('class.')) {
      final className = selector.substring(6);
      return root
          .querySelectorAll('*')
          .where((element) => element.classes.contains(className))
          .toList();
    }
    if (selector.startsWith('id.')) {
      final element = root.querySelector('#${selector.substring(3)}');
      return element == null ? [] : [element];
    }
    if (selector.startsWith('tag.')) {
      final tagName = selector.substring(4);
      return root.querySelectorAll(tagName).toList();
    }

    final matched = CssSelectorUtils.querySelectorAllSafe(root, selector);
    if (matched.isNotEmpty || !selector.contains('@')) return matched;
    return _selectAtValuedAttribute(root, selector);
  }

  List<dom.Element> _selectAtValuedAttribute(
    dom.Element root,
    String selector,
  ) {
    final bracketStart = selector.lastIndexOf('[');
    if (bracketStart < 0 || !selector.endsWith(']')) return [];

    final condition = selector.substring(bracketStart + 1, selector.length - 1);
    final equals = condition.indexOf('=');
    if (equals <= 0) return [];

    final attribute = condition.substring(0, equals).trim();
    final literal = condition.substring(equals + 1).trim();
    if (attribute.isEmpty ||
        literal.length < 2 ||
        (literal[0] != '\'' && literal[0] != '"') ||
        literal[literal.length - 1] != literal[0]) {
      return [];
    }

    final value = literal.substring(1, literal.length - 1);
    if (!value.contains('@')) return [];

    final baseSelector = selector.substring(0, bracketStart).trim();
    final candidates = baseSelector.isEmpty
        ? root.querySelectorAll('*').toList()
        : CssSelectorUtils.querySelectorAllSafe(root, baseSelector);
    return candidates
        .where((element) => element.attributes[attribute] == value)
        .toList();
  }

  _IndexSelection? _parseIndexSelection(String selector) {
    final bracketStart = selector.lastIndexOf('[');
    if (bracketStart >= 0 && selector.endsWith(']')) {
      var expression = selector.substring(
        bracketStart + 1,
        selector.length - 1,
      );
      final exclude = expression.startsWith('!');
      if (exclude) expression = expression.substring(1);
      final expressions = expression
          .split(',')
          .map((part) => part.trim())
          .toList();
      if (expressions.isNotEmpty && expressions.every(_isIndexExpression)) {
        return _IndexSelection(
          selector: selector.substring(0, bracketStart),
          exclude: exclude,
          expressions: expressions,
        );
      }
    }

    final suffix = RegExp(
      r'^(.*)([.!])(-?\d+(?::-?\d*){0,2})$',
    ).firstMatch(selector);
    if (suffix == null) return null;
    final expression = suffix.group(3)!;
    return _IndexSelection(
      selector: suffix.group(1)!,
      exclude: suffix.group(2) == '!',
      expressions: [expression],
    );
  }

  bool _isIndexExpression(String expression) {
    if (expression.isEmpty) return false;
    final values = expression.split(':');
    if (values.length > 3 || values.every((value) => value.isEmpty)) {
      return false;
    }
    if (values.length == 1 && int.tryParse(values.single) == null) return false;
    return values.every(
      (value) => value.isEmpty || int.tryParse(value) != null,
    );
  }

  List<dom.Element> _applyIndexSelection(
    List<dom.Element> elements,
    _IndexSelection selection,
  ) {
    final indexes = <int>{};
    for (final expression in selection.expressions) {
      indexes.addAll(_expandIndexExpression(expression, elements.length));
    }

    if (selection.exclude) {
      return [
        for (var i = 0; i < elements.length; i++)
          if (!indexes.contains(i)) elements[i],
      ];
    }
    return [for (final index in indexes) elements[index]];
  }

  List<int> _expandIndexExpression(String expression, int length) {
    if (length == 0) return [];
    final parts = expression.split(':');
    if (parts.length == 1) {
      final index = int.tryParse(parts.single);
      if (index == null) return [];
      final resolved = index < 0 ? length + index : index;
      return resolved >= 0 && resolved < length ? [resolved] : [];
    }

    final rawStart = parts[0].isEmpty ? 0 : int.tryParse(parts[0]);
    final rawEnd = parts[1].isEmpty ? length - 1 : int.tryParse(parts[1]);
    if (rawStart == null || rawEnd == null) return [];

    var start = rawStart < 0 ? length + rawStart : rawStart;
    var end = rawEnd < 0 ? length + rawEnd : rawEnd;
    if ((start < 0 && end < 0) || (start >= length && end >= length)) {
      return [];
    }
    start = start.clamp(0, length - 1);
    end = end.clamp(0, length - 1);

    final rawStep = parts.length == 3 && parts[2].isNotEmpty
        ? int.tryParse(parts[2])
        : 1;
    var step = rawStep ?? 1;
    if (step <= 0) {
      step = -step < length ? step + length : 1;
    }
    step = step.clamp(1, length).toInt();
    final indexes = <int>[];
    if (start <= end) {
      for (var index = start; index <= end; index += step) {
        indexes.add(index);
      }
    } else {
      for (var index = start; index >= end; index -= step) {
        indexes.add(index);
      }
    }
    return indexes;
  }

  String _ownText(dom.Element element) => element.nodes
      .whereType<dom.Text>()
      .map((node) => node.text)
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _normalizedText(dom.Element element) {
    const blockElements = {
      'address',
      'article',
      'aside',
      'blockquote',
      'br',
      'dd',
      'div',
      'dl',
      'dt',
      'fieldset',
      'figcaption',
      'figure',
      'footer',
      'form',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'header',
      'hr',
      'li',
      'main',
      'nav',
      'ol',
      'p',
      'pre',
      'section',
      'table',
      'tbody',
      'td',
      'th',
      'tr',
      'ul',
    };
    final buffer = StringBuffer();

    void appendNode(dom.Node node) {
      if (node is dom.Text) {
        buffer.write(node.text);
        return;
      }
      if (node is! dom.Element ||
          node.localName == 'script' ||
          node.localName == 'style') {
        return;
      }

      final isBlock = blockElements.contains(node.localName);
      if (isBlock && buffer.isNotEmpty) buffer.write(' ');
      for (final child in node.nodes) {
        appendNode(child);
      }
      if (isBlock) buffer.write(' ');
    }

    appendNode(element);
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool _isAttributeStep(String step) =>
      const {
        'text',
        'textNodes',
        'ownText',
        'html',
        'all',
        'outerHtml',
        'innerHtml',
        'href',
        'src',
        'alt',
        'title',
        'content',
      }.contains(step) ||
      step.startsWith('attr:') ||
      step.startsWith('data-');

  bool _isAttributeCandidate(String step) =>
      RegExp(r'^[A-Za-z_:][A-Za-z0-9_.:-]*$').hasMatch(step);

  bool _isAttributeValueStep(String step) =>
      const {'href', 'src', 'alt', 'title', 'content'}.contains(step) ||
      step.startsWith('attr:') ||
      step.startsWith('data-') ||
      _isCustomAttribute(step);

  List<String> _extractAttribute(List<dom.Element> elements, String attr) {
    if (attr == 'all') {
      if (elements.isEmpty) return [];
      return [elements.map((element) => element.outerHtml).join('\n')];
    }
    if (attr == 'html') {
      final html = elements
          .map(_htmlWithoutScriptsAndStyles)
          .where((value) => value.isNotEmpty)
          .join('\n');
      return html.isEmpty ? [] : [html];
    }

    if (attr == 'html') {
      final html = elements
          .map(_htmlWithoutScriptsAndStyles)
          .where((value) => value.isNotEmpty)
          .join('\n');
      return html.isEmpty ? [] : [html];
    }

    final results = <String>[];
    final seen = <String>{};
    for (final element in elements) {
      String? value;
      switch (attr) {
        case 'text':
          value = _normalizedText(element);
        case 'textNodes':
          value = element.nodes
              .whereType<dom.Text>()
              .map((node) => node.text.trim())
              .where((text) => text.isNotEmpty)
              .join('\n');
        case 'ownText':
          value = _ownText(element);
        case 'html':
          value = _htmlWithoutScriptsAndStyles(element);
        case 'outerHtml':
          value = element.outerHtml;
        case 'innerHtml':
          value = element.innerHtml;
        case 'href':
        case 'src':
        case 'alt':
        case 'title':
        case 'content':
          value = element.attributes[attr];
        default:
          final attributeName = attr.startsWith('attr:')
              ? attr.substring(5)
              : attr;
          value = element.attributes[attributeName];
      }

      if (value != null && value.isNotEmpty) {
        if (_isAttributeValueStep(attr)) {
          if (seen.add(value)) results.add(value);
        } else {
          results.add(value);
        }
      }
    }
    return results;
  }

  String _htmlWithoutScriptsAndStyles(dom.Element element) {
    final clone = element.clone(true);
    if (clone.localName == 'script' || clone.localName == 'style') return '';
    for (final selector in ['script', 'style']) {
      for (final node in clone.querySelectorAll(selector).toList()) {
        node.remove();
      }
    }
    return clone.outerHtml;
  }

  bool _isCustomAttribute(String attr) =>
      !_isAttributeStep(attr) && _isAttributeCandidate(attr);

  List<T> _interleave<T>(List<List<T>> lists) {
    if (lists.isEmpty) return [];
    final maxLength = lists.fold<int>(
      0,
      (max, list) => list.length > max ? list.length : max,
    );
    final result = <T>[];
    for (var i = 0; i < maxLength; i++) {
      for (final list in lists) {
        if (i < list.length) result.add(list[i]);
      }
    }
    return result;
  }

  /// Applies Legado `##regex##replacement###` cleanup semantics.
  String cleanText(String text, String cleanRule) {
    if (cleanRule.isEmpty || !cleanRule.startsWith('##')) return text;

    final parts = cleanRule.substring(2).split('##');
    final pattern = parts.first.trim();
    if (pattern.isEmpty) return text;

    final replacement = parts.length > 1 ? parts[1] : '';
    final replaceFirst = parts.length > 2;

    String expandReplacement(Match match) {
      if (replacement.isEmpty) return '';
      final buffer = StringBuffer();
      for (var i = 0; i < replacement.length; i++) {
        final char = replacement[i];
        if (char.codeUnitAt(0) == 92) {
          if (i + 1 < replacement.length &&
              (replacement[i + 1] == r'$' ||
                  replacement[i + 1].codeUnitAt(0) == 92)) {
            buffer.write(replacement[++i]);
          } else {
            buffer.write(char);
          }
          continue;
        }

        if (char == r'$') {
          var next = i + 1;
          if (next < replacement.length &&
              RegExp(r'\d').hasMatch(replacement[next])) {
            var groupIndex = 0;
            while (next < replacement.length &&
                RegExp(r'\d').hasMatch(replacement[next])) {
              groupIndex = groupIndex * 10 + int.parse(replacement[next]);
              next++;
            }
            buffer.write(match.group(groupIndex) ?? '');
            i = next - 1;
            continue;
          }
          buffer.write(r'$');
          continue;
        }

        buffer.write(char);
      }
      return buffer.toString();
    }

    try {
      final regex = RegExp(pattern);
      if (replaceFirst) {
        final match = regex.firstMatch(text);
        return match == null ? '' : expandReplacement(match).trim();
      }
      return text.replaceAllMapped(regex, expandReplacement).trim();
    } catch (_) {
      if (replaceFirst) return replacement.trim();
      return text.replaceAll(pattern, replacement).trim();
    }
  }

  String? getSingleText(dom.Element? root, String? rule) {
    final results = executeRule(root, rule);
    return results.isNotEmpty ? results.first : null;
  }

  List<String> getMultipleTexts(dom.Element? root, String? rule) =>
      executeRule(root, rule);
}
