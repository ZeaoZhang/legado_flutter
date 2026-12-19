import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:gbk_codec/gbk_codec.dart' show gbk_bytes;
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/txt_toc_rule.dart';
import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';
import 'package:legado_ios/utils/chapter_text_formatter.dart';
import 'package:legado_ios/services/file/file_service.dart';

final RegExp _canonicalChapterTitlePattern = RegExp(
  r'^(?:序章|楔子|正文|终章|后记|尾声|番外|第\s{0,4}[\d〇零一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+\s{0,4}(?:章|节|卷|集|部|篇))',
);

class TxtParser {
  final FileService _fileService = FileService();

  // 缓存默认规则
  List<TxtTocRule>? _cachedDefaultRules;

  // 旧版字符偏移章节在一次搜索中只需解码一次整本文件。
  String? _legacyContentPath;
  String? _legacyContentEncoding;
  int? _legacyContentLength;
  DateTime? _legacyContentModified;
  String? _legacyContent;
  // 搜索未携带已知编码时，一次查询只检测一次。
  String? _searchEncodingPath;
  String? _searchEncodingValue;
  int? _searchEncodingLength;
  DateTime? _searchEncodingModified;
  // 每次清理开启新查询；旧的异步读取不能把结果写回新查询缓存。
  int _cacheGeneration = 0;

  /// Snapshot the query generation before the first await of a search read.
  int get searchCacheGeneration => _cacheGeneration;

  /// 释放本次搜索的整本正文与编码缓存。
  void clearLegacyContentCache() {
    _cacheGeneration++;
    _legacyContentPath = null;
    _legacyContentEncoding = null;
    _legacyContentLength = null;
    _legacyContentModified = null;
    _legacyContent = null;
    _searchEncodingPath = null;
    _searchEncodingValue = null;
    _searchEncodingLength = null;
    _searchEncodingModified = null;
  }

  Future<String> _readLegacyFullContent(
    File file,
    String encoding, {
    required bool cache,
    required int generation,
  }) async {
    final cacheGeneration = generation;
    final cachedContent = _legacyContent;
    if (cache &&
        cachedContent != null &&
        _legacyContentPath == file.path &&
        _legacyContentEncoding == encoding) {
      final stat = await file.stat();
      if (cacheGeneration == _cacheGeneration &&
          _legacyContentLength == stat.size &&
          _legacyContentModified == stat.modified) {
        return cachedContent;
      }
    }
    final content = await _fileService.readFileAsString(
      file,
      encoding: encoding,
    );
    if (cache && cacheGeneration == _cacheGeneration) {
      final stat = await file.stat();
      if (cacheGeneration == _cacheGeneration) {
        _legacyContentPath = file.path;
        _legacyContentEncoding = encoding;
        _legacyContentLength = stat.size;
        _legacyContentModified = stat.modified;
        _legacyContent = content;
      }
    }
    return content;
  }

  Future<String> _detectEncodingForSearch(
    File file, {
    required bool cache,
    required int generation,
  }) async {
    if (!cache) return _fileService.detectFileEncoding(file);
    final cacheGeneration = generation;
    final cachedEncoding = _searchEncodingValue;
    if (cachedEncoding != null && _searchEncodingPath == file.path) {
      final stat = await file.stat();
      if (cacheGeneration == _cacheGeneration &&
          _searchEncodingLength == stat.size &&
          _searchEncodingModified == stat.modified) {
        return cachedEncoding;
      }
    }
    final detected = await _fileService.detectFileEncoding(file);
    if (cacheGeneration == _cacheGeneration) {
      final stat = await file.stat();
      if (cacheGeneration == _cacheGeneration) {
        _searchEncodingPath = file.path;
        _searchEncodingValue = detected;
        _searchEncodingLength = stat.size;
        _searchEncodingModified = stat.modified;
      }
    }
    return detected;
  }

  Future<List<int>> _readByteRange(File file, int start, int end) =>
      file.openRead(start, end).fold<List<int>>(
        <int>[],
        (result, chunk) => result..addAll(chunk),
      );

  /// 获取默认的TXT目录规则
  Future<List<TxtTocRule>> _getDefaultTocRules() async {
    if (_cachedDefaultRules != null) {
      return _cachedDefaultRules!;
    }

    try {
      final jsonString = await rootBundle.loadString(
        'assets/defaultData/txtTocRule.json',
      );
      final List<dynamic> jsonList = json.decode(jsonString);
      _cachedDefaultRules = jsonList
          .map((json) => TxtTocRule.fromJson(json as Map<String, dynamic>))
          .where((rule) => rule.enable) // 只使用启用的规则
          .toList();

      AppLogger.instance.debug(
        '[TxtParser] 加载了 ${_cachedDefaultRules!.length} 条启用的目录规则',
      );
      return _cachedDefaultRules!;
    } catch (e) {
      AppLogger.instance.debug('[TxtParser] 加载默认规则失败: $e，使用内置规则');
      // 如果加载失败，返回内置的基础规则
      return _getBuiltInRules();
    }
  }

  /// 内置的基础规则（作为后备）
  List<TxtTocRule> _getBuiltInRules() {
    return [
      const TxtTocRule(
        id: -1,
        enable: true,
        name: '目录',
        rule:
            r'^[ 　\t]{0,4}(?:序章|楔子|正文(?!完|结)|终章|后记|尾声|番外|第\s{0,4}[\d〇零一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+?\s{0,4}(?:章|节(?!课)|卷|集(?![合和])|部(?![分赛游])|篇(?!张))).{0,30}$',
        serialNumber: 1,
      ),
      const TxtTocRule(
        id: -2,
        enable: true,
        name: 'Chapter X',
        rule: r'^[ 　\t]{0,4}[Cc]hapter\s*\d{1,4}.{0,30}$',
        serialNumber: 2,
      ),
      const TxtTocRule(
        id: -3,
        enable: true,
        name: '数字 分隔符 标题',
        rule: r'^[ 　\t]{0,4}\d{1,5}[:：,.， 、_—\-].{1,30}$',
        serialNumber: 3,
      ),
    ];
  }

  // Automatic rules may match after a single space anywhere in the text.
  // Share the line boundary check for scoring and splitting, not custom rules.
  bool _atLineStart(String content, int offset) {
    for (var i = offset - 1; i >= 0; i--) {
      final char = content[i];
      if (char == '\n' || char == '\r') break;
      if (char.trim().isNotEmpty) return false;
    }
    return true;
  }

  /// 章节编号标题权重最高，避免正文中的“简介：…”等字段抢占目录规则。
  (int, int) _scoreRule(RegExp pattern, String content) {
    var score = 0;
    var first = content.length;
    for (final match in pattern.allMatches(content)) {
      final title = match.group(0)?.trim() ?? '';
      if (title.isEmpty) continue;

      if (!_atLineStart(content, match.start)) continue;
      if (first == content.length) first = match.start;
      final indented =
          match.start > 0 &&
          content[match.start - 1] != '\n' &&
          content[match.start - 1] != '\r';
      score += _canonicalChapterTitlePattern.hasMatch(title)
          ? 4
          : (indented ? 1 : 2);
    }
    return (score, first);
  }

  /// 获取最佳的目录规则
  ///
  /// 遍历所有规则，找出匹配章节数最多的规则
  Future<RegExp?> _getBestTocRule(String content) async {
    var bestFirstMatchStart = content.length;
    final rules = await _getDefaultTocRules();
    final canonicalPattern = RegExp(
      r'^[ 　\t]{0,4}(?:序章|楔子|正文(?!完|结)|终章|后记|尾声|番外|第\s{0,4}[\d〇零一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+?\s{0,4}(?:章|节(?!课)|卷|集(?![合和])|部(?![分赛游])|篇(?!张))).{0,100}$',
      multiLine: true,
    );
    if (canonicalPattern.allMatches(content).length >= 2) {
      return canonicalPattern;
    }

    int maxScore = 3; // 至少两个无缩进标题或等价可信度才算有效
    RegExp? bestPattern;
    String? bestRuleName;

    for (final rule in rules) {
      try {
        final pattern = RegExp(rule.rule, multiLine: true);
        final (score, firstMatchStart) = _scoreRule(pattern, content);
        AppLogger.instance.debug('[TxtParser] 规则 "${rule.name}": 得分 $score');

        if (score > maxScore ||
            (score == maxScore && firstMatchStart < bestFirstMatchStart)) {
          maxScore = score;
          bestFirstMatchStart = firstMatchStart;
          bestPattern = pattern;
          bestRuleName = rule.name;
        }
      } catch (e) {
        AppLogger.instance.debug('[TxtParser] 规则 "${rule.name}" 正则表达式错误: $e');
        continue;
      }
    }

    if (bestPattern != null) {
      AppLogger.instance.debug(
        '[TxtParser] ✓ 选择规则 "$bestRuleName"，得分 $maxScore',
      );
    } else {
      AppLogger.instance.debug('[TxtParser] ⚠️  没有找到合适的规则');
    }

    return bestPattern;
  }

  /// 解析TXT文件为书籍对象
  Future<Book> parseBook(File file) async {
    try {
      final encoding = await _fileService.detectFileEncoding(file);
      final content = await _fileService.readFileAsString(
        file,
        encoding: encoding,
      );

      final fileName = file.path.split('/').last;
      final bookName = fileName.replaceAll(RegExp(r'\.(txt|TXT)$'), '');

      // 尝试从文件名或内容中提取作者信息
      final author = _extractAuthor(bookName, content);

      return Book(
        bookUrl: file.path,
        name: bookName,
        author: author,
        originName: fileName,
        origin: BookType.localTag,
        type: BookType.text,
        charset: encoding,
      );
    } catch (e) {
      AppLogger.instance.debug('解析TXT文件失败: $e');
      rethrow;
    }
  }

  /// 解析TXT文件的章节
  Future<List<BookChapter>> parseChapters(File file, {String? tocRule}) async {
    try {
      final encoding = await _fileService.detectFileEncoding(file);
      final content = await _fileService.readFileAsString(
        file,
        encoding: encoding,
      );
      final contentStart = await _decodedContentStartOffset(file, encoding);
      final fileLength = await file.length();

      return await _splitIntoChapters(
        file.path,
        content,
        encoding: encoding,
        contentStart: contentStart,
        fileLength: fileLength,
        tocRule: tocRule,
      );
    } catch (e) {
      AppLogger.instance.debug('解析TXT章节失败: $e');
      rethrow;
    }
  }

  /// 从文件名或内容中提取作者信息
  String _extractAuthor(String fileName, String content) {
    // 常见的作者提取模式
    final patterns = [
      RegExp(r'作者[：:]\s*([^\s\n]+)'),
      RegExp(r'作\s*者[：:]\s*([^\s\n]+)'),
      RegExp(r'著[：:]\s*([^\s\n]+)'),
      RegExp(r'by\s+([^\s\n]+)', caseSensitive: false),
    ];

    // 在前1000个字符中查找作者信息
    final searchContent = content.length > 1000
        ? content.substring(0, 1000)
        : content;

    for (final pattern in patterns) {
      final match = pattern.firstMatch(searchContent);
      if (match != null && match.group(1) != null) {
        return match.group(1)!.trim();
      }
    }

    // 如果文件名包含作者信息，尝试提取
    final fileNamePatterns = [
      RegExp(r'(.+)\s*[-_]\s*(.+)'), // 书名-作者 或 书名_作者
      RegExp(r'(.+)\s*\((.+)\)'), // 书名(作者)
      RegExp(r'(.+)\s*【(.+)】'), // 书名【作者】
    ];

    for (final pattern in fileNamePatterns) {
      final match = pattern.firstMatch(fileName);
      if (match != null && match.group(2) != null) {
        final possibleAuthor = match.group(2)!.trim();
        // 简单验证作者名（不应该包含常见的文件标识）
        if (!possibleAuthor.contains(RegExp(r'\d{4}')) && // 不包含年份
            !possibleAuthor.contains('完结') &&
            !possibleAuthor.contains('全本') &&
            possibleAuthor.length < 20) {
          return possibleAuthor;
        }
      }
    }

    return '未知作者';
  }

  /// 将内容分割成章节
  Future<List<BookChapter>> _splitIntoChapters(
    String bookUrl,
    String content, {
    required String encoding,
    required int contentStart,
    required int fileLength,
    String? tocRule,
  }) async {
    final chapters = <BookChapter>[];
    RegExp? chapterPattern;

    // 1. 如果提供了自定义规则，使用自定义规则
    if (tocRule != null && tocRule.isNotEmpty) {
      try {
        chapterPattern = RegExp(tocRule, multiLine: true);
        AppLogger.instance.debug('[TxtParser] 使用自定义规则');
      } catch (e) {
        AppLogger.instance.debug('[TxtParser] 自定义规则无效: $e，将自动选择最佳规则');
        chapterPattern = null;
      }
    }

    // 2. 如果没有自定义规则或自定义规则无效，自动选择最佳规则
    final automatic = chapterPattern == null;
    if (chapterPattern == null) {
      // 只分析前512KB的内容来选择规则（性能优化）
      final sampleSize = 512 * 1024;
      final sampleContent = content.length > sampleSize
          ? content.substring(0, sampleSize)
          : content;

      chapterPattern = await _getBestTocRule(sampleContent);
    }

    // 3. 如果没有找到合适的规则，使用无规则拆分
    if (chapterPattern == null) {
      AppLogger.instance.debug('[TxtParser] 没有找到合适的规则，创建默认章节');
      chapters.add(
        BookChapter(
          bookUrl: bookUrl,
          url: '$bookUrl#0',
          title: '正文',
          index: 0,
          chapterSize: fileLength - contentStart,
          start: contentStart,
          end: fileLength,
        ),
      );
      return chapters;
    }

    // 4. 使用选定的规则匹配章节
    List<ChapterMatch> chapterMatches = [];
    final matches = chapterPattern.allMatches(content);

    for (final match in matches) {
      if (automatic && !_atLineStart(content, match.start)) continue;
      final title = match.group(0)?.trim() ?? '';
      if (title.isNotEmpty && title.length <= 100) {
        // 章节标题不应该太长
        chapterMatches.add(
          ChapterMatch(title: title, start: match.start, end: match.end),
        );
      }
    }

    // 去重并排序
    chapterMatches = chapterMatches.toSet().toList();
    chapterMatches.sort((a, b) => a.start.compareTo(b.start));

    // 如果没有找到章节，创建一个默认章节
    if (chapterMatches.isEmpty) {
      AppLogger.instance.debug('[TxtParser] 规则匹配但未找到章节，创建默认章节');
      chapters.add(
        BookChapter(
          bookUrl: bookUrl,
          url: '$bookUrl#0',
          title: '正文',
          index: 0,
          chapterSize: fileLength - contentStart,
          start: contentStart,
          end: fileLength,
        ),
      );
      return chapters;
    }

    final matchByteStarts = <int>[];
    var previousCharOffset = 0;
    var previousByteOffset = contentStart;
    for (final match in chapterMatches) {
      previousByteOffset += _encodedByteLength(
        content.substring(previousCharOffset, match.start),
        encoding,
      );
      previousCharOffset = match.start;
      matchByteStarts.add(previousByteOffset);
    }

    final preface = content.substring(0, chapterMatches.first.start);
    if (preface.trim().isNotEmpty) {
      chapters.add(
        BookChapter(
          bookUrl: bookUrl,
          url: '$bookUrl#0',
          title: '前言',
          index: 0,
          chapterSize: matchByteStarts.first - contentStart,
          start: contentStart,
          end: matchByteStarts.first,
        ),
      );
    }

    // 创建章节对象
    for (int i = 0; i < chapterMatches.length; i++) {
      final match = chapterMatches[i];
      final nextMatch = i + 1 < chapterMatches.length
          ? chapterMatches[i + 1]
          : null;

      final chapterStart = matchByteStarts[i];
      final chapterEnd = i + 1 < matchByteStarts.length
          ? matchByteStarts[i + 1]
          : fileLength;
      final chapterSize = chapterEnd - chapterStart;
      final body = content.substring(
        match.end,
        nextMatch?.start ?? content.length,
      );

      // 清洗章节标题中的装饰符号和特殊字符
      final sanitizedTitle = BookMetadataSanitizer.sanitizeChapterTitle(
        match.title,
      );
      final chapterIndex = chapters.length;
      chapters.add(
        BookChapter(
          bookUrl: bookUrl,
          url: '$bookUrl#$chapterIndex',
          title: sanitizedTitle.isNotEmpty ? sanitizedTitle : match.title,
          index: chapterIndex,
          chapterSize: chapterSize,
          start: chapterStart,
          end: chapterEnd,
          isVolume: body.trim().isEmpty,
        ),
      );
    }

    AppLogger.instance.debug('[TxtParser] 解析完成，共找到 ${chapters.length} 个章节');
    if (chapters.length <= 10 && chapters.isNotEmpty) {
      AppLogger.instance.debug('[TxtParser] 章节列表:');
      for (final chapter in chapters) {
        AppLogger.instance.debug('  [${chapter.index}] ${chapter.title}');
      }
    }

    return chapters;
  }

  /// 获取指定章节的内容
  ///
  /// [file] TXT文件
  /// [chapter] 要获取的章节
  /// [charset] 可选的字符编码，如果提供则直接使用，否则重新检测
  /// [useDisplayFallback] 为 false 时，无法提取的正文返回空字符串。
  Future<String> getChapterContent(
    File file,
    BookChapter chapter, {
    String? charset,
    bool useDisplayFallback = true,
    bool cacheLegacyFullContent = false,
    int? cacheGeneration,
  }) async {
    // Capture the query generation before the first await so cancellation
    // during encoding detection, range reads or legacy fallback cannot make
    // this task adopt a newer generation and repopulate a cleared cache.
    final generation = cacheGeneration ?? _cacheGeneration;
    try {
      // 使用提供的编码；未知编码在一次搜索内只检测一次。
      final encoding =
          charset ??
          await _detectEncodingForSearch(
            file,
            cache: cacheLegacyFullContent,
            generation: generation,
          );
      AppLogger.instance.debug(
        '读取章节内容使用编码: $encoding (${charset != null ? "已保存" : "重新检测"})',
      );

      // 如果只有一个章节，返回全部内容
      if (chapter.index == 0 && chapter.title == '正文') {
        return _fileService.readFileAsString(file, encoding: encoding);
      }

      final start = chapter.start;
      final end = chapter.end;
      if (start != null &&
          end != null &&
          start >= 0 &&
          end >= start &&
          end <= await file.length()) {
        try {
          // 字节范围是主路径，只读取本章所需字节。
          final bytes = await _readByteRange(file, start, end);
          final rangedContent = _decodeBytes(bytes, encoding);
          if (chapter.title != '前言' &&
              !_rangeStartsWithChapterTitle(rangedContent, chapter)) {
            // 兼容旧版本保存的字符偏移；只有校验失败才读取整本文件。
            final content = await _readLegacyFullContent(
              file,
              encoding,
              cache: cacheLegacyFullContent,
              generation: generation,
            );
            if (end <= content.length) {
              return _extractLegacyChapterContentByRange(
                content,
                chapter,
                useDisplayFallback,
              );
            }
          }
          return _normalizeRangedChapterContent(
            rangedContent,
            chapter,
            useDisplayFallback,
          );
        } on FormatException {
          // 兼容旧版本保存的字符偏移；旧偏移可能落在多字节字符中间。
          final content = await _readLegacyFullContent(
            file,
            encoding,
            cache: cacheLegacyFullContent,
            generation: generation,
          );
          if (end <= content.length) {
            return _extractLegacyChapterContentByRange(
              content,
              chapter,
              useDisplayFallback,
            );
          }
          rethrow;
        }
      }

      // 兼容未保存位置的旧章节记录。
      final chapters = await parseChapters(file);
      final targetChapter = chapters.firstWhere(
        (c) => c.index == chapter.index,
        orElse: () => chapters.first,
      );

      final targetStart = targetChapter.start;
      final targetEnd = targetChapter.end;
      if (targetStart == null || targetEnd == null) {
        return useDisplayFallback ? '章节内容未找到' : '';
      }
      final bytes = await _readByteRange(file, targetStart, targetEnd);
      return _normalizeRangedChapterContent(
        _decodeBytes(bytes, encoding),
        targetChapter,
        useDisplayFallback,
      );
    } catch (e) {
      AppLogger.instance.debug('获取章节内容失败: $e');
      rethrow;
    }
  }

  String _extractLegacyChapterContentByRange(
    String fullContent,
    BookChapter chapter,
    bool useDisplayFallback,
  ) {
    final start = chapter.start;
    final end = chapter.end;
    if (start == null ||
        end == null ||
        start < 0 ||
        end < start ||
        end > fullContent.length) {
      return useDisplayFallback ? '章节内容未找到' : '';
    }

    final content = ChapterTextFormatter.normalize(
      fullContent.substring(start, end),
    );
    return content.isEmpty && useDisplayFallback ? '章节内容为空' : content;
  }

  String _normalizeRangedChapterContent(
    String rangedContent,
    BookChapter chapter,
    bool useDisplayFallback,
  ) {
    var content = rangedContent;
    if (chapter.title == '前言') {
      content = ChapterTextFormatter.normalize(content);
      return content.isEmpty && useDisplayFallback ? '章节内容为空' : content;
    }

    final firstLineEnd = content.indexOf('\n');
    final rawFirstLine = firstLineEnd >= 0
        ? content.substring(0, firstLineEnd)
        : content;
    final normalizedFirstLine = BookMetadataSanitizer.sanitizeChapterTitle(
      rawFirstLine.trim(),
    );

    if (normalizedFirstLine == chapter.title) {
      content = firstLineEnd >= 0 ? content.substring(firstLineEnd + 1) : '';
    } else {
      final titlePosition = rawFirstLine.indexOf(chapter.title);
      if (titlePosition >= 0) {
        content = content.substring(titlePosition + chapter.title.length);
      }
    }

    content = ChapterTextFormatter.normalize(content);
    return content.isEmpty && useDisplayFallback ? '章节内容为空' : content;
  }

  bool _rangeStartsWithChapterTitle(String rangedContent, BookChapter chapter) {
    final firstLineEnd = rangedContent.indexOf('\n');
    final rawFirstLine = firstLineEnd >= 0
        ? rangedContent.substring(0, firstLineEnd)
        : rangedContent;
    final normalizedFirstLine = BookMetadataSanitizer.sanitizeChapterTitle(
      rawFirstLine.trim(),
    );
    return normalizedFirstLine == chapter.title ||
        rawFirstLine.contains(chapter.title);
  }

  Future<int> _decodedContentStartOffset(File file, String encoding) async {
    final normalizedEncoding = encoding.toLowerCase();
    if (normalizedEncoding != 'utf-8' && normalizedEncoding != 'utf8') {
      return 0;
    }

    final prefix = await file
        .openRead(0, 3)
        .fold<List<int>>(<int>[], (result, chunk) => result..addAll(chunk));
    return prefix.length == 3 &&
            prefix[0] == 0xEF &&
            prefix[1] == 0xBB &&
            prefix[2] == 0xBF
        ? 3
        : 0;
  }

  int _encodedByteLength(String content, String encoding) {
    switch (encoding.toLowerCase()) {
      case 'utf-8':
      case 'utf8':
        return utf8.encode(content).length;
      case 'utf-16le':
      case 'utf-16be':
        return content.codeUnits.length * 2;
      case 'gbk':
      case 'gb2312':
      case 'gb18030':
        return gbk_bytes.encode(content).length;
      default:
        return utf8.encode(content).length;
    }
  }

  String _decodeBytes(List<int> bytes, String encoding) {
    switch (encoding.toLowerCase()) {
      case 'utf-8':
      case 'utf8':
        return utf8.decode(bytes, allowMalformed: false);
      case 'utf-16le':
        return _decodeUtf16(bytes, Endian.little);
      case 'utf-16be':
        return _decodeUtf16(bytes, Endian.big);
      case 'gbk':
      case 'gb2312':
      case 'gb18030':
        return gbk_bytes.decode(bytes);
      default:
        return utf8.decode(bytes, allowMalformed: false);
    }
  }

  String _decodeUtf16(List<int> bytes, Endian endian) {
    if (bytes.length.isOdd) {
      throw const FormatException('UTF-16 byte range must have an even length');
    }

    final codeUnits = <int>[];
    for (var index = 0; index < bytes.length; index += 2) {
      final first = bytes[index];
      final second = bytes[index + 1];
      codeUnits.add(
        endian == Endian.little ? first | (second << 8) : (first << 8) | second,
      );
    }
    return String.fromCharCodes(codeUnits);
  }

  /// 验证TXT文件格式
  bool validateTxtFile(File file) {
    final extension = _fileService.getFileExtension(file.path);
    return extension == '.txt';
  }

  /// 获取TXT文件统计信息
  Future<TxtFileStats> getFileStats(File file) async {
    try {
      final encoding = await _fileService.detectFileEncoding(file);
      final content = await _fileService.readFileAsString(
        file,
        encoding: encoding,
      );
      final chapters = await parseChapters(file);

      return TxtFileStats(
        fileSize: await file.length(),
        encoding: encoding,
        totalLength: content.length,
        totalChapters: chapters.length,
        wordCount: _countWords(content),
        lineCount: content.split('\n').length,
      );
    } catch (e) {
      AppLogger.instance.debug('获取文件统计信息失败: $e');
      rethrow;
    }
  }

  /// 统计字数
  int _countWords(String content) {
    // 移除空白字符后计算字符数
    return content.replaceAll(RegExp(r'\s'), '').length;
  }
}

/// 章节匹配信息
class ChapterMatch {
  final String title;
  final int start;
  final int end;

  ChapterMatch({required this.title, required this.start, required this.end});

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChapterMatch && other.start == start;
  }

  @override
  int get hashCode => start.hashCode;
}

/// TXT文件统计信息
class TxtFileStats {
  final int fileSize;
  final String encoding;
  final int totalLength;
  final int totalChapters;
  final int wordCount;
  final int lineCount;

  TxtFileStats({
    required this.fileSize,
    required this.encoding,
    required this.totalLength,
    required this.totalChapters,
    required this.wordCount,
    required this.lineCount,
  });

  @override
  String toString() {
    return 'TxtFileStats(文件大小: $fileSize字节, 编码: $encoding, '
        '总长度: $totalLength, 章节数: $totalChapters, 字数: $wordCount, 行数: $lineCount)';
  }
}
