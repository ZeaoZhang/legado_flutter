import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/utils/chapter_position.dart';

/// Presentation only. Never change the saved reading location to match the label.
extension BookReadingLabel on Book {
  String? readingPositionLabel({bool compact = false}) {
    // Adding a search result also sets durChapterTime. A timestamp alone
    // is not evidence that the reader has actually opened the book.
    final title = durChapterTitle?.trim() ?? '';
    if (durChapterIndex <= 0 &&
        durChapterPos <= 0 &&
        (durChapterTime <= 0 || title.isEmpty)) {
      return null;
    }
    final audio = BookType.isAudio(type);
    final verb = audio ? '听至' : '读至';
    if (!compact && title.isNotEmpty) return '$verb · $title';
    if (durChapterIndex < 0) return audio ? '继续收听' : '继续阅读';
    final number = audio ? null : chapterNumberFromTitle(title);
    return '$verb第${number ?? durChapterIndex + 1}章';
  }
}
