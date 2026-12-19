import 'package:html/parser.dart' as html;
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';

/// Classifies the parsed response, not the HTTP status. Never rewrites rule
/// output. Match only complete error messages, not words inside a chapter.
enum ChapterBodyIssue implements Exception {
  login('需登录'),
  server('网络错误'),
  invalid('解析失败');

  const ChapterBodyIssue(this.reason);
  final String reason;

  static final _markup = RegExp(r'<[a-z!/]', caseSensitive: false);
  static final _blank = RegExp(r'[\s\u200b\ufeff\u00a0]+');
  static final _login = RegExp(
    r'^(?:(?:请|需要|必须|您尚未|您未|您还未|您还没有|未)?(?:先)?登录(?:后(?:继续|才能|才可|方可)?(?:阅读|查看|访问|获取)(?:本章|正文|内容)?)?|loginrequired|pleaselogin|pleasesignin)[。.!！:：]*$',
    caseSensitive: false,
  );
  static final _placeholder = RegExp(
    r'^(?:(?:本章|正文|章节|内容)?(?:暂未更新|暂无内容|暂无正文|暂无章节内容|加载中|加载失败|获取失败|正在加载|无法阅读|内容为空|内容暂缺|未找到|不存在)|本章未完[，,]?请点击下一页继续阅读|404(?:notfound)?|403(?:forbidden)?|5\d\d|accessdenied|forbidden|notfound|error|null|undefined|\{\}|\[\]|[-.。…]+)[。.!！…]*$',
    caseSensitive: false,
  );
  static final _serverError = RegExp(
    r'^(?:(?:500:?)?internalservererror|(?:501:?)?notimplemented|(?:502:?)?badgateway|'
    r'(?:503:?)?service(?:temporarily)?unavailable|(?:504:?)?gatewaytime-?out|'
    r'52[0-4](?::?error)?(?::?(?:webserverisdown|connectiontimedout|originisunreachable|anunknownerroroccurred))?)'
    r'[.!。！]*(?:nginx(?:/[\d.]+)?|cloudflare)?$',
    caseSensitive: false,
  );
  static final _http = RegExp('https?://', caseSensitive: false);

  static ChapterBodyIssue? detect(int type, String chapterUrl, String content) {
    var text = content.trim();
    // With no content rule the engine returns the chapter URL verbatim.
    // For audio it may be the media itself; still validate it as a URL below.
    final audio = BookType.isAudio(type);
    if (!audio && text == chapterUrl) return invalid;
    var hasImages = false;
    if (_markup.hasMatch(text) || text.contains('&nbsp;')) {
      final fragment = html.parseFragment(text);
      if (fragment.querySelector('input[type=password]') != null) return login;
      for (final element in fragment.querySelectorAll(
        'script, style, template, title',
      )) {
        element.remove();
      }
      if (fragment.querySelector('img') != null) {
        hasImages = MangaImageParser.parse(fragment.outerHtml).isNotEmpty;
      }
      text = fragment.text ?? '';
    }
    final normalized = text.replaceAll(_blank, '');
    if (_login.hasMatch(normalized)) return login;
    if (_serverError.hasMatch(normalized)) return server;
    if (hasImages && !audio) return null;
    if (normalized.isEmpty ||
        _placeholder.hasMatch(normalized) ||
        BookType.isImage(type)) {
      return invalid;
    }
    // Avoid parsing an entire prose chapter as a URI.
    if (audio && text.startsWith('//')) text = 'https:$text';
    if (!text.startsWith(_http)) return audio ? invalid : null;
    final uri = Uri.tryParse(text);
    final isLink =
        uri != null &&
        (uri.isScheme('https') || uri.isScheme('http')) &&
        uri.hasAuthority;
    if (audio) return isLink && uri.host.isNotEmpty ? null : invalid;
    return isLink ? invalid : null;
  }
}
