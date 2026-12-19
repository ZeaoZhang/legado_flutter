# Booksource 18 规则解析测试报告

## 测试概览

| 指标 | 结果 |
|------|------|
| 总测试数 | 107 |
| 通过测试 | 107 |
| 失败测试 | 0 |
| 通过率 | 100% |
| 执行时间 | ~2 秒 |
| 离线测试 | ✅ 完全支持 |

## 书源测试覆盖

### 已完成测试的书源 (10/18)

| 书源 ID | 名称 | 规则类型 | Fixture 状态 | 测试数 | 状态 |
|---------|------|----------|--------------|--------|------|
| biquge_xin | 笔趣阁 | CSS | ✅ 完整 | 6 | ✅ 通过 |
| qbtr | 全本同人 | CSS | ✅ 完整 | 4 | ✅ 通过 |
| tongrenquan | 同人圈网 | CSS | ✅ 完整 | 4 | ✅ 通过 |
| ciyuanji | 次元姬 | CSS | ✅ 完整 | 4 | ✅ 通过 |
| dingding | 丁丁小说 | JSONPath | ✅ 完整 | 6 | ✅ 通过 |
| 69shuba | 69书吧 | JS + CSS | ✅ 完整 | 27 | ✅ 通过 |
| huanxiangji | 幻想姬网 | JS + CSS | ✅ 完整 | 17 | ✅ 通过 |
| xbiquta | 新笔趣塔 | JS + CSS | ✅ 完整 | 13 | ✅ 通过 |
| sfacg | SF轻小说 | CSS | ✅ 完整 | 18 | ✅ 通过 |
| zongheng | 纵横中文网 | JSON + JS | ✅ 完整 | 16 | ✅ 通过 |

### 待测试书源 (8/18)

| 书源 ID | 名称 | 状态 | 原因 |
|---------|------|------|------|
| 69shuba_main | 69书吧[主] | ⏸️ 暂停 | Cloudflare Turnstile 验证 |
| huanxiangxs | 幻想小说网 | ⏳ 待处理 | WebView 必需 |
| 22biqu | 笔趣阁 | ⏳ 待处理 | VAR 规则 |
| rcyxsw | 二次小说 | ⏳ 待处理 | VAR + WebView |
| ciweimao | 刺猬猫 | ⏳ 待处理 | 需登录 |
| fanqie | 番茄小说 | ⏸️ 暂停 | 需要注册密钥 |
| qidian | 起点中文网 | ⏳ 待处理 | 可能有反爬 |
| trxs | 同人小说 | ❌ 失效 | 网站返回 404 |

## 规则类型覆盖率

| 规则类型 | 测试书源数 | 覆盖情况 | 备注 |
|----------|-----------|----------|------|
| CSS 选择器 | 9 | ✅ 完整覆盖 | 全部书源都包含 CSS 规则 |
| JSONPath | 2 | ✅ 已覆盖 | dingding, zongheng |
| JavaScript | 5 | ✅ 已覆盖 | 69shuba, huanxiangji, xbiquta, zongheng, dingding |
| WebView | 0 | ⚠️ 待添加 | 需要特殊处理 |
| @put/@get 变量 | 0 | ⚠️ 待添加 | 需要 22biqu, rcyxsw 测试 |

## 测试详情

### 1. 69shuba (69书吧) - JS + CSS 规则 (27 测试)
**搜索结果解析**
- ✅ bookList 规则 - CSS 选择器部分 (.content@dl)
- ✅ 书名规则 (a@title)
- ✅ 作者规则 (dd@a@text)
- ✅ 书籍链接规则 (a@href)
- ✅ 封面规则 - og:image meta 标签
- ✅ 简介规则

**书籍详情解析**
- ✅ 书名规则 (h1@text)
- ✅ 作者规则 (.bookdes@p@text)
- ✅ 封面规则 ([property="og:image"]@content)
- ✅ 简介规则 (.novel-intro@text)
- ✅ 目录链接规则 (.morechapter@a@href)

**章节列表解析**
- ✅ chapterList 规则 (.all@ul@li)
- ✅ 章节名称规则 (a@title)
- ✅ 章节链接 JS 提取规则 (从 onclick 提取)
- ✅ 下一页规则

**章节内容解析**
- ✅ 正文规则 (.chapter-content@html)
- ✅ 下一章规则

**JS 规则测试**
- ✅ java.t2s 繁简转换测试

### 2. huanxiangji (幻想姬网) - JS + CSS 规则 (17 测试)
**搜索结果解析**
- ✅ bookList 规则 (.txt-list-row5@li!0)
- ✅ 书名规则 (a.0@text)
- ✅ 作者规则 (.s4@text)
- ✅ 书籍链接规则 (a.0@href)
- ✅ 封面 URL JS 规则
- ✅ 分类规则 (.s1,.s5@text)
- ✅ 最新章节规则 (a.1@text)

**书籍详情解析**
- ✅ 书名规则 (.top@h1@text)
- ✅ 作者规则 (.info@p.0@text)
- ✅ 封面规则 (.imgbox@img@src)
- ✅ 简介规则 (.desc@html)
- ✅ 章节列表规则 (id.section-list@li@a)
- ✅ 最新章节规则

**章节内容解析**
- ✅ 正文规则 (id.content@html)

### 3. xbiquta (新笔趣塔) - JS + CSS 规则 (13 测试)
**搜索结果解析**
- ✅ bookList 规则 (class.grid@tag.tr!0)
- ✅ 书名规则 (tag.td.0@tag.a@text)
- ✅ 作者规则 (tag.td.2@text)
- ✅ 书籍链接规则 (tag.td.0@tag.a@href)
- ✅ 封面 URL JS 规则
- ✅ 最新章节规则 (tag.td.1@tag.a@text)
- ✅ 字数规则 (tag.td.3@text)

**书籍详情解析**
- ✅ 书名规则 (id.info@tag.h1@text)
- ✅ 作者规则
- ✅ 封面规则 (id.fmimg@img@src)
- ✅ 简介规则 (id.intro@text)
- ✅ 最新章节规则
- ✅ 章节列表规则 (id.list@tag.dd)

**章节内容解析**
- ✅ 正文规则 (id.content@html)

### 4. sfacg (SF轻小说) - CSS 规则 (18 测试)
**搜索结果解析**
- ✅ bookList 规则 (tbody ul)
- ✅ 书名规则 (a@text)
- ✅ 作者规则 - 从综合信息提取 (正则)
- ✅ 封面 URL 规则 (img@src)
- ✅ 书籍链接规则 (a@href)
- ✅ 简介规则 - 从综合信息提取 (正则)

**书籍详情解析**
- ✅ 书名规则 (.title span.0@text)
- ✅ 作者规则 (.author-name@text)
- ✅ 封面规则 (.summary-pic img@src)
- ✅ 简介规则 (.tag-list + .introduce)
- ✅ 最新章节规则 (.chapter-title a@text)
- ✅ 目录链接规则 (#BasicOperation a.0@href)
- ✅ 分类和字数规则

**章节目录解析**
- ✅ 章节列表规则 (.catalog-list li a)
- ✅ 章节名称规则 (textNodes 过滤)
- ✅ 章节链接规则 (href)
- ✅ VIP 章节检测 (.icn_vip@text)

**章节内容解析**
- ✅ 正文规则 (#ChapterBody@html)
- ✅ 正文包含完整段落

### 5. zongheng (纵横中文网) - JSON + CSS 规则 (16 测试)
**搜索结果解析 (JSON API)**
- ✅ JSON 数据结构
- ✅ bookList JSONPath 规则 (data.datas.list)
- ✅ 书名规则 - 去除 HTML 高亮
- ✅ 作者规则 (authorName)
- ✅ 封面 URL 规则 (coverUrl 拼接)
- ✅ 书籍 ID 用于构造详情 URL
- ✅ 简介规则 (description)
- ✅ 字数规则 (totalWord)
- ✅ 连载状态 JS 处理

**章节目录解析 (JSON API)**
- ✅ JSON 数据结构
- ✅ 章节列表 JSONPath 规则
- ✅ 章节名称规则 (chapterName)
- ✅ 章节 URL 构造规则
- ✅ VIP 章节检测 (level)
- ✅ 更新时间和字数规则

**章节内容解析 (HTML)**
- ✅ 正文规则 (.content@p@text)
- ✅ 正文文本提取

### 6. biquge_xin (笔趣阁) - CSS 规则 (6 测试)
- ✅ 搜索结果解析 - bookList 规则
- ✅ 搜索结果解析 - 书名规则
- ✅ 搜索结果解析 - 作者规则
- ✅ 书籍详情解析 - 书名规则
- ✅ 书籍详情解析 - 作者规则
- ✅ 章节内容解析 - 正文规则

### 7. qbtr (全本同人) - CSS 规则 (4 测试)
- ✅ 搜索结果解析 - bookList 规则
- ✅ 搜索结果解析 - 书名规则
- ✅ 章节列表解析 - chapterList 规则
- ✅ 章节内容解析 - 正文规则

### 8. tongrenquan (同人圈网) - CSS 规则 (4 测试)
- ✅ 搜索结果解析 - bookList 规则
- ✅ 书籍详情解析 - 封面规则
- ✅ 书籍详情解析 - 简介规则
- ✅ 章节内容解析 - 正文规则

### 9. ciyuanji (次元姬) - CSS 规则 (4 测试)
- ✅ 搜索结果解析 - bookList 规则
- ✅ 书籍详情解析 - 书名规则
- ✅ 章节列表解析 - chapterList 规则
- ✅ 章节内容解析 - 正文规则

### 10. dingding (丁丁小说) - JSONPath 规则 (6 测试)
- ✅ 搜索结果解析 - JSON 数据结构
- ✅ 搜索结果解析 - 书名规则 ($.novelName)
- ✅ 搜索结果解析 - 作者规则 ($.authorName)
- ✅ 书籍详情解析 - JSON 数据结构
- ✅ 章节列表解析 - JSON 数据结构 ($.data.list)
- ✅ 章节内容解析 - JSON 数据结构 ($.content)

## 已验证的规则语法

### CSS 选择器语法
- `class.xxx` / `.xxx` - 类选择器
- `tag.xxx.n` - 标签选择器带索引
- `id.xxx` / `#xxx` - ID 选择器
- `@text` / `@html` - 文本/HTML 提取
- `@href` / `@src` / `@content` - 属性提取
- `[attr="value"]` - 属性选择器
- `!n` - 排除索引语法
- `.parent@child` - 链式选择器

### JSONPath 语法
- `$.data` / `$.data.list` - 属性访问
- `[*]` - 数组遍历
- 嵌套对象访问

### JavaScript 规则
- `<js>...</js>` 块级 JS
- `@js:` 内联 JS
- `java.ajax()` / `java.get()` / `java.post()` - 网络请求
- `java.t2s()` - 繁简转换
- 正则表达式匹配和替换
- 字符串拼接和模板

### 正则表达式
- `##pattern##replacement` - 替换语法
- `##pattern` - 匹配提取

## 测试基础设施

### Mock 网络服务
- `MockNetworkService` - 支持 URL 模式匹配的 mock 响应
- `JsTestHelper` - 封装 JS 引擎初始化和测试辅助
- 从 fixture 文件加载 mock 配置

### Fixture 结构
```
test/fixtures/book_sources/
├── 69shuba/
│   ├── mock_config.json
│   ├── search.html
│   ├── bookinfo.html
│   ├── chapters.html
│   └── content.html
├── huanxiangji/
│   ├── mock_config.json
│   ├── search.html
│   ├── bookinfo.html
│   └── content.html
├── sfacg/
│   ├── mock_config.json
│   ├── search.html
│   ├── bookinfo.html
│   ├── chapters.html
│   └── content.html
├── xbiquta/
│   ├── mock_config.json
│   ├── search.html
│   ├── bookinfo.html
│   └── content.html
└── zongheng/
    ├── mock_config.json
    ├── search.json
    ├── chapters.json
    └── content.html
```

## 执行测试

```bash
cd legado_ios

# 运行所有 booksource_18 测试
flutter test test/integration/booksource_18/

# 运行特定书源测试
flutter test test/integration/booksource_18/69shuba_js_test.dart
flutter test test/integration/booksource_18/zongheng_test.dart

# 运行 JS 测试辅助工具测试
flutter test test/helpers/js_test_helper_test.dart
```

## 后续计划

1. **WebView 规则测试** - 为 huanxiangxs、rcyxsw 添加 WebView mock
2. **VAR 规则测试** - 为 22biqu、rcyxsw 添加 @put/@get 变量测试
3. **更多书源覆盖** - 逐步添加 ciweimao、qidian 等书源

---
生成时间: 2024-12-02
测试框架: Flutter Test + JsTestHelper + MockNetworkService
