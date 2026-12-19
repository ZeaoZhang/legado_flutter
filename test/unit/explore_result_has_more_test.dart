import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/explore_result.dart';
import 'package:legado_ios/models/search_book.dart';

void main() {
  group('ExploreResult.hasMore 逻辑', () {
    SearchBook buildBook(String id) =>
        SearchBook(bookUrl: 'https://example.com/$id');

    test('无 nextPageUrl 时应为 false（避免无分页规则重复请求）', () {
      final result = ExploreResult.success(
        books: [buildBook('1')],
        currentPage: 1,
      );
      expect(result.hasMore, isFalse);
    });

    test('有 nextPageUrl 且本页有内容时应为 true', () {
      final result = ExploreResult.success(
        books: [buildBook('1')],
        nextPageUrl: 'https://example.com/page/2',
        currentPage: 1,
      );
      expect(result.hasMore, isTrue);
    });

    test('有 nextPageUrl 但本页无内容时应为 false（避免空页无限翻页）', () {
      final result = ExploreResult.success(
        books: const [],
        nextPageUrl: 'https://example.com/page/3',
        currentPage: 2,
      );
      expect(result.hasMore, isFalse);
    });
  });
}
