import 'package:json_annotation/json_annotation.dart';

part 'search_content_result.g.dart';

/// 内容搜索结果模型
/// 对齐Android版本的SearchResult
@JsonSerializable()
class SearchContentResult {
  /// 书籍名称
  final String bookName;

  /// 书籍URL
  @JsonKey(name: 'book_url')
  final String bookUrl;

  /// 章节索引
  @JsonKey(name: 'chapter_index')
  final int chapterIndex;

  /// 章节标题
  @JsonKey(name: 'chapter_title')
  final String chapterTitle;

  /// 在章节内的位置（字符索引）
  final int position;

  /// 上下文（前后各20字）
  final String context;

  /// 搜索关键词
  final String keyword;

  /// 在上下文中的匹配位置（用于高亮）
  @JsonKey(name: 'match_position')
  final int matchPosition;

  /// 章节内第几个匹配结果（从0开始）
  @JsonKey(name: 'result_index')
  final int resultIndex;

  SearchContentResult({
    required this.bookName,
    required this.bookUrl,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.position,
    required this.context,
    required this.keyword,
    required this.matchPosition,
    this.resultIndex = 0,
  });

  factory SearchContentResult.fromJson(Map<String, dynamic> json) =>
      _$SearchContentResultFromJson(json);

  Map<String, dynamic> toJson() => _$SearchContentResultToJson(this);

  /// 获取显示的章节标题（含序号）
  String get displayChapterTitle => '第${chapterIndex + 1}章 $chapterTitle';

  /// 获取关键词前的文本
  String get beforeKeyword => context.substring(0, matchPosition);

  /// 获取关键词后的文本
  String get afterKeyword => context.substring(matchPosition + keyword.length);

  @override
  String toString() {
    return 'SearchContentResult(chapter: $chapterIndex, position: $position, keyword: $keyword)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchContentResult &&
        other.bookUrl == bookUrl &&
        other.chapterIndex == chapterIndex &&
        other.position == position;
  }

  @override
  int get hashCode =>
      bookUrl.hashCode ^ chapterIndex.hashCode ^ position.hashCode;
}
