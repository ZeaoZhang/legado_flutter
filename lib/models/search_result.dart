/// Represents a single search result within the book.
class SearchResult {
  final int chapterIndex;
  final String chapterTitle;
  final int charIndexInChapter;
  final String keyword;
  final String snippet; // A small piece of text surrounding the keyword

  SearchResult({
    required this.chapterIndex,
    required this.chapterTitle,
    required this.charIndexInChapter,
    required this.keyword,
    required this.snippet,
  });

  @override
  String toString() {
    return 'SearchResult(chapter: $chapterTitle, index: $charIndexInChapter, snippet: "$snippet")';
  }
}
