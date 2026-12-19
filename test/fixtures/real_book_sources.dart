/// 真实书源示例 - 新笔趣塔
/// 来源: /booksource_example/booksource.json
const String realBookSourceJson = r'''
{
  "bookSourceComment": "//2025年-9月-17号修复 AI提示词修复，需要得修源，基础比较牢固才能在AI的找出正确的",
  "bookSourceName": "新笔趣塔",
  "bookSourceType": 0,
  "bookSourceUrl": "http://www.xbiquta.com/",
  "bookUrlPattern": "http://www.xbiquta.com/\\d+/\\d+/",
  "customOrder": -4,
  "enabled": true,
  "enabledCookieJar": true,
  "enabledExplore": true,
  "lastUpdateTime": "1760007887508",
  "respondTime": 5860,
  "searchUrl": "http://www.xbiquta.com/modules/article/search.php?s=0000&q={{key}}",
  "weight": 0,
  "ruleSearch": {
    "bookList": "class.grid@tag.tr!0",
    "name": "tag.td.0@tag.a@text",
    "author": "tag.td.2@text",
    "bookUrl": "tag.td.0@tag.a@href",
    "kind": "tag.td.4@text&&\ntag.td.5@text",
    "wordCount": "tag.td.3@text",
    "lastChapter": "tag.td.1@tag.a@text##免费章节 |正文卷 |正文 |VIP章节 ",
    "coverUrl": "tag.td.0@tag.a@href<js>\nvar id = result.match(/(\\d+)\\/?$/)[1];\nvar iid = parseInt(id/1000);\n'http://www.xbiquta.com/files/article/image/'+iid+'/'+id+'/'+id+'s.jpg';\n</js>"
  },
  "ruleExplore": {
    "bookList": "class.l@li",
    "name": "class.s2@a@text",
    "author": "class.s5@text",
    "bookUrl": "class.s2@a@href",
    "lastChapter": "class.s3@a@text",
    "coverUrl": "class.s2@a@href<js>\nvar id = result.match(/(\\d+)\\/?$/)[1];\nvar iid = parseInt(id/1000);\n'http://www.xbiquta.com/files/article/image/'+iid+'/'+id+'/'+id+'s.jpg';\n</js>"
  },
  "ruleBookInfo": {
    "name": "id.info@tag.h1@text",
    "author": "id.info@tag.p.0@text##作 者：",
    "coverUrl": "id.fmimg@img@src",
    "intro": "id.intro@text",
    "kind": "id.info@tag.p.2@text&&\n[property=og:novel:category]@content##最后更新：",
    "lastChapter": "id.info@tag.p.3@a@text##免费章节 |正文卷 |正文 |VIP章节 "
  },
  "ruleToc": {
    "chapterList": "id.list@tag.dd",
    "chapterName": "tag.a@text",
    "chapterUrl": "tag.a@href"
  },
  "ruleContent": {
    "content": "id.content@html##笔趣阁.*最新章节！|最快更新.*最新章节！|最新网址.*com"
  }
}
''';

/// 简化的测试书源 - 用于基础测试
const String simpleBookSourceJson = '''
{
  "bookSourceUrl": "https://test.example.com",
  "bookSourceName": "测试书源",
  "bookSourceType": 0,
  "enabled": true,
  "enabledCookieJar": false,
  "enabledExplore": false,
  "customOrder": 0,
  "weight": 0,
  "respondTime": 0,
  "lastUpdateTime": "1234567890000",
  "searchUrl": "https://test.example.com/search?key={{key}}&page={{page}}",
  "ruleSearch": {
    "bookList": ".book-list .item",
    "name": ".title",
    "author": ".author",
    "bookUrl": ".link@href"
  }
}
''';

/// 包含所有字段的完整书源 - 用于字段验证测试
const String fullBookSourceJson = '''
{
  "bookSourceUrl": "https://full.example.com",
  "bookSourceName": "完整书源",
  "bookSourceGroup": "测试分组",
  "bookSourceType": 0,
  "bookUrlPattern": "https://full.example.com/book/\\d+",
  "customOrder": 100,
  "enabled": true,
  "enabledExplore": true,
  "enabledCookieJar": true,
  "jsLib": "// 自定义JS库",
  "concurrentRate": "1/1000",
  "weight": 100,
  "respondTime": 1000,
  "bookSourceComment": "测试注释",
  "lastUpdateTime": "1234567890000",
  "variableComment": "变量说明",
  "header": "{"User-Agent":"TestAgent"}",
  "loginUrl": "https://full.example.com/login",
  "loginUi": "用户名,密码",
  "loginCheckJs": "return true;",
  "coverDecodeJs": "return result;",
  "searchUrl": "https://full.example.com/search?q={{key}}",
  "exploreUrl": "分类::https://full.example.com/category",
  "exploreScreen": "筛选规则",
  "ruleSearch": {
    "bookList": ".books .book",
    "name": ".title",
    "author": ".author",
    "bookUrl": ".link@href",
    "coverUrl": ".cover@src",
    "intro": ".intro",
    "kind": ".kind",
    "lastChapter": ".last-chapter",
    "wordCount": ".word-count"
  },
  "ruleExplore": {
    "bookList": ".explore-books .book",
    "name": ".title",
    "author": ".author",
    "bookUrl": ".link@href"
  },
  "ruleBookInfo": {
    "name": ".book-name",
    "author": ".book-author",
    "coverUrl": ".book-cover@src",
    "intro": ".book-intro",
    "kind": ".book-kind",
    "lastChapter": ".book-last-chapter"
  },
  "ruleToc": {
    "chapterList": ".chapters .chapter",
    "chapterName": ".chapter-name",
    "chapterUrl": ".chapter-link@href"
  },
  "ruleContent": {
    "content": ".chapter-content"
  }
}
''';
