import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/search/widgets/search_book_item.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';

import '../../../test_utils/widget_test_helpers.dart';

void main() {
  testWidgets('大字模式下操作位于内容下方，保留续读和比较各自的点击区域', (tester) async {
    var reads = 0;
    var comparisons = 0;
    await pumpMaterialShell(
      tester,
      child: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: SizedBox(
          width: 280,
          child: SingleChildScrollView(
            child: SearchBookItem(
              searchResult: SearchBook(
                bookUrl: 'local-1',
                name: '长夜微光',
                origin: 'local',
                originName: '示例书源',
              ),
              isInBookshelf: true,
              lastRead: '读至 · 第十二章',
              onTap: () => fail('不应打开书籍详情'),
              onRead: () => reads++,
              onCompare: () => comparisons++,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<CoverImageView>(find.byType(CoverImageView)).bookName,
      '长夜微光',
    );
    final position = tester.getBottomLeft(find.text('读至 · 第十二章'));
    for (final action in ['比较', '续读']) {
      final button = find.widgetWithText(TextButton, action);
      expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(position.dy));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      await tester.tap(button);
    }
    expect((reads, comparisons), (1, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄宽度长文本下搜索结果卡片不应出现溢出异常', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;

    final searchBook = SearchBook(
      bookUrl: 'https://example.com/book/1',
      name: '这是一本名字极长极长极长的搜索结果书籍用于验证窄宽度布局稳定性',
      author: '作者名字也非常非常非常长用于触发信息行压缩逻辑',
      origin: 'https://example.com',
      originName: '一个特别特别长的书源名称用于验证搜索结果卡片在窄屏上的显示',
      latestChapterTitle: '这是一个特别长的最新章节标题用于验证搜索结果卡片布局',
      intro:
          '这是一段非常非常长的简介文本，用于在小宽度条件下验证搜索结果卡片不会因为多行信息和长书名长作者而出现 RenderFlex overflow。',
    );

    await pumpMaterialShell(
      tester,
      child: Center(
        child: SizedBox(
          width: 220,
          child: SearchBookItem(
            searchResult: searchBook,
            sourceCount: 123,
            keyword: '搜索结果',
            onTap: () {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(SearchBookItem), findsOneWidget);
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });
}
