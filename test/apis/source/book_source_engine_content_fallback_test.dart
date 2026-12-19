@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BookSourceEngine.getChapterContent 回退逻辑（对齐 legado）', () {
    test('正文规则缺失时，直接返回 chapter.url', () async {
      final engine = BookSourceEngine();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
        ruleContent: null,
      );
      final chapter = BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: 'https://media.example.com/video/ep1.m3u8',
        title: '第1集',
        index: 0,
      );

      final content = await engine.getChapterContent(source, chapter);
      expect(content, chapter.url);
    });

    test('正文规则 content 为空字符串时，仍直接返回 chapter.url', () async {
      final engine = BookSourceEngine();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
        ruleContent: ContentRule(content: ''),
      );
      final chapter = BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: 'https://media.example.com/video/ep2.m3u8',
        title: '第2集',
        index: 1,
        resourceUrl: 'https://media.example.com/video/ep2.mp4',
      );

      final content = await engine.getChapterContent(source, chapter);
      expect(content, chapter.url);
    });

    test('一级目录章节且 URL 以前缀标题开头时，返回章节 tag', () async {
      final engine = BookSourceEngine();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
        ruleContent: ContentRule(content: '@css:#content@text'),
      );
      final chapter = BookChapter(
        bookUrl: 'https://example.com/book/1',
        url: '第1卷-卷说明',
        title: '第1卷',
        index: 0,
        isVolume: true,
        tag: '卷标签内容',
      );

      final content = await engine.getChapterContent(source, chapter);
      expect(content, chapter.tag);
    });
  });
}
