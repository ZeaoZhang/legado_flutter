/// Legado 规则知识库
///
/// 包含完整的书源和 RSS 源规则语法，供各 Agent 使用
class RuleKnowledgeBase {
  RuleKnowledgeBase._();

  /// 完整的规则语法指南
  static const String fullSyntaxGuide = '''
# Legado 规则语法完整指南

## 一、选择器语法

### 1. JSOUP 语法（默认，无前缀）

**格式**：`标签名.class名@属性名`

| 规则 | 说明 |
|------|------|
| `class.xxx@href` | 获取 class 名为 xxx 元素的 href 属性 |
| `tag.div.odd@text` | 获取 div 标签且 class=odd 的文本 |
| `id.xxx@src` | 获取 id 为 xxx 元素的 src 属性 |
| `tag.a@text` | 获取 a 标签的文本 |
| `tag.a@href` | 获取 a 标签的 href 链接 |
| `tag.img@src` | 获取 img 标签的 src 属性 |
| `children.0` | 获取第 1 个子元素 |
| `children.-1` | 获取最后 1 个子元素 |

**属性提取**：
- `@text` - 获取文本内容
- `@html` - 获取 innerHTML
- `@outerHtml` - 获取 outerHTML
- `@ownText` - 获取直接文本（不含子元素）
- `@href`, `@src`, `@data-xxx` 等 - 获取对应属性

### 2. CSS 选择器语法（前缀：@css:）

**格式**：`@css:选择器@属性`

| 规则 | 说明 |
|------|------|
| `@css:li.xx>a@text` | class 名为 xx 的 li 标签下 a 标签的文本 |
| `@css:.info>p:eq(1)>a@text` | class 为 info 下第 2 个 p 标签的 a 标签文本 |
| `@css:#info@text` | id 为 info 的元素文本 |
| `@css:li:nth-child(1)@text` | 第 1 个 li 的文本 |
| `@css:li:nth-last-child(1)@text` | 倒数第 1 个 li 的文本 |
| `@css:li:gt(2)@text` | 第 3 个 li 后所有 li 的文本 |
| `@css:li:lt(2)@text` | 前 2 个 li 的文本 |
| `@css:[property=og:novel:author]@content` | property 属性为 og:novel:author 的 content 属性 |

### 3. XPath 语法（前缀：// 或 @xpath:）

**格式**：`//路径` 或 `@xpath:路径`

| 规则 | 说明 |
|------|------|
| `//div[@class='xx']//a` | class 为 xx 的 div 标签下的 a 标签 |
| `//*[@id='xxx']//a` | id 为 xxx 下的 a 标签 |
| `//a/@href` | a 标签的 href 属性 |
| `//a/text()` | a 标签的文本 |
| `//li[1]` | 第 1 个 li |
| `//li[last()]` | 最后 1 个 li |
| `//li[position()>2]` | 第 3 个 li 后所有 li |
| `//li[position()<3]` | 前 2 个 li |
| `//a[contains(@href,'xx')]` | href 包含 xx 的 a 标签 |

### 4. JSONPath 语法（前缀：\$. 或 @json:）

**格式**：`\$.路径` 或 `@json:路径`

| 规则 | 说明 |
|------|------|
| `\$.store.book[*]` | store 下所有 book |
| `\$..book[*]` | 所有 book（递归） |
| `\$.store.*` | store 下所有值 |
| `\$..book[2]` | 第 3 本 book |
| `\$..book[-1]` | 最后 1 本 book |
| `\$..book[0,1]` | 前 2 本 book |
| `\$..book[:2]` | 索引 0 到 2 的 book（不包含 2） |
| `\$..book[?(@.price<10)]` | 价格小于 10 的 book |

### 5. 正则表达式

**格式**：`:正则` 或 `规则##正则##替换`

| 写法 | 说明 |
|------|------|
| `:正则表达式` | 返回匹配结果列表 |
| `规则##正则##替换内容` | 对规则结果进行正则替换 |
| `规则##正则##替换内容###` | 将原字符串替换为匹配后的内容 |

**示例**：
- `:book_name.*?"([^"]*)"` - 匹配 book_name 后双引号内的内容
- `tag.a@href##/book/##/read/` - 将 href 中的 /book/ 替换为 /read/
- `##/book/(\\d+)##https://img.xxx.com/cover/\$1.jpg###` - 将 /book/数字 替换为封面 URL

### 6. JavaScript（前缀：<js> 或 @js:）

```javascript
// 方式一：多行
<js>
// JavaScript 代码
result  // 返回处理结果
</js>

// 方式二：单行
@js:result.replace(/\\s/g,'')
```

**在 JS 中可用的变量**：
- `result` - 上一步规则的结果
- `baseUrl` - 当前页面 URL
- `book` - 书籍对象（含 bookUrl, name, author 等）
- `chapter` - 章节对象
- `cookie` - 全局 cookie

**可用的 Java 桥接函数**：
- `java.ajax(url)` - 访问 url 并返回结果
- `java.ajaxAll(urlList)` - 并发访问 url 数组
- `java.base64Encode(str)` / `java.base64Decode(str)`
- `java.md5Encode(str)` / `java.md5Encode16(str)`
- `java.getCookie(url, key)` - 获取 cookie
- `java.post(url, body, headerMap)` / `java.get(url, headerMap)`
- `java.log(msg)` - 打印日志

---

## 二、规则组合与嵌套

### 1. 规则组合

| 符号 | 说明 |
|------|------|
| `规则1\\|\\|规则2\\|\\|规则3` | 依次执行，返回第一个有结果的规则结果 |
| `规则1&&规则2&&规则3` | 依次执行，将所有结果合并返回 |

### 2. 规则嵌套

使用 `{{规则}}` 进行嵌套：

```
{{规则1}}其他内容{{规则2}}
```

**示例**：
```
{{\$.title}}-{{\$.author}}
{{@@tag.a@href}}
```

### 3. 正则替换

**格式**：`规则##正则##替换`

- 默认替换所有匹配项
- 替换内容为空时可省略，即 `规则##正则`
- 支持反向引用：`\$1`、`\$2` 等

---

## 三、URL 参数配置

URL 可以附加 JSON 格式的参数：

```
url,{"method":"POST","body":"key={{key}}&page={{page}}"}
```

| 参数 | 说明 | 示例 |
|------|------|------|
| `method` | 请求方法 | `"POST"` 或 `"GET"` |
| `charset` | 编码 | `"gbk"` 或 `"utf-8"` |
| `webView` | 使用 WebView 加载 | `true` |
| `headers` | 请求头 | `{"User-Agent":"xxx"}` |
| `body` | POST 请求体 | `"key={{key}}"` |
| `type` | body 类型 | `"json"` |
| `js` | 页面加载后执行的 JS | `"document.body.innerHTML"` |
| `retry` | 重试次数 | `3` |
| `webJs` | WebView 执行的 JS | `"getDecode()"` |
| `sourceRegex` | 资源嗅探正则 | `".*\\\\.(mp3\\|mp4).*"` |

---

## 四、变量占位符

| 变量 | 说明 |
|------|------|
| `{{key}}` | 搜索关键字 |
| `{{page}}` | 页码（从 1 开始） |
| `{{baseUrl}}` | 当前页面 URL |
| `{{@@规则}}` | 当前页面规则嵌套 |

---

## 五、标志位

| 标志位 | 说明 |
|--------|------|
| `+` | 目录 URL 前加 `+` 表示从详情页往下解析目录 |
| `-:` | 在规则前加 `-:` 表示倒序 |
''';

  /// BookSource JSON 结构参考
  static const String bookSourceStructure = '''
## BookSource JSON 结构

### 基本信息

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `bookSourceUrl` | String | 是 | 书源 URL，唯一标识 |
| `bookSourceName` | String | 是 | 书源名称 |
| `bookSourceGroup` | String | 否 | 分组 |
| `bookSourceType` | int | 否 | 类型（0 文本，1 音频） |
| `header` | String | 否 | 请求头 JSON |
| `enabled` | bool | 否 | 启用搜索，默认 true |
| `enabledExplore` | bool | 否 | 启用发现，默认 true |

### 搜索规则（ruleSearch）

| 字段 | 说明 |
|------|------|
| `bookList` | 书籍列表规则 |
| `name` | 书名规则 |
| `author` | 作者规则 |
| `kind` | 分类规则 |
| `wordCount` | 字数规则 |
| `lastChapter` | 最新章节规则 |
| `intro` | 简介规则 |
| `coverUrl` | 封面 URL 规则 |
| `bookUrl` | 书籍详情 URL 规则 |

**searchUrl 示例**：
```
/search?q={{key}}&page={{page}}
/modules/article/search.php?searchkey={{key}},{"charset":"gbk"}
```

### 发现规则（ruleExplore）

| 字段 | 说明 |
|------|------|
| `exploreUrl` | 发现 URL，格式：`分类名::url` |
| 其他字段同 ruleSearch |

**exploreUrl 示例**：
```
男生书库::/shuku/0_1_0_0_0_{{page}}_0_0
女生书库::/shuku/0_2_0_0_0_{{page}}_0_0
```

### 详情规则（ruleBookInfo）

| 字段 | 说明 |
|------|------|
| `init` | 详情页初始化规则 |
| `name` | 书名规则 |
| `author` | 作者规则 |
| `kind` | 分类规则 |
| `wordCount` | 字数规则 |
| `lastChapter` | 最新章节规则 |
| `intro` | 简介规则 |
| `coverUrl` | 封面 URL 规则 |
| `tocUrl` | 目录页 URL 规则 |

### 目录规则（ruleToc）

| 字段 | 说明 |
|------|------|
| `chapterList` | 章节列表规则 |
| `chapterName` | 章节名规则 |
| `chapterUrl` | 章节 URL 规则 |
| `isVip` | VIP 标识规则 |
| `isPay` | 付费标识规则 |
| `updateTime` | 更新时间规则 |
| `nextTocUrl` | 下一页目录 URL |

### 正文规则（ruleContent）

| 字段 | 说明 |
|------|------|
| `content` | 正文内容规则 |
| `nextContentUrl` | 下一页正文 URL |
| `webJs` | WebView 执行的 JS |
| `sourceRegex` | 资源嗅探正则（用于音频/视频） |
''';

  /// RssSource JSON 结构参考
  static const String rssSourceStructure = '''
## RssSource JSON 结构

### 基本信息

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `sourceUrl` | String | 是 | 源 URL，唯一标识 |
| `sourceName` | String | 是 | 源名称 |
| `sourceIcon` | String | 否 | 图标 URL |
| `sourceGroup` | String | 否 | 分组 |

### 列表规则

| 字段 | 说明 |
|------|------|
| `ruleArticles` | 文章列表规则（不填则认为是标准 RSS） |
| `ruleNextPage` | 下一页规则 |

### 文章规则

| 字段 | 说明 |
|------|------|
| `ruleTitle` | 标题规则 |
| `rulePubDate` | 时间规则 |
| `ruleDescription` | 描述规则 |
| `ruleImage` | 图片 URL 规则 |
| `ruleLink` | 链接规则（文章唯一标识） |
| `ruleContent` | 内容规则（不填打开网页） |

### RSS 源类型

1. **标准 RSS 源**：只填 sourceName 和 sourceUrl，自动解析
2. **有列表和描述规则**：描述直接显示在列表
3. **有列表无描述规则**：点击后访问链接获取内容
''';

  /// 常见错误和修复建议
  static const Map<String, String> commonErrors = {
    'empty_result': '选择器未匹配任何元素。检查：1) 选择器路径是否正确；2) 页面是否需要 JS 渲染；3) 是否有反爬虫保护',
    'encoding_issue': '页面编码不匹配。在 URL 参数中指定 charset，如：,{"charset":"gbk"}',
    'anti_crawler': '触发反爬虫。尝试：1) 添加 headers；2) 设置 webView:true；3) 降低请求频率',
    'json_parse_error': 'JSON 解析失败。检查返回是否是有效 JSON，或尝试使用正则提取',
    'timeout': '请求超时。尝试：1) 增加超时时间；2) 检查网络；3) 使用 webView',
    'selector_syntax': '选择器语法错误。检查前缀是否正确：@css:、@xpath:、@json: 或 \$.',
    'missing_base_url': 'URL 不完整。确保返回完整 URL 或正确设置 baseUrl',
    'cloudflare': '遇到 Cloudflare 验证。需要：1) 设置 webView:true；2) 可能需要手动验证获取 cookie',
  };

  /// 各页面类型的规则模板
  static const Map<String, Map<String, String>> ruleTemplates = {
    'search': {
      'bookList':
          '@css:.search-list li || @css:.result-item || //div[@class="book-item"]',
      'name':
          '@css:.book-name@text || @css:h3 a@text || //a[@class="name"]/text()',
      'author': '@css:.author@text || @css:.info span:eq(0)@text',
      'coverUrl': '@css:img@src || @css:.cover img@data-src',
      'bookUrl': '@css:a@href || @css:.book-name a@href',
      'intro': '@css:.intro@text || @css:.desc@text',
      'lastChapter': '@css:.latest@text || @css:.update@text',
    },
    'bookInfo': {
      'name': '@css:h1@text || @css:.book-title@text || //h1/text()',
      'author': '@css:.author a@text || @css:[itemprop=author]@text',
      'coverUrl': '@css:.cover img@src || @css:#fmimg img@src',
      'intro': '@css:.intro@text || @css:#intro@text || @css:.description@text',
      'tocUrl': '@css:.read a@href || @css:#list-chapterAll@href',
      'lastChapter': '@css:.newest a@text || @css:.latest@text',
    },
    'toc': {
      'chapterList':
          '@css:#list dd || @css:.chapter-list li || //div[@id="list"]//a',
      'chapterName': '@css:a@text || text()',
      'chapterUrl': '@css:a@href || @href',
      'nextTocUrl': '@css:.next@href || @css:a:contains(下一页)@href',
    },
    'content': {
      'content':
          '@css:#content || @css:.chapter-content || @css:.read-content || //div[@id="content"]',
      'nextContentUrl': '@css:a:contains(下一页)@href || @css:.next@href',
    },
    'rssArticles': {
      'ruleArticles':
          '@css:.article-list li || @css:.news-item || \$.data.list[*]',
      'ruleTitle': '@css:.title@text || @css:h3@text || \$.title',
      'rulePubDate': '@css:.time@text || @css:.date@text || \$.pubDate',
      'ruleImage': '@css:img@src || \$.cover',
      'ruleLink': '@css:a@href || \$.link',
      'ruleDescription': '@css:.desc@text || \$.summary',
    },
  };

  /// 获取完整的系统提示词
  static String getSystemPrompt({bool includeRss = false}) {
    final buffer = StringBuffer();
    buffer.writeln('你是一个专业的 Legado 书源/RSS源规则生成专家。');
    buffer.writeln('你精通各种网页选择器语法，能够分析网页结构并生成准确的规则。');
    buffer.writeln();
    buffer.writeln(fullSyntaxGuide);
    buffer.writeln();
    buffer.writeln(bookSourceStructure);
    if (includeRss) {
      buffer.writeln();
      buffer.writeln(rssSourceStructure);
    }
    return buffer.toString();
  }

  /// 获取特定阶段的提示词
  static String getPhasePrompt(String phase) {
    switch (phase) {
      case 'search':
        return '''
你的任务是生成搜索规则（ruleSearch）。

需要分析搜索结果页面，找出：
1. bookList - 书籍列表的选择器
2. name - 书名的选择器
3. author - 作者的选择器
4. coverUrl - 封面图片 URL 的选择器
5. bookUrl - 书籍详情页 URL 的选择器
6. intro - 简介的选择器（可选）
7. lastChapter - 最新章节的选择器（可选）

常见模板：
${_formatTemplates(ruleTemplates['search']!)}
''';
      case 'bookInfo':
        return '''
你的任务是生成详情页规则（ruleBookInfo）。

需要分析书籍详情页，找出：
1. name - 书名的选择器
2. author - 作者的选择器
3. coverUrl - 封面图片 URL 的选择器
4. intro - 简介的选择器
5. tocUrl - 目录页 URL 的选择器（如果和详情页不同）
6. lastChapter - 最新章节的选择器（可选）

常见模板：
${_formatTemplates(ruleTemplates['bookInfo']!)}
''';
      case 'toc':
        return '''
你的任务是生成目录规则（ruleToc）。

需要分析目录页面，找出：
1. chapterList - 章节列表的选择器
2. chapterName - 章节名的选择器
3. chapterUrl - 章节 URL 的选择器
4. nextTocUrl - 下一页目录的选择器（如果有分页）

注意：
- 如果目录有正序/倒序，可以使用 -: 前缀表示倒序
- 如果目录在详情页内，tocUrl 可以留空

常见模板：
${_formatTemplates(ruleTemplates['toc']!)}
''';
      case 'content':
        return '''
你的任务是生成正文规则（ruleContent）。

需要分析正文页面，找出：
1. content - 正文内容的选择器
2. nextContentUrl - 下一页正文的选择器（如果有分页）

注意：
- 正文选择器应该只选中正文区域，排除广告和导航
- 如果页面需要 JS 渲染，需要设置 webView:true
- 可以使用正则替换去除广告文字

常见模板：
${_formatTemplates(ruleTemplates['content']!)}
''';
      case 'rssArticles':
        return '''
你的任务是生成 RSS 文章列表规则。

需要分析文章列表页面，找出：
1. ruleArticles - 文章列表的选择器
2. ruleTitle - 标题的选择器
3. rulePubDate - 发布时间的选择器（可选）
4. ruleImage - 图片 URL 的选择器（可选）
5. ruleLink - 文章链接的选择器
6. ruleDescription - 描述的选择器（可选）
7. ruleNextPage - 下一页的选择器（可选）

常见模板：
${_formatTemplates(ruleTemplates['rssArticles']!)}
''';
      default:
        return '';
    }
  }

  static String _formatTemplates(Map<String, String> templates) {
    return templates.entries.map((e) => '- ${e.key}: ${e.value}').join('\n');
  }

  /// 获取错误修复建议
  static String getFixSuggestion(String errorType) {
    return commonErrors[errorType] ?? '未知错误，请检查规则语法和页面结构';
  }
}
