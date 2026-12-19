// 登录功能集成示例
// 此文件展示了如何在现有页面中集成登录功能

import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/login_provider.dart';
import 'package:legado_ios/services/login/login_service.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/utils/app_router.dart';

/// 示例1: 在书源列表中集成登录状态指示器
class BookSourceListExample extends StatelessWidget {
  final List<BookSource> bookSources;

  const BookSourceListExample({super.key, required this.bookSources});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: bookSources.length,
      itemBuilder: (context, index) {
        final source = bookSources[index];
        return ListTile(
          leading: LoginStatusIndicator(bookSource: source),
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
          onTap: () {
            // 打开书源详情 - 使用 go_router 导航到书源编辑页
            context.goToSourceEdit(source.bookSourceUrl);
          },
        );
      },
    );
  }
}

/// 示例2: 在书源详情页集成完整登录功能
class BookSourceDetailExample extends StatefulWidget {
  final BookSource bookSource;

  const BookSourceDetailExample({super.key, required this.bookSource});

  @override
  State<BookSourceDetailExample> createState() =>
      _BookSourceDetailExampleState();
}

class _BookSourceDetailExampleState extends State<BookSourceDetailExample> {
  final LoginService _loginService = LoginService();
  bool _isLoggedIn = false;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _checkLoginStatus();
  }

  Future<void> _checkLoginStatus() async {
    setState(() => _isLoading = true);
    _isLoggedIn = await _loginService.checkLoginStatus(widget.bookSource);
    setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.bookSource.bookSourceName),
        actions: [
          if (widget.bookSource.loginUrl != null)
            LoginButtonWidget(
              bookSource: widget.bookSource,
              onLoginSuccess: () {
                _checkLoginStatus();
              },
              onLogout: () {
                _checkLoginStatus();
              },
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 登录状态卡片
            if (widget.bookSource.loginUrl != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _isLoggedIn ? Icons.lock_open : Icons.lock,
                            color: _isLoggedIn ? Colors.green : Colors.grey,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _isLoggedIn ? '已登录' : '未登录',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          if (_isLoading)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      if (!_isLoggedIn) ...[
                        const SizedBox(height: 8),
                        const Text(
                          '该书源需要登录才能访问',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 书源信息
            _buildInfoItem('书源URL', widget.bookSource.bookSourceUrl),
            _buildInfoItem('书源分组', widget.bookSource.bookSourceGroup ?? '无'),
            if (widget.bookSource.loginUrl != null)
              _buildInfoItem('登录URL', widget.bookSource.loginUrl!),
            _buildInfoItem('状态', widget.bookSource.enabled ? '已启用' : '已禁用'),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 14)),
        ],
      ),
    );
  }
}

/// 示例3: 在网络请求中自动注入Cookie
class NetworkRequestExample {
  final LoginService _loginService = LoginService();

  /// 发起需要登录的网络请求
  Future<String?> fetchContentWithLogin(
    BookSource bookSource,
    String url,
  ) async {
    // 1. 检查登录状态
    final isLoggedIn = await _loginService.checkLoginStatus(bookSource);

    if (!isLoggedIn && bookSource.loginUrl != null) {
      // 需要登录但未登录
      throw Exception('需要先登录书源: ${bookSource.bookSourceName}');
    }

    // 2. 获取Cookie
    final cookie = await _loginService.getCookie(bookSource);

    // 3. 构建请求头
    final headers = <String, String>{
      'User-Agent': 'Legado/3.0',
      'Accept': 'text/html,application/xhtml+xml,application/xml',
    };

    if (cookie != null && cookie.isNotEmpty) {
      headers['Cookie'] = cookie;
    }

    // 4. 发起请求（伪代码）
    // final response = await http.get(Uri.parse(url), headers: headers);
    // return response.body;

    return null; // 示例返回
  }

  /// 处理401/403错误自动跳转登录
  Future<void> handleUnauthorizedError(
    BuildContext context,
    BookSource bookSource,
  ) async {
    // 显示登录提示
    final shouldLogin = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('需要登录'),
        content: Text('${bookSource.bookSourceName} 需要登录才能访问，是否立即登录？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('登录'),
          ),
        ],
      ),
    );

    if (shouldLogin == true && context.mounted) {
      // 跳转到登录页
      final result = await context.pushToUniversalLogin(bookSource);

      if (result == true) {
        // 登录成功，可以重试请求
        AppLogger.instance.debug('登录成功，可以重试请求');
      }
    }
  }
}

/// 示例4: 批量检查和管理多个书源的登录状态
class LoginManagementExample extends StatefulWidget {
  final List<BookSource> bookSources;

  const LoginManagementExample({super.key, required this.bookSources});

  @override
  State<LoginManagementExample> createState() => _LoginManagementExampleState();
}

class _LoginManagementExampleState extends State<LoginManagementExample> {
  final LoginService _loginService = LoginService();
  Map<String, bool> _loginStatuses = {};
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _checkAllLoginStatus();
  }

  Future<void> _checkAllLoginStatus() async {
    setState(() => _isLoading = true);

    final sourcesNeedLogin = widget.bookSources
        .where((s) => s.loginUrl != null)
        .toList();

    _loginStatuses = await _loginService.checkMultipleLoginStatus(
      sourcesNeedLogin,
    );

    setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    final sourcesNeedLogin = widget.bookSources
        .where((s) => s.loginUrl != null)
        .toList();

    if (sourcesNeedLogin.isEmpty) {
      return const Center(child: Text('没有需要登录的书源'));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('登录管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _checkAllLoginStatus,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: sourcesNeedLogin.length,
              itemBuilder: (context, index) {
                final source = sourcesNeedLogin[index];
                final isLoggedIn =
                    _loginStatuses[source.bookSourceUrl] ?? false;

                return ListTile(
                  leading: Icon(
                    isLoggedIn ? Icons.check_circle : Icons.error_outline,
                    color: isLoggedIn ? Colors.green : Colors.red,
                  ),
                  title: Text(source.bookSourceName),
                  subtitle: Text(isLoggedIn ? '已登录' : '未登录'),
                  trailing: TextButton(
                    onPressed: () => _openLoginPage(source),
                    child: Text(isLoggedIn ? '重新登录' : '登录'),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _openLoginPage(BookSource source) async {
    final result = await context.pushToUniversalLogin(source);

    if (result == true) {
      // 刷新登录状态
      _checkAllLoginStatus();
    }
  }
}

/// 示例5: 使用Provider方式集成登录
class LoginWithProviderExample extends StatelessWidget {
  final BookSource bookSource;

  const LoginWithProviderExample({super.key, required this.bookSource});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => LoginProvider()..initLogin(bookSource),
      child: Scaffold(
        appBar: AppBar(title: Text(bookSource.bookSourceName)),
        body: Consumer<LoginProvider>(
          builder: (context, loginProvider, child) {
            if (loginProvider.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    loginProvider.isLoggedIn
                        ? Icons.check_circle
                        : Icons.error_outline,
                    size: 64,
                    color: loginProvider.isLoggedIn
                        ? Colors.green
                        : Colors.grey,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    loginProvider.isLoggedIn ? '已登录' : '未登录',
                    style: const TextStyle(fontSize: 24),
                  ),
                  if (loginProvider.error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      loginProvider.error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  const SizedBox(height: 32),
                  ElevatedButton(
                    onPressed: () {
                      context.pushToUniversalLogin(bookSource);
                    },
                    child: Text(loginProvider.isLoggedIn ? '重新登录' : '登录'),
                  ),
                  if (loginProvider.isLoggedIn) ...[
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () => loginProvider.logout(),
                      child: const Text('退出登录'),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
