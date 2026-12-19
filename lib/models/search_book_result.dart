import 'package:legado_ios/models/search_book.dart';

/// 书源搜索结果（用于换源）
/// 包含额外的换源相关信息
class SearchBookResult {
  // 原始搜索书籍信息
  final SearchBook searchBook;

  // 相似度评分（0.0-1.0）
  final double similarity;

  // 章节数量
  final int chapterCount;

  // 章节字数文本（如："[50] 第五十章\n字数：2340"）
  final String? chapterWordCountText;

  // 章节字数
  final int chapterWordCount;

  // 响应时间（毫秒）
  final int respondTime;

  // 更新时间（用于对比）
  final String? updateTime;

  // 书源评分（用于排序）
  final int sourceScore;

  // 是否已加载目录
  final bool tocLoaded;

  // 是否已加载详情
  final bool infoLoaded;

  SearchBookResult({
    required this.searchBook,
    this.similarity = 0.0,
    this.chapterCount = 0,
    this.chapterWordCountText,
    this.chapterWordCount = 0,
    this.respondTime = 0,
    this.updateTime,
    this.sourceScore = 0,
    this.tocLoaded = false,
    this.infoLoaded = false,
  });

  // 从SearchBook创建
  factory SearchBookResult.fromSearchBook(
    SearchBook searchBook, {
    double similarity = 0.0,
    int chapterCount = 0,
    String? chapterWordCountText,
    int chapterWordCount = 0,
    int respondTime = 0,
    String? updateTime,
    int sourceScore = 0,
    bool tocLoaded = false,
    bool infoLoaded = false,
  }) {
    return SearchBookResult(
      searchBook: searchBook,
      similarity: similarity,
      chapterCount: chapterCount,
      chapterWordCountText: chapterWordCountText,
      chapterWordCount: chapterWordCount,
      respondTime: respondTime,
      updateTime: updateTime,
      sourceScore: sourceScore,
      tocLoaded: tocLoaded,
      infoLoaded: infoLoaded,
    );
  }

  SearchBookResult copyWith({
    SearchBook? searchBook,
    double? similarity,
    int? chapterCount,
    String? chapterWordCountText,
    int? chapterWordCount,
    int? respondTime,
    String? updateTime,
    int? sourceScore,
    bool? tocLoaded,
    bool? infoLoaded,
  }) {
    return SearchBookResult(
      searchBook: searchBook ?? this.searchBook,
      similarity: similarity ?? this.similarity,
      chapterCount: chapterCount ?? this.chapterCount,
      chapterWordCountText: chapterWordCountText ?? this.chapterWordCountText,
      chapterWordCount: chapterWordCount ?? this.chapterWordCount,
      respondTime: respondTime ?? this.respondTime,
      updateTime: updateTime ?? this.updateTime,
      sourceScore: sourceScore ?? this.sourceScore,
      tocLoaded: tocLoaded ?? this.tocLoaded,
      infoLoaded: infoLoaded ?? this.infoLoaded,
    );
  }

  // 便利访问属性
  String get name => searchBook.name;
  String get author => searchBook.author;
  String get origin => searchBook.origin;
  String get originName => searchBook.originName;
  String get bookUrl => searchBook.bookUrl;
  String? get coverUrl => searchBook.coverUrl;
  String? get intro => searchBook.intro;
  String? get latestChapterTitle => searchBook.latestChapterTitle;
  String? get tocUrl => searchBook.tocUrl;
  int get type => searchBook.type;

  // 获取显示的最新章节
  String get displayLatestChapter {
    if (latestChapterTitle != null && latestChapterTitle!.isNotEmpty) {
      return latestChapterTitle!;
    }
    return '未知';
  }

  // 获取显示的章节数量
  String get displayChapterCount {
    if (chapterCount > 0) {
      return '共$chapterCount章';
    }
    return '未知';
  }

  // 获取显示的响应时间
  String get displayRespondTime {
    if (respondTime > 0) {
      if (respondTime < 1000) {
        return '${respondTime}ms';
      } else {
        return '${(respondTime / 1000).toStringAsFixed(1)}s';
      }
    }
    return '-';
  }

  // 获取相似度百分比
  String get displaySimilarity {
    return '${(similarity * 100).toStringAsFixed(1)}%';
  }

  // 对比评分（综合相似度、书源评分、章节数量）
  double get comparisonScore {
    // 相似度权重 70%
    final similarityScore = similarity * 0.7;
    // 书源评分权重 20%（归一化到0-1）
    final sourceWeightScore = (sourceScore / 100.0).clamp(0.0, 1.0) * 0.2;
    // 章节数量权重 10%（有章节信息加分）
    final chapterScore = (chapterCount > 0 ? 1.0 : 0.0) * 0.1;

    return similarityScore + sourceWeightScore + chapterScore;
  }

  @override
  String toString() {
    return 'SearchBookResult(name: $name, origin: $originName, '
        'similarity: $displaySimilarity, chapters: $chapterCount)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchBookResult &&
        other.bookUrl == bookUrl &&
        other.origin == origin;
  }

  @override
  int get hashCode => '$bookUrl@$origin'.hashCode;
}
