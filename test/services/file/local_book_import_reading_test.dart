import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/providers/book_import_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/file_import_service.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/search/search_content_service.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment env;
  late DatabaseService databaseService;

  setUp(() async {
    env = await TestEnvironment.setup(separateApplicationSupport: true);
    databaseService = DatabaseService.instance;
    final db = await databaseService.database;
    await db.delete('book_chapters');
    await db.delete('books');
  });

  tearDown(() async {
    final db = await databaseService.database;
    await db.delete('book_chapters');
    await db.delete('books');
    await env.tearDown();
  });

  group('本地书籍真实样例导入和阅读', () {
    test('TXT 导入到 Application Support 后可以从相对路径打开', () async {
      final sample = _SampleCase(
        label: 'TXT',
        fileName: 'relative_path_sample.txt',
        expectedMinChapters: 1,
        expectedContent: '璃月',
      );
      final sourceFile = await _copySampleToTemp(sample, env);
      final importService = _QueuedImportService(<File>[sourceFile]);
      final provider = _createImportProvider(
        databaseService,
        importService: importService,
      );

      await provider.selectLocalFiles();
      await provider.importSelectedFiles();

      final result = provider.importResults.single;
      expect(result.status, ImportStatus.success);
      expect(result.chapters, isNotEmpty);
      final importedBook = result.book!;
      final bookRepository = BookRepository(databaseService: databaseService);
      expect(
        await bookRepository.getBookByUrl(importedBook.bookUrl),
        isNotNull,
      );
      expect(
        await File('${env.supportDir.path}/${importedBook.bookUrl}').exists(),
        isTrue,
      );
      expect(
        await File('${env.docsDir.path}/${importedBook.bookUrl}').exists(),
        isFalse,
      );

      final readingService = BookReadingService(bookRepository: bookRepository);
      await readingService.openBook(importedBook);

      expect(readingService.chapters, isNotEmpty);
      final before = readingService.currentChapterContent;
      final hit = await SearchContentService()
          .searchInRange(
            importedBook,
            readingService.chapters,
            sample.expectedContent!,
            readChapter: readingService.readChapterForSearch,
          )
          .first;
      final body = await readingService.readChapterForSearch(
        readingService.chapters[hit.chapterIndex],
      );
      expect(body!.startsWith(sample.expectedContent!, hit.position), isTrue);
      expect(readingService.currentChapterContent, before);
      await readingService.finishPreloading();
    });

    test('concurrent same-name imports preserve both distinct files', () async {
      final first = File('${env.tempDir.path}/first/shared.txt');
      final second = File('${env.tempDir.path}/second/shared.txt');
      const firstText = '第一章 开始\n这是第一本书的正文。';
      const secondText = '第一章 开始\n这是第二本书的正文。';
      await first.create(recursive: true);
      await second.create(recursive: true);
      await first.writeAsString(firstText);
      await second.writeAsString(secondText);
      final providers = await Future.wait([
        _selectImport(databaseService, first),
        _selectImport(databaseService, second),
      ]);

      await Future.wait(providers.map((p) => p.importSelectedFiles()));

      final results = providers.map((p) => p.importResults.single).toList();
      expect(results.map((r) => r.status), [
        ImportStatus.success,
        ImportStatus.success,
      ]);
      final urls = results.map((r) => r.book!.bookUrl).toList();
      expect(urls.first, isNot(urls.last));
      expect(
        await File('${env.supportDir.path}/${urls.first}').readAsString(),
        firstText,
      );
      expect(
        await File('${env.supportDir.path}/${urls.last}').readAsString(),
        secondText,
      );
    });

    test(
      'reimport reattaches a missing copy without resetting restored state',
      () async {
        final source = File('${env.tempDir.path}/restored.txt');
        const text = '第一章 开始\n这是恢复书籍的原始正文。';
        await source.writeAsString(text);
        final original = await _selectImport(databaseService, source);
        await original.importSelectedFiles();
        final book = original.importResults.single.book!;
        final books = BookRepository(databaseService: databaseService);
        await books.updateBookProgress(
          bookUrl: book.bookUrl,
          chapterIndex: 0,
          chapterPos: 9,
        );
        final db = await databaseService.database;
        final progress = {'book_url': book.bookUrl, 'character_index': 9};
        final bookmark = {
          'time': 42,
          'book_url': book.bookUrl,
          'chapter_pos': 9,
        };
        await db.insert('reading_progress', progress);
        await db.insert('bookmarks', bookmark);
        addTearDown(() async {
          await db.delete(
            'reading_progress',
            where: 'book_url = ?',
            whereArgs: [book.bookUrl],
          );
          await db.delete('bookmarks', where: 'time = ?', whereArgs: [42]);
        });
        final destination = File('${env.supportDir.path}/${book.bookUrl}');
        await destination.delete();
        final chapters = ChapterRepository(databaseService: databaseService);
        await chapters.deleteChaptersByBookUrl(book.bookUrl);

        // A different file with the same parsed metadata must not claim the row.
        await source.writeAsString(text.replaceFirst('原始', '不同'));
        final conflict = await _selectImport(databaseService, source);
        await conflict.importSelectedFiles();
        expect(conflict.importResults.single.status, ImportStatus.success);
        expect(
          conflict.importResults.single.book!.bookUrl,
          isNot(book.bookUrl),
        );
        expect(await destination.exists(), isFalse);

        await source.writeAsString(text);
        final repair = await _selectImport(databaseService, source);
        await repair.importSelectedFiles();

        expect(repair.importResults.single.book!.bookUrl, book.bookUrl);
        expect(await destination.readAsString(), text);
        expect((await books.getBookByUrl(book.bookUrl))!.durChapterPos, 9);
        expect(await chapters.getChapterCount(book.bookUrl), greaterThan(0));
        expect(
          (await db.query(
            'reading_progress',
            where: 'book_url = ?',
            whereArgs: [book.bookUrl],
          )).single,
          containsPair('character_index', 9),
        );
        expect(
          (await db.query(
            'bookmarks',
            where: 'time = ?',
            whereArgs: [42],
          )).single,
          containsPair('book_url', book.bookUrl),
        );
      },
    );

    test('a renamed original reconnects a transfer copy only once', () async {
      final source = File('${env.tempDir.path}/original.txt');
      await source.writeAsString('第一章 开始\n正文内容。');
      final original = await _selectImport(databaseService, source);
      await original.importSelectedFiles();
      final book = original.importResults.single.book!;
      const url = 'books/transfer-example/book-1.txt';
      await ChapterRepository(
        databaseService: databaseService,
      ).deleteChaptersByBookUrl(book.bookUrl);
      await File('${env.supportDir.path}/${book.bookUrl}').delete();
      final books = BookRepository(databaseService: databaseService);
      final db = await databaseService.database;
      await db.update(
        'books',
        {'book_url': url, 'dur_chapter_pos': 7},
        where: 'book_url = ?',
        whereArgs: [book.bookUrl],
      );
      final destination = File('${env.supportDir.path}/$url');
      final renamed = await source.rename('${env.tempDir.path}/renamed.txt');
      final imports = await Future.wait(
        List.generate(2, (_) => _selectImport(databaseService, renamed)),
      );
      await Future.wait(imports.map((p) => p.importSelectedFiles()));
      expect(imports.map((p) => p.importResults.single.book?.bookUrl), [
        url,
        url,
      ]);
      expect(await destination.readAsString(), '第一章 开始\n正文内容。');
      expect((await books.getBookByUrl(url))!.durChapterPos, 7);
      expect(await books.getLocalBookCount(), 1);
    });

    test(
      'a hashless missing book needs explicit selection, even by same name',
      () async {
        final source = File('${env.tempDir.path}/legacy.txt');
        await source.writeAsString('第一章 开始\n旧书正文。');
        final original = await _selectImport(databaseService, source);
        await original.importSelectedFiles();
        final book = original.importResults.single.book!;
        final db = await databaseService.database;
        await db.update(
          'books',
          {'variable': '{"custom":"keep"}', 'dur_chapter_pos': 5},
          where: 'book_url = ?',
          whereArgs: [book.bookUrl],
        );
        final destination = File('${env.supportDir.path}/${book.bookUrl}');
        await destination.delete();
        await source.writeAsString('第一章 开始\n另一版本。');
        final ordinary = await _selectImport(databaseService, source);
        await ordinary.importSelectedFiles();
        expect(
          ordinary.importResults.single.book!.bookUrl,
          isNot(book.bookUrl),
        );
        expect(await destination.exists(), isFalse);

        await source.writeAsString('第一章 开始\n旧书正文。');
        final repair = await _selectImport(databaseService, source);
        final file = repair.selectedFiles.single;
        final legacy = (await repair.legacyReconnectCandidates(file)).single;
        expect(legacy.bookUrl, book.bookUrl);
        await repair.reconnectLegacyFile(file, legacy);
        final restored = repair.resultFor(file)!.book!;
        expect(restored.bookUrl, book.bookUrl);
        expect(restored.durChapterPos, 5);
        expect(restored.variableMap['custom'], 'keep');
        expect(
          restored.variableMap[localFileDigestKey],
          matches(r'^[a-f0-9]{64}$'),
        );
        expect(await destination.readAsString(), '第一章 开始\n旧书正文。');
        expect(
          await BookRepository(
            databaseService: databaseService,
          ).getLocalBookCount(),
          2,
        );
      },
    );

    test(
      'a matching digest cannot reconnect through traversal or links',
      () async {
        final source = File('${env.tempDir.path}/unsafe.txt');
        await source.writeAsString('第一章 开始\n原始正文。');
        final original = await _selectImport(databaseService, source);
        await original.importSelectedFiles();
        final book = original.importResults.single.book!;
        await ChapterRepository(
          databaseService: databaseService,
        ).deleteChaptersByBookUrl(book.bookUrl);
        final db = await databaseService.database;
        final outside = await Directory('${env.tempDir.path}/outside').create();
        final linked = await Link(
          '${env.supportDir.path}/books/transfer-link',
        ).create(outside.path);
        var previous = book.bookUrl;
        for (final url in [
          'books/../escape.txt',
          'books/transfer-link/book-1.txt',
          'books/leaf.txt',
        ]) {
          if (url.endsWith('leaf.txt')) {
            await Link(
              '${env.supportDir.path}/$url',
            ).create('${outside.path}/leaf.txt');
          }
          await db.update(
            'books',
            {'book_url': url},
            where: 'book_url = ?',
            whereArgs: [previous],
          );
          previous = url;
          final repair = await _selectImport(databaseService, source);
          await repair.importSelectedFiles();
          expect(repair.importResults.single.status, ImportStatus.failed);
        }
        expect(
          await File('${env.supportDir.path}/escape.txt').exists(),
          isFalse,
        );
        expect(await outside.list().isEmpty, isTrue);
        expect(await linked.exists(), isTrue);
      },
    );

    test(
      'chapter write failure rolls back the book and copy, allowing retry',
      () async {
        final sample = _SampleCase(
          label: 'TXT',
          fileName: 'database_failure_sample.txt',
          expectedMinChapters: 1,
          expectedContent: '璃月',
        );
        final sourceFile = await _copySampleToTemp(sample, env);
        final importService = _QueuedImportService(<File>[sourceFile]);
        final db = await databaseService.database;
        await db.execute('''
        CREATE TRIGGER reject_import_chapter BEFORE INSERT ON book_chapters
        BEGIN SELECT RAISE(ABORT, 'chapter write failed'); END
      ''');
        final bookRepository = BookRepository(databaseService: databaseService);
        final chapterRepository = ChapterRepository(
          databaseService: databaseService,
        );
        final provider = BookImportProvider(
          importService: importService,
          txtParser: TxtParser(),
          epubParser: EpubParser(),
          pdfParser: PdfParser(),
          bookRepository: bookRepository,
          chapterRepository: chapterRepository,
        );

        await provider.selectLocalFiles();
        await provider.importSelectedFiles();

        expect(provider.importResults.single.status, ImportStatus.failed);
        expect(provider.importResults.single.error, contains('书籍信息保存失败'));
        final relativePath = 'books/${sample.fileName}';
        expect(await bookRepository.getBookByUrl(relativePath), isNull);
        expect(
          await File('${env.supportDir.path}/$relativePath').exists(),
          isFalse,
        );
        expect(await sourceFile.exists(), isTrue);

        await db.execute('DROP TRIGGER reject_import_chapter');
        await provider.retryFailedImports();
        final book = provider.importResults.single.book!;
        expect(book.bookUrl, relativePath);
        expect(
          (await bookRepository.getBookByUrl(relativePath))?.name,
          book.name,
        );
        expect(
          await File('${env.supportDir.path}/$relativePath').exists(),
          isTrue,
        );
        await provider.importSelectedFiles();
        expect(
          await bookRepository.getBookByUrl(
            'books/database_failure_sample_1.txt',
          ),
          isNull,
        );
      },
    );

    final cases = <_SampleCase>[
      _SampleCase(
        label: 'TXT',
        fileName: 'release_sample_liyue.txt',
        expectedMinChapters: 20,
        expectedContent: '璃月',
      ),
      _SampleCase(
        label: 'EPUB',
        fileName: 'release_sample_earth.epub',
        expectedMinChapters: 1,
        expectedContent: '地球',
      ),
      _SampleCase(
        label: 'PDF',
        fileName: 'release_sample_interview.pdf',
        expectedMinChapters: 1,
        isPdf: true,
      ),
    ];

    for (final sample in cases) {
      test('${sample.label} 可以导入、打开、分段并分页', () async {
        final sourceFile = await _copySampleToTemp(sample, env);

        final importService = _QueuedImportService(<File>[sourceFile]);
        final provider = _createImportProvider(
          databaseService,
          importService: importService,
        );

        await provider.selectLocalFiles();
        await provider.importSelectedFiles();

        expect(provider.importResults, hasLength(1));
        final result = provider.importResults.single;
        expect(result.status, ImportStatus.success);
        final importedBook = result.book;
        expect(importedBook, isNotNull);
        expect(
          result.chapters!.length,
          greaterThanOrEqualTo(sample.expectedMinChapters),
        );
        expect(importedBook!.bookUrl.toLowerCase(), endsWith(sample.extension));
        expect(
          await File('${env.supportDir.path}/${importedBook.bookUrl}').exists(),
          isTrue,
        );

        final readingService = BookReadingService(
          bookRepository: BookRepository(databaseService: databaseService),
        );
        addTearDown(readingService.finishPreloading);
        await readingService.openBook(
          importedBook,
          config: ReadConfig.defaultConfig.copyWith(
            reSegment: true,
            textSize: 18,
            lineSpacing: 1.45,
            paragraphSpacing: 8,
          ),
        );
        await readingService.finishPreloading();

        expect(
          readingService.chapters.length,
          greaterThanOrEqualTo(sample.expectedMinChapters),
        );
        final content = await readingService.loadChapter(0, forceRefresh: true);
        expect(content.trim(), isNotEmpty);
        if (sample.isPdf) {
          expect(readingService.currentChapter!.title, startsWith('分段_'));
          expect(content, contains('<img'));
          final imageRequests = MangaImageParser.parse(content);
          expect(imageRequests, isNotEmpty);
          expect(
            imageRequests.length,
            lessThanOrEqualTo(PdfParser.pagesPerChapter),
          );
          expect(
            imageRequests.every(
              (request) => PdfParser.isPdfPageUri(request.imageUrl),
            ),
            isTrue,
          );
        } else {
          final readableContent = await _firstReadableTextChapter(
            readingService,
            sample.expectedContent!,
          );
          expect(readableContent, contains(sample.expectedContent));
          expect(readableContent, contains('　　'));
          expect(_paragraphCount(readableContent), greaterThanOrEqualTo(1));

          final pages = await _paginate(
            readingService.currentChapter!,
            readableContent,
            config: ReadConfig.defaultConfig.copyWith(
              reSegment: true,
              textSize: 18,
              lineSpacing: 1.45,
              paragraphSpacing: 8,
            ),
          );
          expect(pages, isNotEmpty);
          expect(pages.first.lines, isNotEmpty);
          expect(
            pages.first.lines
                .where((line) => !line.isTitle)
                .map((line) => line.text)
                .join(),
            isNotEmpty,
          );
          expect(pages.first.totalPages, pages.length);
        }
      });
    }

    test('TXT 字号、行距、页头页脚变化下分页稳定且不压住正文', () async {
      final sample = _SampleCase(
        label: 'TXT',
        fileName: 'release_sample_liyue.txt',
        expectedMinChapters: 20,
        expectedContent: '璃月',
      );
      final sourceFile = await _copySampleToTemp(sample, env);
      final importService = _QueuedImportService(<File>[sourceFile]);
      final provider = _createImportProvider(
        databaseService,
        importService: importService,
      );

      await provider.selectLocalFiles();
      await provider.importSelectedFiles();

      final importedBook = provider.importResults.single.book;
      expect(importedBook, isNotNull);

      final readingService = BookReadingService(
        bookRepository: BookRepository(databaseService: databaseService),
      );
      addTearDown(readingService.finishPreloading);
      await readingService.openBook(
        importedBook!,
        config: ReadConfig.defaultConfig.copyWith(
          reSegment: true,
          paragraphSpacing: 8,
        ),
      );
      final content = await _firstReadableTextChapter(
        readingService,
        sample.expectedContent!,
      );
      final chapter = readingService.currentChapter!;
      expect(content, contains(sample.expectedContent));

      final compact = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 14, lineSpacing: 1.2),
        topOverlayHeight: 8,
        bottomOverlayHeight: 12,
      );
      final smallText = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 14, lineSpacing: 1.45),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      final tightLines = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.2),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      final smallHeaderFooter = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.45),
        topOverlayHeight: 8,
        bottomOverlayHeight: 12,
      );
      final smallMargins = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(
          textSize: 18,
          lineSpacing: 1.45,
          paddingTop: 0,
          paddingBottom: 16,
          paddingHorizontal: 8,
        ),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      final normal = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.45),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      final largeText = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 26, lineSpacing: 1.45),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      final looseLines = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 2.1),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      final largeHeaderFooter = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.45),
        topOverlayHeight: 72,
        bottomOverlayHeight: 96,
        bottomSafeArea: 24,
      );
      final largeMargins = await _paginate(
        chapter,
        content,
        config: _txtPaginationConfig(
          textSize: 18,
          lineSpacing: 1.45,
          paddingTop: 48,
          paddingBottom: 96,
          paddingHorizontal: 32,
        ),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );

      _assertPagesFit(
        compact,
        config: _txtPaginationConfig(textSize: 14, lineSpacing: 1.2),
        topOverlayHeight: 8,
        bottomOverlayHeight: 12,
      );
      _assertPagesFit(
        smallText,
        config: _txtPaginationConfig(textSize: 14, lineSpacing: 1.45),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      _assertPagesFit(
        tightLines,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.2),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      _assertPagesFit(
        smallHeaderFooter,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.45),
        topOverlayHeight: 8,
        bottomOverlayHeight: 12,
      );
      _assertPagesFit(
        smallMargins,
        config: _txtPaginationConfig(
          textSize: 18,
          lineSpacing: 1.45,
          paddingTop: 0,
          paddingBottom: 16,
          paddingHorizontal: 8,
        ),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      _assertPagesFit(
        normal,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.45),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      _assertPagesFit(
        largeText,
        config: _txtPaginationConfig(textSize: 26, lineSpacing: 1.45),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      _assertPagesFit(
        looseLines,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 2.1),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );
      _assertPagesFit(
        largeHeaderFooter,
        config: _txtPaginationConfig(textSize: 18, lineSpacing: 1.45),
        topOverlayHeight: 72,
        bottomOverlayHeight: 96,
        bottomSafeArea: 24,
      );
      _assertPagesFit(
        largeMargins,
        config: _txtPaginationConfig(
          textSize: 18,
          lineSpacing: 1.45,
          paddingTop: 48,
          paddingBottom: 96,
          paddingHorizontal: 32,
        ),
        topOverlayHeight: 24,
        bottomOverlayHeight: 20,
      );

      expect(largeText.length, greaterThanOrEqualTo(normal.length));
      expect(normal.length, greaterThanOrEqualTo(smallText.length));
      expect(looseLines.length, greaterThanOrEqualTo(normal.length));
      expect(normal.length, greaterThanOrEqualTo(tightLines.length));
      expect(largeHeaderFooter.length, greaterThanOrEqualTo(normal.length));
      expect(normal.length, greaterThanOrEqualTo(smallHeaderFooter.length));
      expect(largeMargins.length, greaterThanOrEqualTo(normal.length));
      expect(normal.length, greaterThanOrEqualTo(smallMargins.length));
      expect(normal.length, greaterThanOrEqualTo(compact.length));
    });
  });
}

class _QueuedImportService extends ImportService {
  _QueuedImportService(this._files);
  final List<File> _files;

  @override
  Future<List<File>?> pickLocalFiles() async => _files;
}

BookImportProvider _createImportProvider(
  DatabaseService databaseService, {
  ImportService? importService,
}) {
  return BookImportProvider(
    importService: importService ?? ImportService(),
    txtParser: TxtParser(),
    epubParser: EpubParser(),
    pdfParser: PdfParser(),
    bookRepository: BookRepository(databaseService: databaseService),
    chapterRepository: ChapterRepository(databaseService: databaseService),
  );
}

Future<BookImportProvider> _selectImport(
  DatabaseService database,
  File source,
) async {
  final provider = _createImportProvider(
    database,
    importService: _QueuedImportService([source]),
  );
  addTearDown(provider.dispose);
  await provider.selectLocalFiles();
  return provider;
}

Future<File> _copySampleToTemp(_SampleCase sample, TestEnvironment env) async {
  final targetFile = File('${env.tempDir.path}/${sample.fileName}');
  await targetFile.parent.create(recursive: true);
  switch (sample.extension) {
    case '.txt':
      await targetFile.writeAsString(_txtSampleContent(), flush: true);
      break;
    case '.epub':
      await targetFile.writeAsBytes(_epubSampleBytes(), flush: true);
      break;
    case '.pdf':
      await targetFile.writeAsBytes(_pdfSampleBytes(), flush: true);
      break;
    default:
      throw UnsupportedError(
        'Unsupported sample extension: ${sample.extension}',
      );
  }
  return targetFile;
}

String _txtSampleContent() {
  final buffer = StringBuffer('作者：发布测试\n\n');
  const paragraph =
      '　　旅行者从璃月港启程，记录岩王帝君留下的契约、茶馆里的闲谈，以及长街灯火。'
      '这段文字用于构造足够长的章节内容，保证目录规则在持续文本中稳定识别。';
  for (var i = 1; i <= 24; i++) {
    buffer
      ..writeln('第$i章 璃月测试章节')
      ..writeln();
    for (var j = 0; j < 18; j++) {
      buffer.writeln('$paragraph 第$i章第$j段。');
    }
    buffer.writeln();
  }
  return buffer.toString();
}

List<int> _epubSampleBytes() {
  final archive = Archive();
  _addArchiveText(archive, 'mimetype', 'application/epub+zip');
  _addArchiveText(
    archive,
    'META-INF/container.xml',
    '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
  );
  _addArchiveText(
    archive,
    'OEBPS/content.opf',
    '''<?xml version="1.0" encoding="UTF-8"?>
<package version="2.0" unique-identifier="bookid" xmlns="http://www.idpf.org/2007/opf">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="bookid">release-sample-earth</dc:identifier>
    <dc:title>地球纪元测试样例</dc:title>
    <dc:creator>发布测试</dc:creator>
    <dc:language>zh-CN</dc:language>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="chapter1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="chapter1"/>
  </spine>
</package>''',
  );
  _addArchiveText(
    archive,
    'OEBPS/toc.ncx',
    '''<?xml version="1.0" encoding="UTF-8"?>
<ncx version="2005-1" xmlns="http://www.daisy.org/z3986/2005/ncx/">
  <head>
    <meta name="dtb:uid" content="release-sample-earth"/>
    <meta name="dtb:depth" content="1"/>
    <meta name="dtb:totalPageCount" content="0"/>
    <meta name="dtb:maxPageNumber" content="0"/>
  </head>
  <docTitle><text>地球纪元测试样例</text></docTitle>
  <navMap>
    <navPoint id="navPoint-1" playOrder="1">
      <navLabel><text>第一章 地球纪元</text></navLabel>
      <content src="chapter1.xhtml"/>
    </navPoint>
  </navMap>
</ncx>''',
  );
  _addArchiveText(
    archive,
    'OEBPS/chapter1.xhtml',
    '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <head><title>第一章 地球纪元</title></head>
  <body>
    <h1>第一章 地球纪元</h1>
    <p>　　地球纪元的第一天，测试用的阅读内容被稳定写入 EPUB 章节。</p>
    <p>　　这段内容用于验证导入、打开、分段和分页流程。</p>
  </body>
</html>''',
  );

  return ZipEncoder().encode(archive)!;
}

void _addArchiveText(Archive archive, String path, String content) {
  final bytes = utf8.encode(content);
  archive.addFile(ArchiveFile(path, bytes.length, bytes));
}

List<int> _pdfSampleBytes() {
  final document = PdfDocument();
  final page = document.pages.add();
  page.graphics.drawString(
    'Release PDF sample page for local import reading.',
    PdfStandardFont(PdfFontFamily.helvetica, 14),
  );
  final bytes = document.saveSync();
  document.dispose();
  return bytes;
}

Future<String> _firstReadableTextChapter(
  BookReadingService readingService,
  String expectedContent,
) async {
  var fallback = readingService.currentChapterContent ?? '';
  for (var i = 0; i < readingService.chapters.length; i++) {
    final content = await readingService.loadChapter(i, forceRefresh: true);
    if (content.contains(expectedContent)) {
      return content;
    }
    if (content.trim().isNotEmpty && !content.contains('<img')) {
      fallback = content;
    }
  }
  return fallback;
}

ReadConfig _txtPaginationConfig({
  required int textSize,
  required double lineSpacing,
  double paddingTop = 10,
  double paddingBottom = 30,
  double paddingHorizontal = 16,
}) {
  return ReadConfig.defaultConfig.copyWith(
    reSegment: true,
    textSize: textSize,
    lineSpacing: lineSpacing,
    paragraphSpacing: 8,
    paddingLeft: paddingHorizontal,
    paddingRight: paddingHorizontal,
    paddingTop: paddingTop,
    paddingBottom: paddingBottom,
  );
}

Future<List<TextPage>> _paginate(
  dynamic chapter,
  String content, {
  required ReadConfig config,
  Size pageSize = const Size(390, 760),
  double bottomSafeArea = 0,
  double bottomOverlayHeight = 20,
  double topOverlayHeight = 24,
}) async {
  final factory = TextPageFactory(config, EffectiveReplaceService.instance);
  try {
    return await factory.createPages(
      chapter,
      content,
      pageSize,
      bottomSafeArea: bottomSafeArea,
      bottomOverlayHeight: bottomOverlayHeight,
      topOverlayHeight: topOverlayHeight,
    );
  } finally {
    factory.dispose();
  }
}

void _assertPagesFit(
  List<TextPage> pages, {
  required ReadConfig config,
  Size pageSize = const Size(390, 760),
  double bottomSafeArea = 0,
  double bottomOverlayHeight = 20,
  double topOverlayHeight = 24,
}) {
  const epsilon = 0.5;
  expect(pages, isNotEmpty);
  if (config.showTitle) {
    expect(pages.first.lines.any((line) => line.isTitle), isTrue);
  }

  int? previousTextEnd;
  for (var index = 0; index < pages.length; index++) {
    final page = pages[index];
    expect(page.pageIndex, index);
    expect(page.totalPages, pages.length);
    expect(page.lines, isNotEmpty);
    expect(page.textEnd, greaterThanOrEqualTo(page.textStart));
    if (previousTextEnd != null) {
      expect(page.textStart, greaterThan(previousTextEnd));
    }
    previousTextEnd = page.textEnd;

    final metrics = ReaderTextLayoutMetrics.resolve(
      config,
      pageSize,
      bottomSafeArea: bottomSafeArea,
      bottomOverlayHeight: bottomOverlayHeight,
      topOverlayHeight: topOverlayHeight,
    );
    final visibleBottom = pageSize.height - metrics.bottomInset;
    final visibleTop = metrics.topInset;

    for (final line in page.lines) {
      expect(line.lineTop, greaterThanOrEqualTo(visibleTop - epsilon));
      expect(line.lineBottom, lessThanOrEqualTo(visibleBottom + epsilon));
      expect(line.lineBottom, greaterThan(line.lineTop));
    }
  }
  expect(
    pages
        .expand((page) => page.lines)
        .where((line) => !line.isTitle && line.text.trim().isNotEmpty),
    isNotEmpty,
  );
}

int _paragraphCount(String content) {
  return content
      .split(RegExp(r'\n\s*\n|\n'))
      .where((paragraph) => paragraph.trim().isNotEmpty)
      .length;
}

class _SampleCase {
  final String label;
  final String fileName;
  final int expectedMinChapters;
  final String? expectedContent;
  final bool isPdf;

  _SampleCase({
    required this.label,
    required this.fileName,
    required this.expectedMinChapters,
    this.expectedContent,
    this.isPdf = false,
  });

  String get extension =>
      fileName.substring(fileName.lastIndexOf('.')).toLowerCase();
}
