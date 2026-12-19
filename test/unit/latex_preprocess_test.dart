import 'package:flutter_test/flutter_test.dart';

/// 测试 LaTeX 预处理逻辑（单次遍历，避免嵌套和重复转义）
void main() {
  group('LaTeX 预处理', () {
    // 模拟 _preprocessLatex 核心逻辑
    String preprocessLatex(String html) {
      final latexPattern = RegExp(
        r'(\$\$[\s\S]+?\$\$)|'
        r'(\\begin\{(?:equation|align|gather|multline)\*?\}[\s\S]+?\\end\{(?:equation|align|gather|multline)\*?\})|'
        r'(\\\[[\s\S]+?\\\])|'
        r'(\\\([\s\S]+?\\\))|'
        r'(?<!\$)\$([^\$\n]+?)\$(?!\$)',
        multiLine: true,
      );

      return html.replaceAllMapped(latexPattern, (match) {
        final fullMatch = match.group(0)!;

        if (match.group(1) != null) {
          final content = fullMatch.substring(2, fullMatch.length - 2).trim();
          return '<latex-block>${_escapeHtml(content)}</latex-block>';
        }

        if (match.group(2) != null) {
          return '<latex-block>${_escapeHtml(fullMatch)}</latex-block>';
        }

        if (match.group(3) != null) {
          final content = fullMatch.substring(2, fullMatch.length - 2).trim();
          return '<latex-block>${_escapeHtml(content)}</latex-block>';
        }

        if (match.group(4) != null) {
          final content = fullMatch.substring(2, fullMatch.length - 2).trim();
          return '<latex-inline>${_escapeHtml(content)}</latex-inline>';
        }

        if (match.group(5) != null) {
          return '<latex-inline>${_escapeHtml(match.group(5)!)}</latex-inline>';
        }

        return fullMatch;
      });
    }

    test('行内公式 \$...\$ 正确转换', () {
      const input = r'这是行内公式 $x^2 + y^2 = z^2$ 结束';
      final result = preprocessLatex(input);
      expect(result, contains('<latex-inline>x^2 + y^2 = z^2</latex-inline>'));
      expect(result, contains('这是行内公式'));
      expect(result, contains('结束'));
    });

    test('块级公式 \$\$...\$\$ 正确转换', () {
      const input = r'公式：$$\frac{a}{b}$$ 完成';
      final result = preprocessLatex(input);
      expect(result, contains(r'<latex-block>\frac{a}{b}</latex-block>'));
    });

    test('行内公式 \\(...\\) 正确转换', () {
      const input = r'这是 \(E = mc^2\) 公式';
      final result = preprocessLatex(input);
      expect(result, contains('<latex-inline>E = mc^2</latex-inline>'));
    });

    test('块级公式 \\[...\\] 正确转换', () {
      const input = r'公式：\[\sum_{i=1}^n i\] 结束';
      final result = preprocessLatex(input);
      expect(result, contains(r'<latex-block>\sum_{i=1}^n i</latex-block>'));
    });

    test('align 环境正确转换（含 & 符号）', () {
      const input = r'''
\begin{align}
a &= b + c \\
d &= e + f
\end{align}
''';
      final result = preprocessLatex(input);
      // 应该只被处理一次，& 只转义一次
      expect(result, contains('<latex-block>'));
      expect(result, contains('&amp;'));
      // 不应该有双重转义
      expect(result.contains('&amp;amp;'), isFalse);
    });

    test('嵌套在 \$\$ 中的环境不会二次处理', () {
      // 如果 $$ 内部有类似 \begin 的内容，不应该二次匹配
      const input = r'$$\begin{matrix} a & b \\ c & d \end{matrix}$$';
      final result = preprocessLatex(input);

      // 只应该有一个 latex-block
      final blockCount = '<latex-block>'.allMatches(result).length;
      expect(blockCount, equals(1));

      // & 只转义一次
      expect(result.contains('&amp;'), isTrue);
      expect(result.contains('&amp;amp;'), isFalse);
    });

    test('多个公式独立处理', () {
      const input = r'行内 $a$ 和 $b$，块级 $$c$$';
      final result = preprocessLatex(input);

      final inlineCount = '<latex-inline>'.allMatches(result).length;
      final blockCount = '<latex-block>'.allMatches(result).length;

      expect(inlineCount, equals(2));
      expect(blockCount, equals(1));
    });

    test('gather 环境正确处理', () {
      const input = r'''
\begin{gather}
x = y \\
a = b
\end{gather}
''';
      final result = preprocessLatex(input);
      expect(result, contains('<latex-block>'));
      expect(result, contains(r'\begin{gather}'));
      expect(result, contains(r'\end{gather}'));
    });

    test('HTML 特殊字符正确转义', () {
      const input = r'公式 $a < b > c$ 结束';
      final result = preprocessLatex(input);
      expect(result, contains('&lt;'));
      expect(result, contains('&gt;'));
    });
  });
}

String _escapeHtml(String text) {
  return text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
