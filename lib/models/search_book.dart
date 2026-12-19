import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/book_source_candidate.dart';

part 'search_book.g.dart';

@JsonSerializable()
class SearchBook {
  // 详情页URL
  @JsonKey(name: 'book_url')
  final String bookUrl;

  // 书籍名称
  final String name;

  // 作者名称
  final String author;

  // 分类信息
  final String? kind;

  // 书源名称
  @JsonKey(name: 'origin_name')
  final String originName;

  // 书源URL
  final String origin;

  // 封面URL
  @JsonKey(name: 'cover_url')
  final String? coverUrl;

  // 简介内容
  final String? intro;

  // 字数
  @JsonKey(name: 'word_count')
  final String? wordCount;

  // 最新章节
  @JsonKey(name: 'latest_chapter_title')
  final String? latestChapterTitle;

  // 最新章节更新时间
  @JsonKey(name: 'latest_chapter_time')
  final int? latestChapterTime;

  /// Cross-source freshness used to sort an aggregated search result.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final int? mergedLatestChapterTime;

  int? get latestChapterSortTime =>
      mergedLatestChapterTime ?? latestChapterTime;

  // 目录页URL
  @JsonKey(name: 'toc_url')
  final String? tocUrl;

  // 添加时间
  @JsonKey(name: 'time')
  final int time;

  // 书籍类型
  final int type;

  // 来源顺序（用于排序）
  @JsonKey(name: 'origin_order')
  final int originOrder;

  // 自定义变量信息
  final String? variable;

  // 所有书源URL集合（对齐Android原版设计，用于聚合显示和换源）
  // 不参与JSON序列化，运行时由搜索聚合逻辑维护
  @JsonKey(includeFromJson: false, includeToJson: false)
  final Set<String> origins;

  /// Full source-specific routes for an aggregated result. Persisted only in
  /// resumable search sessions so the public SearchBook JSON stays compatible.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final List<BookSourceCandidate> sourceCandidates;

  SearchBook({
    required this.bookUrl,
    this.name = '',
    this.author = '',
    this.kind,
    this.originName = '',
    this.origin = '',
    this.coverUrl,
    this.intro,
    this.wordCount,
    this.latestChapterTitle,
    this.latestChapterTime,
    this.mergedLatestChapterTime,
    this.tocUrl,
    int? time,
    this.type = 0,
    this.originOrder = 0,
    this.variable,
    Set<String>? origins,
    List<BookSourceCandidate>? sourceCandidates,
  }) : time = time ?? DateTime.now().millisecondsSinceEpoch,
       origins = origins ?? <String>{},
       sourceCandidates = sourceCandidates ?? const [];

  // 创建新搜索书籍的便利构造函数
  factory SearchBook.create({
    required String bookUrl,
    required String name,
    required String author,
    String? kind,
    required String originName,
    required String origin,
    String? coverUrl,
    String? intro,
    String? wordCount,
    String? latestChapterTitle,
    int? latestChapterTime,
    String? tocUrl,
    int type = 0,
    int originOrder = 0,
    String? variable,
  }) {
    return SearchBook(
      bookUrl: bookUrl,
      name: name,
      author: author,
      kind: kind,
      originName: originName,
      origin: origin,
      coverUrl: coverUrl,
      intro: intro,
      wordCount: wordCount,
      latestChapterTitle: latestChapterTitle,
      latestChapterTime: latestChapterTime,
      tocUrl: tocUrl,
      time: DateTime.now().millisecondsSinceEpoch,
      type: type,
      originOrder: originOrder,
      variable: variable,
    );
  }

  factory SearchBook.fromJson(Map<String, dynamic> json) =>
      _$SearchBookFromJson(json);

  Map<String, dynamic> toJson() => _$SearchBookToJson(this);

  SearchBook copyWith({
    String? bookUrl,
    String? name,
    String? author,
    String? kind,
    String? originName,
    String? origin,
    String? coverUrl,
    String? intro,
    String? wordCount,
    String? latestChapterTitle,
    int? latestChapterTime,
    String? tocUrl,
    int? time,
    int? type,
    int? originOrder,
    String? variable,
    Set<String>? origins,
    List<BookSourceCandidate>? sourceCandidates,
    int? mergedLatestChapterTime,
  }) {
    return SearchBook(
      bookUrl: bookUrl ?? this.bookUrl,
      name: name ?? this.name,
      author: author ?? this.author,
      kind: kind ?? this.kind,
      originName: originName ?? this.originName,
      origin: origin ?? this.origin,
      coverUrl: coverUrl ?? this.coverUrl,
      intro: intro ?? this.intro,
      wordCount: wordCount ?? this.wordCount,
      latestChapterTitle: latestChapterTitle ?? this.latestChapterTitle,
      latestChapterTime: latestChapterTime ?? this.latestChapterTime,
      mergedLatestChapterTime:
          mergedLatestChapterTime ?? this.mergedLatestChapterTime,
      tocUrl: tocUrl ?? this.tocUrl,
      time: time ?? this.time,
      type: type ?? this.type,
      originOrder: originOrder ?? this.originOrder,
      variable: variable ?? this.variable,
      origins: origins ?? this.origins,
      sourceCandidates: sourceCandidates ?? this.sourceCandidates,
    );
  }

  /// 添加书源到origins集合（返回新实例）
  SearchBook addOrigin(String originUrl) {
    final newOrigins = Set<String>.from(origins)..add(originUrl);
    return copyWith(origins: newOrigins);
  }

  /// 合并另一个SearchBook的书源
  SearchBook mergeOrigins(SearchBook other) {
    final newOrigins = Set<String>.from(origins)..addAll(other.origins);
    final candidates = <String, BookSourceCandidate>{};
    for (final candidate in sourceCandidates) {
      candidates[candidate.sourceUrl] = candidate;
    }
    for (final candidate in other.sourceCandidates) {
      candidates[candidate.sourceUrl] = candidate;
    }
    final currentTime = latestChapterSortTime;
    final otherTime = other.latestChapterSortTime;
    return copyWith(
      origins: newOrigins,
      mergedLatestChapterTime:
          otherTime != null && (currentTime == null || otherTime > currentTime)
          ? otherTime
          : currentTime,
      sourceCandidates: candidates.values.toList(growable: false),
    );
  }

  /// Keep only the edition explicitly requested. copyWith cannot clear a
  /// missing TOC or variable, and fallback to other origins would be wrong.
  SearchBook edition(BookSourceCandidate route) => SearchBook(
    bookUrl: route.bookUrl,
    origin: route.sourceUrl,
    originName: route.sourceName,
    name: name,
    author: author,
    type: route.type,
    tocUrl: route.tocUrl,
    variable: route.variable,
    latestChapterTitle: route.latestChapterTitle,
    latestChapterTime: route.latestChapterTime,
    origins: {route.sourceUrl},
    sourceCandidates: [route],
  );

  /// 获取书源数量
  int get originCount => origins.isEmpty ? 1 : origins.length;

  // 获取书籍的唯一标识
  String get bookKey => '$name-$author';

  // 获取添加时间的DateTime对象
  DateTime get addedTime => DateTime.fromMillisecondsSinceEpoch(time);

  // 获取格式化的添加时间
  String get formattedTime {
    final dateTime = addedTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // 获取显示的简介（限制长度）
  String getDisplayIntro([int maxLength = 200]) {
    if (intro == null || intro!.isEmpty) {
      return '暂无简介';
    }
    if (intro!.length <= maxLength) {
      return intro!;
    }
    return '${intro!.substring(0, maxLength)}...';
  }

  static const String _defaultKindLabel = '未分类';

  // 复用正则表达式，避免每次调用 getter 时重新创建（包含 Unicode 行分隔符）
  static final RegExp _kindLineBreakRegExp = RegExp(r'[\r\n\u2028\u2029]+');

  /// 获取可显示的分类信息（将换行符替换为空格）
  /// 无可显示内容时返回 null
  String? get displayKindOrNull {
    final rawKind = kind;
    if (rawKind == null) return null;

    final normalized = rawKind.replaceAll(_kindLineBreakRegExp, ' ').trim();
    if (normalized.isEmpty) return null;
    return normalized;
  }

  // 获取显示的分类信息（无分类时返回默认文案）
  String get displayKind => displayKindOrNull ?? _defaultKindLabel;

  // 检查是否有封面
  bool get hasCover => coverUrl != null && coverUrl!.isNotEmpty;

  // 检查是否有简介
  bool get hasIntro => intro != null && intro!.isNotEmpty;

  // 检查是否有最新章节
  bool get hasLatestChapter =>
      latestChapterTitle != null && latestChapterTitle!.isNotEmpty;

  // 检查是否有字数信息
  bool get hasWordCount => wordCount != null && wordCount!.isNotEmpty;

  // 获取显示的字数
  String get displayWordCount {
    if (!hasWordCount) {
      return '未知';
    }
    return wordCount!;
  }

  // 获取显示的最新章节
  String get displayLatestChapter {
    if (!hasLatestChapter) {
      return '未知';
    }
    return latestChapterTitle!;
  }

  // 检查是否是本地书籍
  bool get isLocalBook => origin == 'local' || origin.isEmpty;

  // 获取完整的书籍标识（包含来源）
  String get fullBookKey => '$bookKey@$origin';

  @override
  String toString() {
    return 'SearchBook(name: $name, author: $author, origin: $originName)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchBook &&
        other.bookUrl == bookUrl &&
        other.origin == origin;
  }

  @override
  int get hashCode => '$bookUrl@$origin'.hashCode;
}
