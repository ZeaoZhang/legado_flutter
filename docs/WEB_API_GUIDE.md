# Legado Web API 使用文档

## 📡 服务端点

| 服务 | 地址 | 协议 | 说明 |
|------|------|------|------|
| HTTP API | `http://localhost:1122` | HTTP | RESTful API |
| WebSocket | `ws://localhost:1123` | WebSocket | 实时通信 |
| 前端界面（完整版） | `http://localhost:1122/` | HTTP | Vue SPA |
| 前端界面（简化版） | `http://localhost:1122/debug.html` | HTTP | 轻量 HTML |

---

## 🔌 WebSocket API

### 1. 书源调试 `/bookSourceDebug`

**连接地址：** `ws://localhost:1123/bookSourceDebug`

**请求格式：**
```json
{
  "tag": "书源URL（必填）",
  "key": "测试关键词或URL（必填）"
}
```

**测试模式：**

| 模式 | key 格式 | 示例 | 说明 |
|------|---------|------|------|
| 普通搜索 | 关键词 | `"斗罗大陆"` | 执行搜索→详情→目录→正文全流程 |
| 详情页测试 | `https://...` | `"https://book.com/123"` | 直接测试详情页 |
| 发现页测试 | `分类::URL` | `"玄幻::https://..."` | 测试发现页 |
| 目录页测试 | `++URL` | `"++https://book.com/toc"` | 直接测试目录页 |
| 正文页测试 | `--URL` | `"--https://book.com/ch1"` | 直接测试正文页 |

**响应格式：**
```
[mm:ss.SSS] 调试日志内容
[mm:ss.SSS] ⇒开始访问搜索页
[mm:ss.SSS] ︾开始解析搜索页
[mm:ss.SSS] ︽搜索页解析完成
...
═══════════════════════════════════════
           调试性能报告
═══════════════════════════════════════
搜索耗时: 1234ms
  └─ 找到书籍: 5 本
目录解析: 567ms
  └─ 章节数量: 123 章
正文解析: 345ms
  └─ 内容长度: 2345 字
───────────────────────────────────────
总耗时: 2146ms
网络请求数: 3 次
═══════════════════════════════════════
```

**JavaScript 示例：**
```javascript
const ws = new WebSocket('ws://localhost:1123/bookSourceDebug');

ws.onopen = () => {
  ws.send(JSON.stringify({
    tag: 'https://www.example.com',
    key: '修仙'  // 普通搜索
  }));
};

ws.onmessage = (e) => {
  console.log(e.data);  // 实时查看调试日志
};

ws.onclose = () => {
  console.log('调试完成');
};
```

---

### 2. RSS 源调试 `/rssSourceDebug`

**连接地址：** `ws://localhost:1123/rssSourceDebug`

**请求格式：**
```json
{
  "tag": "RSS源URL（必填）",
  "key": ""  // RSS 调试中 key 参数可选
}
```

**响应格式：**
```
[mm:ss.SSS] ︾开始解析
[mm:ss.SSS] RSS 源: 源名称
[mm:ss.SSS] URL: https://...
[mm:ss.SSS] ︽列表页解析完成
[mm:ss.SSS] 获取到 10 篇文章
[mm:ss.SSS] ︾开始解析内容页
[mm:ss.SSS] ︽内容页解析完成
[mm:ss.SSS] 调试完成
```

---

### 3. 书籍搜索 `/searchBook`

**连接地址：** `ws://localhost:1123/searchBook`

**请求格式：**
```json
{
  "key": "搜索关键词（必填）",
  "includeCompletion": false
}
```

**响应格式：** 默认只推送 JSON 数组结果批次，搜索完成后关闭连接。每个结果同时包含
camelCase 与 snake_case 字段，便于新旧客户端兼容。
```json
[
  {
    "bookUrl": "https://...",
    "book_url": "https://...",
    "name": "书名",
    "author": "作者",
    "origin": "书源URL",
    "originName": "书源名称",
    "origin_name": "书源名称",
    "coverUrl": "https://...",
    "cover_url": "https://...",
    "intro": "简介",
    "kind": "分类",
    "latestChapterTitle": "最新章节",
    "latest_chapter_title": "最新章节",
    "tocUrl": "目录URL",
    "toc_url": "目录URL"
  }
]
```

如果请求中传入 `"includeCompletion": true`，服务会在关闭连接前追加一条完成帧：
```json
{
  "type": "completed",
  "status": "completed",
  "totalSources": 237,
  "completedSources": 237,
  "resultCount": 445,
  "errorCount": 55,
  "errors": []
}
```

**JavaScript 示例：**
```javascript
const ws = new WebSocket('ws://localhost:1123/searchBook');

ws.onopen = () => {
  ws.send(JSON.stringify({ key: '诡秘之主' }));
};

ws.onmessage = (e) => {
  const books = JSON.parse(e.data);
  console.log(`找到 ${books.length} 本书`);
  books.forEach(book => {
    console.log(`${book.name} - ${book.author} (${book.origin_name})`);
  });
};
```

---

## 🌐 HTTP API

### 系统信息

**GET `/api/system/info`**

响应：
```json
{
  "isSuccess": true,
  "data": {
    "version": "1.0.0",
    "platform": "macos",
    "apiVersion": "v1",
    "features": {
      "authentication": false,
      "webdav": true,
      "tts": true,
      "rss": true
    }
  }
}
```

---

### 调试会话统计

**GET `/api/system/sessions`**

响应：
```json
{
  "isSuccess": true,
  "data": {
    "totalSessions": 3,
    "bookSourceSessions": 1,
    "rssSourceSessions": 1,
    "searchSessions": 1,
    "maxConcurrentSessions": 10,
    "activeSources": {
      "bookSources": ["https://www.example.com"],
      "rssSources": ["https://rss.example.com"]
    }
  }
}
```

---

### 在线搜索会话

**POST `/api/search/online`**

启动异步在线搜索会话。接口会立即返回 `sessionId`，客户端再使用
`/api/search/results` 轮询进度、累计结果、单书源错误和完成状态。

请求：
```json
{
  "keyword": "玄幻小说",
  "sourceUrl": "https://example.com",
  "sourceType": "book",
  "groupName": "默认分组",
  "maxConcurrent": 1,
  "timeoutSeconds": 30,
  "maxResultsPerSource": 5
}
```

响应：
```json
{
  "isSuccess": true,
  "errorMsg": "",
  "data": {
    "sessionId": "search_20260606_121234",
    "keyword": "玄幻小说",
    "status": "searching",
    "totalSources": 236,
    "completedSources": 0,
    "resultCount": 0
  }
}
```

可选字段：

| 字段 | 说明 |
|------|------|
| `sourceUrl` | 限定单个书源；不传时搜索全部启用且可搜索的书源 |
| `sourceType` | 按书源类型过滤（支持时生效） |
| `groupName` | 按书源分组过滤（支持时生效） |
| `maxConcurrent` | 搜索并发上限；为避免 JavaScriptCore 在全源搜索中崩溃，当前后端会限制为 1 |
| `timeoutSeconds` | 覆盖单书源超时时间 |
| `maxResultsPerSource` | 每个书源最多保留的搜索结果数；0 表示不限制 |

**GET `/api/search/results?sessionId=search_20260606_121234`**

查询在线搜索会话的累计状态。`status` 为 `completed` 且
`completedSources == totalSources` 时表示全源搜索完成。

搜索中响应：
```json
{
  "isSuccess": true,
  "errorMsg": "",
  "data": {
    "sessionId": "search_20260606_121234",
    "status": "searching",
    "totalSources": 236,
    "completedSources": 42,
    "results": [
      {
        "bookUrl": "https://example.com/book1",
        "book_url": "https://example.com/book1",
        "name": "玄幻小说",
        "author": "作者名",
        "origin": "https://example.com",
        "originName": "示例书源",
        "origin_name": "示例书源"
      }
    ],
    "errors": [
      {
        "sourceUrl": "https://broken.example.com",
        "sourceName": "失效书源",
        "errorType": "network",
        "message": "Request timeout"
      }
    ],
    "startedAt": "2026-06-06T12:12:34Z",
    "completedAt": null
  }
}
```

完成后响应：
```json
{
  "isSuccess": true,
  "errorMsg": "",
  "data": {
    "sessionId": "search_20260606_121234",
    "status": "completed",
    "totalSources": 236,
    "completedSources": 236,
    "results": [],
    "errors": [],
    "startedAt": "2026-06-06T12:12:34Z",
    "completedAt": "2026-06-06T12:14:02Z"
  }
}
```

单个书源失败时，会话继续执行，失败信息记录在 `errors`。旧的
`GET /api/search/results?keyword=玄幻小说` 查询只用于兼容，可能返回同关键词
最近会话或明确错误；新客户端应优先使用 `sessionId`。

---

### 书源管理

**GET `/api/sources`** - 获取所有书源

**GET `/api/sources/:id`** - 获取单个书源

**POST `/api/sources`** - 保存书源
```json
{
  "bookSourceUrl": "https://...",
  "bookSourceName": "书源名称",
  ...
}
```

**DELETE `/api/sources/:id`** - 删除书源

**POST `/api/sources/import`** - 批量导入书源
```json
[
  { "bookSourceUrl": "...", "bookSourceName": "..." },
  { "bookSourceUrl": "...", "bookSourceName": "..." }
]
```

**GET `/api/sources/export`** - 导出所有书源

---

## 🚀 快速开始

### 1. 启动服务

```dart
import 'package:legado_ios/apis/web/web_server_service.dart';

final webService = WebServerService();
await webService.start(port: 1122);

print('HTTP: http://localhost:1122');
print('WebSocket: ws://localhost:1123');
```

### 2. 访问调试界面

**完整版（推荐）：**
```
http://localhost:1122/
```
- 功能齐全的 Vue 应用
- 支持书源编辑、调试、管理

**简化版（快速测试）：**
```
http://localhost:1122/debug.html
```
- 轻量级 HTML 页面
- 专注于调试功能
- 加载速度快

### 3. 使用 WebSocket 调试

```javascript
// 书源调试
const ws = new WebSocket('ws://localhost:1123/bookSourceDebug');
ws.onopen = () => {
  ws.send(JSON.stringify({
    tag: '你的书源URL',
    key: '测试关键词'
  }));
};
ws.onmessage = (e) => console.log(e.data);
```

---

## ⚡ 性能特性

### 资源管理
- ✅ 自动取消异步任务（CancelToken）
- ✅ 最多 10 个并发调试会话
- ✅ 心跳检测（30秒间隔）
- ✅ 自动资源清理

### 限流保护
- HTTP API: 120 请求/分钟
- WebSocket: 30 连接/分钟

### 错误处理
- ✅ 友好的错误提示
- ✅ 调试建议
- ✅ 自动超时保护（30秒）

---

## 🛡️ 安全说明

本服务**已移除认证功能**，专注于本地调试使用。

**安全建议：**
1. ✅ 仅在可信网络环境下使用
2. ✅ 不要暴露到公网
3. ✅ 使用防火墙限制访问
4. ⚠️ 如需远程访问，请使用 VPN

---

## 📊 性能统计

每次调试完成后会自动输出性能报告：
- 各步骤耗时（搜索、详情、目录、正文）
- 网络请求次数
- 数据传输量
- 解析结果统计

---

## 🔧 故障排查

### WebSocket 连接失败

**问题：** `WebSocket connection failed`

**解决方案：**
1. 检查 Web 服务是否已启动
2. 确认端口号正确（WebSocket = HTTP端口 + 1）
3. 检查防火墙设置

### 调试超时

**问题：** `操作超时（30秒）`

**解决方案：**
1. 检查网络连接
2. 确认书源 URL 可访问
3. 检查是否需要代理设置
4. 尝试增加超时时间（修改代码）

### 会话限制

**问题：** `调试会话数量已达上限（10）`

**解决方案：**
1. 关闭其他调试窗口
2. 等待现有会话完成
3. 手动刷新页面重新连接

---

## 📝 更新日志

### v1.0.0 (2025-12-12)
- ✅ 完全对齐原版 Legado 书源测试功能
- ✅ 删除认证系统，简化代码 48%
- ✅ 添加性能统计和友好错误提示
- ✅ 集成原版 Vue 前端
- ✅ 新增会话管理器（最多10个并发）
- ✅ 修复资源泄漏问题
- ✅ 支持 3 种 WebSocket 调试模式

---

## 🔗 相关资源

- [原版 Legado 项目](https://github.com/gedoor/legado)
- [书源规则文档](../docs/booksource_rule.md)
- [RSS规则文档](../docs/rss_rule.md)
