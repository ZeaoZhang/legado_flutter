import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/browser/browser_config.dart';
import 'package:legado_ios/pages/browser/browser_page.dart';

/// 书源调试浏览器页面
///
/// 专门用于书源调试的浏览器，提供以下功能：
/// - 自动注入Cookie
/// - JavaScript规则测试
/// - 网页元素提取
/// - 登录状态管理
class BookSourceBrowserPage extends StatefulWidget {
  /// 构造函数
  const BookSourceBrowserPage({
    super.key,
    required this.bookSource,
    this.initialUrl,
  });

  /// 书源
  final BookSource bookSource;

  /// 初始URL
  final String? initialUrl;

  @override
  State<BookSourceBrowserPage> createState() => _BookSourceBrowserPageState();
}

class _BookSourceBrowserPageState extends State<BookSourceBrowserPage> {
  late String _currentUrl;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl ?? widget.bookSource.bookSourceUrl;
  }

  @override
  Widget build(BuildContext context) {
    return BrowserPage(
      initialUrl: _currentUrl,
      title: '调试: ${widget.bookSource.bookSourceName}',
      config: BrowserConfig(
        enableJavaScript: true,
        enableDomStorage: true,
        enableCookies: true,
        enableJsDebug: true,
        enableNetworkLog: true,
        enableConsoleLog: true,
        userAgent:
            widget.bookSource.header != null &&
                widget.bookSource.header!.isNotEmpty
            ? _extractUserAgent(widget.bookSource.header!)
            : null,
      ),
      onCookieExtracted: _onCookieExtracted,
    );
  }

  /// 提取UserAgent
  String? _extractUserAgent(String header) {
    try {
      // 尝试从header中提取User-Agent
      final RegExp regex = RegExp(
        r'User-Agent[:\s]+([^\n\r]+)',
        caseSensitive: false,
      );
      final Match? match = regex.firstMatch(header);
      return match?.group(1)?.trim();
    } catch (e) {
      return null;
    }
  }

  /// Cookie提取回调
  void _onCookieExtracted(String url, String cookie) {
    // 显示提取结果对话框
    _showCookieExtractedDialog(url, cookie);
  }

  void _showCookieExtractedDialog(String url, String cookie) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Cookie已提取'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'URL:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SelectableText(url, style: const TextStyle(fontSize: 12.0)),
                const SizedBox(height: 12.0),
                const Text(
                  'Cookie:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4.0),
                Container(
                  padding: const EdgeInsets.all(8.0),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4.0),
                  ),
                  child: SelectableText(
                    cookie.isEmpty ? '(空)' : cookie,
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                const SizedBox(height: 12.0),
                Text(
                  '提示：Cookie已自动保存到数据库，可在书源中使用。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }
}
