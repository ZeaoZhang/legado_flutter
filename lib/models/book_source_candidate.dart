/// A source-specific route to one aggregated search result.
///
/// Search results can represent the same book from multiple sources. Keeping
/// the source URL and the book URL together prevents fallback code from
/// combining a source's rules with another source's URL.
class BookSourceCandidate {
  final String sourceUrl;
  final String sourceName;
  final String bookUrl;
  final String? tocUrl;
  final String? variable;
  final String? latestChapterTitle;
  final int? latestChapterTime;
  final int type;

  const BookSourceCandidate({
    required this.sourceUrl,
    required this.sourceName,
    required this.bookUrl,
    this.tocUrl,
    this.variable,
    this.latestChapterTitle,
    this.latestChapterTime,
    this.type = 0,
  });

  factory BookSourceCandidate.fromJson(Map<String, dynamic> json) =>
      BookSourceCandidate(
        sourceUrl: json['sourceUrl'] as String? ?? '',
        sourceName: json['sourceName'] as String? ?? '',
        bookUrl: json['bookUrl'] as String? ?? '',
        tocUrl: json['tocUrl'] as String?,
        variable: json['variable'] as String?,
        latestChapterTitle: json['latestChapterTitle'] as String?,
        latestChapterTime: (json['latestChapterTime'] as num?)?.toInt(),
        type: (json['type'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
    'sourceUrl': sourceUrl,
    'sourceName': sourceName,
    'bookUrl': bookUrl,
    'tocUrl': tocUrl,
    'variable': variable,
    if (latestChapterTitle != null) 'latestChapterTitle': latestChapterTitle,
    if (latestChapterTime != null) 'latestChapterTime': latestChapterTime,
    'type': type,
  };
}
