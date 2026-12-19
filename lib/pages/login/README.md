# 登录功能实现文档

## 概述

本模块实现了Legado iOS版的书源登录功能，与Android版完全对齐。支持自定义登录UI、WebView登录、Cookie管理和登录状态检测。

## 功能特性

### 1. 多种登录方式

- **表单登录**: 基于JSON配置的动态表单
- **WebView登录**: 在网页中完成登录并提取Cookie
- **自动Cookie管理**: 持久化存储和自动注入

### 2. 登录UI配置

支持通过`loginUi`字段定义自定义登录表单：

```json
{
  "type": "form",
  "title": "登录书源",
  "description": "请输入您的账号密码",
  "submitUrl": "/login",
  "submitMethod": "POST",
  "fields": [
    {
      "name": "username",
      "label": "用户名",
      "type": "text",
      "placeholder": "请输入用户名",
      "required": true,
      "minLength": 3,
      "maxLength": 20
    },
    {
      "name": "password",
      "label": "密码",
      "type": "password",
      "required": true,
      "minLength": 6
    }
  ]
}
```

### 3. 登录状态检测

通过`loginCheckJs`字段定义登录状态验证脚本：

```javascript
// 检查Cookie中是否包含特定字段
cookie.includes('session_id')

// 或执行HTTP请求验证
java.ajax(baseUrl + '/api/user/info')
```

### 4. Cookie管理

- 自动提取和保存Cookie
- 支持Cookie合并和更新
- 按域名管理Cookie
- Cookie查看和导出

## 架构设计

### 目录结构

```
lib/
├── models/
│   ├── cookie.dart                     # Cookie模型
│   └── login/
│       ├── login_ui.dart               # 登录UI配置模型
│       └── login_ui.g.dart             # JSON序列化
├── repositories/
│   └── cookie_repository.dart          # Cookie仓储层
├── services/
│   └── login/
│       └── login_service.dart          # 登录服务
├── providers/
│   └── login_provider.dart             # 登录状态管理
└── pages/
    └── login/
        ├── universal_login_page.dart   # 通用登录页面
        ├── webview_login_page.dart     # WebView登录页面
        ├── login_button_widget.dart    # 登录按钮组件
        └── README.md                   # 本文档
```

### 数据流

```
UI Layer (Pages/Widgets)
    ↓
State Management (LoginProvider)
    ↓
Business Logic (LoginService)
    ↓
Data Layer (CookieRepository)
    ↓
Database (DatabaseService)
```

## 使用指南

### 1. 基本使用

#### 在书源页面添加登录按钮

```dart
import 'package:legado_ios/pages/login/login_button_widget.dart';

class BookSourceDetailPage extends StatelessWidget {
  final BookSource bookSource;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(bookSource.bookSourceName),
        actions: [
          LoginButtonWidget(
            bookSource: bookSource,
            onLoginSuccess: () {
              // 登录成功后的回调
              print('登录成功');
            },
            onLogout: () {
              // 退出登录后的回调
              print('已退出登录');
            },
          ),
        ],
      ),
      body: // ...
    );
  }
}
```

#### 在列表中显示登录状态

```dart
import 'package:legado_ios/pages/login/login_button_widget.dart';

ListTile(
  title: Text(bookSource.bookSourceName),
  trailing: LoginStatusIndicator(bookSource: bookSource),
)
```

### 2. 手动调用登录

```dart
import 'package:legado_ios/pages/login/universal_login_page.dart';

// 打开登录页面
Navigator.of(context).push(
  MaterialPageRoute(
    builder: (context) => UniversalLoginPage(
      bookSource: bookSource,
    ),
  ),
);
```

### 3. 检查登录状态

```dart
import 'package:legado_ios/services/login/login_service.dart';

final loginService = LoginService();

// 检查单个书源
final isLoggedIn = await loginService.checkLoginStatus(bookSource);

// 批量检查
final results = await loginService.checkMultipleLoginStatus(bookSources);
```

### 4. 管理Cookie

```dart
import 'package:legado_ios/repositories/cookie_repository.dart';

final cookieRepo = CookieRepository();

// 获取Cookie
final cookie = await cookieRepo.getCookieByUrl(bookSource.bookSourceUrl);

// 保存Cookie
await cookieRepo.saveCookie(Cookie(
  url: bookSource.bookSourceUrl,
  cookie: 'session_id=xxx; token=yyy',
));

// 删除Cookie
await cookieRepo.deleteCookie(bookSource.bookSourceUrl);

// 清空所有Cookie
await cookieRepo.clearAllCookies();
```

## 书源配置示例

### 表单登录

```json
{
  "bookSourceName": "示例书源",
  "bookSourceUrl": "https://example.com",
  "loginUrl": "https://example.com/login",
  "loginUi": "{\"type\":\"form\",\"title\":\"登录\",\"submitUrl\":\"/api/login\",\"submitMethod\":\"POST\",\"fields\":[{\"name\":\"username\",\"label\":\"用户名\",\"type\":\"text\",\"required\":true},{\"name\":\"password\",\"label\":\"密码\",\"type\":\"password\",\"required\":true}]}",
  "loginCheckJs": "cookie.includes('session_id')"
}
```

### WebView登录

```json
{
  "bookSourceName": "示例书源",
  "bookSourceUrl": "https://example.com",
  "loginUrl": "https://example.com/login",
  "loginUi": "{\"type\":\"webview\",\"webviewUrl\":\"https://example.com/login\"}",
  "loginCheckJs": "cookie.includes('auth_token')"
}
```

### 复杂表单示例

```json
{
  "type": "form",
  "title": "用户登录",
  "description": "请输入您的账号信息",
  "submitUrl": "/api/auth/login",
  "submitMethod": "POST",
  "submitText": "立即登录",
  "fields": [
    {
      "name": "username",
      "label": "用户名/邮箱",
      "type": "email",
      "placeholder": "user@example.com",
      "required": true,
      "errorMessage": "请输入有效的邮箱地址"
    },
    {
      "name": "password",
      "label": "密码",
      "type": "password",
      "required": true,
      "minLength": 6,
      "maxLength": 20,
      "helpText": "密码长度为6-20个字符"
    },
    {
      "name": "remember",
      "label": "记住我",
      "type": "checkbox",
      "defaultValue": "true"
    }
  ],
  "verifyJs": "result.code == 200"
}
```

## API参考

### LoginService

```dart
class LoginService {
  // 解析loginUi配置
  LoginUi? parseLoginUi(String? loginUiStr);

  // 执行表单登录
  Future<LoginResult> executeFormLogin(
    BookSource bookSource,
    LoginUi loginUi,
    Map<String, String> formData,
  );

  // 保存WebView登录结果
  Future<LoginResult> saveWebViewLogin(
    BookSource bookSource,
    String cookie,
  );

  // 检查登录状态
  Future<bool> checkLoginStatus(BookSource bookSource);

  // 获取Cookie
  Future<String?> getCookie(BookSource bookSource);

  // 登出
  Future<void> logout(BookSource bookSource);

  // 批量检查登录状态
  Future<Map<String, bool>> checkMultipleLoginStatus(
    List<BookSource> bookSources,
  );

  // 测试登录配置
  Future<Map<String, dynamic>> testLoginConfig(
    BookSource bookSource,
    Map<String, String> testData,
  );
}
```

### LoginProvider

```dart
class LoginProvider with ChangeNotifier {
  // 初始化登录
  Future<void> initLogin(BookSource source);

  // 检查登录状态
  Future<void> checkLoginStatus();

  // 更新表单字段
  void updateFormField(String fieldName, String value);

  // 执行登录
  Future<bool> login();

  // 保存WebView登录结果
  Future<bool> saveWebViewLogin(String cookie);

  // 登出
  Future<void> logout();

  // 获取Cookie
  Future<String?> getCookie();

  // Getters
  BookSource? get currentSource;
  LoginUi? get loginUi;
  LoginStatus get loginStatus;
  bool get isLoggedIn;
  bool get needsLogin;
  String? get error;
}
```

### CookieRepository

```dart
class CookieRepository {
  // 获取Cookie
  Future<Cookie?> getCookieByUrl(String url);
  Future<List<Cookie>> getCookiesByDomain(String domain);
  Future<List<Cookie>> getAllCookies();

  // 保存Cookie
  Future<void> saveCookie(Cookie cookie);
  Future<void> saveCookies(List<Cookie> cookies);

  // 更新Cookie
  Future<void> updateCookie(Cookie cookie);
  Future<void> mergeCookie(String url, String newCookie);

  // 删除Cookie
  Future<void> deleteCookie(String url);
  Future<void> deleteCookiesByDomain(String domain);
  Future<void> clearAllCookies();

  // 工具方法
  Future<bool> hasCookie(String url);
  Future<Map<String, int>> getCookieStatistics();
  Future<void> cleanupCookies();
}
```

## 注意事项

### 1. 安全性

- Cookie以明文存储在SQLite数据库中
- 建议用户不要在不安全的设备上使用登录功能
- 敏感书源应使用HTTPS

### 2. 性能考虑

- 登录状态会被缓存在内存中
- 批量检查登录状态时应控制并发数
- Cookie统计查询会遍历整个表，大量数据时可能较慢

### 3. 兼容性

- WebView登录需要`webview_flutter`包
- JavaScript执行依赖`flutter_js`包
- 某些复杂的登录流程可能需要额外处理

### 4. 错误处理

- 网络错误会自动捕获并显示
- 登录失败会返回详细的错误信息
- Cookie提取失败会提示用户手动刷新

## 集成检查清单

- [ ] 已添加登录按钮到书源列表页
- [ ] 已添加登录按钮到书源详情页
- [ ] 在网络请求中注入Cookie
- [ ] 处理401/403自动跳转登录
- [ ] 实现登录成功后的回调处理
- [ ] 添加批量登录状态检查
- [ ] 实现Cookie查看和管理功能
- [ ] 添加登录配置测试功能

## 测试建议

1. **单元测试**
   - Cookie CRUD操作
   - LoginUi配置解析
   - 表单验证逻辑

2. **集成测试**
   - 完整的登录流程
   - Cookie提取和保存
   - 登录状态检测

3. **UI测试**
   - 表单输入和验证
   - WebView加载和交互
   - 错误提示显示

## 已知问题

1. WebView在iOS模拟器上可能无法正确加载某些网站
2. 某些书源的Cookie可能包含特殊字符，需要额外处理
3. 登录状态缓存在应用重启后会失效

## 未来改进

- [ ] 支持验证码识别
- [ ] 支持多账号管理
- [ ] 添加自动续期功能
- [ ] 实现Cookie加密存储
- [ ] 支持OAuth登录
- [ ] 添加登录历史记录

## 贡献

如有问题或建议，请提交Issue或Pull Request。

## 许可证

本项目遵循GPL-3.0许可证。
