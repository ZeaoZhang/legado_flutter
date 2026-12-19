# Browser Module - 浏览器模块

## 概述

浏览器模块为Legado iOS应用提供完整的WebView浏览器功能，专门优化用于书源调试和网页内容提取。

## 功能特性

### 1. 核心浏览器功能
- ✅ WebView集成 - 基于`webview_flutter`
- ✅ 地址栏导航 - 支持URL输入和搜索
- ✅ 前进/后退/刷新 - 标准浏览器导航
- ✅ 加载进度显示 - 实时显示页面加载进度
- ✅ 桌面/移动模式切换 - UserAgent自动切换

### 2. JavaScript调试
- ✅ 控制台日志拦截 - 捕获`console.log/warn/error/debug`
- ✅ JavaScript执行 - 在控制台执行自定义脚本
- ✅ 错误捕获 - 自动捕获未处理的错误和Promise拒绝
- ✅ 消息分级过滤 - 按日志级别筛选消息
- ✅ 源码位置显示 - 显示错误发生的文件和行号

### 3. 网络请求监控
- ✅ 请求日志记录 - 记录所有网络请求
- ✅ 请求详情查看 - 查看请求/响应头和体
- ✅ 状态码显示 - 显示HTTP状态码
- ✅ 耗时统计 - 显示请求耗时
- ✅ 请求筛选 - 按成功/失败/进行中筛选

### 4. Cookie管理
- ✅ Cookie提取 - 从当前页面提取Cookie
- ✅ Cookie注入 - 自动注入已保存的Cookie
- ✅ Cookie存储 - 持久化保存到数据库
- ✅ Cookie查看 - 查看所有已保存的Cookie
- ✅ Cookie删除 - 删除指定URL的Cookie

### 5. HTML源码查看
- ✅ 源码查看 - 查看完整HTML源码
- ✅ 源码格式化 - 自动格式化HTML代码
- ✅ 源码搜索 - 在源码中搜索关键字
- ✅ 源码复制 - 复制源码到剪贴板
- ✅ 源码保存 - 保存源码到文件(即将支持)

### 6. 书源调试
- ✅ 书源URL加载 - 加载书源指定的URL
- ✅ 书源Cookie管理 - 自动管理书源登录状态
- ✅ 书源规则测试 - 在实际页面测试提取规则
- ✅ UserAgent注入 - 使用书源配置的UserAgent

## 文件结构

```
lib/pages/browser/
├── browser_page.dart                    # 主浏览器页面
├── book_source_browser_page.dart        # 书源调试浏览器
├── browser_integration_example.dart     # 集成示例
├── README.md                            # 本文档
└── widgets/
    ├── browser_app_bar.dart             # 浏览器AppBar
    ├── browser_debug_panel.dart         # 调试面板
    ├── browser_menu.dart                # 浏览器菜单
    ├── console_viewer.dart              # JavaScript控制台
    ├── network_logger.dart              # 网络请求日志
    ├── cookie_manager.dart              # Cookie管理器
    └── html_viewer.dart                 # HTML源码查看器

lib/services/browser/
└── browser_service.dart                 # 浏览器服务

lib/providers/
└── browser_provider.dart                # 浏览器状态管理

lib/models/browser/
├── browser_config.dart                  # 浏览器配置
├── console_message.dart                 # 控制台消息
├── network_request.dart                 # 网络请求
└── browser_history.dart                 # 浏览历史
```

## 使用方法

### 1. 基础浏览器

```dart
import 'package:legado_ios/pages/browser/browser_page.dart';

// 打开浏览器
Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => const BrowserPage(
      initialUrl: 'https://www.example.com',
    ),
  ),
);
```

### 2. 调试浏览器

```dart
import 'package:legado_ios/pages/browser/browser_page.dart';
import 'package:legado_ios/models/browser/browser_config.dart';

// 打开带调试功能的浏览器
Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => BrowserPage(
      initialUrl: 'https://www.example.com',
      config: const BrowserConfig(
        enableJsDebug: true,        // 启用JavaScript调试
        enableNetworkLog: true,     // 启用网络日志
        enableConsoleLog: true,     // 启用控制台日志
      ),
    ),
  ),
);
```

### 3. 书源调试浏览器

```dart
import 'package:legado_ios/pages/browser/book_source_browser_page.dart';
import 'package:legado_ios/models/book_source.dart';

// 在书源编辑页面添加调试按钮
IconButton(
  icon: const Icon(Icons.web),
  onPressed: () {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => BookSourceBrowserPage(
          bookSource: currentBookSource,
          initialUrl: currentBookSource.bookSourceUrl,
        ),
      ),
    );
  },
  tooltip: '浏览器调试',
)
```

### 4. Cookie提取

```dart
import 'package:legado_ios/pages/browser/browser_page.dart';

// 打开浏览器并提取Cookie
final String? cookie = await Navigator.of(context).push<String>(
  MaterialPageRoute<String>(
    builder: (context) => BrowserPage(
      initialUrl: bookSource.loginUrl,
      title: '登录: ${bookSource.bookSourceName}',
      onCookieExtracted: (url, cookie) {
        // Cookie提取回调
        Navigator.of(context).pop(cookie);
      },
    ),
  ),
);

if (cookie != null) {
  // 保存Cookie
  await cookieRepository.saveCookie(url, cookie);
}
```

### 5. 自定义配置

```dart
import 'package:legado_ios/models/browser/browser_config.dart';

final config = BrowserConfig(
  enableJavaScript: true,       // 启用JavaScript
  enableDomStorage: true,       // 启用DOM存储
  enableCookies: true,          // 启用Cookie
  enableDesktopMode: true,      // 桌面模式
  enableJsDebug: true,          // JavaScript调试
  enableNetworkLog: true,       // 网络日志
  enableConsoleLog: true,       // 控制台日志
  enableAdBlock: false,         // 广告拦截(即将支持)
  textZoom: 120,                // 文字缩放120%
  userAgent: 'Custom UA',       // 自定义UserAgent
);

Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => BrowserPage(
      initialUrl: 'https://www.example.com',
      config: config,
    ),
  ),
);
```

## 调试面板使用

### 1. 打开调试面板
- 点击底部导航栏的菜单按钮
- 选择"显示调试面板"
- 调试面板将从底部滑出

### 2. 控制台标签
- 查看所有JavaScript日志
- 按级别筛选(全部/日志/警告/错误/调试)
- 点击消息查看详情
- 长按消息复制内容
- 输入JavaScript代码并执行

### 3. 网络标签
- 查看所有网络请求
- 按状态筛选(全部/成功/失败/进行中)
- 点击请求查看详情(请求头、响应头、请求体、响应体)
- 复制请求URL

### 4. HTML标签
- 查看页面HTML源码
- 格式化源码显示
- 搜索源码内容
- 复制整个源码
- 保存源码到文件

### 5. Cookie标签
- 查看当前页面Cookie
- 提取并保存Cookie
- 查看所有已保存的Cookie
- 删除指定Cookie
- 清除所有Cookie

## 集成到现有页面

### 在书源编辑页面集成

```dart
// 在SourceEditScreen中添加浏览器按钮
AppBar(
  title: Text('编辑书源'),
  actions: [
    IconButton(
      icon: Icon(Icons.web),
      onPressed: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) => BookSourceBrowserPage(
              bookSource: _currentBookSource,
            ),
          ),
        );
      },
      tooltip: '浏览器调试',
    ),
  ],
)
```

### 在书源规则测试中集成

```dart
// 测试搜索规则
void _testSearchRule() {
  final searchUrl = bookSource.ruleSearch?.url ?? '';
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => BrowserPage(
        initialUrl: searchUrl,
        title: '测试搜索规则',
        config: const BrowserConfig(
          enableJsDebug: true,
          enableConsoleLog: true,
        ),
      ),
    ),
  );
}
```

### 在登录流程中集成

```dart
// 打开登录页面
Future<void> _login() async {
  final cookie = await Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (context) => BrowserPage(
        initialUrl: bookSource.loginUrl ?? bookSource.bookSourceUrl,
        title: '登录: ${bookSource.bookSourceName}',
        onCookieExtracted: (url, cookie) {
          Navigator.of(context).pop(cookie);
        },
      ),
    ),
  );

  if (cookie != null) {
    await cookieRepository.saveCookie(bookSource.bookSourceUrl, cookie);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('登录成功')),
    );
  }
}
```

## 架构设计

### 1. 分层架构

```
UI Layer (Pages/Widgets)
    ↓
State Layer (Provider)
    ↓
Service Layer (BrowserService)
    ↓
Data Layer (Repository)
```

### 2. 核心组件

#### BrowserPage
- 主浏览器页面组件
- 管理WebView和UI布局
- 处理用户交互

#### BrowserProvider
- 使用`ChangeNotifier`进行状态管理
- 管理WebView控制器生命周期
- 维护浏览器状态(URL、标题、进度等)
- 维护调试数据(控制台消息、网络请求等)

#### BrowserService
- 创建和配置WebView控制器
- 注入JavaScript拦截器
- 处理Cookie管理
- 提供工具方法(执行JS、获取源码等)

### 3. 数据流

```
用户操作 → BrowserProvider → BrowserService → WebView
                ↓                   ↓
           更新UI状态          执行底层操作
                ↓                   ↓
            notifyListeners()   返回结果/Stream
```

## 技术实现细节

### 1. JavaScript控制台拦截

通过注入JavaScript代码拦截原生`console`方法：

```javascript
const originalLog = console.log;
console.log = function() {
  originalLog.apply(console, arguments);
  sendToFlutter('log', arguments);
};
```

通过`JavaScriptChannel`接收拦截的消息：

```dart
controller.addJavaScriptChannel(
  'FlutterConsole',
  onMessageReceived: (message) {
    _handleConsoleMessage(message.message);
  },
);
```

### 2. Cookie管理

使用JavaScript获取Cookie：
```javascript
document.cookie
```

使用JavaScript注入Cookie：
```javascript
document.cookie = "key=value; path=/";
```

### 3. HTML源码获取

使用JavaScript获取完整HTML：
```javascript
document.documentElement.outerHTML
```

### 4. UserAgent切换

通过WebView配置设置：
```dart
controller.setUserAgent(userAgent);
```

## 性能优化

### 1. 内存管理
- WebView控制器正确释放
- Stream订阅及时取消
- 列表数据限制大小(控制台消息最多1000条)

### 2. 渲染优化
- 使用`ListView.builder`进行列表渲染
- 避免不必要的`setState`调用
- 使用`const`构造函数

### 3. 网络优化
- Cookie缓存减少重复请求
- 按需加载调试数据

## 已知限制

1. **网络请求拦截**
   - `webview_flutter`不支持完整的网络请求拦截
   - 目前只能通过JavaScript拦截部分请求
   - 建议使用Chrome DevTools进行详细的网络分析

2. **文件下载**
   - 当前版本不支持文件下载
   - 计划在后续版本添加

3. **多标签页**
   - 当前只支持单标签页
   - 多标签页功能在规划中

4. **广告拦截**
   - 广告拦截功能已定义但未实现
   - 需要额外的URL过滤规则支持

## 未来计划

- [ ] 完整的网络请求拦截
- [ ] 文件下载支持
- [ ] 多标签页管理
- [ ] 广告拦截规则
- [ ] 书签管理
- [ ] 历史记录搜索
- [ ] WebRTC支持
- [ ] 离线缓存

## 相关文档

- [webview_flutter官方文档](https://pub.dev/packages/webview_flutter)
- [Flutter状态管理 - Provider](https://pub.dev/packages/provider)
- [Legado Android WebView实现](../../app/src/main/java/io/legado/app/ui/browser/)

## 贡献指南

欢迎提交Issue和Pull Request来改进浏览器模块！

1. Fork项目
2. 创建特性分支 (`git checkout -b feature/AmazingFeature`)
3. 提交更改 (`git commit -m 'Add some AmazingFeature'`)
4. 推送到分支 (`git push origin feature/AmazingFeature`)
5. 开启Pull Request

## 许可证

本项目遵循MIT许可证。详见[LICENSE](../../../../LICENSE)文件。
