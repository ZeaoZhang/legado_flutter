# 反爬虫功能使用指南

本文档介绍 legado_ios 的反爬虫增强功能，帮助您配置和使用这些功能来提高书源的访问成功率。

## 功能概览

legado_ios 提供三层反爬虫���护：

1. **请求头增强** - 模拟真实浏览器指纹
2. **频率控制** - 智能限流避免被封禁
3. **代理支持** - IP 轮换绕过封禁

## 快速开始

### 启用反爬虫增强

在书源配置中添加 `antiCrawlerConfig` 字段：

```json
{
  "bookSourceName": "示例书源",
  "bookSourceUrl": "https://example.com",
  "antiCrawlerConfig": "{\"requestsPerMinute\":30,\"rotateUserAgent\":true}"
}
```

## 配置选项

### antiCrawlerConfig 字段说明

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `requestsPerMinute` | int | 30 | 每分钟请求数限制（0 表示不限制）|
| `enableProxy` | bool | false | 是否启用代理 |
| `rotateUserAgent` | bool | false | 是否轮换 User-Agent |
| `delayRange` | object | {"min": 100, "max": 500} | 随机延迟范围（毫秒）|
| `customHeaders` | object | null | 自定义请求头 |

### 配置示例

#### 基础配置（适合一般书源）

```json
{
  "antiCrawlerConfig": "{\"requestsPerMinute\":30,\"rotateUserAgent\":false}"
}
```

#### 高级配置（适合有严格反爬的书源）

```json
{
  "antiCrawlerConfig": "{\"requestsPerMinute\":15,\"rotateUserAgent\":true,\"enableProxy\":true,\"delayRange\":{\"min\":500,\"max\":2000}}"
}
```

#### 无限制配置（适合自建服务器）

```json
{
  "antiCrawlerConfig": "{\"requestsPerMinute\":0,\"rotateUserAgent\":false}"
}
```

## 全局代理配置

### 通过设置页面配置

1. 打开 **设置** → **网络设置** → **代理配置**
2. 点击 **添加代理**
3. 填写代理信息：
   - 类型：HTTP / HTTPS / SOCKS5
   - 主机：代理服务器地址
   - 端口：代理端口
   - 用户名/密码（如需认证）
4. 点击 **保存**

### 代理配置格式

```json
{
  "antiCrawler": {
    "proxy": {
      "enabled": true,
      "servers": [
        {
          "type": "http",
          "host": "proxy.example.com",
          "port": 8080,
          "username": "user",
          "password": "pass"
        },
        {
          "type": "socks5",
          "host": "socks.example.com",
          "port": 1080
        }
      ]
    }
  }
}
```

## 请求头增强

### 自动生成的头部

启用反爬虫增强后，���统会自动生成以下头部：

- `User-Agent` - 真实浏览器 UA
- `Sec-Ch-Ua` - Chrome 版本标识
- `Sec-Ch-Ua-Mobile` - 移动端标识
- `Sec-Ch-Ua-Platform` - 平台标识
- `Sec-Fetch-*` - 请求类型标识
- `Accept-*` - 接受类型
- `Referer` - 来源页面

### User-Agent 轮换

启用 `rotateUserAgent` 后，每次请求会随机选择以下浏览器：

- Chrome (Windows/macOS/Linux)
- Firefox (Windows/Linux)
- Safari (macOS)
- Edge (Windows)

## 频率控制

### 令牌桶算法

系统使用令牌桶算法控制请求频率：

- **容量**：等于 `requestsPerMinute`
- **补充速率**：每秒补充 `requestsPerMinute / 60` 个令牌
- **突发请求**：允许短时间内的请求突发

### 自适应延迟

系统会根据请求失败率自动调整延迟：

| 失败率 | 延迟范围 |
|--------|----------|
| < 10% | 50-250ms |
| 10-30% | 200-700ms |
| > 30% | 500-1500ms |

## WebView 验证

### 自动触发条件

当检测到以下情况时，系统会自动使用 WebView 加载页面：

1. **Cloudflare ��战页** - 包含 "Just a moment" 等关键字
2. **登录验证页** - 需要登录才能访问
3. **探针页** - 小于 2KB 的验证脚本页面

### Cookie 同步

WebView 加载完成后，Cookie 会自动同步到 HTTP 客户端：

1. WebView 加载页面并执行验证
2. 提取 WebView 中的所有 Cookie
3. 合并到 HTTP 客户端的 Cookie 存储
4. 后续 HTTP 请求自动携带这些 Cookie

## 最佳实践

### 1. 针对不同书源调整配置

- **普通书源**：使用默认配置
- **有 Cloudflare 的书源**：启用 UA 轮换，降低频率到 15-20/分钟
- **严格反爬的书源**：启用代理，频率降到 10/分钟

### 2. 合理设置频率限制

- 过高的频率会导致 IP 封禁
- 过低的频率会影响用户体验
- 建议从 30/分钟开始，根据实际情况调整

### 3. 使用稳定的代理服务

- 选择信誉良好的代理服务商
- 配置多个代理以实现负载均衡
- 定期检查代理可用性

### 4. 观察日志诊断问题

在���试模式下，系统会输出详细日志：

```
[HttpClient] 使用反爬虫增强请求头 (12个头部)
[RateLimitManager] 等待令牌: example.com
[ProxyManager] 使用代理: http://proxy:8080
[ANTIBOT] 检测到 Cloudflare 挑战，触发 WebView 验证
```

## 故障排除

### 问题：请求频繁被 403 拦截

**可能原因**：
1. 请求头不完整
2. 请求频率过高
3. IP 被封禁

**解决方案**：
1. 确认已启用 `enableAntiCrawler`
2. 降低 `requestsPerMinute`
3. 启用代理并配置多个代理服务器

### 问题：WebView 验证失败

**可能原因**：
1. 页面加载超时
2. Cookie 提取失败
3. 验证脚本无法执行

**解决方案**：
1. 增加超时时间
2. 检查网络连接
3. 尝试手动在浏览器中访问确认页面可用

### 问题：代理连接失败

**可能原因**：
1. 代理服务器不可用
2. 认证信息错误
3. 代理类型不匹配

**解决方案**：
1. 检查代理服务器状态
2. 确认用户名密码正确
3. 确认代理类型（HTTP/SOCKS5）

## API 参考

### HttpClient.request() 参数

```dart
Future<Response> request({
  required String url,
  // ... 其���参数
  bool enableAntiCrawler = false,  // 启用反爬虫增强
  bool enableProxy = false,        // 启用代理
  bool rotateUserAgent = false,    // UA 轮换（已废弃，用 enableAntiCrawler）
}) async { ... }
```

### ProxyManager 方法

```dart
// 添加代理
proxyManager.addProxy(ProxyConfig(
  id: 'proxy-1',
  host: 'proxy.example.com',
  port: 8080,
  type: 'http',
));

// 获取代理状态
final health = proxyManager.getProxyHealth('proxy-1');

// 手动健康检查
await proxyManager.checkProxyHealth('proxy-1');
```

### RateLimitManager 方法

```dart
// 获取统计信息
final stats = rateLimitManager.getStats('example.com');
// 返回: {successRate: 0.95, failureRate: 0.05, totalRequests: 100}

// 清除统计
rateLimitManager.clearStats('example.com');
```

## 相关文档

- [设计文档](../openspec/changes/enhance-anti-crawler/design.md)
- [API 文档](./api_reference.md)
- [legado Android 文档](https://github.com/gedoor/legado/wiki)
