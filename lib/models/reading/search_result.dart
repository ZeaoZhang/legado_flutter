/// 搜索结果模型
///
/// 表示在文本中找到的搜索结果
class SearchResult {
  /// 搜索关键词
  final String query;

  /// 章节索引
  final int chapterIndex;

  /// 章节标题
  final String chapterTitle;

  /// 页面索引（在该章节中）
  final int pageIndex;

  /// 文本起始位置（全局字符索引）
  final int startIndex;

  /// 文本结束位置（全局字符索引）
  final int endIndex;

  /// 匹配的文本
  final String matchedText;

  /// 上下文（匹配文本前后的文字）
  final String context;

  /// 结果在所有结果中的序号
  final int resultNumber;

  const SearchResult({
    required this.query,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.pageIndex,
    required this.startIndex,
    required this.endIndex,
    required this.matchedText,
    required this.context,
    required this.resultNumber,
  });

  /// 获取匹配文本的长度
  int get length => endIndex - startIndex;

  /// 判断是否是同一个结果（基于位置）
  bool isSameAs(SearchResult other) {
    return chapterIndex == other.chapterIndex &&
        startIndex == other.startIndex &&
        endIndex == other.endIndex;
  }

  @override
  String toString() {
    return 'SearchResult(query: $query, chapter: $chapterIndex, '
        'page: $pageIndex, pos: $startIndex-$endIndex)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchResult &&
        other.chapterIndex == chapterIndex &&
        other.startIndex == startIndex &&
        other.endIndex == endIndex;
  }

  @override
  int get hashCode => Object.hash(chapterIndex, startIndex, endIndex);
}

/// 搜索会话
///
/// 管理一次完整的搜索过程，包括所有结果和当前位置
class SearchSession {
  /// 搜索关键词
  final String query;

  /// 所有搜索结果
  final List<SearchResult> results;

  /// 当前结果索引
  int currentIndex;

  /// 是否区分大小写
  final bool caseSensitive;

  /// 是否全字匹配
  final bool wholeWord;

  /// 搜索开始时间
  final DateTime startTime;

  SearchSession({
    required this.query,
    required this.results,
    this.currentIndex = 0,
    this.caseSensitive = false,
    this.wholeWord = false,
    DateTime? startTime,
  }) : startTime = startTime ?? DateTime.now();

  /// 获取当前结果
  SearchResult? get currentResult {
    if (results.isEmpty || currentIndex < 0 || currentIndex >= results.length) {
      return null;
    }
    return results[currentIndex];
  }

  /// 总结果数
  int get totalCount => results.length;

  /// 是否有结果
  bool get hasResults => results.isNotEmpty;

  /// 是否在第一个结果
  bool get isFirst => currentIndex == 0;

  /// 是否在最后一个结果
  bool get isLast => currentIndex == results.length - 1;

  /// 移动到下一个结果
  bool moveToNext() {
    if (currentIndex < results.length - 1) {
      currentIndex++;
      return true;
    }
    return false;
  }

  /// 移动到上一个结果
  bool moveToPrevious() {
    if (currentIndex > 0) {
      currentIndex--;
      return true;
    }
    return false;
  }

  /// 跳转到指定索引
  bool jumpTo(int index) {
    if (index >= 0 && index < results.length) {
      currentIndex = index;
      return true;
    }
    return false;
  }

  /// 获取当前位置描述（如 "3/10"）
  String get positionDescription {
    if (results.isEmpty) return '0/0';
    return '${currentIndex + 1}/$totalCount';
  }

  /// 复制会话并更新当前索引
  SearchSession copyWith({int? currentIndex}) {
    return SearchSession(
      query: query,
      results: results,
      currentIndex: currentIndex ?? this.currentIndex,
      caseSensitive: caseSensitive,
      wholeWord: wholeWord,
      startTime: startTime,
    );
  }
}
