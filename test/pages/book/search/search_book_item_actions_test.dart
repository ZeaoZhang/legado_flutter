import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/search/widgets/search_book_item.dart';
import 'package:legado_ios/pages/book/search/widgets/search_sort_menu.dart';
import 'package:legado_ios/providers/book_search_provider.dart';

import '../../../test_utils/widget_test_helpers.dart';

void main() {
  late SearchBook testBook;

  setUp(() {
    testBook = SearchBook(
      bookUrl: 'https://example.com/book/1',
      name: '测试书名',
      author: '测试作者',
      origin: 'https://example.com',
      originName: '测试书源',
    );
  });

  testWidgets('最近更新只在有可用时间时允许选择', (tester) async {
    SortType? selected;
    for (final hasTime in [false, true]) {
      await pumpMaterialShell(
        tester,
        child: SearchSortMenu(
          currentSortType: SortType.defaultOrder,
          hasUpdateTime: hasTime,
          onSortTypeChanged: (type) => selected = type,
        ),
      );
      await tester.tap(find.byTooltip('排序方式'));
      await tester.pumpAndSettle();
      final item = find.widgetWithText(PopupMenuItem<SortType>, '按最近更新');
      expect(tester.widget<PopupMenuItem<SortType>>(item).enabled, hasTime);
      if (hasTime) {
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(selected, SortType.byLatest);
      } else {
        expect(find.text('当前结果没有更新时间'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    }
  });

  /// Helper: pumps SearchBookItem and long-presses to open bottom sheet.
  Future<void> pumpAndLongPress(
    WidgetTester tester, {
    bool isInBookshelf = false,
    Future<bool> Function()? onAddToBookshelf,
    VoidCallback? onShare,
  }) async {
    await pumpMaterialShell(
      tester,
      child: SearchBookItem(
        searchResult: testBook,
        onTap: () {},
        isInBookshelf: isInBookshelf,
        onAddToBookshelf: onAddToBookshelf,
        onShare: onShare,
      ),
    );
    // Press the content row, not the item bounds (which can include blank space).
    await tester.longPress(find.text(testBook.name));
    await tester.pumpAndSettle();
  }

  testWidgets('trial and resume use the read action without adding the book', (
    tester,
  ) async {
    for (final shelved in [false, true]) {
      var reads = 0;
      await pumpMaterialShell(
        tester,
        child: SearchBookItem(
          searchResult: testBook,
          onTap: () => fail('Opening details is separate from the read action'),
          onRead: () => reads++,
          isInBookshelf: shelved,
          onAddToBookshelf: () async => fail('Reading must not add the book'),
        ),
      );
      await tester.tap(find.text(shelved ? '续读' : '试读'));
      expect(reads, 1);
    }
  });

  group('long-press → bottom sheet', () {
    testWidgets('shows bottom sheet with 加入书架 and 分享 options', (tester) async {
      await pumpAndLongPress(tester);

      expect(find.text('加入书架'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
    });

    testWidgets('加入书架 when isInBookshelf=true disables with "已在书架中"', (
      tester,
    ) async {
      await pumpAndLongPress(tester, isInBookshelf: true);

      final addToShelf = tester.widget<ListTile>(
        find.widgetWithText(ListTile, '加入书架'),
      );
      expect(addToShelf.enabled, isFalse);
      expect(find.text('已在书架中'), findsOneWidget);
    });

    testWidgets('加入书架 callback true → success snackbar', (tester) async {
      bool callbackInvoked = false;

      await pumpAndLongPress(
        tester,
        onAddToBookshelf: () async {
          callbackInvoked = true;
          return true;
        },
      );

      // Tap 加入书架
      await tester.tap(find.text('加入书架'));
      await tester.pumpAndSettle();

      expect(callbackInvoked, isTrue);
      expect(find.text('已加入书架'), findsOneWidget);
    });

    testWidgets('加入书架 callback false → failure snackbar', (tester) async {
      bool callbackInvoked = false;

      await pumpAndLongPress(
        tester,
        onAddToBookshelf: () async {
          callbackInvoked = true;
          return false;
        },
      );

      await tester.tap(find.text('加入书架'));
      await tester.pumpAndSettle();

      expect(callbackInvoked, isTrue);
      expect(find.text('加入书架失败'), findsOneWidget);
    });

    testWidgets('加入书架 callback null → unsupported snackbar', (tester) async {
      await pumpAndLongPress(tester, onAddToBookshelf: null);

      await tester.tap(find.text('加入书架'));
      await tester.pumpAndSettle();

      expect(find.text('当前页面不支持加入书架'), findsOneWidget);
    });

    testWidgets('分享 invokes onShare callback', (tester) async {
      bool shareInvoked = false;

      await pumpAndLongPress(
        tester,
        onShare: () {
          shareInvoked = true;
        },
      );

      await tester.tap(find.text('分享'));
      await tester.pumpAndSettle();

      expect(shareInvoked, isTrue);
    });
  });
}
