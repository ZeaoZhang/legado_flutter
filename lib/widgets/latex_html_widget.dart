import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:legado_ios/services/rss/latex_renderer.dart';
import 'package:legado_ios/utils/network_utils.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 支持 LaTeX 渲染的 HTML Widget
///
/// 基于 flutter_html，增加了对 LaTeX 公式的原生渲染支持
class LatexHtmlWidget extends StatelessWidget {
  const LatexHtmlWidget({
    super.key,
    required this.data,
    this.style,
    this.onLinkTap,
    this.onImageLongPress,
    this.textStyle,
    this.isDarkMode = false,
    this.baseUrl,
    this.httpHeaders,
    this.deferImageLoading = false,
  });

  /// HTML 内容
  final String data;

  /// 自定义样式
  final Map<String, Style>? style;

  /// 链接点击回调
  final void Function(String? url, Map<String, String> attributes)? onLinkTap;

  /// 图片长按回调
  final void Function(String? url)? onImageLongPress;

  /// 文本样式
  final TextStyle? textStyle;

  /// 是否暗黑模式
  final bool isDarkMode;

  /// 内容基准 URL（用于补全相对媒体地址）
  final String? baseUrl;

  /// HTTP headers used by native image requests.
  final Map<String, String>? httpHeaders;
  final bool deferImageLoading;

  @override
  Widget build(BuildContext context) {
    final processedData = _preprocessLatex(data);
    final textColor = isDarkMode
        ? const Color(0xFFE0E0E0)
        : const Color(0xFF333333);
    final linkColor = isDarkMode
        ? const Color(0xFF64B5F6)
        : const Color(0xFF1976D2);

    return Html(
      data: processedData,
      onLinkTap: (url, attributes, element) {
        if (onLinkTap != null) {
          onLinkTap!(url, attributes);
        } else {
          _defaultLinkHandler(url);
        }
      },
      extensions: [
        // 自定义 LaTeX 标签扩展
        TagExtension(
          tagsToExtend: {'latex-inline'},
          builder: (extensionContext) {
            final formula = extensionContext.element?.text ?? '';
            return Math.tex(
              formula,
              mathStyle: MathStyle.text,
              textStyle:
                  textStyle?.copyWith(color: textColor) ??
                  TextStyle(color: textColor),
              onErrorFallback: (err) => _buildErrorWidget(formula, false),
            );
          },
        ),
        TagExtension(
          tagsToExtend: {'latex-block'},
          builder: (extensionContext) {
            final formula = extensionContext.element?.text ?? '';
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  formula,
                  mathStyle: MathStyle.display,
                  textStyle:
                      textStyle?.copyWith(color: textColor) ??
                      TextStyle(color: textColor),
                  onErrorFallback: (err) => _buildErrorWidget(formula, true),
                ),
              ),
            );
          },
        ),
        // Video/Audio/Iframe support
        TagExtension(
          tagsToExtend: {'iframe', 'video', 'audio'},
          builder: (context) {
            final element = context.element;
            if (element == null) return const SizedBox();

            final attributes = element.attributes;
            final tagName = element.localName;

            if (tagName == 'iframe') {
              final src = _normalizeUrl(
                attributes['src'] ?? attributes['data-src'],
              );
              if (src.isEmpty) return const SizedBox();
              // check height
              final height = double.tryParse(attributes['height'] ?? '') ?? 200;
              return SizedBox(
                height: height,
                child: _MediaWebView(url: src),
              );
            } else if (tagName == 'video' || tagName == 'audio') {
              final sourceElement = element.querySelector(
                'source[src], source[data-src]',
              );
              final src = _normalizeUrl(
                attributes['src'] ??
                    attributes['data-src'] ??
                    sourceElement?.attributes['src'] ??
                    sourceElement?.attributes['data-src'],
              );
              if (src.isEmpty) return const SizedBox();

              final htmlContent =
                  '''
                <!DOCTYPE html>
                <html>
                <head><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>
                <body style="margin:0;padding:0;background-color:black;display:flex;justify-content:center;align-items:center;height:100vh;">
                  <$tagName src="$src" controls style="width:100%;height:100%;object-fit:contain;"></$tagName>
                </body>
                </html>
              ''';
              return AspectRatio(
                aspectRatio: 16 / 9,
                child: _MediaWebView(htmlContent: htmlContent),
              );
            }
            return const SizedBox();
          },
        ),
        TagExtension(
          tagsToExtend: {'img'},
          builder: (context) {
            final element = context.element;
            final src = _normalizeUrl(
              element?.attributes['src'] ?? element?.attributes['data-src'],
            );
            if (src.isEmpty) return const SizedBox.shrink();

            return GestureDetector(
              onLongPress: () {
                if (onImageLongPress != null) {
                  onImageLongPress!(src);
                }
              },
              child: deferImageLoading
                  ? const Icon(Icons.photo)
                  : Image.network(
                      src,
                      headers: httpHeaders,
                      width: double.infinity,
                      fit: BoxFit.contain,
                      errorBuilder: (ctx, err, stack) =>
                          const Icon(Icons.broken_image),
                    ),
            );
          },
        ),
      ],
      style: {
        'body': Style(
          fontSize: FontSize(textStyle?.fontSize ?? 16),
          lineHeight: const LineHeight(1.6),
          color: textColor,
          margin: Margins.zero,
          padding: HtmlPaddings.zero,
        ),
        'p': Style(margin: Margins.symmetric(vertical: 8)),
        'img': Style(width: Width(100, Unit.percent), height: Height.auto()),
        'a': Style(color: linkColor, textDecoration: TextDecoration.underline),
        'pre': Style(
          backgroundColor: isDarkMode
              ? const Color(0xFF2D2D2D)
              : const Color(0xFFF5F5F5),
          padding: HtmlPaddings.all(12),
        ),
        'code': Style(
          backgroundColor: isDarkMode
              ? const Color(0xFF2D2D2D)
              : const Color(0xFFF5F5F5),
          fontFamily: 'monospace',
          padding: HtmlPaddings.symmetric(horizontal: 4, vertical: 2),
        ),
        // 合并自定义样式
        ...?style,
      },
    );
  }

  /// 预处理 HTML，将 LaTeX 公式转换为自定义标签
  ///
  /// 使用单次遍历策略，避免嵌套匹配和重复转义问题
  String _preprocessLatex(String html) {
    if (!LatexRenderer.containsLatex(html)) {
      return html;
    }

    // 统一正则：一次性匹配所有 LaTeX 格式，避免多次替换导致嵌套
    // 顺序重要：长分隔符优先（$$、\[、\begin 优先于 $、\(）
    final latexPattern = RegExp(
      r'(\$\$[\s\S]+?\$\$)|' // $$...$$ 块级
      r'(\\begin\{(?:equation|align|gather|multline)\*?\}[\s\S]+?\\end\{(?:equation|align|gather|multline)\*?\})|' // \begin...\end 环境
      r'(\\\[[\s\S]+?\\\])|' // \[...\] 块级
      r'(\\\([\s\S]+?\\\))|' // \(...\) 行内
      r'(?<!\$)\$([^\$\n]+?)\$(?!\$)', // $...$ 行内（排除 $$）
      multiLine: true,
    );

    return html.replaceAllMapped(latexPattern, (match) {
      final fullMatch = match.group(0)!;

      // $$...$$ 块级公式
      if (match.group(1) != null) {
        final content = fullMatch.substring(2, fullMatch.length - 2).trim();
        return '<latex-block>${_escapeHtml(content)}</latex-block>';
      }

      // \begin{...}...\end{...} 环境（块级，保留完整环境语法）
      if (match.group(2) != null) {
        return '<latex-block>${_escapeHtml(fullMatch)}</latex-block>';
      }

      // \[...\] 块级公式
      if (match.group(3) != null) {
        final content = fullMatch.substring(2, fullMatch.length - 2).trim();
        return '<latex-block>${_escapeHtml(content)}</latex-block>';
      }

      // \(...\) 行内公式
      if (match.group(4) != null) {
        final content = fullMatch.substring(2, fullMatch.length - 2).trim();
        return '<latex-inline>${_escapeHtml(content)}</latex-inline>';
      }

      // $...$ 行内公式（match.group(5) 直接是内容，不含 $）
      if (match.group(5) != null) {
        return '<latex-inline>${_escapeHtml(match.group(5)!)}</latex-inline>';
      }

      return fullMatch;
    });
  }

  /// 转义 HTML 特殊字符（保留 LaTeX 命令）
  String _escapeHtml(String text) {
    // 只转义会破坏 HTML 结构的字符，保留 LaTeX 所需的 \ { } 等
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
  }

  /// 构建错误显示 Widget
  Widget _buildErrorWidget(String formula, bool isBlock) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      margin: EdgeInsets.symmetric(vertical: isBlock ? 8 : 0),
      decoration: BoxDecoration(
        color: Colors.red.withAlpha(25),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.red.withAlpha(76)),
      ),
      child: Text(
        formula,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: (textStyle?.fontSize ?? 14) * 0.85,
          color: Colors.red.shade700,
        ),
      ),
    );
  }

  /// 默认链接处理
  Future<void> _defaultLinkHandler(String? url) async {
    if (url == null || url.isEmpty) return;

    // 处理协议相对 URL
    var normalizedUrl = url;
    if (url.startsWith('//')) {
      normalizedUrl = 'https:$url';
    }

    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null) return;

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _normalizeUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return '';
    final trimmed = rawUrl.trim();
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return NetworkUtils.getAbsoluteURL(baseUrl, trimmed);
  }
}

class _MediaWebView extends StatefulWidget {
  const _MediaWebView({this.url, this.htmlContent});

  final String? url;
  final String? htmlContent;

  @override
  State<_MediaWebView> createState() => _MediaWebViewState();
}

class _MediaWebViewState extends State<_MediaWebView> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);

    if (widget.url != null) {
      _controller.loadRequest(Uri.parse(widget.url!));
    } else if (widget.htmlContent != null) {
      _controller.loadHtmlString(widget.htmlContent!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
