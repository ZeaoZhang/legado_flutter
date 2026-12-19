import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/file/txt_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('自动目录只切行首标题，自定义规则仍可匹配行内文本', () async {
    final dir = await Directory.systemTemp.createTemp('inline-heading-');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File(
      '${dir.path}/book.txt',
    ).writeAsString('     第一章 开始\n这是 正文。\n     第二章 结束\n最后一行。');
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    expect(chapters.map((c) => c.title), ['第一章 开始', '第二章 结束']);
    expect(
      await parser.getChapterContent(file, chapters.first),
      contains('这是 正文。'),
    );
    final custom = await parser.parseChapters(file, tocRule: r'正文。');
    expect(custom.map((c) => c.title), contains('正文。'));
  });
  group('TXT 自定义目录规则发布回归', () {
    test('parseChapters 使用传入 tocRule 拆分阿拉伯数字章节', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'legado_txt_toc_rule_release_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final file = File('${tempDir.path}/release_toc_rule.txt');
      final buffer = StringBuffer();
      for (var chapter = 1; chapter <= 20; chapter++) {
        buffer.writeln('第$chapter章');
        buffer.writeln('发布前 TXT 自定义目录规则验证正文。');
        buffer.writeln();
      }
      await file.writeAsString(buffer.toString());

      expect(
        RegExp(
          r'^第\d+章$',
          multiLine: true,
        ).allMatches(await file.readAsString()),
        hasLength(20),
      );

      final chapters = await TxtParser().parseChapters(
        file,
        tocRule: r'^第\d+章$',
      );

      expect(chapters, hasLength(20));
      expect(chapters.first.title, '第1章');
      expect(chapters.last.title, '第20章');
    });

    test('parseChapters 可处理长段落章节内容', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'legado_txt_toc_rule_long_release_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final file = File('${tempDir.path}/release_toc_rule_long.txt');
      final buffer = StringBuffer();
      for (var chapter = 1; chapter <= 20; chapter++) {
        buffer.writeln('第$chapter章');
        for (var paragraph = 1; paragraph <= 80; paragraph++) {
          buffer.writeln(
            '第$chapter章第$paragraph段，发布前连续翻页稳定性验证内容。'
            '这一段用于制造足够的分页文本，确保阅读器可以跨页和跨章节前进，'
            '不会出现章节越界、页面越界或错误状态。',
          );
        }
        buffer.writeln();
      }
      await file.writeAsString(buffer.toString());

      expect(
        RegExp(
          r'^第\d+章$',
          multiLine: true,
        ).allMatches(await file.readAsString()),
        hasLength(20),
      );

      final chapters = await TxtParser().parseChapters(
        file,
        tocRule: r'^第\d+章$',
      );

      expect(chapters, hasLength(20));
      expect(chapters.first.title, '第1章');
      expect(chapters.last.title, '第20章');
    });
  });
}
