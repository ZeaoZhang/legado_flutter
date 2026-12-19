/// CSS/JSoup-style selector analyzer for Legado book sources
/// This is the Dart/Flutter equivalent of Android's AnalyzeByJSoup.kt
///
/// Supports:
/// - CSS selectors (.class, #id, tag)
/// - Attribute selectors ([attr], [attr=value])
/// - Pseudo-classes (:first-child, :nth-child, etc.)
/// - Attribute extraction (@attr, @text, @html, @ownText, etc.)
/// - Index-based element selection ([0], [1:3], [-1])
library;

import 'package:legado_ios/utils/logger.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as dom;

import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';

/// Analyze content using CSS/JSoup-like selectors
class AnalyzeByJSoup {
  late dom.Element _element;

  /// Constructor
  AnalyzeByJSoup(dynamic doc) {
    _element = _parse(doc);
  }

  /// Parse document into Element
  dom.Element _parse(dynamic doc) {
    if (doc is dom.Element) {
      return doc;
    }

    if (doc is dom.Document) {
      return doc.documentElement ?? doc.body ?? _createEmptyElement();
    }

    // Parse string content
    String htmlString = doc.toString();

    try {
      // Check if it's XML
      if (htmlString.trimLeft().startsWith('<?xml')) {
        return html_parser.parse(htmlString).documentElement ??
            _createEmptyElement();
      }

      // Handle special cases for table fragments
      dom.Document document;
      if (htmlString.contains('<tr>') || htmlString.contains('</tr>')) {
        // Wrap table rows in a table
        if (!htmlString.contains('<table>')) {
          document = html_parser.parse('<table>$htmlString</table>');
        } else {
          document = html_parser.parse(htmlString);
        }
      } else if (htmlString.contains('<td>') || htmlString.contains('</td>')) {
        // Wrap table cells in a row and table
        document = html_parser.parse('<table><tr>$htmlString</tr></table>');
      } else {
        // Parse as HTML
        document = html_parser.parse(htmlString);
      }

      return document.body ?? document.documentElement ?? _createEmptyElement();
    } catch (e) {
      AppLogger.instance.debug('[AnalyzeByJSoup] Parse error: $e');
      return _createEmptyElement();
    }
  }

  /// Create empty element as fallback
  dom.Element _createEmptyElement() {
    return dom.Element.tag('div');
  }

  /// Get string from rule
  Future<String?> getString(String ruleStr) async {
    if (ruleStr.isEmpty) {
      return null;
    }

    final list = await getStringList(ruleStr);
    if (list.isEmpty) {
      return null;
    }

    if (list.length == 1) {
      return list.first;
    }

    return list.join('\n');
  }

  /// Get first string from rule
  Future<String> getString0(String ruleStr) async {
    if (ruleStr.isEmpty) {
      return '';
    }

    // Parse rule to check for CSS prefix (case-insensitive)
    bool isCss = false;
    String actualRule = ruleStr;

    if (ruleStr.toLowerCase().startsWith('@css:')) {
      isCss = true;
      actualRule = ruleStr.substring(5).trim();
    }

    // Use AnalyzeRuleAnalyzer to split the rule
    final ruleAnalyzer = AnalyzeRuleAnalyzer(actualRule);
    final ruleStrS = ruleAnalyzer.splitRule(['&&', '||', '%%']);

    // Try each rule and return first non-empty result
    for (final ruleStrX in ruleStrS) {
      List<String>? temp;

      if (isCss) {
        // For CSS rules, split by @ to get selector and attribute
        final lastAt = ruleStrX.lastIndexOf('@');
        if (lastAt > 0) {
          final selector = ruleStrX.substring(0, lastAt);
          final attr = ruleStrX.substring(lastAt + 1);
          final elements = _element.querySelectorAll(selector);
          temp = _getResultLast(elements, attr);
        }
      } else {
        temp = await _getResultList(ruleStrX);
      }

      if (temp != null && temp.isNotEmpty) {
        return temp.first;
      }

      if (ruleAnalyzer.elementsType == '||') {
        break;
      }
    }

    return '';
  }

  /// Get string list from rule
  Future<List<String>> getStringList(String ruleStr) async {
    if (ruleStr.isEmpty) {
      return [];
    }

    // Parse rule to check for CSS prefix (case-insensitive)
    bool isCss = false;
    String actualRule = ruleStr;

    if (ruleStr.toLowerCase().startsWith('@css:')) {
      isCss = true;
      actualRule = ruleStr.substring(5).trim();
    }

    // Use AnalyzeRuleAnalyzer to split the rule
    final ruleAnalyzer = AnalyzeRuleAnalyzer(actualRule);
    final ruleStrS = ruleAnalyzer.splitRule(['&&', '||', '%%']);

    final results = <List<String>>[];

    for (final ruleStrX in ruleStrS) {
      List<String>? temp;

      if (isCss) {
        // For CSS rules, split by @ to get selector and attribute
        final lastAt = ruleStrX.lastIndexOf('@');
        if (lastAt > 0) {
          final selector = ruleStrX.substring(0, lastAt);
          final attr = ruleStrX.substring(lastAt + 1);
          final elements = _element.querySelectorAll(selector);
          temp = _getResultLast(elements, attr);
        }
      } else {
        temp = await _getResultList(ruleStrX);
      }

      if (temp != null && temp.isNotEmpty) {
        results.add(temp);
        if (ruleAnalyzer.elementsType == '||') {
          break;
        }
      }
    }

    // Combine results based on elements type
    final textList = <String>[];
    if (results.isNotEmpty) {
      if (ruleAnalyzer.elementsType == '%%') {
        // Interleave results
        final maxLength = results
            .map((r) => r.length)
            .reduce((a, b) => a > b ? a : b);
        for (int i = 0; i < maxLength; i++) {
          for (final temp in results) {
            if (i < temp.length) {
              textList.add(temp[i]);
            }
          }
        }
      } else if (ruleAnalyzer.elementsType == '&&') {
        // Join results from different rules with newline
        final combinedResults = <String>[];
        for (final temp in results) {
          combinedResults.addAll(temp);
        }
        if (combinedResults.isNotEmpty) {
          textList.add(combinedResults.join('\n'));
        }
      } else {
        // Concatenate results (for || or no operator)
        for (final temp in results) {
          textList.addAll(temp);
        }
      }
    }

    return textList;
  }

  /// Get elements from rule
  Future<List<dom.Element>> getElements(String ruleStr) async {
    if (ruleStr.isEmpty) {
      return [];
    }

    return _getElements(_element, ruleStr);
  }

  /// Internal: Get elements from rule
  Future<List<dom.Element>> _getElements(dom.Element? temp, String rule) async {
    if (temp == null || rule.isEmpty) {
      return [];
    }

    final elements = <dom.Element>[];

    // Check for CSS prefix (case-insensitive)
    bool isCss = false;
    String actualRule = rule;

    if (rule.toLowerCase().startsWith('@css:')) {
      isCss = true;
      actualRule = rule.substring(5).trim();
    }

    // Use AnalyzeRuleAnalyzer to split the rule
    final ruleAnalyzer = AnalyzeRuleAnalyzer(actualRule);
    final ruleStrS = ruleAnalyzer.splitRule(['&&', '||', '%%']);

    final elementsList = <List<dom.Element>>[];

    if (isCss) {
      // Pure CSS selector
      for (final ruleStr in ruleStrS) {
        final tempS = temp.querySelectorAll(ruleStr);
        elementsList.add(tempS);
        if (tempS.isNotEmpty && ruleAnalyzer.elementsType == '||') {
          break;
        }
      }
    } else {
      // Use custom element selection logic
      for (final ruleStr in ruleStrS) {
        final rsRule = AnalyzeRuleAnalyzer(ruleStr);
        rsRule.trim();

        final rs = rsRule.splitRule(['@']);

        List<dom.Element> el;
        if (rs.length > 1) {
          // Multiple @ separators - chain selection
          el = [temp];
          for (final rl in rs) {
            final es = <dom.Element>[];
            for (final et in el) {
              es.addAll(await _getElementsSingle(et, rl));
            }
            el = es;
          }
        } else {
          el = await _getElementsSingle(temp, ruleStr);
        }

        elementsList.add(el);
        if (el.isNotEmpty && ruleAnalyzer.elementsType == '||') {
          break;
        }
      }
    }

    // Combine elements based on type
    if (elementsList.isNotEmpty) {
      if (ruleAnalyzer.elementsType == '%%') {
        // Interleave elements
        final maxLength = elementsList
            .map((e) => e.length)
            .reduce((a, b) => a > b ? a : b);
        for (int i = 0; i < maxLength; i++) {
          for (final es in elementsList) {
            if (i < es.length) {
              elements.add(es[i]);
            }
          }
        }
      } else {
        // Concatenate elements
        for (final es in elementsList) {
          elements.addAll(es);
        }
      }
    }

    return elements;
  }

  /// Get result list from rule string
  Future<List<String>?> _getResultList(String ruleStr) async {
    if (ruleStr.isEmpty) {
      return null;
    }

    // Parse text replacement (##) operator
    String actualRule = ruleStr;
    List<String>? replacements;

    // Split by ## to find all replacement patterns
    final parts = ruleStr.split('##');
    if (parts.length > 1) {
      actualRule = parts[0];
      // Everything after the first ## is replacement patterns
      replacements = [];
      for (int i = 1; i < parts.length; i++) {
        final part = parts[i].trim();
        if (part.isNotEmpty) {
          // Each part might contain multiple patterns separated by |
          replacements.addAll(
            part.split('|').map((s) => s.trim()).where((s) => s.isNotEmpty),
          );
        }
      }
    }

    var elements = [_element];

    final rule = AnalyzeRuleAnalyzer(actualRule);
    rule.trim();

    final rules = rule.splitRule(['@']);
    final last = rules.length - 1;

    // Process all but last rule to get elements
    for (int i = 0; i < last; i++) {
      final es = <dom.Element>[];
      for (final elt in elements) {
        es.addAll(await _getElementsSingle(elt, rules[i]));
      }
      elements = es;
    }

    if (elements.isEmpty) {
      return null;
    }

    // Check if last rule is an element selector or attribute extractor
    final lastRule = rules[last];
    List<String> results;

    if (_isElementSelector(lastRule)) {
      // Last rule is element selector, extract those elements first
      final selectedElements = <dom.Element>[];
      for (final elt in elements) {
        selectedElements.addAll(await _getElementsSingle(elt, lastRule));
      }
      // Then extract text from selected elements
      results = selectedElements
          .map((e) => e.text.trim())
          .where((t) => t.isNotEmpty)
          .toList();
    } else {
      // Last rule is attribute extractor
      results = _getResultLast(elements, lastRule);
    }

    // Apply text replacements if specified
    if (replacements != null && replacements.isNotEmpty && results.isNotEmpty) {
      results = _applyTextReplacements(results, replacements);
    }

    return results;
  }

  /// Check if a rule is an element selector rather than an attribute extractor
  bool _isElementSelector(String rule) {
    // Attribute extractors: text, html, href, src, etc.
    // These are ONLY attribute extractors when they appear alone
    final attributeNames = [
      'text',
      'textNodes',
      'ownText',
      'html',
      'outerHtml',
      'innerHtml',
      'all',
      'href',
      'src',
      'title',
      'alt',
      'data-src',
      'data-original',
    ];

    // Check if rule is exactly an attribute name (case insensitive)
    for (final attr in attributeNames) {
      if (rule.toLowerCase() == attr.toLowerCase()) {
        return false; // This is an attribute extractor
      }
    }

    // Element selector patterns: tag.*, class.*, id.*, or contains index notation
    if (rule.startsWith('tag.') ||
        rule.startsWith('class.') ||
        rule.startsWith('id.') ||
        rule.startsWith('text.') ||
        rule.contains('[') ||
        rule.contains('!') ||
        RegExp(r'\.[0-9]').hasMatch(rule)) {
      return true;
    }

    // 常见 HTML 标签名（包括单字母标签）应被识别为元素选择器
    // [对齐 legado Android] Android 会尝试用 querySelectorAll 选择，如果是有效选择器则是元素选择器
    final commonTags = {
      // 单字母标签
      'a', 'b', 'i', 'p', 'q', 's', 'u',
      // 双字母标签
      'br', 'dd', 'dl', 'dt', 'em', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
      'hr', 'li', 'ol', 'td', 'th', 'tr', 'ul',
      // 常见标签
      'div', 'span', 'img', 'table', 'tbody', 'thead', 'tfoot',
      'form', 'input', 'button', 'select', 'option', 'textarea',
      'nav', 'header', 'footer', 'main', 'section', 'article', 'aside',
      'pre', 'code', 'blockquote', 'label', 'strong', 'small',
      'figure', 'figcaption', 'canvas', 'video', 'audio', 'iframe',
    };

    if (commonTags.contains(rule.toLowerCase())) {
      return true;
    }

    // 如果规则看起来像 CSS 选择器（包含 . # > + ~ 等），视为元素选择器
    if (RegExp(r'^[a-zA-Z]').hasMatch(rule) &&
        (rule.contains('.') ||
            rule.contains('#') ||
            rule.contains('>') ||
            rule.contains('+') ||
            rule.contains('~') ||
            rule.contains(' '))) {
      return true;
    }

    // If none of the above, treat as attribute name
    return false;
  }

  /// Apply text replacements to results
  List<String> _applyTextReplacements(
    List<String> results,
    List<String> replacements,
  ) {
    final cleaned = <String>[];

    for (var text in results) {
      var cleanedText = text;

      for (final pattern in replacements) {
        if (pattern.isEmpty) {
          continue;
        }

        try {
          // Try as regex pattern first
          if (pattern.contains('.*') ||
              pattern.contains(r'\d') ||
              pattern.contains(r'\w') ||
              pattern.contains('[') ||
              pattern.contains('(')) {
            final regex = RegExp(pattern);
            cleanedText = cleanedText.replaceAll(regex, '');
          } else {
            // Simple string replacement
            cleanedText = cleanedText.replaceAll(pattern, '');
          }
        } catch (e) {
          // If regex fails, fall back to simple string replacement
          cleanedText = cleanedText.replaceAll(pattern, '');
        }
      }

      // Clean up empty HTML tags after replacement
      // Remove tags like <p></p>, <div></div>, <span></span>, etc.
      cleanedText = cleanedText.replaceAllMapped(
        RegExp(r'<(\w+)[^>]*>\s*</\1>'),
        (match) => '',
      );

      cleanedText = cleanedText.trim();
      // Only add if non-empty after cleaning
      if (cleanedText.isNotEmpty) {
        cleaned.add(cleanedText);
      }
    }

    return cleaned;
  }

  /// Get single element list using a rule
  Future<List<dom.Element>> _getElementsSingle(
    dom.Element temp,
    String rule,
  ) async {
    // Parse index notation
    final indexInfo = _parseIndexes(rule);
    final beforeRule = indexInfo['beforeRule'] as String;
    final indexes =
        indexInfo['indexes'] as List<dynamic>; // 可以是 int 或 List<int>
    final exclude = indexInfo['exclude'] as bool;

    // Get all matching elements
    List<dom.Element> elements;

    if (beforeRule.isEmpty) {
      elements = temp.children.toList();
    } else if (beforeRule == 'children' || beforeRule.startsWith('children.')) {
      // children 或 children.N 语法：获取所有子元素
      // 索引将在后续 indexes 处理中应用
      elements = temp.children.toList();
    } else if (beforeRule.startsWith('class.')) {
      final className = beforeRule.substring(6);
      elements = temp.getElementsByClassName(className).toList();
    } else if (beforeRule.startsWith('tag.')) {
      // tag.xxx.yyy 复合条件：tag.标签名.类名1.类名2...
      final parts = beforeRule.substring(4).split('.');
      final tagName = parts[0];
      elements = temp.getElementsByTagName(tagName).toList();

      // 如果有额外的 class 条件，进行过滤
      if (parts.length > 1) {
        for (int i = 1; i < parts.length; i++) {
          final className = parts[i];
          if (className.isNotEmpty) {
            elements = elements
                .where((e) => e.classes.contains(className))
                .toList();
          }
        }
      }
    } else if (beforeRule.startsWith('id.')) {
      final id = beforeRule.substring(3);
      final element = temp.querySelector('#$id');
      elements = element != null ? [element] : [];
    } else if (beforeRule.startsWith('text.')) {
      final text = beforeRule.substring(5);
      elements = temp.querySelectorAll('*').where((e) {
        return e.text.contains(text);
      }).toList();
    } else {
      // 检查是否包含 html 包不支持的伪类选择器
      elements = _handlePseudoClassSelectors(temp, beforeRule);
    }

    // Apply index filtering
    if (indexes.isEmpty) {
      return elements;
    }

    final len = elements.length;
    if (len == 0) return elements;

    // 展开所有索引（包括范围）为实际索引集合
    final indexSet = <int>{};
    for (final idx in indexes) {
      if (idx is int) {
        // 单索引：处理负索引
        int normalized = idx;
        if (idx < 0) {
          normalized = len + idx;
        }
        if (normalized >= 0 && normalized < len) {
          indexSet.add(normalized);
        }
      } else if (idx is List<int> && idx.length == 3) {
        // 范围 [start, end, step]
        int start = idx[0];
        int end = idx[1];
        int step = idx[2];

        // 处理负索引
        if (start < 0) start = len + start;
        if (end < 0) end = len + end;

        // 边界钳位
        start = start.clamp(0, len - 1);
        // end 可以是 -1 表示开放范围
        if (idx[1] == -1) {
          end = len - 1; // 开放范围，取到末尾
        } else {
          end = end.clamp(0, len - 1);
        }

        // 生成索引序列
        if (end >= start) {
          // 正向范围
          for (int i = start; i <= end; i += step.abs()) {
            if (i >= 0 && i < len) indexSet.add(i);
          }
        } else {
          // 倒序范围（如 [-1:0]）
          for (int i = start; i >= end; i -= step.abs()) {
            if (i >= 0 && i < len) indexSet.add(i);
          }
        }
      }
    }

    if (exclude) {
      // Exclude specified indexes
      final result = <dom.Element>[];
      for (int i = 0; i < len; i++) {
        if (!indexSet.contains(i)) {
          result.add(elements[i]);
        }
      }
      return result;
    } else {
      // Include only specified indexes (保持原始顺序)
      final sortedIndexes = indexSet.toList()..sort();
      final result = <dom.Element>[];
      for (final index in sortedIndexes) {
        result.add(elements[index]);
      }
      return result;
    }
  }

  /// 处理包含伪类选择器的规则
  /// html 包不支持 :nth-of-type, :nth-child, :first-of-type 等伪类选择器
  /// 需要手动解析和处理
  List<dom.Element> _handlePseudoClassSelectors(dom.Element temp, String rule) {
    // 匹配伪类选择器：:nth-of-type(n), :nth-child(n), :first-child, :last-child 等
    final pseudoClassPattern = RegExp(
      r'^([a-zA-Z][a-zA-Z0-9]*(?:\.[a-zA-Z0-9_-]+)*)?'
      r'(?::([a-zA-Z-]+)(?:\((\d+)\))?)?$',
    );
    final match = pseudoClassPattern.firstMatch(rule);

    if (match != null) {
      final tagSelector = match.group(1) ?? ''; // 标签名或标签名.类名
      final pseudoClass = match.group(2); // 伪类名（如 nth-of-type）
      final pseudoArg = match.group(3); // 伪类参数（如 1）

      if (pseudoClass != null) {
        // 有伪类选择器
        List<dom.Element> baseElements;

        // 获取基础元素
        if (tagSelector.isEmpty) {
          baseElements = temp.children.toList();
        } else if (tagSelector.contains('.')) {
          // 标签名.类名 格式
          final parts = tagSelector.split('.');
          final tagName = parts[0];
          baseElements = temp.getElementsByTagName(tagName).toList();
          // 过滤类名
          for (int i = 1; i < parts.length; i++) {
            final className = parts[i];
            if (className.isNotEmpty) {
              baseElements = baseElements
                  .where((e) => e.classes.contains(className))
                  .toList();
            }
          }
        } else {
          // 纯标签名
          baseElements = temp.getElementsByTagName(tagSelector).toList();
        }

        // 应用伪类选择器
        switch (pseudoClass) {
          case 'nth-of-type':
          case 'nth-child':
            if (pseudoArg != null) {
              final n = int.tryParse(pseudoArg);
              if (n != null && n > 0 && n <= baseElements.length) {
                return [baseElements[n - 1]]; // CSS 索引从 1 开始
              }
            }
            return [];

          case 'first-child':
          case 'first-of-type':
            if (baseElements.isNotEmpty) {
              return [baseElements.first];
            }
            return [];

          case 'last-child':
          case 'last-of-type':
            if (baseElements.isNotEmpty) {
              return [baseElements.last];
            }
            return [];

          default:
            // 未知的伪类，尝试使用 querySelectorAll
            break;
        }
      }
    }

    // 尝试使用标准 CSS 选择器
    try {
      return temp.querySelectorAll(rule).toList();
    } catch (e) {
      // 如果 CSS 选择器失败，尝试作为标签名直接选择
      try {
        return temp.getElementsByTagName(rule).toList();
      } catch (_) {
        // 所有尝试都失败，返回空列表
        AppLogger.instance.debug(
          '[JSoup DEBUG] _handlePseudoClassSelectors: 无法解析规则 "$rule", error: $e',
        );
        return [];
      }
    }
  }

  /// Parse index notation from rule
  /// 返回的 indexes 可以包含 int（单索引）或 `List<int>`（范围 [start, end, step]）
  Map<String, dynamic> _parseIndexes(String rule) {
    final indexes = <dynamic>[]; // 可以是 int 或 List<int>
    bool exclude = false;
    String beforeRule = rule;

    AppLogger.instance.debug('[JSoup DEBUG] _parseIndexes input: rule="$rule"');

    // Match [...]  or .[...] pattern at the end
    final indexPattern = RegExp(
      r'\.?\[(!?)(-?\d+(?::-?\d+(?::-?\d+)?)?(?:,\s*-?\d+(?::-?\d+(?::-?\d+)?)?)*)\]$',
    );
    final match = indexPattern.firstMatch(rule);

    if (match != null) {
      AppLogger.instance.debug('[JSoup DEBUG] First pattern matched!');
      exclude = match.group(1) == '!';
      beforeRule = rule.substring(0, match.start);

      final indexStr = match.group(2)!;
      final parts = indexStr.split(',');

      for (final part in parts) {
        final trimmed = part.trim();
        if (trimmed.contains(':')) {
          // Range notation: start:end:step
          final rangeParts = trimmed.split(':');
          final start = rangeParts[0].isEmpty ? 0 : int.parse(rangeParts[0]);
          final end = rangeParts.length > 1 && rangeParts[1].isNotEmpty
              ? int.parse(rangeParts[1])
              : -1;
          final step = rangeParts.length > 2 && rangeParts[2].isNotEmpty
              ? int.parse(rangeParts[2])
              : 1;

          // 存储范围信息，在应用索引时再展开（因为需要知道元素总数来处理负索引）
          // 使用特殊标记存储范围：(start, end, step) 作为 List
          // 注意：这里不直接展开，而是存储范围信息
          indexes.add([start, end, step]); // 存储为 List 表示范围
        } else {
          // Single index
          indexes.add(int.parse(trimmed));
        }
      }
    } else {
      AppLogger.instance.debug(
        '[JSoup DEBUG] First pattern did not match, trying bracket notation',
      );
      // Try old-style notation: .tag.class.0 or .tag.class.[1:3]
      // First try bracket notation: .[1:3] or .[!1:3]
      final bracketMatch = RegExp(r'\.\[(!)?(\d+:\d+|\d+)\]$').firstMatch(rule);

      if (bracketMatch != null) {
        AppLogger.instance.debug('[JSoup DEBUG] Bracket match found!');
        exclude = bracketMatch.group(1) == '!';
        beforeRule = rule.substring(0, bracketMatch.start);
        final indexStr = bracketMatch.group(2)!;

        AppLogger.instance.debug(
          '[JSoup DEBUG] Bracket match: beforeRule="$beforeRule", indexStr="$indexStr"',
        );

        // Check if it's a range (e.g., "1:3")
        if (indexStr.contains(':')) {
          final parts = indexStr.split(':');
          final start = int.parse(parts[0]);
          final end = int.parse(parts[1]);
          // Expand range [start, end)
          for (int i = start; i < end; i++) {
            indexes.add(i);
          }
          AppLogger.instance.debug(
            '[JSoup DEBUG] Range expanded: indexes=$indexes',
          );
        } else {
          // Single index
          indexes.add(int.parse(indexStr));
        }
      } else {
        AppLogger.instance.debug(
          '[JSoup DEBUG] Bracket notation did not match, trying dot notation',
        );
        // Try simple dot notation: .0 or !0
        final dotMatch = RegExp(r'([.!])(-?\d+)$').firstMatch(rule);

        if (dotMatch != null) {
          AppLogger.instance.debug('[JSoup DEBUG] Dot notation matched!');
          exclude = dotMatch.group(1) == '!';
          beforeRule = rule.substring(0, dotMatch.start);
          indexes.add(int.parse(dotMatch.group(2)!));
        } else {
          AppLogger.instance.debug('[JSoup DEBUG] No index notation found');
        }
      }
    }

    AppLogger.instance.debug(
      '[JSoup DEBUG] _parseIndexes result: beforeRule="$beforeRule", indexes=$indexes, exclude=$exclude',
    );
    return {'beforeRule': beforeRule, 'indexes': indexes, 'exclude': exclude};
  }

  /// Get text/attribute from elements based on last rule
  List<String> _getResultLast(List<dom.Element> elements, String lastRule) {
    final textS = <String>[];

    switch (lastRule) {
      case 'text':
        for (final element in elements) {
          final text = element.text.trim();
          if (text.isNotEmpty) {
            textS.add(text);
          }
        }
        break;

      case 'textNodes':
        for (final element in elements) {
          final texts = element.nodes
              .where((node) => node.nodeType == dom.Node.TEXT_NODE)
              .map((node) => node.text?.trim() ?? '')
              .where((text) => text.isNotEmpty)
              .toList();

          if (texts.isNotEmpty) {
            textS.add(texts.join('\n'));
          }
        }
        break;

      case 'ownText':
        for (final element in elements) {
          final text = element.nodes
              .where((node) => node.nodeType == dom.Node.TEXT_NODE)
              .map((node) => node.text?.trim() ?? '')
              .where((text) => text.isNotEmpty)
              .join(' ')
              .trim();

          if (text.isNotEmpty) {
            textS.add(text);
          }
        }
        break;

      case 'html':
        for (final element in elements) {
          final clone = element.clone(true);
          clone.querySelectorAll('script').forEach((e) => e.remove());
          clone.querySelectorAll('style').forEach((e) => e.remove());

          // 对齐 legado 原版：@html 返回 outerHtml
          final html = clone.outerHtml;
          if (html.isNotEmpty) {
            textS.add(html);
          }
        }
        break;

      case 'outerHtml':
        for (final element in elements) {
          // Remove script and style tags
          final clone = element.clone(true);
          clone.querySelectorAll('script').forEach((e) => e.remove());
          clone.querySelectorAll('style').forEach((e) => e.remove());

          final html = clone.outerHtml;
          if (html.isNotEmpty) {
            textS.add(html);
          }
        }
        break;

      case 'innerHtml':
        for (final element in elements) {
          final clone = element.clone(true);
          clone.querySelectorAll('script').forEach((e) => e.remove());
          clone.querySelectorAll('style').forEach((e) => e.remove());

          final html = clone.innerHtml;
          if (html.isNotEmpty) {
            textS.add(html);
          }
        }
        break;

      case 'all':
        for (final element in elements) {
          textS.add(element.outerHtml);
        }
        break;

      default:
        // Attribute extraction
        for (final element in elements) {
          final value = element.attributes[lastRule] ?? '';
          if (value.isNotEmpty && !textS.contains(value)) {
            textS.add(value);
          }
        }
        break;
    }

    return textS;
  }
}
