import 'package:legado_ios/models/book_source.dart';

/// 示例书源管理
///
/// 提供测试用的示例书源数据
/// 基于真实的Legado书源格式设计
class SampleBookSources {
  /// 获取所有示例书源
  static List<BookSource> getAllSamples() {
    return [_createSample1(), _createSample2()];
  }

  /// 示例书源1 - HTML CSS选择器类型
  ///
  /// 模拟常见的HTML网站书源配置
  /// 注意：这是测试用的示例书源，域名不存在，默认已禁用
  static BookSource _createSample1() {
    return BookSource(
      bookSourceUrl: 'https://example-books.com',
      bookSourceName: '示例书源1-HTML（仅供参考）',
      bookSourceGroup: '示例书源',
      bookSourceType: 0, // 文本类型
      bookSourceComment: '⚠️ 测试用的HTML格式书源示例（域名不存在，已禁用）',
      enabled: false, // 禁用，避免搜索时出错
      enabledExplore: false, // 禁用发现功能
      enabledCookieJar: true,
      weight: 100,
      respondTime: 5000,
      customOrder: 0,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,

      // 搜索配置 - 完整URL
      searchUrl:
          'https://example-books.com/search?keyword={{key}}&page={{page}}',

      // 发现配置 - 完整URL，多个分类
      exploreUrl: '''
热门推荐::https://example-books.com/explore/hot?page={{page}}
玄幻小说::https://example-books.com/explore/fantasy?page={{page}}
都市小说::https://example-books.com/explore/urban?page={{page}}
''',

      // 搜索规则 - Map对象格式
      ruleSearch: SearchRule(
        bookList: 'class.book-list@tag.li',
        name: 'class.book-title@text',
        author: 'class.book-author@text',
        bookUrl: 'class.book-link@href',
        coverUrl: 'class.book-cover@src',
        kind: 'class.book-category@text',
        lastChapter: 'class.latest-chapter@text',
        intro: 'class.book-intro@text',
        wordCount: 'class.word-count@text',
      ),

      // 发现规则 - Map对象格式
      ruleExplore: ExploreRule(
        bookList: 'class.explore-list@tag.div',
        name: 'class.title@text',
        author: 'class.author@text',
        bookUrl: 'class.link@href',
        coverUrl: 'class.cover@src',
        kind: 'class.category@text',
        lastChapter: 'class.latest@text',
        intro: 'class.intro@text',
      ),

      // 书籍详情规则
      ruleBookInfo: BookInfoRule(
        name: 'tag.h1.0@text',
        author: 'class.author-info@text',
        coverUrl: 'id.book-cover@src',
        intro: 'id.book-intro@text',
        kind: 'class.book-tags@text',
        lastChapter: 'class.last-chapter@text',
        tocUrl: 'class.catalog-link@href',
        wordCount: 'class.word-count@text',
      ),

      // 目录规则
      ruleToc: TocRule(
        chapterList: 'id.chapter-list@tag.li',
        chapterName: 'tag.a@text',
        chapterUrl: 'tag.a@href',
      ),

      // 正文规则
      ruleContent: ContentRule(content: 'id.chapter-content@html'),
    );
  }

  /// 示例书源2 - 类似真实格式
  ///
  /// 参考 booksource.json 的格式设计
  /// 注意：这是测试用的示例书源，域名不存在，默认已禁用
  static BookSource _createSample2() {
    return BookSource(
      bookSourceUrl: 'https://demo-library.org',
      bookSourceName: '示例书源2-标准（仅供参考）',
      bookSourceGroup: '示例书源',
      bookSourceType: 0,
      bookSourceComment: '⚠️ 参考真实书源格式的测试数据（域名不存在，已禁用）',
      enabled: false, // 禁用，避免搜索时出错
      enabledExplore: false, // 禁用发现功能
      enabledCookieJar: true,
      weight: 90,
      respondTime: 5000,
      customOrder: 0,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,
      bookUrlPattern: 'https://demo-library.org/\\d+/\\d+/',

      // 搜索URL - 完整URL
      searchUrl: 'https://demo-library.org/search.php?q={{key}}',

      // 发现URL - 完整URL
      exploreUrl: '''
最新更新::https://demo-library.org/latest?page={{page}}
完本推荐::https://demo-library.org/finished?page={{page}}
排行榜::https://demo-library.org/rank?page={{page}}
''',

      // 搜索规则 - 使用 tag 和 class 选择器
      ruleSearch: SearchRule(
        bookList: 'class.result-table@tag.tr!0',
        name: 'tag.td.0@tag.a@text',
        author: 'tag.td.1@text',
        bookUrl: 'tag.td.0@tag.a@href',
        kind: 'tag.td.2@text',
        lastChapter: 'tag.td.3@tag.a@text',
        wordCount: 'tag.td.4@text',
      ),

      // 发现规则
      ruleExplore: ExploreRule(
        bookList: 'class.book-items@tag.li',
        name: 'class.name@tag.a@text',
        author: 'class.author-name@text',
        bookUrl: 'class.name@tag.a@href',
        coverUrl: 'class.cover@tag.img@src',
        lastChapter: 'class.chapter@tag.a@text',
      ),

      // 书籍信息规则
      ruleBookInfo: BookInfoRule(
        name: 'id.book-info@tag.h1@text',
        author: 'id.book-info@tag.p.0@text##作者：',
        coverUrl: 'id.book-cover@tag.img@src',
        intro: 'id.book-intro@text',
        kind: 'id.book-info@tag.p.1@text##分类：',
        lastChapter: 'id.book-info@tag.p.2@tag.a@text',
      ),

      // 目录规则
      ruleToc: TocRule(
        chapterList: 'id.chapter-list@tag.dd',
        chapterName: 'tag.a@text',
        chapterUrl: 'tag.a@href',
      ),

      // 正文规则
      ruleContent: ContentRule(content: 'id.content@html'),
    );
  }
}
