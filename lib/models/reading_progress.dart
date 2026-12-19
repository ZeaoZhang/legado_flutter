/// 阅读进度信息
class ReadingProgress {
  final String bookUrl;
  final int chapterIndex;
  final int pageIndex;
  final int characterIndex;
  final double progress;
  final DateTime lastReadTime;
  final int totalReadTime;

  ReadingProgress({
    required this.bookUrl,
    int? chapterIndex,
    int? pageIndex,
    int? characterIndex,
    double? progress,
    DateTime? lastReadTime,
    this.totalReadTime = 0,
  }) : chapterIndex = chapterIndex ?? 0,
       pageIndex = pageIndex ?? 0,
       characterIndex = characterIndex ?? 0,
       progress = progress ?? 0.0,
       lastReadTime = lastReadTime ?? DateTime.now();

  ReadingProgress copyWith({
    String? bookUrl,
    int? chapterIndex,
    int? pageIndex,
    int? characterIndex,
    double? progress,
    DateTime? lastReadTime,
    int? totalReadTime,
  }) {
    return ReadingProgress(
      bookUrl: bookUrl ?? this.bookUrl,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      pageIndex: pageIndex ?? this.pageIndex,
      characterIndex: characterIndex ?? this.characterIndex,
      progress: progress ?? this.progress,
      lastReadTime: lastReadTime ?? this.lastReadTime,
      totalReadTime: totalReadTime ?? this.totalReadTime,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'book_url': bookUrl,
      'chapter_index': chapterIndex,
      'page_index': pageIndex,
      'character_index': characterIndex,
      'progress': progress,
      'last_read_time': lastReadTime.millisecondsSinceEpoch,
      'total_read_time': totalReadTime,
    };
  }

  static ReadingProgress fromJson(Map<String, dynamic> json) {
    return ReadingProgress(
      bookUrl: json['book_url'] ?? '',
      chapterIndex: json['chapter_index'] ?? 0,
      pageIndex: json['page_index'] ?? 0,
      characterIndex: json['character_index'] ?? 0,
      progress: json['progress'] ?? 0.0,
      lastReadTime: DateTime.fromMillisecondsSinceEpoch(
        json['last_read_time'] ?? DateTime.now().millisecondsSinceEpoch,
      ),
      totalReadTime: json['total_read_time'] ?? 0,
    );
  }

  @override
  String toString() {
    return 'ReadingProgress(chapter: $chapterIndex, page: $pageIndex, progress: ${(progress * 100).toStringAsFixed(1)}%)';
  }
}
