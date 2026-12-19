import 'package:flutter/material.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/widgets/common/book_cover_card.dart';

class ExploreBookItem extends StatelessWidget {
  const ExploreBookItem({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
    this.isGridMode = false,
  });

  final SearchBook book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isGridMode;

  @override
  Widget build(BuildContext context) {
    if (isGridMode) {
      return BookCoverCard(
        coverUrl: book.coverUrl,
        title: book.name,
        author: book.author,
        latestChapter: book.hasLatestChapter ? book.displayLatestChapter : null,
        onTap: onTap,
        onLongPress: onLongPress,
      );
    }
    return BookListTile(
      coverUrl: book.coverUrl,
      title: book.name,
      author: book.author,
      latestChapter: book.hasLatestChapter ? book.displayLatestChapter : null,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
