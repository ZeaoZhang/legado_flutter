import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/pages/book/cache/widgets/task_list_item.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/book/cache/cache_list_page.dart';

void main() {
  testWidgets('only checked books are submitted for offline reading', (
    tester,
  ) async {
    final a = Book(bookUrl: 'https://example.invalid/a', name: '甲');
    final b = Book(bookUrl: 'https://example.invalid/b', name: '乙');
    List<Book>? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                chosen = await showCacheBookPicker(context, [a, b]);
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('缓存选中书籍（1）'));
    await tester.pumpAndSettle();
    expect(chosen, [b]);
  });

  testWidgets('partial cache failure offers retry at large text in dark mode', (
    tester,
  ) async {
    var retries = 0;
    final title = '很长的书名' * 40;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 290,
                child: ListView(
                  children: [
                    TaskListItem(
                      task: CacheTask(
                        taskId: 'cache',
                        bookUrl: 'https://example.invalid/book',
                        bookName: title,
                        chapterIndexes: const [0, 1],
                        completedIndexes: const [0],
                        failedIndexes: const [1],
                        status: CacheTaskStatus.completed,
                        createTime: DateTime(2026),
                      ),
                      onRetry: () => retries++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSemantics(find.text(title)).label, contains(title));
    expect(tester.getSize(find.text(title)).height, lessThan(110));
    expect(find.text('部分失败'), findsOneWidget);
    await tester.tap(find.text('重试未缓存章节'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });
}
