import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/search_session.dart';

void main() {
  test('both merge orders keep the newest time and primary source fields', () {
    const newestTime = 1760000000000;
    final older = SearchBook(
      bookUrl: 'https://older.example/book',
      tocUrl: 'https://older.example/toc',
      origin: 'https://older.example',
      latestChapterTitle: '旧源章节',
      latestChapterTime: 1750000000000,
      origins: {'https://older.example'},
    );
    final newer = SearchBook(
      bookUrl: 'https://newer.example/book',
      tocUrl: 'https://newer.example/toc',
      origin: 'https://newer.example',
      latestChapterTitle: '新源章节',
      latestChapterTime: newestTime,
      origins: {'https://newer.example'},
    );
    final undated = SearchBook(
      bookUrl: 'https://undated.example/book',
      origin: 'https://undated.example',
      time: newestTime + 1000,
    );

    for (final (primary, secondary) in [
      (older, newer),
      (newer, older),
      (undated, newer),
    ]) {
      final merged = primary.mergeOrigins(secondary).mergeOrigins(undated);
      final session = SearchSession.create(keyword: '小说', totalSourceCount: 3)
          .copyWith(results: [merged]);
      final restored = SearchSession.fromJson(session.toJson()).results.single;

      for (final result in [merged, restored]) {
        expect(result.latestChapterSortTime, newestTime);
        expect(result.latestChapterTime, primary.latestChapterTime);
        expect(result.latestChapterTitle, primary.latestChapterTitle);
        expect(result.bookUrl, primary.bookUrl);
        expect(result.tocUrl, primary.tocUrl);
        expect(result.origin, primary.origin);
      }
      expect(
        SearchBook.fromJson(merged.toJson()).latestChapterSortTime,
        primary.latestChapterTime,
      );
    }
  });

  test('pagination state survives a session JSON round trip', () {
    const sourceUrl = 'https://source.example';
    final now = DateTime(2026, 10, 20);
    final session = SearchSession(
      id: 'pagination-state',
      keyword: '测试书籍',
      results: const [],
      status: SearchSessionStatus.paused,
      progress: 0.5,
      completedSourceCount: 0,
      totalSourceCount: 1,
      currentBatchStart: 0,
      createdAt: now,
      updatedAt: now,
      snapshotVersion: 2,
      sourceUrls: const [sourceUrl],
      waveSourceUrls: const [sourceUrl],
      sourceNextPages: const {sourceUrl: 3},
      sourcePageFingerprints: const {sourceUrl: 'page-2'},
      sourcePageFingerprintHistory: const {
        sourceUrl: {'page-1', 'page-2'},
      },
      sourceResultCounts: const {sourceUrl: 7},
      options: const BookSearchOptions.all(),
    );

    final restored = SearchSession.fromJson(session.toJson());

    expect(restored.sourcePageFingerprints, {sourceUrl: 'page-2'});
    expect(restored.sourcePageFingerprintHistory, {
      sourceUrl: {'page-1', 'page-2'},
    });
    expect(restored.sourceResultCounts, {sourceUrl: 7});
    expect(restored.sourceNextPages, {sourceUrl: 3});
  });

  test('older sessions seed fingerprint history from the latest page', () {
    const sourceUrl = 'https://source.example';
    final session = SearchSession.create(keyword: '测试书籍', totalSourceCount: 1)
        .copyWith(
          snapshotVersion: 2,
          sourceUrls: const [sourceUrl],
          waveSourceUrls: const [sourceUrl],
          sourcePageFingerprints: const {sourceUrl: 'page-2'},
        );
    final legacyJson = session.toJson()..remove('sourcePageFingerprintHistory');

    final restored = SearchSession.fromJson(legacyJson);

    expect(restored.sourcePageFingerprintHistory, {
      sourceUrl: {'page-2'},
    });
  });
}
