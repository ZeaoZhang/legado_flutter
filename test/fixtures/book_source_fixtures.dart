/// 真实书源示例 - 新笔趣塔
/// 来源: /booksource_example/booksource.json
const String realBookSourceJson = '''
{
  "bookSourceComment": "//2025年-9月-17号修复 AI提示词修复，需要得修源，基础比较牢固才能在AI的找出正确的",
  "bookSourceName": "新笔趣塔",
  "bookSourceType": 0,
  "bookSourceUrl": "http://www.xbiquta.com/",
  "bookUrlPattern": "http://www.xbiquta.comd+/d+/",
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
    "kind": "tag.td.4@text&&tag.td.5@text",
    "wordCount": "tag.td.3@text",
    "lastChapter": "tag.td.1@tag.a@text##免费章节 |正文卷 |正文 |VIP章节 ",
    "coverUrl": "tag.td.0@tag.a@href<js>var id = result.match(/(d+)//?)[1];var iid = parseInt(id/1000);'http://www.xbiquta.com/files/article/image/'+iid+'/'+id+'/'+id+'s.jpg';</js>"
  },
  "ruleExplore": {
    "bookList": "class.l@li",
    "name": "class.s2@a@text",
    "author": "class.s5@text",
    "bookUrl": "class.s2@a@href",
    "lastChapter": "class.s3@a@text",
    "coverUrl": "class.s2@a@href<js>var id = result.match(/(d+)//?)[1];var iid = parseInt(id/1000);'http://www.xbiquta.com/files/article/image/'+iid+'/'+id+'/'+id+'s.jpg';</js>"
  },
  "ruleBookInfo": {
    "name": "id.info@tag.h1@text",
    "author": "id.info@tag.p.0@text##作 者：",
    "coverUrl": "id.fmimg@img@src",
    "intro": "id.intro@text",
    "kind": "id.info@tag.p.2@text&&[property=og:novel:category]@content##最后更新：",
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
    "name": ".title","author": ".author",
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
  "bookUrlPattern": "https://full.example.com/bookd+",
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
    "name": ".title","author": ".author",
    "bookUrl": ".link@href",
    "coverUrl": ".cover@src",
    "intro": ".intro",
    "kind": ".kind",
    "lastChapter": ".last-chapter",
    "wordCount": ".word-count"
  },
  "ruleExplore": {
    "bookList": ".explore-books .book",
    "name": ".title","author": ".author",
    "bookUrl": ".link@href"
  },
  "ruleBookInfo": {
    "name": ".book-name","author": ".book-author",
    "coverUrl": ".book-cover@src",
    "intro": ".book-intro",
    "kind": ".book-kind",
    "lastChapter": ".book-last-chapter"
  },
  "ruleToc": {
    "chapterList": ".chapters .chapter",
    "chapterName": ".chapter-name","chapterUrl": ".chapter-link@href"
  },
  "ruleContent": {
    "content": ".chapter-content"
  }
}
''';

/// 简化的测试书籍 - 用于基础测试
const String simpleBookJson = '''
{
  "book_url": "http://test.com/book/1",
  "toc_url": "http://test.com/book/1/toc",
  "origin": "http://test.com",
  "origin_name": "测试书源",
  "name": "测试书籍",
  "author": "测试作者",
  "kind": "玄幻",
  "word_count": "100000",
  "latest_chapter_id": 10,
  "latest_chapter_title": "最新章节",
  "latest_chapter_time": 1678886400000,
  "cover_url": "http://test.com/cover.jpg",
  "intro": "这是一本测试书籍的简介。",
  "update_time": 1678886400000,
  "chapter_url": "http://test.com/book/1/chapter/1",
  "group": 0,
  "sort": 0,
  "type": 0,
  "total_chapter_num": 100,
  "dur_chapter_time": 1678886400000,
  "dur_chapter_index": 5,
  "dur_chapter_pos": 0.5,
  "dur_chapter_title": "第五章",
  "no_read_enable": false,
  "custom_cover": null,
  "custom_info": null,
  "can_update": true,
  "last_check_time": 1678886400000,
  "variable": null,
  "error": 0,
  "in_shelf": true,
  "use_and": true,
  "read_time": 120,
  "last_read_time": 1678886400000,
  "page": 10,
  "top": false,
  "order": 0,
  "dur_chapter_is_and": true,
  "dur_chapter_content": null,
  "dur_chapter_origin": null,
  "dur_chapter_url": null,
  "dur_chapter_rule": null,
  "dur_chapter_source_id": null,
  "dur_chapter_source_url": null,
  "dur_chapter_source_type": null,
  "dur_chapter_source_group": null,
  "dur_chapter_source_sort": null,
  "dur_chapter_source_weight": null,
  "dur_chapter_source_enabled": null,
  "dur_chapter_source_enabled_explore": null,
  "dur_chapter_source_js_lib": null,
  "dur_chapter_source_enabled_cookie_jar": null,
  "dur_chapter_source_concurrent_rate": null,
  "dur_chapter_source_book_source_comment": null,
  "dur_chapter_source_last_update_time": null,
  "dur_chapter_source_variable_comment": null,
  "dur_chapter_source_header": null,
  "dur_chapter_source_login_url": null,
  "dur_chapter_source_login_ui": null,
  "dur_chapter_source_login_check_js": null,
  "dur_chapter_source_cover_decode_js": null,
  "dur_chapter_source_search_url": null,
  "dur_chapter_source_explore_url": null,
  "dur_chapter_source_explore_screen": null,
  "dur_chapter_source_rule_search": null,
  "dur_chapter_source_rule_explore": null,
  "dur_chapter_source_rule_book_info": null,
  "dur_chapter_source_rule_toc": null,
  "dur_chapter_source_rule_content": null,
  "dur_chapter_source_cookies": null
}
''';

/// 简化的测试章节 - 用于基础测试
const String simpleBookChapterJson = '''
{
  "book_url": "http://test.com/book/1",
  "url": "http://test.com/book/1/chapter/1",
  "title": "第一章",
  "index": 0,
  "chapter_size": 1024,
  "is_cached": true,
  "is_vip": false,
  "is_pay": false,
  "tag": "free",
  "time": 1678886400000,
  "is_volume": false,
  "base_url": "http://test.com/book/1/",
  "resource_url": null,
  "word_count": "2000",
  "start": 0,
  "end": 1023,
  "start_fragment_id": null,
  "end_fragment_id": null,
  "variable": null,
  "update_time": 1678886400000,
  "bookName": "测试书籍",
  "bookAuthor": "测试作者"
}
''';
