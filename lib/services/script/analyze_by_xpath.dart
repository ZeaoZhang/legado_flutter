/// XPath analyzer for Legado book sources
/// This is the Dart/Flutter equivalent of Android's AnalyzeByXPath.kt
///
/// Supports basic XPath expressions:
/// - //tag - Select all elements with tag
/// - //tag[@attr='value'] - Select elements with attribute
/// - //tag[position()=1] - Select by position
/// - /html/body/div - Absolute path
/// - //tag/text() - Get text content
/// - //tag/@attr - Get attribute value
library;

import 'package:legado_ios/utils/logger.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as dom;
import 'package:xml/xml.dart' as xml;

import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';

/// XPath segment for parsing multi-part paths
class _XPathSegment {
  final String tagName;
  final String? predicate;

  /// 是否为 descendant-or-self 轴（对应 //）
  final bool isDescendant;

  _XPathSegment(this.tagName, this.predicate, {this.isDescendant = false});
}

/// XPath node wrapper
class XPathNode {
  final dynamic _node;
  final bool _isElement;

  XPathNode(this._node)
    : _isElement = _node is dom.Element || _node is xml.XmlElement;

  bool get isElement => _isElement;

  String asString() {
    if (_node is dom.Element) {
      return (_node).text;
    } else if (_node is xml.XmlElement) {
      return (_node).innerText;
    } else if (_node is dom.Text) {
      return (_node).text;
    } else if (_node is xml.XmlText) {
      return (_node).value;
    }
    return _node.toString();
  }

  dynamic get rawNode => _node;

  @override
  String toString() => asString();
}

/// Analyze content using XPath expressions
class AnalyzeByXPath {
  late List<XPathNode> _nodes;
  final bool _isXml;

  /// Constructor
  AnalyzeByXPath(dynamic doc) : _isXml = _isXmlContent(doc) {
    _nodes = _parse(doc);
  }

  /// Check if content is XML
  static bool _isXmlContent(dynamic doc) {
    if (doc is xml.XmlDocument || doc is xml.XmlElement) {
      return true;
    }
    if (doc is String) {
      return doc.trimLeft().startsWith('<?xml');
    }
    return false;
  }

  /// Parse document into XPath nodes
  List<XPathNode> _parse(dynamic doc) {
    if (doc is XPathNode) {
      return [doc];
    }

    if (doc is List) {
      return doc.map((item) => XPathNode(item)).toList();
    }

    // 直接处理 dom.Element，不需要重新解析
    if (doc is dom.Element) {
      return [XPathNode(doc)];
    }

    // 直接处理 xml.XmlElement
    if (doc is xml.XmlElement) {
      return [XPathNode(doc)];
    }

    try {
      final htmlString = doc.toString();

      if (_isXml) {
        // Parse as XML
        final xmlDoc = xml.XmlDocument.parse(htmlString);
        return [XPathNode(xmlDoc.rootElement)];
      } else {
        // Parse as HTML
        var htmlDoc = html_parser.parse(htmlString);

        // Handle special cases for table rows and cells
        if (htmlString.endsWith('</td>')) {
          htmlDoc = html_parser.parse('<tr>$htmlString</tr>');
        } else if (htmlString.endsWith('</tr>') ||
            htmlString.endsWith('</tbody>')) {
          htmlDoc = html_parser.parse('<table>$htmlString</table>');
        }

        final body = htmlDoc.body;
        return body != null ? [XPathNode(body)] : [];
      }
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByXPath] Parse error: $e');
      return [];
    }
  }

  /// Get elements using XPath
  Future<List<XPathNode>?> getElements(String xPath) async {
    if (xPath.isEmpty) {
      return null;
    }

    final ruleAnalyzer = AnalyzeRuleAnalyzer(xPath);
    final rules = ruleAnalyzer.splitRule(['&&', '||', '%%']);

    if (rules.length == 1) {
      return _getResult(xPath);
    }

    final results = <List<XPathNode>>[];
    for (final rl in rules) {
      final temp = await getElements(rl);
      if (temp != null && temp.isNotEmpty) {
        results.add(temp);
        if (ruleAnalyzer.elementsType == '||') {
          break;
        }
      }
    }

    // Combine results
    final jxNodes = <XPathNode>[];
    if (results.isNotEmpty) {
      if (ruleAnalyzer.elementsType == '%%') {
        // Interleave results
        final maxLength = results
            .map((r) => r.length)
            .reduce((a, b) => a > b ? a : b);
        for (int i = 0; i < maxLength; i++) {
          for (final temp in results) {
            if (i < temp.length) {
              jxNodes.add(temp[i]);
            }
          }
        }
      } else {
        // Concatenate results
        for (final temp in results) {
          jxNodes.addAll(temp);
        }
      }
    }

    return jxNodes;
  }

  /// Get string list using XPath
  Future<List<String>> getStringList(String xPath) async {
    if (xPath.isEmpty) {
      return [];
    }

    final ruleAnalyzer = AnalyzeRuleAnalyzer(xPath);
    final rules = ruleAnalyzer.splitRule(['&&', '||', '%%']);

    if (rules.length == 1) {
      final result = _getResult(xPath);
      return result?.map((node) => node.asString()).toList() ?? [];
    }

    final results = <List<String>>[];
    for (final rl in rules) {
      final temp = await getStringList(rl);
      if (temp.isNotEmpty) {
        results.add(temp);
        if (ruleAnalyzer.elementsType == '||') {
          break;
        }
      }
    }

    // Combine results
    final resultList = <String>[];
    if (results.isNotEmpty) {
      if (ruleAnalyzer.elementsType == '%%') {
        // Interleave results
        final maxLength = results
            .map((r) => r.length)
            .reduce((a, b) => a > b ? a : b);
        for (int i = 0; i < maxLength; i++) {
          for (final temp in results) {
            if (i < temp.length) {
              resultList.add(temp[i]);
            }
          }
        }
      } else {
        // Concatenate results
        for (final temp in results) {
          resultList.addAll(temp);
        }
      }
    }

    return resultList;
  }

  /// Get single string using XPath
  Future<String?> getString(String rule) async {
    if (rule.isEmpty) {
      return null;
    }

    final ruleAnalyzer = AnalyzeRuleAnalyzer(rule);
    final rules = ruleAnalyzer.splitRule(['&&', '||']);

    if (rules.length == 1) {
      final result = _getResult(rule);
      if (result == null || result.isEmpty) {
        return null;
      }
      return result.map((node) => node.asString()).join('\n');
    }

    final textList = <String>[];
    for (final rl in rules) {
      final temp = await getString(rl);
      if (temp != null && temp.isNotEmpty) {
        textList.add(temp);
        if (ruleAnalyzer.elementsType == '||') {
          break;
        }
      }
    }

    return textList.isEmpty ? null : textList.join('\n');
  }

  /// Execute XPath query
  List<XPathNode>? _getResult(String xPath) {
    if (_nodes.isEmpty) {
      return null;
    }

    try {
      final results = <XPathNode>[];

      for (final node in _nodes) {
        final nodeResults = _executeXPath(node, xPath);
        results.addAll(nodeResults);
      }

      return results.isEmpty ? null : results;
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByXPath] XPath execution error: $e');
      return null;
    }
  }

  /// Execute XPath on a single node
  List<XPathNode> _executeXPath(XPathNode node, String xPath) {
    final results = <XPathNode>[];

    // Handle attribute extraction: //tag/@attr
    if (xPath.contains('/@')) {
      final parts = xPath.split('/@');
      final elementPath = parts[0];
      final attrName = parts.length > 1 ? parts[1] : '';

      final elements = _executeXPath(node, elementPath);
      for (final el in elements) {
        final value = _getAttributeValue(el, attrName);
        if (value != null && value.isNotEmpty) {
          results.add(XPathNode(value));
        }
      }
      return results;
    }

    // Handle text extraction: //tag/text()
    if (xPath.endsWith('/text()')) {
      final elementPath = xPath.substring(0, xPath.length - 7);
      final elements = _executeXPath(node, elementPath);
      for (final el in elements) {
        final textContent = _getDirectTextContent(el);
        if (textContent.isNotEmpty) {
          results.add(XPathNode(textContent));
        }
      }
      return results;
    }

    // Simplified XPath parsing - supports common patterns
    if (_isXml && node.rawNode is xml.XmlElement) {
      return _executeXmlXPath(node.rawNode as xml.XmlElement, xPath);
    } else if (node.rawNode is dom.Element) {
      return _executeHtmlXPath(node.rawNode as dom.Element, xPath);
    }

    return results;
  }

  /// Get direct text content from node (without child elements' text)
  String _getDirectTextContent(XPathNode node) {
    if (node.rawNode is dom.Element) {
      final element = node.rawNode as dom.Element;
      // Get only the direct text nodes, excluding child elements
      final buffer = StringBuffer();
      for (final child in element.nodes) {
        if (child is dom.Text) {
          buffer.write(child.text);
        }
      }
      return buffer.toString().trim();
    } else if (node.rawNode is xml.XmlElement) {
      final element = node.rawNode as xml.XmlElement;
      // Get only the direct text nodes, excluding child elements
      final buffer = StringBuffer();
      for (final child in element.children) {
        if (child is xml.XmlText) {
          buffer.write(child.value);
        }
      }
      return buffer.toString().trim();
    } else if (node.rawNode is dom.Text) {
      return (node.rawNode as dom.Text).text.trim();
    } else if (node.rawNode is xml.XmlText) {
      return (node.rawNode as xml.XmlText).value.trim();
    }
    return node.asString().trim();
  }

  /// Execute XPath on XML element
  List<XPathNode> _executeXmlXPath(xml.XmlElement element, String xPath) {
    final results = <XPathNode>[];

    try {
      // Simple XPath implementation
      if (xPath.startsWith('//')) {
        // Parse the path into segments
        final segments = _parseXPathSegments(xPath.substring(2));

        if (segments.isEmpty) {
          return results;
        }

        // Start with descendant search for first segment
        final firstSeg = segments.first;
        var currentElements = element.descendants
            .whereType<xml.XmlElement>()
            .where(
              (desc) =>
                  firstSeg.tagName == '*' ||
                  desc.name.local == firstSeg.tagName,
            )
            .toList();
        currentElements = _filterXmlByPredicate(
          currentElements,
          firstSeg.predicate,
        );

        // Process remaining segments
        for (int i = 1; i < segments.length; i++) {
          final seg = segments[i];
          final nextElements = <xml.XmlElement>[];

          for (final el in currentElements) {
            List<xml.XmlElement> candidates;

            // 根据 isDescendant 标记决定是搜索后代还是直接子元素
            if (seg.isDescendant) {
              // '//' 语法：在后代中搜索
              candidates = el.descendants
                  .whereType<xml.XmlElement>()
                  .where(
                    (desc) =>
                        seg.tagName == '*' || desc.name.local == seg.tagName,
                  )
                  .toList();
            } else {
              // '/' 语法：只搜索直接子元素
              candidates = el.children
                  .whereType<xml.XmlElement>()
                  .where(
                    (child) =>
                        seg.tagName == '*' || child.name.local == seg.tagName,
                  )
                  .toList();
            }

            final filtered = _filterXmlByPredicate(candidates, seg.predicate);
            nextElements.addAll(filtered);
          }

          currentElements = nextElements;
        }

        results.addAll(currentElements.map((e) => XPathNode(e)));
      } else if (xPath.startsWith('/')) {
        // Absolute path - simplified
        final parts = xPath.substring(1).split('/');
        var current = <xml.XmlElement>[element];

        for (final part in parts) {
          if (part.isEmpty) continue;

          final tagName = _extractTagName(part);
          final predicate = _extractPredicate(part);

          final next = <xml.XmlElement>[];
          for (final el in current) {
            final children = el.children.whereType<xml.XmlElement>().where((
              child,
            ) {
              return tagName == '*' || child.name.local == tagName;
            }).toList();

            final filtered = _filterXmlByPredicate(children, predicate);
            next.addAll(filtered);
          }
          current = next;
        }

        results.addAll(current.map((e) => XPathNode(e)));
      }
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByXPath] XML XPath error: $e');
    }

    return results;
  }

  /// Filter XML elements by predicate with position awareness
  List<xml.XmlElement> _filterXmlByPredicate(
    List<xml.XmlElement> elements,
    String? predicate,
  ) {
    if (predicate == null || predicate.isEmpty) {
      return elements;
    }

    final results = <xml.XmlElement>[];

    for (int i = 0; i < elements.length; i++) {
      final element = elements[i];
      final position = i + 1; // XPath position is 1-based

      if (_matchesXmlPredicateWithPosition(
        element,
        predicate,
        position,
        elements.length,
      )) {
        results.add(element);
      }
    }

    return results;
  }

  /// Check if XML element matches predicate with position context
  bool _matchesXmlPredicateWithPosition(
    xml.XmlElement element,
    String predicate,
    int position,
    int totalCount,
  ) {
    // Handle position() function
    if (predicate.contains('position()')) {
      return _evaluatePositionPredicate(predicate, position);
    }

    // Handle last() function
    if (predicate.contains('last()')) {
      return position == totalCount;
    }

    // Handle numeric index (1-based)
    if (RegExp(r'^\d+$').hasMatch(predicate)) {
      final index = int.tryParse(predicate);
      return index != null && position == index;
    }

    // Handle attribute predicates with 'and' operator
    if (predicate.contains(' and ')) {
      final parts = predicate.split(' and ');
      for (final part in parts) {
        if (!_matchesSimpleXmlPredicate(element, part.trim())) {
          return false;
        }
      }
      return true;
    }

    // Handle contains() function
    if (predicate.contains('contains(')) {
      return _evaluateXmlContainsPredicate(element, predicate);
    }

    // Handle simple attribute predicate
    return _matchesSimpleXmlPredicate(element, predicate);
  }

  /// Evaluate contains() function for XML
  bool _evaluateXmlContainsPredicate(xml.XmlElement element, String predicate) {
    // contains(@attr, 'value')
    final match = RegExp(
      r'''contains\(@(\w+),\s*['"]([^'"]+)['"]\)''',
    ).firstMatch(predicate);
    if (match != null) {
      final attrName = match.group(1)!;
      final searchValue = match.group(2)!;
      final attrValue = element.getAttribute(attrName);
      return attrValue != null && attrValue.contains(searchValue);
    }

    // contains(text(), 'value')
    final textMatch = RegExp(
      r'''contains\(text\(\),\s*['"]([^'"]+)['"]\)''',
    ).firstMatch(predicate);
    if (textMatch != null) {
      final searchValue = textMatch.group(1)!;
      return element.innerText.contains(searchValue);
    }

    return false;
  }

  /// Match simple XML predicate (attribute matching only)
  bool _matchesSimpleXmlPredicate(xml.XmlElement element, String predicate) {
    if (predicate.isEmpty) {
      return true;
    }

    // Handle attribute predicate: @attr='value' or @attr="value"
    if (predicate.startsWith('@')) {
      final attrMatch = RegExp(
        r'''@(\w+)\s*=\s*['"]([^'"]+)['"]''',
      ).firstMatch(predicate);
      if (attrMatch != null) {
        final attrName = attrMatch.group(1)!;
        final attrValue = attrMatch.group(2)!;
        return element.getAttribute(attrName) == attrValue;
      }
    }

    return true;
  }

  /// Execute XPath on HTML element
  List<XPathNode> _executeHtmlXPath(dom.Element element, String xPath) {
    final results = <XPathNode>[];

    try {
      // Simple XPath implementation for HTML
      if (xPath.startsWith('//')) {
        // Parse the path into segments
        final segments = _parseXPathSegments(xPath.substring(2));

        if (segments.isEmpty) {
          return results;
        }

        // Start with descendant search for first segment
        final firstSeg = segments.first;
        List<dom.Element> currentElements;

        if (firstSeg.tagName == '*') {
          currentElements = element.querySelectorAll('*').toList();
        } else {
          currentElements = element.querySelectorAll(firstSeg.tagName).toList();
        }
        currentElements = _filterByPredicate(
          currentElements,
          firstSeg.predicate,
        );

        // Process remaining segments
        for (int i = 1; i < segments.length; i++) {
          final seg = segments[i];
          final nextElements = <dom.Element>[];

          for (final el in currentElements) {
            List<dom.Element> candidates;

            // 根据 isDescendant 标记决定是搜索后代还是直接子元素
            if (seg.isDescendant) {
              // '//' 语法：在后代中搜索
              if (seg.tagName == '*') {
                candidates = el.querySelectorAll('*').toList();
              } else {
                candidates = el.querySelectorAll(seg.tagName).toList();
              }
            } else {
              // '/' 语法：只搜索直接子元素
              if (seg.tagName == '*') {
                candidates = el.children.toList();
              } else {
                candidates = el.children
                    .where((e) => e.localName == seg.tagName)
                    .toList();
              }
            }

            // Handle numeric index in predicate (1-based XPath indexing)
            final filtered = _filterByPredicate(candidates, seg.predicate);
            nextElements.addAll(filtered);
          }

          currentElements = nextElements;
        }

        results.addAll(currentElements.map((e) => XPathNode(e)));
      } else if (xPath.startsWith('/')) {
        // Absolute path - parse segments and traverse
        final segments = _parseXPathSegments(xPath.substring(1));

        if (segments.isEmpty) {
          return results;
        }

        var currentElements = <dom.Element>[element];

        // For absolute paths, start from the document element
        // If the first segment is 'html', we need to find the html element
        if (segments.first.tagName == 'html') {
          // Find the root html element
          var root = element;
          while (root.parent != null && root.parent is dom.Element) {
            root = root.parent as dom.Element;
          }
          if (root.localName == 'html') {
            currentElements = [root];
          } else {
            // Look for html element in descendants
            final htmlElements = root.querySelectorAll('html').toList();
            if (htmlElements.isNotEmpty) {
              currentElements = htmlElements;
            }
          }
        }

        // Process all segments
        for (final seg in segments) {
          final nextElements = <dom.Element>[];

          for (final el in currentElements) {
            // For the first segment or when we're at the matching tag
            List<dom.Element> children;
            if (el.localName == seg.tagName) {
              // If current element matches the segment tag, use it
              children = [el];
            } else {
              // Otherwise find children with matching tag
              if (seg.tagName == '*') {
                children = el.children.toList();
              } else {
                children = el.children
                    .where((e) => e.localName == seg.tagName)
                    .toList();
              }
            }

            final filtered = _filterByPredicate(children, seg.predicate);
            nextElements.addAll(filtered);
          }

          currentElements = nextElements;
        }

        results.addAll(currentElements.map((e) => XPathNode(e)));
      }
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByXPath] HTML XPath error: $e');
    }

    return results;
  }

  /// Parse XPath into segments
  /// 支持中间的 // 语法（descendant-or-self 轴）
  /// 例如：*[@class="author"]//a → 先匹配 *[@class="author"]，然后在其后代中搜索 a
  List<_XPathSegment> _parseXPathSegments(String xPath) {
    final segments = <_XPathSegment>[];

    // 按照 '/' 拆分，但保留 '//' 的语义
    // '//' 会拆成 ['...', '', 'next']，其中空字符串标记下一个 segment 是 descendant 搜索
    final parts = xPath.split('/');

    bool nextIsDescendant = false;
    for (final part in parts) {
      if (part.isEmpty) {
        // 空字符串表示遇到了 '//'，下一个 segment 应该使用 descendant 搜索
        nextIsDescendant = true;
        continue;
      }

      final tagName = _extractTagName(part);
      final predicate = _extractPredicate(part);

      segments.add(
        _XPathSegment(tagName, predicate, isDescendant: nextIsDescendant),
      );
      nextIsDescendant = false;
    }

    return segments;
  }

  /// Filter elements by predicate with position awareness
  List<dom.Element> _filterByPredicate(
    List<dom.Element> elements,
    String? predicate,
  ) {
    if (predicate == null || predicate.isEmpty) {
      return elements;
    }

    final results = <dom.Element>[];

    for (int i = 0; i < elements.length; i++) {
      final element = elements[i];
      final position = i + 1; // XPath position is 1-based

      if (_matchesHtmlPredicateWithPosition(
        element,
        predicate,
        position,
        elements.length,
      )) {
        results.add(element);
      }
    }

    return results;
  }

  /// Check if HTML element matches predicate with position context
  bool _matchesHtmlPredicateWithPosition(
    dom.Element element,
    String predicate,
    int position,
    int totalCount,
  ) {
    // Handle position() function
    if (predicate.contains('position()')) {
      return _evaluatePositionPredicate(predicate, position);
    }

    // Handle last() function
    if (predicate.contains('last()')) {
      return position == totalCount;
    }

    // Handle numeric index (1-based)
    if (RegExp(r'^\d+$').hasMatch(predicate)) {
      final index = int.tryParse(predicate);
      return index != null && position == index;
    }

    // Handle attribute predicates with 'and' operator
    if (predicate.contains(' and ')) {
      final parts = predicate.split(' and ');
      for (final part in parts) {
        if (!_matchesSimpleHtmlPredicate(element, part.trim())) {
          return false;
        }
      }
      return true;
    }

    // Handle contains() function
    if (predicate.contains('contains(')) {
      return _evaluateContainsPredicate(element, predicate);
    }

    // Handle simple attribute predicate
    return _matchesSimpleHtmlPredicate(element, predicate);
  }

  /// Evaluate position-based predicates
  bool _evaluatePositionPredicate(String predicate, int position) {
    // position()=N
    final equalMatch = RegExp(
      r'position\(\)\s*=\s*(\d+)',
    ).firstMatch(predicate);
    if (equalMatch != null) {
      final value = int.tryParse(equalMatch.group(1)!);
      return value != null && position == value;
    }

    // position()>N
    final greaterMatch = RegExp(
      r'position\(\)\s*>\s*(\d+)',
    ).firstMatch(predicate);
    if (greaterMatch != null) {
      final value = int.tryParse(greaterMatch.group(1)!);
      return value != null && position > value;
    }

    // position()<N
    final lessMatch = RegExp(r'position\(\)\s*<\s*(\d+)').firstMatch(predicate);
    if (lessMatch != null) {
      final value = int.tryParse(lessMatch.group(1)!);
      return value != null && position < value;
    }

    // position()>=N
    final greaterEqualMatch = RegExp(
      r'position\(\)\s*>=\s*(\d+)',
    ).firstMatch(predicate);
    if (greaterEqualMatch != null) {
      final value = int.tryParse(greaterEqualMatch.group(1)!);
      return value != null && position >= value;
    }

    // position()<=N
    final lessEqualMatch = RegExp(
      r'position\(\)\s*<=\s*(\d+)',
    ).firstMatch(predicate);
    if (lessEqualMatch != null) {
      final value = int.tryParse(lessEqualMatch.group(1)!);
      return value != null && position <= value;
    }

    return false;
  }

  /// Evaluate contains() function
  bool _evaluateContainsPredicate(dom.Element element, String predicate) {
    // contains(@attr, 'value')
    final match = RegExp(
      r'''contains\(@(\w+),\s*['"]([^'"]+)['"]\)''',
    ).firstMatch(predicate);
    if (match != null) {
      final attrName = match.group(1)!;
      final searchValue = match.group(2)!;
      final attrValue = element.attributes[attrName];
      return attrValue != null && attrValue.contains(searchValue);
    }

    // contains(text(), 'value')
    final textMatch = RegExp(
      r'''contains\(text\(\),\s*['"]([^'"]+)['"]\)''',
    ).firstMatch(predicate);
    if (textMatch != null) {
      final searchValue = textMatch.group(1)!;
      return element.text.contains(searchValue);
    }

    return false;
  }

  /// Match simple HTML predicate (attribute matching only)
  bool _matchesSimpleHtmlPredicate(dom.Element element, String predicate) {
    if (predicate.isEmpty) {
      return true;
    }

    // Handle attribute predicate: @attr='value' or @attr="value"
    if (predicate.startsWith('@')) {
      final attrMatch = RegExp(
        r'''@(\w+)\s*=\s*['"]([^'"]+)['"]''',
      ).firstMatch(predicate);
      if (attrMatch != null) {
        final attrName = attrMatch.group(1)!;
        final attrValue = attrMatch.group(2)!;
        return element.attributes[attrName] == attrValue;
      }
    }

    return true;
  }

  /// Extract tag name from XPath part
  String _extractTagName(String pathPart) {
    final bracketIndex = pathPart.indexOf('[');
    if (bracketIndex > 0) {
      return pathPart.substring(0, bracketIndex);
    }
    return pathPart.split('/').first;
  }

  /// Extract predicate from XPath part
  String? _extractPredicate(String pathPart) {
    final match = RegExp(r'\[([^\]]+)\]').firstMatch(pathPart);
    return match?.group(1);
  }

  /// Get attribute value from node
  String? _getAttributeValue(XPathNode node, String attrName) {
    if (node.rawNode is xml.XmlElement) {
      return (node.rawNode as xml.XmlElement).getAttribute(attrName);
    } else if (node.rawNode is dom.Element) {
      return (node.rawNode as dom.Element).attributes[attrName];
    }
    return null;
  }
}
