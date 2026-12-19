# Legado 书源规则说明

> 更新时间：2020-03-06
> 提取自：`example/booksource_rule.html`

---

## 目录

- [1. 概况](#1-概况)
- [2. 语法说明](#2-语法说明)
  - [2.1 JSOUP（默认）](#21-jsoup默认)
  - [2.2 CSS](#22-css)
  - [2.3 XPath](#23-xpath)
  - [2.4 JSONPath](#24-jsonpath)
  - [2.5 正则表达式](#25-正则表达式)
  - [2.6 JavaScript](#26-javascript)
- [3. Legado特殊规则](#3-legado特殊规则)
  - [3.1 规则替换](#31-规则替换)
  - [3.2 规则组合](#32-规则组合)
  - [3.3 规则嵌套](#33-规则嵌套)
  - [3.4 标志位](#34-标志位)
  - [3.5 常用符号](#35-常用符号)
- [4. JavaScript相关](#4-javascript相关)
  - [4.1 可使用的函数](#41-可使用的函数)
  - [4.2 可使用的变量](#42-可使用的变量)
- [5. URL相关](#5-url相关)
  - [5.1 可用参数](#51-可用参数)
- [6. 书源基本](#6-书源基本)
- [7. 搜索规则](#7-搜索规则)
- [8. 发现规则](#8-发现规则)
- [9. 详情规则](#9-详情规则)
- [10. 目录规则](#10-目录规则)
- [11. 正文规则](#11-正文规则)
- [12. book对象属性](#12-book对象属性)
- [13. chapter对象属性](#13-chapter对象属性)
- [14. 补充说明](#14-补充说明)
- [15. 附录：书源示例](#15-附录书源示例)

---

## 1. 概况

书源规则由以下几部分组成：

1. 语法说明
2. Legado的特殊规则
3. 解析JS相关
4. URL相关
5. 规则说明
6. 补充说明

---

## 2. 语法说明

### 2.1 JSOUP（默认）

**JSOUP是默认解析方式**，不需要添加前缀。

格式：`标签名.class名@属性名`

常用用法：

| 规则 | 说明 |
|------|------|
| `class.xxx@href` | 获取class名为xxx元素的href属性 |
| `tag.div.odd@text` | 获取div标签且class=odd的文本 |
| `id.xxx@src` | 获取id为xxx元素的src属性 |
| `tag.a@text` | 获取a标签的文本 |
| `tag.a@href` | 获取a标签的href链接 |
| `tag.img@src` | 获取img标签的src属性 |
| `children.0` | 获取第1个子元素 |
| `children.-1` | 获取最后1个子元素 |

### 2.2 CSS

以 `@css:` 开头

格式：`@css:选择器@属性`

常用用法：

| 规则 | 说明 |
|------|------|
| `@css:li.xx>a@text` | class名为xx的li标签下a标签的文本 |
| `@css:.info>p:eq(1)>a@text` | class为info下第2个p标签的a标签文本 |
| `@css:#info@text` | id为info的元素文本 |
| `@css:li:nth-child(1)@text` | 第1个li的文本 |
| `@css:li:nth-last-child(1)@text` | 倒数第1个li的文本 |
| `@css:li:gt(2)@text` | 第3个li后所有li的文本 |
| `@css:li:lt(2)@text` | 前2个li的文本 |
| `@css:[property=og:novel:author]@content` | property属性为og:novel:author的content属性 |

### 2.3 XPath

以 `//` 或 `@XPath:` 开头

常用用法：

| 规则 | 说明 |
|------|------|
| `//div[@class='xx']//a` | class为xx的div标签下的a标签 |
| `//*[@id='xxx']//a` | id为xxx下的a标签 |
| `//a/@href` | a标签的href属性 |
| `//a/text()` | a标签的文本 |
| `//li[1]` | 第1个li |
| `//li[last()]` | 最后1个li |
| `//li[position()>2]` | 第3个li后所有li |
| `//li[position()<3]` | 前2个li |
| `//a[contains(@href,'xx')]` | href包含xx的a标签 |

### 2.4 JSONPath

以 `$.` 或 `@json:` 开头

常用用法：

| 规则 | 说明 |
|------|------|
| `$.store.book[*]` | store下所有book |
| `$..book[*]` | 所有book |
| `$.store.*` | store下所有值 |
| `$..book[2]` | 第3本book |
| `$..book[-1]` | 最后1本book |
| `$..book[0,1]` | 前2本book |
| `$..book[:2]` | 索引0到2的book（不包含2） |
| `$..book[?(@.price<10)]` | 价格小于10的book |

### 2.5 正则表达式

以 `:` 开头或以 `##` 分隔

| 写法 | 说明 |
|------|------|
| `:正则表达式` | 返回匹配结果列表 |
| `规则##正则##替换内容` | 对规则结果进行正则替换 |
| `规则##正则##替换内容###` | 将原字符串替换为匹配后的内容 |

**示例**：
- `:book_name.*?\"([^\"]*)`：匹配book_name后双引号内的内容
- `tag.a@href##/book/##/read/`：将href中的/book/替换为/read/
- `##/book/(\\d+)##https://img.xxx.com/cover/$1.jpg###`：将/book/数字替换为封面URL

### 2.6 JavaScript

以 `<js>` 开头或以 `@js:` 开头

```javascript
// 方式一
<js>
// JavaScript代码
</js>

// 方式二
@js:JavaScript代码
```

在JS中可以使用 `result` 变量获取前面规则的结果。

**示例**：
```javascript
@js:result.replace(/\s/g,'')
```

---

## 3. Legado特殊规则

### 3.1 规则替换

格式：`规则##正则##替换内容`

- 默认替换所有匹配项
- 替换内容为空时可省略，即 `规则##正则`
- 支持反向引用：`$1`、`$2` 等

### 3.2 规则组合

多个规则用 `||` 或 `&&` 连接：

| 符号 | 说明 |
|------|------|
| `规则1||规则2||规则3` | 依次执行，返回第一个有结果的规则结果 |
| `规则1&&规则2&&规则3` | 依次执行，将所有结果合并返回 |

### 3.3 规则嵌套

使用 `{{规则}}` 进行嵌套：

```
{{规则1}}其他内容{{规则2}}
```

**示例**：
```
{{$.title}}-{{$.author}}
```

还可以使用 `{{@@规则}}` 格式，`@@` 后的规则需要是当前页面的规则。

### 3.4 标志位

| 标志位 | 说明 |
|--------|------|
| `+` | 目录URL前加 `+` 表示从详情页往下解析目录 |
| `-` | 在目录规则前加 `-:` 表示倒序 |
| `++` | 调试时在URL前加 `++` 表示从目录页开始调试 |
| `--` | 调试时在URL前加 `--` 表示从正文页开始调试 |

### 3.5 常用符号

| 符号 | 说明 |
|------|------|
| `@` | 用于连接JSOUP和属性 |
| `@css:` | CSS选择器前缀 |
| `@XPath:` | XPath前缀（也可用 `//` 开头） |
| `@json:` | JSONPath前缀（也可用 `$.` 开头） |
| `@js:` | JavaScript前缀 |
| `##` | 正则替换分隔符 |
| `{{}}` | 规则嵌套 |
| `&&` | 合并多规则结果 |
| `||` | 多规则依次尝试 |
| `{{page}}` | 页码占位符 |
| `{{key}}` | 搜索关键字占位符 |
| `{$.字段}` | JSONPath内嵌 |

---

## 4. JavaScript相关

### 4.1 可使用的函数

| 函数 | 说明 |
|------|------|
| `java.ajax(url)` | 访问url并返回结果 |
| `java.ajaxAll(urlList)` | 并发访问url数组并返回结果数组 |
| `java.base64Encode(str)` | base64编码 |
| `java.base64Decode(str)` | base64解码 |
| `java.md5Encode(str)` | md5编码 |
| `java.md5Encode16(str)` | 16位md5编码 |
| `java.getCookie(url, key)` | 获取cookie（key为空获取全部） |
| `java.post(url, body, headerMap)` | POST请求 |
| `java.get(url, headerMap)` | GET请求 |
| `java.put(urlStr, body, headerMap)` | PUT请求 |
| `java.log(msg)` | 打印日志 |
| `java.formatHtml(html)` | 格式化HTML |
| `java.setContent(content)` | 设置正文内容 |
| `java.startBrowser(url, jsStr)` | 启动浏览器并执行JS |
| `java.startBrowserAwait(url, jsStr)` | 启动浏览器并等待执行完成 |
| `java.cacheFile(url, saveTime)` | 缓存文件 |

### 4.2 可使用的变量

| 变量 | 说明 |
|------|------|
| `baseUrl` | 当前页面URL |
| `result` | 上一步规则的结果 |
| `book` | 书籍对象 |
| `cookie` | 全局cookie |
| `cache` | 缓存对象 |
| `chapter` | 章节对象 |
| `title` | 章节标题 |
| `src` | 图片URL |

---

## 5. URL相关

### 5.1 可用参数

URL可以附加JSON格式的参数：

```
url,{"method":"POST","body":"key={{key}}&page={{page}}"}
```

| 参数 | 说明 | 示例 |
|------|------|------|
| `method` | 请求方法 | `"POST"` 或 `"GET"` |
| `charset` | 编码 | `"gbk"` 或 `"utf-8"` |
| `webView` | 使用WebView加载 | `true` 或 `false` |
| `headers` | 请求头 | `{"User-Agent":"xxx"}` |
| `body` | POST请求体 | `"key={{key}}"` |
| `type` | body类型 | `"json"` |
| `js` | 页面加载后执行的JS | `"document.body.innerHTML"` |
| `retry` | 重试次数 | `3` |
| `webJs` | WebView执行的JS | `"getDecode()"` |
| `sourceRegex` | 资源嗅探正则 | `".*\\.(mp3|mp4).*"` |

**示例**：
```json
{
  "method": "POST",
  "charset": "gbk",
  "body": "page={{page}}&key={{key}}"
}
```

---

## 6. 书源基本

| 字段 | 说明 | 是否必填 |
|------|------|----------|
| `bookSourceUrl` | 书源URL，唯一标识 | 必填 |
| `bookSourceName` | 书源名称 | 必填 |
| `bookSourceGroup` | 分组 | 可不填 |
| `bookSourceType` | 类型（0文本，1音频） | 默认0 |
| `bookUrlPattern` | 书籍URL正则 | 可不填 |
| `loginUrl` | 登录URL | 可不填 |
| `header` | 请求头 | 可不填 |
| `enabled` | 启用搜索 | 默认true |
| `enabledExplore` | 启用发现 | 默认true |
| `customOrder` | 自定义排序 | 可不填 |
| `lastUpdateTime` | 最后更新时间 | 自动更新 |
| `weight` | 权重 | 默认0 |

---

## 7. 搜索规则

| 字段 | 说明 |
|------|------|
| `searchUrl` | 搜索URL，支持 `{{key}}` 和 `{{page}}` |
| `bookList` | 书籍列表规则 |
| `name` | 书名规则 |
| `author` | 作者规则 |
| `kind` | 分类规则 |
| `wordCount` | 字数规则 |
| `lastChapter` | 最新章节规则 |
| `intro` | 简介规则 |
| `coverUrl` | 封面URL规则 |
| `bookUrl` | 书籍详情URL规则 |

---

## 8. 发现规则

| 字段 | 说明 |
|------|------|
| `exploreUrl` | 发现URL，格式：`分类名::url` |
| `bookList` | 书籍列表规则 |
| `name` | 书名规则 |
| `author` | 作者规则 |
| `kind` | 分类规则 |
| `wordCount` | 字数规则 |
| `lastChapter` | 最新章节规则 |
| `intro` | 简介规则 |
| `coverUrl` | 封面URL规则 |
| `bookUrl` | 书籍详情URL规则 |

**发现URL示例**：
```
男生书库::/shuku/0_1_0_0_0_{{page}}_0_0
男频连载::/shuku/0_2_0_0_0_{{page}}_0_0
```

---

## 9. 详情规则

| 字段 | 说明 |
|------|------|
| `init` | 详情页初始化 |
| `name` | 书名规则 |
| `author` | 作者规则 |
| `kind` | 分类规则 |
| `wordCount` | 字数规则 |
| `lastChapter` | 最新章节规则 |
| `intro` | 简介规则 |
| `coverUrl` | 封面URL规则 |
| `tocUrl` | 目录页URL规则 |
| `canReName` | 是否允许修改书名 |

---

## 10. 目录规则

| 字段 | 说明 |
|------|------|
| `chapterList` | 章节列表规则 |
| `chapterName` | 章节名规则 |
| `chapterUrl` | 章节URL规则 |
| `isVip` | VIP标识规则 |
| `isPay` | 付费标识规则 |
| `updateTime` | 更新时间规则 |
| `nextTocUrl` | 下一页目录URL |

---

## 11. 正文规则

| 字段 | 说明 |
|------|------|
| `content` | 正文内容规则 |
| `nextContentUrl` | 下一页正文URL |
| `webJs` | WebView执行的JS |
| `sourceRegex` | 资源嗅探正则（用于音频/视频） |

---

## 12. book对象属性

在JavaScript中可以通过 `book` 变量访问：

| 属性 | 说明 |
|------|------|
| `book.bookUrl` | 书籍URL |
| `book.tocUrl` | 目录URL |
| `book.origin` | 书源URL |
| `book.originName` | 书源名称 |
| `book.name` | 书名 |
| `book.author` | 作者 |
| `book.kind` | 分类 |
| `book.customTag` | 自定义标签 |
| `book.coverUrl` | 封面URL |
| `book.intro` | 简介 |
| `book.latestChapterTitle` | 最新章节标题 |
| `book.wordCount` | 字数 |
| `book.durChapterTitle` | 当前章节标题 |
| `book.durChapterIndex` | 当前章节索引 |
| `book.durChapterPos` | 当前阅读位置 |
| `book.group` | 分组 |
| `book.order` | 排序 |
| `book.variable` | 变量（可存储登录信息等） |

---

## 13. chapter对象属性

在JavaScript中可以通过 `chapter` 变量访问：

| 属性 | 说明 |
|------|------|
| `chapter.url` | 章节URL |
| `chapter.title` | 章节标题 |
| `chapter.baseUrl` | 基础URL |
| `chapter.bookUrl` | 书籍URL |
| `chapter.index` | 章节索引 |
| `chapter.resourceUrl` | 资源URL（音频/视频） |
| `chapter.tag` | 标签 |
| `chapter.start` | 开始位置 |
| `chapter.end` | 结束位置 |
| `chapter.variable` | 变量 |

---

## 14. 补充说明

### 14.1 显示JS报错信息

```javascript
(function(result){
    try{
        // 处理result
        // ...
        // 当返回结果为字符串时
        return result;
        // 当返回结果为列表时
        return list;
    }
    catch(e){
        // 当返回结果为字符串时
        return ""+e;
        // 当返回结果为列表时
        return [""+e];  // 列表对应名称处填<js>""+result</js>查看
    }
})(result);
```

### 14.2 调试功能

| 调试类型 | 输入示例 |
|----------|----------|
| 调试搜索 | `系统` |
| 调试发现 | `月票榜::https://www.qidian.com/rank/yuepiao?page={{page}}` |
| 调试详情页 | `https://m.qidian.com/book/1015609210` |
| 调试目录页 | `++https://www.zhaishuyuan.com/read/30394` |
| 调试正文页 | `--https://www.zhaishuyuan.com/chapter/30394/20940996` |

### 14.3 WebView使用技巧

- 章节链接后加 `,{"webView":true}` 可使用WebView加载
- 正确写法：`tag.a@href##$##{"webView":true}`
- 或：`{{@@tag.a@href}},{"webView":true}`
- 或：`tag.a@href@js:result+',{"webView":true}'`

### 14.4 资源嗅探

用于获取音频/视频资源：

1. 章节链接加 `,{"webView":true}`
2. 在浏览器中获取资源链接正则
3. `sourceRegex` 填写：`.*\.(mp3|mp4).*`
4. 正文填写：`<js>result</js>`

### 14.5 注意事项

- 使用 `JSON.stringify()` 时，需确保JSON对象的value都是String类型

---

## 15. 附录：书源示例

### 示例一：CSS + 正则

```json
{
  "bookSourceComment": "",
  "bookSourceGroup": "CSS; 正则",
  "bookSourceName": "小说2016",
  "bookSourceType": 0,
  "bookSourceUrl": "https://www.xiaoshuo2016.com",
  "enabled": true,
  "enabledExplore": false,
  "ruleBookInfo": {
    "author": "##:author\"[^\"]+\"([^\"]*)##$1###",
    "coverUrl": "##og:image\"[^\"]+\"([^\"]*)##$1###",
    "intro": "##:description\"[^\"]+\"([\\w\\W]*?)\"/##$1###",
    "kind": "##:category\"[^\"]+\"([^\"]*)##$1###",
    "lastChapter": "##_chapter_name\"[^\"]+\"([^\"]*)##$1###",
    "name": "##:book_name\"[^\"]+\"([^\"]*)##$1###"
  },
  "ruleContent": {
    "content": "@css:.articleDiv p@textNodes##搜索.*手机访问|一秒记住.*|.*阅读下载"
  },
  "ruleSearch": {
    "author": "@css:p:eq(2)>a@text",
    "bookList": "@css:li.clearfix",
    "bookUrl": "@css:.name>a@href",
    "coverUrl": "@css:img@src",
    "name": "@css:.name@text"
  },
  "ruleToc": {
    "chapterList": "-:<li><a[^\"]+\"([^\"]*)\">[^<]*)",
    "chapterName": "$2",
    "chapterUrl": "$1"
  },
  "searchUrl": "/modules/article/search.php?searchkey={{key}}&submit=&page={{page}},{\"charset\":\"gbk\"}"
}
```

### 示例二：XPath + 正则

```json
{
  "bookSourceGroup": "XPath; 正则",
  "bookSourceName": "采墨阁手机版",
  "bookSourceType": 0,
  "bookSourceUrl": "https://m.caimoge.com",
  "enabled": true,
  "ruleBookInfo": {
    "author": "//*[@property=\"og:novel:author\"]/@content",
    "coverUrl": "//*[@property=\"og:image\"]/@content",
    "intro": "//*[@property=\"og:description\"]/@content",
    "kind": "//*[@property=\"og:novel:category\"]/@content",
    "lastChapter": "//*[@id=\"newlist\"]//li[1]/a/text()",
    "name": "//*[@property=\"og:novel:book_name\"]/@content",
    "tocUrl": "//a[text()=\"阅读\"]/@href"
  },
  "ruleContent": {
    "content": "//*[@id=\"content\"]"
  },
  "ruleSearch": {
    "author": "//dd[2]/text()",
    "bookList": "//*[@id=\"sitebox\"]/dl",
    "bookUrl": "//dt/a/@href",
    "coverUrl": "//img/@src",
    "name": "//h3/a/text()"
  },
  "ruleToc": {
    "chapterList": ":href=\"(/read[^\"]*html)\">([^<]*)",
    "chapterName": "$2",
    "chapterUrl": "$1",
    "nextTocUrl": "//*[@id=\"pagelist\"]/*[position()>1]/@value"
  },
  "searchUrl": "/search.html,{\"method\":\"POST\",\"body\":\"searchkey={{key}}\"}"
}
```

### 示例三：JSONPath

```json
{
  "bookSourceGroup": "JSon",
  "bookSourceName": "猎鹰小说网",
  "bookSourceType": 0,
  "bookSourceUrl": "http://api.book.lieying.cn",
  "enabled": true,
  "header": "{\"User-Agent\":\"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_10_5)\"}",
  "ruleContent": {
    "content": "$.chapter.body"
  },
  "ruleSearch": {
    "author": "$.author",
    "bookList": "$..books[*]",
    "bookUrl": "/Book/getChapterListByBookId?bookId={$._id}",
    "coverUrl": "$.cover",
    "intro": "$.shortIntro",
    "kind": "$.minorCate",
    "lastChapter": "$.lastChapter",
    "name": "$.title"
  },
  "ruleToc": {
    "chapterList": "$.chapterInfo.chapters.[*]",
    "chapterName": "$.title",
    "chapterUrl": "$.link"
  },
  "searchUrl": "/Book/search?query={{key}}&start={{(page-1)*20}}&limit=40"
}
```

### 示例四：WebView + webJs

```json
{
  "bookSourceGroup": "阅读3.0书源合集",
  "bookSourceName": "🔥斋书苑",
  "bookSourceType": 0,
  "bookSourceUrl": "https://www.zhaishuyuan.com",
  "enabled": false,
  "ruleContent": {
    "content": "all",
    "webJs": "getDecode();$('#content').html();"
  },
  "ruleToc": {
    "chapterList": ":href=\"(/chapter/[^\"]*)\"[^>]*>([^<]*)</a>([^<]*)",
    "chapterName": "$2",
    "chapterUrl": "$1,{\"webView\":true}",
    "nextTocUrl": "//strong/following-sibling::a/@href",
    "updateTime": "$3"
  },
  "searchUrl": "/search/,{\"charset\":\"gbk\",\"method\":\"POST\",\"body\":\"page={{page}}&key={{key}}\"}"
}
```

---

> 本文档整理自 Legado 官方规则说明，供 Flutter 版本开发参考。
