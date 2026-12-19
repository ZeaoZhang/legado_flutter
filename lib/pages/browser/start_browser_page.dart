import 'package:legado_ios/services/network/cookie_sync_manager.dart';
import 'package:flutter/foundation.dart'
    show Factory, TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, OneSequenceGestureRecognizer;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// startBrowser 可见页面（对齐 legado Android WebViewActivity 语义）
///
/// - 提供标题栏、加载进度、完成按钮
/// - 支持 startBrowserAwait 返回页面源码
/// - 对媒体直链（m3u8/mp4）使用 HTML 包装，确保可见播放器
class StartBrowserPage extends StatefulWidget {
  const StartBrowserPage({
    super.key,
    required this.url,
    this.title,
    this.awaitResult = false,
    this.refetchAfterSuccess = true,
  });

  final String url;
  final String? title;
  final bool awaitResult;
  final bool refetchAfterSuccess;

  @override
  State<StartBrowserPage> createState() => _StartBrowserPageState();
}

class _StartBrowserPageState extends State<StartBrowserPage> {
  late final WebViewController _controller;

  bool _isLoading = true;
  bool _isFinishing = false;
  int _progress = 0;
  String _currentUrl = '';
  String _pageTitle = '';
  final Set<String> _visitedUrls = {};

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.url;
    _initWebView();
  }

  void _initWebView() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() {
              _progress = progress;
            });
          },
          onPageStarted: (url) {
            _visitedUrls.add(url);
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _currentUrl = url;
            });
          },
          onPageFinished: (url) async {
            final title = await _safeGetPageTitle();
            if (!mounted) return;
            setState(() {
              _isLoading = false;
              _progress = 100;
              _currentUrl = url;
              _pageTitle = title;
            });
          },
          onWebResourceError: (error) {
            AppLogger.instance.warning(
              '[StartBrowserPage] WebView error: ${error.errorCode} ${error.description}',
            );
            if (!mounted) return;
            setState(() {
              _isLoading = false;
            });
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) {
              return NavigationDecision.navigate;
            }
            final scheme = uri.scheme.toLowerCase();
            if (scheme == 'http' || scheme == 'https') {
              return NavigationDecision.navigate;
            }
            _openExternal(request.url);
            return NavigationDecision.prevent;
          },
        ),
      );

    if (!Platform.isMacOS) {
      _controller.setBackgroundColor(const Color(0x00000000));
    }

    _loadInitialContent();
  }

  Future<void> _loadInitialContent() async {
    try {
      await _controller.enableZoom(true);
      await CookieSyncManager.instance.applyToWebView(widget.url);
      if (_isDirectMediaUrl(widget.url)) {
        await _controller.loadHtmlString(
          _buildMediaWrapperHtml(widget.url),
          baseUrl: _baseUrlFor(widget.url),
        );
      } else {
        await _controller.loadRequest(Uri.parse(widget.url));
      }
    } catch (e) {
      AppLogger.instance.error('[StartBrowserPage] load initial failed: $e');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  String _buildMediaWrapperHtml(String mediaUrl) {
    final safeUrl = const HtmlEscape().convert(mediaUrl);
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0" />
  <title>Video Player</title>
  <style>
    html, body {
      margin: 0;
      width: 100%;
      height: 100%;
      background: #000;
      overflow: hidden;
    }
    #player {
      width: 100%;
      height: 100%;
      background: #000;
    }
  </style>
</head>
<body>
  <video id="player" controls autoplay playsinline webkit-playsinline preload="auto" src="$safeUrl"></video>
  <script>
    (function () {
      var p = document.getElementById('player');
      if (!p) return;
      var tryPlay = function () {
        var ret = p.play();
        if (ret && typeof ret.catch === 'function') {
          ret.catch(function () {});
        }
      };
      p.addEventListener('canplay', tryPlay);
      tryPlay();
    })();
  </script>
</body>
</html>
''';
  }

  String? _baseUrlFor(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasAuthority) {
      return null;
    }
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  bool _isDirectMediaUrl(String url) {
    final lower = url.toLowerCase();
    return RegExp(r'\.(m3u8|mp4|m4v|flv|webm|mpd)(\?|#|$)').hasMatch(lower);
  }

  Future<void> _finish() async {
    if (_isFinishing) return;
    setState(() {
      _isFinishing = true;
    });

    try {
      for (final url in {widget.url, _currentUrl, ..._visitedUrls}) {
        if (url.startsWith('http://') || url.startsWith('https://')) {
          await CookieSyncManager.instance.syncFromWebView(url);
        }
      }
      if (!widget.awaitResult) {
        if (mounted) {
          Navigator.of(context).pop();
        }
        return;
      }

      final html = widget.refetchAfterSuccess
          ? await _collectRefetchedSource()
          : await _collectPageSource();
      if (!mounted) return;
      Navigator.of(context).pop(html);
    } catch (e) {
      AppLogger.instance.error('[StartBrowserPage] finish failed: $e');
      if (!mounted) return;
      Navigator.of(context).pop(widget.awaitResult ? '' : null);
    } finally {
      if (mounted) {
        setState(() {
          _isFinishing = false;
        });
      }
    }
  }

  Future<String> _collectPageSource() async {
    final candidates = <String>[
      'document.documentElement ? document.documentElement.outerHTML : ""',
      'document.body ? document.body.outerHTML : ""',
    ];

    for (final script in candidates) {
      try {
        final raw = await _controller.runJavaScriptReturningResult(script);
        final normalized = _normalizeJsResult(raw);
        if (normalized.isNotEmpty) {
          return normalized;
        }
      } catch (_) {}
    }
    return '';
  }

  Future<String> _collectRefetchedSource() async {
    final fetched = await _collectPageSourceByFetch();
    if (fetched.isNotEmpty) {
      return fetched;
    }
    return _collectPageSource();
  }

  Future<String> _collectPageSourceByFetch() async {
    const script = '''
      (async function() {
        try {
          const resp = await fetch(window.location.href, { credentials: 'include' });
          return await resp.text();
        } catch (e) {
          return '';
        }
      })();
    ''';
    try {
      final raw = await _controller.runJavaScriptReturningResult(script);
      return _normalizeJsResult(raw);
    } catch (_) {
      return '';
    }
  }

  String _normalizeJsResult(Object? raw) {
    final text = raw?.toString() ?? '';
    if (text.isEmpty || text == 'null' || text == 'undefined') {
      return '';
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is String) {
        return decoded;
      }
    } catch (_) {}
    return text.replaceAll(RegExp(r'^"|"$'), '');
  }

  Future<String> _safeGetPageTitle() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        'document.title',
      );
      return _normalizeJsResult(raw);
    } catch (_) {
      return '';
    }
  }

  Future<void> _refresh() async {
    try {
      await _controller.reload();
    } catch (e) {
      AppLogger.instance.warning('[StartBrowserPage] reload failed: $e');
    }
  }

  Future<void> _copyUrl() async {
    final url = _currentUrl.isEmpty ? widget.url : _currentUrl;
    await Clipboard.setData(ClipboardData(text: url));
    await HapticFeedback.selectionClick();
    if (!mounted) return;
    if (!(Platform.isIOS || Platform.isMacOS)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('链接已复制')));
    }
  }

  Future<void> _openExternal(String? raw) async {
    final target = (raw ?? _currentUrl).trim();
    final uri = Uri.tryParse(target);
    if (uri == null || uri.scheme.isEmpty) {
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      AppLogger.instance.warning('[StartBrowserPage] open external failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = defaultTargetPlatform;
    final isCupertino =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    return PopScope(
      canPop: !_isFinishing,
      child: isCupertino
          ? _buildCupertinoScaffold(context)
          : _buildMaterialScaffold(context),
    );
  }

  Widget _buildCupertinoScaffold(BuildContext context) {
    final host = Uri.tryParse(_currentUrl)?.host ?? '';
    final safeWidth =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final showRefresh =
        safeWidth >= 380 && MediaQuery.textScalerOf(context).scale(17) <= 20;
    final actionColor = CupertinoColors.label.resolveFrom(context);
    final displayTitle = _pageTitle.isNotEmpty
        ? _pageTitle
        : ((widget.title?.trim().isNotEmpty ?? false)
              ? widget.title!.trim()
              : '浏览器');

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
        automaticallyImplyLeading: false,
        leading: ModalRoute.of(context)?.canPop == true
            ? CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                foregroundColor: actionColor,
                onPressed: _isFinishing
                    ? null
                    : () => Navigator.of(context).maybePop(),
                child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
              )
            : null,
        middle: Text(
          displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showRefresh)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                foregroundColor: actionColor,
                onPressed: _isFinishing ? null : _refresh,
                child: const Icon(
                  CupertinoIcons.refresh,
                  size: 22,
                  semanticLabel: '刷新',
                ),
              ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(44, 44),
              foregroundColor: actionColor,
              onPressed: _isFinishing ? null : _finish,
              child: _isFinishing
                  ? Semantics(
                      label: '正在完成',
                      child: const ExcludeSemantics(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CupertinoActivityIndicator(radius: 8),
                            SizedBox(width: 4),
                            Text('完成'),
                          ],
                        ),
                      ),
                    )
                  : const Text('完成'),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              foregroundColor: actionColor,
              onPressed: _isFinishing
                  ? null
                  : () => _showCupertinoMenu(includeRefresh: !showRefresh),
              child: const Icon(
                CupertinoIcons.ellipsis_circle,
                size: 22,
                semanticLabel: '更多',
              ),
            ),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (host.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                color: CupertinoColors.systemGroupedBackground.resolveFrom(
                  context,
                ),
                child: Text(
                  host,
                  style: TextStyle(
                    fontSize: 12,
                    color: CupertinoColors.label.resolveFrom(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            if (_isLoading)
              SizedBox(
                height: 2,
                child: LinearProgressIndicator(
                  value: _progress > 0 ? _progress / 100 : null,
                  color: CupertinoTheme.of(context).primaryColor,
                  backgroundColor: CupertinoColors.systemFill.resolveFrom(
                    context,
                  ),
                ),
              ),
            Expanded(
              child: WebViewWidget(
                controller: _controller,
                gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                  Factory<EagerGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMaterialScaffold(BuildContext context) {
    final host = Uri.tryParse(_currentUrl)?.host ?? '';
    final displayTitle = _pageTitle.isNotEmpty
        ? _pageTitle
        : ((widget.title?.trim().isNotEmpty ?? false)
              ? widget.title!.trim()
              : '浏览器');

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (host.isNotEmpty)
              Text(
                host,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _isFinishing ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
          IconButton(
            onPressed: _isFinishing ? null : _finish,
            icon: _isFinishing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            tooltip: '完成',
          ),
          PopupMenuButton<String>(
            enabled: !_isFinishing,
            onSelected: (value) {
              switch (value) {
                case 'copy':
                  _copyUrl();
                  break;
                case 'external':
                  _openExternal(_currentUrl);
                  break;
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem<String>(value: 'copy', child: Text('复制链接')),
              PopupMenuItem<String>(value: 'external', child: Text('外部浏览器打开')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading)
            LinearProgressIndicator(
              minHeight: 1,
              value: _progress > 0 ? _progress / 100 : null,
            ),
          Expanded(
            child: WebViewWidget(
              controller: _controller,
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<EagerGestureRecognizer>(() => EagerGestureRecognizer()),
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCupertinoMenu({required bool includeRefresh}) async {
    if (!mounted || _isFinishing) return;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (popupContext) {
        final actionStyle = TextStyle(
          color: CupertinoColors.label.resolveFrom(popupContext),
        );
        return CupertinoActionSheet(
          actions: [
            if (includeRefresh)
              CupertinoActionSheetAction(
                onPressed: () {
                  Navigator.of(popupContext).pop();
                  _refresh();
                },
                child: Text('刷新', style: actionStyle),
              ),
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.of(popupContext).pop();
                _copyUrl();
              },
              child: Text('复制链接', style: actionStyle),
            ),
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.of(popupContext).pop();
                _openExternal(_currentUrl);
              },
              child: Text('外部浏览器打开', style: actionStyle),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            onPressed: () => Navigator.of(popupContext).pop(),
            isDefaultAction: true,
            child: Text('取消', style: actionStyle),
          ),
        );
      },
    );
  }
}
