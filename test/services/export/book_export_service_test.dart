import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/export/book_export_service.dart';

void main() {
  late Directory tempDir;
  late BookExportService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'book_export_service_test_',
    );
    service = BookExportService();
  });

  tearDown(() async {
    service.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  List<Map<String, dynamic>> chapters() {
    return <Map<String, dynamic>>[
      <String, dynamic>{'title': '第一章 开始', 'content': '第一段内容\n\n第二段内容'},
      <String, dynamic>{'title': '第二章 继续', 'content': '后续内容'},
    ];
  }

  test('TXT export writes chapters and reports progress', () async {
    final progressEvents = <ExportProgress>[];

    final outputPath = await service.exportBook(
      bookId: 'book-txt',
      bookTitle: '测试/书名:导出',
      chapters: chapters(),
      config: ExportConfig(outputPath: tempDir.path, type: ExportType.txt),
      onProgress: progressEvents.add,
    );

    final file = File(outputPath);
    expect(await file.exists(), isTrue);
    expect(outputPath, contains('测试书名导出-'));
    expect(outputPath, endsWith('.txt'));

    final content = await file.readAsString();
    expect(content, contains('测试/书名:导出'));
    expect(content, contains('第一章 开始'));
    expect(content, contains('第一段内容'));
    expect(content, contains('第二章 继续'));

    expect(progressEvents.map((event) => event.status), contains('exporting'));
    expect(progressEvents.last.status, 'completed');
    expect(progressEvents.last.percentage, 100);
    expect(service.isExporting('book-txt'), isFalse);
  });

  test('JSON export preserves chapter data', () async {
    final outputPath = await service.exportBook(
      bookId: 'book-json',
      bookTitle: 'JSON 导出',
      chapters: chapters(),
      config: ExportConfig(outputPath: tempDir.path, type: ExportType.json),
    );

    final decoded =
        jsonDecode(await File(outputPath).readAsString())
            as Map<String, dynamic>;

    expect(decoded['id'], 'book-json');
    expect(decoded['title'], 'JSON 导出');
    expect(decoded['totalChapters'], 2);
    expect(decoded['chapters'], isA<List<dynamic>>());
    expect(decoded['chapters'][0]['title'], '第一章 开始');
    expect(decoded['chapters'][1]['content'], '后续内容');
  });

  test('duplicate active export is rejected for the same book', () async {
    final largeChapters = List<Map<String, dynamic>>.generate(
      200,
      (index) => <String, dynamic>{
        'title': '章节 $index',
        'content': '内容 ${'x' * 2000}',
      },
    );

    final firstExport = service.exportBook(
      bookId: 'same-book',
      bookTitle: '并发导出',
      chapters: largeChapters,
      config: ExportConfig(outputPath: tempDir.path, type: ExportType.txt),
    );

    expect(service.isExporting('same-book'), isTrue);
    await expectLater(
      service.exportBook(
        bookId: 'same-book',
        bookTitle: '并发导出',
        chapters: chapters(),
        config: ExportConfig(outputPath: tempDir.path, type: ExportType.txt),
      ),
      throwsA(isA<StateError>()),
    );

    await firstExport;
    expect(service.isExporting('same-book'), isFalse);
  });

  test(
    'failed export records failure progress and clears active state',
    () async {
      final progressEvents = <ExportProgress>[];

      await expectLater(
        service.exportBook(
          bookId: 'book-pdf',
          bookTitle: 'PDF 导出',
          chapters: chapters(),
          config: ExportConfig(outputPath: tempDir.path, type: ExportType.pdf),
          onProgress: progressEvents.add,
        ),
        throwsA(isA<UnsupportedError>()),
      );

      expect(service.isExporting('book-pdf'), isFalse);
      expect(progressEvents.last.status, 'failed');
      expect(progressEvents.last.error, contains('PDF export'));
      expect(service.exportProgress['book-pdf']?.status, 'failed');
    },
  );
}
