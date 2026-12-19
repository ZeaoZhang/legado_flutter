import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/deep_link_handler.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:legado_ios/pages/rss/rss_native_video_player_page.dart';
import 'package:legado_ios/pages/rss/widgets/reader_settings_panel.dart';
import 'package:legado_ios/pages/rss/widgets/rss_action_sheet.dart';
import 'package:legado_ios/pages/rss/widgets/rss_video_player_option.dart';
import 'package:legado_ios/widgets/latex_html_widget.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_reader_settings.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_content_service.dart';
import 'package:legado_ios/services/rss/rss_js_interceptor.dart';
import 'package:legado_ios/services/rss/rss_media_request_context.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/utils/network_utils.dart';
import 'package:legado_ios/utils/rss_article_content_utils.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

SnackBar _buildReaderFeedbackSnackBar(
  BuildContext context,
  String message, {
  IconData? icon,
  bool isError = false,
}) {
  final tokens = AppColorTokens.of(context);
  final backgroundColor = isError
      ? tokens.error.withValues(alpha: 0.94)
      : (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF1D2430)
            : const Color(0xFF202938));

  return SnackBar(
    behavior: SnackBarBehavior.floating,
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 20),
    elevation: 0,
    duration: Duration(milliseconds: isError ? 2200 : 1500),
    backgroundColor: backgroundColor,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    content: Row(
      children: [
        Icon(
          icon ?? (isError ? Icons.error_outline_rounded : Icons.check_circle),
          size: 18,
          color: Colors.white,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

const _rssDarkReadingBackground = Color(0xFF10141A);

class RssArticleReaderPage extends StatefulWidget {
  const RssArticleReaderPage({
    super.key,
    required this.article,
    required this.source,
  });

  final RssArticle article;
  final RssSource source;

  @override
  State<RssArticleReaderPage> createState() => _RssArticleReaderPageState();
}

class _RssArticleReaderPageState extends State<RssArticleReaderPage> {
  final GlobalKey<RssArticleReaderContentState> _contentKey = GlobalKey();
  final FlutterTts _flutterTts = FlutterTts();
  bool _isStarred = false;
  bool _isUpdatingStar = false;
  bool _isSpeaking = false;

  @override
  void initState() {
    super.initState();
    _checkStarred();
    if (!widget.article.read) _recordRead();
    _initTts();
  }

  void _initTts() {
    _flutterTts.setStartHandler(() {
      if (mounted) setState(() => _isSpeaking = true);
    });
    _flutterTts.setCompletionHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });
    _flutterTts.setCancelHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });
    _flutterTts.setErrorHandler((msg) {
      if (mounted) {
        setState(() => _isSpeaking = false);
        AppLogger.instance.error('TTS Error: $msg');
      }
    });
  }

  @override
  void dispose() {
    _flutterTts.stop();
    super.dispose();
  }

  Future<void> _recordRead() async {
    try {
      await RssRepository(databaseService: DatabaseService()).markArticleAsRead(
        origin: widget.article.origin,
        link: widget.article.link,
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RSS] 保存阅读状态失败', e, stackTrace);
    }
  }

  /// 检查收藏状态
  Future<void> _checkStarred() async {
    try {
      final starProvider = context.read<RssStarProvider>();
      final isStarred = await starProvider.isStarred(
        widget.article.origin,
        widget.article.link,
      );
      if (mounted) {
        setState(() => _isStarred = isStarred);
      }
    } catch (e) {
      AppLogger.instance.debug('[RSS] 检查收藏状态失败: $e');
    }
  }

  /// 切换收藏状态
  Future<void> _toggleStar() async {
    if (_isUpdatingStar) return;
    setState(() => _isUpdatingStar = true);
    try {
      final starProvider = context.read<RssStarProvider>();
      final newState = await starProvider.toggleStar(widget.article);
      if (mounted) {
        setState(() => _isStarred = newState);
        _showReaderFeedback(
          newState ? '已添加到收藏' : '已取消收藏',
          icon: newState ? Icons.star_rounded : Icons.star_outline_rounded,
        );
      }
    } catch (e) {
      if (mounted) {
        _showReaderFeedback(
          '操作失败: $e',
          icon: Icons.error_outline_rounded,
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingStar = false);
    }
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'login':
        _openLoginPage();
        break;
      case 'read_aloud':
        _toggleReadAloud();
        break;
      case 'copy':
        _copyLink(widget.article.link);
        break;
      case 'share':
        _share(widget.article);
        break;
      case 'browser':
        _launchExternal(widget.article.link);
        break;
    }
  }

  Future<void> _openLoginPage() async {
    final loginUrl = widget.source.loginUrl;
    if (loginUrl == null || loginUrl.isEmpty) return;
    final result = await context.pushToSourceLogin(
      loginUrl: loginUrl,
      baseUrl: widget.source.sourceUrl,
      source: SourceLoginFlowHelper.rssLoginSource(widget.source),
    );
    if (result == null || !result.hasCredentials || !mounted) return;
    final saved = await SourceLoginFlowHelper.persistLoginResult(
      result,
      sourceUrl: widget.source.sourceUrl,
    );
    if (!mounted) return;
    if (saved) {
      await _contentKey.currentState?.retryContentExtraction();
    } else {
      _showReaderFeedback('登录信息保存失败，请重试', isError: true);
    }
  }

  void _handleImageLongPress(RssMediaRequestContext request) {
    if (request.url.isEmpty) return;

    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('分享图片'),
              onTap: () {
                Navigator.pop(context);
                _shareImage(request);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('复制链接'),
              onTap: () {
                Navigator.pop(context);
                _copyLink(request.url);
              },
            ),
            ListTile(
              title: const Text('取消'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareImage(RssMediaRequestContext request) async {
    try {
      if (mounted) {
        _showReaderFeedback('正在下载图片…', icon: Icons.download_rounded);
      }

      final tempDir = await getTemporaryDirectory();
      final savePath =
          '${tempDir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg';

      await Dio().download(
        request.url,
        savePath,
        options: Options(headers: request.headers),
      );

      if (!mounted) return;
      await ShareHelper.shareFile(
        savePath,
        context: context,
        text: 'Image from ${widget.article.title}',
      );
    } catch (e) {
      AppLogger.instance.error('Share Image Failed: $e');
      if (mounted) {
        _showReaderFeedback(
          '分享图片失败: $e',
          icon: Icons.error_outline_rounded,
          isError: true,
        );
      }
    }
  }

  Future<void> _toggleReadAloud() async {
    if (_isSpeaking) {
      await _flutterTts.stop();
      return;
    }

    try {
      final text = await _contentKey.currentState?.getTextContent();
      if (text == null || text.trim().isEmpty) {
        if (mounted) {
          _showReaderFeedback(
            '暂时无法提取可朗读文本',
            icon: Icons.record_voice_over_rounded,
            isError: true,
          );
        }
        return;
      }

      await _flutterTts.speak(text);
      if (mounted) {
        _showReaderFeedback('开始朗读正文', icon: Icons.graphic_eq_rounded);
      }
    } catch (e) {
      AppLogger.instance.error('TTS Failed: $e');
      if (mounted) {
        _showReaderFeedback(
          '朗读失败: $e',
          icon: Icons.error_outline_rounded,
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final isDark =
        Theme.of(context).brightness == Brightness.dark ||
        context.select<RssReaderSettingsProvider, bool>(
          (provider) => provider.settings.darkMode,
        );
    final backgroundColor = isDark
        ? _rssDarkReadingBackground
        : tokens.cardBackground;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: isDark
            ? Colors.white70
            : Theme.of(context).colorScheme.onSurface,
        leadingWidth: 52,
        actions: [
          IconButton(
            icon: Icon(
              _isStarred ? Icons.star_rounded : Icons.star_border_rounded,
            ),
            color: _isStarred
                ? (isDark ? Colors.amber : Theme.of(context).colorScheme.primary)
                : null,
            onPressed: _isUpdatingStar ? null : _toggleStar,
            tooltip: _isStarred ? '取消收藏' : '收藏',
          ),
          IconButton(
            icon: const Icon(Icons.text_fields_rounded),
            onPressed: () => showReaderSettingsPanel(context),
            tooltip: '阅读设置',
          ),
          PopupMenuTheme(
            data: PopupMenuTheme.of(context).copyWith(
              labelTextStyle: isDark
                  ? WidgetStateProperty.resolveWith(
                      (states) =>
                          Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: states.contains(WidgetState.disabled)
                                ? Colors.white38
                                : Colors.white,
                          ),
                    )
                  : null,
            ),
            child: PopupMenuButton<String>(
              tooltip: '更多阅读操作',
              icon: const Icon(Icons.more_horiz_rounded),
              position: PopupMenuPosition.under,
              color: isDark ? const Color(0xFF242932) : null,
              elevation: 2,
              shadowColor: Colors.black26,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onSelected: _handleMenuAction,
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'read_aloud',
                  child: RssMenuLabel(
                    _isSpeaking
                        ? Icons.stop_circle_outlined
                        : Icons.record_voice_over_outlined,
                    _isSpeaking ? '停止朗读' : '朗读正文',
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'browser',
                  enabled: widget.article.link.trim().isNotEmpty,
                  child: const RssMenuLabel(Icons.open_in_new_rounded, '浏览器打开'),
                ),
                PopupMenuItem(
                  value: 'copy',
                  enabled: widget.article.link.trim().isNotEmpty,
                  child: const RssMenuLabel(Icons.link_rounded, '复制链接'),
                ),
                const PopupMenuItem(
                  value: 'share',
                  child: RssMenuLabel(Icons.ios_share_rounded, '分享'),
                ),
                if (widget.source.loginUrl?.trim().isNotEmpty ?? false) ...[
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'login',
                    child: RssMenuLabel(Icons.login_rounded, '登录'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      body: RssArticleReaderContent(
        key: _contentKey,
        article: widget.article,
        source: widget.source,
        onImageLongPress: _handleImageLongPress,
      ),
    );
  }

  Future<void> _share(RssArticle article) async {
    final buffer = StringBuffer(article.title);
    if (article.link.isNotEmpty) {
      buffer
        ..writeln()
        ..write(article.link);
    }
    if (!mounted) return;
    await ShareHelper.shareText(buffer.toString(), context: context);
  }

  Future<void> _copyLink(String link) async {
    if (link.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    _showReaderFeedback('链接已复制', icon: Icons.link_rounded);
  }

  Future<void> _launchExternal(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      _showReaderFeedback(
        '无法打开原文链接',
        icon: Icons.error_outline_rounded,
        isError: true,
      );
    }
  }

  void _showReaderFeedback(
    String message, {
    IconData? icon,
    bool isError = false,
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      _buildReaderFeedbackSnackBar(
        context,
        message,
        icon: icon,
        isError: isError,
      ),
    );
  }
}

/// RSS 文章阅读内容组件（可复用）
class RssArticleReaderContent extends StatefulWidget {
  const RssArticleReaderContent({
    super.key,
    required this.article,
    required this.source,
    this.showAppBar = false,
    this.onImageLongPress,
    this.headerTrailing,
    this.contentService,
    @visibleForTesting this.initialWebErrorForTesting,
  });

  final RssArticle article;
  final RssSource source;
  final bool showAppBar;
  final ValueChanged<RssMediaRequestContext>? onImageLongPress;
  final Widget? headerTrailing;
  final RssContentService? contentService;
  @visibleForTesting
  final String? initialWebErrorForTesting;

  @override
  State<RssArticleReaderContent> createState() =>
      RssArticleReaderContentState();
}

class RssArticleReaderContentState extends State<RssArticleReaderContent> {
  RssContentService? _contentService;
  final RssJsInterceptor _jsInterceptor = RssJsInterceptor();
  late RssArticle _article;
  WebViewController? _controller;
  double _progress = 0;
  String? _webError;
  String? _contentError;
  String? _offlineNotice;
  bool _isLoadingContent = false;
  bool _showLoadingIndicator = false;
  bool _forceWebView = false; // 强制 WebView 模式标志
  bool _forceNativeSummary = false;
  bool _preferRenderedArticleHtml = false;
  bool _forceOriginalUrlWebView = false;
  Map<String, String>? _articleMediaHeaders;
  String? _articleMediaHeadersKey;
  bool _articleMediaHeadersResolved = false;
  Future<RssMediaRequestContext>? _leadMediaRequestFuture;
  String? _leadMediaRequestKey;
  (String, String, List<RssMediaItem>)? _mediaCache;
  RssContentService get _contentServiceInstance =>
      widget.contentService ?? (_contentService ??= RssContentService());

  @override
  void initState() {
    super.initState();
    _article = widget.article;
    _ensureArticleMediaHeaders();
    final renderMode = _initialRenderMode;
    AppLogger.instance.info(
      '[RSS] 初始化文章阅读器: ${_article.title}, hasContent=${_article.hasContent}, '
      'link=${_article.link}, renderMode=${ContentRenderMode.getName(renderMode)}',
    );

    if (widget.initialWebErrorForTesting != null) {
      _webError = widget.initialWebErrorForTesting;
      return;
    }
    // 根据渲染模式决定处理方式。自动模式保持原生优先；WebView 只用于显式配置或脚本播放器。
    if (renderMode == ContentRenderMode.webView) {
      AppLogger.instance.info('[RSS] 使用 WebView 渲染模式');
      if (hasRssReadableHtml(_article)) {
        _preferRenderedArticleHtml = true;
      }
      _initializeWebView();
    } else if (_prefersNativeVideo) {
      // Use only the subscription's content for native video entries. A video
      // page URL is a link, not an invitation to fetch its player or scripts.
    } else if (hasRssReadableHtml(_article)) {
      AppLogger.instance.info('[RSS] 文章已有内容，直接显示');
      if (_shouldRefreshExistingContent(renderMode)) {
        AppLogger.instance.info('[RSS] 检测到疑似摘要内容，后台尝试抓取完整正文...');
        Future.microtask(
          () => _loadContent(
            showLoadingIndicator: false,
            keepCurrentContentOnFailure: true,
          ),
        );
      }
    } else if (_articleHasMedia) {
      // A video-only entry does not need the text extraction flow.
    } else if (_canExtractContent()) {
      AppLogger.instance.info('[RSS] 原生优先模式，开始提取正文...');
      Future.microtask(_loadContent);
    } else {
      AppLogger.instance.info('[RSS] 缺少可提取正文的链接');
      _contentError = '缺少原文链接，无法提取正文';
    }
  }

  @override
  void didUpdateWidget(covariant RssArticleReaderContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.article != widget.article ||
        oldWidget.source != widget.source) {
      _article = widget.article;
      _articleMediaHeadersKey = null;
      _leadMediaRequestKey = null;
      _leadMediaRequestFuture = null;
      _ensureArticleMediaHeaders();
    }
  }

  /// 强制切换到 WebView 模式
  void _forceWebViewMode() {
    if (!mounted) return;
    setState(() {
      _forceWebView = true;
      _forceOriginalUrlWebView = false;
    });
    if (_controller == null) {
      _initializeWebView();
    }
  }

  void switchToWebViewMode() {
    _forceWebViewMode();
  }

  void _switchToRenderedArticleWebViewMode() {
    if (!mounted) return;
    setState(() {
      _forceWebView = true;
      _preferRenderedArticleHtml = true;
    });
    _initializeWebView();
  }

  void _switchToOriginalArticleWebViewMode() {
    if (!mounted) return;
    setState(() {
      _forceWebView = true;
      _preferRenderedArticleHtml = false;
      _forceOriginalUrlWebView = true;
    });
    _initializeWebView();
  }

  void _returnToNativeSummary() {
    if (!hasRssReadableHtml(_article)) return;
    setState(() {
      _forceNativeSummary = true;
      _forceWebView = false;
      _forceOriginalUrlWebView = false;
      _preferRenderedArticleHtml = false;
      _webError = null;
    });
  }

  Future<void> retryContentExtraction() async {
    await _loadContent();
  }

  Future<void> openInExternalBrowser() async {
    await _openArticleInBrowser();
  }

  /// 检查是否可以尝试提取正文
  /// 只要有有效链接就可以尝试（RssContentService 会自动选择提取方式）
  bool _canExtractContent() {
    final link = Uri.tryParse(widget.article.link);
    return link != null &&
        (link.scheme == 'https' || link.scheme == 'http') &&
        link.host.isNotEmpty;
  }

  /// 已有内容时，判断是否需要再抓取完整正文
  bool _shouldRefreshExistingContent(int renderMode) {
    if (renderMode == ContentRenderMode.webView) return false;
    if (!_canExtractContent() || !hasRssReadableHtml(_article)) return false;

    final content = resolveRssReadableHtml(_article);
    if (isRssWebViewPlaybackHtml(content) ||
        (_articleHasMedia &&
            (widget.source.ruleContent?.trim().isEmpty ?? true))) {
      return false;
    }
    if (content.trim().isEmpty) return true;
    return _isLikelySummaryContent(content);
  }

  /// 简单启发式：内容过短或包含“阅读全文”等标记，认为是摘要
  bool _isLikelySummaryContent(String htmlContent) {
    final fragment = html_parser.parseFragment(htmlContent);
    final plainText = (fragment.text ?? '').trim();
    if (plainText.length < 180) return true;

    final lower = plainText.toLowerCase();
    const markers = <String>[
      'read more',
      '阅读全文',
      '查看全文',
      '继续阅读',
      '原文链接',
      '点击查看',
      '展开全文',
    ];
    for (final marker in markers) {
      if (lower.contains(marker)) {
        return true;
      }
    }
    return false;
  }

  /// 加载正文内容
  ///
  /// 优先使用 ruleContent 规则提取，失败时自动使用 Readability 算法
  Future<void> _loadContent({
    bool showLoadingIndicator = true,
    bool keepCurrentContentOnFailure = false,
  }) async {
    if (_isLoadingContent) return;
    if (mounted) {
      setState(() {
        _isLoadingContent = true;
        _showLoadingIndicator = showLoadingIndicator;
        if (showLoadingIndicator) {
          _contentError = null;
          _offlineNotice = null;
        }
      });
    } else {
      _isLoadingContent = true;
      _showLoadingIndicator = showLoadingIndicator;
      if (showLoadingIndicator) {
        _contentError = null;
      }
    }

    try {
      final updated = await _contentServiceInstance.ensureArticleContent(
        article: _article,
        source: widget.source,
      );
      if (!mounted) return;
      if (updated != null && updated.content?.isNotEmpty == true) {
        setState(() {
          _article = updated;
        });
        AppLogger.instance.info('[RSS] 正文提取成功: ${_article.title}');
      } else {
        if (keepCurrentContentOnFailure && hasRssReadableHtml(_article)) {
          AppLogger.instance.info('[RSS] 正文提取失败，保留已有内容: ${_article.title}');
        } else {
          AppLogger.instance.info('[RSS] 正文提取失败，等待用户选择网页查看: ${_article.title}');
          setState(() {
            _contentError = '未能提取正文内容';
          });
        }
      }
    } catch (e) {
      AppLogger.instance.info('[RSS] 正文提取异常: $e');
      if (!mounted) return;
      if (keepCurrentContentOnFailure && hasRssReadableHtml(_article)) {
        AppLogger.instance.info('[RSS] 正文提取异常，保留已有内容: ${_article.title}');
        if (isRssOfflineError(e)) {
          setState(() {
            _contentError = null;
            _offlineNotice = '离线模式，正在显示已缓存正文';
          });
        }
      } else {
        setState(() {
          _contentError = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingContent = false;
          _showLoadingIndicator = false;
        });
      } else {
        _isLoadingContent = false;
        _showLoadingIndicator = false;
      }
    }
  }

  void _initializeWebView() {
    final articleUrl = _resolveArticleUrl();
    final htmlBaseUrl = articleUrl.isNotEmpty
        ? articleUrl
        : widget.source.sourceUrl;
    final uri = Uri.tryParse(articleUrl);
    final hasInlineArticleHtml = _shouldUseRenderedArticleHtml();
    if (uri == null && !hasInlineArticleHtml) {
      setState(() => _webError = '无效的链接');
      return;
    }

    final headers = _buildRequestHeaders();
    final userAgent = _extractHeaderIgnoreCase(
      headers,
      'user-agent',
      remove: true,
    );

    // 默认遵循源配置；仅在用户主动选择“网页播放视频”时临时开启 JS
    final shouldEnableJs = widget.source.enableJs || _forceWebView;
    final jsMode = shouldEnableJs
        ? JavaScriptMode.unrestricted
        : JavaScriptMode.disabled;

    final controller = WebViewController()..setJavaScriptMode(jsMode);

    if (userAgent != null && userAgent.isNotEmpty) {
      controller.setUserAgent(userAgent);
    }

    controller
      ..addJavaScriptChannel(
        'ImageClickChannel',
        onMessageReceived: (message) {
          _onInlineImageLongPress(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress / 100);
          },
          onPageFinished: (url) async {
            if (mounted) setState(() => _progress = 1.0);
            await _injectCustomCss();
            await _injectAdBlockingScript();
            // 注入用户自定义 JavaScript（对齐 Android Legado）
            await _injectCustomJs();
            // 注入图片长按脚本
            await _injectImageLongPressScript();
          },
          onWebResourceError: (error) {
            if (mounted) {
              setState(() => _webError = '加载失败: ${error.description}');
            }
          },
          // 导航拦截：先处理深链，再走黑白名单过滤，最后执行 JS 拦截规则
          onNavigationRequest: (request) async {
            final url = request.url;
            if (url.startsWith('about:blank')) {
              return NavigationDecision.navigate;
            }
            final requestUri = Uri.tryParse(url);

            // 0. 处理下载链接
            if (_isDownloadLink(url)) {
              AppLogger.instance.info('[RSS] 检测到下载链接: $url');
              _launchDownload(url);
              return NavigationDecision.prevent;
            }

            // 1. 处理 legado:// 深链导入（对齐 Android Legado）
            if (requestUri != null && _isLegadoScheme(requestUri.scheme)) {
              AppLogger.instance.info('[RSS] 检测到 Legado 深链: $url');
              _handleLegadoDeepLink(url);
              return NavigationDecision.prevent;
            }

            // 1. 应用黑白名单过滤
            if (!RssContentFilter.shouldFilterUrl(url, widget.source)) {
              AppLogger.instance.debug('[RSS] 导航被黑白名单拦截: $url');
              return NavigationDecision.prevent;
            }

            // 2. 执行 JavaScript 拦截规则
            if (widget.source.shouldOverrideUrlLoading != null &&
                widget.source.shouldOverrideUrlLoading!.isNotEmpty) {
              try {
                final shouldIntercept = await _jsInterceptor.shouldInterceptUrl(
                  widget.source.shouldOverrideUrlLoading!,
                  url,
                );
                if (shouldIntercept) {
                  AppLogger.instance.debug('[RSS] 导航被 JS 规则拦截: $url');
                  return NavigationDecision.prevent;
                }
              } catch (e) {
                AppLogger.instance.error('[RSS] JS 规则执行失败', e);
                // 出错时默认允许导航
              }
            }

            return NavigationDecision.navigate;
          },
        ),
      );

    if (hasInlineArticleHtml) {
      final inlineHtml = _buildWebViewHtmlDocument();
      if (inlineHtml == null || inlineHtml.trim().isEmpty) {
        _webError = '没有可供网页模式渲染的内容';
      } else {
        final baseUrl = widget.source.loadWithBaseUrl ? htmlBaseUrl : null;
        controller.loadHtmlString(inlineHtml, baseUrl: baseUrl);
      }
    } else if (uri != null) {
      if (headers.isEmpty) {
        controller.loadRequest(uri);
      } else {
        controller.loadRequest(uri, headers: headers);
      }
    }

    // macOS 不支持 setBackgroundColor（setOpaque 未实现），仅在非 macOS 平台设置
    if (!Platform.isMacOS) {
      controller.setBackgroundColor(Colors.white);
    }

    setState(() {
      if (_webError == null || _webError!.trim().isEmpty) {
        _webError = null;
      }
      _progress = 0;
      _controller = controller;
    });
  }

  String _resolveArticleUrl() {
    final rawLink = _article.link.trim();
    if (rawLink.isEmpty) return '';
    if (rawLink.startsWith('//')) {
      return 'https:$rawLink';
    }
    return NetworkUtils.getAbsoluteURL(widget.source.sourceUrl, rawLink);
  }

  bool _shouldUseRenderedArticleHtml() {
    return resolveRssWebViewLoadTarget(
          preferRenderedArticleHtml: _preferRenderedArticleHtml,
          forceOriginalUrl: _forceOriginalUrlWebView,
          article: _article,
        ) ==
        RssWebViewLoadTarget.inlineHtml;
  }

  String? _buildWebViewHtmlDocument() {
    final bodyHtml = resolveRssReadableHtml(_article);
    if (bodyHtml.isEmpty) return null;

    final articleTitle = htmlEscape.convert(_article.title);
    return '''
<!DOCTYPE html>
<html>
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">
    <title>$articleTitle</title>
  </head>
  <body>
    $bodyHtml
  </body>
</html>
''';
  }

  Map<String, String> _buildRequestHeaders() {
    final rawHeader = widget.source.header;
    if (rawHeader == null || rawHeader.trim().isEmpty) {
      final fallback = <String, String>{};
      final articleUri = Uri.tryParse(_resolveArticleUrl());
      if (articleUri != null &&
          articleUri.scheme.isNotEmpty &&
          articleUri.host.isNotEmpty) {
        fallback['Referer'] = '${articleUri.scheme}://${articleUri.host}/';
      }
      return fallback;
    }

    final trimmed = rawHeader.trim();
    final decoded = LenientJsonDecoder.decode(trimmed);
    final headers = <String, String>{};
    if (decoded is Map) {
      for (final entry in decoded.entries) {
        final key = entry.key.toString().trim();
        final value = entry.value?.toString() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          headers[key] = value;
        }
      }
    } else {
      final lines = trimmed.split(RegExp(r'\r?\n'));
      for (final line in lines) {
        final index = line.indexOf(':');
        if (index <= 0) continue;
        final key = line.substring(0, index).trim();
        final value = line.substring(index + 1).trim();
        if (key.isNotEmpty && value.isNotEmpty) {
          headers[key] = value;
        }
      }
    }

    final referer = _extractHeaderIgnoreCase(headers, 'referer');
    if (referer == null || referer.isEmpty) {
      final articleUri = Uri.tryParse(_resolveArticleUrl());
      if (articleUri != null &&
          articleUri.scheme.isNotEmpty &&
          articleUri.host.isNotEmpty) {
        headers['Referer'] = '${articleUri.scheme}://${articleUri.host}/';
      }
    }
    return headers;
  }

  String? _extractHeaderIgnoreCase(
    Map<String, String> headers,
    String name, {
    bool remove = false,
  }) {
    final lowerName = name.toLowerCase();
    for (final entry in headers.entries.toList()) {
      if (entry.key.toLowerCase() == lowerName) {
        if (remove) {
          headers.remove(entry.key);
        }
        return entry.value;
      }
    }
    return null;
  }

  List<String> _parsePatterns(String? patternsRaw) {
    if (patternsRaw == null || patternsRaw.trim().isEmpty) {
      return <String>[];
    }
    return patternsRaw
        .split(RegExp(r'[,\n]+'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
  }

  /// 注入自定义 CSS
  ///
  /// 使用 IIFE 避免污染全局作用域，使用 `jsonEncode` 避免 CSS 内容破坏脚本语法。
  Future<void> _injectCustomCss() async {
    if (_controller == null || !mounted) return;

    try {
      final settingsProvider = context.read<RssReaderSettingsProvider>();
      final settings = settingsProvider.settings;
      final css = settings.toCssString(context);
      final sourceCss = widget.source.style ?? '';

      final combinedCss = '$css\n$sourceCss';
      final cssLiteral = jsonEncode(combinedCss);

      await _controller!.runJavaScript('''
        (function() {
          var style = document.createElement('style');
          style.textContent = $cssLiteral;
          document.head.appendChild(style);
        })();
      ''');
    } catch (e) {
      debugPrint('[RSS] CSS注入失败: $e');
    }
  }

  /// 注入广告和追踪过滤脚本，减少 WebView 模式下的页面污染
  Future<void> _injectAdBlockingScript() async {
    if (_controller == null || !mounted) return;

    final whitelist = _parsePatterns(widget.source.contentWhitelist);
    final blacklist = _parsePatterns(widget.source.contentBlacklist);
    final whitelistLiteral = jsonEncode(whitelist);
    final blacklistLiteral = jsonEncode(blacklist);

    try {
      await _controller!.runJavaScript('''
        (function() {
          try {
            if (window.__legadoRssObserver) {
              window.__legadoRssObserver.disconnect();
            }

            var whitelist = $whitelistLiteral;
            var blacklist = $blacklistLiteral;
            var adSelectors = [
              'script[src*="ad"]',
              'iframe[src*="ad"]',
              '[id*="ad-"]',
              '[id*="ads"]',
              '[class*="ad-"]',
              '[class*="ads"]',
              '[class*="advert"]',
              '[class*="sponsor"]',
              '[class*="promotion"]',
              '[class*="popup"]',
              '[class*="tracker"]',
              '[class*="newsletter"]',
              '[class*="subscribe"]',
              '[class*="subscription"]',
              '[class*="related"]',
              '[class*="recommend"]',
              '[class*="outbrain"]',
              '[class*="taboola"]',
              '[class*="recirculation"]',
              '[data-testid*="ad"]',
              '[data-component*="newsletter"]',
              '[aria-label*="advert"]',
              '[role="complementary"]',
              'ins'
            ];

            function matchesPattern(url, pattern) {
              if (!url || !pattern) return false;
              if (pattern.indexOf('regex:') === 0) {
                try {
                  return new RegExp(pattern.substring(6)).test(url);
                } catch (_) {
                  return false;
                }
              }
              return url.indexOf(pattern) !== -1;
            }

            function normalizeUrl(raw) {
              if (!raw) return '';
              try {
                return new URL(raw, location.href).toString();
              } catch (_) {
                return raw;
              }
            }

            function allowUrl(url) {
              if (!url) return true;
              var normalized = normalizeUrl(url);
              for (var i = 0; i < blacklist.length; i++) {
                if (matchesPattern(normalized, blacklist[i])) return false;
              }
              if (whitelist.length === 0) return true;
              for (var j = 0; j < whitelist.length; j++) {
                if (matchesPattern(normalized, whitelist[j])) return true;
              }
              return false;
            }

            function removeAds(root) {
              if (!root || !root.querySelectorAll) return;
              for (var i = 0; i < adSelectors.length; i++) {
                var targets = root.querySelectorAll(adSelectors[i]);
                for (var j = 0; j < targets.length; j++) {
                  targets[j].remove();
                }
              }

              var maybeAds = root.querySelectorAll('[id],[class]');
              for (var k = 0; k < maybeAds.length; k++) {
                var node = maybeAds[k];
                var combined =
                    ((node.id || '') + ' ' + (node.className || '').toString())
                        .toLowerCase();
                if (/(^|[\\s_-])(ad|ads|advert|sponsor|promo|popup|tracker)([\\s_-]|\\b)/.test(combined)) {
                  node.remove();
                }
              }
            }

            function removeClutter(root) {
              if (!root || !root.querySelectorAll) return;
              var nodes = root.querySelectorAll('*');
              for (var i = 0; i < nodes.length; i++) {
                var node = nodes[i];
                var combined =
                    ((node.id || '') + ' ' + (node.className || '').toString() + ' ' +
                        (node.getAttribute('data-testid') || '') + ' ' +
                        (node.getAttribute('data-component') || '') + ' ' +
                        (node.getAttribute('aria-label') || '') + ' ' +
                        (node.getAttribute('role') || ''))
                        .toLowerCase();
                var text = (node.innerText || node.textContent || '').trim();
                var style;
                try {
                  style = window.getComputedStyle(node);
                } catch (_) {
                  style = null;
                }
                var isFixed = !!style && (style.position === 'fixed' || style.position === 'sticky');
                var isSmallOverlay = isFixed && text.length > 0 && text.length < 220;
                var looksLikeClutter = /(^|[\\s_-])(newsletter|subscribe|subscription|related|recommend|recommended|outbrain|taboola|recirculation|paywall|share|social)([\\s_-]|\\b)/.test(combined);
                if (looksLikeClutter || isSmallOverlay) {
                  if (node.querySelector && node.querySelector('video,audio,iframe')) {
                    continue;
                  }
                  node.remove();
                }
              }
            }

            function cleanResources(root) {
              if (!root || !root.querySelectorAll) return;
              var nodes = root.querySelectorAll('img,video,audio,source,iframe,script,link[href]');
              for (var i = 0; i < nodes.length; i++) {
                var node = nodes[i];
                var src = node.getAttribute('src') ||
                    node.getAttribute('href') ||
                    node.getAttribute('data-src');
                if (src && !allowUrl(src)) {
                  node.remove();
                  continue;
                }

                if (!node.getAttribute('src') && node.getAttribute('data-src')) {
                  node.setAttribute('src', node.getAttribute('data-src'));
                }

                if (node.tagName === 'VIDEO') {
                  node.setAttribute('controls', 'controls');
                  node.setAttribute('playsinline', 'true');
                  node.setAttribute('webkit-playsinline', 'true');
                }
              }
            }

            function run(root) {
              removeAds(root);
              removeClutter(root);
              cleanResources(root);
            }

            run(document);

            var observer = new MutationObserver(function(mutations) {
              for (var i = 0; i < mutations.length; i++) {
                var added = mutations[i].addedNodes;
                for (var j = 0; j < added.length; j++) {
                  var node = added[j];
                  if (node && node.nodeType === 1) {
                    run(node);
                  }
                }
              }
            });

            observer.observe(document.documentElement || document.body, {
              childList: true,
              subtree: true
            });

            window.__legadoRssObserver = observer;
          } catch (_) {}
        })();
      ''');
    } catch (e) {
      AppLogger.instance.debug('[RSS] 广告过滤脚本注入失败: $e');
    }
  }

  /// 注入用户自定义 JavaScript（对齐 Android Legado）
  ///
  /// 在页面加载完成后执行 injectJs 字段中的 JavaScript 代码
  Future<void> _injectCustomJs() async {
    if (_controller == null || !mounted) return;

    final injectJs = widget.source.injectJs;
    if (injectJs == null || injectJs.trim().isEmpty) return;

    // 需要启用 JS 才能注入
    if (!widget.source.enableJs) {
      AppLogger.instance.debug('[RSS] enableJs 为 false，跳过 injectJs 注入');
      return;
    }

    try {
      AppLogger.instance.debug('[RSS] 注入自定义 JavaScript...');
      await _controller!.runJavaScript(injectJs);
      AppLogger.instance.debug('[RSS] JavaScript 注入成功');
    } catch (e) {
      AppLogger.instance.error('[RSS] JavaScript 注入失败: $e');
    }
  }

  Future<void> _injectImageLongPressScript() async {
    if (_controller == null || !mounted) return;
    try {
      await _controller!.runJavaScript('''
        (function() {
          var imgs = document.getElementsByTagName('img');
          for (var i = 0; i < imgs.length; i++) {
            var img = imgs[i];
            img.style.webkitTouchCallout = 'none';
            var timer;
            img.addEventListener('touchstart', function(e) {
              var src = this.src;
              timer = setTimeout(function() {
                if (window.ImageClickChannel) {
                  window.ImageClickChannel.postMessage(src);
                }
              }, 800);
            });
            img.addEventListener('touchend', function() {
              if (timer) clearTimeout(timer);
            });
            img.addEventListener('touchmove', function() {
              if (timer) clearTimeout(timer);
            });
          }
        })();
      ''');
    } catch (e) {
      debugPrint('[RSS] Image Script injection failed: $e');
    }
  }

  /// 检查是否为 Legado 深链 scheme
  ///
  /// 支持 legado:// 和 yuedu:// 两种格式（对齐 Android Legado）
  bool _isLegadoScheme(String scheme) {
    final lowerScheme = scheme.toLowerCase();
    return lowerScheme == 'legado' || lowerScheme == 'yuedu';
  }

  bool _isDownloadLink(String url) {
    final lowerUrl = url.toLowerCase();
    return lowerUrl.endsWith('.pdf') ||
        lowerUrl.endsWith('.zip') ||
        lowerUrl.endsWith('.rar') ||
        lowerUrl.endsWith('.7z') ||
        lowerUrl.endsWith('.apk') ||
        lowerUrl.endsWith('.epub') ||
        lowerUrl.endsWith('.mobi') ||
        lowerUrl.endsWith('.txt') ||
        lowerUrl.endsWith('.doc') ||
        lowerUrl.endsWith('.docx') ||
        lowerUrl.endsWith('.xls') ||
        lowerUrl.endsWith('.xlsx') ||
        lowerUrl.endsWith('.ppt') ||
        lowerUrl.endsWith('.pptx') ||
        lowerUrl.endsWith('.mp3') ||
        lowerUrl.endsWith('.mp4');
  }

  Future<void> _launchDownload(String url) async {
    try {
      final uri = Uri.parse(url);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      AppLogger.instance.error('Launch download failed: $e');
      if (mounted) {
        _showReaderFeedback(
          '无法打开下载链接: $e',
          icon: Icons.error_outline_rounded,
          isError: true,
        );
      }
    }
  }

  /// 处理 Legado 深链
  ///
  /// 将深链交给 DeepLinkHandler 处理导入操作
  void _handleLegadoDeepLink(String url) {
    if (!mounted) return;

    // 使用 DeepLinkHandler 处理导入
    DeepLinkHandler.handleDeepLink(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildContent();
    if (!widget.showAppBar) return content;
    final tokens = AppColorTokens.of(context);
    final backgroundColor = tokens.secondaryBackground;

    return Scaffold(
      backgroundColor: tokens.listBackground,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(widget.source.sourceName),
      ),
      body: content,
    );
  }

  Widget _buildContent() {
    final renderMode = _initialRenderMode;
    final readableHtml = resolveRssReadableHtml(_article);

    if (_forceNativeSummary && hasRssReadableHtml(_article)) {
      return _buildArticleBody();
    }

    if (_forceWebView || renderMode == ContentRenderMode.webView) {
      return _buildWebPresentation();
    }

    if (!_prefersNativeVideo && isRssWebViewPlaybackHtml(readableHtml)) {
      _preferRenderedArticleHtml = true;
      if (_controller == null) {
        _initializeWebView();
      }
      return _buildWebPresentation();
    }

    if (hasRssReadableHtml(_article) || _articleHasMedia) {
      return _buildArticleBody();
    }

    if (_isLoadingContent && _showLoadingIndicator) {
      return _buildNativeStatePresentation(
        title: '正在整理正文',
        message: '正在提取正文内容。提取失败时可切换到网页查看。',
        icon: Icons.auto_stories_rounded,
        showLoading: true,
        primaryActionLabel: '网页查看',
        onPrimaryAction: _forceWebViewMode,
        secondaryActionLabel: '浏览器打开',
        onSecondaryAction: _canOpenArticleInBrowser()
            ? _openArticleInBrowser
            : null,
      );
    }

    if (_contentError != null) {
      return _buildNativeStatePresentation(
        title: '正文提取失败',
        message: _contentError!,
        icon: Icons.article_outlined,
        primaryActionLabel: '重试提取',
        onPrimaryAction: _loadContent,
        secondaryActionLabel: '网页查看',
        onSecondaryAction: _forceWebViewMode,
      );
    }

    if (_controller != null) {
      return _buildWebPresentation();
    }

    return _buildNativeStatePresentation(
      title: '准备加载正文',
      message: '正在为你准备阅读内容，你也可以直接切换到网页模式查看原文。',
      icon: Icons.chrome_reader_mode_outlined,
      showLoading: true,
      primaryActionLabel: '网页查看',
      onPrimaryAction: _forceWebViewMode,
      secondaryActionLabel: '浏览器打开',
      onSecondaryAction: _canOpenArticleInBrowser()
          ? _openArticleInBrowser
          : null,
    );
  }

  /// 处理 HTML 中的链接点击
  Future<void> _onLinkTap(String? url, Map<String, String> attributes) async {
    if (url == null || url.isEmpty) return;
    if (url.startsWith('#')) return;

    AppLogger.instance.info('[RSS] 链接点击: $url');

    final resolvedBaseUrl = _resolveArticleUrl();
    final baseUrl = resolvedBaseUrl.isNotEmpty
        ? resolvedBaseUrl
        : widget.source.sourceUrl;
    String normalizedUrl = NetworkUtils.getAbsoluteURL(baseUrl, url);
    if (normalizedUrl.isEmpty && url.startsWith('//')) {
      normalizedUrl = 'https:$url';
    }

    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null || normalizedUrl.isEmpty) {
      AppLogger.instance.debug('[RSS] 无效的 URL: $url');
      return;
    }

    // 尝试用外部浏览器打开
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          _showReaderFeedback(
            '无法打开链接: $url',
            icon: Icons.error_outline_rounded,
            isError: true,
          );
        }
      }
    } catch (e) {
      AppLogger.instance.error('[RSS] 打开链接失败: $e');
      if (mounted) {
        _showReaderFeedback(
          '打开链接失败: $e',
          icon: Icons.error_outline_rounded,
          isError: true,
        );
      }
    }
  }

  void _ensureArticleMediaHeaders() {
    final key = '${widget.source.sourceUrl}|${_article.link}';
    if (_articleMediaHeadersKey == key) {
      return;
    }
    _articleMediaHeadersKey = key;
    _articleMediaHeadersResolved = false;
    resolveRssMediaRequestContext(
          rawUrl: _article.link,
          source: widget.source,
          fallbackReferer: _article.link,
        )
        .then((context) {
          if (!mounted || _articleMediaHeadersKey != key) {
            return;
          }
          setState(() {
            _articleMediaHeaders = context.headers;
            _articleMediaHeadersResolved = true;
          });
        })
        .catchError((Object error) {
          AppLogger.instance.debug('[RSS] 媒体请求头解析失败: $error');
          if (!mounted || _articleMediaHeadersKey != key) {
            return;
          }
          setState(() {
            _articleMediaHeaders = null;
            _articleMediaHeadersResolved = true;
          });
        });
  }

  Widget _buildArticleBody() {
    return Consumer<RssReaderSettingsProvider>(
      builder: (context, settingsProvider, _) {
        final settings = settingsProvider.settings;
        final brightness = Theme.of(context).brightness;
        final isDark = settings.darkMode || brightness == Brightness.dark;
        final tokens = AppColorTokens.of(context);
        final readableHtml = resolveRssReadableHtml(_article);
        final body = _articleHasMedia
            ? _withoutInlineMediaPlayers(readableHtml)
            : readableHtml;
        final contentSurfaceColor = _contentSurfaceColor(
          context,
          tokens,
          isDark,
        );

        return _buildReaderScrollPresentation(
          context: context,
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RssVideoPlayerOption(
                htmlContent: readableHtml,
                mediaItems: _articleMedia,
                baseUrl: _resolveArticleUrl(),
                articleUrl: _resolveArticleUrl(),
                posterUrl: _article.image,
                headersForMedia: _inlineMediaHeaders,
                darkReading: isDark,
                showOriginalAction:
                    _isBilibiliArticle || _resolveContentModeLabel() != '摘要',
                supportsNativePlayback:
                    kIsWeb ||
                    const {
                      TargetPlatform.android,
                      TargetPlatform.iOS,
                      TargetPlatform.macOS,
                    }.contains(Theme.of(context).platform),
                onPlayNative: _handlePlayNative,
                onPlayInWebView: _handlePlayInWebView,
                onOpenMediaPage: _openMediaInBrowser,
              ),
              if (_offlineNotice != null) ...[
                _buildOfflineNotice(tokens),
                const SizedBox(height: 12),
              ],
              _buildNativeReaderSurface(
                isDark: isDark,
                tokens: tokens,
                child: LatexHtmlWidget(
                  data: body,
                  baseUrl: _resolveArticleUrl(),
                  httpHeaders: _articleMediaHeaders,
                  deferImageLoading: !_articleMediaHeadersResolved,
                  onLinkTap: _onLinkTap,
                  onImageLongPress: widget.onImageLongPress == null
                      ? null
                      : _onInlineImageLongPress,
                  textStyle: TextStyle(
                    fontSize: settings.fontSize,
                    height: settings.lineHeight,
                    fontFamily: _readerFontFamily(settings),
                  ),
                  isDarkMode: isDark,
                  style: {
                    'body': Style(
                      fontSize: FontSize(settings.fontSize),
                      lineHeight: LineHeight(settings.lineHeight),
                      color: isDark
                          ? const Color(0xFFE6E7EB)
                          : const Color(0xFF1F2933),
                      backgroundColor: Colors.transparent,
                      margin: Margins.zero,
                      padding: HtmlPaddings.zero,
                    ),
                    'p': Style(
                      margin: Margins.only(
                        top: settings.fontSize * 0.32,
                        bottom: settings.fontSize * 0.88,
                      ),
                    ),
                    'h1': Style(
                      fontWeight: FontWeight.w800,
                      fontSize: FontSize(settings.fontSize * 1.55),
                      margin: Margins.only(
                        top: settings.fontSize,
                        bottom: settings.fontSize * 0.45,
                      ),
                    ),
                    'h2': Style(
                      fontWeight: FontWeight.w700,
                      fontSize: FontSize(settings.fontSize * 1.35),
                      margin: Margins.only(
                        top: settings.fontSize,
                        bottom: settings.fontSize * 0.45,
                      ),
                    ),
                    'h3': Style(
                      fontWeight: FontWeight.w700,
                      fontSize: FontSize(settings.fontSize * 1.18),
                      margin: Margins.only(
                        top: settings.fontSize,
                        bottom: settings.fontSize * 0.45,
                      ),
                    ),
                    'ul': Style(
                      margin: Margins.symmetric(
                        vertical: settings.fontSize * 0.5,
                      ),
                      padding: HtmlPaddings.only(left: settings.fontSize * 1.2),
                    ),
                    'ol': Style(
                      margin: Margins.symmetric(
                        vertical: settings.fontSize * 0.5,
                      ),
                      padding: HtmlPaddings.only(left: settings.fontSize * 1.2),
                    ),
                    'img': Style(
                      width: Width(100, Unit.percent),
                      height: Height.auto(),
                    ),
                    'a': Style(
                      color: isDark
                          ? const Color(0xFF89C2FF)
                          : const Color(0xFF0F62FE),
                      textDecoration: TextDecoration.underline,
                    ),
                    'blockquote': Style(
                      backgroundColor: contentSurfaceColor.withValues(
                        alpha: isDark ? 0.62 : 0.45,
                      ),
                      border: Border.all(color: tokens.separator, width: 0.5),
                      padding: HtmlPaddings.all(12),
                      margin: Margins.symmetric(vertical: 16),
                    ),
                    'pre, code': Style(
                      backgroundColor: isDark
                          ? const Color(0xFF161A20)
                          : const Color(0xFFF4F6F8),
                      padding: HtmlPaddings.all(8),
                      margin: Margins.symmetric(
                        vertical: settings.fontSize * 0.55,
                      ),
                    ),
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOfflineNotice(AppColorTokens tokens) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.warning.withValues(alpha: 0.28)),
        ),
        child: Row(
          children: [
            Icon(Icons.wifi_off_rounded, size: 18, color: tokens.warning),
            const SizedBox(width: 8),
            Expanded(child: Text(_offlineNotice!)),
            IconButton(
              tooltip: '关闭提示',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () => setState(() => _offlineNotice = null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNativeReaderSurface({
    required bool isDark,
    required AppColorTokens tokens,
    required Widget child,
  }) {
    final hasLeadMedia = _article.image?.trim().isNotEmpty == true;
    return Column(
      key: const ValueKey('rss-native-reader-surface'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasLeadMedia) ...[
          _buildNativeLeadMedia(isDark: isDark, tokens: tokens),
          const SizedBox(height: 20),
        ],
        child,
      ],
    );
  }

  Widget _buildNativeLeadMedia({
    required bool isDark,
    required AppColorTokens tokens,
  }) {
    final imageUrl = _article.image?.trim();
    if (imageUrl == null || imageUrl.isEmpty) {
      return const SizedBox.shrink();
    }

    return KeyedSubtree(
      key: const ValueKey('rss-reader-lead-media'),
      child: FutureBuilder<RssMediaRequestContext>(
        future: _resolveNativeLeadMediaContext(imageUrl),
        builder: (context, snapshot) {
          final mediaContext = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done ||
              snapshot.hasError ||
              mediaContext == null ||
              mediaContext.url.trim().isEmpty) {
            return _buildNativeLeadMediaFallback(
              isDark: isDark,
              tokens: tokens,
            );
          }

          return GestureDetector(
            onLongPress: widget.onImageLongPress == null
                ? null
                : () => widget.onImageLongPress!(mediaContext),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: CachedNetworkImage(
                  imageUrl: mediaContext.url,
                  httpHeaders: mediaContext.headers,
                  fit: BoxFit.contain,
                  placeholder: (context, url) =>
                      _buildNativeLeadMediaFallbackFill(
                        isDark: isDark,
                        tokens: tokens,
                      ),
                  errorWidget: (context, url, error) =>
                      _buildNativeLeadMediaFallbackFill(
                        isDark: isDark,
                        tokens: tokens,
                      ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _onInlineImageLongPress(String? url) async {
    if (widget.onImageLongPress == null || url == null || url.isEmpty) return;
    final article = _article;
    final request = await resolveRssMediaRequestContext(
      rawUrl: url,
      source: widget.source,
      fallbackReferer: _resolveArticleUrl(),
    );
    if (mounted && _article.key == article.key) {
      widget.onImageLongPress?.call(request);
    }
  }

  Future<RssMediaRequestContext> _resolveNativeLeadMediaContext(
    String imageUrl,
  ) {
    final key = '${widget.source.sourceUrl}|${_resolveArticleUrl()}|$imageUrl';
    if (_leadMediaRequestKey != key) {
      _leadMediaRequestKey = key;
      _leadMediaRequestFuture = resolveRssMediaRequestContext(
        rawUrl: imageUrl,
        source: widget.source,
        fallbackReferer: _resolveArticleUrl(),
      );
    }
    return _leadMediaRequestFuture!;
  }

  Widget _buildNativeLeadMediaFallback({
    required bool isDark,
    required AppColorTokens tokens,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: _buildNativeLeadMediaFallbackFill(
          isDark: isDark,
          tokens: tokens,
        ),
      ),
    );
  }

  Widget _buildNativeLeadMediaFallbackFill({
    required bool isDark,
    required AppColorTokens tokens,
  }) {
    return ColoredBox(
      color: isDark ? const Color(0xFF20242B) : tokens.systemGray5,
      child: Center(
        child: Icon(
          CupertinoIcons.photo,
          color: isDark ? Colors.white38 : tokens.systemGray,
          size: 28,
        ),
      ),
    );
  }

  Widget _buildWebPresentation() {
    return Consumer<RssReaderSettingsProvider>(
      builder: (context, settingsProvider, _) {
        final settings = settingsProvider.settings;
        final brightness = Theme.of(context).brightness;
        final isDark = settings.darkMode || brightness == Brightness.dark;

        return ColoredBox(
          color: _readerBackgroundColor(context, isDark),
          child: SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxWidth = _readerMaxWidth(constraints.maxWidth);
                final compact = _isCompactReaderLayout(constraints);
                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 12 : 16,
                        compact ? 8 : 12,
                        compact ? 12 : 16,
                        compact ? 8 : 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildArticleHeader(
                            context,
                            isDark: isDark,
                            compact: compact,
                          ),
                          SizedBox(height: compact ? 6 : 8),
                          Expanded(child: _buildWebView()),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildNativeStatePresentation({
    required String title,
    required String message,
    required IconData icon,
    bool showLoading = false,
    String? primaryActionLabel,
    VoidCallback? onPrimaryAction,
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
    String? tertiaryActionLabel,
    VoidCallback? onTertiaryAction,
  }) {
    final brightness = Theme.of(context).brightness;
    final settings = context.read<RssReaderSettingsProvider>().settings;
    final isDark = settings.darkMode || brightness == Brightness.dark;

    return _buildReaderScrollPresentation(
      context: context,
      isDark: isDark,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 28, 8, 28),
        child: _buildReaderStatePanel(
          title: title,
          message: message,
          icon: icon,
          isDark: isDark,
          showLoading: showLoading,
          primaryActionLabel: primaryActionLabel,
          onPrimaryAction: onPrimaryAction,
          secondaryActionLabel: secondaryActionLabel,
          onSecondaryAction: onSecondaryAction,
          tertiaryActionLabel: tertiaryActionLabel,
          onTertiaryAction: onTertiaryAction,
        ),
      ),
    );
  }

  String _withoutInlineMediaPlayers(String html) {
    if (html.isEmpty) return html;
    final fragment = html_parser.parseFragment(html);
    for (final element in fragment.querySelectorAll('video, audio, iframe')) {
      element.remove();
    }
    if (_isBilibiliArticle) {
      for (final script in fragment.querySelectorAll('script')) {
        script.remove();
      }
    }
    return fragment.outerHtml;
  }

  bool get _isBilibiliArticle {
    final original = normalizeRssMediaHttpUrl(_resolveArticleUrl());
    return original != null && isRssBilibiliVideoPage(original);
  }

  bool get _prefersNativeVideo {
    if (widget.source.contentRenderMode == ContentRenderMode.webView) {
      return false; // Preserve an explicit source preference.
    }
    if (_isBilibiliArticle) return true;
    return _articleMedia.any(
          (media) => media.kind == RssMediaKind.video && media.isNativePlayable,
        ) &&
        !isRssWebViewPlaybackHtml(resolveRssReadableHtml(_article));
  }

  int get _initialRenderMode => _prefersNativeVideo
      ? ContentRenderMode.native
      : widget.source.effectiveRenderMode;

  List<RssMediaItem> get _articleMedia {
    final html = resolveRssReadableHtml(_article);
    final url = _resolveArticleUrl();
    final cached = _mediaCache;
    if (cached != null && cached.$1 == html && cached.$2 == url) {
      return cached.$3;
    }
    final original = normalizeRssMediaHttpUrl(url);
    final items = RssVideoExtractor().extractMedia(
      html,
      baseUrl: url,
      articleUrl: url,
      includeScriptUrls: original == null || !isRssBilibiliVideoPage(original),
    );
    _mediaCache = (html, url, items);
    return items;
  }

  bool get _articleHasMedia => _articleMedia.isNotEmpty;

  Future<void> _openMediaInBrowser(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (e) {
      AppLogger.instance.debug('[RSS] Cannot open media in browser: $e');
    }
    if (mounted) {
      _showReaderFeedback(
        '无法打开播放页面',
        icon: Icons.error_outline_rounded,
        isError: true,
      );
    }
  }

  Map<String, String> _inlineMediaHeaders(Uri uri) {
    final original = normalizeRssMediaHttpUrl(_resolveArticleUrl());
    final source = normalizeRssMediaHttpUrl(widget.source.sourceUrl);
    // A feed's custom auth must never follow a video to a different origin.
    if (original == null ||
        original.origin != uri.origin ||
        source?.origin != uri.origin) {
      return const {};
    }
    return _buildRequestHeaders();
  }

  /// 原生播放视频
  void _handlePlayNative() {
    try {
      final extractor = RssVideoExtractor();
      final mediaItems = _articleMedia;

      if (mediaItems.isEmpty) return;

      final nativePlayableItems = mediaItems
          .where((item) => item.isNativePlayable)
          .toList();
      final nativeCandidate = extractor.pickPreferredMedia(mediaItems);
      if (nativeCandidate == null ||
          !nativeCandidate.isNativePlayable ||
          nativePlayableItems.isEmpty) {
        _showReaderFeedback('当前视频更适合网页模式播放', icon: Icons.public_rounded);
        _handlePlayInWebView();
        return;
      }

      final original = normalizeRssMediaHttpUrl(_resolveArticleUrl());
      final source = normalizeRssMediaHttpUrl(widget.source.sourceUrl);
      // Do not forward a subscription's custom auth headers to a linked CDN.
      final sameOrigin =
          original != null &&
          source?.origin == original.origin &&
          nativePlayableItems.every(
            (item) => Uri.parse(item.url).origin == original.origin,
          );
      final videoHeaders = sameOrigin ? _buildRequestHeaders() : null;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (playerContext) => RssNativeVideoPlayerPage(
            mediaItems: nativePlayableItems,
            title: _article.title,
            httpHeaders: videoHeaders,
            fallbackLabel: original == null ? '用浏览器打开媒体' : '用浏览器打开原文',
            onOpenFallback: () {
              Navigator.of(playerContext).pop();
              _openMediaInBrowser(original ?? Uri.parse(nativeCandidate.url));
            },
          ),
        ),
      );
    } catch (e) {
      AppLogger.instance.error('[RSS] 原生播放失败: $e');
      _showReaderFeedback(
        '播放失败: $e',
        icon: Icons.error_outline_rounded,
        isError: true,
      );
    }
  }

  /// 网页播放视频（切换到 WebView 模式）
  void _handlePlayInWebView() {
    try {
      if (isRssWebViewPlaybackHtml(resolveRssReadableHtml(_article))) {
        _switchToRenderedArticleWebViewMode();
        _showReaderFeedback('已切换到网页播放页', icon: Icons.public_rounded);
        return;
      }
      _switchToOriginalArticleWebViewMode();
      _showReaderFeedback('已切换到原网页播放', icon: Icons.public_rounded);
    } catch (e) {
      AppLogger.instance.error('[RSS] 网页播放失败: $e');
      _showReaderFeedback(
        '网页播放失败: $e',
        icon: Icons.error_outline_rounded,
        isError: true,
      );
    }
  }

  Widget _buildWebView() {
    final isDark = _resolveReaderDarkMode(context);
    if (_controller == null) {
      if (_contentError != null) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: _buildReaderStatePanel(
            title: '正文提取失败',
            message: _contentError!,
            icon: Icons.article_outlined,
            isDark: isDark,
            primaryActionLabel: '重试提取',
            onPrimaryAction: _loadContent,
            secondaryActionLabel: '浏览器打开',
            onSecondaryAction: _canOpenArticleInBrowser()
                ? _openArticleInBrowser
                : null,
          ),
        );
      }
      if (_webError != null) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: _buildReaderStatePanel(
            title: '网页加载失败',
            message: _webError!,
            icon: Icons.language_rounded,
            isDark: isDark,
            primaryActionLabel: '重新加载',
            onPrimaryAction: _initializeWebView,
            secondaryActionLabel: '浏览器打开',
            onSecondaryAction: _canOpenArticleInBrowser()
                ? _openArticleInBrowser
                : null,
            tertiaryActionLabel: hasRssReadableHtml(_article) ? '返回原生摘要' : null,
            onTertiaryAction: hasRssReadableHtml(_article)
                ? _returnToNativeSummary
                : null,
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.all(20),
        child: _buildReaderStatePanel(
          title: '正在加载网页',
          message: '我们正在打开原始网页内容，请稍候片刻。',
          icon: Icons.public_rounded,
          isDark: isDark,
          showLoading: true,
          secondaryActionLabel: '浏览器打开',
          onSecondaryAction: _canOpenArticleInBrowser()
              ? _openArticleInBrowser
              : null,
        ),
      );
    }

    return Stack(
      children: [
        KeyedSubtree(
          key: const ValueKey('rss-reader-webview-ready'),
          child: WebViewWidget(controller: _controller!),
        ),
        if (_progress > 0 && _progress < 1)
          Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(
              value: _progress,
              minHeight: 3,
              backgroundColor: Colors.transparent,
            ),
          ),
        if (_webError != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Material(
                  color: Colors.transparent,
                  child: _buildReaderStatePanel(
                    title: '网页加载异常',
                    message: _webError!,
                    icon: Icons.warning_amber_rounded,
                    isDark: isDark,
                    primaryActionLabel: '重新加载',
                    onPrimaryAction: _initializeWebView,
                    secondaryActionLabel: '浏览器打开',
                    onSecondaryAction: _canOpenArticleInBrowser()
                        ? _openArticleInBrowser
                        : null,
                    tertiaryActionLabel: hasRssReadableHtml(_article)
                        ? '返回原生摘要'
                        : null,
                    onTertiaryAction: hasRssReadableHtml(_article)
                        ? _returnToNativeSummary
                        : null,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildReaderScrollPresentation({
    required BuildContext context,
    required bool isDark,
    required Widget child,
  }) {
    return ColoredBox(
      color: _readerBackgroundColor(context, isDark),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth.clamp(0.0, 704.0).toDouble();
            final compact = _isCompactReaderLayout(constraints);
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 20 : 28,
                    compact ? 12 : 20,
                    compact ? 20 : 28,
                    36,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildArticleHeader(
                        context,
                        isDark: isDark,
                        compact: compact,
                      ),
                      SizedBox(height: compact ? 12 : 16),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: isDark
                            ? Colors.white12
                            : AppColorTokens.of(context).separator,
                      ),
                      SizedBox(height: compact ? 16 : 22),
                      child,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildArticleHeader(
    BuildContext context, {
    required bool isDark,
    required bool compact,
  }) {
    final theme = Theme.of(context);
    final inWeb = _isShowingWebPresentation();
    final settings = context.watch<RssReaderSettingsProvider>().settings;
    final title = Text(
      _article.title,
      style: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: inWeb
            ? (compact ? 18 : 22)
            : (compact ? 26 : 32) + (settings.fontSize - 16) * 0.75,
        fontFamily: inWeb ? null : _readerFontFamily(settings),
        height: 1.22,
        color: isDark ? const Color(0xFFF3F4F6) : const Color(0xFF18212D),
      ),
      maxLines: inWeb ? (compact ? 2 : 3) : null,
      overflow: inWeb ? TextOverflow.ellipsis : TextOverflow.clip,
    );
    final headerTrailing = widget.headerTrailing;
    final metadataColor = isDark
        ? const Color(0xFFB7BEC9)
        : const Color(0xFF52606D);
    final contentLabel = _resolveContentModeLabel();
    final readableHtml = resolveRssReadableHtml(_article);
    final details = <String>[
      if (_article.pubDateTime != null) _article.formattedPubDate,
      if (contentLabel == '原生阅读' && readableHtml.trim().isNotEmpty)
        '约 ${_estimatedReadMinutes(readableHtml)} 分钟',
    ];

    Widget titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.source.sourceName,
          maxLines: inWeb ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge?.copyWith(
            color: metadataColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: inWeb ? 4 : 10),
        Semantics(header: true, child: title),
        if (!inWeb && details.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final detail in details)
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: metadataColor,
                  ),
                ),
            ],
          ),
        ],
        if (contentLabel == '摘要')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  '当前显示订阅摘要',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: metadataColor,
                  ),
                ),
                if (_canExtractContent() && !_isBilibiliArticle)
                  TextButton(
                    onPressed: _openArticleInBrowser,
                    style: TextButton.styleFrom(
                      foregroundColor: isDark
                          ? const Color(0xFF89C2FF)
                          : const Color(0xFF0F62FE),
                    ),
                    child: const Text('打开原文'),
                  ),
              ],
            ),
          ),
      ],
    );

    if (headerTrailing == null) return titleBlock;

    return LayoutBuilder(
      builder: (context, constraints) {
        final shouldStackActions = constraints.maxWidth < (compact ? 520 : 680);

        if (shouldStackActions) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleBlock,
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: headerTrailing),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: 8),
            headerTrailing,
          ],
        );
      },
    );
  }

  int _estimatedReadMinutes(String html) {
    final plainText = (html_parser.parse(html).body?.text ?? html)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (plainText.length < 500) return 1;
    return (plainText.length / 500).ceil();
  }

  Widget _buildReaderStatePanel({
    required String title,
    required String message,
    required IconData icon,
    required bool isDark,
    bool showLoading = false,
    String? primaryActionLabel,
    VoidCallback? onPrimaryAction,
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
    String? tertiaryActionLabel,
    VoidCallback? onTertiaryAction,
  }) {
    final theme = Theme.of(context);
    final tokens = AppColorTokens.of(context);

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: tokens.primary.withValues(alpha: isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(18),
          ),
          child: showLoading
              ? const CupertinoActivityIndicator(radius: 14)
              : Icon(icon, color: tokens.primary, size: 28),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : const Color(0xFF101828),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            height: 1.5,
            color: isDark
                ? Colors.white.withValues(alpha: 0.72)
                : const Color(0xFF52606D),
          ),
        ),
        if (primaryActionLabel != null ||
            secondaryActionLabel != null ||
            tertiaryActionLabel != null) ...[
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              if (primaryActionLabel != null && onPrimaryAction != null)
                FilledButton(
                  onPressed: onPrimaryAction,
                  child: Text(primaryActionLabel),
                ),
              if (secondaryActionLabel != null && onSecondaryAction != null)
                OutlinedButton(
                  onPressed: onSecondaryAction,
                  child: Text(secondaryActionLabel),
                ),
              if (tertiaryActionLabel != null && onTertiaryAction != null)
                TextButton(
                  onPressed: onTertiaryAction,
                  child: Text(tertiaryActionLabel),
                ),
            ],
          ),
        ],
      ],
    );
  }

  bool _canOpenArticleInBrowser() =>
      normalizeRssMediaHttpUrl(_resolveArticleUrl()) != null;

  Future<void> _openArticleInBrowser() async {
    final uri = normalizeRssMediaHttpUrl(_resolveArticleUrl());
    if (uri != null) await _openMediaInBrowser(uri);
  }

  double _readerMaxWidth(double viewportWidth) {
    return resolveRssReaderMaxWidth(viewportWidth);
  }

  bool _isCompactReaderLayout(BoxConstraints constraints) {
    return constraints.maxWidth < 390 || constraints.maxHeight < 740;
  }

  bool _resolveReaderDarkMode(BuildContext context) {
    final settings = context.read<RssReaderSettingsProvider>().settings;
    final brightness = Theme.of(context).brightness;
    return settings.darkMode || brightness == Brightness.dark;
  }

  bool _isShowingWebPresentation() {
    if (_forceNativeSummary && hasRssReadableHtml(_article)) return false;
    if (_forceWebView || _initialRenderMode == ContentRenderMode.webView) {
      return true;
    }
    if (_prefersNativeVideo) return false;
    if (_controller != null &&
        (!hasRssReadableHtml(_article) ||
            isRssWebViewPlaybackHtml(resolveRssReadableHtml(_article)))) {
      return true;
    }
    return false;
  }

  String _resolveContentModeLabel() {
    if (_isShowingWebPresentation()) return '网页查看';
    final content = _article.content?.trim();
    if (content == null || content.isEmpty) {
      final description = _article.description?.trim();
      if (description != null && description.isNotEmpty) return '摘要';
    }
    return '原生阅读';
  }

  Color _readerBackgroundColor(BuildContext context, bool isDark) {
    final tokens = AppColorTokens.of(context);
    return isDark ? _rssDarkReadingBackground : tokens.cardBackground;
  }

  Color _contentSurfaceColor(
    BuildContext context,
    AppColorTokens tokens,
    bool isDark,
  ) {
    return isDark ? const Color(0xFF171B21) : tokens.cardBackground;
  }

  String? _readerFontFamily(RssReaderSettings settings) {
    return settings.fontFamily == 'system' ? null : settings.fontFamily;
  }

  void _showReaderFeedback(
    String message, {
    IconData? icon,
    bool isError = false,
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      _buildReaderFeedbackSnackBar(
        context,
        message,
        icon: icon,
        isError: isError,
      ),
    );
  }

  Future<String?> getTextContent() async {
    // WebView mode
    if (_isShowingWebPresentation()) {
      if (_controller != null) {
        try {
          final result = await _controller!.runJavaScriptReturningResult(
            'document.body.innerText',
          );
          if (result is String) {
            var text = result;
            // Remove surrounding quotes if present (common in returning JSON/Strings from eval)
            if (text.startsWith('"') && text.endsWith('"')) {
              text = text.substring(1, text.length - 1);
            }
            // Basic JSON unescape
            text = text.replaceAll(r'\n', '\n').replaceAll(r'\t', '\t');
            return text;
          }
          return result.toString();
        } catch (e) {
          AppLogger.instance.error('WebView text extraction failed: $e');
        }
      }
    }

    // Native Content mode
    final readableHtml = resolveRssReadableHtml(_article);
    if (readableHtml.isNotEmpty) {
      try {
        final document = html_parser.parse(readableHtml);
        return document.body?.text;
      } catch (e) {
        AppLogger.instance.error('Native text extraction failed: $e');
      }
    }

    return null;
  }
}

@visibleForTesting
double resolveRssReaderMaxWidth(double viewportWidth) {
  if (viewportWidth >= 840) return 760;
  return viewportWidth;
}

@visibleForTesting
bool isRssOfflineError(Object error) {
  if (error is SocketException) return true;
  if (error is DioException && error.type == DioExceptionType.connectionError) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return text.contains('failed host lookup') ||
      text.contains('network is unreachable') ||
      text.contains('connection failed') ||
      text.contains('connection refused');
}

enum RssWebViewLoadTarget { inlineHtml, originalUrl }

RssWebViewLoadTarget resolveRssWebViewLoadTarget({
  required bool preferRenderedArticleHtml,
  required bool forceOriginalUrl,
  required RssArticle article,
}) {
  if (forceOriginalUrl) return RssWebViewLoadTarget.originalUrl;
  final readableHtml = resolveRssReadableHtml(article);
  if (isRssWebViewPlaybackHtml(readableHtml)) {
    return RssWebViewLoadTarget.inlineHtml;
  }
  if (preferRenderedArticleHtml && readableHtml.isNotEmpty) {
    return RssWebViewLoadTarget.inlineHtml;
  }
  return RssWebViewLoadTarget.originalUrl;
}

bool shouldUseRenderedArticleHtml({
  required bool preferRenderedArticleHtml,
  required RssArticle article,
}) {
  return resolveRssWebViewLoadTarget(
        preferRenderedArticleHtml: preferRenderedArticleHtml,
        forceOriginalUrl: false,
        article: article,
      ) ==
      RssWebViewLoadTarget.inlineHtml;
}
