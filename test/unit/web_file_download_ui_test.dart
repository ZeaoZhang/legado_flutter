import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/pages/book/info/widgets/book_action_buttons.dart';
import 'package:legado_ios/pages/book/info/widgets/web_file_download_picker.dart';
import 'package:legado_ios/services/file/web_file_download_service.dart';

void main() {
  test('uses Content-Disposition and URL path for a safe display filename', () {
    expect(
      WebFileDownloadService.suggestedFileName(
        contentDisposition: 'attachment; filename="source-book.epub"',
        downloadUrl: 'https://example.test/download?id=secret',
        bookName: '下载书',
      ),
      'source-book.epub',
    );
    expect(
      WebFileDownloadService.suggestedFileName(
        contentDisposition: null,
        downloadUrl: 'https://example.test/files/book%20one.pdf?token=secret',
        bookName: '下载书',
      ),
      'book one.pdf',
    );
    expect(
      WebFileDownloadService.suggestedFileName(
        contentDisposition: 'attachment; filename="../../header-book.epub"',
        downloadUrl: 'https://example.test/download',
        bookName: '下载书',
      ),
      'header-book.epub',
    );
    expect(
      WebFileDownloadService.suggestedFileName(
        contentDisposition: null,
        downloadUrl: 'https://example.test/',
        bookName: '../outside',
      ),
      'outside.bin',
    );
  });

  test('classifies remote and local file books consistently', () {
    expect(BookType.isWebFile(BookType.file, 'https://source.example'), isTrue);
    expect(
      BookType.isWebFile(BookType.legacyFile, 'https://source.example'),
      isTrue,
    );
    expect(BookType.isWebFile(BookType.file, BookType.localTag), isFalse);
  });

  testWidgets('download picker shows filenames and returns the chosen URL', (
    tester,
  ) async {
    const url = 'https://example.test/files/book.epub?token=secret';
    String? selectedUrl;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selectedUrl = await WebFileDownloadPicker.show(
                  context,
                  downloadUrls: const [url],
                  bookName: '下载书',
                );
              },
              child: const Text('打开下载列表'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开下载列表'));
    await tester.pumpAndSettle();

    expect(find.text('book.epub'), findsOneWidget);
    expect(find.text(url), findsNothing);

    await tester.tap(find.text('book.epub'));
    await tester.pumpAndSettle();
    expect(selectedUrl, url);
  });

  testWidgets('file detail primary action is a download action', (
    tester,
  ) async {
    var activated = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BookActionButtons(
            primaryLabel: '下载文件',
            primaryIcon: Icons.download_outlined,
            showBookshelfAction: false,
            onRead: () => activated = true,
          ),
        ),
      ),
    );

    expect(find.text('下载文件'), findsOneWidget);
    expect(find.text('加入书架'), findsNothing);
    await tester.tap(find.text('下载文件'));
    expect(activated, isTrue);
  });

  testWidgets('cancel state exposes an actionable cancel button', (
    tester,
  ) async {
    var cancelled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BookActionButtons(
            primaryLabel: '取消下载',
            primaryIcon: Icons.close,
            showBookshelfAction: false,
            onRead: () => cancelled = true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('取消下载'));
    expect(cancelled, isTrue);
  });
}
