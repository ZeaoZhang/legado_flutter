import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/explore/widgets/explore_book_item.dart';

import '../../../test_utils/widget_test_helpers.dart';

void main() {
  testWidgets('窄宽度长文本下发现页书籍卡片不应出现溢出异常', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;

    final book = SearchBook(
      bookUrl: 'https://example.com/book/1',
      name: '这是一本发现页里名字非常非常长的测试书籍用于验证窄宽度布局稳定性',
      author: '作者名字也非常非常长用于验证发现页卡片信息压缩',
      origin: 'https://example.com',
      originName: '测试书源',
      latestChapterTitle: '这是一个特别长的最新章节标题用于验证发现页列表卡片布局',
    );

    await pumpMaterialShell(
      tester,
      child: Center(
        child: SizedBox(
          width: 220,
          child: ExploreBookItem(book: book, onTap: () {}),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(ExploreBookItem), findsOneWidget);
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });
}
