# 端到端测试说明

## 测试文件

| 文件 | 测试功能 | 测试数 | 状态 |
|------|----------|--------|------|
| `search_flow_test.dart` | 搜索流程 | 4 | ✅ |
| `explore_flow_test.dart` | 发现流程 | 4 | ⚠️ 3/4 |
| `book_info_flow_test.dart` | 书籍详情 | 4 | ✅ |
| `chapters_flow_test.dart` | 章节目录 | 4 | ⚠️ 3/4 |
| `content_flow_test.dart` | 章节内容 | 4 | ✅ |
| `simple_http_test.dart` | 简单HTTP | 1 | ✅ |

## 运行测试

```bash
# 运行所有 e2e 测试
flutter test test/integration/e2e/ --tags network

# 运行单个测试文件
flutter test test/integration/e2e/search_flow_test.dart --tags network

# CI 环境（自动跳过）
flutter test --exclude-tags network --exclude-tags js
```

## 书源配置

- `test/fixtures/book_sources/booksource_18.json` - 18 个书源
- `test/fixtures/book_sources/booksource_249.json` - 249 个书源

## 已知问题

### 1. WebView 平台不可用
部分书源需要 WebView 才能访问，在测试环境中会失败：
- 69书吧
- 幻想小说网
- 二次小说
- 新笔趣塔
- 番茄小说
- 起点中文网

**解决方案**：在真实设备上运行测试

### 2. 书源失效
部分书源网站已失效或规则过时：
- 丁丁小说 (robots.txt 禁止)
- 幻想姬网 (404)
- 同人小说 (0结果)
- 全本同人 (0结果)
- 同人圈网 (0结果)
- 纵横中文网 (0结果)

**解决方案**：
1. 更新书源 JSON 文件
2. 使用 `booksource_249.json` 中的活跃书源
3. 修复书源规则（`bookList`、`name`、`author` 等）

### 3. 成功的书源

- ✅ 笔趣阁 (http://www.biquge.xin) - 34 本
- ✅ 笔趣阁 (https://m.22biqu.com/) - 18 本
- ✅ 刺猬猫 - 10 本
- ✅ SF轻小说 - 25 本
- ✅ 次元姬 - 10 本

## 关键修复

### HttpOverrides.global
所有测试文件必须在 `main()` 开头添加：

```dart
HttpOverrides.global = _AllowRealHttpOverrides();
TestWidgetsFlutterBinding.ensureInitialized();
```

**原因**：`TestWidgetsFlutterBinding` 默认拦截所有 HTTP 请求并返回 HTTP 400 空响应。

**参考**：
- https://github.com/flutter/flutter/issues/35318
- https://github.com/flutter/flutter/issues/77245

### Session Cookie 合并
已修复 `lib/apis/network/http_client.dart` 使用 `CookieManager.getCookie()` 合并持久和 Session Cookie。

### POST 请求体编码
已修复 `lib/services/book_source_fetch_service.dart` 使用 `getRequestBody()` 获取编码后的表单数据。

## 测试覆盖率

- **HTTP 请求**：✅ 已验证
- **URL 解析**：✅ 已验证
- **规则解析**：✅ 已验证
- **错误处理**：✅ 已验证
- **WebView 降级**：⚠️ 测试环境不支持
- **分页处理**：✅ 已验证
- **并发搜索**：✅ 已验证

## 性能

- 单书源搜索：1-3 秒
- 18 书源并发：~4 分钟（包含失败重试）
- 内存占用：正常
