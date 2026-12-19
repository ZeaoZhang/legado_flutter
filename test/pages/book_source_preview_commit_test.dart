import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/pages/source/import_export/widgets/import_preview.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';

class _DelayedImportService extends BookSourceImportExportService {
  _DelayedImportService() : super(databaseService: DatabaseService());

  final write = Completer<ImportExportResult>();
  final attemptedUrls = <String>[];

  @override
  Future<ImportPreviewResult> parseAndPreview(
    String content, {
    Function(String)? onProgress,
  }) async {
    final existing = BookSource(
      bookSourceUrl: 'https://existing.example',
      bookSourceName: 'Existing source',
    );
    return ImportPreviewResult(items: [
      ImportPreviewItem(
        source: BookSource(
          bookSourceUrl: 'https://new.example',
          bookSourceName: 'New source',
        ),
        suggestedAction: ImportAction.add,
      ),
      ImportPreviewItem(
        source: existing.copyWith(bookSourceName: 'Replacement'),
        suggestedAction: ImportAction.update,
        hasConflict: true,
        existingSource: existing,
      ),
    ]);
  }

  @override
  Future<ImportExportResult> applyImportDecisions(
    List<ImportPreviewItem> items, {
    Function(String)? onProgress,
  }) {
    attemptedUrls.addAll([
      for (final item in items)
        if (item.isSelected && item.shouldImport) item.displayUrl,
    ]);
    return write.future;
  }
}

void main() {
  for (final replace in [false, true]) {
    testWidgets('inline review writes ${replace ? 'explicit updates' : 'new sources by default'} only once', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = _DelayedImportService();
      final provider = BookSourceImportExportProvider(service: service);
      addTearDown(provider.dispose);
      final request = await provider.previewFromText('rules');
      provider.preparePreviewForReview(request!);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: ListenableBuilder(
              listenable: provider,
              builder: (context, _) {
                final preview = provider.previewResult;
                return SingleChildScrollView(
                  child: preview == null
                      ? Text(provider.lastResult!.message)
                      : ImportPreview(provider: provider, preview: preview),
                );
              },
            ),
          ),
        ),
      );
      expect(find.byType(Dialog), findsNothing);
      expect(service.attemptedUrls, isEmpty);
      expect(find.text('已选择 1 / 2 个书源'), findsOneWidget);
      if (replace) {
        final update = find.text('更新书源');
        final rows = find.byType(ListView);
        await tester.ensureVisible(rows);
        await tester.drag(rows, const Offset(0, -160));
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(update), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(update.hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('已选择 2 / 2 个书源'), findsOneWidget);
      }

      final importSelected = find.widgetWithText(FilledButton, '导入所选书源');
      final cancel = find.widgetWithText(OutlinedButton, '取消');
      final write = tester.widget<FilledButton>(importSelected).onPressed!;
      final discard = tester.widget<OutlinedButton>(cancel).onPressed!;
      write();
      write();
      discard();
      await tester.pumpAndSettle();
      expect(service.attemptedUrls, [
        'https://new.example',
        if (replace) 'https://existing.example',
      ]);
      expect(provider.hasPreview, isTrue);
      expect(tester.widget<FilledButton>(importSelected).onPressed, isNull);

      unawaited(navigator.currentState!.push<void>(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Newer route')),
      )));
      await tester.pumpAndSettle();
      service.write.complete(ImportExportResult(success: true, message: 'Imported'));
      await tester.pumpAndSettle();
      expect(find.text('Newer route'), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Imported'), findsOneWidget);
      expect(find.byType(ImportPreview), findsNothing);
    });
  }
}
