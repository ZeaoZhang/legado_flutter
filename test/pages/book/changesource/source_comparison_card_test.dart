import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_book_result.dart';
import 'package:legado_ios/pages/book/changesource/widgets/source_comparison_card.dart';

import '../../../test_utils/widget_test_helpers.dart';

void main() {
  testWidgets('窄宽度长文本下不应出现溢出异常', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;

    final result = SearchBookResult.fromSearchBook(
      SearchBook(
        bookUrl: 'https://example.com/book/1',
        name: '这是一本名字非常非常非常长的测试书籍用于验证窄宽度布局稳定性',
        author: '作者名字也非常非常非常长用于触发文本压缩与省略逻辑',
        origin: 'https://example.com',
        originName: '一个特别特别长的书源名称用于验证换源卡片在窄屏设备上的显示稳定性',
        latestChapterTitle: '这是一个特别长的最新章节标题用于验证布局',
      ),
      similarity: 0.95,
      chapterCount: 1234,
      respondTime: 3210,
      sourceScore: 99,
      tocLoaded: true,
    );

    await pumpMaterialShell(
      tester,
      child: Center(
        child: SizedBox(
          width: 220,
          child: SourceComparisonCard(
            result: result,
            comparison: const {
              'chapterCount': {
                'current': 10,
                'new': 1234,
                'currentDisplay': '10章',
                'newDisplay': '1234章',
                'better': true,
              },
              'latestChapter': {
                'current': '当前章节标题非常非常长',
                'new': '新的章节标题也非常非常非常长',
                'better': true,
              },
            },
            onChangeTap: () {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(SourceComparisonCard), findsOneWidget);
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  });
}
