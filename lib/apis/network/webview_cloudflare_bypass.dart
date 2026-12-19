import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart' as legado_cookie;
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// WebView Cloudflare 绕过结果
class CloudflareBypassResult {
  final bool success;
  final String? error;
  final Map<String, legado_cookie.CookieData>? cookies;

  CloudflareBypassResult({required this.success, this.error, this.cookies});
}

/// WebView Cloudflare 绕过服务
///
/// 使用 WebView 执行 Cloudflare JavaScript 挑战
/// 提取通过验证后的 Cookie
class WebViewCloudflareBypass {
  /// 使用 HeadlessInAppWebView 绕过 Cloudflare
  ///
  /// [url] 目标 URL
  /// [timeout] 超时时间（默认 30 秒）
  /// [userAgent] 自定义 User-Agent
  ///
  /// 返回：CloudflareBypassResult
  static Future<CloudflareBypassResult> bypassWithHeadless({
    required String url,
    Duration timeout = const Duration(seconds: 30),
    String? userAgent,
  }) async {
    final completer = Completer<CloudflareBypassResult>();
    HeadlessInAppWebView? headlessWebView;

    try {
      final uri = Uri.parse(url);
      final domain = uri.host;

      AppLogger.instance.info(
        '[WebViewCloudflareBypass] 开始 Cloudflare 绕过: $url',
      );

      // 创建 HeadlessInAppWebView
      headlessWebView = HeadlessInAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          userAgent: userAgent,
          javaScriptEnabled: true,
          javaScriptCanOpenWindowsAutomatically: true,
          useOnLoadResource: false,
          useShouldOverrideUrlLoading: false,
          mediaPlaybackRequiresUserGesture: false,
          allowFileAccessFromFileURLs: true,
          allowUniversalAccessFromFileURLs: true,
          clearCache: false, // 保留 Cache
          cacheEnabled: true,
        ),
        onLoadStart: (controller, url) {
          AppLogger.instance.debug('[WebViewCloudflareBypass] 加载开始: $url');
        },
        onLoadStop: (controller, url) async {
          AppLogger.instance.debug('[WebViewCloudflareBypass] 加载完成: $url');

          // 等待 1 秒确保 JavaScript 执行完成
          await Future.delayed(const Duration(seconds: 1));

          // 检查页面标题（Cloudflare 挑战页面标题通常为 "Just a moment..."）
          final title = await controller.getTitle();
          if (title == null || title.contains('Just a moment')) {
            AppLogger.instance.debug(
              '[WebViewCloudflareBypass] 仍在等待 Cloudflare 验证...',
            );
            return;
          }

          // 提取 Cookie
          final cookieManager = CookieManager.instance();
          final cookies = await cookieManager.getCookies(
            url: WebUri(url.toString()),
          );

          if (cookies.isEmpty) {
            completer.complete(
              CloudflareBypassResult(success: false, error: '未能获取 Cookie'),
            );
            return;
          }

          // 转换为 CookieData
          final cookieMap = <String, legado_cookie.CookieData>{};
          for (final cookie in cookies) {
            cookieMap[cookie.name] = legado_cookie.CookieData(
              name: cookie.name,
              value: cookie.value,
              domain: cookie.domain ?? domain,
              path: cookie.path ?? '/',
              expires: cookie.expiresDate != null
                  ? DateTime.fromMillisecondsSinceEpoch(cookie.expiresDate!)
                  : null,
              httpOnly: cookie.isHttpOnly ?? false,
              secure: cookie.isSecure ?? false,
            );
          }

          // 检查是否包含 cf_clearance
          final hasClearance = cookieMap.containsKey('cf_clearance');

          if (hasClearance) {
            AppLogger.instance.info(
              '[WebViewCloudflareBypass] Cloudflare 绕过成功 (获取 cf_clearance)',
            );
            completer.complete(
              CloudflareBypassResult(success: true, cookies: cookieMap),
            );
          } else {
            AppLogger.instance.warning(
              '[WebViewCloudflareBypass] 未获取到 cf_clearance Cookie',
            );
            completer.complete(
              CloudflareBypassResult(
                success: false,
                error: '未获取到 cf_clearance Cookie',
                cookies: cookieMap,
              ),
            );
          }
        },
        onReceivedError: (controller, request, error) {
          AppLogger.instance.error(
            '[WebViewCloudflareBypass] 加载错误: ${error.description}',
          );
          if (!completer.isCompleted) {
            completer.complete(
              CloudflareBypassResult(success: false, error: error.description),
            );
          }
        },
        onConsoleMessage: (controller, consoleMessage) {
          AppLogger.instance.debug(
            '[WebViewCloudflareBypass] Console: ${consoleMessage.message}',
          );
        },
      );

      // 启动 HeadlessInAppWebView
      await headlessWebView.run();

      // 设置超时
      Timer(timeout, () {
        if (!completer.isCompleted) {
          AppLogger.instance.warning('[WebViewCloudflareBypass] 绕过超时');
          completer.complete(
            CloudflareBypassResult(success: false, error: '超时'),
          );
        }
      });

      final result = await completer.future;

      // 清理
      await headlessWebView.dispose();

      return result;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[WebViewCloudflareBypass] 绕过失败', e, stackTrace);

      // 清理
      if (headlessWebView != null) {
        await headlessWebView.dispose();
      }

      return CloudflareBypassResult(success: false, error: e.toString());
    }
  }

  /// 显示 WebView Dialog 让用户手动完成验证
  ///
  /// [context] BuildContext
  /// [url] 目标 URL
  /// [userAgent] 自定义 User-Agent
  ///
  /// 返回：CloudflareBypassResult
  static Future<CloudflareBypassResult?> bypassWithDialog({
    required BuildContext context,
    required String url,
    String? userAgent,
  }) async {
    return showDialog<CloudflareBypassResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          _CloudflareBypassDialog(url: url, userAgent: userAgent),
    );
  }
}

/// Cloudflare 绕过 Dialog
class _CloudflareBypassDialog extends StatefulWidget {
  final String url;
  final String? userAgent;

  const _CloudflareBypassDialog({required this.url, this.userAgent});

  @override
  State<_CloudflareBypassDialog> createState() =>
      _CloudflareBypassDialogState();
}

class _CloudflareBypassDialogState extends State<_CloudflareBypassDialog> {
  InAppWebViewController? _webViewController;
  bool _isLoading = true;
  String _currentUrl = '';

  @override
  Widget build(BuildContext context) {
    final dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.7,
      minHeight: 320,
      maxHeight: 620,
    );

    return AlertDialog(
      title: const Text('Cloudflare 人机验证'),
      content: SizedBox(
        width: MediaQuery.of(context).size.width * 0.9,
        height: dialogHeight,
        child: Column(
          children: [
            if (_isLoading)
              const LinearProgressIndicator()
            else
              const SizedBox(height: 4),
            Expanded(
              child: InAppWebView(
                initialUrlRequest: URLRequest(url: WebUri(widget.url)),
                initialSettings: InAppWebViewSettings(
                  userAgent: widget.userAgent,
                  javaScriptEnabled: true,
                  javaScriptCanOpenWindowsAutomatically: true,
                  clearCache: false,
                  cacheEnabled: true,
                ),
                onWebViewCreated: (controller) {
                  _webViewController = controller;
                },
                onLoadStart: (controller, url) {
                  setState(() {
                    _isLoading = true;
                    _currentUrl = url.toString();
                  });
                },
                onLoadStop: (controller, url) async {
                  setState(() {
                    _isLoading = false;
                    _currentUrl = url.toString();
                  });

                  // 检查是否通过验证
                  final title = await controller.getTitle();
                  if (title != null && !title.contains('Just a moment')) {
                    // 自动提取 Cookie 并关闭
                    await _extractAndComplete(url.toString());
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '当前: $_currentUrl',
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(
              context,
            ).pop(CloudflareBypassResult(success: false, error: '用户取消'));
          },
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () async {
            await _extractAndComplete(_currentUrl);
          },
          child: const Text('完成'),
        ),
      ],
    );
  }

  Future<void> _extractAndComplete(String url) async {
    try {
      if (_webViewController == null) {
        Navigator.of(
          context,
        ).pop(CloudflareBypassResult(success: false, error: 'WebView 未初始化'));
        return;
      }

      final uri = Uri.parse(url);
      final domain = uri.host;

      // 提取 Cookie
      final cookieManager = CookieManager.instance();
      final cookies = await cookieManager.getCookies(url: WebUri(url));

      if (!mounted) return;

      if (cookies.isEmpty) {
        Navigator.of(
          context,
        ).pop(CloudflareBypassResult(success: false, error: '未能获取 Cookie'));
        return;
      }

      // 转换为 CookieData
      final cookieMap = <String, legado_cookie.CookieData>{};
      for (final cookie in cookies) {
        cookieMap[cookie.name] = legado_cookie.CookieData(
          name: cookie.name,
          value: cookie.value,
          domain: cookie.domain ?? domain,
          path: cookie.path ?? '/',
          expires: cookie.expiresDate != null
              ? DateTime.fromMillisecondsSinceEpoch(cookie.expiresDate!)
              : null,
          httpOnly: cookie.isHttpOnly ?? false,
          secure: cookie.isSecure ?? false,
        );
      }

      if (!mounted) return;
      Navigator.of(
        context,
      ).pop(CloudflareBypassResult(success: true, cookies: cookieMap));
    } catch (e) {
      if (!mounted) return;
      Navigator.of(
        context,
      ).pop(CloudflareBypassResult(success: false, error: e.toString()));
    }
  }
}
