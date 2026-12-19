import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parse;
import 'package:json_path/json_path.dart';
import 'package:intl/intl.dart';
import 'package:xml/xml.dart' as xml;

import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:legado_ios/utils/logger.dart';

/// 增强的XPath解析器
///
/// 支持的XPath语法：
/// - //tagname - 选择所有tagname元素
/// - //@attr - 选择文档中所有attr属性值
/// - //tagname[@attr] - 选择有attr属性的元素
/// - //tagname[@attr='value'] - 选择属性值匹配的元素
/// - //tagname/text() - 选择元素的文本内容
/// - //tagname/@attr - 选择元素的属性值
/// - //tagname[1] - 选择第一个匹配元素 (1-based)
/// - //tagname[last()] - 选择最后一个匹配元素
/// - //tagname[last()-1] - 选择倒数第二个匹配元素
/// - //tagname[contains(text(),'value')] - 选择文本包含value的元素
/// - //tagname[contains(@attr,'value')] - 选择属性包含value的元素
/// - //tagname[starts-with(@attr,'value')] - 选择属性以value开头的元素
/// - //tagname[not(@attr)] - 选择没有attr属性的元素
/// - //parent/child - 多级路径选择
/// - //parent//descendant - 后代选择
/// - //* - 通配符选择所有元素
class EnhancedXPathParser {
  static final RegExp _scalarXPathFunctionPattern = RegExp(
    r'^(count|sum|concat|string-length|substring-after-last|substring-before-last|substring-after|substring-before|substring-ex|format-date|substring|starts-with|contains|not|first|last|position)\s*\(([\s\S]*)\)$',
    caseSensitive: false,
  );
  static final RegExp _terminalTextAxisPattern = RegExp(
    r'^(?:(.*)/)?(descendant-or-self|following-sibling|preceding-sibling|descendant|following|preceding|child|self)::text\(\)(?:\[(\d+)\])?$',
    caseSensitive: false,
  );
  static final RegExp _abbreviatedTextAxisPattern = RegExp(
    r'^(.*?)(//|/)text\(\)(?:\[(\d+)\])?$',
    caseSensitive: false,
  );

  static ({String contextPath, String axis, int? position})?
  _parseTerminalTextAxis(String xpath) {
    final namedAxis = _terminalTextAxisPattern.firstMatch(xpath);
    if (namedAxis != null) {
      return (
        contextPath: namedAxis.group(1) ?? '',
        axis: namedAxis.group(2)!.toLowerCase(),
        position: int.tryParse(namedAxis.group(3) ?? ''),
      );
    }
    if (xpath.trim() == 'text()') {
      return (contextPath: '', axis: 'child', position: null);
    }
    final abbreviated = _abbreviatedTextAxisPattern.firstMatch(xpath);
    if (abbreviated == null) return null;
    return (
      contextPath: abbreviated.group(1) ?? '',
      axis: abbreviated.group(2) == '//' ? 'descendant' : 'child',
      position: int.tryParse(abbreviated.group(3) ?? ''),
    );
  }

  static final RegExp _terminalXPathNodeTestPattern = RegExp(
    r'^(?:(.*)/)?(allText|outerHtml|html|num|node)\(\)$',
    caseSensitive: false,
  );

  static ({String contextPath, String name})? _parseTerminalXPathNodeTest(
    String xpath,
  ) {
    final match = _terminalXPathNodeTestPattern.firstMatch(xpath);
    if (match == null) return null;
    return (
      contextPath: match.group(1) ?? '',
      name: match.group(2)!.toLowerCase(),
    );
  }

  static List<String> _splitXPathFunctionArguments(String source) {
    final arguments = <String>[];
    final buffer = StringBuffer();
    String? quote;
    var escaped = false;
    var bracketDepth = 0;
    var parenthesisDepth = 0;

    for (var index = 0; index < source.length; index++) {
      final char = source[index];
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
      } else if (char == ',' && bracketDepth == 0 && parenthesisDepth == 0) {
        arguments.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }

    final lastArgument = buffer.toString().trim();
    if (lastArgument.isNotEmpty) arguments.add(lastArgument);
    return arguments;
  }

  static dynamic _evaluateScalarXPathFunction(
    String name,
    String argumentsSource,
    List<dynamic> Function(String expression) evaluateNodeSet,
  ) {
    final arguments = _splitXPathFunctionArguments(argumentsSource);
    switch (name) {
      case 'first':
      case 'last':
      case 'position':
        return 1;
      case 'count':
        return arguments.isEmpty ? 0 : evaluateNodeSet(arguments.first).length;
      case 'sum':
        if (arguments.isEmpty) return 0.0;
        final nodes = evaluateNodeSet(arguments.first);
        var sum = 0.0;
        for (final node in nodes) {
          final value = _xpathFunctionStringValue(node);
          final number = double.tryParse(value.trim());
          if (number == null) return null;
          sum += number;
        }
        return sum;
      case 'concat':
        return arguments
            .map(
              (argument) =>
                  _xpathFunctionStringArgument(argument, evaluateNodeSet),
            )
            .join();
      case 'contains':
        if (arguments.length < 2) return false;
        return _xpathFunctionStringArgument(
          arguments[0],
          evaluateNodeSet,
        ).contains(_xpathFunctionStringArgument(arguments[1], evaluateNodeSet));
      case 'starts-with':
        if (arguments.length < 2) return false;
        return _xpathFunctionStringArgument(
          arguments[0],
          evaluateNodeSet,
        ).startsWith(
          _xpathFunctionStringArgument(arguments[1], evaluateNodeSet),
        );
      case 'not':
        if (arguments.length != 1) return false;
        return !_xpathFunctionBooleanArgument(
          arguments.single,
          evaluateNodeSet,
        );
      case 'string-length':
        if (arguments.isEmpty) return 0;
        return _xpathFunctionStringArgument(
          arguments.first,
          evaluateNodeSet,
        ).length;
      case 'substring-before':
        if (arguments.length < 2) return '';
        return _xpathSubstringBefore(
          _xpathFunctionStringArgument(arguments[0], evaluateNodeSet),
          _xpathFunctionStringArgument(arguments[1], evaluateNodeSet),
        );
      case 'substring-after':
        if (arguments.length < 2) return '';
        return _xpathSubstringAfter(
          _xpathFunctionStringArgument(arguments[0], evaluateNodeSet),
          _xpathFunctionStringArgument(arguments[1], evaluateNodeSet),
        );
      case 'substring-before-last':
        if (arguments.length < 2) return '';
        return _xpathSubstringBefore(
          _xpathFunctionStringArgument(arguments[0], evaluateNodeSet),
          _xpathFunctionStringArgument(arguments[1], evaluateNodeSet),
          last: true,
        );
      case 'substring-after-last':
        if (arguments.length < 2) return '';
        return _xpathSubstringAfter(
          _xpathFunctionStringArgument(arguments[0], evaluateNodeSet),
          _xpathFunctionStringArgument(arguments[1], evaluateNodeSet),
          last: true,
        );
      case 'substring-ex':
        if (arguments.length < 2) return '';
        final source = _xpathFunctionStringArgument(
          arguments[0],
          evaluateNodeSet,
        );
        final start = _xpathFunctionNumberArgument(
          arguments[1],
          evaluateNodeSet,
        );
        if (!start.isFinite) return '';
        final end = arguments.length > 2
            ? _xpathFunctionNumberArgument(arguments[2], evaluateNodeSet)
            : null;
        if (end != null && !end.isFinite) return '';
        return _xpathSubstringWithIndices(source, start.toInt(), end?.toInt());
      case 'format-date':
        if (arguments.length < 2) return null;
        final value = _xpathFunctionStringArgument(
          arguments[0],
          evaluateNodeSet,
        );
        final pattern = _xpathFunctionStringArgument(
          arguments[1],
          evaluateNodeSet,
        );
        final locale = arguments.length > 2
            ? _xpathFunctionStringArgument(arguments[2], evaluateNodeSet)
            : null;
        final normalizedValue = value.replaceAllMapped(
          RegExp(r'\b(am|pm)\b', caseSensitive: false),
          (match) => match.group(1)!.toUpperCase(),
        );
        if (locale != null && locale.isNotEmpty) {
          try {
            return DateFormat(pattern, locale).parse(normalizedValue);
          } catch (_) {
            // Fall back to the runtime's default locale when intl data is absent.
          }
        }
        return DateFormat(pattern).parse(normalizedValue);
      case 'substring':
        if (arguments.length < 2) return '';
        final source = _xpathFunctionStringArgument(
          arguments[0],
          evaluateNodeSet,
        );
        final startValue = _xpathFunctionNumberArgument(
          arguments[1],
          evaluateNodeSet,
        );
        final roundedStart = _xpathRound(startValue);
        if (roundedStart.isNaN) return '';
        if (arguments.length < 3) {
          if (roundedStart == double.infinity) return '';
          if (roundedStart == double.negativeInfinity || roundedStart <= 1) {
            return source;
          }
          final startIndex = roundedStart.toInt() - 1;
          return startIndex >= source.length
              ? ''
              : source.substring(startIndex);
        }
        final length = _xpathRound(
          _xpathFunctionNumberArgument(arguments[2], evaluateNodeSet),
        );
        if (length.isNaN) return '';
        final endLimit = roundedStart + length;
        if (endLimit.isNaN || endLimit <= 1) return '';
        final startIndex = roundedStart <= 1
            ? 0
            : roundedStart >= source.length + 1
            ? source.length
            : roundedStart.toInt() - 1;
        final endIndex =
            endLimit == double.infinity || endLimit >= source.length + 1
            ? source.length
            : endLimit == double.negativeInfinity
            ? 0
            : endLimit.toInt() - 1;
        if (endIndex <= startIndex) return '';
        return source.substring(startIndex, endIndex);
      default:
        return null;
    }
  }

  static String _xpathSubstringBefore(
    String target,
    String separator, {
    bool last = false,
  }) {
    if (target.isEmpty || separator.isEmpty) return '';
    final index = last
        ? target.lastIndexOf(separator)
        : target.indexOf(separator);
    return index < 0 ? '' : target.substring(0, index);
  }

  static String _xpathSubstringAfter(
    String target,
    String separator, {
    bool last = false,
  }) {
    if (target.isEmpty || separator.isEmpty) return '';
    final index = last
        ? target.lastIndexOf(separator)
        : target.indexOf(separator);
    if (index < 0) return '';
    return target.substring(index + separator.length);
  }

  static String _xpathSubstringWithIndices(String target, int start, int? end) {
    int normalize(int index) {
      final translated = index < 0 ? target.length + index : index;
      if (translated < 0) return 0;
      if (translated > target.length) return target.length;
      return translated;
    }

    final startIndex = normalize(start);
    final endIndex = end == null ? target.length : normalize(end);
    if (endIndex < startIndex) return '';
    return target.substring(startIndex, endIndex);
  }

  static String _xpathFunctionStringArgument(
    String expression,
    List<dynamic> Function(String expression) evaluateNodeSet,
  ) {
    final value = expression.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      return value.substring(1, value.length - 1);
    }
    if (double.tryParse(value) != null) return value;
    final nested = _scalarXPathFunctionPattern.firstMatch(value);
    if (nested != null) {
      final result = _evaluateScalarXPathFunction(
        nested.group(1)!.toLowerCase(),
        nested.group(2)!,
        evaluateNodeSet,
      );
      return result?.toString() ?? '';
    }
    final nodes = evaluateNodeSet(value);
    return nodes.isEmpty ? '' : _xpathFunctionStringValue(nodes.first);
  }

  static double _xpathFunctionNumberArgument(
    String expression,
    List<dynamic> Function(String expression) evaluateNodeSet,
  ) {
    final value = expression.trim();
    final literal = double.tryParse(value);
    if (literal != null) return literal;
    return double.tryParse(
          _xpathFunctionStringArgument(value, evaluateNodeSet).trim(),
        ) ??
        double.nan;
  }

  static double _xpathRound(double value) {
    if (!value.isFinite) return value;
    final floor = value.floor();
    return value - floor < 0.5 ? floor.toDouble() : (floor + 1).toDouble();
  }

  static bool _xpathFunctionBooleanArgument(
    String expression,
    List<dynamic> Function(String expression) evaluateNodeSet,
  ) {
    final value = expression.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      return value.length > 2;
    }
    final number = double.tryParse(value);
    if (number != null) return !number.isNaN && number != 0;
    final nested = _scalarXPathFunctionPattern.firstMatch(value);
    if (nested != null) {
      return _xpathValueAsBoolean(
        _evaluateScalarXPathFunction(
          nested.group(1)!.toLowerCase(),
          nested.group(2)!,
          evaluateNodeSet,
        ),
      );
    }
    return evaluateNodeSet(value).isNotEmpty;
  }

  static bool _xpathValueAsBoolean(dynamic value) {
    if (value is bool) return value;
    if (value is num) return !value.isNaN && value != 0;
    if (value is String) return value.isNotEmpty;
    if (value is Iterable) return value.isNotEmpty;
    return value != null;
  }

  static String _xpathFunctionStringValue(dynamic node) {
    if (node is dom.Element) return _xpathAllText(node);
    if (node is dom.Text) return node.text;
    return node?.toString() ?? '';
  }

  static dynamic _evaluateTerminalXPathNodeTest(
    String name,
    List<dom.Element> elements,
  ) {
    switch (name) {
      case 'node':
        final nodes = <dynamic>[];
        for (final element in elements) {
          nodes.addAll(element.children);
          final ownText = _extractDirectTextNodes([element]).join(' ');
          if (ownText.isNotEmpty) nodes.add(ownText);
        }
        return nodes;
      case 'alltext':
        return elements.map(_xpathAllText).toList();
      case 'html':
        return elements.map((element) => element.innerHtml).toList();
      case 'outerhtml':
        return elements.map((element) => element.outerHtml).toList();
      case 'num':
        final text = elements.map(_xpathAllText).join();
        final match = RegExp(r'\d*\.?\d+').firstMatch(text);
        if (match == null) return null;
        final number = double.tryParse(match.group(0)!);
        if (number == null) return null;
        return number == number.truncateToDouble() ? number.toInt() : number;
      default:
        return [];
    }
  }

  static String _xpathAllText(dom.Element element) {
    if (element.localName == 'script') {
      return element.nodes
          .whereType<dom.Text>()
          .map((node) => node.text)
          .join();
    }
    return element.text;
  }

  static List<dynamic> _evaluateXPathNodeSetOnElement(
    String xpath,
    dom.Element root,
  ) {
    xpath = _normalizeXPathAttributeAxis(xpath.trim());
    final globalAttribute = RegExp(r'^//@([\w.:-]+)$').firstMatch(xpath);
    if (globalAttribute != null) {
      return _findAttributeNodeValues(root, globalAttribute.group(1)!);
    }
    final textAxis = _parseTerminalTextAxis(xpath);
    if (textAxis != null) {
      final contexts = textAxis.contextPath.isEmpty
          ? <dom.Element>[root]
          : _findElementsByXPathOnElement(textAxis.contextPath, root);
      return _evaluateTextAxisValues(textAxis, contexts, root);
    }
    final nodeTest = _parseTerminalXPathNodeTest(xpath);
    if (nodeTest != null) {
      final contexts = nodeTest.contextPath.isEmpty
          ? <dom.Element>[root]
          : _findElementsByXPathOnElement(nodeTest.contextPath, root);
      return _evaluateTerminalXPathNodeTest(nodeTest.name, contexts);
    }
    if (xpath == 'text()') return _extractRawDirectTextNodes([root]);
    if (xpath.endsWith('/text()')) {
      final elementXPath = xpath.substring(0, xpath.length - 7);
      return _extractRawDirectTextNodes(
        _findElementsByXPathOnElement(elementXPath, root),
      );
    }
    final attribute = RegExp(r'/@([\w.:-]+)$').firstMatch(xpath);
    if (attribute != null) {
      final name = attribute.group(1)!;
      final elements = _findElementsByXPathOnElement(
        xpath.substring(0, attribute.start),
        root,
      );
      return elements
          .where((element) => element.attributes.containsKey(name))
          .map((element) => element.attributes[name] ?? '')
          .toList();
    }
    return _findElementsByXPathOnElement(xpath, root);
  }

  static List<dynamic> _evaluateXPathNodeSet(
    String xpath,
    dom.Document document,
  ) {
    final root = document.documentElement;
    if (root == null) return [];
    xpath = _normalizeXPathAttributeAxis(xpath.trim());
    final globalAttribute = RegExp(r'^//@([\w.:-]+)$').firstMatch(xpath);
    if (globalAttribute != null) {
      return _findAttributeNodeValues(root, globalAttribute.group(1)!);
    }
    final textAxis = _parseTerminalTextAxis(xpath);
    if (textAxis != null) {
      final contexts = textAxis.contextPath.isEmpty
          ? <dom.Element>[root]
          : _findElementsByXPath(textAxis.contextPath, document);
      return _evaluateTextAxisValues(textAxis, contexts, root);
    }
    final nodeTest = _parseTerminalXPathNodeTest(xpath);
    if (nodeTest != null) {
      final contexts = nodeTest.contextPath.isEmpty
          ? <dom.Element>[root]
          : _findElementsByXPath(nodeTest.contextPath, document);
      return _evaluateTerminalXPathNodeTest(nodeTest.name, contexts);
    }
    if (xpath == 'text()') return _extractRawDirectTextNodes([root]);
    if (xpath.endsWith('/text()')) {
      final elementXPath = xpath.substring(0, xpath.length - 7);
      return _extractRawDirectTextNodes(
        _findElementsByXPath(elementXPath, document),
      );
    }
    final attribute = RegExp(r'/@([\w.:-]+)$').firstMatch(xpath);
    if (attribute != null) {
      final name = attribute.group(1)!;
      final elements = _findElementsByXPath(
        xpath.substring(0, attribute.start),
        document,
      );
      return elements
          .where((element) => element.attributes.containsKey(name))
          .map((element) => element.attributes[name] ?? '')
          .toList();
    }
    return _findElementsByXPath(xpath, document);
  }

  static List<String> _findAttributeNodeValues(
    dom.Element root,
    String attributeName,
  ) {
    final values = <String>[];
    void visit(dom.Element element) {
      if (element.attributes.containsKey(attributeName)) {
        values.add(element.attributes[attributeName] ?? '');
      }
      for (final child in element.children) {
        visit(child);
      }
    }

    visit(root);
    return values;
  }

  static List<String> _extractRawDirectTextNodes(List<dom.Element> elements) {
    final values = <String>[];
    for (final element in elements) {
      for (final node in element.nodes) {
        if (node is dom.Text) values.add(node.text);
      }
    }
    return values;
  }

  static final RegExp _attrValueQuoteRegex = RegExp("^['\"]|['\"]\$");

  /// 解析XPath表达式并执行
  ///
  /// [content] 可以是 String（HTML 字符串）或 dom.Element（DOM 元素）
  /// 当传入 dom.Element 时，直接在该元素上执行 XPath，避免重新解析丢失表格结构
  static dynamic executeXPath(
    String xpath,
    dynamic content, {
    String? baseUrl,
  }) {
    try {
      if (content is dom.Element) {
        // 直接在 Element 上执行 XPath，不需要重新解析
        return _evaluateXPathOnElement(xpath, content, baseUrl: baseUrl);
      } else {
        // XML XPath must preserve case; the HTML parser normalizes tag names.
        final source = content.toString();
        final isXml = _hasXmlDeclaration(source);
        final document = isXml ? _parseXmlForXPath(source) : parse(source);
        final effectiveXPath = isXml ? _anchorXmlAbsolutePath(xpath) : xpath;
        return _evaluateXPath(effectiveXPath, document, baseUrl: baseUrl);
      }
    } catch (e) {
      AppLogger.instance.debug('[XPATH ERROR] $e');
      return [];
    }
  }

  static bool _hasXmlDeclaration(String source) =>
      RegExp(r'^\s*<\?xml(?:\s|\?)', caseSensitive: false).hasMatch(source);

  static String _normalizeXPathAttributeAxis(String xpath) {
    final match = RegExp(r'^(.*?)/attribute::([\w.:-]+)$').firstMatch(xpath);
    if (match == null) return xpath;
    return '${match.group(1)}/@${match.group(2)}';
  }

  static String _anchorXmlAbsolutePath(String xpath) {
    final path = xpath.trim();
    final scalarFunction = _scalarXPathFunctionPattern.firstMatch(path);
    if (scalarFunction != null) {
      final arguments = _splitXPathFunctionArguments(scalarFunction.group(2)!);
      final anchoredArguments = arguments.map(_anchorXmlAbsolutePath).join(',');
      return '${scalarFunction.group(1)}($anchoredArguments)';
    }
    if (!path.startsWith('/') || path.startsWith('//')) return xpath;
    if (path.startsWith('/@')) return '/html/*$path';
    return '/html$path';
  }

  static dom.Document _parseXmlForXPath(String source) {
    final xmlDocument = xml.XmlDocument.parse(source);
    final document = dom.Document();
    final htmlRoot = dom.Element.tag('html');
    htmlRoot.append(_convertXmlElement(xmlDocument.rootElement));
    document.append(htmlRoot);
    return document;
  }

  static dom.Element _convertXmlElement(xml.XmlElement source) {
    final element = dom.Element.tag(source.name.qualified);
    for (final attribute in source.attributes) {
      element.attributes[attribute.name.qualified] = attribute.value;
    }
    for (final child in source.children) {
      if (child is xml.XmlElement) {
        element.append(_convertXmlElement(child));
      } else if (child is xml.XmlText) {
        element.append(dom.Text(child.value));
      }
    }
    return element;
  }

  /// 在单个 Element 上执行 XPath（不重新解析，保持元素结构完整）
  static dynamic _evaluateXPathOnElement(
    String xpath,
    dom.Element element, {
    String? baseUrl,
  }) {
    // 清理XPath表达式
    xpath = _normalizeXPathAttributeAxis(xpath.trim());

    final scalarFunction = _scalarXPathFunctionPattern.firstMatch(xpath);
    if (scalarFunction != null) {
      return _evaluateScalarXPathFunction(
        scalarFunction.group(1)!.toLowerCase(),
        scalarFunction.group(2)!,
        (expression) => _evaluateXPathNodeSetOnElement(expression, element),
      );
    }

    final textAxis = _parseTerminalTextAxis(xpath);
    if (textAxis != null) {
      final contexts = textAxis.contextPath.isEmpty
          ? <dom.Element>[element]
          : _findElementsByXPathOnElement(textAxis.contextPath, element);
      return _evaluateTextAxisValues(textAxis, contexts, element);
    }

    final nodeTest = _parseTerminalXPathNodeTest(xpath);
    if (nodeTest != null) {
      final contexts = nodeTest.contextPath.isEmpty
          ? <dom.Element>[element]
          : _findElementsByXPathOnElement(nodeTest.contextPath, element);
      return _evaluateTerminalXPathNodeTest(nodeTest.name, contexts);
    }

    // 1. 处理全局属性选择 //@attr
    final globalAttrMatch = RegExp(r'^//@([\w.:-]+)$').firstMatch(xpath);
    if (globalAttrMatch != null) {
      final attrName = globalAttrMatch.group(1)!;
      return _findAllAttributeValues(element, attrName, baseUrl);
    }

    // 2. 处理文本节点提取 //xxx/text()
    if (xpath.endsWith('/text()')) {
      final elementXPath = xpath.substring(0, xpath.length - 7);
      final elements = _findElementsByXPathOnElement(elementXPath, element);
      return _extractDirectTextNodes(elements);
    }

    // 3. 处理属性提取 //xxx/@attr
    final attrMatch = RegExp(r'/@([\w.:-]+)$').firstMatch(xpath);
    if (attrMatch != null) {
      final attrName = attrMatch.group(1)!;
      final elementXPath = xpath.substring(0, attrMatch.start);
      final elements = _findElementsByXPathOnElement(elementXPath, element);
      final attrs = elements
          .map((e) => e.attributes[attrName] ?? '')
          .where((a) => a.isNotEmpty)
          .toList();

      if (attrName == 'href' || attrName == 'src') {
        return attrs.map((attr) => _resolveUrl(attr, baseUrl)).toList();
      }
      return attrs;
    }

    // 4. 处理普通元素选择
    final elements = _findElementsByXPathOnElement(xpath, element);
    return elements;
  }

  /// 在单个 Element 上查找匹配的元素
  static List<dom.Element> _findElementsByXPathOnElement(
    String xpath,
    dom.Element rootElement,
  ) {
    List<dom.Element> currentElements = [rootElement];
    bool searchDescendants = false;

    // 确定初始搜索范围
    if (xpath.startsWith('.//')) {
      xpath = xpath.substring(3);
      searchDescendants = true;
    } else if (xpath.startsWith('./')) {
      xpath = xpath.substring(2);
    } else if (xpath.startsWith('//')) {
      searchDescendants = true;
      xpath = xpath.substring(2);
    } else if (xpath.startsWith('/')) {
      xpath = xpath.substring(1);
    } else if (_parseXPathAxisStep(xpath) == null) {
      searchDescendants = true;
    }

    final segments = _parseXPathSegments(xpath);
    if (segments.isEmpty) {
      return currentElements;
    }

    for (int i = 0; i < segments.length; i++) {
      final segment = segments[i];

      if (segment == '//') {
        searchDescendants = true;
        continue;
      }

      final axisStep = _parseXPathAxisStep(segment);
      final nextElements = <dom.Element>[];
      for (final element in currentElements) {
        if (axisStep != null) {
          final contexts = searchDescendants
              ? _getAllDescendants(element)
              : <dom.Element>[element];
          for (final context in contexts) {
            final candidates = _xpathAxisCandidates(axisStep.axis, context);
            nextElements.addAll(
              _processXPathSegment(
                axisStep.nodeTest,
                candidates,
                positionWithinAxis: true,
              ),
            );
          }
          continue;
        }

        final candidates = searchDescendants
            ? _getAllDescendants(element)
            : element.children.toList();
        nextElements.addAll(_processXPathSegment(segment, candidates));
      }

      currentElements = _sortXPathDocumentOrder(nextElements);
      searchDescendants = false;
    }

    return currentElements;
  }

  static dynamic _evaluateXPath(
    String xpath,
    dom.Document document, {
    String? baseUrl,
  }) {
    // 清理XPath表达式
    xpath = _normalizeXPathAttributeAxis(xpath.trim());

    final scalarFunction = _scalarXPathFunctionPattern.firstMatch(xpath);
    if (scalarFunction != null) {
      return _evaluateScalarXPathFunction(
        scalarFunction.group(1)!.toLowerCase(),
        scalarFunction.group(2)!,
        (expression) => _evaluateXPathNodeSet(expression, document),
      );
    }

    final textAxis = _parseTerminalTextAxis(xpath);
    if (textAxis != null) {
      final root = document.documentElement;
      if (root == null) return <String>[];
      final contexts = textAxis.contextPath.isEmpty
          ? <dom.Element>[root]
          : _findElementsByXPath(textAxis.contextPath, document);
      return _evaluateTextAxisValues(textAxis, contexts, root);
    }

    final nodeTest = _parseTerminalXPathNodeTest(xpath);
    if (nodeTest != null) {
      final root = document.documentElement;
      if (root == null) return [];
      final contexts = nodeTest.contextPath.isEmpty
          ? <dom.Element>[root]
          : _findElementsByXPath(nodeTest.contextPath, document);
      return _evaluateTerminalXPathNodeTest(nodeTest.name, contexts);
    }

    // 1. 处理全局属性选择 //@attr（选择文档中所有指定属性的值）
    final globalAttrMatch = RegExp(r'^//@([\w.:-]+)$').firstMatch(xpath);
    if (globalAttrMatch != null) {
      final attrName = globalAttrMatch.group(1)!;
      return _findAllAttributeValues(
        document.documentElement!,
        attrName,
        baseUrl,
      );
    }

    // 2. 处理文本节点提取 //xxx/text()
    if (xpath.endsWith('/text()')) {
      final elementXPath = xpath.substring(0, xpath.length - 7);
      final elements = _findElementsByXPath(elementXPath, document);
      return _extractDirectTextNodes(elements);
    }

    // 3. 处理属性提取 //xxx/@attr
    final attrMatch = RegExp(r'/@([\w.:-]+)$').firstMatch(xpath);
    if (attrMatch != null) {
      final attrName = attrMatch.group(1)!;
      final elementXPath = xpath.substring(0, attrMatch.start);
      final elements = _findElementsByXPath(elementXPath, document);
      final attrs = elements
          .map((e) => e.attributes[attrName] ?? '')
          .where((a) => a.isNotEmpty)
          .toList();

      if (attrName == 'href' || attrName == 'src') {
        return attrs.map((attr) => _resolveUrl(attr, baseUrl)).toList();
      }
      return attrs;
    }

    // 4. 处理普通元素选择
    final elements = _findElementsByXPath(xpath, document);
    return elements;
  }

  static List<String> _extractDirectTextNodes(List<dom.Element> elements) {
    final textNodes = <String>[];
    for (final element in elements) {
      for (final node in element.nodes) {
        if (node is dom.Text) {
          final text = node.text.trim();
          if (text.isNotEmpty) textNodes.add(text);
        }
      }
    }
    return textNodes;
  }

  static String? _firstDirectTextNodeValue(dom.Element element) {
    for (final node in element.nodes) {
      if (node is dom.Text) return node.text;
    }
    return null;
  }

  /// 查找文档中所有指定属性的值（用于 //@attr 语法）
  static List<String> _findAllAttributeValues(
    dom.Element element,
    String attrName,
    String? baseUrl,
  ) {
    final results = <String>[];

    void traverse(dom.Element current) {
      final attr = current.attributes[attrName];
      if (attr != null && attr.isNotEmpty) {
        if (attrName == 'href' || attrName == 'src') {
          results.add(_resolveUrl(attr, baseUrl));
        } else {
          results.add(attr);
        }
      }
      for (final child in current.children) {
        traverse(child);
      }
    }

    traverse(element);
    return results;
  }

  static List<dom.Element> _findElementsByXPath(
    String xpath,
    dom.Document document,
  ) {
    if (document.documentElement == null) {
      return [];
    }

    final rootElement = document.documentElement!;
    var isAbsolutePath = false;
    List<dom.Element> currentElements = [rootElement];
    bool searchDescendants = false;

    // 确定初始搜索范围
    if (xpath.startsWith('.//')) {
      searchDescendants = true;
      xpath = xpath.substring(3);
    } else if (xpath.startsWith('./')) {
      xpath = xpath.substring(2);
    } else if (xpath.startsWith('//')) {
      searchDescendants = true;
      xpath = xpath.substring(2);
      // 与单元素上下文保持一致：从根节点作为唯一上下文开始
      currentElements = [rootElement];
    } else if (xpath.startsWith('/')) {
      isAbsolutePath = true;
      xpath = xpath.substring(1);
    } else if (_parseXPathAxisStep(xpath) == null) {
      // 默认搜索所有后代
      searchDescendants = true;
    }

    final segments = _parseXPathSegments(xpath);
    if (segments.isEmpty) {
      return currentElements;
    }

    if (isAbsolutePath) {
      final rootSegment = segments.removeAt(0);
      final rootTag = rootSegment.split('[').first.trim();
      final documentTag = rootElement.localName ?? '';
      if (rootTag != '*' && rootTag != documentTag) return [];
      currentElements = _processXPathSegment(rootSegment, [rootElement]);
      if (currentElements.isEmpty) return [];
    }

    for (int i = 0; i < segments.length; i++) {
      final segment = segments[i];

      if (segment == '//') {
        searchDescendants = true;
        continue;
      }

      final axisStep = _parseXPathAxisStep(segment);
      final nextElements = <dom.Element>[];

      for (final element in currentElements) {
        if (axisStep != null) {
          final contexts = searchDescendants
              ? <dom.Element>[element, ..._getAllDescendants(element)]
              : <dom.Element>[element];
          for (final context in contexts) {
            final candidates = _xpathAxisCandidates(axisStep.axis, context);
            nextElements.addAll(
              _processXPathSegment(
                axisStep.nodeTest,
                candidates,
                positionWithinAxis: true,
              ),
            );
          }
          continue;
        }

        final candidates = searchDescendants
            ? <dom.Element>[element, ..._getAllDescendants(element)]
            : element.children.toList();
        nextElements.addAll(_processXPathSegment(segment, candidates));
      }

      currentElements = _sortXPathDocumentOrder(nextElements);
      searchDescendants = false; // 重置
    }

    return currentElements;
  }

  static List<String> _parseXPathSegments(String xpath) {
    if (xpath.isEmpty) return [];

    // 处理开头的 // 或 /
    if (xpath.startsWith('//')) {
      xpath = xpath.substring(2);
    } else if (xpath.startsWith('/')) {
      xpath = xpath.substring(1);
    }

    if (xpath.isEmpty) return [];

    // 分割路径，保持[]内的内容完整
    final segments = <String>[];
    final buffer = StringBuffer();
    int bracketCount = 0;

    for (int i = 0; i < xpath.length; i++) {
      final char = xpath[i];

      if (char == '[') {
        bracketCount++;
        buffer.write(char);
      } else if (char == ']') {
        bracketCount--;
        buffer.write(char);
      } else if (char == '/' && bracketCount == 0) {
        if (buffer.isNotEmpty) {
          segments.add(buffer.toString());
          buffer.clear();
        }
        // 检查是否是 //
        if (i + 1 < xpath.length && xpath[i + 1] == '/') {
          segments.add('//');
          i++; // 跳过下一个 /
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

  static ({String axis, String nodeTest})? _parseXPathAxisStep(String segment) {
    final separator = segment.indexOf('::');
    if (separator <= 0) return null;
    final axis = segment.substring(0, separator).trim().toLowerCase();
    const supportedAxes = {
      'ancestor',
      'ancestor-or-self',
      'child',
      'descendant',
      'descendant-or-self',
      'following',
      'following-sibling',
      'following-sibling-one',
      'parent',
      'preceding',
      'preceding-sibling',
      'preceding-sibling-one',
      'self',
    };
    if (!supportedAxes.contains(axis)) return null;
    final nodeTest = segment.substring(separator + 2).trim();
    if (nodeTest.isEmpty) return null;
    return (axis: axis, nodeTest: nodeTest);
  }

  static List<dom.Element> _xpathAxisCandidates(
    String axis,
    dom.Element context,
  ) {
    final parent = context.parent;
    final siblings = parent is dom.Element ? parent.children : <dom.Element>[];
    final siblingIndex = siblings.indexOf(context);
    switch (axis) {
      case 'self':
        return [context];
      case 'parent':
        return parent is dom.Element ? [parent] : [];
      case 'child':
        return context.children.toList();
      case 'descendant':
        return _getAllDescendants(context);
      case 'descendant-or-self':
        return [context, ..._getAllDescendants(context)];
      case 'ancestor':
        return _xpathAncestorElements(context);
      case 'ancestor-or-self':
        return [context, ..._xpathAncestorElements(context)];
      case 'following-sibling':
        if (siblingIndex < 0) return [];
        return siblings.skip(siblingIndex + 1).toList();
      case 'preceding-sibling':
        if (siblingIndex < 0) return [];
        return siblings.take(siblingIndex).toList().reversed.toList();
      case 'following-sibling-one':
        if (siblingIndex < 0 || siblingIndex + 1 >= siblings.length) return [];
        return [siblings[siblingIndex + 1]];
      case 'preceding-sibling-one':
        if (siblingIndex <= 0) return [];
        return [siblings[siblingIndex - 1]];
      case 'following':
        final documentOrder = _xpathDocumentOrder(context);
        final index = documentOrder.indexOf(context);
        if (index < 0) return [];
        return documentOrder
            .skip(index + 1)
            .where((element) => !_xpathIsDescendantOf(element, context))
            .toList();
      case 'preceding':
        final documentOrder = _xpathDocumentOrder(context);
        final index = documentOrder.indexOf(context);
        if (index < 0) return [];
        final ancestors = _xpathAncestorElements(context).toSet();
        return documentOrder
            .take(index)
            .where((element) => !ancestors.contains(element))
            .toList()
            .reversed
            .toList();
      default:
        return [];
    }
  }

  static List<dom.Element> _xpathAncestorElements(dom.Element element) {
    final ancestors = <dom.Element>[];
    dom.Node? parent = element.parent;
    while (parent is dom.Element) {
      ancestors.add(parent);
      parent = parent.parent;
    }
    return ancestors;
  }

  static bool _xpathIsDescendantOf(dom.Element element, dom.Element ancestor) {
    dom.Node? parent = element.parent;
    while (parent is dom.Element) {
      if (identical(parent, ancestor)) return true;
      parent = parent.parent;
    }
    return false;
  }

  static List<dom.Element> _xpathDocumentOrder(dom.Element element) {
    var root = element;
    while (root.parent is dom.Element) {
      root = root.parent!;
    }
    return [root, ..._getAllDescendants(root)];
  }

  static List<dom.Element> _sortXPathDocumentOrder(List<dom.Element> elements) {
    final results = elements.toSet().toList();
    if (results.length < 2) return results;
    final documentOrder = _xpathDocumentOrder(results.first);
    final position = <dom.Element, int>{
      for (var index = 0; index < documentOrder.length; index++)
        documentOrder[index]: index,
    };
    results.sort((left, right) => position[left]!.compareTo(position[right]!));
    return results;
  }

  static List<String> _evaluateTextAxisValues(
    ({String contextPath, String axis, int? position}) textAxis,
    List<dom.Element> contexts,
    dom.Element scopeRoot,
  ) {
    final selected = <dom.Text>{};
    for (final context in contexts) {
      final candidates = _xpathTextAxisCandidates(textAxis.axis, context);
      final position = textAxis.position;
      if (position == null) {
        selected.addAll(candidates);
      } else if (position > 0 && position <= candidates.length) {
        selected.add(candidates[position - 1]);
      }
    }

    final documentNodes = _xpathDocumentNodes(scopeRoot);
    final order = <dom.Node, int>{
      for (var index = 0; index < documentNodes.length; index++)
        documentNodes[index]: index,
    };
    final results = selected.toList()
      ..sort((left, right) => order[left]!.compareTo(order[right]!));
    return results.map((node) => node.text).toList();
  }

  static List<dom.Text> _xpathTextAxisCandidates(
    String axis,
    dom.Element context,
  ) {
    switch (axis) {
      case 'child':
        return context.nodes.whereType<dom.Text>().toList();
      case 'descendant':
      case 'descendant-or-self':
        final texts = <dom.Text>[];
        void visit(dom.Element element) {
          for (final node in element.nodes) {
            if (node is dom.Text) {
              texts.add(node);
            } else if (node is dom.Element) {
              visit(node);
            }
          }
        }

        visit(context);
        return texts;
      case 'following-sibling':
      case 'preceding-sibling':
        final parent = context.parent;
        if (parent is! dom.Element) return [];
        final siblings = parent.nodes;
        final index = siblings.indexOf(context);
        if (index < 0) return [];
        final nodes = axis == 'following-sibling'
            ? siblings.skip(index + 1).toList()
            : siblings.take(index).toList().reversed.toList();
        return nodes.whereType<dom.Text>().toList();
      case 'following':
        final nodes = _xpathDocumentNodes(context);
        final index = nodes.indexOf(context);
        if (index < 0) return [];
        var start = index + 1;
        while (start < nodes.length &&
            _xpathNodeIsDescendantOf(nodes[start], context)) {
          start++;
        }
        return nodes.skip(start).whereType<dom.Text>().toList();
      case 'preceding':
        final nodes = _xpathDocumentNodes(context);
        final index = nodes.indexOf(context);
        if (index < 0) return [];
        return nodes
            .take(index)
            .whereType<dom.Text>()
            .toList()
            .reversed
            .toList();
      default:
        return [];
    }
  }

  static List<dom.Node> _xpathDocumentNodes(dom.Element element) {
    final root = _xpathDocumentOrder(element).first;
    final nodes = <dom.Node>[];
    void visit(dom.Node node) {
      nodes.add(node);
      if (node is dom.Element) {
        for (final child in node.nodes) {
          visit(child);
        }
      }
    }

    visit(root);
    return nodes;
  }

  static bool _xpathNodeIsDescendantOf(dom.Node node, dom.Element ancestor) {
    dom.Node? parent = node.parent;
    while (parent != null) {
      if (identical(parent, ancestor)) return true;
      parent = parent.parent;
    }
    return false;
  }

  static List<dom.Element> _processXPathSegment(
    String segment,
    List<dom.Element> elementsToFilter, {
    bool positionWithinAxis = false,
  }) {
    if (elementsToFilter.isEmpty) return [];

    // 解析标签名和所有条件
    // 支持多条件：tagname[cond1][cond2]
    final allConditions = <String>[];
    String tagName = segment;

    // 提取所有 [...] 条件
    final conditionMatches = RegExp(r'\[([^\]]+)\]').allMatches(segment);
    for (final match in conditionMatches) {
      allConditions.add(match.group(1)!);
    }

    // 提取标签名（第一个 [ 之前的部分）
    final bracketIndex = segment.indexOf('[');
    if (bracketIndex != -1) {
      tagName = segment.substring(0, bracketIndex);
    }

    // 第一步：按标签名筛选
    List<dom.Element> results = elementsToFilter.where((element) {
      return tagName.isEmpty || tagName == '*' || element.localName == tagName;
    }).toList();

    // 第二步：依次应用每个条件
    for (final condition in allConditions) {
      results = _applyCondition(
        condition,
        results,
        positionWithinAxis: positionWithinAxis,
      );
    }

    return results;
  }

  static List<String> _splitTopLevelAnd(String expression) =>
      _splitTopLevelXPathOperator(expression, 'and');

  static List<String> _splitTopLevelOr(String expression) =>
      _splitTopLevelXPathOperator(expression, 'or');

  static List<String> _splitTopLevelXPathOperator(
    String expression,
    String operator,
  ) {
    final parts = <String>[];
    final lower = expression.toLowerCase();
    var start = 0;
    var parenthesisDepth = 0;
    int? quote;

    for (var index = 0; index < expression.length; index++) {
      final codeUnit = expression.codeUnitAt(index);
      if (quote != null) {
        if (codeUnit == 92 && index + 1 < expression.length) {
          index++;
        } else if (codeUnit == quote) {
          quote = null;
        }
        continue;
      }
      if (codeUnit == 39 || codeUnit == 34) {
        quote = codeUnit;
        continue;
      }
      if (codeUnit == 40) {
        parenthesisDepth++;
        continue;
      }
      if (codeUnit == 41) {
        if (parenthesisDepth > 0) parenthesisDepth--;
        continue;
      }
      if (parenthesisDepth > 0 || !lower.startsWith(operator, index)) continue;

      final before = index == 0 ? null : expression.codeUnitAt(index - 1);
      final afterIndex = index + operator.length;
      final after = afterIndex >= expression.length
          ? null
          : expression.codeUnitAt(afterIndex);
      if (_isXPathNameCodeUnit(before) || _isXPathNameCodeUnit(after)) {
        continue;
      }

      parts.add(expression.substring(start, index).trim());
      index += operator.length - 1;
      start = index + 1;
    }

    if (parts.isEmpty) return [expression.trim()];
    parts.add(expression.substring(start).trim());
    return parts;
  }

  static bool _isXPathNameCodeUnit(int? codeUnit) {
    if (codeUnit == null) return false;
    return (codeUnit >= 48 && codeUnit <= 57) ||
        (codeUnit >= 65 && codeUnit <= 90) ||
        (codeUnit >= 97 && codeUnit <= 122) ||
        codeUnit == 45 ||
        codeUnit == 95;
  }

  static List<dom.Element> _filterByPredicateExpression(
    String expression,
    List<dom.Element> elements, {
    bool positionWithinAxis = false,
  }) {
    final totalsByParent = <dom.Node?, int>{};
    if (!positionWithinAxis) {
      for (final element in elements) {
        final parent = element.parent;
        totalsByParent[parent] = (totalsByParent[parent] ?? 0) + 1;
      }
    }

    final positionsByParent = <dom.Node?, int>{};
    final results = <dom.Element>[];
    for (var index = 0; index < elements.length; index++) {
      final element = elements[index];
      final parent = element.parent;
      final position = positionWithinAxis
          ? index + 1
          : (positionsByParent[parent] ?? 0) + 1;
      if (!positionWithinAxis) positionsByParent[parent] = position;
      final last = positionWithinAxis
          ? elements.length
          : totalsByParent[parent];
      if (_evaluateSingleCondition(
            expression,
            element,
            position: position,
            last: last,
          ) ==
          true) {
        results.add(element);
      }
    }
    return results;
  }

  /// 应用单个条件到元素列表
  static List<dom.Element> _applyCondition(
    String condition,
    List<dom.Element> elements, {
    bool positionWithinAxis = false,
  }) {
    if (elements.isEmpty) return [];

    final conjunctions = _splitTopLevelAnd(condition);
    final disjunctions = _splitTopLevelOr(condition);
    if (conjunctions.length > 1 || disjunctions.length > 1) {
      return _filterByPredicateExpression(
        condition,
        elements,
        positionWithinAxis: positionWithinAxis,
      );
    }

    // 1. 位置索引：[1], [2], ...（1-based）
    final indexMatch = RegExp(r'^(\d+)$').firstMatch(condition);
    if (indexMatch != null) {
      final expectedPosition = int.parse(indexMatch.group(1)!);
      if (expectedPosition <= 0) return [];
      if (positionWithinAxis) {
        return expectedPosition <= elements.length
            ? [elements[expectedPosition - 1]]
            : [];
      }

      // 对齐 XPath 语义：位置谓词作用于“同一父节点下”的候选集合
      final positionByParent = <dom.Node?, int>{};
      final results = <dom.Element>[];
      for (final element in elements) {
        final parent = element.parent;
        final position = (positionByParent[parent] ?? 0) + 1;
        positionByParent[parent] = position;
        if (position == expectedPosition) {
          results.add(element);
        }
      }
      return results;
    }

    if (condition == 'first()') {
      if (positionWithinAxis) return [elements.first];
      final seenParents = <dom.Node?>{};
      return elements
          .where((element) => seenParents.add(element.parent))
          .toList();
    }

    // 2. last() 函数
    if (condition == 'last()') {
      if (elements.isEmpty) return [];
      if (positionWithinAxis) return [elements.last];
      final totalByParent = <dom.Node?, int>{};
      for (final element in elements) {
        final parent = element.parent;
        totalByParent[parent] = (totalByParent[parent] ?? 0) + 1;
      }

      final seenByParent = <dom.Node?, int>{};
      final results = <dom.Element>[];
      for (final element in elements) {
        final parent = element.parent;
        final position = (seenByParent[parent] ?? 0) + 1;
        seenByParent[parent] = position;
        if (position == totalByParent[parent]) {
          results.add(element);
        }
      }
      return results;
    }

    // 3. last()-N
    final lastMinusMatch = RegExp(
      r'^last\(\)\s*-\s*(\d+)$',
    ).firstMatch(condition);
    if (lastMinusMatch != null) {
      final offset = int.parse(lastMinusMatch.group(1)!);
      if (positionWithinAxis) {
        final index = elements.length - 1 - offset;
        return index >= 0 ? [elements[index]] : [];
      }
      final totalByParent = <dom.Node?, int>{};
      for (final element in elements) {
        final parent = element.parent;
        totalByParent[parent] = (totalByParent[parent] ?? 0) + 1;
      }

      final seenByParent = <dom.Node?, int>{};
      final results = <dom.Element>[];
      for (final element in elements) {
        final parent = element.parent;
        final position = (seenByParent[parent] ?? 0) + 1;
        seenByParent[parent] = position;
        final expectedPosition = (totalByParent[parent] ?? 0) - offset;
        if (expectedPosition > 0 && position == expectedPosition) {
          results.add(element);
        }
      }
      return results;
    }

    // 4. position() 比较：[position()>1], [position()<5], [position()>=2]
    final positionMatch = RegExp(
      r'^position\(\)\s*(>=|<=|!=|>|<|=)\s*(\d+)$',
    ).firstMatch(condition);
    if (positionMatch != null) {
      final op = positionMatch.group(1)!;
      final value = int.parse(positionMatch.group(2)!);
      final results = <dom.Element>[];
      final positionByParent = <dom.Node?, int>{};
      for (int i = 0; i < elements.length; i++) {
        final parent = elements[i].parent;
        final pos = positionWithinAxis
            ? i + 1
            : (positionByParent[parent] ?? 0) + 1;
        if (!positionWithinAxis) positionByParent[parent] = pos;
        bool matches = false;
        switch (op) {
          case '>':
            matches = pos > value;
            break;
          case '<':
            matches = pos < value;
            break;
          case '>=':
            matches = pos >= value;
            break;
          case '<=':
            matches = pos <= value;
            break;
          case '!=':
            matches = pos != value;
            break;
          case '=':
            matches = pos == value;
            break;
        }
        if (matches) {
          results.add(elements[i]);
        }
      }
      return results;
    }

    if (RegExp(r'^not\((.+)\)$').hasMatch(condition)) {
      return _filterByPredicateExpression(
        condition,
        elements,
        positionWithinAxis: positionWithinAxis,
      );
    }
    // 6. contains() 函数
    // [contains(text(),'value')] 或 [contains(@attr,'value')]
    final containsMatch = RegExp(
      r'''^contains\(\s*(@?[\w.:-]+|\s*text\(\)\s*)\s*,\s*["'](.+)["']\s*\)$''',
    ).firstMatch(condition);
    if (containsMatch != null) {
      final target = containsMatch.group(1)!.trim();
      final searchValue = containsMatch.group(2)!;

      return elements.where((element) {
        if (target == 'text()') {
          final directText = _firstDirectTextNodeValue(element);
          return directText != null && directText.contains(searchValue);
        } else if (target.startsWith('@')) {
          final attrName = target.substring(1);
          final attrValue = element.attributes[attrName] ?? '';
          return attrValue.contains(searchValue);
        }
        return false;
      }).toList();
    }

    // 7. starts-with() 函数
    final startsWithMatch = RegExp(
      r'''^starts-with\(\s*(@[\w.:-]+)\s*,\s*["'](.+)["']\s*\)$''',
    ).firstMatch(condition);
    if (startsWithMatch != null) {
      final attrName = startsWithMatch.group(1)!.substring(1);
      final prefix = startsWithMatch.group(2)!;

      return elements.where((element) {
        final attrValue = element.attributes[attrName] ?? '';
        return attrValue.startsWith(prefix);
      }).toList();
    }

    // 8. ends-with() 函数（XPath 2.0，但常用）
    final endsWithMatch = RegExp(
      r'''^ends-with\(\s*(@[\w.:-]+)\s*,\s*["'](.+)["']\s*\)$''',
    ).firstMatch(condition);
    if (endsWithMatch != null) {
      final attrName = endsWithMatch.group(1)!.substring(1);
      final suffix = endsWithMatch.group(2)!;

      return elements.where((element) {
        final attrValue = element.attributes[attrName] ?? '';
        return attrValue.endsWith(suffix);
      }).toList();
    }

    // 9. 属性条件：[@attr], [@attr='value'], [@attr!='value']
    final attrMatch = RegExp(
      r'''^@([\w.:-]+)(?:\s*(!=|=)\s*(.+))?$''',
    ).firstMatch(condition);
    if (attrMatch != null) {
      final attrName = attrMatch.group(1)!;
      final operator = attrMatch.group(2);
      final attrValue = attrMatch.group(3);

      return elements.where((element) {
        if (attrValue == null) {
          return element.attributes.containsKey(attrName);
        }
        final actualValue = element.attributes[attrName];
        if (actualValue == null) return false;
        final expectedValue = attrValue.replaceAll(_attrValueQuoteRegex, '');
        return operator == '!='
            ? actualValue != expectedValue
            : actualValue == expectedValue;
      }).toList();
    }

    // 10. 文本条件使用直属 text nodes，与 `/text()` 和组合谓词一致。
    final textMatch = RegExp(
      r'''^text\(\)\s*(!=|=)\s*["'](.+)["']$''',
    ).firstMatch(condition);
    if (textMatch != null) {
      final operator = textMatch.group(1)!;
      final expectedText = textMatch.group(2)!;
      return elements.where((element) {
        final directTexts = _extractDirectTextNodes([element]);
        return directTexts.any(
          (text) =>
              operator == '!=' ? text != expectedText : text == expectedText,
        );
      }).toList();
    }

    // 未识别的条件安全返回无匹配，避免错误规则扩张为全集。
    return [];
  }

  /// 评估单个条件（用于复合谓词与 not()）
  static bool? _evaluateSingleCondition(
    String condition,
    dom.Element element, {
    int? position,
    int? last,
  }) {
    final normalized = condition.trim();
    final disjunctions = _splitTopLevelOr(normalized);
    if (disjunctions.length > 1) {
      var hasUnknown = false;
      for (final disjunction in disjunctions) {
        final result = _evaluateSingleCondition(
          disjunction,
          element,
          position: position,
          last: last,
        );
        if (result == true) return true;
        if (result == null) hasUnknown = true;
      }
      return hasUnknown ? null : false;
    }

    final conjunctions = _splitTopLevelAnd(normalized);
    if (conjunctions.length > 1) {
      var hasUnknown = false;
      for (final conjunct in conjunctions) {
        final result = _evaluateSingleCondition(
          conjunct,
          element,
          position: position,
          last: last,
        );
        if (result == false) return false;
        if (result == null) hasUnknown = true;
      }
      return hasUnknown ? null : true;
    }

    final indexMatch = RegExp(r'^(\d+)$').firstMatch(normalized);
    if (indexMatch != null) {
      final expected = int.parse(indexMatch.group(1)!);
      return position == null ? null : position == expected;
    }
    if (normalized == 'first()') {
      return position == null ? null : position == 1;
    }
    if (normalized == 'last()') {
      return position == null || last == null ? null : position == last;
    }
    final lastMinusMatch = RegExp(
      r'^last\(\)\s*-\s*(\d+)$',
    ).firstMatch(normalized);
    if (lastMinusMatch != null) {
      if (position == null || last == null) return null;
      final offset = int.parse(lastMinusMatch.group(1)!);
      return position == last - offset;
    }
    final positionMatch = RegExp(
      r'^position\(\)\s*(>=|<=|!=|>|<|=)\s*(\d+)$',
    ).firstMatch(normalized);
    if (positionMatch != null) {
      if (position == null) return null;
      final expected = int.parse(positionMatch.group(2)!);
      switch (positionMatch.group(1)) {
        case '>':
          return position > expected;
        case '<':
          return position < expected;
        case '>=':
          return position >= expected;
        case '<=':
          return position <= expected;
        case '!=':
          return position != expected;
        case '=':
          return position == expected;
      }
    }

    final notMatch = RegExp(r'^not\((.+)\)$').firstMatch(normalized);
    if (notMatch != null) {
      final result = _evaluateSingleCondition(
        notMatch.group(1)!,
        element,
        position: position,
        last: last,
      );
      return result == null ? null : !result;
    }

    final attrExistsMatch = RegExp(r'^@([\w.:-]+)$').firstMatch(normalized);
    if (attrExistsMatch != null) {
      return element.attributes.containsKey(attrExistsMatch.group(1)!);
    }

    final attrValueMatch = RegExp(
      r'''^@([\w.:-]+)\s*(!=|=)\s*(.+)$''',
    ).firstMatch(normalized);
    if (attrValueMatch != null) {
      final attrName = attrValueMatch.group(1)!;
      final operator = attrValueMatch.group(2)!;
      final expected = attrValueMatch
          .group(3)!
          .replaceAll(_attrValueQuoteRegex, '');
      final actual = element.attributes[attrName];
      if (actual == null) return false;
      return operator == '!=' ? actual != expected : actual == expected;
    }

    final containsMatch = RegExp(
      r'''^contains\(\s*(@?[\w.:-]+|\s*text\(\)\s*)\s*,\s*["'](.+)["']\s*\)$''',
    ).firstMatch(normalized);
    if (containsMatch != null) {
      final target = containsMatch.group(1)!.trim();
      final value = containsMatch.group(2)!;
      if (target == 'text()') {
        final directText = _firstDirectTextNodeValue(element);
        return directText != null && directText.contains(value);
      }
      if (target.startsWith('@')) {
        return (element.attributes[target.substring(1)] ?? '').contains(value);
      }
      return null;
    }

    final startsWithMatch = RegExp(
      r'''^starts-with\(\s*(@[\w.:-]+)\s*,\s*["'](.+)["']\s*\)$''',
    ).firstMatch(normalized);
    if (startsWithMatch != null) {
      final attrName = startsWithMatch.group(1)!.substring(1);
      return (element.attributes[attrName] ?? '').startsWith(
        startsWithMatch.group(2)!,
      );
    }

    final endsWithMatch = RegExp(
      r'''^ends-with\(\s*(@[\w.:-]+)\s*,\s*["'](.+)["']\s*\)$''',
    ).firstMatch(normalized);
    if (endsWithMatch != null) {
      final attrName = endsWithMatch.group(1)!.substring(1);
      return (element.attributes[attrName] ?? '').endsWith(
        endsWithMatch.group(2)!,
      );
    }

    final textMatch = RegExp(
      r'''^text\(\)\s*(!=|=)\s*["'](.+)["']$''',
    ).firstMatch(normalized);
    if (textMatch != null) {
      final operator = textMatch.group(1)!;
      final expected = textMatch.group(2)!;
      final directTexts = _extractDirectTextNodes([element]);
      return directTexts.any(
        (text) => operator == '!=' ? text != expected : text == expected,
      );
    }

    return null;
  }

  static List<dom.Element> _getAllDescendants(dom.Element element) {
    final descendants = <dom.Element>[];

    void traverse(dom.Element current) {
      for (final child in current.children) {
        descendants.add(child);
        traverse(child);
      }
    }

    traverse(element);
    return descendants;
  }

  static String _resolveUrl(String url, String? baseUrl) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    if (baseUrl == null) return url;

    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(url);
      return resolved.toString();
    } catch (e) {
      return url;
    }
  }
}

/// 增强的正则表达式解析器
class EnhancedRegexParser {
  /// 执行正则表达式规则
  static dynamic executeRegex(String rule, String content) {
    try {
      // 解析正则表达式规则
      final regexInfo = _parseRegexRule(rule);
      if (regexInfo == null) return null;

      final regex = RegExp(
        regexInfo.pattern,
        multiLine: regexInfo.flags.contains('m'),
        caseSensitive: !regexInfo.flags.contains('i'),
        dotAll: regexInfo.flags.contains('s'),
      );

      final matches = regex.allMatches(content);
      if (matches.isEmpty) return [];

      final results = <String>[];

      for (final match in matches) {
        if (regexInfo.groupIndex != null) {
          // 提取指定组
          final group = match.group(regexInfo.groupIndex!);
          if (group != null) results.add(group);
        } else if (match.groupCount > 0) {
          // 提取第一个捕获组
          final group = match.group(1);
          if (group != null) results.add(group);
        } else {
          // 提取整个匹配
          final group = match.group(0);
          if (group != null) results.add(group);
        }
      }

      return results.length == 1 ? results.first : results;
    } catch (e) {
      AppLogger.instance.debug('[REGEX ERROR] $e');
      return null;
    }
  }

  static List<String>? executeLegacyRegexElement(String rule, String content) {
    final result = _executeLegacyRegexStages(rule, content, allMatches: false);
    return result is List<String> ? result : null;
  }

  static List<List<String>> executeLegacyRegexElements(
    String rule,
    String content,
  ) {
    final result = _executeLegacyRegexStages(rule, content, allMatches: true);
    return result is List<List<String>> ? result : [];
  }

  static dynamic _executeLegacyRegexStages(
    String rule,
    String content, {
    required bool allMatches,
  }) {
    final hasStages = rule.contains('&&');
    final sourcePatterns = hasStages ? rule.split('&&') : [rule];
    final patterns = sourcePatterns
        .map((pattern) => hasStages ? pattern.trim() : pattern)
        .where((pattern) => pattern.isNotEmpty)
        .toList();
    if (patterns.isEmpty) return allMatches ? <List<String>>[] : null;

    var stageContent = content;
    for (var index = 0; index < patterns.length; index++) {
      late final RegExp regex;
      try {
        regex = RegExp(patterns[index]);
      } catch (_) {
        return allMatches ? <List<String>>[] : null;
      }
      final matches = regex.allMatches(stageContent).toList();
      if (matches.isEmpty) return allMatches ? <List<String>>[] : null;

      if (index < patterns.length - 1) {
        stageContent = matches.map((match) => match.group(0) ?? '').join();
        continue;
      }

      List<String> groups(RegExpMatch match) => [
        for (var group = 0; group <= match.groupCount; group++)
          match.group(group) ?? '',
      ];
      return allMatches ? matches.map(groups).toList() : groups(matches.first);
    }
    return allMatches ? <List<String>>[] : null;
  }

  static RegexInfo? _parseRegexRule(String rule) {
    // 处理 regex:pattern 格式
    if (rule.startsWith('regex:')) {
      return RegexInfo(pattern: rule.substring(6), flags: '');
    }

    // 处理 /pattern/flags 格式
    final match = RegExp(r'^/(.+)/([gimsu]*)$').firstMatch(rule);
    if (match != null) {
      return RegexInfo(pattern: match.group(1)!, flags: match.group(2) ?? '');
    }

    // 处理 pattern##group 格式（指定捕获组）
    final groupMatch = RegExp(r'^(.+)##(\d+)$').firstMatch(rule);
    if (groupMatch != null) {
      return RegexInfo(
        pattern: groupMatch.group(1)!,
        flags: '',
        groupIndex: int.parse(groupMatch.group(2)!),
      );
    }

    // 直接作为正则表达式模式
    return RegexInfo(pattern: rule, flags: '');
  }
}

/// 正则表达式信息
class RegexInfo {
  final String pattern;
  final String flags;
  final int? groupIndex;

  RegexInfo({required this.pattern, required this.flags, this.groupIndex});
}

/// JSONPath 增强解析器
class EnhancedJsonPathParser {
  /// 清理HTML包裹的JSON内容
  static String _cleanHtmlWrappedJson(String content) {
    final trimmed = content.trim();

    // 如果不是HTML内容，直接返回
    if (!trimmed.startsWith('<')) {
      return content;
    }

    // 处理<pre>标签包裹的JSON（浏览器渲染API响应时常见）
    final preMatch = RegExp(
      r'<pre[^>]*>(.*?)</pre>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);

    if (preMatch != null) {
      final preContent = preMatch.group(1)?.trim() ?? '';
      // 递归处理，因为<pre>内部可能还有其他标签
      if (preContent.isNotEmpty) {
        return _cleanHtmlWrappedJson(preContent);
      }
    }

    // 尝试提取body标签内的内容
    final bodyMatch = RegExp(
      r'<body[^>]*>(.*?)</body>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);

    if (bodyMatch != null) {
      final bodyContent = bodyMatch.group(1)?.trim() ?? '';
      // 递归处理body内容，可能包含<pre>标签
      if (bodyContent.isNotEmpty) {
        return _cleanHtmlWrappedJson(bodyContent);
      }
    }

    // 对于任何以<开头的HTML内容，都尝试提取JSON对象或数组
    // 尝试找到JSON对象 {...}
    final objectStart = trimmed.indexOf('{');
    final objectEnd = trimmed.lastIndexOf('}');

    if (objectStart != -1 && objectEnd != -1 && objectEnd > objectStart) {
      return trimmed.substring(objectStart, objectEnd + 1);
    }

    // 尝试找到JSON数组 [...]
    final arrayStart = trimmed.indexOf('[');
    final arrayEnd = trimmed.lastIndexOf(']');

    if (arrayStart != -1 && arrayEnd != -1 && arrayEnd > arrayStart) {
      return trimmed.substring(arrayStart, arrayEnd + 1);
    }

    return content;
  }

  /// 执行JSONPath查询
  static dynamic executeJsonPath(String rule, String content) {
    final trimmedRule = rule.trim();
    final trimmedContent = content.trim();

    if (trimmedRule.isEmpty || trimmedContent.isEmpty) {
      return null;
    }

    try {
      // 处理排序前缀 - 或 +
      bool reverse = false;
      String actualRule = trimmedRule;
      if (actualRule.startsWith('-')) {
        reverse = true;
        actualRule = actualRule.substring(1);
      } else if (actualRule.startsWith('+')) {
        actualRule = actualRule.substring(1);
      }

      // 转换阅读3.0 JSONPath 语法为标准语法：
      // $.data.[*] → $.data[*]
      String normalizedPath = actualRule.replaceAll('.[', '[').trim();

      // 关键修复：自动添加 $ 前缀（json_path 需要标准 JSONPath）
      if (!normalizedPath.startsWith(r'$')) {
        if (normalizedPath.startsWith('..') ||
            normalizedPath.startsWith('.') ||
            normalizedPath.startsWith('[')) {
          normalizedPath = '\$$normalizedPath';
        } else {
          normalizedPath = '\$.$normalizedPath';
        }
      }
      normalizedPath = _normalizeBareBooleanJsonPathFilters(normalizedPath);

      // 清理可能的 HTML 包裹（<pre>/<body> 等）
      final cleanedContent = _cleanHtmlWrappedJson(trimmedContent);

      // 解析 JSON（宽松模式，兼容单引号/无引号键名等）
      final json = LenientJsonDecoder.decode(cleanedContent);
      if (json == null) {
        return null;
      }

      final path = JsonPath(normalizedPath);
      final matches = path.read(json);

      if (matches.isEmpty) {
        return null;
      }

      final values = matches.map((m) => m.value).toList();
      final forceListResult = _shouldKeepListResult(normalizedPath);
      dynamic result;
      if (values.length == 1 && !forceListResult) {
        result = values.first;
      } else {
        result = values;
      }

      // 倒序：仅对列表结果生效
      if (reverse && result is List) {
        result = result.reversed.toList();
      }

      return result;
    } catch (e) {
      AppLogger.instance.debug('[JSONPATH ERROR] $e');
      return null;
    }
  }

  static final RegExp _jsonPathPropertyPath = RegExp(
    r'@(?:\.[A-Za-z_][A-Za-z0-9_-]*)+',
  );

  static String _normalizeBareBooleanJsonPathFilters(String path) {
    final output = StringBuffer();
    String? quote;
    var escaped = false;

    for (var index = 0; index < path.length; index++) {
      final char = path[index];
      if (quote != null) {
        output.write(char);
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
        output.write(char);
        continue;
      }

      if (path.startsWith('[?(', index)) {
        final closeIndex = _findFilterClosingParenthesis(path, index + 2);
        if (closeIndex != null &&
            closeIndex + 1 < path.length &&
            path[closeIndex + 1] == ']') {
          final expression = path.substring(index + 3, closeIndex);
          output
            ..write('[?(')
            ..write(_normalizeBareBooleanFilterExpression(expression))
            ..write(')]');
          index = closeIndex + 1;
          continue;
        }
      }

      output.write(char);
    }
    return output.toString();
  }

  static int? _findFilterClosingParenthesis(String path, int openIndex) {
    var depth = 0;
    String? quote;
    var escaped = false;
    for (var index = openIndex; index < path.length; index++) {
      final char = path[index];
      if (quote != null) {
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
      } else if (char == '(') {
        depth++;
      } else if (char == ')') {
        depth--;
        if (depth == 0) return index;
      }
    }
    return null;
  }

  static String _normalizeBareBooleanFilterExpression(String expression) {
    final output = StringBuffer();
    String? quote;
    var escaped = false;

    for (var index = 0; index < expression.length;) {
      final char = expression[index];
      if (quote != null) {
        output.write(char);
        index++;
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
        output.write(char);
        index++;
        continue;
      }

      final match = _jsonPathPropertyPath.matchAsPrefix(expression, index);
      if (match != null) {
        var next = match.end;
        while (next < expression.length && expression[next].trim().isEmpty) {
          next++;
        }
        final isBooleanBoundary =
            next >= expression.length ||
            expression.startsWith('&&', next) ||
            expression.startsWith('||', next) ||
            expression[next] == ')' ||
            expression[next] == ']';
        var previous = index - 1;
        while (previous >= 0 && expression[previous].trim().isEmpty) {
          previous--;
        }
        final isNegated =
            previous >= 0 &&
            expression[previous] == '!' &&
            (previous == 0 || expression[previous - 1] != '=');
        output.write(match.group(0));
        if (isBooleanBoundary && !isNegated) {
          output.write(' == true');
        }
        index = match.end;
        continue;
      }

      output.write(char);
      index++;
    }
    return output.toString();
  }

  /// 判断 JSONPath 结果是否应强制保持为 List
  ///
  /// 兼容旧版实现：当表达式包含通配符/切片/递归下降等“多结果”语义时，
  /// 即使只匹配到 1 个值也保持 List 返回（例如 `$..x[*]`）。
  static bool _shouldKeepListResult(String jsonPath) {
    final path = jsonPath.trim();
    if (path.isEmpty) return false;

    // 递归下降：$..author
    if (path.contains('..')) return true;

    // 通配符：[*] / .*
    if (path.contains('[*]')) return true;
    if (RegExp(r'(^|[.\\[])\\*$').hasMatch(path)) return true;

    // 切片：[start:end]
    if (RegExp(r'\\[[^\\]]*:[^\\]]*\\]').hasMatch(path)) return true;

    // Union：[0,1] / ['a','b']
    if (RegExp(r'\\[[^\\]]*,[^\\]]*\\]').hasMatch(path)) return true;

    // 过滤器：[?(@.price < 10)]
    if (path.contains('[?')) return true;

    return false;
  }
}
