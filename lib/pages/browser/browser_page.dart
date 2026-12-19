import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:legado_ios/models/browser/browser_config.dart';
import 'package:legado_ios/providers/browser_provider.dart';
import 'package:legado_ios/services/browser/browser_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/pages/browser/widgets/browser_app_bar.dart';
import 'package:legado_ios/pages/browser/widgets/browser_debug_panel.dart';
import 'package:legado_ios/pages/browser/widgets/browser_menu.dart';

/// 浏览器页面
///
/// 提供完整的浏览器功能，包括：
/// - WebView浏览
/// - JavaScript调试
/// - Cookie管理
/// - 网络请求监控
/// - 书源调试
class BrowserPage extends StatefulWidget {
  /// 构造函数
  const BrowserPage({
    super.key,
    this.initialUrl,
    this.title,
    this.config,
    this.onCookieExtracted,
  });

  /// 初始URL
  final String? initialUrl;

  /// 页面标题
  final String? title;

  /// 浏览器配置
  final BrowserConfig? config;

  /// Cookie提取回调
  final void Function(String url, String cookie)? onCookieExtracted;

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  late final BrowserProvider _provider;
  final TextEditingController _urlController = TextEditingController();
  final FocusNode _urlFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _provider = BrowserProvider(
      browserService: BrowserService(databaseService: DatabaseService()),
    );

    // 初始化浏览器
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _provider.initialize(
        initialUrl: widget.initialUrl,
        config: widget.config,
      );
    });

    // 监听URL变化
    _provider.addListener(_onProviderChanged);
  }

  @override
  void dispose() {
    _provider.removeListener(_onProviderChanged);
    _provider.dispose();
    _urlController.dispose();
    _urlFocusNode.dispose();
    super.dispose();
  }

  void _onProviderChanged() {
    if (_provider.currentUrl != _urlController.text &&
        !_urlFocusNode.hasFocus) {
      _urlController.text = _provider.currentUrl;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<BrowserProvider>.value(
      value: _provider,
      child: Scaffold(
        appBar: BrowserAppBar(
          title: widget.title,
          urlController: _urlController,
          urlFocusNode: _urlFocusNode,
          onSubmit: (String url) {
            _provider.loadUrl(url);
            _urlFocusNode.unfocus();
          },
        ),
        body: _buildBody(),
        bottomNavigationBar: _buildBottomBar(),
      ),
    );
  }

  Widget _buildBody() {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        if (provider.controller == null) {
          return const Center(child: CircularProgressIndicator());
        }

        return Column(
          children: <Widget>[
            // 加载进度条
            if (provider.isLoading)
              LinearProgressIndicator(
                value: provider.loadingProgress / 100.0,
              ),

            // WebView
            Expanded(
              child: Stack(
                children: <Widget>[
                  WebViewWidget(controller: provider.controller!),

                  // 调试面板
                  if (provider.showDebugPanel) const BrowserDebugPanel(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBottomBar() {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        return Container(
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 4.0,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  // 后退
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: provider.canGoBack
                        ? () => provider.goBack()
                        : null,
                    tooltip: '后退',
                  ),

                  // 前进
                  IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: provider.canGoForward
                        ? () => provider.goForward()
                        : null,
                    tooltip: '前进',
                  ),

                  // 刷新
                  IconButton(
                    icon: Icon(
                      provider.isLoading ? Icons.close : Icons.refresh,
                    ),
                    onPressed: () {
                      if (provider.isLoading) {
                        provider.stopLoading();
                      } else {
                        provider.reload();
                      }
                    },
                    tooltip: provider.isLoading ? '停止' : '刷新',
                  ),

                  // 主页
                  IconButton(
                    icon: const Icon(Icons.home),
                    onPressed: () {
                      if (widget.initialUrl != null) {
                        provider.loadUrl(widget.initialUrl!);
                      }
                    },
                    tooltip: '主页',
                  ),

                  // 菜单
                  BrowserMenu(
                    onExtractCookie: () async {
                      await provider.extractAndSaveCookies();
                      if (mounted && widget.onCookieExtracted != null) {
                        final String? cookies = await provider
                            .executeJavaScript('document.cookie');
                        if (cookies != null) {
                          widget.onCookieExtracted!(
                            provider.currentUrl,
                            cookies,
                          );
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
