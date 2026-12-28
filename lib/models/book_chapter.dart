import 'package:json_annotation/json_annotation.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:legado_ios/utils/chinese_converter.dart';

part 'book_chapter.g.dart';

@JsonSerializable()
class BookChapter {
  // 书籍URL
  @JsonKey(name: 'book_url')
  final String bookUrl;

  // 章节URL
  final String url;

  // 章节名称
  final String title;

  // 章节索引
  final int index;

  // 章节内容长度
  @JsonKey(name: 'chapter_size')
  final int chapterSize;

  // 是否已缓存
  @JsonKey(name: 'is_cached')
  final bool isCached;

  // 是否VIP章节
  @JsonKey(name: 'is_vip')
  final bool isVip;

  // 是否付费章节
  @JsonKey(name: 'is_pay')
  final bool isPay;

  // 章节标签
  final String? tag;

  // 章节时间
  final int? time;

  // Android版本对齐的新字段
  // 是否为卷/分册标题
  @JsonKey(name: 'is_volume')
  final bool isVolume;

  /// The rule engine assigns a synthetic title + index URL to unlinked
  /// volume headings. A volume with a description or a real URL is readable.
  bool get isSectionHeader =>
      isVolume &&
      (tag == null || tag!.trim().isEmpty) &&
      title.isNotEmpty &&
      url.startsWith(title) &&
      int.tryParse(url.substring(title.length)) != null;

  // 基础URL
  @JsonKey(name: 'base_url')
  final String baseUrl;

  // 音频书真实URL
  @JsonKey(name: 'resource_url')
  final String? resourceUrl;

  // 章节字数
  @JsonKey(name: 'word_count')
  final String? wordCount;

  // 章节开始位置
  final int? start;

  // 章节结束位置
  final int? end;

  // EPUB开始片段ID
  @JsonKey(name: 'start_fragment_id')
  final String? startFragmentId;

  // EPUB结束片段ID
  @JsonKey(name: 'end_fragment_id')
  final String? endFragmentId;

  // 章节变量
  final String? variable;

  // 更新时间（用于同步和排序）
  @JsonKey(name: 'update_time')
  final int? updateTime;

  final String? bookName;
  final String? bookAuthor;

  BookChapter({
    required this.bookUrl,
    required this.url,
    required this.title,
    required this.index,
    this.chapterSize = 0,
    this.isCached = false,
    this.isVip = false,
    this.isPay = false,
    this.tag,
    this.time,
    // Android版本对齐字段
    this.isVolume = false,
    this.baseUrl = '',
    this.resourceUrl,
    this.wordCount,
    this.start,
    this.end,
    this.startFragmentId,
    this.endFragmentId,
    this.variable,
    this.updateTime,
    this.bookName,
    this.bookAuthor,
  });

  factory BookChapter.fromJson(Map<String, dynamic> json) =>
      _$BookChapterFromJson(json);

  Map<String, dynamic> toJson() => _$BookChapterToJson(this);

  BookChapter copyWith({
    String? bookUrl,
    String? url,
    String? title,
    int? index,
    int? chapterSize,
    bool? isCached,
    bool? isVip,
    bool? isPay,
    String? tag,
    int? time,
    // Android版本对齐字段
    bool? isVolume,
    String? baseUrl,
    String? resourceUrl,
    String? wordCount,
    int? start,
    int? end,
    String? startFragmentId,
    String? endFragmentId,
    String? variable,
    int? updateTime,
    String? bookName,
    String? bookAuthor,
  }) {
    return BookChapter(
      bookUrl: bookUrl ?? this.bookUrl,
      url: url ?? this.url,
      title: title ?? this.title,
      index: index ?? this.index,
      chapterSize: chapterSize ?? this.chapterSize,
      isCached: isCached ?? this.isCached,
      isVip: isVip ?? this.isVip,
      isPay: isPay ?? this.isPay,
      tag: tag ?? this.tag,
      time: time ?? this.time,
      // Android版本对齐字段
      isVolume: isVolume ?? this.isVolume,
      baseUrl: baseUrl ?? this.baseUrl,
      resourceUrl: resourceUrl ?? this.resourceUrl,
      wordCount: wordCount ?? this.wordCount,
      start: start ?? this.start,
      end: end ?? this.end,
      startFragmentId: startFragmentId ?? this.startFragmentId,
      endFragmentId: endFragmentId ?? this.endFragmentId,
      variable: variable ?? this.variable,
      updateTime: updateTime ?? this.updateTime,
      bookName: bookName ?? this.bookName,
      bookAuthor: bookAuthor ?? this.bookAuthor,
    );
  }

  @override
  String toString() {
    return 'BookChapter(title: $title, index: $index, url: $url)';
  }

  // 便利方法和计算属性
  // 标题MD5
  String get titleMD5 {
    var bytes = utf8.encode(title);
    var digest = md5.convert(bytes);
    return digest.toString();
  }

  // 变量映射
  Map<String, String> get variableMap {
    if (variable == null || variable!.isEmpty) {
      return <String, String>{};
    }
    try {
      final Map<String, dynamic> decoded = jsonDecode(variable!);
      return decoded.map((key, value) => MapEntry(key, value.toString()));
    } catch (e) {
      // 如果JSON解析失败，返回空映射
      return <String, String>{};
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookChapter &&
        other.bookUrl == bookUrl &&
        other.index == index;
  }

  @override
  int get hashCode => bookUrl.hashCode ^ index.hashCode;

  // Some sites render the number separately (e.g. CSS counters). Preserve
  // the rest of the name and use the canonical index, never the filtered row.
  static final _blankNumber = RegExp(r'^第[\s\u200B-\u200D\uFEFF]*章');

  static bool isMissingTitle(String value) {
    final text = value.trim();
    return text.isEmpty ||
        text == 'null' ||
        text == 'undefined' ||
        text == '[]' ||
        text == '{}' ||
        text == '[object Object]';
  }

  static bool needsTitleFallback(String value) =>
      isMissingTitle(value) || _blankNumber.hasMatch(value.trimLeft());

  static String titleWithFallback(String value, int index) {
    final text = value.trim();
    if (isMissingTitle(text)) return '第${index + 1}章';
    if (!text.startsWith('第')) return text;
    final match = _blankNumber.firstMatch(text);
    return match == null ? text : '第${index + 1}章${text.substring(match.end)}';
  }

  /// 获取显示用的章节标题(清理后的标题)
  ///
  /// 参考 Kotlin 版本 BookChapter.getDisplayTitle() 和 BookHelp.getPureChapterName() 逻辑
  /// 清理步骤:
  /// 1. 替换换行符
  /// 2. 去除前后的包裹符号 (如 [[...]], {...}, (...) 等)
  /// 3. 简繁转换 (根据 chineseConverterType 配置)
  /// 4. 替换规则应用 (由调用方处理)
  ///
  /// [chineseConverterType] 简繁转换类型:
  /// - 0: 不转换 (默认)
  /// - 1: 转为简体
  /// - 2: 转为繁体
  String getDisplayTitle({int chineseConverterType = 0}) {
    var displayTitle = titleWithFallback(title, index);

    // 1. 清理换行符
    displayTitle = displayTitle.replaceAll(RegExp(r'[\r\n]+'), '');

    // 2. 去除前后的包裹符号
    // 策略:
    // - 先清理开头的标签 [xxx] 或 {xxx} 或 (xxx)
    // - 然后清理所有开头/末尾的成对括号
    // - 最后去除首尾空白

    // 清理开头的标签模式: [付费], {VIP}, (新) 等
    // 匹配: 开头的括号 + 非括号内容(不包含空格或短文本) + 闭合括号
    displayTitle = displayTitle.replaceFirst(
      RegExp(r'^[\[\{(【《〔〖][^\[\]\{\}()【】《》〔〕〖〗\s]{1,4}[\]\})】》〕〗]\s*(?=\S)'),
      '',
    );

    // 迭代清理成对的包裹符号
    int maxIterations = 10;
    int iteration = 0;
    String previous;

    do {
      previous = displayTitle;

      // 清理开头的连续包裹符号 (如 [[)
      displayTitle = displayTitle.replaceFirst(RegExp(r'^[\[\{(【《〔〖]+'), '');

      // 清理末尾的连续包裹符号 (如 ]])
      displayTitle = displayTitle.replaceFirst(RegExp(r'[\]\})】》〕〗]+$'), '');

      // 去除首尾空白
      displayTitle = displayTitle.trim();

      iteration++;
    } while (displayTitle != previous && iteration < maxIterations);

    // 3. 简繁转换
    switch (chineseConverterType) {
      case 1:
        displayTitle = ChineseConverter.t2s(displayTitle); // 繁转简
        break;
      case 2:
        displayTitle = ChineseConverter.s2t(displayTitle); // 简转繁
        break;
      default:
        break; // 不转换
    }

    return titleWithFallback(displayTitle, index);
  }
}
