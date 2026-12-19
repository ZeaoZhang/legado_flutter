@Tags(['external'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/file/txt_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixturePath = Platform.environment['LEGADO_TXT_FIXTURE'];

  test(
    '真实 TXT 样例按原文件字节边界划分并正确读取首章',
    () async {
      final file = File(fixturePath!);
      final parser = TxtParser();

      final chapters = await parser.parseChapters(file);

      expect(chapters, hasLength(178));
      expect(chapters.first.title, '第一章：轮回乐园（求收藏，求评论）');
      expect(chapters.first.start, 1);
      expect(chapters.first.end, 13555);
      expect(chapters.first.chapterSize, 13554);

      final firstContent = await parser.getChapterContent(file, chapters.first);
      expect(firstContent, isNot(contains(chapters.first.title)));
      expect(firstContent, isNot(contains(chapters[1].title)));
      expect(firstContent, startsWith('　'));
    },
    skip: fixturePath == null ? '设置 LEGADO_TXT_FIXTURE 后运行真实文件回归' : false,
  );
}
