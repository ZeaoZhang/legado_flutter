# 登录功能快速开始指南

## 5分钟快速集成

### 1. 添加登录按钮到书源列表

```dart
import 'package:legado_ios/pages/login/login_button_widget.dart';

// 在 ListTile 的 trailing 位置添加
ListTile(
  title: Text(bookSource.bookSourceName),
  trailing: LoginButtonWidget(
    bookSource: bookSource,
    onLoginSuccess: () {
      // 登录成功回调
      print('登录成功');
    },
  ),
);
```

### 2. 在网络请求中注入 Cookie

```dart
import 'package:legado_ios/services/login/login_service.dart';

final loginService = LoginService();

// 获取 Cookie
final cookie = await loginService.getCookie(bookSource);

// 添加到请求头
final headers = {
  'Cookie': cookie ?? '',
  'User-Agent': 'Legado/3.0',
};

// 发起请求
final response = await http.get(url, headers: headers);
```

### 3. 检查登录状态

```dart
import 'package:legado_ios/services/login/login_service.dart';

final loginService = LoginService();

// 检查单个书源
final isLoggedIn = await loginService.checkLoginStatus(bookSource);

if (!isLoggedIn && bookSource.loginUrl != null) {
  // 跳转登录页面
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => UniversalLoginPage(bookSource: bookSource),
    ),
  );
}
```

## 书源配置示例

### 简单表单登录

```json
{
  "bookSourceName": "示例书源",
  "bookSourceUrl": "https://example.com",
  "loginUrl": "https://example.com/login",
  "loginUi": "{\"type\":\"form\",\"submitUrl\":\"/api/login\",\"fields\":[{\"name\":\"username\",\"label\":\"用户名\",\"type\":\"text\",\"required\":true},{\"name\":\"password\",\"label\":\"密码\",\"type\":\"password\",\"required\":true}]}",
  "loginCheckJs": "cookie.includes('token')"
}
```

### WebView 登录

```json
{
  "bookSourceName": "示例书源",
  "loginUrl": "https://example.com/login",
  "loginUi": "{\"type\":\"webview\",\"webviewUrl\":\"https://example.com/login\"}",
  "loginCheckJs": "cookie.includes('session')"
}
```

## 常见问题

### Q1: 如何判断书源是否需要登录？

A: 检查 `bookSource.loginUrl` 是否不为空：

```dart
if (bookSource.loginUrl != null) {
  // 需要登录
}
```

### Q2: 如何在请求失败时自动跳转登录？

A: 捕获 401/403 错误并提示用户登录：

```dart
try {
  final response = await http.get(url);
  if (response.statusCode == 401 || response.statusCode == 403) {
    // 显示登录对话框
    showLoginDialog(context, bookSource);
  }
} catch (e) {
  // 处理错误
}
```

### Q3: 如何查看当前 Cookie？

A: 使用 LoginProvider 或 LoginService：

```dart
// 方式1：使用 Service
final cookie = await loginService.getCookie(bookSource);
print(cookie);

// 方式2：使用 Provider
final provider = Provider.of<LoginProvider>(context);
final cookie = await provider.getCookie();
print(cookie);
```

### Q4: 如何测试登录配置是否正确？

A: 使用 `testLoginConfig` 方法：

```dart
final testData = {
  'username': 'test',
  'password': 'password123',
};

final result = await loginService.testLoginConfig(bookSource, testData);

if (result['success']) {
  print('登录配置正确');
} else {
  print('错误: ${result['error']}');
}
```

## 完整集成示例

```dart
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/login/universal_login_page.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/login/login_service.dart';

class BookSourceListPage extends StatefulWidget {
  @override
  State<BookSourceListPage> createState() => _BookSourceListPageState();
}

class _BookSourceListPageState extends State<BookSourceListPage> {
  final LoginService _loginService = LoginService();
  List<BookSource> _bookSources = [];

  @override
  void initState() {
    super.initState();
    _loadBookSources();
  }

  Future<void> _loadBookSources() async {
    // 加载书源列表
    // _bookSources = await bookSourceRepository.getAllBookSources();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('书源列表'),
      ),
      body: ListView.builder(
        itemCount: _bookSources.length,
        itemBuilder: (context, index) {
          final source = _bookSources[index];
          return ListTile(
            leading: source.loginUrl != null
                ? LoginStatusIndicator(bookSource: source)
                : null,
            title: Text(source.bookSourceName),
            subtitle: Text(source.bookSourceUrl),
            trailing: LoginButtonWidget(
              bookSource: source,
              onLoginSuccess: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${source.bookSourceName} 登录成功')),
                );
              },
            ),
            onTap: () => _openBookSourceDetail(source),
          );
        },
      ),
    );
  }

  Future<void> _openBookSourceDetail(BookSource source) async {
    // 检查是否需要登录
    if (source.loginUrl != null) {
      final isLoggedIn = await _loginService.checkLoginStatus(source);
      if (!isLoggedIn) {
        // 提示登录
        final shouldLogin = await _showLoginPrompt(source);
        if (shouldLogin == true) {
          final success = await _openLoginPage(source);
          if (!success) return;
        }
      }
    }

    // 打开详情页
    // Navigator.push(...);
  }

  Future<bool?> _showLoginPrompt(BookSource source) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('需要登录'),
        content: Text('${source.bookSourceName} 需要登录，是否立即登录？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('登录'),
          ),
        ],
      ),
    );
  }

  Future<bool> _openLoginPage(BookSource source) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => UniversalLoginPage(bookSource: source),
      ),
    );
    return result ?? false;
  }
}
```

## 下一步

- 查看 [完整文档](README.md) 了解所有功能
- 查看 [集成示例](login_integration_example.dart) 了解更多用法
- 查看 [API 参考](README.md#api参考) 了解所有接口

## 需要帮助？

如有问题，请查看：
1. [README.md](README.md) - 完整功能文档
2. [login_integration_example.dart](login_integration_example.dart) - 详细集成示例
3. GitHub Issues - 提交问题和建议
