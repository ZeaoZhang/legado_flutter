import 'package:legado_ios/models/book_source.dart';

/// 刺猬猫书源配置
///
/// 正确的刺猬猫(ciweimao.com)书源配置示例
class CiweimaoBookSource {
  /// 创建刺猬猫书源
  static BookSource create() {
    return BookSource(
      // 基本信息
      bookSourceUrl: 'https://www.ciweimao.com',
      bookSourceName: '刺猬猫阅读',
      bookSourceGroup: '正版网站',
      bookSourceType: 0, // 文本类型
      bookSourceComment: '刺猬猫官方小说网站',

      // 启用设置
      enabled: true,
      enabledExplore: true,
      enabledCookieJar: false, // 暂不需要Cookie

      weight: 100,
      respondTime: 5000,
      customOrder: 0,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,

      // 搜索URL（如果网站支持搜索）
      // 注意：刺猬猫的搜索可能需要登录或有其他限制
      searchUrl: null, // 暂不配置搜索
      // 发现URL - 多个分类
      exploreUrl: '''
吐槽榜周榜::https://www.ciweimao.com/rank-index/tsukkomi-week/<page>
吐槽榜月榜::https://www.ciweimao.com/rank-index/tsukkomi-month/<page>
吐槽榜总榜::https://www.ciweimao.com/rank-index/tsukkomi-all/<page>
原创榜周榜::https://www.ciweimao.com/rank-index/yuanchuang-week/<page>
原创榜月榜::https://www.ciweimao.com/rank-index/yuanchuang-month/<page>
原创榜总榜::https://www.ciweimao.com/rank-index/yuanchuang-all/<page>
''',

      // 搜索规则（暂不配置）
      ruleSearch: null,

      // 发现规则 - 根据实际HTML结构配置
      ruleExplore: ExploreRule(
        // 书籍列表规则：选择所有 <ol> 中的 <li> 元素
        // 使用 tag.li 或 ol > li 都可以
        bookList: 'ol@tag.li',

        // 书名规则：在 <li> 中找 <h3> 下的 <a> 标签的文本
        // tag.h3 表示获取 <h3> 标签
        // tag.a 表示获取 <a> 标签
        // @text 表示获取文本内容
        name: 'tag.h3@tag.a@text',

        // 作者规则：找包含"小说作者"的段落中的链接文本
        // 使用正则表达式提取作者名
        author: r'tag.p@text##小说作者：(.+?)(?:\s|$)',

        // 书籍URL规则：获取 <h3> 下 <a> 标签的 href 属性
        bookUrl: 'tag.h3@tag.a@href',

        // 封面URL规则：获取 <img> 标签的 src 属性
        coverUrl: 'tag.img@src',

        // 分类规则（可选）
        kind: null,

        // 最新章节规则：找包含"最近更新"的段落，提取章节信息
        lastChapter: r'tag.p@text##最近更新：.+?/\s*(.+)',

        // 简介规则（列表页通常没有简介）
        intro: null,
      ),

      // 书籍详情规则（需要访问具体书籍页面才能确定）
      ruleBookInfo: BookInfoRule(
        // 这些规则需要根据书籍详情页的实际HTML结构来配置
        name: 'tag.h1@text',
        author: 'class.author-name@text',
        coverUrl: 'class.book-cover@src',
        intro: 'class.book-intro@text',
        kind: 'class.book-category@text',
        lastChapter: 'class.latest-chapter@text',
        tocUrl: 'class.chapter-list-link@href',
        wordCount: 'class.word-count@text',
      ),

      // 目录规则（需要根据实际页面确定）
      ruleToc: TocRule(
        chapterList: 'class.chapter-list@tag.li',
        chapterName: 'tag.a@text',
        chapterUrl: 'tag.a@href',
      ),

      // 正文规则（需要根据实际页面确定）
      ruleContent: ContentRule(content: 'class.chapter-content@html'),
    );
  }

  /// 创建用于测试的简化版本
  static BookSource createMinimal() {
    return BookSource(
      bookSourceUrl: 'https://www.ciweimao.com',
      bookSourceName: '刺猬猫阅读-测试版',
      bookSourceGroup: '测试',
      bookSourceType: 0,
      enabled: true,
      enabledExplore: true,
      weight: 100,
      respondTime: 5000,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,

      // 只配置一个发现URL用于测试
      exploreUrl:
          '吐槽榜周榜::https://www.ciweimao.com/rank-index/tsukkomi-week/<page>',

      // 只配置发现规则
      ruleExplore: ExploreRule(
        bookList: 'ol@tag.li',
        name: 'tag.h3@tag.a@text',
        author: r'tag.p@text##小说作者：(.+?)(?:\s|$)',
        bookUrl: 'tag.h3@tag.a@href',
        coverUrl: 'tag.img@src',
        lastChapter: r'tag.p@text##最近更新：.+?/\s*(.+)',
      ),

      // 其他规则设为 null，暂不实现
      ruleSearch: null,
      ruleBookInfo: null,
      ruleToc: null,
      ruleContent: null,
    );
  }

  /// 替代规则方案 - 使用不同的 CSS 选择器语法
  static BookSource createAlternative() {
    return BookSource(
      bookSourceUrl: 'https://www.ciweimao.com',
      bookSourceName: '刺猬猫阅读-方案2',
      bookSourceGroup: '测试',
      bookSourceType: 0,
      enabled: true,
      enabledExplore: true,
      weight: 100,
      respondTime: 5000,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,

      exploreUrl:
          '吐槽榜周榜::https://www.ciweimao.com/rank-index/tsukkomi-week/<page>',

      // 使用更简洁的选择器
      ruleExplore: ExploreRule(
        bookList: 'li', // 直接选择所有 li
        name: 'h3 a@text', // h3 下的 a 标签的文本
        author: r'p@text##小说作者：\s*(.+?)\s*$', // 优化正则表达式
        bookUrl: 'h3 a@href',
        coverUrl: 'img@src',
        lastChapter: r'p@text##/\s*(.+)$', // 提取最后一个斜杠后的内容
      ),

      ruleSearch: null,
      ruleBookInfo: null,
      ruleToc: null,
      ruleContent: null,
    );
  }
}
