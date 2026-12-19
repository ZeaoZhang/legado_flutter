import 'package:legado_ios/models/search_book.dart';

class SearchBookWebSerializer {
  const SearchBookWebSerializer._();

  static Map<String, dynamic> toJson(SearchBook book) {
    return {
      'bookUrl': book.bookUrl,
      'book_url': book.bookUrl,
      'name': book.name,
      'author': book.author,
      'kind': book.kind,
      'originName': book.originName,
      'origin_name': book.originName,
      'origin': book.origin,
      'coverUrl': book.coverUrl,
      'cover_url': book.coverUrl,
      'intro': book.intro,
      'wordCount': book.wordCount,
      'word_count': book.wordCount,
      'latestChapterTitle': book.latestChapterTitle,
      'latest_chapter_title': book.latestChapterTitle,
      'latestChapterTime': book.latestChapterTime,
      'latest_chapter_time': book.latestChapterTime,
      'tocUrl': book.tocUrl,
      'toc_url': book.tocUrl,
      'time': book.time,
      'type': book.type,
      'originOrder': book.originOrder,
      'origin_order': book.originOrder,
      'variable': book.variable,
    };
  }
}
