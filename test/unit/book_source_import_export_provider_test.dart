import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import 'book_source_import_export_service_test.dart'
    show SyntheticImportDownload, openImportTestDatabase;

class _TestImportService extends BookSourceImportExportService {
  _TestImportService({required super.databaseService});

  late Future<String> response;
  String? requestedUrl;
  ImportExportResult? exportResult;

  @override
  Future<ImportExportResult> exportToFile(
    List<BookSource> sources, {
    ExportFormat format = ExportFormat.json,
    String? fileName,
    ImportExportConfig? config,
    Function(String)? onProgress,
  }) async {
    if (exportResult case final result?) return result;
    throw StateError('cannot write export');
  }

  @override
  Future<String> fetchContentFromUrl(
    String url, {
    Function(String)? onProgress,
  }) {
    requestedUrl = url;
    return response;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const valid =
      '{"bookSourceUrl":"https://source.example","bookSourceName":"Source"}';
  const downloadUrl = 'https://download.example/sources.txt';
  late Database db;
  late DatabaseService databaseService;
  late _TestImportService service;
  late BookSourceImportExportProvider provider;

  setUp(() async {
    db = await openImportTestDatabase();
    databaseService = DatabaseService.instance;
    await databaseService.setTestDatabase(db);
    service = _TestImportService(databaseService: databaseService);
    provider = BookSourceImportExportProvider(service: service);
  });

  tearDown(() async {
    provider.dispose();
    databaseService.clearTestDatabase();
    await db.close();
  });

  test(
    'save reports its own outcome without replacing the import result',
    () async {
      await provider.previewFromText(valid);
      await provider.confirmImport();
      final imported = provider.lastResult;
      expect(imported?.success, isTrue);

      final sources = [
        BookSource(
          bookSourceUrl: 'https://source.example',
          bookSourceName: 'Source',
        ),
      ];
      service.exportResult = ImportExportResult(
        success: true,
        message: 'Saved',
      );
      final saved = await provider.exportToFile(sources, ExportFormat.json);
      expect(saved.success, isTrue);
      expect(provider.lastResult, same(imported));

      service.exportResult = null;
      final failed = await provider.exportToFile(sources, ExportFormat.json);
      expect(failed.success, isFalse);
      expect(failed.message, contains('cannot write export'));
      expect(provider.lastResult, same(imported));
      expect(provider.isLoading, isFalse);
    },
  );

  for (final (sourceType, invalid, error) in [
    (ImportSourceType.url, '[broken', 'JSON 格式错误'),
    (ImportSourceType.file, '<html>not a source</html>', 'HTML'),
    (ImportSourceType.clipboard, 'https:///no-host', 'HTTP(S)'),
    (ImportSourceType.qrcode, '[broken', 'JSON 格式错误'),
  ]) {
    test(
      '$sourceType clears stale preview and can retry successfully',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'source-preview-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final file = File('${directory.path}/sources.txt');

        Future<void> preview(String content) async {
          switch (sourceType) {
            case ImportSourceType.url:
              service.response = Future.value(content);
              await provider.previewFromUrl(downloadUrl);
            case ImportSourceType.file:
              await file.writeAsString(content);
              await provider.previewFromFile(file.path);
            case ImportSourceType.clipboard:
              await provider.previewFromText(content);
            case ImportSourceType.qrcode:
              await provider.previewFromInput(content, scanned: true);
          }
        }

        await provider.previewFromText(valid);
        expect(provider.hasPreview, isTrue);
        await preview(invalid);
        expect(provider.isLoading, isFalse);
        expect(provider.hasPreview, isFalse);
        expect(provider.isInPreviewMode, isFalse);
        expect(provider.previewResult, isNull);
        expect(provider.lastResult!.success, isFalse);
        expect(provider.lastResult!.message, contains(error));
        expect(provider.lastResult!.message, provider.lastResult!.errors.first);
        await provider.confirmImport();
        expect(await db.query('book_sources'), isEmpty);

        await preview(valid);
        expect(provider.hasPreview, isTrue);
        expect(provider.isInPreviewMode, isTrue);
        expect(provider.lastResult, isNull);
        expect(
          provider.previewResult!.items.single.source.bookSourceName,
          'Source',
        );
        expect(await db.query('book_sources'), isEmpty);
        await provider.confirmImport();
        expect(provider.lastResult!.success, isTrue);
        expect(provider.importHistory.single.sourceType, sourceType);
        expect(provider.importHistory.single.url, switch (sourceType) {
          ImportSourceType.url => downloadUrl,
          ImportSourceType.file => file.path,
          _ => null,
        });
        expect(
          (await db.query('book_sources')).single['book_source_url'],
          'https://source.example',
        );
      },
    );
  }

  test(
    'pasted and scanned links download only for preview and cancellation leaves storage untouched',
    () async {
      for (final (input, scanned) in [
        (downloadUrl, false),
        (
          'legado://import/bookSource?src=${Uri.encodeComponent(downloadUrl)}',
          true,
        ),
      ]) {
        service.response = Future.value(valid);
        await provider.previewFromInput(input, scanned: scanned);
        expect(service.requestedUrl, downloadUrl);
        expect(
          provider.previewResult!.items.single.source.bookSourceName,
          'Source',
        );
        expect(await db.query('book_sources'), isEmpty);
        provider.cancelPreview();
        expect(await db.query('book_sources'), isEmpty);
      }
    },
  );

  test(
    'confirmed result distinguishes new rules, overrides, skips and malformed entries',
    () async {
      await provider.previewFromInput(
        '[$valid, {"bookSourceUrl":"https://skip.example","bookSourceName":"Keep"}]',
      );
      await provider.confirmImport();

      await provider.previewFromInput('''[
      {"bookSourceUrl":"https://source.example","bookSourceName":"Source","jsLib":"function newRule() {}"},
      {"bookSourceUrl":"https://skip.example","bookSourceName":"Do not apply"},
      {"bookSourceUrl":"https://new.example","bookSourceName":"New"},
      false
    ]''');
      final items = provider.previewResult!.items;
      expect(items.first.conflicts, contains('脚本库已变更'));
      provider.updatePreviewItemAction(1, ImportAction.keep);
      await provider.confirmImport();

      final result = provider.lastResult!;
      expect(
        (
          result.addedCount,
          result.updatedCount,
          result.skippedCount,
          result.failedCount,
        ),
        (1, 1, 1, 1),
      );
      expect(result.totalCount, 4);
      expect(result.writtenSourceUrls, {
        'https://source.example',
        'https://new.example',
      });
      final rows = await db.query('book_sources');
      expect(
        rows.firstWhere(
          (row) => row['book_source_url'] == 'https://skip.example',
        )['book_source_name'],
        'Keep',
      );
      expect(
        rows.firstWhere(
          (row) => row['book_source_url'] == 'https://source.example',
        )['js_lib'],
        contains('newRule'),
      );
    },
  );

  test('direct URL import rejects malformed payloads before writing', () async {
    service.response = Future.value('[broken\nhttps://source.example');
    final failure = await service.importFromUrl(downloadUrl);
    expect(failure.success, isFalse);
    expect(failure.message, contains('JSON 格式错误'));
    expect(await db.query('book_sources'), isEmpty);

    service.response = Future.value('https://source.example');
    final result = await service.importFromUrl(downloadUrl);
    expect(result.success, isTrue, reason: result.errors.join('; '));
    expect(
      (await db.query('book_sources')).single['book_source_url'],
      'https://source.example',
    );
  });

  test('a late URL response cannot reopen a superseded preview', () async {
    final response = Completer<String>();
    service.response = response.future;
    final pending = provider.previewFromUrl(downloadUrl);
    final current = await provider.previewFromText('not a URL');
    response.complete(valid);
    expect(provider.isCurrentPreviewRequest(await pending), isFalse);
    expect(provider.isCurrentPreviewRequest(current), isTrue);

    expect(provider.isLoading, isFalse);
    expect(provider.hasPreview, isFalse);
    expect(provider.lastResult!.message, contains('HTTP(S)'));
  });

  test('out-of-order successful previews yield only one UI action', () async {
    final slow = Completer<String>();
    final fast = Completer<String>();
    final displayed = <String>[];

    Future<void> previewAndDisplay(String url) async {
      final request = await provider.previewFromUrl(url);
      if (provider.isCurrentPreviewRequest(request) && provider.hasPreview) {
        displayed.add(
          provider.previewResult!.items.single.source.bookSourceUrl,
        );
      }
    }

    service.response = slow.future;
    final first = previewAndDisplay(downloadUrl);
    service.response = fast.future;
    final second = previewAndDisplay('$downloadUrl?new');

    fast.complete('https://latest.example');
    await second;
    slow.complete(valid);
    await first;

    expect(displayed, ['https://latest.example']);
    expect(
      provider.previewResult!.items.single.source.bookSourceUrl,
      'https://latest.example',
    );
    expect(provider.lastResult, isNull);
  });

  test('a completed preview loses presentation rights when replaced', () async {
    final first = await provider.previewFromText(valid);
    expect(provider.isCurrentPreviewRequest(first), isTrue);

    final next = provider.previewFromText('https://latest.example');
    expect(provider.isCurrentPreviewRequest(first), isFalse);
    expect(provider.isCurrentPreviewRequest(await next), isTrue);
  });

  test(
    'URL preview rejects an HTML response without importing its body',
    () async {
      final htmlProvider = BookSourceImportExportProvider(
        service: BookSourceImportExportService(
          databaseService: databaseService,
          httpClientAdapter: SyntheticImportDownload(
            'https://source.example',
            contentType: 'text/html',
          ),
        ),
      );
      addTearDown(htmlProvider.dispose);

      final request = await htmlProvider.previewFromUrl(downloadUrl);
      expect(htmlProvider.isCurrentPreviewRequest(request), isTrue);
      expect(htmlProvider.hasPreview, isFalse);
      expect(htmlProvider.lastResult!.message, contains('HTML'));
      expect(await db.query('book_sources'), isEmpty);
    },
  );

  test(
    'a selected keep decision does not replace an existing source',
    () async {
      await provider.previewFromText(valid);
      await provider.confirmImport();
      await provider.previewFromText(
        valid.replaceFirst('"Source"', '"Changed"'),
      );
      expect(provider.previewResult!.items.single.hasConflict, isTrue);
      provider.updatePreviewItemAction(0, ImportAction.keep);
      await provider.confirmImport();
      expect(
        (await db.query('book_sources')).single['book_source_name'],
        'Source',
      );
    },
  );
}
