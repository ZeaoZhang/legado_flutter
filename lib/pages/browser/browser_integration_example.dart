import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/browser/browser_config.dart';
import 'package:legado_ios/pages/browser/book_source_browser_page.dart';
import 'package:legado_ios/pages/browser/browser_page.dart';

/// 浏览器集成示例
///
/// 演示如何在应用中集成和使用浏览器功能
class BrowserIntegrationExample extends StatelessWidget {
  /// 构造函数
  const BrowserIntegrationExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('浏览器功能示例')),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: <Widget>[
          _buildSection(
            context,
            '基础浏览器',
            '打开一个简单的网页浏览器',
            () => _openBasicBrowser(context),
          ),
          const SizedBox(height: 16.0),
          _buildSection(
            context,
            '调试浏览器',
            '打开带有调试功能的浏览器',
            () => _openDebugBrowser(context),
          ),
          const SizedBox(height: 16.0),
          _buildSection(
            context,
            '书源调试浏览器',
            '打开专门用于书源调试的浏览器',
            () => _openBookSourceBrowser(context),
          ),
          const SizedBox(height: 16.0),
          _buildSection(
            context,
            '自定义配置浏览器',
            '打开带有自定义配置的浏览器',
            () => _openCustomBrowser(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    String title,
    String description,
    VoidCallback onTap,
  ) {
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16.0,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8.0),
              Text(
                description,
                style: const TextStyle(fontSize: 14.0, color: Colors.grey),
              ),
              const SizedBox(height: 8.0),
              const Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[Icon(Icons.arrow_forward, size: 18.0)],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 打开基础浏览器
  void _openBasicBrowser(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            const BrowserPage(initialUrl: 'https://www.google.com'),
      ),
    );
  }

  /// 打开调试浏览器
  void _openDebugBrowser(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const BrowserPage(
          initialUrl: 'https://www.example.com',
          config: BrowserConfig(
            enableJsDebug: true,
            enableNetworkLog: true,
            enableConsoleLog: true,
          ),
        ),
      ),
    );
  }

  /// 打开书源调试浏览器
  void _openBookSourceBrowser(BuildContext context) {
    // 创建一个示例书源
    final BookSource exampleSource = BookSource(
      bookSourceName: '示例书源',
      bookSourceUrl: 'https://www.example.com',
      bookSourceType: 0,
      enabled: true,
      enabledExplore: false,
      header: 'User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
    );

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookSourceBrowserPage(
          bookSource: exampleSource,
          initialUrl: 'https://www.example.com',
        ),
      ),
    );
  }

  /// 打开自定义配置浏览器
  void _openCustomBrowser(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BrowserPage(
          initialUrl: 'https://m.baidu.com',
          config: const BrowserConfig(
            enableJavaScript: true,
            enableDomStorage: true,
            enableCookies: true,
            enableDesktopMode: true, // 桌面模式
            enableJsDebug: true,
            enableNetworkLog: true,
            enableAdBlock: false,
            textZoom: 120, // 文字缩放120%
          ),
          onCookieExtracted: (String url, String cookie) {
            // Cookie提取回调
            AppLogger.instance.debug('提取到Cookie: $url -> $cookie');
          },
        ),
      ),
    );
  }
}

/// 使用示例
///
/// 在书源编辑页面中集成浏览器：
/// ```dart
/// // 在书源编辑页面的工具栏添加浏览器按钮
/// IconButton(
///   icon: const Icon(Icons.web),
///   onPressed: () {
///     Navigator.of(context).push(
///       MaterialPageRoute<void>(
///         builder: (BuildContext context) => BookSourceBrowserPage(
///           bookSource: currentBookSource,
///           initialUrl: currentBookSource.bookSourceUrl,
///         ),
///       ),
///     );
///   },
///   tooltip: '浏览器调试',
/// )
/// ```
///
/// 在书源规则测试中使用浏览器：
/// ```dart
/// // 测试搜索规则
/// final String testUrl = bookSource.ruleSearch?.url ?? '';
/// Navigator.of(context).push(
///   MaterialPageRoute<void>(
///     builder: (BuildContext context) => BrowserPage(
///       initialUrl: testUrl,
///       title: '测试搜索规则',
///       config: const BrowserConfig(
///         enableJsDebug: true,
///         enableConsoleLog: true,
///       ),
///     ),
///   ),
/// );
/// ```
///
/// 在登录流程中使用浏览器：
/// ```dart
/// // 打开登录页面
/// final String? cookie = await Navigator.of(context).push<String>(
///   MaterialPageRoute<String>(
///     builder: (BuildContext context) => BrowserPage(
///       initialUrl: bookSource.loginUrl ?? bookSource.bookSourceUrl,
///       title: '登录: ${bookSource.bookSourceName}',
///       onCookieExtracted: (String url, String cookie) {
///         Navigator.of(context).pop(cookie);
///       },
///     ),
///   ),
/// );
///
/// if (cookie != null) {
///   // 保存Cookie
///   await cookieRepository.saveCookie(bookSource.bookSourceUrl, cookie);
/// }
/// ```
