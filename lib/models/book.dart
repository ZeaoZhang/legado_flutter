import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/book_type.dart';
import 'dart:convert';

part 'book.g.dart';

@JsonSerializable()
class Book {
  // 详情页URL(本地书源存储完整文件路径)
  @JsonKey(name: 'book_url')
  final String bookUrl;

  // 目录页URL
  @JsonKey(name: 'toc_url')
  final String tocUrl;

  // 书源URL
  final String origin;

  // 书源名称或本地书籍文件名
  @JsonKey(name: 'origin_name')
  final String originName;

  // 书籍名称
  final String name;

  // 作者名称
  final String author;

  // 分类信息
  final String? kind;

  // 用户自定义分类
  @JsonKey(name: 'custom_tag')
  final String? customTag;

  // 封面URL
  @JsonKey(name: 'cover_url')
  final String? coverUrl;

  // 用户自定义封面URL
  @JsonKey(name: 'custom_cover_url')
  final String? customCoverUrl;

  // 简介内容
  final String? intro;

  // 用户自定义简介
  @JsonKey(name: 'custom_intro')
  final String? customIntro;

  // 字符集名称(仅适用于本地书籍)
  final String? charset;

  // 书籍类型
  final int type;

  // 自定义分组索引号
  final int group;

  // 最新章节标题
  @JsonKey(name: 'latest_chapter_title')
  final String? latestChapterTitle;

  // 最新章节时间
  @JsonKey(name: 'latest_chapter_time')
  final int latestChapterTime;

  // 最近一次更新书籍信息的时间
  @JsonKey(name: 'last_check_time')
  final int lastCheckTime;

  // 最近一次发现新章节的数量
  @JsonKey(name: 'last_check_count')
  final int lastCheckCount;

  // 书籍目录总数
  @JsonKey(name: 'total_chapter_num')
  final int totalChapterNum;

  // 当前章节名称
  @JsonKey(name: 'dur_chapter_title')
  final String? durChapterTitle;

  // 当前章节索引
  @JsonKey(name: 'dur_chapter_index')
  final int durChapterIndex;

  // 当前阅读进度
  @JsonKey(name: 'dur_chapter_pos')
  final int durChapterPos;

  // 最近一次阅读时间
  @JsonKey(name: 'dur_chapter_time')
  final int durChapterTime;

  // Android版本对齐的新字段
  // 书籍字数
  @JsonKey(name: 'word_count')
  final String? wordCount;

  // 是否可以更新
  @JsonKey(name: 'can_update')
  final bool canUpdate;

  // 手动排序
  final int order;

  // 书源内排序
  @JsonKey(name: 'origin_order')
  final int originOrder;

  // 自定义书籍变量信息
  final String? variable;

  // 阅读配置
  @JsonKey(name: 'read_config')
  final ReadConfig? readConfig;

  // 同步时间
  @JsonKey(name: 'sync_time')
  final int syncTime;

  // Custom TOC rule for TXT files
  @JsonKey(name: 'toc_rule')
  final String? tocRule;

  /// Transient download links from ruleBookInfo.downloadUrls.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final List<String>? downloadUrls;

  Book({
    required this.bookUrl,
    this.tocUrl = '',
    this.origin = 'local',
    this.originName = '',
    this.name = '',
    this.author = '',
    this.kind,
    this.customTag,
    this.coverUrl,
    this.customCoverUrl,
    this.intro,
    this.customIntro,
    this.charset,
    this.type = 0,
    this.group = 0,
    this.latestChapterTitle,
    this.latestChapterTime = 0,
    this.lastCheckTime = 0,
    this.lastCheckCount = 0,
    this.totalChapterNum = 0,
    this.durChapterTitle,
    this.durChapterIndex = 0,
    this.durChapterPos = 0,
    this.durChapterTime = 0,
    // Android版本对齐字段
    this.wordCount,
    this.canUpdate = true,
    this.order = 0,
    this.originOrder = 0,
    this.variable,
    this.readConfig,
    this.syncTime = 0,
    this.tocRule,
    this.downloadUrls,
  });

  factory Book.fromJson(Map<String, dynamic> json) => _$BookFromJson(json);

  Map<String, dynamic> toJson() => _$BookToJson(this);

  Book copyWith({
    String? bookUrl,
    String? tocUrl,
    String? origin,
    String? originName,
    String? name,
    String? author,
    String? kind,
    String? customTag,
    String? coverUrl,
    String? customCoverUrl,
    String? intro,
    String? customIntro,
    String? charset,
    int? type,
    int? group,
    String? latestChapterTitle,
    int? latestChapterTime,
    int? lastCheckTime,
    int? lastCheckCount,
    int? totalChapterNum,
    String? durChapterTitle,
    int? durChapterIndex,
    int? durChapterPos,
    int? durChapterTime,
    // Android版本对齐字段
    String? wordCount,
    bool? canUpdate,
    int? order,
    int? originOrder,
    String? variable,
    ReadConfig? readConfig,
    int? syncTime,
    String? tocRule,
    List<String>? downloadUrls,
    bool clearDownloadUrls = false,
  }) {
    return Book(
      bookUrl: bookUrl ?? this.bookUrl,
      tocUrl: tocUrl ?? this.tocUrl,
      origin: origin ?? this.origin,
      originName: originName ?? this.originName,
      name: name ?? this.name,
      author: author ?? this.author,
      kind: kind ?? this.kind,
      customTag: customTag ?? this.customTag,
      coverUrl: coverUrl ?? this.coverUrl,
      customCoverUrl: customCoverUrl ?? this.customCoverUrl,
      intro: intro ?? this.intro,
      customIntro: customIntro ?? this.customIntro,
      charset: charset ?? this.charset,
      type: type ?? this.type,
      group: group ?? this.group,
      latestChapterTitle: latestChapterTitle ?? this.latestChapterTitle,
      latestChapterTime: latestChapterTime ?? this.latestChapterTime,
      lastCheckTime: lastCheckTime ?? this.lastCheckTime,
      lastCheckCount: lastCheckCount ?? this.lastCheckCount,
      totalChapterNum: totalChapterNum ?? this.totalChapterNum,
      durChapterTitle: durChapterTitle ?? this.durChapterTitle,
      durChapterIndex: durChapterIndex ?? this.durChapterIndex,
      durChapterPos: durChapterPos ?? this.durChapterPos,
      durChapterTime: durChapterTime ?? this.durChapterTime,
      // Android版本对齐字段
      wordCount: wordCount ?? this.wordCount,
      canUpdate: canUpdate ?? this.canUpdate,
      order: order ?? this.order,
      originOrder: originOrder ?? this.originOrder,
      variable: variable ?? this.variable,
      readConfig: readConfig ?? this.readConfig,
      syncTime: syncTime ?? this.syncTime,
      tocRule: tocRule ?? this.tocRule,
      downloadUrls: clearDownloadUrls
          ? null
          : downloadUrls ?? this.downloadUrls,
    );
  }

  @override
  String toString() {
    return 'Book(name: $name, author: $author, bookUrl: $bookUrl)';
  }

  /// 远程书籍也可能使用以 / 开头的相对链接。
  bool get isLocalBook {
    final url = bookUrl.toLowerCase().trim();
    if (url.startsWith('http://') || url.startsWith('https://')) return false;
    return origin == BookType.localTag ||
        url.startsWith('file://') ||
        url.endsWith('.txt') ||
        url.endsWith('.epub') ||
        url.endsWith('.pdf');
  }

  bool get canCacheChapters =>
      !isLocalBook &&
      origin.trim().isNotEmpty &&
      origin != BookType.localTag &&
      BookType.isText(type);

  // 最后一章索引
  int get lastChapterIndex => totalChapterNum - 1;

  /// 未读章节数
  /// 计算方式：总章节数 - 当前阅读章节索引 - 1（当前章节不算未读）
  int get unreadChapterCount {
    if (totalChapterNum <= 0) return 0;
    final unread = totalChapterNum - durChapterIndex - 1;
    return unread > 0 ? unread : 0;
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
    return other is Book && other.bookUrl == bookUrl;
  }

  @override
  int get hashCode => bookUrl.hashCode;
}
