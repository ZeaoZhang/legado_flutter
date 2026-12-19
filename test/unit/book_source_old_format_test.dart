@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/models/book_source.dart';

/// 测试旧格式书源的解析
void main() {
  test('Parse old format book source with ruleSearchXxx fields', () {
    // 模拟从 https://www.yckceo.com/yuedu/shuyuans/json/id/993.json 获取的数据
    // 第一个书源：起点中文
    final json = <String, dynamic>{
      'bookSourceName': '起点中文',
      'bookSourceUrl': 'https://www.qidian.com',
      'bookSourceType': 0,
      'enabled': true,
      'enable': true,
      // 旧格式：ruleSearchUrl 而不是 searchUrl
      'ruleSearchUrl': '@js:url=baseUrl+"/so/"+key+".html"',
      // 旧格式：单独的 ruleSearchXxx 字段
      'ruleSearchList': 'class.res-book-item',
      'ruleSearchName': 'class.book-info-title.0@tag.a.0@text',
      'ruleSearchAuthor': 'class.author@class.name.0@text',
      'ruleSearchKind': 'class.author@tag.a!0@text',
      'ruleSearchIntroduce': 'class.intro.0@text',
      'ruleSearchCoverUrl': 'class.book-img-box.0@tag.img.0@src',
      'ruleSearchNoteUrl': 'a[data-bid]@data-bid',
      'ruleSearchLastChapter': 'class.update.0@tag.a.0@text',
      // 书籍详情规则（旧格式）
      'ruleBookName': '//meta[@property="og:novel:book_name"]/@content',
      'ruleBookAuthor': '//meta[@property="og:novel:author"]/@content',
      'ruleBookKind': '//meta[@property="og:novel:category"]/@content',
      'ruleIntroduce': '//meta[@property="og:description"]/@content',
      'ruleCoverUrl': '//meta[@property="og:image"]/@content',
      'ruleChapterUrl': 'id.details-menu.0@href',
      // 目录规则（旧格式）
      'ruleChapterList': 'class.chapter-item',
      'ruleChapterName': 'class.name@text',
      'ruleContentUrl': 'class.link@href',
      // 正文规则（旧格式）
      'ruleBookContent': 'class.read-content@html',
    };

    // 解析书源
    final bookSource = BookSource.fromJson(json);

    // 验证基本字段
    expect(bookSource.bookSourceName, equals('起点中文'));
    expect(bookSource.bookSourceUrl, equals('https://www.qidian.com'));
    expect(bookSource.enabled, isTrue);

    // 验证 searchUrl 被正确解析
    expect(
      bookSource.searchUrl,
      isNotNull,
      reason: 'searchUrl 应该从 ruleSearchUrl 解析',
    );
    expect(
      bookSource.searchUrl,
      contains('@js:'),
      reason: 'searchUrl 应该包含 JS 代码',
    );
    expect(bookSource.searchUrl, contains('baseUrl'));

    // 验证 ruleSearch 被正确构建
    expect(bookSource.ruleSearch, isNotNull, reason: 'ruleSearch 应该从旧格式字段构建');

    final ruleSearch = bookSource.ruleSearch!;
    expect(ruleSearch.bookList, equals('class.res-book-item'));
    expect(ruleSearch.name, equals('class.book-info-title.0@tag.a.0@text'));
    expect(ruleSearch.author, equals('class.author@class.name.0@text'));
    expect(ruleSearch.kind, equals('class.author@tag.a!0@text'));
    expect(ruleSearch.coverUrl, equals('class.book-img-box.0@tag.img.0@src'));
    expect(ruleSearch.bookUrl, equals('a[data-bid]@data-bid'));

    // 验证 ruleBookInfo 被正确构建
    expect(
      bookSource.ruleBookInfo,
      isNotNull,
      reason: 'ruleBookInfo 应该从旧格式字段构建',
    );

    final ruleBookInfo = bookSource.ruleBookInfo!;
    expect(ruleBookInfo.name, contains('og:novel:book_name'));
    expect(ruleBookInfo.author, contains('og:novel:author'));
    expect(ruleBookInfo.kind, contains('og:novel:category'));
    expect(ruleBookInfo.intro, contains('og:description'));

    // 验证 ruleToc 被正确构建
    expect(bookSource.ruleToc, isNotNull, reason: 'ruleToc 应该从旧格式字段构建');

    final ruleToc = bookSource.ruleToc!;
    expect(ruleToc.chapterList, equals('class.chapter-item'));
    expect(ruleToc.chapterName, equals('class.name@text'));
    expect(ruleToc.chapterUrl, equals('class.link@href'));

    // 验证 ruleContent 被正确构建
    expect(bookSource.ruleContent, isNotNull, reason: 'ruleContent 应该从旧格式字段构建');

    final ruleContent = bookSource.ruleContent!;
    expect(ruleContent.content, equals('class.read-content@html'));
  });
}
