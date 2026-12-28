import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/book/media/media_reader_page.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';

class _MediaChapters extends ChapterRepository {
  final queries = <(List<String>?, int?, int?)>[];

  @override
  Future<List<Map<String, dynamic>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<dynamic>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    queries.add((columns, limit, offset));
    return switch (offset) {
      0 => [
        {'url': 'https://example.org/intro.mp3'},
      ],
      1 => [
        {'url': 'https://example.org/1.html'},
      ],
      7999 => [
        {'url': '/7999', 'resource_url': 'https://example.org/chapter.m4a?v=1'},
      ],
      _ => [],
    };
  }
}

void main() {
  for (final (position, destination, offsets) in [
    (1, AppRouter.reading, [1]),
    (7999, AppRouter.audioReader, [7999]),
    (9000, AppRouter.audioReader, [9000, 0]),
    (-1, AppRouter.audioReader, [0]),
  ]) {
    testWidgets('media routing reads one pair of URLs at position $position', (
      tester,
    ) async {
      final chapters = _MediaChapters();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => MediaReaderPage(
              book: Book(bookUrl: 'sample', durChapterIndex: position),
            ),
          ),
          for (final path in [AppRouter.reading, AppRouter.audioReader])
            GoRoute(path: path, builder: (_, _) => Text(path)),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        Provider<ChapterRepository>.value(
          value: chapters,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(destination), findsOneWidget);
      expect(chapters.queries.map((entry) => entry.$3), offsets);
      for (final (columns, limit, _) in chapters.queries) {
        expect(limit, 1);
        expect(columns, unorderedEquals(['url', 'resource_url']));
      }
    });
  }
}
