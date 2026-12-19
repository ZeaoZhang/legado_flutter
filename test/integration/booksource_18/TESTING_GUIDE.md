# Booksource 18 测试指南

本指南介绍如何为书源添加离线测试，包括创建 mock fixture、编写测试用例和调试测试失败。

## 目录

1. [测试架构概述](#测试架构概述)
2. [添加新书源测试](#添加新书源测试)
3. [创建 Mock Fixture](#创建-mock-fixture)
4. [编写测试用例](#编写测试用例)
5. [调试测试失败](#调试测试失败)
6. [最佳实践](#最佳实践)

---

## 测试架构概述

### 核心组件

```
test/
├── mocks/
│   └── mock_network_service.dart    # Mock 网络服务
├── helpers/
│   └── js_test_helper.dart          # JS 测试辅助工具
├── fixtures/
│   └── book_sources/                # HTML/JSON fixture 文件
│       └── {source_name}/
│           ├── mock_config.json     # URL 映射配置
│           ├── search.html          # 搜索结果页面
│           ├── bookinfo.html        # 书籍详情页面
│           ├── chapters.html        # 章节列表页面
│           └── content.html         # 章节内容页面
└── integration/
    └── booksource_18/
        ├── {source_name}_test.dart  # 书源测试文件
        ├── fixtures/                # CSS/JSONPath fixture
        │   └── source_status.json   # 书源状态配置
        └── RESULTS.md               # 测试报告
```

### 工作原理

1. **MockNetworkService**: 拦截网络请求，根据 URL 模式返回预设的 fixture 内容
2. **JsTestHelper**: 封装 JS 引擎初始化，注入 mock 网络服务
3. **Fixture 文件**: 预先保存的 HTML/JSON 响应，用于离线测试

---

## 添加新书源测试

### 步骤 1: 分析书源规则

首先查看书源的规则类型：

```json
// example/booksource_18.json
{
  "bookSourceName": "69书吧",
  "bookSourceUrl": "https://www.liujiushuba.com/",
  "ruleSearch": {
    "bookList": ".content@dl",
    "name": "a@title",
    "author": "dd@a@text"
  }
}
```

识别使用的规则类型：
- **CSS**: `.content@dl`, `a@title`
- **JSONPath**: `$.data.list`, `$.novelName`
- **JavaScript**: `<js>...</js>`, `@js:`
- **WebView**: 需要浏览器渲染的规则
- **VAR**: `@put`, `@get` 变量规则

### 步骤 2: 收集 Fixture 数据

使用浏览器开发者工具或 curl 获取真实响应：

```bash
# 搜索页面
curl -o search.html "https://example.com/search?keyword=斗破苍穹"

# 书籍详情
curl -o bookinfo.html "https://example.com/book/12345/"

# 章节列表
curl -o chapters.html "https://example.com/book/12345/chapters/"

# 章节内容
curl -o content.html "https://example.com/chapter/12345/1.html"
```

### 步骤 3: 创建测试文件

根据规则类型选择测试模式：

- **CSS/JSONPath 书源**: 在 `fixtures/{source_name}/` 创建 fixture
- **JS 书源**: 在 `test/fixtures/book_sources/{source_name}/` 创建 fixture

---

## 创建 Mock Fixture

### CSS/JSONPath 书源 Fixture

位置: `test/integration/booksource_18/fixtures/{source_name}/`

```
fixtures/
└── my_source/
    ├── search.html      # 搜索结果 HTML
    ├── bookinfo.html    # 书籍详情 HTML
    └── content.html     # 章节内容 HTML
```

### JS 书源 Fixture

位置: `test/fixtures/book_sources/{source_name}/`

#### mock_config.json 配置

```json
{
  "sourceName": "69shuba",
  "sourceUrl": "https://www.liujiushuba.com/",
  "endpoints": [
    {
      "urlPattern": ".*/search.*keyword=.*",
      "fixture": "search.html",
      "method": "GET"
    },
    {
      "urlPattern": ".*/book/\\d+\\.htm.*",
      "fixture": "bookinfo.html"
    },
    {
      "urlPattern": ".*/txt/\\d+/\\d+/list\\.html.*",
      "fixture": "chapters.html"
    },
    {
      "urlPattern": ".*/txt/\\d+/\\d+/\\d+\\.html.*",
      "fixture": "content.html"
    }
  ]
}
```

**配置说明**:
- `urlPattern`: 正则表达式匹配请求 URL
- `fixture`: 对应的 fixture 文件名
- `method`: 可选，限制 HTTP 方法 (GET/POST)

### JSON API Fixture

对于返回 JSON 的 API：

```json
// search.json
{
  "code": 200,
  "data": [
    {
      "novelName": "斗破苍穹",
      "authorName": "天蚕土豆",
      "coverUrl": "/covers/12345.jpg"
    }
  ]
}
```

---

## 编写测试用例

### CSS 规则测试

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/apis/source/rule_parsers/css_selector_parser.dart';

void main() {
  late CssSelectorParser cssParser;

  setUpAll(() {
    cssParser = CssSelectorParser();
  });

  group('my_source (我的书源)', () {
    test('搜索结果解析 - bookList 规则', () async {
      final html = await _loadFixture('my_source', 'search.html');
      final document = html_parser.parse(html);
      final root = document.body!;

      // ruleSearch.bookList: ".book-list li"
      final results = cssParser.executeRule(root, '.book-list@li');
      expect(results, isNotEmpty, reason: '应该找到搜索结果');
    });

    test('搜索结果解析 - 书名规则', () async {
      final html = await _loadFixture('my_source', 'search.html');
      final document = html_parser.parse(html);

      final items = document.body!.querySelectorAll('.book-list li');
      for (final item in items.take(3)) {
        // ruleSearch.name: "h3 a@text"
        final results = cssParser.executeRule(item, 'h3@a@text');
        expect(results, isNotEmpty, reason: '应该找到书名');
      }
    });
  });
}

Future<String> _loadFixture(String sourceName, String fileName) async {
  final path = 'test/integration/booksource_18/fixtures/$sourceName/$fileName';
  final file = io.File(path);
  return await file.readAsString();
}
```

### JS 规则测试

```dart
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/js_test_helper.dart';

void main() {
  late JsTestHelper jsHelper;

  setUpAll(() {
    jsHelper = JsTestHelper();
  });

  tearDownAll(() {
    jsHelper.tearDown();
  });

  group('my_source JS 规则测试', () {
    test('JS 规则执行', () async {
      // 加载 mock fixture
      await jsHelper.loadSourceFixtures('my_source');

      // 执行 JS 规则
      final jsScript = r'''
        var result = "test";
        result.toUpperCase();
      ''';

      final jsResult = await jsHelper.executeRule(jsScript);
      expect(jsResult.success, isTrue);
      expect(jsResult.value, equals('TEST'));
    });

    test('网络请求 mock', () async {
      await jsHelper.loadSourceFixtures('my_source');

      // JS 中的网络请求会被 mock
      final jsScript = r'''
        var html = java.ajax("https://www.example.com/search?keyword=test");
        html.length > 0;
      ''';

      final jsResult = await jsHelper.executeRule(jsScript);
      expect(jsResult.success, isTrue);
      expect(jsResult.value, isTrue);
    });
  });
}
```

### JSONPath 规则测试

```dart
test('JSONPath 规则解析', () async {
  final jsonStr = await _loadFixture('dingding', 'search.json');
  final json = jsonDecode(jsonStr) as Map<String, dynamic>;

  // ruleSearch.bookList: "$.data"
  final data = json['data'] as List;
  expect(data, isNotEmpty);

  // ruleSearch.name: "$.novelName"
  expect(data.first['novelName'], equals('斗破苍穹'));
});
```

---

## 调试测试失败

### 常见问题

#### 1. Fixture 文件找不到

```
FileSystemException: Cannot open file, path = 'test/fixtures/...'
```

**解决方案**:
- 确认 fixture 文件路径正确
- 从项目根目录运行测试: `cd legado_ios && flutter test`

#### 2. CSS 选择器不匹配

```
Expected: non-empty
  Actual: []
```

**调试步骤**:
1. 打印 HTML 结构确认元素存在
2. 检查 CSS 选择器语法
3. 使用浏览器开发者工具验证选择器

```dart
test('调试 CSS 选择器', () async {
  final html = await _loadFixture('my_source', 'search.html');
  print('HTML 长度: ${html.length}');
  print('HTML 片段: ${html.substring(0, 500)}');

  final document = html_parser.parse(html);

  // 尝试不同的选择器
  print('li 元素数: ${document.body!.querySelectorAll('li').length}');
  print('.book 元素数: ${document.body!.querySelectorAll('.book').length}');
});
```

#### 3. JS 执行失败

```
JsResult { success: false, error: "ReferenceError: xxx is not defined" }
```

**调试步骤**:
1. 检查 JS 语法
2. 确认 java.* 方法调用正确
3. 验证 mock 网络响应

```dart
test('调试 JS 执行', () async {
  await jsHelper.loadSourceFixtures('my_source');

  // 分步调试
  final step1 = await jsHelper.executeRule('1 + 1');
  print('Step 1: ${step1.value}');

  final step2 = await jsHelper.executeRule('java.ajax("...")');
  print('Step 2: ${step2.value}');
  print('Step 2 error: ${step2.error}');
});
```

#### 4. Mock URL 不匹配

```
MockNotFoundError: No mock found for URL: https://...
```

**解决方案**:
- 检查 mock_config.json 中的 urlPattern
- 使用正则表达式测试工具验证模式
- 打印实际请求 URL 进行比对

```dart
// 检查请求日志
jsHelper.mockNetworkService.getRequestLog().forEach((req) {
  print('请求: ${req.method} ${req.url}');
});
```

---

## 最佳实践

### 1. Fixture 数据最小化

只保留测试需要的数据，移除无关内容：

```html
<!-- 精简前 -->
<html>
<head>...</head>
<body>
  <header>...</header>
  <nav>...</nav>
  <main class="book-list">
    <li>...</li>
  </main>
  <footer>...</footer>
</body>
</html>

<!-- 精简后 -->
<div class="book-list">
  <li>
    <a href="/book/1">书名1</a>
    <span class="author">作者1</span>
  </li>
</div>
```

### 2. 测试命名规范

```dart
group('source_name (书源中文名)', () {
  group('搜索结果解析', () {
    test('bookList 规则', ...);
    test('书名规则', ...);
    test('作者规则', ...);
  });

  group('书籍详情解析', () {
    test('书名规则', ...);
    test('封面规则', ...);
  });
});
```

### 3. 断言信息清晰

```dart
// 好的断言
expect(results, isNotEmpty, reason: '搜索结果不应为空');
expect(author, equals('天蚕土豆'), reason: '作者应匹配预期值');

// 避免无信息断言
expect(results, isNotEmpty);  // 失败时不知道是什么问题
```

### 4. 更新 source_status.json

添加新书源后更新状态配置：

```json
{
  "sources": {
    "my_source": {
      "name": "我的书源",
      "url": "https://example.com",
      "status": "completed",
      "enabled": true,
      "ruleTypes": ["CSS", "JS"],
      "complexity": "medium",
      "hasExplore": true,
      "fixtures": ["search.html", "bookinfo.html", "content.html"]
    }
  }
}
```

---

## 运行测试

```bash
cd legado_ios

# 运行所有 booksource_18 测试
flutter test test/integration/booksource_18/

# 运行特定书源测试
flutter test test/integration/booksource_18/69shuba_js_test.dart

# 运行测试并输出详细信息
flutter test test/integration/booksource_18/ --reporter expanded

# 仅运行特定测试
flutter test test/integration/booksource_18/ --name "搜索结果解析"
```

---

生成时间: 2024-12-02
