import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final config = ReadConfig.defaultConfig.copyWith(
    showProgress: true,
    showBattery: false,
    showTime: false,
    paddingTop: 10,
    paddingBottom: 10,
  );
  final factory = TextPageFactory(config, EffectiveReplaceService.instance);
  final chapter = BookChapter(
    title: 'Test Chapter',
    index: 0,
    bookUrl: 'test://book',
    url: 'test://book/ch1',
    bookName: 'Test Book',
    bookAuthor: 'Test Author',
  );
  final content = List.generate(
    300,
    (index) => 'Line $index of test content filling the page area.',
  ).join('\n');

  const pageSize = Size(400, 800);
  const bottomOverlayHeight = 24.0;
  // Keep enough vertical delta to cross a line boundary instead of making
  // this contract test depend on a one-line pagination threshold.
  const homeIndicatorInset = 72.0;

  test(
    'SafeArea-constrained caller passes zero to avoid double counting',
    () async {
      final pagesInsideSafeArea = await factory.createPages(
        chapter,
        content,
        pageSize,
        bottomSafeArea: 0,
        bottomOverlayHeight: bottomOverlayHeight,
      );
      final pagesWithDoubleCountedInset = await factory.createPages(
        chapter,
        content,
        pageSize,
        bottomSafeArea: homeIndicatorInset,
        bottomOverlayHeight: bottomOverlayHeight,
      );

      expect(pagesInsideSafeArea, isNotEmpty);
      expect(pagesInsideSafeArea.first.lines, isNotEmpty);
      expect(
        pagesInsideSafeArea.first.lines.length,
        greaterThan(pagesWithDoubleCountedInset.first.lines.length),
        reason:
            'A SafeArea-constrained page must pass zero so the home-indicator '
            'inset is not deducted from its already-constrained height again.',
      );
    },
  );

  test(
    'nonzero bottomSafeArea reserves space when explicitly supplied',
    () async {
      final pagesWithoutInset = await factory.createPages(
        chapter,
        content,
        pageSize,
        bottomSafeArea: 0,
        bottomOverlayHeight: bottomOverlayHeight,
      );
      final pagesWithInset = await factory.createPages(
        chapter,
        content,
        pageSize,
        bottomSafeArea: homeIndicatorInset,
        bottomOverlayHeight: bottomOverlayHeight,
      );

      expect(
        pagesWithInset.first.lines.length,
        lessThan(pagesWithoutInset.first.lines.length),
        reason:
            'Callers outside SafeArea may explicitly reserve the system inset.',
      );
      expect(
        pagesWithInset.length,
        greaterThanOrEqualTo(pagesWithoutInset.length),
        reason: 'Reserving bottom space must not increase pagination capacity.',
      );
    },
  );
}
