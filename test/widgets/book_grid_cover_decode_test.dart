import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/widgets/common/book_cover_card.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';

class _UnavailableCoverCache extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => Stream.error(StateError('Cover unavailable'));
}

class _NoDownloadCache extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();
}

void main() {
  testWidgets('missing and failed images use the same title cover', (
    tester,
  ) async {
    final previous = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _UnavailableCoverCache();
    addTearDown(
      () => CachedNetworkImageProvider.defaultCacheManager = previous,
    );

    const title = '三体：地球往事';
    Future<void> showCover({String? url, String? name = title}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: CoverImageView(
                coverUrl: url,
                bookName: name,
                width: 64,
                height: 88,
              ),
            ),
          ),
        );

    Color coverColor() => tester
        .widget<RichText>(find.text(title, findRichText: true))
        .text
        .style!
        .color!;

    await showCover();
    final missingColor = coverColor();
    await showCover(url: 'https://example.invalid/unavailable-cover.png');
    await tester.pumpAndSettle();
    expect(coverColor(), missingColor);

    await showCover(name: '  ');
    expect(find.text('无封面', findRichText: true), findsOneWidget);
  });
  testWidgets(
    'generated jackets keep the title legible on light and dark paper',
    (tester) async {
      for (final brightness in Brightness.values) {
        for (final highContrast in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness),
              home: MediaQuery(
                data: MediaQueryData(highContrast: highContrast),
                child: Center(
                  child: Row(
                    children: [
                      for (final name in ['晚风', '长夜微光', '潮汐车站', '昨日来信'])
                        CoverImageView(bookName: name, width: 108, height: 162),
                    ],
                  ),
                ),
              ),
            ),
          );
          final jackets = find.byType(CoverImageView);
          for (var i = 0; i < 4; i++) {
            Finder element(Type type) =>
                find.descendant(of: jackets.at(i), matching: find.byType(type));
            final ink = tester
                .widget<RichText>(element(RichText))
                .text
                .style!
                .color!;
            final paper = tester.widget<ColoredBox>(element(ColoredBox)).color;
            expect(
              ReaderChromePalette.contrastRatio(ink, paper),
              greaterThanOrEqualTo(4.5),
            );
            if (highContrast) {
              expect(
                tester.widget<CustomPaint>(element(CustomPaint)).painter,
                isNull,
              );
            }
          }
        }
      }
    },
  );

  testWidgets('grid decode follows constrained width and DPR and is capped', (
    tester,
  ) async {
    final previous = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _NoDownloadCache();
    addTearDown(
      () => CachedNetworkImageProvider.defaultCacheManager = previous,
    );

    Future<void> showCover(double slotWidth, double dpr) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(devicePixelRatio: dpr),
          child: Center(
            child: SizedBox(
              width: slotWidth,
              child: const BookCoverCard(
                width: 400,
                height: 140,
                coverUrl: 'https://example.invalid/cover.jpg',
                title: 'Test book',
                showInfo: false,
              ),
            ),
          ),
        ),
      ),
    );

    CachedNetworkImage cover() =>
        tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));

    await showCover(90, 1.5);
    // A custom image builder would bypass the resized provider.
    expect(cover().imageBuilder, isNull);
    expect(cover().memCacheWidth, 135);
    expect(cover().memCacheHeight, 210);

    await showCover(120, 3);
    expect(cover().memCacheWidth, 360);
    expect(cover().memCacheHeight, 420);

    await showCover(400, 8);
    expect(cover().memCacheWidth, 1024);
    expect(cover().memCacheHeight, 1024);
  });

  testWidgets('list cover decodes at its rendered physical size', (
    tester,
  ) async {
    final previous = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _NoDownloadCache();
    addTearDown(
      () => CachedNetworkImageProvider.defaultCacheManager = previous,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(devicePixelRatio: 3),
          child: Scaffold(
            body: BookListTile(
              title: 'Test book',
              coverUrl: 'https://example.invalid/list-cover.jpg',
            ),
          ),
        ),
      ),
    );
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, 156);
    expect(image.imageBuilder, isNull);
  });
}
