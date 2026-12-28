import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';

/// 书籍元数据清洗器
///
/// 负责清洗和验证书籍元数据,过滤书源规则返回的无效占位符
/// 确保元数据字段(name, author, tocUrl, coverUrl)包含合法值
class BookMetadataSanitizer {
  /// 识别为占位符的模式列表
  static final List<String> _placeholderPatterns = [
    '[]',
    '{}',
    'null',
    'undefined',
    '[object Object]',
    '[object]',
  ];

  /// 清洗 Book 对象的元数据
  ///
  /// [book] 待清洗的书籍对象
  /// [fallbackUrl] 回退URL,通常是书籍的 bookUrl
  /// 返回清洗后的 Book 对象
  static Book sanitizeBook(Book book, {String? fallbackUrl}) {
    final sanitizedTocUrl = _sanitizeTocUrl(
      book.tocUrl,
      fallbackUrl: fallbackUrl ?? book.bookUrl,
      bookName: book.name,
      source: book.originName,
    );

    final sanitizedName = _sanitizeTextField(
      book.name,
      fieldName: 'name',
      fallback: '未知书名 [${book.originName}]',
      bookUrl: book.bookUrl,
      source: book.originName,
    );

    final sanitizedAuthor = _sanitizeTextField(
      book.author,
      fieldName: 'author',
      fallback: '佚名',
      bookUrl: book.bookUrl,
      source: book.originName,
    );

    final sanitizedCoverUrl = _sanitizeUrl(
      book.coverUrl,
      fieldName: 'coverUrl',
      bookUrl: book.bookUrl,
      source: book.originName,
      allowEmpty: true, // 封面可以为空
    );

    // 如果有任何字段被清洗,返回新的 Book 对象
    if (sanitizedTocUrl != book.tocUrl ||
        sanitizedName != book.name ||
        sanitizedAuthor != book.author ||
        sanitizedCoverUrl != book.coverUrl) {
      return book.copyWith(
        tocUrl: sanitizedTocUrl,
        name: sanitizedName,
        author: sanitizedAuthor,
        coverUrl: sanitizedCoverUrl,
      );
    }

    return book;
  }

  /// 清洗 SearchBook 对象的元数据
  ///
  /// [searchBook] 待清洗的搜索结果对象
  /// 返回清洗后的 SearchBook 对象
  static SearchBook sanitizeSearchBook(SearchBook searchBook) {
    final sanitizedTocUrl = searchBook.tocUrl != null
        ? _sanitizeTocUrl(
            searchBook.tocUrl!,
            fallbackUrl: searchBook.bookUrl,
            bookName: searchBook.name,
            source: searchBook.originName,
          )
        : null;

    final sanitizedName = _sanitizeTextField(
      searchBook.name,
      fieldName: 'name',
      fallback: '未知书名 [${searchBook.originName}]',
      bookUrl: searchBook.bookUrl,
      source: searchBook.originName,
    );

    final sanitizedAuthor = _sanitizeTextField(
      searchBook.author,
      fieldName: 'author',
      fallback: '佚名',
      bookUrl: searchBook.bookUrl,
      source: searchBook.originName,
    );

    final sanitizedCoverUrl = _sanitizeUrl(
      searchBook.coverUrl,
      fieldName: 'coverUrl',
      bookUrl: searchBook.bookUrl,
      source: searchBook.originName,
      allowEmpty: true,
    );

    // 如果有任何字段被清洗,返回新的 SearchBook 对象
    if (sanitizedTocUrl != searchBook.tocUrl ||
        sanitizedName != searchBook.name ||
        sanitizedAuthor != searchBook.author ||
        sanitizedCoverUrl != searchBook.coverUrl) {
      return searchBook.copyWith(
        tocUrl: sanitizedTocUrl,
        name: sanitizedName,
        author: sanitizedAuthor,
        coverUrl: sanitizedCoverUrl,
      );
    }

    return searchBook;
  }

  /// 清洗目录URL
  ///
  /// 目录URL只要“可解析”即可（对齐 Legado/AnalyzeUrl 的行为），否则回退到 [fallbackUrl]：
  /// - 绝对 HTTP/HTTPS URL
  /// - data: URL
  /// - 相对路径（后续由 AnalyzeUrl/_resolveUrl 基于 baseUrl 解析为绝对 URL）
  /// 注意：包含书源规则语法（如 `@js:`, `<js>`, `{{...}}`）的字符串会被保留
  static String _sanitizeTocUrl(
    String tocUrl, {
    required String fallbackUrl,
    required String bookName,
    required String source,
  }) {
    // Search results often omit a dedicated TOC link until the detail page.
    if (tocUrl.trim().isEmpty) return fallbackUrl;

    // 如果包含书源规则语法，直接返回（不进行验证）
    if (_isRuleSyntax(tocUrl)) {
      return tocUrl;
    }

    if (_isPlaceholder(tocUrl)) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '[元数据清洗] tocUrl 为占位符,已回退',
        details: {
          '书名': bookName,
          '书源': source,
          '原始值': tocUrl,
          '回退值': fallbackUrl,
        },
      );
      return fallbackUrl;
    }

    // 可解析 URL：允许相对路径，避免误伤（目录请求阶段会基于 baseUrl 再解析）
    if (!_isResolvableUrl(tocUrl)) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '[元数据清洗] tocUrl 不是可解析URL,已回退',
        details: {
          '书名': bookName,
          '书源': source,
          '原始值': DiagnosticLogger.truncate(tocUrl),
          '回退值': DiagnosticLogger.truncate(fallbackUrl),
        },
      );
      return fallbackUrl;
    }

    return tocUrl;
  }

  /// 清洗文本字段(name, author等)
  ///
  /// 文本字段不能为空或占位符,否则使用 fallback
  static String _sanitizeTextField(
    String? value, {
    required String fieldName,
    required String fallback,
    required String bookUrl,
    required String source,
  }) {
    if (value == null || value.trim().isEmpty || _isPlaceholder(value)) {
      if (value != null && value.isNotEmpty) {
        DiagnosticLogger.logWarning(
          DiagnosticLogger.bookSourceEngine,
          '[元数据清洗] $fieldName 为占位符或空值,已使用默认值',
          details: {
            '书源': source,
            '原始值': value,
            '默认值': fallback,
            '书籍URL': DiagnosticLogger.truncate(bookUrl),
          },
        );
      }
      return fallback;
    }

    return value;
  }

  /// 清洗URL字段(coverUrl等)
  ///
  /// URL字段必须是合法的HTTP/HTTPS URL,或者为空(如果允许)
  /// 注意：包含书源规则语法（如 `@js:`, `<js>`, `{{...}}`）的字符串会被保留
  /// 注意：由于 Book.copyWith 使用 ?? 运算符，无法正确处理 null 值，
  ///      因此返回空字符串而非 null
  static String? _sanitizeUrl(
    String? url, {
    required String fieldName,
    required String bookUrl,
    required String source,
    bool allowEmpty = false,
  }) {
    if (url == null || url.trim().isEmpty) {
      return url; // 保持原值（null 或空字符串）
    }

    // 如果包含书源规则语法，直接返回（不进行验证）
    if (_isRuleSyntax(url)) {
      return url;
    }

    if (_isPlaceholder(url)) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '[元数据清洗] $fieldName 为占位符,已清除',
        details: {
          '书源': source,
          '原始值': url,
          '书籍URL': DiagnosticLogger.truncate(bookUrl),
        },
      );
      return '';
    }

    if (!_isValidHttpUrl(url)) {
      DiagnosticLogger.logWarning(
        DiagnosticLogger.bookSourceEngine,
        '[元数据清洗] $fieldName 不是合法HTTP URL,已清除',
        details: {
          '书源': source,
          '原始值': DiagnosticLogger.truncate(url),
          '书籍URL': DiagnosticLogger.truncate(bookUrl),
        },
      );
      return '';
    }

    return url;
  }

  /// 判断是否包含书源规则语法
  ///
  /// 书源规则语法包括：
  /// - @js: JavaScript表达式 (如 "@js:baseUrl + '/chapters'")
  /// - `<js>`...`</js>` JavaScript代码块
  /// - {{...}} 模板变量 (如 "{{baseUrl}}/chapters")
  /// - ## 规则分隔符
  ///
  /// 这些语法应该在规则执行阶段处理，不应该在元数据清洗阶段被验证或清除
  static bool _isRuleSyntax(String value) {
    final trimmed = value.trim();

    // 检查常见的书源规则语法标记
    return trimmed.startsWith('@js:') ||
        trimmed.contains('<js>') ||
        trimmed.contains('{{') ||
        trimmed.contains('##');
  }

  /// 判断是否为占位符
  static bool _isPlaceholder(String value) {
    final trimmed = value.trim();

    // 检查已知的占位符模式
    if (_placeholderPatterns.contains(trimmed)) {
      return true;
    }

    // 注意：不检查 @js 或 <js> 标记，因为这些是阅读3书源规则的合法语法
    // 用于动态计算 URL (如 tocUrl: "@js:baseUrl + '/chapters'")
    // 这些表达式应该在规则执行阶段处理，而不应该在元数据清洗阶段被清除

    return false;
  }

  /// 清洗章节标题
  ///
  /// 移除章节标题中常见的装饰符号和 emoji，保留纯净的标题文本
  /// 常见装饰符号包括：
  /// - 中文括号：〖〗【】『』《》〈〉「」
  /// - 装饰符号：※★☆◆◇●○◎△▲▽▼→←↑↓
  /// - emoji 表情
  /// - 章节编号前缀：1.、2.、01.、001. 等
  ///
  /// [title] 原始章节标题
  /// 返回清洗后的标题
  static String sanitizeChapterTitle(String title) {
    if (title.isEmpty) return title;

    String result = title;

    // 移除开头的章节编号前缀（如 "1."、"01."、"001." 等）
    // 匹配：数字 + 点号 + 可选空格
    result = result.replaceFirst(RegExp(r'^\d+\.\s*'), '');

    // 移除常见的装饰括号及其内容（如果括号包裹整个标题则保留内容）
    // 例如：〖第1章 面试〗 -> 第1章 面试
    //      【更新提醒】第1章 -> 第1章
    final bracketPatterns = [
      RegExp(r'^〖(.+?)〗$'), // 完整包裹，提取内容
      RegExp(r'^【(.+?)】$'),
      RegExp(r'^『(.+?)』$'),
      RegExp(r'^《(.+?)》$'),
      RegExp(r'^〈(.+?)〉$'),
      RegExp(r'^「(.+?)」$'),
    ];

    for (final pattern in bracketPatterns) {
      final match = pattern.firstMatch(result);
      if (match != null) {
        result = match.group(1) ?? result;
        break;
      }
    }

    // 移除标题中散落的装饰括号（不成对的）
    result = result.replaceAll(RegExp(r'[〖〗【】『』《》〈〉「」]'), '');

    // 移除装饰符号
    result = result.replaceAll(RegExp(r'[※★☆◆◇●○◎△▲▽▼→←↑↓■□▪▫◌◍◐◑◒◓]'), '');

    // 移除 emoji 表情（匹配大部分常见 emoji）
    // 匹配 Unicode emoji 范围
    result = result.replaceAll(
      RegExp(
        r'[\u{1F300}-\u{1F9FF}\u{2600}-\u{27BF}\u{1F1E0}-\u{1F1FF}\uFE0F]',
        unicode: true,
      ),
      '',
    );

    // 移除多余的空格
    result = result.replaceAll(RegExp(r'\s+'), ' ').trim();

    return result;
  }

  /// 判断是否为合法的HTTP/HTTPS URL
  static bool _isValidHttpUrl(String url) {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return false;
    }

    try {
      final uri = Uri.parse(url);
      // 检查 host 是否有效
      if (uri.host.isEmpty || uri.host == '[]' || uri.host == '{}') {
        return false;
      }
      // 检查路径段是否为占位符模式（如 /[] 或 /{}）
      // 这种情况发生在占位符被 _resolveUrl 解析为相对路径时
      // 注意：Uri.parse 会对路径进行 URL 编码，所以使用 pathSegments 检查解码后的值
      final segments = uri.pathSegments;
      if (segments.isNotEmpty) {
        final lastSegment = segments.last;
        if (lastSegment == '[]' ||
            lastSegment == '{}' ||
            lastSegment == 'null' ||
            lastSegment == 'undefined' ||
            lastSegment == '[object Object]' ||
            lastSegment == '[object]') {
          return false;
        }
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  static bool _isDataUrl(String url) {
    return url.trim().startsWith('data:');
  }

  static bool _isLikelyRelativeUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    if (_isPlaceholder(trimmed)) return false;
    if (trimmed.startsWith('error:')) return false;

    // 形如 "://xxx" 的脏数据：拒绝
    if (trimmed.contains('://') &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://') &&
        !trimmed.startsWith('//')) {
      return false;
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;

    // 存在非 http(s) scheme（如 javascript: / about:）视为不可用于目录
    if (uri.hasScheme) {
      return false;
    }

    // scheme-relative URL：//example.com/path
    if (uri.hasAuthority) {
      if (uri.host.isEmpty || _isPlaceholder(uri.host)) return false;
    }

    // 过滤路径末段的占位符（如 /[] /null）
    final segments = uri.pathSegments;
    if (segments.isNotEmpty) {
      final last = segments.last;
      if (_isPlaceholder(last)) return false;
    }

    return uri.hasAuthority || uri.path.isNotEmpty || uri.query.isNotEmpty;
  }

  static bool _isResolvableUrl(String url) {
    if (_isRuleSyntax(url)) return true;
    final (urlPart, _) = _splitUrlAndOptions(url);
    if (_isDataUrl(urlPart)) return true;
    if (_isValidHttpUrl(urlPart)) return true;
    return _isLikelyRelativeUrl(urlPart);
  }

  static (String, String?) _splitUrlAndOptions(String raw) {
    final text = raw.trim();
    final match = RegExp(r',\s*(\{.*\})\s*$', dotAll: true).firstMatch(text);
    if (match == null) return (text, null);

    final options = match.group(1)?.trim();
    if (options == null || options.isEmpty || !_hasBalancedBraces(options)) {
      return (text, null);
    }

    final urlPart = text.substring(0, match.start).trim();
    return (urlPart, options);
  }

  static bool _hasBalancedBraces(String input) {
    int depth = 0;
    for (int i = 0; i < input.length; i++) {
      final c = input[i];
      if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth < 0) return false;
      }
    }
    return depth == 0;
  }

  /// 验证 Book 对象的元数据是否有效
  ///
  /// 返回 true 如果元数据有效,否则返回 false
  static bool isBookMetadataValid(Book book) {
    // name 不能为空或占位符
    if (book.name.trim().isEmpty || _isPlaceholder(book.name)) {
      return false;
    }

    // 对齐 BookSourceEngine.getBookChapters：tocUrl 为空时回退到 bookUrl
    final effectiveTocUrl = book.tocUrl.trim().isNotEmpty
        ? book.tocUrl
        : book.bookUrl;
    if (effectiveTocUrl.trim().isEmpty) return false;
    if (!_isResolvableUrl(effectiveTocUrl)) return false;

    return true;
  }
}
