import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/utils/chapter_body_issue.dart';

void main() {
  test('online chapter cache accepts text and panels but ignores pages', () {
    final chapter = BookChapter(
      bookUrl: 'https://example.invalid/book',
      url: 'https://example.invalid/book/1',
      title: 'Chapter',
      index: 0,
    );
    expect(
      ChapterCacheRepository.onlineBodyIssue(
        BookType.text,
        chapter,
        '　　<!doctype html>\n跳转到正文',
      ),
      ChapterBodyIssue.invalid,
    );
    expect(
      ChapterCacheRepository.onlineBodyIssue(
        BookType.image,
        chapter,
        '<!-- status --><html><head><title>Maintenance</title>'
        '</head><body><img src="https://example.invalid/logo.png"></body></html>',
      ),
      ChapterBodyIssue.invalid,
    );
    expect(
      ChapterCacheRepository.onlineBodyIssue(
        BookType.text,
        chapter,
        '　　正常正文。',
      ),
      isNull,
    );
    expect(
      ChapterCacheRepository.onlineBodyIssue(
        BookType.image,
        chapter,
        '<img src="https://example.invalid/panel.png">',
      ),
      isNull,
    );
  });

  group('ChapterCacheRepository.isLikelyBrokenJsonCache', () {
    test('应识别漫画 API 原始 JSON', () {
      const payload =
          '{"data":{"comic_name":"恶之环","comic_id":112748,"comic_chapter":[{"chapter_id":"a1"}]}}';
      expect(ChapterCacheRepository.isLikelyBrokenJsonCache(payload), isTrue);
    });

    test('正文为图片 HTML 时不应误判', () {
      const payload =
          '<img src="https://mhpic.manhualang.com/comic/a/1.jpg">\n<img src="https://mhpic.manhualang.com/comic/a/2.jpg">';
      expect(ChapterCacheRepository.isLikelyBrokenJsonCache(payload), isFalse);
    });

    test('普通文本内容不应误判', () {
      const payload = '这是一段正常的小说正文。';
      expect(ChapterCacheRepository.isLikelyBrokenJsonCache(payload), isFalse);
    });

    test('普通 JSON 文本（不含漫画接口字段）不应误判', () {
      const payload = '{"name":"demo","items":[1,2,3]}';
      expect(ChapterCacheRepository.isLikelyBrokenJsonCache(payload), isFalse);
    });
  });
}
