import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/widgets/reading/reader_single_image_pager.dart';

void main() {
  testWidgets('restores the saved page after the pager is remounted', (
    tester,
  ) async {
    var savedPage = 1;

    Widget buildPager() => MaterialApp(
      home: ReaderSingleImagePager(
        itemCount: 4,
        initialPage: savedPage,
        onPageChanged: (index) => savedPage = index,
        itemBuilder: (context, index) => Center(
          child: Text('page $index', key: ValueKey<String>('page-$index')),
        ),
      ),
    );

    await tester.pumpWidget(buildPager());
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(savedPage, 2);

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildPager());
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(savedPage, 3);
  });
}
