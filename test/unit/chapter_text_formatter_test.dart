import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/utils/chapter_text_formatter.dart';

void main() {
  const indent = ChapterTextFormatter.defaultIndent;
  const oneIndent = '　';

  group('ChapterTextFormatter.ensureFirstParagraphIndent', () {
    test('首段无缩进时应补齐全角缩进', () {
      expect(
        ChapterTextFormatter.ensureFirstParagraphIndent('二月二，龙抬头。'),
        equals('${indent}二月二，龙抬头。'),
      );
    });

    test('首段已有两个全角空格时不应重复添加', () {
      expect(
        ChapterTextFormatter.ensureFirstParagraphIndent('${indent}二月二，龙抬头。'),
        equals('${indent}二月二，龙抬头。'),
      );
    });

    test('首段仅有一个全角空格时应保持原样（兼容旧文本）', () {
      expect(
        ChapterTextFormatter.ensureFirstParagraphIndent('${oneIndent}二月二，龙抬头。'),
        equals('${oneIndent}二月二，龙抬头。'),
      );
    });

    test('首段以换行开头时应替换为缩进', () {
      expect(
        ChapterTextFormatter.ensureFirstParagraphIndent('\n\n二月二，龙抬头。'),
        equals('${indent}二月二，龙抬头。'),
      );
    });

    test('首段以普通空格开头时应替换为缩进', () {
      expect(
        ChapterTextFormatter.ensureFirstParagraphIndent('  二月二，龙抬头。'),
        equals('${indent}二月二，龙抬头。'),
      );
    });
  });

  group('ChapterTextFormatter.normalize', () {
    test('应移除BOM与首尾空白并保留/补齐段首缩进', () {
      const raw = '\uFEFF\n\n${indent}二月二，龙抬头。\n\n';
      expect(ChapterTextFormatter.normalize(raw), equals('${indent}二月二，龙抬头。'));
    });

    test('首段无缩进时 normalize 应自动补齐', () {
      expect(
        ChapterTextFormatter.normalize('二月二，龙抬头。\n'),
        equals('${indent}二月二，龙抬头。'),
      );
    });
  });
}
